-- AuctionArmory: Roster
-- Character cards: writing the played one, reading any, forgetting, whom the lists are for.
-- The game only reports on the logged-in character, so an alt has to be logged in once
-- before lists can be made for it.

local _, ns = ...
local R = {}
ns.Roster = R

local WEAPON_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Weapon or 2
local ARMOR_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Armor or 4
R.WEAPON_CLASS, R.ARMOR_CLASS = WEAPON_CLASS, ARMOR_CLASS

local function Set(...)
	local t = {}
	for i = 1, select("#", ...) do t[select(i, ...)] = true end
	return t
end

-- Weapon kinds (item subclass): the skill spell, how it is held, and the classes that can train it.
local WEAPONS = {
	[0]  = { spell = 196,   held = "ONE",    classes = Set("WARRIOR", "PALADIN", "HUNTER", "SHAMAN") },
	[1]  = { spell = 197,   held = "TWO",    classes = Set("WARRIOR", "PALADIN", "HUNTER", "SHAMAN") },
	[2]  = { spell = 264,   held = "RANGED", classes = Set("WARRIOR", "HUNTER", "ROGUE") },
	[3]  = { spell = 266,   held = "RANGED", classes = Set("WARRIOR", "HUNTER", "ROGUE") },
	[4]  = { spell = 198,   held = "ONE",    classes = Set("WARRIOR", "PALADIN", "ROGUE", "PRIEST", "SHAMAN", "DRUID") },
	[5]  = { spell = 199,   held = "TWO",    classes = Set("WARRIOR", "PALADIN", "SHAMAN", "DRUID") },
	[6]  = { spell = 200,   held = "TWO",    classes = Set("WARRIOR", "PALADIN", "HUNTER") },
	[7]  = { spell = 201,   held = "ONE",    classes = Set("WARRIOR", "PALADIN", "HUNTER", "ROGUE", "MAGE", "WARLOCK") },
	[8]  = { spell = 202,   held = "TWO",    classes = Set("WARRIOR", "PALADIN", "HUNTER") },
	[10] = { spell = 227,   held = "TWO",    classes = Set("WARRIOR", "HUNTER", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID") },
	[13] = { spell = 15590, held = "ONE",    classes = Set("WARRIOR", "HUNTER", "ROGUE", "SHAMAN", "DRUID") },
	[15] = { spell = 1180,  held = "ONE",    classes = Set("WARRIOR", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID") },
	[16] = { spell = 2567,  held = "RANGED", classes = Set("WARRIOR", "HUNTER", "ROGUE") },
	[18] = { spell = 5011,  held = "RANGED", classes = Set("WARRIOR", "HUNTER", "ROGUE") },
	[19] = { spell = 5009,  held = "RANGED", classes = Set("PRIEST", "MAGE", "WARLOCK") },
}
R.WEAPONS = WEAPONS

-- Armor kinds: the skill spell, the classes, and those that learn it only at level 40.
local LATE_LEVEL = 40
local ARMOR = {
	[1] = { spell = 9078, classes = Set("WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID") },
	[2] = { spell = 9077, classes = Set("WARRIOR", "PALADIN", "HUNTER", "ROGUE", "SHAMAN", "DRUID") },
	[3] = { spell = 8737, classes = Set("WARRIOR", "PALADIN", "HUNTER", "SHAMAN"), late = Set("HUNTER", "SHAMAN") },
	[4] = { spell = 750,  classes = Set("WARRIOR", "PALADIN"), late = Set("WARRIOR", "PALADIN") },
	[6] = { spell = 9116, classes = Set("WARRIOR", "PALADIN", "SHAMAN") },
}
R.ARMOR = ARMOR
-- Relics belong to one class each.
local RELICS = { [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN", [10] = "SHAMAN" }
R.RELICS = RELICS

-- The order kinds read best in the weapons filter: one hand, two hands, ranged.
local WEAPON_ORDER = { 0, 4, 7, 13, 15, 1, 5, 8, 6, 10, 2, 3, 18, 16, 19 }

---------------------------------------------------------------------------------------------
-- Names
---------------------------------------------------------------------------------------------

local SEPARATOR = Constants and Constants.CharacterNameSeparatorConsts
	and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR or " "

-- The played character's key: its full name, "First Surname" (Forever has no realms), the
-- same name Pawn files its per-character notes under (AuctionArmory_Pawn relies on that).
function R.MyKey()
	local first, last = UnitName("player")
	if not first then return nil end
	if last and last ~= "" then return first .. " " .. last end
	return first .. "-" .. (GetRealmName() or "")
end

-- How a letter is addressed to the character of a card.
function R.Address(card)
	if card.last and card.last ~= "" then return card.name .. SEPARATOR .. card.last end
	return card.name
end

-- The card's full name in its class color.
function R.Colored(card, text)
	text = text or card.key
	local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[card.class or ""]
	if color and color.colorStr then return "|c" .. color.colorStr .. text .. "|r" end
	return text
end

---------------------------------------------------------------------------------------------
-- Cards
---------------------------------------------------------------------------------------------

local FILTER_DEFAULTS = {
	buyoutOn = false, buyout = nil,  -- copper
	bestArmor = false,
	minGainOn = false, minGain = 5,  -- percent
	hands = "ANY",                   -- "TWO", "ONE" or "ANY"
	kinds = {},                      -- [scale] = { [weapon subclass] = true/false }
}

local function Cards() return ns.db and ns.db.cards or {} end

function R.Get(key)
	local card = key and Cards()[key]
	if card then
		card.filters = ns.Fill(type(card.filters) == "table" and card.filters or {}, FILTER_DEFAULTS)
	end
	return card
end

function R.Me()
	local key = R.MyKey()
	if not key or not ns.db then return nil end
	local card = Cards()[key]
	if not card then
		card = { key = key, gear = {} }
		Cards()[key] = card
	end
	return R.Get(key)
end

-- The lowest required level the lists take for the card's character, or nil for no limit.
-- "Gear at most N levels below" is the same N for every character (an account setting).
function R.Floor(card)
	local u = ns.db and ns.db.upgrades
	if not (u and u.levelsOn and u.levels) then return nil end
	return math.max(1, (card.level or 1) - u.levels)
end

function R.IsMe(card) return card ~= nil and card.key == R.MyKey() end

-- Every card, the played one first, then by name.
function R.All()
	local me = R.MyKey()
	local list = {}
	for key in pairs(Cards()) do list[#list + 1] = R.Get(key) end
	table.sort(list, function(a, b)
		if (a.key == me) ~= (b.key == me) then return a.key == me end
		return a.key < b.key
	end)
	return list
end

function R.Forget(key)
	if not key or key == R.MyKey() then return end
	Cards()[key] = nil
	if ns.db.target == key then ns.db.target = nil end
	ns.Send("CARDS_CHANGED")
	ns.Send("TARGET_CHANGED")
end

-- Whom the lists are for: a card. The played character unless another was picked.
function R.Target()
	local card = ns.db and ns.db.target and R.Get(ns.db.target)
	return card or R.Me()
end

function R.SetTarget(key)
	if key == R.MyKey() then key = nil end
	if ns.db.target == key then return end
	ns.db.target = key
	ns.Send("TARGET_CHANGED")
end

---------------------------------------------------------------------------------------------
-- What a card can wear
---------------------------------------------------------------------------------------------

-- Can the character of a card wear an item of this class and subclass?
-- "yes", "untrained" (a weapon kind its class can train and it hasn't), or "no".
function R.Wields(card, classID, subClassID)
	local kind, learned
	if classID == WEAPON_CLASS then
		kind, learned = WEAPONS[subClassID], card.weapons
	elseif classID == ARMOR_CLASS then
		if RELICS[subClassID] then return RELICS[subClassID] == card.class and "yes" or "no" end
		kind, learned = ARMOR[subClassID], card.armor
	end
	-- Nothing to learn: a ring, a trinket, something held in the off hand, a fishing pole.
	if not kind then return "yes" end
	if not kind.classes[card.class or ""] then return "no" end
	if type(learned) == "table" then
		if learned[subClassID] then return "yes" end
		return classID == WEAPON_CLASS and "untrained" or "no"
	end
	-- A card that does not say what was learned goes by what its class can ever learn.
	if kind.late and kind.late[card.class] and (card.level or 0) < LATE_LEVEL then return "no" end
	return "yes"
end

-- The heaviest armor the card's character has learned (an armor subclass 1-4).
function R.HeaviestArmor(card)
	local heaviest = 1
	for sub = 1, 4 do
		if R.Wields(card, ARMOR_CLASS, sub) == "yes" then heaviest = sub end
	end
	return heaviest
end

-- The weapon kinds of the card's class, in reading order: { { sub, held, learned }, ... }.
function R.WeaponKinds(card)
	local out = {}
	for _, sub in ipairs(WEAPON_ORDER) do
		local verdict = R.Wields(card, WEAPON_CLASS, sub)
		if verdict ~= "no" then
			out[#out + 1] = { sub = sub, held = WEAPONS[sub].held, learned = verdict == "yes" }
		end
	end
	return out
end

-- Is this weapon kind offered on this scale? Learned kinds are, until unticked; untrained
-- ones only once ticked (the player says they'll train it).
function R.KindOffered(card, scale, sub)
	local chosen = card.filters.kinds[scale or ""]
	local choice = chosen and chosen[sub]
	if choice ~= nil then return choice end
	return R.Wields(card, WEAPON_CLASS, sub) == "yes"
end

function R.SetKindOffered(card, scale, sub, on)
	local kinds = card.filters.kinds
	kinds[scale or ""] = kinds[scale or ""] or {}
	kinds[scale or ""][sub] = on and true or false
	ns.Send("FILTERS_CHANGED")
end

---------------------------------------------------------------------------------------------
-- Writing the played character down
---------------------------------------------------------------------------------------------

local function Knows(spell)
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, yes = pcall(C_SpellBook.IsSpellKnown, spell)
		if ok and yes then return true end
	end
	if IsPlayerSpell and IsPlayerSpell(spell) then return true end
	if IsSpellKnown and IsSpellKnown(spell) then return true end
	return false
end

-- The kinds of `kinds` the played character has learned; nil when it seems to have learned
-- none, which is the game not answering rather than the truth.
local function Learned(kinds)
	local out, any = {}, false
	for sub, kind in pairs(kinds) do
		if Knows(kind.spell) then
			out[sub] = true
			any = true
		end
	end
	return any and out or nil
end

-- The talent tree with the most points: its place among the class's trees, from the left.
-- Forever keeps talents as later versions do, a tree of traits whose node groups stand for
-- the old trees; older talent functions are the fallback.
local function TraitsTree()
	if not (C_ClassTalents and C_Traits) then return nil end
	local config = C_ClassTalents.GetActiveConfigID()
	if type(config) ~= "number" then return nil end
	local info = C_Traits.GetConfigInfo(config)
	local tree = type(info) == "table" and type(info.treeIDs) == "table" and info.treeIDs[1]
	if type(tree) ~= "number" then return nil end
	local groups = C_Traits.GetGroupDisplayInfoByTreeID and C_Traits.GetGroupDisplayInfoByTreeID(tree)
	if type(groups) ~= "table" or #groups == 0 then return nil end
	local order, ids = {}, {}
	for i, g in ipairs(groups) do
		order[i] = { id = g.groupID, index = g.orderIndex or i, at = i }
		ids[i] = g.groupID
	end
	table.sort(order, function(a, b)
		if a.index ~= b.index then return a.index < b.index end
		return a.at < b.at
	end)
	local spent = {}
	for _, counted in ipairs(C_Traits.GetGroupCurrencyInfo(config, ids) or {}) do
		local currency = type(counted.currencyInfos) == "table" and counted.currencyInfos[1]
		local points = type(currency) == "table" and currency.spent
		if type(points) == "number" and not (issecretvalue and issecretvalue(points)) then
			spent[counted.traitNodeGroupID] = points
		end
	end
	local best, most = nil, 0
	for place, g in ipairs(order) do
		local points = spent[g.id] or 0
		if points > most then best, most = place, points end
	end
	return best
end

local function TabsTree()
	if not (GetNumTalentTabs and GetTalentTabInfo) then return nil end
	local best, most = nil, 0
	for tab = 1, GetNumTalentTabs() or 0 do
		local r = { GetTalentTabInfo(tab) }
		-- Classic Era: name, icon, pointsSpent; later: id, name, description, icon, pointsSpent.
		local points = type(r[3]) == "number" and r[3] or (type(r[5]) == "number" and r[5]) or 0
		if points > most then best, most = tab, points end
	end
	return best
end

local function Tree()
	local ok, place = pcall(TraitsTree)
	if ok and place then return place end
	ok, place = pcall(TabsTree)
	if ok and place then return place end
	return nil
end

local GEAR_SLOTS = 18

local function GearText(gear)
	local parts = {}
	for slot = 1, GEAR_SLOTS do parts[slot] = tostring(gear and gear[slot] or "") end
	return table.concat(parts, "|")
end

local function Describe(card)
	local first, last = UnitName("player")
	local _, class, classID = UnitClass("player")
	local raceName, race = UnitRace("player")
	card.name, card.last = first, last
	card.class, card.classID, card.race, card.raceName = class, classID, race, raceName
	card.level = UnitLevel("player")
	local manaType = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
	card.mana = (UnitPowerMax("player", manaType) or 0) > 0
	card.dualWield = CanDualWield and CanDualWield() and true or false
	card.weapons = Learned(WEAPONS) or card.weapons
	card.armor = Learned(ARMOR) or card.armor
	card.tree = Tree() or card.tree
	card.seen = time()
end

-- Writes the played character's card as it is now. Says CARD_CHANGED when anything the
-- lists depend on changed.
function R.Update()
	local card = R.Me()
	if not card then return end
	local before = table.concat({ tostring(card.level), tostring(card.dualWield), tostring(card.tree),
		tostring(card.mana) }, ",")
	local beforeGear = GearText(card.gear)
	local function Kinds(t)
		local out = {}
		for sub in pairs(t or {}) do out[#out + 1] = sub end
		table.sort(out)
		return table.concat(out, ",")
	end
	local beforeKinds = Kinds(card.weapons) .. "/" .. Kinds(card.armor)

	Describe(card)
	card.gear = card.gear or {}
	for slot = 1, GEAR_SLOTS do
		card.gear[slot] = GetInventoryItemLink("player", slot) or ""
	end

	local after = table.concat({ tostring(card.level), tostring(card.dualWield), tostring(card.tree),
		tostring(card.mana) }, ",")
	local gearChanged = GearText(card.gear) ~= beforeGear
	if after ~= before or gearChanged or Kinds(card.weapons) .. "/" .. Kinds(card.armor) ~= beforeKinds then
		ns.Send("CARD_CHANGED", card.key, gearChanged)
	end
end

-- The link worn in a slot by the card's character, or nil.
function R.Worn(card, slot)
	local link = card and card.gear and card.gear[slot]
	if type(link) ~= "string" or link == "" then return nil end
	return link
end

local Update = ns.Debounce(0.3, function() R.Update() end)

ns.Listen("LOGIN", function()
	R.Update()
	ns.Send("CARDS_CHANGED")
end)
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED",
	"SPELLS_CHANGED", "CHARACTER_POINTS_CHANGED", "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE",
	"ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_ENTERING_WORLD" }) do
	ns.On(event, function() Update() end)
end
