-- AuctionArmory: Buy
-- The gear purchase, and the four consumable steps. Every request here is called straight
-- from a click, because the game only takes these requests from one. The queue is held
-- meanwhile, so no search of ours gets in between.
--   Gear: buyout only, no bidding (PlaceBid with the buyout).
--   Consumables: 1 lookup (who sells how many at what price), 2 choose (how many),
--   3 quote (StartCommoditiesPurchase), 4 confirm (ConfirmCommoditiesPurchase) or cancel.
--   Consumables that don't stack are separate auctions and are bought like gear.

local _, ns = ...
local B = {}
ns.Buy = B

local AH = C_AuctionHouse
local Queue = ns.Queue
local TIMEOUT = 10

local ITEM_SORTS = {
	{ sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false },
	{ sortOrder = Enum.AuctionHouseSortOrder.Bid, reverseSort = false },
}
local COMMODITY_SORTS = {
	{ sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false },
}

local step         -- { name, done = fn, timer, ... } the step waiting for the server

local function Settle(...)
	local s = step
	if not s then return end
	step = nil
	if s.timer then s.timer:Cancel() end
	if s.release then Queue.Hold(false) end
	if s.done then ns.Safe(s.done, ...) end
end

local function Wait(name, done, release, extra)
	if step then Settle(false, "busy") end
	step = extra or {}
	step.name, step.done, step.release = name, done, release
	local mine = step
	step.timer = C_Timer.NewTimer(TIMEOUT, function()
		if step == mine then
			mine.timer = nil
			Settle(false, "timeout")
		end
	end)
end

function B.Busy() return step ~= nil end

