-- AuctionArmory: Scan
-- Gear scan steps 1-2: browse all weapons and armor (one row per item and variant, at its
-- lowest price), then score every row from a real auction's link. Rows that can beat the
-- worn gear become candidates (offers); Prices does step 3. Also slow-loading rows and the
-- scan statistics.

local _, ns = ...
local S = {}
ns.Scan = S

local AH = C_AuctionHouse
local Compare = ns.Compare

local WEAPON_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Weapon or 2
local ARMOR_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Armor or 4
local FRAME_BUDGET_MS = 8         -- scoring runs a few milliseconds per frame
local SAMPLE_WAIT = 4             -- seconds a row waits for a sample link
local MANY_PENDING = 0.1          -- this share of rows still loading means the client is busy
local WAIT_LIMIT = 30             -- seconds the scan waits for the client at most
local STATUS_EVERY = 0.25         -- seconds between status updates while scoring
-- The level-sorted browse stops early after this many rows in a row above the character's
-- level, once it has read this many rows, while the order holds (see CanStopEarly).
local EARLY_RUN = 100
local EARLY_MIN_ROWS = 200
local EARLY_INVERSIONS = 0.02     -- share of rows arriving out of level order that is tolerated
local BROKEN_RUN = 20             -- a wearable row after this many above-level rows: no early stop
local STATS_KEPT = 20

local run = {
	phase = "idle",   -- "idle" | "browse" | "score" | "wait" | "done"
	rows = {}, order = {},
	byItem = {},      -- itemID -> { row, ... } for rows waiting on that item
}

---------------------------------------------------------------------------------------------
-- Status
---------------------------------------------------------------------------------------------

local function Count(n)
	if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
	return tostring(n)
end

function S.Phase() return run.phase end
function S.Running() return run.phase == "browse" or run.phase == "score" or run.phase == "wait" end
function S.HasResults() return run.phase == "done" or run.phase == "wait" end
function S.Who() return run.card, run.scale end
function S.Floor() return run.floor end

