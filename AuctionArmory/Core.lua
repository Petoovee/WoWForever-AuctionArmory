-- AuctionArmory: Core
-- The namespace, saved-data defaults, isolated event dispatch, messages between files,
-- debounce, waiting for the client to load an item, and number text.

local ADDON, ns = ...

ns.ADDON = ADDON
ns.TITLE = "AuctionArmory"

---------------------------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------------------------

local ACCOUNT_DEFAULTS = {
	version = 3,
	targetFps = 59,     -- the frame rate kept while working over frames (Settings)
	cards = {},         -- each character's card, by full name (Roster)
	bought = {},        -- gear bought here and not yet worn (Bought)
	upgrades = {        -- the buyer's filters on the Upgrades tab
		afford = false,
		topOn = false, topN = 3,
		hideWorse = false,
		levelsOn = true, levels = 5,   -- gear at most N levels below the character's own
		collapsed = {},
	},
	budget = {          -- the strip under the Upgrades list
		on = false,
		buyout = nil,   -- copper; nil is all the gold you have
		net = nil,      -- copper; nil is no limit
		simulate = false,   -- score whole outfits, for a scorer that can (Settings)
	},
	consumables = {
		afford = false,
		best = true,    -- one row per kind, its best, and nothing of no use
		all = false,    -- also what has no score
		collapsed = {},
	},
}

local CHAR_DEFAULTS = {
	version = 1,
	scans = {},         -- statistics of the last scans, newest last (Scan)
}

-- Fills in what `into` lacks from `defaults`, recursing into tables. Never overwrites.
local function Fill(into, defaults)
	for k, v in pairs(defaults) do
		if into[k] == nil then
			if type(v) == "table" then
				into[k] = {}
				Fill(into[k], v)
			else
				into[k] = v
			end
		elseif type(v) == "table" and type(into[k]) == "table" then
			Fill(into[k], v)
		end
	end
	return into
end
ns.Fill = Fill

---------------------------------------------------------------------------------------------
-- Error isolation
---------------------------------------------------------------------------------------------

local function Report(err)
	local handler = geterrorhandler and geterrorhandler()
	if handler then handler(err) else print(err) end
	return err
end

-- WoW's xpcall passes extra arguments on; plain Lua 5.1's does not.
local xpcallPassesArgs = select(2, xpcall(function(a) return a end, Report, true)) == true

-- Calls fn(...) so that an error in it is reported and goes no further.
local function Safe(fn, ...)
	if xpcallPassesArgs then
		return xpcall(fn, Report, ...)
	end
	local n, args = select("#", ...), { ... }
	return xpcall(function() return fn(unpack(args, 1, n)) end, Report)
end
ns.Safe = Safe

---------------------------------------------------------------------------------------------
-- Work over frames, kept to a frame rate
---------------------------------------------------------------------------------------------
-- Scoring, the consumable scan and the simulated best set work a slice a frame. The slice is
-- what is left of a frame at the target frame rate (Settings) once the game's own part of a
-- frame is taken off: a frame's time less the work done in it, measured on the last frame
-- with work. GetTime() holds one value per frame. At least MIN_SLICE_MS, so the work goes on
-- when the game alone is slower than the target.

local MIN_SLICE_MS = 2
local frame = { at = nil, spent = 0, game = 8 }   -- this frame's start, work in it, the game's part

local function ThisFrame()
	local now = GetTime()
	if frame.at ~= now then
		-- Frames without work in between say nothing of one frame's cost.
		if frame.at and now - frame.at < 0.25 then
			frame.game = math.max(0, (now - frame.at) * 1000 - frame.spent)
		end
		frame.at, frame.spent = now, 0
	end
end

-- The target frame rate, from the settings.
function ns.TargetFps()
	local fps = tonumber(ns.db and ns.db.targetFps) or 59
	return math.max(1, fps)
end

-- When the work starting now must stop (a debugprofilestop() time), and when it started:
--   local stopAt, started = ns.WorkUntil() ... ns.WorkDone(started)
function ns.WorkUntil()
	ThisFrame()
	local now = debugprofilestop()
	local slice = math.max(MIN_SLICE_MS, 1000 / ns.TargetFps() - frame.game - frame.spent)
	return now + slice, now
end

-- The work that started at `started` (this frame) is done for this frame.
function ns.WorkDone(started)
	frame.spent = frame.spent + math.max(0, debugprofilestop() - started)
end

---------------------------------------------------------------------------------------------
-- Events and messages
---------------------------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local eventHandlers = {}   -- event -> { fn, ... }
local messageHandlers = {} -- message -> { fn, ... }

eventFrame:SetScript("OnEvent", function(_, event, ...)
	local list = eventHandlers[event]
	if not list then return end
	for i = 1, #list do Safe(list[i], event, ...) end
end)

