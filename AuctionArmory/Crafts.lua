-- AuctionArmory: Crafts
-- Gear the character can make with its professions, listed beside what the auction house
-- sells. The crafting knowledge comes from a crafter: a separate addon (AuctionArmory_
-- Professions) that hands itself over with AuctionArmory.RegisterCrafter. AuctionArmory
-- prices the materials (one browse of their classes, after the gear browse), scores the gear
-- with the scorer, and makes offers of it whose buyout is what crafting it costs.
--
-- What a crafter gives (required unless marked optional):
--   label
--   Wanted(card)            the items whose auction-house price it needs: { [itemID] = true }
--   Crafts(card, prices)    prices = lowest auction-house price of one, by item. A list of
--                           { itemID, profession, cost = copper, or nil with why = "price" |
--                             "skill" | "recipe", recipe = { itemID, each, from },
--                             known = { itemID } optional: the recipe is known (itemID:
--                               the recipe item that teaches it; nil for a trainer's),
--                             buy = { { itemID, count, each, total, from }, ... },
--                             make = { { itemID, count }, ... } }
--                           (from: "auction", "vendor"; make: materials to make first)
--   Forget(key)             optional: a character was forgotten
-- and tells AuctionArmory when what it knows changed (CraftsChanged). It asks for the played
-- character's key with PlayerKey.

local _, ns = ...
local C = {}
ns.Crafts = C

local AH = C_AuctionHouse
local API = _G.AuctionArmory
local WEAPON_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Weapon or 2
local ARMOR_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Armor or 4

local crafter
local version = 0          -- goes up when the crafter's knowledge or the prices change
local prices = {}          -- itemID -> lowest price of one on the auction house
local priced = {}          -- item classes the prices cover
local phase = "idle"       -- "idle" | "browse" | "done"
local rowsRead = 0
local cache                -- { sig, offers, blocked }
local leftOut = {}         -- why -> how many crafts that would be upgrades can't be had

---------------------------------------------------------------------------------------------
-- The public interface a crafter uses
---------------------------------------------------------------------------------------------

function API.RegisterCrafter(c)
	if type(c) ~= "table" or crafter then return false end
	crafter = c
	return true
end

function API.CraftsChanged()
	version = version + 1
	cache = nil
	ns.Send("CRAFTS_CHANGED")
end

function API.PlayerKey() return ns.Roster.MyKey() end

local reported = {}
local function Call(name, ...)
	local fn = crafter and crafter[name]
	if type(fn) ~= "function" then return nil end
	local ok, a, b = pcall(fn, ...)
	if ok then return a, b end
	if not reported[name] then
		reported[name] = true
		local handler = geterrorhandler and geterrorhandler()
		if handler then handler(a) end
	end
	return nil
end

function C.Has() return crafter ~= nil end
function C.Forget(key) Call("Forget", key) end

---------------------------------------------------------------------------------------------
-- Pricing the materials: one browse of their item classes
---------------------------------------------------------------------------------------------

-- The item classes the card's materials and recipes are in (not gear: the gear browse is
-- the gear scan's), as a sorted list.
local function ClassesFor(card)
	local wanted = card and Call("Wanted", card)
	local set = {}
	for id in pairs(type(wanted) == "table" and wanted or {}) do
		local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(id)
		if classID and classID ~= WEAPON_CLASS and classID ~= ARMOR_CLASS then set[classID] = true end
	end
	local list = {}
	for classID in pairs(set) do list[#list + 1] = classID end
	table.sort(list)
	return list
end

-- Do the prices read cover what the card's crafts need?
function C.Covers(card)
	if not crafter then return true end
	for _, classID in ipairs(ClassesFor(card)) do
		if not priced[classID] then return false end
	end
	return true
end

local function Changed()
	version = version + 1
	cache = nil
	ns.Send("CRAFTS_CHANGED")
end

local counted = {}
local function AddRows(results)
	for _, r in ipairs(results or {}) do
		local key = r.itemKey
		local id = key and key.itemID
		if id and r.minPrice and r.minPrice > 0 and (not prices[id] or r.minPrice < prices[id]) then
			prices[id] = r.minPrice
		end
		local text = key and ns.Queue.KeyText(key)
		if text and not counted[text] then
			counted[text] = true
			rowsRead = rowsRead + 1
		end
	end
end

local function Done(classes)
	if phase ~= "browse" then return end
	phase = "done"
	for _, classID in ipairs(classes) do priced[classID] = true end
	Changed()
end

-- Starts the browse for the card's materials. The gear scan calls it once its own browse is
-- done: a browse replaces the one before, so the two never run side by side.
function C.Price(card)
	if not crafter or not ns.Queue.IsOpen() or not card then return false end
	local classes = ClassesFor(card)
	ns.Queue.Drop("mats")
	if #classes == 0 then
		phase = "done"
		Changed()
		return true
	end
	phase = "browse"
	prices, priced, rowsRead, counted = {}, {}, 0, {}
	local filters = {}
	for _, classID in ipairs(classes) do filters[#filters + 1] = { classID = classID } end
	local quality = Enum.AuctionHouseFilter

	-- Reads the whole browse each time (rows seen before change nothing), like the
	-- consumables scan, then asks for more until the server has sent everything.
	local function Page()
		AddRows(AH.GetBrowseResults())
		ns.Send("SCAN_CHANGED")
		if AH.HasFullBrowseResults() then
			Done(classes)
		else
			ns.Queue.Push({
				tag = "mats",
				send = function() AH.RequestMoreBrowseResults() end,
				events = {
					AUCTION_HOUSE_BROWSE_RESULTS_ADDED = function(added)
						AddRows(added)
						return Page()
					end,
					AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = function() return Page() end,
				},
				fail = function() Done(classes) end,
			})
		end
		return true
	end

	ns.Queue.Push({
		tag = "mats",
		send = function()
			AH.SendBrowseQuery({
				searchString = "",
				sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } },
				filters = { quality.PoorQuality, quality.CommonQuality, quality.UncommonQuality,
					quality.RareQuality, quality.EpicQuality, quality.LegendaryQuality, quality.ArtifactQuality },
				itemClassFilters = filters,
			})
		end,
		events = {
			AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = Page,
			AUCTION_HOUSE_BROWSE_FAILURE = function()
				Done(classes)
				return true
			end,
		},
		fail = function() Done(classes) end,
	})
	ns.Send("SCAN_CHANGED")
	return true
end

function C.Running() return phase == "browse" end

function C.Status()
	if phase == "browse" then return ("Pricing materials… %d items"):format(rowsRead) end
	return nil
end

---------------------------------------------------------------------------------------------
-- Offers
---------------------------------------------------------------------------------------------

local function ItemLink(id)
	local _, link = C_Item.GetItemInfo(id)
	return link
end

-- Items still loading: the list is built again when they come, or now and then for a while
-- (an item the client never loads must not rebuild the list forever).
local RETRIES = 20
local retries, retrySig = 0, nil
local Rebuild = ns.Debounce(0.5, function()
	cache = nil
	ns.Send("CRAFTS_CHANGED")
end)
local function Reload()
	if retries >= RETRIES then return end
	retries = retries + 1
	Rebuild()
end

-- The craft as an offer, scored for the card on the scale. nil when it can't be worn (or
-- not yet: its data is still loading, and the list is built again when it comes).
local function OfferOf(entry, card, scale, isMe)
	local id = entry.itemID
	local link = ItemLink(id)
	if not link then
		ns.WhenItemLoaded(id, function() Reload() end)
		return nil
	end
	local facts = ns.Gear.Facts(link)
	if not facts then
		ns.WhenItemLoaded(id, function() Reload() end)
		return nil
	end
	if not ns.Compare.Handles(facts.equipLoc) then return nil end
	if facts.reqLevel > (card.level or 0) then return nil end
	if ns.Roster.Wields(card, facts.classID, facts.subClassID) == "no" then return nil end
	local verdict = ns.Usable.Judge(link, card, isMe)
	if verdict == nil then
		Reload()
		return nil
	end
	if verdict ~= "now" and verdict ~= "untrained" then return nil end
	local score = ns.Scorer.ItemValue(link, scale)
	if score == nil then
		ns.WhenItemLoaded(id, function() Reload() end)
		return nil
	end
	return {
		id = "craft:" .. id, craft = entry, priceKnown = true,
		link = link, itemID = id, name = facts.name, quality = facts.quality, icon = facts.icon,
		equipLoc = facts.equipLoc, classID = facts.classID, subClassID = facts.subClassID,
		reqLevel = facts.reqLevel, itemLevel = facts.itemLevel, sell = facts.sell, unique = facts.unique,
		score = score, usable = verdict, buyout = entry.cost,
	}
