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
-- Items go through Gear Judge's public API only. Consumables (StatsValue) and whole outfits
-- (GearValue, Totals, TotalsValue: the simulated best set) have no public call, so those parts use Gear
-- Judge's internals, guarded: if a Gear Judge update changes them, consumables are listed
-- without a score, the best set adds items' points up as with Pawn, and nothing else is
-- affected.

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
-- slot: the gear slot they are on, when that matters (weapon damage per second: Gear Judge
-- weighs ranged and melee apart). nil when Gear Judge's internals aren't as expected.
function G.StatsValue(stats, scale, hasMana, slot)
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
	return tonumber(msc.GetItemScore(out, weights, key, slot)) or 0
end

---------------------------------------------------------------------------------------------
-- A whole outfit (the simulated best set): Gear Judge's internals, guarded
---------------------------------------------------------------------------------------------
-- Gear Judge's total for an outfit (MSC:GetTotalCharacterScore) is every item's own score
-- (with weapon skill, which looks only at the two hands) plus what some totals across the
-- outfit are worth: pieces of each set (set bonuses), gem colors (whether the meta gem
-- works), and on Forever total hit and expertise on their true curves (past a cap they count
-- for less), as Gear Judge prices a single swap. GearValue is that whole; Totals is an
-- item's part of those totals, TotalsValue what a set of them is worth, so that GearValue
-- less TotalsValue of the outfit's totals adds up item by item. AuctionArmory checks that on
-- the set it picks. Gear Judge's defense-floor penalty of its single swaps isn't applied.
-- nil when Gear Judge's internals aren't as expected.

local function Weights(scale)
	local msc = _G.MSC
	if type(msc) ~= "table" or type(msc.GetTotalCharacterScore) ~= "function"
		or type(msc.GetCurrentWeights) ~= "function" or type(msc.GetItemScore) ~= "function"
		or type(msc.HitRatingOf) ~= "function" or type(msc.ExpertiseRatingOf) ~= "function" then
		return nil
	end
	local weights, key = msc.GetCurrentWeights()
	if type(weights) ~= "table" or key ~= scale then return nil end
	return msc, weights, key
end

-- Hit and expertise on the worn gear, as Gear Judge's own total reads them: the point their
-- curves are measured from. Kept until Gear Judge's scores change.
local worn

-- What total hit and expertise are worth beyond the weights' own price: Gear Judge's true
-- curves from the character's own hit (as it does for what you wear). 0 off Forever.
local function Caps(msc, weights, key, hit, exp)
	if not msc.IsForever then return 0 end
	if not worn or worn.key ~= key then
		local wornGear = {}
		for slot = 1, 19 do wornGear[slot] = GetInventoryItemLink("player", slot) end
		local _, wornTotals = msc:GetTotalCharacterScore(wornGear, weights, key)
		if type(wornTotals) ~= "table" then return nil end
		worn = { key = key, totals = wornTotals }
	end
	local value = 0
	if type(msc.ForeverHitCapCorrection) == "function" then
		value = value + (tonumber(msc.ForeverHitCapCorrection(weights, msc.HitRatingOf(worn.totals), hit, false)) or 0)
	end
	if type(msc.ForeverExpertiseCorrection) == "function" then
		value = value + (tonumber(msc.ForeverExpertiseCorrection(weights, msc.ExpertiseRatingOf(worn.totals), exp, false)) or 0)
	end
	return value
end

-- What an outfit ({ [slotID] = link }) is worth: Gear Judge's total with hit and expertise on
-- their curves. Only the difference between two outfits counts.
function G.GearValue(links, scale)
	if type(links) ~= "table" or not G.ScaleExists(scale) then return nil end
	local msc, weights, key = Weights(scale)
	if not msc then return nil end
	local gear = {}
	for slot, link in pairs(links) do gear[slot] = link end
	local score, totals = msc:GetTotalCharacterScore(gear, weights, key)
	score = tonumber(score)
	if not score or type(totals) ~= "table" then return nil end
	local caps = Caps(msc, weights, key, msc.HitRatingOf(totals), msc.ExpertiseRatingOf(totals))
	if not caps then return nil end
	return score + caps
end

