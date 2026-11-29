-- AuctionArmory_Pawn
-- AuctionArmory's scorer for Pawn: loaded on demand by AuctionArmory when it is the chosen
-- scorer, and handed over with AuctionArmory.RegisterScorer. Everything that touches Pawn
-- lives here: the guarded wrapper, scales per character, item value, stat-set value and its
-- name table, weapon options, the bag-arrow rule, the change watcher, tooltip muting.
-- What a scorer gives is listed at the top of AuctionArmory's Scorer.lua.

local API = AuctionArmory
local P = { label = "Pawn" }

---------------------------------------------------------------------------------------------
-- The guarded wrapper
---------------------------------------------------------------------------------------------

-- Every Pawn function used, looked up by name. If a Pawn update renames one, that reads as
-- "Pawn not ready", never as an error in the middle of a scan.
local NAMES = {
	"PawnIsReady", "PawnGetAllScalesEx", "PawnGetItemData", "PawnGetSingleValueFromItem",
	"PawnGetItemValue", "PawnCanItemHaveStats", "PawnShouldItemLinkHaveUpgradeArrow",
	"PawnResetTooltips", "PawnFindScaleForSpec",
}

local function Fn(name)
	local fn = _G[name]
	if type(fn) == "function" then return fn end
end

-- Calls Pawn's function `name`. ok is false when it is missing or fails.
local function Call(name, ...)
	local fn = Fn(name)
	if not fn then return false end
	return pcall(fn, ...)
end

function P.Ready()
	for _, name in ipairs(NAMES) do
		if not Fn(name) then return false end
	end
	local ok, ready = Call("PawnIsReady")
	return ok and ready and type(PawnCommon) == "table" and type(PawnCommon.Scales) == "table" or false
end

local function Scales()
	return type(PawnCommon) == "table" and type(PawnCommon.Scales) == "table" and PawnCommon.Scales or nil
end

function P.ScaleExists(name)
	local scales = Scales()
	return name ~= nil and scales ~= nil and scales[name] ~= nil
end

function P.ScaleLabel(name)
	local scales = Scales()
	local scale = scales and scales[name]
	return scale and (scale.LocalizedName or name) or tostring(name)
end

---------------------------------------------------------------------------------------------
-- Scales per character
---------------------------------------------------------------------------------------------

local function SortedByLabel(list)
	table.sort(list, function(a, b) return P.ScaleLabel(a) < P.ScaleLabel(b) end)
	return list
end

