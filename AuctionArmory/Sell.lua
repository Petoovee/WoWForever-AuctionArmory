-- AuctionArmory: Sell
-- The gear in the bags that can go on the auction house, what it is worth, what is listed now,
-- and posting it. What it is worth comes from a seller: a separate addon
-- (AuctionArmory_Selling) that hands itself over with AuctionArmory.RegisterSeller.
--
-- What a seller gives (required unless marked optional):
--   label
--   Worth(link)   what the piece is worth, or nil while the game loads the item (asked again
--                 when it has). A table:
--                   { worth = copper or nil, own = its own recent price, days = days it was seen,
--                     estimate = a price worked out from similar items, err = that estimate's
--                     usual error (0.16 is 16%), source = "variant" | "own" | "item" |
--                     "estimate", why = without a worth: "data" (no data) | "item" }
--   Info()        optional: { from, to, houseName, house, region, err } of its data, or nil
--
-- Every row is one piece in the bags. The live check asks the auction house about each
-- variant once a visit (or on Check): the cheapest buyout of the same variant by someone else,
-- how many there are, and how many are ours.

local _, ns = ...
local S = {}
ns.Sell = S

local AH = C_AuctionHouse
local API = _G.AuctionArmory
local Queue = ns.Queue

local WEAPON_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Weapon or 2
local ARMOR_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Armor or 4
local MAX_PAGES = 5         -- result pages read for one variant at most
local SENT_SECONDS = 10     -- a row just posted stays disabled until the bags catch up

S.DURATIONS = { [1] = "12 h", [2] = "24 h", [3] = "48 h" }

local ITEM_SORTS = {
	{ sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false },
	{ sortOrder = Enum.AuctionHouseSortOrder.Bid, reverseSort = false },
}

local seller
local rows = {}           -- the pieces, bag order
local live = {}           -- variant -> { min, count, others, own, full } for this visit
local failed = {}         -- variant -> true: the check failed
local asking = {}         -- variant -> true while its check waits or runs
local sentAt = {}         -- "bag:slot" -> GetTime() of a post from here

local Changed = ns.Debounce(0.1, function() ns.Send("SELL_CHANGED") end)

---------------------------------------------------------------------------------------------
-- The public interface a seller uses
---------------------------------------------------------------------------------------------

function API.RegisterSeller(s)
	if type(s) ~= "table" or seller then return false end
	seller = s
	return true
end

local reported = {}
local function Call(name, ...)
	local fn = seller and seller[name]
	if type(fn) ~= "function" then return nil end
	local ok, a = pcall(fn, ...)
	if ok then return a end
	if not reported[name] then
		reported[name] = true
		local handler = geterrorhandler and geterrorhandler()
		if handler then handler(a) end
	end
	return nil
end

function S.Has() return seller ~= nil end
function S.Info() return Call("Info") end

---------------------------------------------------------------------------------------------
-- Variants
---------------------------------------------------------------------------------------------

