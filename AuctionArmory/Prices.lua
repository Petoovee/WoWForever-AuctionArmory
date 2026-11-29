-- AuctionArmory: Prices
-- Real prices: one item search reads an item's auctions and keeps the cheapest buyout anyone
-- but us can buy, with the auction to buy. The list goes by the browse's lowest price; a
-- search is made only
--   - just before buying (the Buy box shows the real price, and needs the auction),
--   - just after buying (more copies may be for sale at a higher price),
--   - for a shown offer whose browse price may be one of our own auctions.

local _, ns = ...
local P = {}
ns.Prices = P

local AH = C_AuctionHouse
local Queue = ns.Queue

local ITEM_SORTS = {
	{ sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false },
	{ sortOrder = Enum.AuctionHouseSortOrder.Bid, reverseSort = false },
}

local queued = {}       -- offer -> true while a lookup waits or runs
local checked, total = 0, 0
local verifyStart

local Changed = ns.Debounce(0.15, function() ns.Send("OFFERS_CHANGED") end)

local function Done()
	if verifyStart and Queue.Count("price") == 0 then
		ns.Scan.NoteVerify(debugprofilestop() / 1000 - verifyStart, checked)
		verifyStart = nil
		checked, total = 0, 0
		ns.Send("SCAN_CHANGED")
	end
end

-- The cheapest auction anyone but us can buy out, and whether every auction is in.
local function Cheapest(key)
	local best
	local n = AH.GetNumItemSearchResults(key) or 0
	for i = 1, n do
		local info = AH.GetItemSearchResultInfo(key, i)
		if info and info.buyoutAmount and info.buyoutAmount > 0 and not info.containsOwnerItem then
			if not best or info.buyoutAmount < best.buyoutAmount then best = info end
		end
	end
	return best, AH.HasFullItemSearchResults(key)
end

local function Apply(offer, info)
	queued[offer] = nil
	if info then
		offer.buyout = info.buyoutAmount
		offer.auctionID = info.auctionID
		offer.priceKnown = true
		offer.gone = nil
	else
		offer.gone = true
		offer.priceKnown = true
	end
	checked = checked + 1
	Changed()
end

local Lookup

local function More(offer, done, urgent)
	Queue.Push({
		tag = "price",
		send = function() AH.RequestMoreItemSearchResults(offer.key) end,
		events = {
			ITEM_SEARCH_RESULTS_ADDED = function(key)
				if not Queue.SameKey(key, offer.key) then return false end
				local best, full = Cheapest(offer.key)
				if best or full then
					Apply(offer, best)
					if done then ns.Safe(done, offer) end
					Done()
				else
					More(offer, done, urgent)
				end
				return true
			end,
		},
		fail = function()
			queued[offer] = nil
			if done then ns.Safe(done, offer, "failed") end
			Done()
		end,
	}, urgent)
end

-- Looks the offer's price up. done(offer, failed) when known.
function Lookup(offer, done, urgent)
	queued[offer] = true
	if not verifyStart then verifyStart = debugprofilestop() / 1000 end
	total = total + 1
	local function Handle(key)
		if not Queue.SameKey(key, offer.key) then return false end
		local best, full = Cheapest(offer.key)
		if best or full then
			Apply(offer, best)
			if done then ns.Safe(done, offer) end
			Done()
		else
			More(offer, done, urgent)
		end
		return true
	end
	Queue.Push({
		tag = "price",
		send = function() AH.SendSearchQuery(offer.key, ITEM_SORTS, true) end,
		events = { ITEM_SEARCH_RESULTS_UPDATED = Handle, ITEM_SEARCH_RESULTS_ADDED = Handle },
		fail = function()
			queued[offer] = nil
			if done then ns.Safe(done, offer, "failed") end
			Done()
		end,
	}, urgent)
end

-- The list shows these offers, in this order. Only those whose browse price may be one of
-- our own auctions are looked up; the rest keep the browse price until bought.
-- skipped: how many candidates the list doesn't show (for the statistics).
function P.Want(list, skipped)
	for _, offer in ipairs(list) do
		if offer.row and offer.row.own and not offer.priceKnown and not offer.gone and not queued[offer] then
			Lookup(offer)
		end
	end
	if skipped then ns.Scan.NoteVerify(0, 0, skipped) end
end

-- Lookups for offers no longer shown are dropped (they come back when shown again).
function P.Forget()
	Queue.Drop("price")
	wipe(queued)
	checked, total = 0, 0
	verifyStart = nil
end

-- Just before buying: the real price and the auction to buy. done(offer, failed).
function P.Fresh(offer, done)
	offer.priceKnown = false
	Lookup(offer, done, true)
end

-- Just after buying: more copies may be for sale at a higher price.
function P.After(offer)
	offer.priceKnown = false
	offer.auctionID = nil
	Lookup(offer, nil, true)
end

-- "Checking prices: 12 of 40" while lookups run.
function P.Status()
	local waiting = Queue.Count("price")
	if waiting == 0 then return nil end
	return ("Checking prices… %d of %d"):format(math.max(0, total - waiting), total)
end

ns.Listen("AH_CLOSED", function()
	wipe(queued)
	checked, total = 0, 0
	verifyStart = nil
end)