end

-- The crafts for the card on the scale: offers (with a cost) and blocked ones (without:
-- offer.craft.why says why). Both empty until the materials are priced.
function C.Offers(card, scale)
	if not crafter or not card or not scale or phase ~= "done" then return {}, {} end
	local sig = table.concat({ card.key, tostring(scale), version, card.level or 0 }, "|")
	if cache and cache.sig == sig then return cache.offers, cache.blocked end
	if sig ~= retrySig then retrySig, retries = sig, 0 end
	local isMe = ns.Roster.IsMe(card)
	local offers, blocked = {}, {}
	local list = Call("Crafts", card, prices)
	for _, entry in ipairs(type(list) == "table" and list or {}) do
		local offer = OfferOf(entry, card, scale, isMe)
		if offer then
			if entry.cost then offers[#offers + 1] = offer else blocked[#blocked + 1] = offer end
		end
	end
	cache = { sig = sig, offers = offers, blocked = blocked }
	return offers, blocked
end

-- How many crafts that would be upgrades can't be had, by why (Scan.Offers counts them).
function C.SetLeftOut(counts) leftOut = counts or {} end
function C.LeftOut() return leftOut end

ns.Listen("CRAFTS_CHANGED", function() if ns.Scan then ns.Scan.InvalidateOffers() end end)
ns.Listen("AH_CLOSED", function()
	if phase == "browse" then
		phase = next(prices) and "done" or "idle"
		Changed()
	end
end)