-- "itemID:bonus:bonus" from a link: the item and its bonuses (the suffix is one), sorted.
function S.Variant(link)
	if type(link) ~= "string" then return nil end
	local body = link:match("item:([%-%d:]+)")
	if not body then return nil end
	local f, i = {}, 0
	for v in (body .. ":"):gmatch("([^:]*):") do
		i = i + 1
		f[i] = tonumber(v)
	end
	if not f[1] then return nil end
	local bonuses = {}
	for k = 1, f[13] or 0 do
		if f[13 + k] then bonuses[#bonuses + 1] = f[13 + k] end
	end
	table.sort(bonuses)
	local parts = { f[1] }
	for _, b in ipairs(bonuses) do parts[#parts + 1] = b end
	return table.concat(parts, ":")
end

---------------------------------------------------------------------------------------------
-- The bags
---------------------------------------------------------------------------------------------

local function Deposit(row)
	if not AH or not AH.CalculateItemDeposit or not Queue.IsOpen() then return nil end
	local ok, location = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, row.bag, row.slot)
	if not ok or not location then return nil end
	local ok2, deposit = pcall(AH.CalculateItemDeposit, location, ns.db.sell.duration, 1)
	return ok2 and deposit or nil
end

local function Judge(row)
	row.deposit = Deposit(row)
	row.advice = ns.SellAdvice.Judge({ worth = row.worth, vendor = row.vendor, deposit = row.deposit,
		duration = ns.db.sell.duration, live = live[row.variant], failed = failed[row.variant] })
end

-- Reads the bags. Gear only (weapons and armor), not bound, not grey, one row a piece.
local function Read()
	local list = {}
	local last = NUM_BAG_SLOTS or 4
	for bag = 0, last do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			local info = C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(bag, slot)
			local link = info and info.hyperlink
			if link and not info.isBound and (info.quality or 1) >= 1 then
				local id = info.itemID or ns.ItemID(link)
				local _, _, _, equipLoc, icon, classID = C_Item.GetItemInfoInstant(id)
				if (classID == WEAPON_CLASS or classID == ARMOR_CLASS) and equipLoc and equipLoc ~= ""
					and equipLoc ~= "INVTYPE_BAG" then
					local name, _, quality, _, _, _, _, _, _, _, vendor = C_Item.GetItemInfo(link)
					local row = { bag = bag, slot = slot, link = link, itemID = id, icon = info.iconFileID or icon,
						name = name, quality = quality or info.quality, vendor = vendor or 0, variant = S.Variant(link) }
					if not name then
						ns.WhenItemLoaded(id, function() S.Rebuild() end)
					else
						row.worth = Call("Worth", link)
						if row.worth == nil then ns.WhenItemLoaded(id, function() S.Rebuild() end) end
					end
					list[#list + 1] = row
				end
			end
		end
	end
	return list
end

local function Rebuild()
	rows = Read()
	for _, row in ipairs(rows) do Judge(row) end
	Changed()
end
S.Rebuild = ns.Debounce(0.2, Rebuild)

function S.Rows() return rows end

-- How many rows say each verdict.
function S.Counts()
	local c = { post = 0, hold = 0, vendor = 0, check = 0, unknown = 0 }
	for _, r in ipairs(rows) do
		local v = r.advice and r.advice.verdict or "unknown"
		c[v] = (c[v] or 0) + 1
	end
	return c
end

---------------------------------------------------------------------------------------------
-- What is listed now
---------------------------------------------------------------------------------------------

-- The same variant's auctions by others: the cheapest buyout and how many; other variants of
-- the item; ours.
local function Tally(key, variant)
	local t = { count = 0, others = 0, own = 0 }
	for i = 1, AH.GetNumItemSearchResults(key) or 0 do
		local info = AH.GetItemSearchResultInfo(key, i)
		if info then
			local same = S.Variant(info.itemLink) == variant
			if info.containsOwnerItem then
				if same then t.own = t.own + (info.quantity or 1) end
			elseif same then
				t.count = t.count + (info.quantity or 1)
				if info.buyoutAmount and info.buyoutAmount > 0 and (not t.min or info.buyoutAmount < t.min) then
					t.min = info.buyoutAmount
				end
			else
				t.others = t.others + (info.quantity or 1)
			end
		end
	end
	t.full = AH.HasFullItemSearchResults(key) and true or false
	return t
end

local Ask

local function Settle(variant, t)
	asking[variant] = nil
	if t then
		live[variant], failed[variant] = t, nil
	else
		failed[variant] = true
	end
	for _, row in ipairs(rows) do
		if row.variant == variant then Judge(row) end
	end
	Changed()
end

-- One page of results is in: done, or ask for the next page while the same variant's cheapest
-- may be on it.
local function Handle(key, variant, pages)
	local t = Tally(key, variant)
	if t.full or t.min or pages >= MAX_PAGES then
		Settle(variant, t)
	else
		Ask(key, variant, pages + 1)
	end
end

function Ask(key, variant, pages)
	asking[variant] = true
	local function On(k)
		if not Queue.SameKey(k, key) then return false end
		Handle(key, variant, pages)
		return true
	end
	Queue.Push({
		tag = "sell",
		send = function()
			if pages == 1 then AH.SendSearchQuery(key, ITEM_SORTS, true) else AH.RequestMoreItemSearchResults(key) end
		end,
		events = { ITEM_SEARCH_RESULTS_UPDATED = On, ITEM_SEARCH_RESULTS_ADDED = On },
		fail = function() Settle(variant, nil) end,
	})
end

-- Checks every variant in the bags not checked this visit (all of them when `again`).
function S.Check(again)
	if not Queue.IsOpen() or not AH.GetItemKeyFromItem then return end
	if again then
		Queue.Drop("sell")
		wipe(live)
		wipe(failed)
		wipe(asking)
	end
	local asked = 0
	for _, row in ipairs(rows) do
		local v = row.variant
		if v and not live[v] and not asking[v] and not failed[v] and row.worth and row.worth.worth then
			local ok, location = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, row.bag, row.slot)
			local ok2, key = false, nil
			if ok and location then ok2, key = pcall(AH.GetItemKeyFromItem, location) end
			if ok2 and key then
				asked = asked + 1
				Ask(key, v, 1)
			end
		end
	end
	-- Only news is said: the tab checks again on every change.
	if asked > 0 or again then
		for _, row in ipairs(rows) do Judge(row) end
		Changed()
	end
end

-- What is listed now of a variant, once checked this visit.
function S.Live(variant) return variant and live[variant] or nil end

function S.Checking() return Queue.Count("sell") > 0 end

---------------------------------------------------------------------------------------------
-- Posting
---------------------------------------------------------------------------------------------

local function SlotKey(row) return row.bag .. ":" .. row.slot end

function S.Sent(row)
	local t = sentAt[SlotKey(row)]
	return t ~= nil and GetTime() - t < SENT_SECONDS
end

-- Can this row be posted from here? (false, why) when not.
function S.CanPost(row)
	if not AH or not AH.PostItem then return false, "This client can't post from here." end
	if not Queue.IsOpen() then return false, "Open the auction house first." end
	if S.Sent(row) then return false, "Posted." end
	local a = row.advice
	if not a or a.verdict ~= "post" or not a.price then return false, nil end
	return true
end

-- From a click: posts the piece at its advised price. True if it was sent. The post must be
-- the first thing the click does (the game takes it only from a click).
function S.Post(row)
	local location = ItemLocation:CreateFromBagAndSlot(row.bag, row.slot)
	if not C_Item.DoesItemExist(location) or C_Container.GetContainerItemLink(row.bag, row.slot) ~= row.link then
		ns.Print("The bags changed: try again.")
		S.Rebuild()
		return false
	end
	if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
		ns.Print("The auction house is busy: try again in a moment.")
		return false
	end
	AH.PostItem(location, ns.db.sell.duration, 1, nil, row.advice.price)
	sentAt[SlotKey(row)] = GetTime()
	local v = row.variant and live[row.variant]
	if v then v.own = (v.own or 0) + 1 end
	Changed()
	return true
end

---------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------

-- The list is only read at the auction house.
ns.On("BAG_UPDATE_DELAYED", function() if Queue.IsOpen() then S.Rebuild() end end)
ns.On("AUCTION_HOUSE_SHOW", function() S.Rebuild() end)
ns.Listen("AH_CLOSED", function()
	S.Rebuild.cancel()
	wipe(live)
	wipe(failed)
	wipe(asking)
	wipe(rows)
end)