---------------------------------------------------------------------------------------------
-- Gear (and consumables that don't stack)
---------------------------------------------------------------------------------------------

-- Buys the offer at its buyout. done(ok, why).
--   gear  true for gear (written down as bought); nil for a consumable
function B.Auction(offer, gear, done)
	if not offer.auctionID or not offer.buyout then
		if done then done(false, "no auction") end
		return
	end
	if GetMoney() < offer.buyout then
		if done then done(false, "gold") end
		return
	end
	-- The purchase must be the first thing the click does: with anything before it (disabling
	-- buttons, a timer) the game blocked it. The bookkeeping comes after (see NOTES.md).
	AH.PlaceBid(offer.auctionID, offer.buyout)
	Queue.Hold(true)
	Wait("auction", function(ok, why)
		if ok then
			if gear then ns.Bought.Add(offer.link, ns.BudgetStrip.SimulatedSlot(offer)) end
			ns.Send("PURCHASED", offer, gear)
		end
		if done then done(ok, why) end
	end, true, { auctionID = offer.auctionID })
end

---------------------------------------------------------------------------------------------
-- Consumables: the four steps
---------------------------------------------------------------------------------------------

-- Step 1, lookup: who sells how many at what price.
-- done(list) with list = { { unitPrice, quantity, own }, ... } cheapest first, or nil.
-- For a consumable that doesn't stack: { { auctionID, buyout, link } , ... }.
function B.Lookup(row, done)
	Queue.Hold(true)
	if row.stack then
		Wait("lookup", done, false, { itemID = row.itemID })
		local ok, err = pcall(Queue.Direct, AH.SendSearchQuery, row.key, COMMODITY_SORTS, true)
		if not ok then Settle(nil, err) end
	else
		Wait("lookupItem", done, false, { key = row.key })
		local ok, err = pcall(Queue.Direct, AH.SendSearchQuery, row.key, ITEM_SORTS, true)
		if not ok then Settle(nil, err) end
	end
end

local function ReadCommodities(itemID)
	local list = {}
	for i = 1, AH.GetNumCommoditySearchResults(itemID) or 0 do
		local info = AH.GetCommoditySearchResultInfo(itemID, i)
		if info then
			list[#list + 1] = { unitPrice = info.unitPrice, quantity = info.quantity,
				own = (info.numOwnerItems or 0) > 0 or info.containsOwnerItem }
		end
	end
	return list
end

local function ReadAuctions(key)
	local list = {}
	for i = 1, AH.GetNumItemSearchResults(key) or 0 do
		local info = AH.GetItemSearchResultInfo(key, i)
		if info and info.buyoutAmount and info.buyoutAmount > 0 and not info.containsOwnerItem then
			list[#list + 1] = { auctionID = info.auctionID, buyout = info.buyoutAmount, link = info.itemLink,
				quantity = info.quantity or 1 }
		end
	end
	table.sort(list, function(a, b) return a.buyout < b.buyout end)
	return list
end

-- What `quantity` pieces cost at the listed prices, cheapest first (an estimate until quoted).
function B.Estimate(list, quantity)
	local left, total = quantity, 0
	for _, l in ipairs(list) do
		if not l.own then
			local take = math.min(left, l.quantity or 0)
			total = total + take * (l.unitPrice or 0)
			left = left - take
			if left <= 0 then break end
		end
	end
	if left > 0 then return nil end
	return total
end

-- How many pieces are for sale from others.
function B.Available(list)
	local n = 0
	for _, l in ipairs(list) do
		if not l.own then n = n + (l.quantity or 0) end
	end
	return n
end

-- Step 3, quote: the server names the price of exactly that many. done(unit, total) or nil.
function B.Quote(row, quantity, done)
	AH.StartCommoditiesPurchase(row.itemID, quantity)   -- first thing in the click (see B.Auction)
	Queue.Hold(true)
	Wait("quote", done, false, { itemID = row.itemID, quantity = quantity })
end

-- Step 4, confirm. done(ok, why).
function B.Confirm(row, quantity, done)
	AH.ConfirmCommoditiesPurchase(row.itemID, quantity)   -- first thing in the click (see B.Auction)
	Wait("confirm", function(ok, why)
		if ok then
			ns.ConsumableScan.Bought(row, quantity)
			ns.Send("PURCHASED", row)
		end
		if done then done(ok, why) end
	end, true)
end

-- Cancel at any step.
function B.Cancel()
	if step and step.name == "quote" or step == nil then
		if AH.CancelCommoditiesPurchase then pcall(AH.CancelCommoditiesPurchase) end
	end
	if step then
		local s = step
		step = nil
		if s.timer then s.timer:Cancel() end
	end
	Queue.Hold(false)
end

-- Done with the purchase box: the queue goes on.
function B.Release()
	if not step then Queue.Hold(false) end
end

---------------------------------------------------------------------------------------------
-- The server's answers
---------------------------------------------------------------------------------------------

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
	if step and step.name == "lookup" and step.itemID == itemID then Settle(ReadCommodities(itemID)) end
end)
ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(_, key)
	if step and step.name == "lookupItem" and Queue.SameKey(key, step.key) then Settle(ReadAuctions(key)) end
end)
ns.On("COMMODITY_PRICE_UPDATED", function(_, unit, total)
	if step and step.name == "quote" then Settle(unit, total) end
end)
ns.On("COMMODITY_PRICE_UNAVAILABLE", function()
	if step and step.name == "quote" then Settle(nil, "unavailable") end
end)
ns.On("COMMODITY_PURCHASE_SUCCEEDED", function()
	if step and step.name == "confirm" then Settle(true) end
end)
ns.On("COMMODITY_PURCHASE_FAILED", function()
	if step and step.name == "confirm" then Settle(false, "failed") end
end)
ns.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(_, auctionID)
	if step and step.name == "auction" and (auctionID == nil or auctionID == step.auctionID) then Settle(true) end
end)
ns.On("AUCTION_HOUSE_SHOW_ERROR", function(_, err)
	if step and (step.name == "auction" or step.name == "confirm") then Settle(false, err) end
end)
ns.Listen("AH_CLOSED", function()
	if step then Settle(false, "closed") end
end)