-- The meta gem in an item, as Gear Judge's total finds it (the gems it projects, or the
-- item's own).
local function MetaOf(msc, link, slot, weights, key)
	if type(msc.SafeGetItemStats) ~= "function" then return nil end
	local stats = msc.SafeGetItemStats(link, slot, weights, key)
	if type(stats) ~= "table" then return nil end
	local gemMode = _G.SGJ_Settings and _G.SGJ_Settings.GemMode or 1
	local projected = (stats.GEMS_PROJECTED and stats.GEMS_PROJECTED > 0) or stats.BONUS_PROJECTED
	if projected or gemMode ~= 1 then return stats.META_ID end
	if type(msc.GetItemGems) == "function" then
		local _, meta = msc:GetItemGems(link)
		return meta
	end
	return nil
end

-- An item's part of the totals, worn in a slot: { hit, exp, red, yellow, blue, ["set:<id>"],
-- ["meta:<id>"] }, the ones it has. From Gear Judge's own total for the item alone.
function G.Totals(link, scale, slot)
	if not link or not slot or not G.ScaleExists(scale) or not API.ItemLoaded(link) then return nil end
	local msc, weights, key = Weights(scale)
	if not msc then return nil end
	local _, stats, colors, sets = msc:GetTotalCharacterScore({ [slot] = link }, weights, key)
	if type(stats) ~= "table" then return nil end
	local t = {}
	local function Put(name, v)
		v = tonumber(v) or 0
		if v ~= 0 then t[name] = v end
	end
	Put("hit", msc.HitRatingOf(stats))
	Put("exp", msc.ExpertiseRatingOf(stats))
	if type(colors) == "table" then
		Put("red", colors.RED)
		Put("yellow", colors.YELLOW)
		Put("blue", colors.BLUE)
	end
	if type(sets) == "table" then
		for setID, count in pairs(sets) do Put("set:" .. tostring(setID), count) end
	end
	local meta = MetaOf(msc, link, slot, weights, key)
	if meta then Put("meta:" .. tostring(meta), 1) end
	return t
end

-- What a set of totals is worth: set bonuses (their stats count toward hit and expertise
-- too), the meta gem's stats lost when its colors aren't met, and hit and expertise on their
-- curves. As Gear Judge's total counts them.
function G.TotalsValue(totals, scale)
	if type(totals) ~= "table" or not G.ScaleExists(scale) then return nil end
	local msc, weights, key = Weights(scale)
	if not msc then return nil end
	local value, hit, exp = 0, totals.hit or 0, totals.exp or 0
	local function Score(stats) return tonumber(msc.GetItemScore(stats, weights, key)) or 0 end

	local bonuses = type(msc.SetBonusScores) == "table" and msc.SetBonusScores or {}
	for name, count in pairs(totals) do
		local setID = type(name) == "string" and name:match("^set:(.+)$")
		local scores = setID and (bonuses[tonumber(setID)] or bonuses[setID])
		if type(scores) == "table" then
			for req, bonus in pairs(scores) do
				if count >= (tonumber(req) or math.huge) and type(bonus) == "table" then
					if bonus.stats then
						value = value + Score(bonus.stats)
						hit = hit + (tonumber(msc.HitRatingOf(bonus.stats)) or 0)
						exp = exp + (tonumber(msc.ExpertiseRatingOf(bonus.stats)) or 0)
					end
					if bonus.equiv then
						-- alternatives (Spell Power for casters, Attack Power for melee): the best
						local best = 0
						for stat, v in pairs(bonus.equiv) do
							local s = Score({ [stat] = v })
							if s > best then best = s end
						end
						value = value + best
					end
					if not bonus.stats and not bonus.equiv and bonus.score then
						value = value + (tonumber(bonus.score) or 0)
					end
				end
			end
		end
	end

	if not msc.IsVanillaRules and type(msc.CheckMetaRequirements) == "function" then
		local counts = { RED = totals.red or 0, YELLOW = totals.yellow or 0, BLUE = totals.blue or 0 }
		for name, n in pairs(totals) do
			local metaID = type(name) == "string" and tonumber(name:match("^meta:(%d+)$"))
			if metaID and n > 0 and not msc:CheckMetaRequirements(metaID, counts) then
				local m = type(msc.GetGemStatsByID) == "function" and msc.GetGemStatsByID(metaID)
				if type(m) == "table" then
					if m.stat and weights[m.stat] then value = value - (m.val or 0) * weights[m.stat] end
					if m.stat2 and weights[m.stat2] then value = value - (m.val2 or 0) * weights[m.stat2] end
				end
			end
		end
	end

	local caps = Caps(msc, weights, key, hit, exp)
	if not caps then return nil end
	return value + caps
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
	worn = nil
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
	worn = nil
	local sgj = SGJ()
	if sgj.RegisterCallback then sgj.RegisterCallback("SCORES_CHANGED", Changed) end
	API.ScorerReady()
end, 120)
