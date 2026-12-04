-- AuctionArmory_Scales offline tests: the generated ScaleData, the fade with level, and what the
-- addon does in a stand-in Pawn (registers its scales, swaps them in once per character, follows a
-- level-up). Run from the repository's top folder:
--   lua5.1 tools/test-scales.lua

local passed, failed = 0, 0
local say = print
local function Check(cond, name)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		say("FAIL: " .. name .. "\n" .. debug.traceback("", 2))
	end
end

---------------------------------------------------------------------------------------------
-- A stand-in Pawn and game
---------------------------------------------------------------------------------------------

local IGNORE = -1000000
local providers, resets, level, class = {}, 0, 25, { "Paladin", "PALADIN", 2 }
local function Setup()
	_G.PawnCommon = { Scales = {} }
	_G.PawnPlayerFullName = "Oxxy Blessedbones"
	_G.AuctionArmory_ScalesDB = nil
	providers, resets = {}, 0
end
Setup()
_G.strsub = string.sub
_G.RAID_CLASS_COLORS = { PALADIN = { colorStr = "fff48cba" }, DRUID = { colorStr = "ffff7c0a" } }
_G.UnitLevel = function() return level end
_G.UnitClass = function() return class[1], class[2], class[3] end
_G.print = function() end
local timers = {}
_G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local events
_G.CreateFrame = function()
	return { RegisterEvent = function() end, SetScript = function(_, _, fn) events = fn end }
end
function _G.PawnGetProviderScaleName(p, s) return '"' .. p .. '":' .. s end
function _G.PawnAddPluginScaleProvider(name, _, fn) providers[name] = fn end
function _G.PawnAddPluginScale(p, key, label, color, values)
	local name = PawnGetProviderScaleName(p, key)
	local scale = PawnCommon.Scales[name] or { PerCharacterOptions = {} }
	for stat, v in pairs(values) do if v == 0 then values[stat] = nil end end
	scale.Provider, scale.LocalizedName, scale.Values = p, label, values
	scale.Color = scale.Color or color
	PawnCommon.Scales[name] = scale
end
function _G.PawnFindScaleTemplate(classID) return { ClassID = classID } end
function _G.PawnGetStatValuesForTemplate(template)
	-- Paladins can't use bows; druids can't wear mail.
	return template.ClassID == 2 and { IsBow = IGNORE } or { IsMail = IGNORE }
end
function _G.PawnGetClassInfo(id) return nil, id == 2 and "PALADIN" or "DRUID" end
function _G.PawnGetSpecializationInfoForClassID(_, spec) return nil, "x", nil, nil, spec == 3 and "DAMAGER" or "HEALER" end
local function Opts(name)
	local s = PawnCommon.Scales[name]
	s.PerCharacterOptions[PawnPlayerFullName] = s.PerCharacterOptions[PawnPlayerFullName] or {}
	return s.PerCharacterOptions[PawnPlayerFullName]
end
function _G.PawnIsScaleVisible(name) return Opts(name).Visible == true end
function _G.PawnSetScaleVisible(name, v) Opts(name).Visible = v end
function _G.PawnRecalculateScaleTotal() end
function _G.PawnClearCache() end
function _G.PawnResetTooltips() resets = resets + 1 end

local function Load()
	local S = {}
	for line in io.lines("AuctionArmory_Scales/AuctionArmory_Scales.toc") do
		if not line:match("^##") and line:match("%.lua%s*$") then
			assert(loadfile("AuctionArmory_Scales/" .. line:gsub("%s+$", "")))("AuctionArmory_Scales", S)
		end
	end
	return S
end

-- A scale of another provider, shown or not for this character.
local function Other(name, classID, specID, visible)
	PawnCommon.Scales[name] = { Provider = "PawnForever", ClassID = classID, SpecID = specID,
		PerCharacterOptions = { [PawnPlayerFullName] = { Visible = visible } } }
end

---------------------------------------------------------------------------------------------
-- The generated data
---------------------------------------------------------------------------------------------

