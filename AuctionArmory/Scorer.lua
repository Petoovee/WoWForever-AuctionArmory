-- AuctionArmory: Scorer
-- Every score comes from a scorer: a separate addon that loads on demand, such as
-- AuctionArmory_Pawn. A scorer names itself in its TOC (## X-AuctionArmory-Scorer: <label>).
-- At login the chosen one (Settings) is loaded, or the only one installed, and it hands
-- itself over with AuctionArmory.RegisterScorer. The rest of the addon only talks to the
-- functions here, which answer safely when there is no scorer or it isn't ready.
--
-- What a scorer gives (required unless marked optional):
--   label                          its name in the interface ("Pawn")
--   Ready()                        true once it can score
--   ScalesFor(card)                the scale ids the played character can be scored on, in menu order
--   ScaleExists(id), ScaleLabel(id)
--   DefaultScale(card)             optional: the scale to use when none was chosen
--   ItemValue(link, scale)         the item's points; nil while it loads; 0 for no record
--   StatsValue(stats, scale, hasMana)  optional: points for a set of stats (consumables)
--   WeaponOptions(scale)           optional: { oneHand = bool, twoHand = bool }
--   Options()                      optional: its settings, shown under it on the settings page:
--                                  { { label, note (optional), Get() -> bool, Set(bool) }, ... }
-- and tells AuctionArmory when it is ready (ScorerReady) and when its scales changed
-- (ScoresChanged). A card is plain data: key, class, classID, level, tree, and so on.

local _, ns = ...
local S = {}
ns.Scorer = S

local FIELD = "X-AuctionArmory-Scorer"

local current          -- the registered scorer
local chosen           -- { addon, label } of the scorer loaded at login
local failure          -- why the chosen scorer didn't load (the game's reason code)
local readySent = false

local A = C_AddOns or {}
local NumAddOns = A.GetNumAddOns or GetNumAddOns
local AddOnInfo = A.GetAddOnInfo or GetAddOnInfo
local Metadata = A.GetAddOnMetadata or GetAddOnMetadata
local LoadAddOnFn = A.LoadAddOn or LoadAddOn

---------------------------------------------------------------------------------------------
-- The public interface a scorer uses
---------------------------------------------------------------------------------------------

local API = {}
_G.AuctionArmory = API
API.VERSION = 1

-- AuctionArmory's own namespace, for a companion addon kept outside this repository that
-- builds on its parts (widgets, the request queue, events, saved data). Not a stable
-- interface: it changes with AuctionArmory, without notice.
API.Internals = ns

function API.RegisterScorer(scorer)
	if type(scorer) ~= "table" or current then return false end
	current = scorer
	return true
end

-- The scorer can score now. Said once; later calls do nothing.
function API.ScorerReady()
	if readySent or not current then return end
	readySent = true
	ns.Send("SCORER_READY")
end

-- Anything the scores depend on changed (weights, who has which scale on).
function API.ScoresChanged()
	if readySent then ns.Send("SCALES_CHANGED") end
end

-- Has the client loaded the item? (The scorer's ItemValue answers nil until it has.)
function API.ItemLoaded(link) return ns.ItemLoaded(link) end

---------------------------------------------------------------------------------------------
-- Finding and loading the scorer
---------------------------------------------------------------------------------------------

-- The scorers installed: { { addon, label }, ... } by label.
function S.Installed()
	local out = {}
	if not (NumAddOns and AddOnInfo and Metadata) then return out end
	for i = 1, NumAddOns() or 0 do
		local name = AddOnInfo(i)
		local label = name and Metadata(name, FIELD)
		if label and label ~= "" then out[#out + 1] = { addon = name, label = label } end
	end
	table.sort(out, function(a, b) return a.label < b.label end)
	return out
end

function S.Chosen() return chosen end

ns.Listen("LOGIN", function()
	local list = S.Installed()
	chosen = list[1]
	for _, s in ipairs(list) do
		if s.addon == ns.db.scorer then chosen = s end
	end
	if not chosen or not LoadAddOnFn then return end
	local ok, loaded, reason = pcall(LoadAddOnFn, chosen.addon)
	if not ok then
		failure = "failed"
	elseif not loaded then
		failure = reason or "failed"
	elseif not current then
		failure = "no scorer"
	end
	ns.Send("SCORER_CHANGED")
end)

---------------------------------------------------------------------------------------------
-- Asking the scorer
---------------------------------------------------------------------------------------------

local reported = {}

-- Calls the scorer's function `name`. Nothing when it has none; an error is reported once
-- per function and reads as no answer, never as an error in the middle of a scan.
local function Call(name, ...)
	local fn = current and current[name]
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

function S.Has(name) return current ~= nil and type(current[name]) == "function" end

function S.Ready() return current ~= nil and Call("Ready") == true end

function S.Label()
	return current and current.label or chosen and chosen.label or "the scorer"
end

-- Why nothing is scored, for the status lines; nil when the scorer is ready.
function S.Problem()
	if S.Ready() then return nil end
	if not chosen then
		return "No scorer addon is installed (AuctionArmory_Pawn, for one)."
	end
	if failure then
		local why = _G["ADDON_" .. tostring(failure)] or tostring(failure)
		return ("%s couldn't be loaded: %s."):format(chosen.addon, why)
	end
	return ("Waiting for %s to finish loading…"):format(S.Label())
end

function S.ScaleExists(id) return id ~= nil and Call("ScaleExists", id) == true end

function S.ScaleLabel(id) return Call("ScaleLabel", id) or tostring(id) end

function S.ScalesFor(card)
	local list = card and Call("ScalesFor", card)
	return type(list) == "table" and list or {}
end

-- The scale the character is scored on: the one chosen in the scale field while the scorer
-- still offers it (a scale switched off in Pawn is not), else the scorer's pick, else the
-- first of its scales.
function S.ScaleFor(card)
	if not card then return nil end
	local scales = S.ScalesFor(card)
	local offered = {}
	for _, id in ipairs(scales) do offered[id] = true end
	if offered[card.scale] then return card.scale end
	local pick = Call("DefaultScale", card)
	if S.ScaleExists(pick) then return pick end
	return scales[1]
end

function S.ItemValue(link, scale)
	if not link or not S.ScaleExists(scale) then return nil end
	local v = Call("ItemValue", link, scale)
	return type(v) == "number" and v or nil
end

-- nil when the scorer can't value a set of stats: consumables are then listed without a score.
function S.StatsValue(stats, scale, hasMana)
	local v = Call("StatsValue", stats, scale, hasMana)
	return type(v) == "number" and v or nil
end

-- The loaded scorer's settings (Options above); entries missing a part are left out.
function S.Options()
	local list = Call("Options")
	local out = {}
	for _, o in ipairs(type(list) == "table" and list or {}) do
		if type(o) == "table" and type(o.label) == "string" and type(o.Get) == "function" and type(o.Set) == "function" then
			out[#out + 1] = o
		end
	end
	return out
end

function S.WeaponOptions(scale)
	local o = Call("WeaponOptions", scale)
	if type(o) ~= "table" then return { oneHand = true, twoHand = true } end
	return { oneHand = o.oneHand ~= false, twoHand = o.twoHand ~= false }
end


