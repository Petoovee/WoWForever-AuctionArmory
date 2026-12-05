-- AuctionArmory_GearJudge
-- AuctionArmory's scorer for Sharpie's Gear Judge: loaded on demand by AuctionArmory when it is
-- the chosen scorer, and handed over with AuctionArmory.RegisterScorer. What a scorer gives is
-- listed at the top of AuctionArmory's Scorer.lua; AuctionArmory_Pawn is the other example.
--
-- Gear Judge judges the played character by one profile at a time (its spec key, such as
-- "RET_STANDARD", picked by Gear Judge from talents or by hand in its settings). That profile
-- is the one scale offered here; when Gear Judge switches profile, the scale switches with it.
-- An item's points are Gear Judge's own score for it (SharpiesGearJudgeAPI.ScoreItem's
-- itemScore): the number its tooltip shows, in the slot it would go to.
--
-- Items go through Gear Judge's public API only. Consumables (StatsValue) have no public
-- call, so that part uses Gear Judge's internals, guarded: if a Gear Judge update changes them,
-- consumables are listed without a score and nothing else is affected.

local API = AuctionArmory
local G = { label = "Gear Judge" }

local function SGJ() return _G.SharpiesGearJudgeAPI end

-- The profile Gear Judge judges by: spec key, display name. nil while it loads.
local function Spec()
	local sgj = SGJ()
	if not (sgj and sgj.IsReady and sgj.GetSpec) then return nil end
	local ok, ready = pcall(sgj.IsReady)
	if not (ok and ready) then return nil end
	local ok2, key, name = pcall(sgj.GetSpec)
	if not ok2 or key == nil then return nil end
	return key, name
end

function G.Ready() return Spec() ~= nil end

function G.ScaleExists(id) return id ~= nil and id == Spec() end

function G.ScaleLabel(id)
	local key, name = Spec()
	if id == key and name then return name end
	return tostring(id)
end

function G.ScalesFor(card)
	local key = Spec()
	return key and { key } or {}
end

function G.DefaultScale(card) return (Spec()) end

---------------------------------------------------------------------------------------------
-- Item value
---------------------------------------------------------------------------------------------

-- Gear Judge's answers, by link, until its scores change. Only final answers are kept.
local values = {}

-- Why Gear Judge gave no score: is it worth asking again?
local LATER = { NOT_CACHED = true, NOT_READY = true }

-- The item's points: Gear Judge's score for it in its slot. nil while the client (or Gear
-- Judge) is still loading; 0 for what Gear Judge doesn't score (not gear, a class can't use it).
function G.ItemValue(link, scale)
	if not link or not G.ScaleExists(scale) then return nil end
	if not API.ItemLoaded(link) then return nil end
	local known = values[link]
	if known then return known end
	local r, why = SGJ().ScoreItem(link)
	local v
	if r then
		v = tonumber(r.itemScore) or 0
	elseif LATER[why] then
		return nil
	else
		v = 0   -- NOT_USABLE, NOT_EQUIPPABLE, BAD_LINK, ERROR
	end
	values[link] = v
	return v
end

---------------------------------------------------------------------------------------------
-- A set of stats that is not an item (an elixir): Gear Judge's internals, guarded
---------------------------------------------------------------------------------------------

-- The generated consumable data's stat names, where Gear Judge's differ.
local RENAME = {
	ITEM_MOD_CRIT_SPELL_RATING_SHORT = "ITEM_MOD_SPELL_CRIT_RATING_SHORT",
	ITEM_MOD_HEALTH_REGEN_SHORT = "ITEM_MOD_HEALTH_REGENERATION_SHORT",
	-- Forever has one hit and one crit chance for weapons and spells; Gear Judge weighs the
	-- weapon and spell names alike there.
	CRIT_ANY = "ITEM_MOD_CRIT_RATING_SHORT",
	HIT_ANY = "ITEM_MOD_HIT_RATING_SHORT",
	RESIST_ALL = "ITEM_MOD_ALL_RESISTANCE_SHORT",
	RESISTANCE2_NAME = "ITEM_MOD_FIRE_RESISTANCE_SHORT",
	RESISTANCE3_NAME = "ITEM_MOD_NATURE_RESISTANCE_SHORT",
	RESISTANCE4_NAME = "ITEM_MOD_FROST_RESISTANCE_SHORT",
	RESISTANCE5_NAME = "ITEM_MOD_SHADOW_RESISTANCE_SHORT",
	RESISTANCE6_NAME = "ITEM_MOD_ARCANE_RESISTANCE_SHORT",
	SPELL_SCHOOL1_DAMAGE = "ITEM_MOD_HOLY_DAMAGE_SHORT",
	SPELL_SCHOOL2_DAMAGE = "ITEM_MOD_FIRE_DAMAGE_SHORT",
	SPELL_SCHOOL3_DAMAGE = "ITEM_MOD_NATURE_DAMAGE_SHORT",
	SPELL_SCHOOL4_DAMAGE = "ITEM_MOD_FROST_DAMAGE_SHORT",
	SPELL_SCHOOL5_DAMAGE = "ITEM_MOD_SHADOW_DAMAGE_SHORT",
	SPELL_SCHOOL6_DAMAGE = "ITEM_MOD_ARCANE_DAMAGE_SHORT",
}