local S = Load()
Check(#S.Scales >= 30, "ScaleData has the scales")
local defaults, keys = {}, {}
for _, scale in ipairs(S.Scales) do
	Check(scale.classID and scale.specID and scale.label, scale.key .. ": class, tree and name")
	Check(not keys[scale.key], scale.key .. ": key used once")
	keys[scale.key] = true
	if scale.default then
		local tree = scale.classID .. ":" .. scale.specID
		Check(not defaults[tree], scale.key .. ": one default per tree")
		defaults[tree] = true
	end
	Check(scale.at60.Strength == 1 or scale.at60.Agility == 1 or scale.at60.SpellDamage == 1 or scale.at60.Healing == 1,
		scale.key .. ": main stat is 1")
	Check(scale.at60.Stamina and scale.at60.Stamina < 1 and scale.leveling.Stamina, scale.key .. ": stamina, more while leveling")
end
-- The scales the characters use.
local byKey = {}
for _, scale in ipairs(S.Scales) do byKey[scale.key] = scale end
local ret, cat = byKey.PALADIN_ret, byKey.DRUID_cat
Check(ret and ret.at60.MeleeDps > 5 and ret.at60.Stamina < 0.2, "Retribution: weapon DPS well above stamina")
Check(cat and cat.at60.MeleeDps > 5, "Feral Cat: weapon DPS counts in forms")
Check(byKey.PRIEST_disc and byKey.PRIEST_disc.at60.RangedDps == nil and byKey.PRIEST_disc.leveling.RangedDps,
	"Discipline: the wand counts only while leveling")
Check(byKey.PALADIN_shockadin == nil, "Shockadin left out")

---------------------------------------------------------------------------------------------
-- The fade with level
---------------------------------------------------------------------------------------------

Check(S.Fade(1) == 1 and S.Fade(10) == 1 and S.Fade(35) == 0.5 and S.Fade(60) == 0 and S.Fade(70) == 0, "fade: 10 full, 60 none")
local v25, v60 = S.ValuesAt(ret, 25), S.ValuesAt(ret, 60)
Check(math.abs(v25.Stamina - (ret.at60.Stamina + 0.7 * ret.leveling.Stamina)) < 1e-9, "level 25: 70% of the leveling weights")
Check(v60.Stamina == ret.at60.Stamina and v60.Strength == 1, "level 60: the level-60 weights")

---------------------------------------------------------------------------------------------
-- In Pawn: a paladin that showed Pawn Forever's Protection and Pawn's stock Retribution
---------------------------------------------------------------------------------------------

Setup()
Other('"PawnForever":PALADIN2', 2, 2, true)
Other('"Classic":PALADIN3', 2, 3, true)
Other('"Classic":PALADIN1', 2, 1, false)
Other('"PawnForever":DRUID2', 11, 2, true) -- another class: left alone
Other("My own scale", nil, nil, true)       -- the player's own: left alone
level = 25
S = Load()
providers.AuctionArmory()
local RET = '"AuctionArmory":PALADIN_ret'
local mine = PawnCommon.Scales[RET]
Check(mine and mine.ClassID == 2 and mine.SpecID == 3 and mine.Role == "DAMAGER", "scale added with class, tree and role")
Check(mine.Values.IsBow == IGNORE, "class template: items the class can't use")
Check(math.abs(mine.Values.Stamina - S.ValuesAt(ret, 25).Stamina) < 1e-9, "weights for the character's level")
Check(PawnIsScaleVisible(RET), "first run: Retribution shown for the Retribution tree")
Check(not PawnIsScaleVisible('"PawnForever":PALADIN2') and not PawnIsScaleVisible('"Classic":PALADIN3'), "first run: the class's other shown scales hidden")
Check(PawnIsScaleVisible('"PawnForever":DRUID2') and PawnIsScaleVisible("My own scale"), "first run: other classes and own scales left alone")
Check(not PawnIsScaleVisible('"AuctionArmory":PALADIN_holy'), "first run: only trees that were shown")

-- Afterwards the player's choices stand.
PawnSetScaleVisible('"PawnForever":PALADIN2', true)
providers = {}
S = Load()
providers.AuctionArmory()
Check(PawnIsScaleVisible('"PawnForever":PALADIN2'), "second login: the player's choice stands")

-- A level-up moves the weights.
resets = 0
events(nil, "PLAYER_LEVEL_UP", 35)
for _, fn in ipairs(timers) do fn() end
timers = {}
Check(math.abs(PawnCommon.Scales[RET].Values.Stamina - S.ValuesAt(ret, 35).Stamina) < 1e-9 and resets > 0, "level-up: new weights, tooltips reset")

---------------------------------------------------------------------------------------------
-- A paladin that only showed a tank scale gets the class's first; a druid with cat and bear, cat
---------------------------------------------------------------------------------------------

Setup()
Other('"PawnForever":PALADIN2', 2, 2, true)
S = Load()
providers.AuctionArmory()
local first
for _, scale in ipairs(S.Scales) do if scale.classID == 2 and scale.default then first = first or scale end end
Check(PawnIsScaleVisible(S.ScaleName(first)), "only a tank shown: the class's first scale")

Setup()
class = { "Druid", "DRUID", 11 }
_G.PawnPlayerFullName = "Oxxy Mossmane"
Other('"PawnForever":DRUID2', 11, 2, true)
Other('"PawnForever":DRUID3', 11, 3, true)
S = Load()
providers.AuctionArmory()
Check(PawnIsScaleVisible('"AuctionArmory":DRUID_cat') and not PawnIsScaleVisible('"AuctionArmory":DRUID_balance'), "druid: cat shown, not balance")
Check(not PawnIsScaleVisible('"PawnForever":DRUID3'), "druid: the bear scale hidden")

say(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