-- The scales a character can be scored on, as the scale field offers them.
--   For the character being played: the scales Pawn shows.
--   For another: the scales Pawn's notes say it has switched on; with no notes, its class's.
function P.ScalesFor(card, isMe)
	local scales = Scales()
	if not scales then return {} end
	local out = {}
	if isMe then
		local ok, all = Call("PawnGetAllScalesEx")
		if ok and type(all) == "table" then
			for _, s in ipairs(all) do
				if s.IsVisible then out[#out + 1] = s.Name end
			end
		end
		return SortedByLabel(out)
	end
	for name, scale in pairs(scales) do
		local opts = type(scale.PerCharacterOptions) == "table" and scale.PerCharacterOptions[card.key]
		if type(opts) == "table" and opts.Visible then out[#out + 1] = name end
	end
	if #out == 0 then
		for name, scale in pairs(scales) do
			if scale.ClassID and scale.ClassID == card.classID and (not scale.Provider or scale.ProviderActive) then
				out[#out + 1] = name
			end
		end
	end
	return SortedByLabel(out)
end

-- The scale to use when none was chosen in the scale field: Pawn's scale for the talent
-- tree the character has the most points in. (AuctionArmory falls back to the first of
-- its scales.)
function P.DefaultScale(card)
	if card.classID and card.tree then
		local ok, name = Call("PawnFindScaleForSpec", card.classID, card.tree)
		if ok and P.ScaleExists(name) then return name end
	end
	return nil
end

-- Pawn's weapon options of a scale: can it show one-hand and two-hand upgrades?
function P.WeaponOptions(scaleName)
	local scales = Scales()
	local scale = scales and scales[scaleName]
	return {
		oneHand = not (scale and scale.DoNotShow1HUpgrades),
		twoHand = not (scale and scale.DoNotShow2HUpgrades),
	}
end

-- Does this scale weigh what casters want above what fighters want?
local function IsCaster(scaleName)
	local scales = Scales()
	local values = scales and scales[scaleName] and scales[scaleName].Values
	if type(values) ~= "table" then return false end
	local function W(stat) return math.max(0, tonumber(values[stat]) or 0) end
	local caster = W("Intellect") + W("Spirit") + W("SpellDamage") + W("Healing") + W("SpellPower")
	local fighter = W("Strength") + W("Agility") + W("Ap")
	return caster > fighter
end

---------------------------------------------------------------------------------------------
-- Item value
---------------------------------------------------------------------------------------------

-- Can the item type have stats at all?
local function CanHaveStats(link)
	local ok, yes = Call("PawnCanItemHaveStats", link)
	return ok and yes and true or false
end

-- The item's value on a scale, read as for sale (no enchant).
-- nil while the client is still loading the item; 0 when Pawn keeps no record of it (a
-- shirt, a use-only trinket): Pawn's answer stands, it is not "still loading".
function P.ItemValue(link, scaleName)
	if not link or not P.ScaleExists(scaleName) then return nil end
	if not API.ItemLoaded(link) then return nil end
	if not CanHaveStats(link) then return 0 end
	local ok, item = Call("PawnGetItemData", link)
	if not ok then return nil end
	if type(item) ~= "table" then return 0 end
	local ok2, value, unenchanted = Call("PawnGetSingleValueFromItem", item, scaleName)
	if not ok2 then return nil end
	return tonumber(unenchanted) or tonumber(value) or 0
end

---------------------------------------------------------------------------------------------
-- A set of stats that is not an item (an elixir)
---------------------------------------------------------------------------------------------

-- The game's stat names, as the generated consumable data writes them, to Pawn's.
local STAT_NAMES = {
	ITEM_MOD_STRENGTH_SHORT = "Strength",
	ITEM_MOD_AGILITY_SHORT = "Agility",
	ITEM_MOD_STAMINA_SHORT = "Stamina",
	ITEM_MOD_INTELLECT_SHORT = "Intellect",
	ITEM_MOD_SPIRIT_SHORT = "Spirit",
	ITEM_MOD_ATTACK_POWER_SHORT = "Ap",
	ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "Rap",
	ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "SpellDamage",
	ITEM_MOD_SPELL_HEALING_DONE_SHORT = "Healing",
	ITEM_MOD_MANA_REGENERATION_SHORT = "Mp5",
	ITEM_MOD_HEALTH_REGEN_SHORT = "Hp5",
	ITEM_MOD_BLOCK_VALUE_SHORT = "BlockValue",
	ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "DefenseRating",
	ITEM_MOD_DODGE_RATING_SHORT = "DodgeRating",
	ITEM_MOD_PARRY_RATING_SHORT = "ParryRating",
	ITEM_MOD_BLOCK_RATING_SHORT = "BlockRating",
	ITEM_MOD_SPELL_PENETRATION_SHORT = "SpellPenetration",
	RESISTANCE0_NAME = "Armor",
	RESISTANCE2_NAME = "FireResist",
	RESISTANCE3_NAME = "NatureResist",
	RESISTANCE4_NAME = "FrostResist",
	RESISTANCE5_NAME = "ShadowResist",
	RESISTANCE6_NAME = "ArcaneResist",
	SPELL_SCHOOL2_DAMAGE = "FireSpellDamage",
	SPELL_SCHOOL3_DAMAGE = "NatureSpellDamage",
	SPELL_SCHOOL4_DAMAGE = "FrostSpellDamage",
	SPELL_SCHOOL5_DAMAGE = "ShadowSpellDamage",
	SPELL_SCHOOL6_DAMAGE = "ArcaneSpellDamage",
	SPELL_SCHOOL1_DAMAGE = "HolySpellDamage",
}

-- Chances, in percent (Pawn's scales on this client weigh them per percent). A chance that
-- only works with weapons or only with spells counts on a scale of that kind; one that works
-- with both counts as the scale's kind.
local CHANCES = {
	ITEM_MOD_CRIT_RATING_SHORT = { weapon = "CritRating" },
	ITEM_MOD_HIT_RATING_SHORT = { weapon = "HitRating" },
	ITEM_MOD_CRIT_SPELL_RATING_SHORT = { spell = "SpellCritRating" },
	ITEM_MOD_HIT_SPELL_RATING_SHORT = { spell = "SpellHitRating" },
	CRIT_ANY = { weapon = "CritRating", spell = "SpellCritRating" },
	HIT_ANY = { weapon = "HitRating", spell = "SpellHitRating" },
}

local HEALTH_PER_STAMINA = 10
local MANA_PER_INTELLECT = 15

-- Turns the data's stats into Pawn's for a scale. Health counts as Stamina and mana as
-- Intellect where the scale weighs neither health nor mana themselves.
local function PawnStats(stats, scaleName, hasMana)
	local scales = Scales()
	local values = scales and scales[scaleName] and scales[scaleName].Values or {}
	local out, caster = {}, nil
	local function Add(stat, amount)
		out[stat] = (out[stat] or 0) + amount
	end
	for key, amount in pairs(stats) do
		local name = STAT_NAMES[key]
		if name then
			Add(name, amount)
		elseif CHANCES[key] then
			if caster == nil then caster = IsCaster(scaleName) end
			local stat = CHANCES[key][caster and "spell" or "weapon"]
			if stat then Add(stat, amount) end
		elseif key == "ITEM_MOD_HEALTH_SHORT" then
			if (tonumber(values.Health) or 0) ~= 0 then Add("Health", amount)
			else Add("Stamina", amount / HEALTH_PER_STAMINA) end
		elseif key == "ITEM_MOD_MANA_SHORT" then
			if hasMana then
				if (tonumber(values.Mana) or 0) ~= 0 then Add("Mana", amount)
				else Add("Intellect", amount / MANA_PER_INTELLECT) end
			end
		elseif key == "RESIST_ALL" then
			Add("AllResist", amount)
		end
	end
	return out
end

-- The value of a set of stats (the game's names) on a scale, in the same points as gear.
function P.StatsValue(stats, scaleName, hasMana)
	if type(stats) ~= "table" or not P.ScaleExists(scaleName) then return nil end
	local pawnStats = PawnStats(stats, scaleName, hasMana)
	if next(pawnStats) == nil then return 0 end
	local ok, value = Call("PawnGetItemValue", pawnStats, nil, nil, scaleName, false, false, true)
	if not ok then return nil end
	return tonumber(value) or 0
end

---------------------------------------------------------------------------------------------
-- Bag arrows: Pawn's rule
---------------------------------------------------------------------------------------------

-- Is the item an upgrade, by Pawn's own judgement? nil when Pawn can't say yet.
function P.IsUpgrade(link)
	local ok, yes = Call("PawnShouldItemLinkHaveUpgradeArrow", link, false)
	if not ok then return nil end
	return yes
end

---------------------------------------------------------------------------------------------
-- Tooltip muting
---------------------------------------------------------------------------------------------

-- Runs fn() with Pawn's tooltip lines switched off, and always switches them back.
function P.Muted(fn)
	if type(PawnCommon) ~= "table" then return fn() end
	local upgrades, valuesForUpgradesOnly = PawnCommon.ShowUpgradesOnTooltips, PawnCommon.ShowValuesForUpgradesOnly
	PawnCommon.ShowUpgradesOnTooltips = false
	PawnCommon.ShowValuesForUpgradesOnly = true
	local ok, err = pcall(fn)
	PawnCommon.ShowUpgradesOnTooltips = upgrades
	PawnCommon.ShowValuesForUpgradesOnly = valuesForUpgradesOnly
	if not ok then error(err, 0) end
end

---------------------------------------------------------------------------------------------
-- The change watcher
---------------------------------------------------------------------------------------------

-- A text of everything the scores depend on: scale names, weights, who has them on, the
-- weapon options. Pawn calls PawnResetTooltips for cosmetic reasons too; only a change in
-- this text rescores.
local function Snapshot()
	local scales = Scales()
	if not scales then return "" end
	local names = {}
	for name in pairs(scales) do names[#names + 1] = name end
	table.sort(names)
	local parts = {}
	for _, name in ipairs(names) do
		local scale = scales[name]
		local p = { name, tostring(scale.DoNotShow1HUpgrades), tostring(scale.DoNotShow2HUpgrades),
			tostring(scale.ProviderActive), tostring(scale.NormalizationFactor) }
		local stats = {}
		for stat, v in pairs(type(scale.Values) == "table" and scale.Values or {}) do
			stats[#stats + 1] = stat .. "=" .. tostring(v)
		end
		table.sort(stats)
		p[#p + 1] = table.concat(stats, ",")
		local who = {}
		for char, opts in pairs(type(scale.PerCharacterOptions) == "table" and scale.PerCharacterOptions or {}) do
			if type(opts) == "table" and opts.Visible then who[#who + 1] = char end
		end
		table.sort(who)
		p[#p + 1] = table.concat(who, ",")
		parts[#parts + 1] = table.concat(p, ";")
	end
	return table.concat(parts, "\n")
end

local lastSnapshot
local readySent = false
local pending

local function Check()
	pending = nil
	if not P.Ready() then return end
	local now = Snapshot()
	if not readySent then
		readySent = true
		lastSnapshot = now
		API.ScorerReady()
		return
	end
	if now ~= lastSnapshot then
		lastSnapshot = now
		API.ScoresChanged()
	end
end

-- Pawn calls PawnResetTooltips in bursts: one check half a second after the last call.
local function Soon()
	if pending then pending:Cancel() end
	pending = C_Timer.NewTimer(0.5, Check)
end

API.RegisterScorer(P)

-- AuctionArmory loads this at login. Pawn sets itself up a moment after login; ask until it is.
if Fn("PawnResetTooltips") then hooksecurefunc("PawnResetTooltips", Soon) end
local ticker
ticker = C_Timer.NewTicker(0.5, function()
	if P.Ready() then
		ticker:Cancel()
		Check()
	end
end, 120)