-- Calls fn(event, ...) whenever the game fires `event`. A failing handler stops no other.
function ns.On(event, fn)
	local list = eventHandlers[event]
	if not list then
		list = {}
		eventHandlers[event] = list
		-- An event this client does not have is not an error: the handler just never runs.
		pcall(eventFrame.RegisterEvent, eventFrame, event)
	end
	list[#list + 1] = fn
end

-- Messages between files: ns.Listen("NAME", fn) and ns.Send("NAME", ...).
function ns.Listen(message, fn)
	local list = messageHandlers[message]
	if not list then
		list = {}
		messageHandlers[message] = list
	end
	list[#list + 1] = fn
end

function ns.Send(message, ...)
	local list = messageHandlers[message]
	if not list then return end
	for i = 1, #list do Safe(list[i], ...) end
end

---------------------------------------------------------------------------------------------
-- Debounce: run once after a burst
---------------------------------------------------------------------------------------------

-- Returns trigger(), which runs fn once `delay` seconds after the last trigger in a burst.
-- trigger.now() runs it at once (cancelling the wait); trigger.cancel() drops a waiting run.
function ns.Debounce(delay, fn)
	local timer
	local trigger = {}
	local function Run()
		timer = nil
		Safe(fn)
	end
	setmetatable(trigger, { __call = function()
		if timer then timer:Cancel() end
		timer = C_Timer.NewTimer(delay, Run)
	end })
	function trigger.now()
		if timer then timer:Cancel() end
		Run()
	end
	function trigger.cancel()
		if timer then timer:Cancel() end
		timer = nil
	end
	function trigger.pending() return timer ~= nil end
	return trigger
end

---------------------------------------------------------------------------------------------
-- Waiting for the client to load an item
---------------------------------------------------------------------------------------------

local itemWaiters = {} -- itemID -> { fn, ... }

local function ItemID(item)
	if type(item) == "number" then return item end
	if type(item) == "string" then
		local id = item:match("item:(%d+)")
		return id and tonumber(id)
	end
end
ns.ItemID = ItemID

-- Is everything the client knows about this item loaded?
function ns.ItemLoaded(item)
	local id = ItemID(item)
	if not id then return false end
	if C_Item.IsItemDataCachedByID then return C_Item.IsItemDataCachedByID(id) and true or false end
	return C_Item.GetItemInfo(id) ~= nil
end

-- Calls fn(itemID) once the client has the item's data. True if it was there already (fn has
-- run); false if it is being asked for (fn runs when it arrives, or never if it doesn't).
function ns.WhenItemLoaded(item, fn)
	local id = ItemID(item)
	if not id then return false end
	if ns.ItemLoaded(id) then
		if fn then Safe(fn, id) end
		return true
	end
	if fn then
		local list = itemWaiters[id]
		if not list then
			list = {}
			itemWaiters[id] = list
		end
		list[#list + 1] = fn
	end
	C_Item.RequestLoadItemDataByID(id)
	return false
end

local function ItemArrived(_, itemID, success)
	local list = itemWaiters[itemID]
	if not list then return end
	itemWaiters[itemID] = nil
	if success == false then return end
	for i = 1, #list do Safe(list[i], itemID) end
	ns.Send("ITEM_LOADED", itemID)
end
ns.On("ITEM_DATA_LOAD_RESULT", ItemArrived)
ns.On("GET_ITEM_INFO_RECEIVED", ItemArrived)

---------------------------------------------------------------------------------------------
-- Number text
---------------------------------------------------------------------------------------------

-- A number with about two significant digits: 1234 -> "1234", 12.34 -> "12", 1.234 -> "1.2",
-- 0.04812 -> "0.048". Never "0" for something that is not 0.
function ns.Num(x)
	if x == nil then return "" end
	if x ~= x then return "?" end
	local a = math.abs(x)
	if a == 0 then return "0" end
	local text
	if a >= 10 then
		text = string.format("%.0f", x)
	else
		local decimals = math.max(1, 1 - math.floor(math.log10(a)))
		text = string.format("%." .. decimals .. "f", x)
		text = text:gsub("(%..-)0+$", "%1"):gsub("%.$", "")
	end
	return text
end

-- "+49%" or "+12" (points), as gains are shown.
-- A loss (an item of the simulated set that pays off beside another) shows as "-12".
function ns.GainText(gain, pct)
	local v = pct or gain
	local text = ((v or 0) < 0 and "" or "+") .. ns.Num(v)
	return pct and text .. "%" or text
end

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cffe6c068AuctionArmory|r: " .. tostring(msg))
end

---------------------------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------------------------

ns.On("ADDON_LOADED", function(_, name)
	if name ~= ADDON then return end
	AuctionArmoryDB = Fill(type(AuctionArmoryDB) == "table" and AuctionArmoryDB or {}, ACCOUNT_DEFAULTS)
	AuctionArmoryCharDB = Fill(type(AuctionArmoryCharDB) == "table" and AuctionArmoryCharDB or {}, CHAR_DEFAULTS)
	ns.db = AuctionArmoryDB
	-- Version 2: "gear at most N levels below" moved from each card to the account.
	if (ns.db.version or 1) < 2 then
		for _, card in pairs(ns.db.cards) do
			local f = type(card) == "table" and card.filters
			if type(f) == "table" then f.levelsOn, f.levels = nil, nil end
		end
		ns.db.version = 2
	end
	-- Version 3: no lists for alts and no mail helper. Gear bought for another character
	-- and the "lists are for" choice go.
	if ns.db.version < 3 then
		for i = #ns.db.bought, 1, -1 do
			local e = ns.db.bought[i]
			if type(e) ~= "table" or (e.by and e.by ~= e.to) then table.remove(ns.db.bought, i)
			else e.by, e.sent = nil, nil end
		end
		ns.db.target = nil
		ns.db.version = 3
	end
	ns.char = AuctionArmoryCharDB
	ns.Send("DB_READY")
end)

ns.On("PLAYER_LOGIN", function()
	ns.Send("LOGIN")
end)