local HEALTH, MANA = "ITEM_MOD_HEALTH_SHORT", "ITEM_MOD_MANA_SHORT"
local HEALTH_PER_STAMINA = 10
local MANA_PER_INTELLECT = 15

-- The data's chances are in percent and its defense in skill points. On Forever Gear Judge
-- reads those stats as ratings and turns them into percent (or points) itself, so they go in
-- as the rating that gives that much.
local function AsRating(msc, stat, amount)
	if not (msc.IsForever and msc.RatingIndexMap and msc.RatingIndexMap[stat] and msc.GetRatingPercent) then
		return amount
	end
	local perRating = msc:GetRatingPercent(stat, 1, UnitLevel("player") or 60)
	if not perRating or perRating <= 0 then return amount end
	return amount / perRating
end

-- The value of a set of stats (the game's names) on the scale, in the same points as gear.
-- nil when Gear Judge's internals aren't as expected.
function G.StatsValue(stats, scale, hasMana)
	local msc = _G.MSC
	if type(stats) ~= "table" or not G.ScaleExists(scale) then return nil end
	if type(msc) ~= "table" or type(msc.GetItemScore) ~= "function" or type(msc.GetCurrentWeights) ~= "function" then
		return nil
	end
	local weights, key = msc.GetCurrentWeights()
	if type(weights) ~= "table" or key ~= scale then return nil end
	local out, any = {}, false
	local function Add(stat, amount)
		out[stat] = (out[stat] or 0) + AsRating(msc, stat, amount)
		any = true
	end
	for stat, amount in pairs(stats) do
		if stat == HEALTH then
			if (tonumber(weights[HEALTH]) or 0) > 0 then Add(HEALTH, amount)
			else Add("ITEM_MOD_STAMINA_SHORT", amount / HEALTH_PER_STAMINA) end
		elseif stat == MANA then
			if hasMana then
				if (tonumber(weights[MANA]) or 0) > 0 then Add(MANA, amount)
				else Add("ITEM_MOD_INTELLECT_SHORT", amount / MANA_PER_INTELLECT) end
			end
		else
			Add(RENAME[stat] or stat, amount)
		end
	end
	if not any then return 0 end
	return tonumber(msc.GetItemScore(out, weights, key)) or 0
end

---------------------------------------------------------------------------------------------
-- Telling AuctionArmory
---------------------------------------------------------------------------------------------

local readySent = false
local pending

-- Gear Judge's scores changed (gear, talents, level, its profile or settings): the kept
-- answers go at once, AuctionArmory hears of it half a second after the last change.
local function Changed()
	wipe(values)
	if not readySent then return end
	if pending then pending:Cancel() end
	pending = C_Timer.NewTimer(0.5, function()
		pending = nil
		API.ScoresChanged()
	end)
end

API.RegisterScorer(G)

-- AuctionArmory loads this at login; Gear Judge is ready a moment after. Ask until it is.
local ticker
ticker = C_Timer.NewTicker(0.5, function()
	if not G.Ready() then return end
	ticker:Cancel()
	readySent = true
	wipe(values)
	local sgj = SGJ()
	if sgj.RegisterCallback then sgj.RegisterCallback("SCORES_CHANGED", Changed) end
	API.ScorerReady()
end, 120)