function S.Status()
	local p = run.phase
	if p == "browse" then return "Searching the auction house… " .. Count(#run.order) .. " items" end
	if p == "score" then return ("Scoring %s of %s items…"):format(Count(run.scored or 0), Count(#run.order)) end
	if p == "wait" then
		return ("Waiting for the game to load %s items…"):format(Count(run.pending or 0))
	end
	return nil
end

local function Changed() ns.Send("SCAN_CHANGED") end

---------------------------------------------------------------------------------------------
-- Statistics
---------------------------------------------------------------------------------------------

local function Clock() return debugprofilestop() / 1000 end

-- The run's statistics go into the saved list when it starts; later steps add to them.
local function SaveStats(st)
	local list = ns.char.scans
	list[#list + 1] = st
	while #list > STATS_KEPT do table.remove(list, 1) end
end

function S.Stats() return run.stats end

---------------------------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------------------------

local function Wait(row, itemID)
	local set = run.byItem[itemID]
	if not set then
		set = {}
		run.byItem[itemID] = set
	end
	set[row] = true
end

-- Judges one row: "drop", "ready", or "pending" (waiting for the client).
local function Evaluate(row)
	local key = row.key
	local itemID = key.itemID
	if row.permanent then return "drop" end
	local _, _, _, equipLoc, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
	if not equipLoc or (classID ~= WEAPON_CLASS and classID ~= ARMOR_CLASS) or not Compare.Handles(equipLoc) then
		row.permanent = true
		return "drop"
	end
	-- An item that stacks is sold by the piece out of one pile: nothing for this list.
	if (C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(itemID) or 1) > 1 then
		row.permanent = true
		return "drop"
	end

	-- What the character can never wear now goes before anything is loaded or asked for:
	-- above its level, or a kind it can't learn (plate for a shaman). Not for good: after a
	-- level up the row is judged again.
	local card = run.card
	if row.reqLevel and row.reqLevel > (card.level or 0) then return "drop" end
	if ns.Roster.Wields(card, classID, subClassID) == "no" then return "drop" end

	-- The link of one real auction: the item as it is for sale, "of the Tiger" and all.
	if not row.link then
		local link = AH.GetItemKeySampleLink and AH.GetItemKeySampleLink(key)
		-- The game gives no sample for a variant ("of the Tiger"): its link is built from the
		-- bonus its suffix is on.
		local built = not link and ns.Gear.VariantString(itemID, key.itemSuffix)
		if built then
			link = select(2, C_Item.GetItemInfo(built))
			if not link then
				ns.WhenItemLoaded(itemID)
				Wait(row, itemID)
				row.why = "item (variant)"
				return "pending"
			end
		end
		if not link then
			Wait(row, itemID)
			row.why = (key.itemSuffix or 0) ~= 0 and "sample (variant)" or "sample"
			if not row.askedAt then
				row.askedAt = GetTime()
				if AH.GetItemKeyInfo then AH.GetItemKeyInfo(key) end
				return "pending"
			end
			-- No sample came: an item without variants reads the same from its plain link.
			if GetTime() - row.askedAt < SAMPLE_WAIT or (key.itemSuffix or 0) ~= 0 then return "pending" end
			link = select(2, C_Item.GetItemInfo(itemID))
			if not link then
				ns.WhenItemLoaded(itemID)
				Wait(row, itemID)
				row.why = "item"
				return "pending"
			end
		end
		row.link = link
	end

	local facts = row.facts or ns.Gear.Facts(row.link)
	if not facts then
		Wait(row, itemID)
		row.why = "facts"
		return "pending"
	end
	row.facts = facts
	if facts.reqLevel > (card.level or 0) then return "drop" end
	local verdict = ns.Usable.Judge(row.link, card)
	if verdict == nil then
		Wait(row, itemID)
		row.why = "usable"
		return "pending"
	end
	if verdict ~= "now" and verdict ~= "untrained" then return "drop" end
	local score = ns.Scorer.ItemValue(row.link, run.scale)
	if score == nil then
		Wait(row, itemID)
		row.why = "score"
		return "pending"
	end
	row.score, row.verdict = score, verdict
	return "ready"
end

-- The row as an offer. Prices fill in buyout, priceKnown and auctionID.
local function OfferOf(row)
	local o = row.offer
	if not o then
		o = { id = row.id, key = row.key, row = row }
		row.offer = o
	end
	local f = row.facts
	o.link, o.itemID, o.name, o.quality, o.icon = row.link, f.itemID, f.name, f.quality, f.icon
	o.equipLoc, o.classID, o.subClassID = f.equipLoc, f.classID, f.subClassID
	o.reqLevel, o.itemLevel, o.sell, o.unique = f.reqLevel, f.itemLevel, f.sell, f.unique
	o.score, o.usable = row.score, row.verdict
	if not o.priceKnown then o.buyout = row.minPrice end
	return o
end

local function Settle(row, state)
	row.state = state
	if state == "ready" then OfferOf(row) end
end

---------------------------------------------------------------------------------------------
-- Step 2: scoring, a few milliseconds per frame
---------------------------------------------------------------------------------------------

local worker = CreateFrame("Frame")
worker:Hide()
local cursor = 1
local waitStarted, waitBest
local said = 0   -- when the status line last heard how far scoring is

local FinishScoring

worker:SetScript("OnUpdate", function()
	local start = debugprofilestop()
	while cursor <= #run.order do
		local row = run.rows[run.order[cursor]]
		if row.state ~= "ready" and row.state ~= "drop" then Settle(row, Evaluate(row)) end
		cursor = cursor + 1
		run.scored = cursor - 1
		if debugprofilestop() - start > FRAME_BUDGET_MS then
			if run.phase == "score" and GetTime() - said > STATUS_EVERY then
				said = GetTime()
				Changed()
			end
			return
		end
	end
	worker:Hide()
	FinishScoring()
end)

local function PendingRows()
	local n = 0
	for _, id in ipairs(run.order) do
		if run.rows[id].state == "pending" then n = n + 1 end
	end
	return n
end

local function Score(fromStart)
	if fromStart then cursor = 1 end
	run.phase = run.phase == "wait" and "wait" or "score"
	worker:Show()
	Changed()
end

-- What the rows still loading wait for, for the statistics: reason -> count, and a few of each
-- as "itemID:suffix" (+ when the game has the item key's info, - when it hasn't).
local function WaitReasons()
	local counts, samples = {}, {}
	for _, id in ipairs(run.order) do
		local row = run.rows[id]
		if row.state == "pending" then
			local why = row.why or "?"
			counts[why] = (counts[why] or 0) + 1
			local list = samples[why] or {}
			samples[why] = list
			if #list < 8 then
				local known = AH.GetItemKeyInfo and AH.GetItemKeyInfo(row.key) and "+" or "-"
				list[#list + 1] = ("%d:%d%s"):format(row.key.itemID, row.key.itemSuffix or 0, known)
			end
		end
	end
	for why, list in pairs(samples) do samples[why] = table.concat(list, " ") end
	return counts, samples
end

-- After a pass: many rows still loading means the client is busy after a patch; the scan
-- waits and says so. A few are read in the background while prices are checked.
function FinishScoring()
	run.pending = PendingRows()
	local many = run.pending > math.max(20, #run.order * MANY_PENDING)
	if many then
		if run.phase ~= "wait" then
			run.phase = "wait"
			waitStarted, waitBest = GetTime(), run.pending
		end
		if run.pending < waitBest then waitStarted, waitBest = GetTime(), run.pending end
		if GetTime() - waitStarted < WAIT_LIMIT then
			C_Timer.After(1, function()
				if run.phase == "wait" then Score(true) end
			end)
			Changed()
			ns.Send("OFFERS_CHANGED")
			return
		end
	end
	if run.stats and not run.stats.score then
		run.stats.score = Clock() - run.stats.scoreStart
		run.stats.pending = run.pending
		run.stats.rows = #run.order
		run.stats.waits, run.stats.waitSamples = WaitReasons()
	end
	run.phase = "done"
	S.InvalidateOffers()
	Changed()
	ns.Send("SCAN_SCORED")
end

-- A straggler's data arrived: read its rows again.
local function Straggler(itemID)
	local list = run.byItem[itemID]
	if not list then return end
	run.byItem[itemID] = nil
	if run.phase ~= "done" then return end
	local any = false
	for row in pairs(list) do
		if row.state == "pending" then
			Settle(row, Evaluate(row))
			if row.state == "ready" then any = true end
		end
	end
	if any then S.InvalidateOffers() end
end
local stragglerIDs = {}
local StragglersSoon = ns.Debounce(0.3, function()
	local ids = stragglerIDs
	stragglerIDs = {}
	for id in pairs(ids) do Straggler(id) end
end)
local function Arrived(itemID)
	if not itemID or not run.byItem[itemID] then return end
	if run.phase == "done" then
		stragglerIDs[itemID] = true
		StragglersSoon()
	end
end
ns.Listen("ITEM_LOADED", Arrived)
ns.On("ITEM_KEY_ITEM_INFO_RECEIVED", function(_, itemID) Arrived(itemID) end)

-- Rows still waiting for the client get another look now and then while the list is up.
C_Timer.NewTicker(3, function()
	if run.phase ~= "done" then return end
	local any = false
	for itemID in pairs(run.byItem) do
		stragglerIDs[itemID] = true
		any = true
	end
	if any then StragglersSoon() end
end)

---------------------------------------------------------------------------------------------
-- Step 1: browse
---------------------------------------------------------------------------------------------

-- The kinds of gear the card's character can wear, now or once trained: weapons of every
-- kind its class can learn (and the miscellaneous ones and fishing poles), rings, necks,
-- trinkets, held items and cloth (which every cloak is), the armor it has learned, and its
-- class's relics. Returns the set ("class:subclass" -> true) and the browse filters.
local function Kinds(card)
	local set, filters = {}, {}
	local function Ask(classID, sub)
		local k = classID .. ":" .. sub
		if set[k] then return end
		set[k] = true
		filters[#filters + 1] = { classID = classID, subClassID = sub }
	end
	for sub in pairs(ns.Roster.WEAPONS) do
		if ns.Roster.Wields(card, WEAPON_CLASS, sub) ~= "no" then Ask(WEAPON_CLASS, sub) end
	end
	Ask(WEAPON_CLASS, 14)
	Ask(WEAPON_CLASS, 20)
	Ask(ARMOR_CLASS, 0)
	Ask(ARMOR_CLASS, 1)
	for _, sub in ipairs({ 2, 3, 4, 6 }) do
		if ns.Roster.Wields(card, ARMOR_CLASS, sub) == "yes" then Ask(ARMOR_CLASS, sub) end
	end
	for sub, class in pairs(ns.Roster.RELICS) do
		if class == card.class then Ask(ARMOR_CLASS, sub) end
	end
	table.sort(filters, function(a, b)
		if a.classID ~= b.classID then return a.classID < b.classID end
		return a.subClassID < b.subClassID
	end)
	return set, filters
end

-- The lowest level "gear at most N levels below" asks for, or nil.
local function FloorOf(card) return ns.Roster.Floor(card) end

-- Rows arrive sorted by the level they ask for. Notes the order as they come, to know
-- whether the browse may stop once it is past the character's level.
local function Track(level, key)
	local o = run.sorted
	-- Item level too, to see which of the two the server's "level" sort follows.
	local ilvl = key.itemLevel
	if ilvl and o.lastIlvl and ilvl < o.lastIlvl then o.ilvlInversions = o.ilvlInversions + 1 end
	o.lastIlvl = ilvl or o.lastIlvl
	if not level then   -- unknown: neither extends nor breaks a run
		o.unknown = o.unknown + 1
		return
	end
	o.count = o.count + 1
	if o.last and level < o.last then o.inversions = o.inversions + 1 end
	o.last = level
	if level > (run.card.level or 0) then
		o.above = o.above + 1
	else
		-- A row the character can wear after a run above its level: the order can't be
		-- trusted, and this browse reads to the end. The first such row is kept for the
		-- saved statistics.
		if o.above >= BROKEN_RUN then
			o.broken = true
			o.breaks = o.breaks + 1
			o.firstBreak = o.firstBreak or { row = #run.order, item = key.itemID, level = level,
				ilvl = ilvl, after = o.above, before = o.aboveLevel }
		end
		o.above = 0
	end
	if level > (run.card.level or 0) then o.aboveLevel = level end
end

-- The browse may stop only if the rows really come in level order and a long unbroken
-- run of them is already above the character's level.
local function CanStopEarly()
	local o = run.sorted
	return AH.GetItemKeyRequiredLevel ~= nil and not o.broken
		and o.above >= EARLY_RUN and o.count >= EARLY_MIN_ROWS
		and o.inversions <= o.count * EARLY_INVERSIONS
end

local function AddRow(result)
	local key = result.itemKey
	if not key then return end
	local id = ns.Queue.KeyText(key)
	local row = run.rows[id]
	if row then
		if result.minPrice and result.minPrice < row.minPrice then row.minPrice = result.minPrice end
		return
	end
	local level = AH.GetItemKeyRequiredLevel and AH.GetItemKeyRequiredLevel(key) or nil
	if level then level = math.max(level, 1) end   -- no requirement is level 1
	row = { id = id, key = key, minPrice = result.minPrice or 0, quantity = result.totalQuantity or 0,
		state = "new", own = result.containsOwnerItem, reqLevel = level }
	run.rows[id] = row
	run.order[#run.order + 1] = id
	Track(level, key)
	-- A row of a kind not asked for: the server didn't apply the filter (counted only).
	local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(key.itemID)
	if classID and subClassID and run.kinds and not run.kinds[classID .. ":" .. subClassID] then
		run.stats.unasked = (run.stats.unasked or 0) + 1
	end
end

local function Query()
	local filter = Enum.AuctionHouseFilter
	local query = {
		searchString = "",
		-- Sorted by level, the rows the character can wear come first (see CanStopEarly).
		sorts = {
			{ sortOrder = Enum.AuctionHouseSortOrder.Level, reverseSort = false },
			{ sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false },
		},
		filters = {
			filter.PoorQuality, filter.CommonQuality, filter.UncommonQuality, filter.RareQuality,
			filter.EpicQuality, filter.LegendaryQuality, filter.ArtifactQuality,
		},
		itemClassFilters = run.kindFilters,
	}
	-- With "gear at most N levels below", gear below that level is not asked for.
	if run.floor and run.floor > 1 then query.minLevel, query.maxLevel = run.floor, 0 end
	return query
end

local BrowseDone, More

-- After each page: done, stop early, or ask for the next.
local function PageRead()
	Changed()
	if AH.HasFullBrowseResults() then
		BrowseDone()
	elseif CanStopEarly() then
		run.ceiling = run.card.level or 0
		run.stats.early = true
		BrowseDone()
	else
		More()
	end
	return true
end

function More()
	ns.Queue.Push({
		tag = "scan",
		send = function() AH.RequestMoreBrowseResults() end,
		events = {
			AUCTION_HOUSE_BROWSE_RESULTS_ADDED = function(added)
				for _, r in ipairs(added or AH.GetBrowseResults() or {}) do AddRow(r) end
				return PageRead()
			end,
			AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = function()
				for _, r in ipairs(AH.GetBrowseResults() or {}) do AddRow(r) end
				return PageRead()
			end,
		},
		fail = function() BrowseDone() end,
	})
end

function BrowseDone()
	if run.phase ~= "browse" then return end
	local st = run.stats
	st.browse = Clock() - st.start
	st.scoreStart = Clock()
	st.browsed = #run.order
	st.inversions = run.sorted.inversions
	st.orderBroken = run.sorted.broken or nil
	st.breaks = run.sorted.breaks > 0 and run.sorted.breaks or nil
	st.firstBreak = run.sorted.firstBreak
	st.ilvlInversions = run.sorted.ilvlInversions
	st.unknownLevel = run.sorted.unknown > 0 and run.sorted.unknown or nil
	st.early = st.early or false
	Score(true)
	-- The materials of what the character can craft are priced next: a browse replaces the
	-- one before, so it waits until this one is read.
	ns.Crafts.Price(run.card)
end

-- Do the rows read so far cover this character? Not when the browse stopped below its
-- level, didn't ask for a kind it wears, or started above its level floor.
function S.Covers(card)
	if not run.card or not card then return false end
	if run.ceiling and (card.level or 0) > run.ceiling then return false end
	if run.kinds then
		for k in pairs((Kinds(card))) do
			if not run.kinds[k] then return false end
		end
	end
	local floor = FloorOf(card)
	if run.floor and (not floor or floor < run.floor) then return false end
	return true
end

-- Starts a scan for the card's character on a scale.
function S.Start(card, scale)
	if not ns.Queue.IsOpen() or not card or not scale or not ns.Scorer.Ready() then return false end
	ns.Queue.Drop("scan")
	ns.Queue.Drop("price")
	ns.Queue.Drop("mats")
	worker:Hide()
	local kinds, kindFilters = Kinds(card)
	run = {
		phase = "browse", rows = {}, order = {}, byItem = {},
		card = card, scale = scale,
		floor = FloorOf(card), kinds = kinds, kindFilters = kindFilters,
		sorted = { count = 0, inversions = 0, above = 0, breaks = 0, ilvlInversions = 0, unknown = 0 },
		stats = { at = time(), who = card.key, scale = scale, start = Clock(), lookups = 0, skipped = 0 },
	}
	run.stats.floor = run.floor
	SaveStats(run.stats)
	S.InvalidateOffers()
	ns.Queue.Push({
		tag = "scan",
		send = function() AH.SendBrowseQuery(Query()) end,
		events = {
			AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = function()
				for _, r in ipairs(AH.GetBrowseResults() or {}) do AddRow(r) end
				return PageRead()
			end,
			AUCTION_HOUSE_BROWSE_FAILURE = function()
				run.phase = "idle"
				Changed()
				return true
			end,
		},
		fail = function()
			if run.phase == "browse" then
				if #run.order > 0 then BrowseDone() else run.phase = "idle"; Changed() end
			end
		end,
	})
	Changed()
	return true
end

-- Scores the rows already read again: for another scale, or after the character or the
-- scales changed. No new search.
function S.Rescore(card, scale)
	if run.phase == "idle" or run.phase == "browse" then return false end
	run.card, run.scale = card, scale
	run.byItem = {}
	for _, id in ipairs(run.order) do
		local row = run.rows[id]
		if not row.permanent then
			row.state = "new"
			row.score, row.verdict = nil, nil
		end
	end
	run.stats = { at = time(), who = card.key, scale = scale, start = Clock(), scoreStart = Clock(),
		browse = 0, lookups = 0, skipped = 0, rescore = true }
	SaveStats(run.stats)
	run.phase = "score"
	Score(true)
	-- New recipes may need materials the last pricing didn't read.
	if not ns.Crafts.Running() and not ns.Crafts.Covers(card) then ns.Crafts.Price(card) end
	return true
end

---------------------------------------------------------------------------------------------
-- Offers
---------------------------------------------------------------------------------------------

local offers

function S.InvalidateOffers()
	offers = nil
	ns.Send("OFFERS_CHANGED")
end

local function BeatsWorn(snap, offer)
	for _, p in ipairs(Compare.Placements(snap, offer)) do
		if Compare.IsUpgrade(p) then return true end
	end
	return false
end

-- The candidates: offers that can beat the worn gear somewhere, the auction house's and
-- what the character can craft (Crafts). nil before a scan.
function S.Offers()
	if offers then return offers end
	if run.phase ~= "done" and run.phase ~= "wait" then return nil end
	local snap = ns.Gear.Snapshot(run.card, run.scale)
	if not snap then return nil end
	offers = {}
	for _, id in ipairs(run.order) do
		local row = run.rows[id]
		if row.state == "ready" and row.offer and not row.offer.gone and BeatsWorn(snap, row.offer) then
			offers[#offers + 1] = row.offer
		end
	end
	if run.stats and not run.stats.candidates then run.stats.candidates = #offers end
	-- Crafts that would be upgrades: listed when they can be had, counted when they can't.
	local crafted, blocked = ns.Crafts.Offers(run.card, run.scale)
	for _, offer in ipairs(crafted) do
		if BeatsWorn(snap, offer) then offers[#offers + 1] = offer end
	end
	local leftOut = {}
	for _, offer in ipairs(blocked) do
		if BeatsWorn(snap, offer) then
			local why = offer.craft.why or "recipe"
			leftOut[why] = (leftOut[why] or 0) + 1
		end
	end
	ns.Crafts.SetLeftOut(leftOut)
	return offers
end

-- Every scored row that can be worn, upgrade or not (the simulated best set tries the ones with
-- hit, set pieces and the like, and those for the hands).
function S.Ready()
	local out = {}
	for _, id in ipairs(run.order) do
		local row = run.rows[id]
		if row.state == "ready" and row.offer and not row.offer.gone then out[#out + 1] = row.offer end
	end
	return out
end

-- Prices: the verify step is timed into the same statistics.
function S.NoteVerify(seconds, lookups, skipped)
	local st = run.stats
	if not st then return end
	st.verify = (st.verify or 0) + seconds
	st.lookups = (st.lookups or 0) + (lookups or 0)
	st.skipped = skipped or st.skipped
end

ns.Listen("GEAR_CHANGED", function()
	if offers then S.InvalidateOffers() end
end)
ns.Listen("AH_CLOSED", function()
	if run.phase == "browse" then run.phase = "idle" end
	if run.phase == "score" or run.phase == "wait" then
		worker:Hide()
		run.phase = "done"
		S.InvalidateOffers()
	end
	Changed()
end)
