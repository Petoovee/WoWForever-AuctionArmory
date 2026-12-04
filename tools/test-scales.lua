-- AuctionArmory_Pawn's AA leveling scales, offline: the generated ScaleData, the fade with
-- level, and the setting in a stand-in Pawn (the scales added, swapped in once per character,
-- swapped back out when it goes off, a level-up). Run from the repository's top folder:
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
_G.strsub = string.sub
_G.RAID_CLASS_COLORS = { PALADIN = { colorStr = "fff48cba" }, DRUID = { colorStr = "ffff7c0a" } }
_G.UnitLevel = function() return level end
_G.UnitClass = function() return class[1], class[2], class[3] end
_G.print = function() end
local timers = {}
_G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local OnEvent
_G.CreateFrame = function()
	return { RegisterEvent = function() end, SetScript = function(_, _, fn) OnEvent = fn end }
end

-- Pawn, as far as the scales use it. A provider registered after Pawn is set up runs at once.
local pawnUp
function _G.PawnGetProviderScaleName(p, s) return '"' .. p .. '":' .. s end
function _G.PawnAddPluginScaleProvider(name, _, fn)
	if providers[name] then return end
	providers[name] = fn
	if pawnUp then fn() end
end
function _G.PawnAddPluginScale(p, key, label, color, values)
	local name = PawnGetProviderScaleName(p, key)
	local scale = PawnCommon.Scales[name] or { PerCharacterOptions = {} }
	for stat, v in pairs(values) do if v == 0 then values[stat] = nil end end
	scale.Provider, scale.ProviderActive, scale.LocalizedName, scale.Values = p, true, label, values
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
-- Pawn's per-session bookkeeping of a scale (error check, totals and best gems): a scale shown
-- without it breaks Pawn's tooltips and bag icons.
local checked, totalled, shownUnsettled = {}, {}, 0
function _G.PawnIsScaleVisible(name) return Opts(name).Visible == true end
function _G.PawnSetScaleVisible(name, v)
	if v and not (checked[name] and totalled[name]) then shownUnsettled = shownUnsettled + 1 end
	Opts(name).Visible = v
end
function _G.PawnCorrectScaleErrors(name) checked[name] = true end
function _G.PawnRecalculateScaleTotal(name) totalled[name] = true end
function _G.PawnClearCache() end
function _G.PawnResetTooltips() resets = resets + 1 end

-- A fresh session: Pawn's saved scales stay, providers start over; Pawn is set up after the
-- addon loads (as at login: AuctionArmory loads it before Pawn has finished).
local function Session(who, db)
	_G.PawnPlayerFullName = who
	_G.AuctionArmory_PawnDB = db
	providers, resets, pawnUp = {}, 0, false
	checked, totalled, shownUnsettled = {}, {}, 0
	for _, scale in pairs(PawnCommon.Scales) do
		if scale.Provider then scale.ProviderActive, scale.Values = nil, nil end
	end
	local ns = {}
	for _, file in ipairs({ "ScaleData.lua", "Scales.lua" }) do
		assert(loadfile("AuctionArmory_Pawn/" .. file))("AuctionArmory_Pawn", ns)
	end
	OnEvent(nil, "ADDON_LOADED", "AuctionArmory_Pawn")
	pawnUp = true
	for _, fn in pairs(providers) do fn() end
	-- Pawn's start-up then checks and totals every scale.
	for name in pairs(PawnCommon.Scales) do checked[name], totalled[name] = true, true end
	ns.Scales.Sync() -- as the scorer does once Pawn is ready
	return ns.Scales, ns.ScaleData
end

-- A scale of another provider, shown or not for a character.
local function Other(name, classID, specID, who, visible)
	PawnCommon.Scales[name] = PawnCommon.Scales[name] or { Provider = "PawnForever", ProviderActive = true,
		ClassID = classID, SpecID = specID, PerCharacterOptions = {} }
	PawnCommon.Scales[name].PerCharacterOptions[who] = { Visible = visible }
end
local function Shown(name, who)
	local o = PawnCommon.Scales[name] and PawnCommon.Scales[name].PerCharacterOptions[who]
	return o and o.Visible == true or false
end

---------------------------------------------------------------------------------------------
-- The generated data
---------------------------------------------------------------------------------------------

_G.PawnCommon = { Scales = {} }
local Sc, Data = Session("Oxxy Blessedbones", nil)
Check(#Data >= 30, "ScaleData has the scales")
local defaults, byKey = {}, {}
for _, scale in ipairs(Data) do
	Check(scale.classID and scale.specID and scale.label, scale.key .. ": class, tree and name")
	Check(not byKey[scale.key], scale.key .. ": key used once")
	byKey[scale.key] = scale
	if scale.default then
		local tree = scale.classID .. ":" .. scale.specID
		Check(not defaults[tree], scale.key .. ": one default per tree")
		Check(scale.label:match("^%(AA%) %a+: [%a ]+$"), scale.key .. ": a default is named after its spec alone, tagged")
		defaults[tree] = true
	end
	Check(scale.at60.Strength == 1 or scale.at60.Agility == 1 or scale.at60.SpellDamage == 1 or scale.at60.Healing == 1,
		scale.key .. ": main stat is 1")
	Check(scale.at60.Stamina and scale.at60.Stamina < 1 and scale.leveling.Stamina, scale.key .. ": stamina, more while leveling")
end
local ret = byKey.PALADIN_ret
Check(ret and ret.label == "(AA) Paladin: Retribution", "Retribution: named after the spec, tagged")
Check(byKey.WARRIOR_fury2h and byKey.WARRIOR_fury2h.label == "(AA) Warrior: Fury (two-hander)", "another build keeps its name, tagged")
Check(ret and ret.at60.MeleeDps > 5 and ret.at60.Stamina < 0.2, "Retribution: weapon DPS well above stamina")
Check(byKey.DRUID_cat and byKey.DRUID_cat.at60.MeleeDps > 5, "Feral Cat: weapon DPS counts in forms")
Check(byKey.PRIEST_disc and byKey.PRIEST_disc.at60.RangedDps == nil and byKey.PRIEST_disc.leveling.RangedDps,
	"Discipline: the wand counts only while leveling")
Check(byKey.SHAMAN_resto and byKey.SHAMAN_resto.at60.Mp5 > 1, "Restoration shaman: mana per 5 weighed")
Check(byKey.PALADIN_shockadin == nil, "Shockadin left out")

---------------------------------------------------------------------------------------------
-- The fade with level
---------------------------------------------------------------------------------------------

Check(Sc.Fade(1) == 1 and Sc.Fade(10) == 1 and Sc.Fade(35) == 0.5 and Sc.Fade(60) == 0 and Sc.Fade(70) == 0, "fade: 10 full, 60 none")
local v25, v60 = Sc.ValuesAt(ret, 25), Sc.ValuesAt(ret, 60)
Check(math.abs(v25.Stamina - (ret.at60.Stamina + 0.7 * ret.leveling.Stamina)) < 1e-9, "level 25: 70% of the leveling weights")
Check(v60.Stamina == ret.at60.Stamina and v60.Strength == 1, "level 60: the level-60 weights")

---------------------------------------------------------------------------------------------
-- Off (the default): nothing added, nothing touched
---------------------------------------------------------------------------------------------

local BB, MM = "Oxxy Blessedbones", "Oxxy Mossmane"
local RET = '"AuctionArmory":PALADIN_ret'
_G.PawnCommon = { Scales = {} }
Other('"PawnForever":PALADIN2', 2, 2, BB, true)
Other('"Classic":PALADIN3', 2, 3, BB, true)
Other('"Classic":PALADIN1', 2, 1, BB, false)
Other('"PawnForever":DRUID2', 11, 2, BB, true) -- another class: left alone
PawnCommon.Scales["My own scale"] = { PerCharacterOptions = { [BB] = { Visible = true } } }
Sc = Session(BB, nil)
Check(not Sc.On() and next(providers) == nil and PawnCommon.Scales[RET] == nil, "off: no provider, no scales")
Check(Shown('"PawnForever":PALADIN2', BB) and Shown('"Classic":PALADIN3', BB), "off: the character's scales untouched")

---------------------------------------------------------------------------------------------
-- Turned on: the scales come in, the class's shown scales go
---------------------------------------------------------------------------------------------

Sc.Set(true)
local mine = PawnCommon.Scales[RET]
Check(AuctionArmory_PawnDB.levelingScales == true, "on: saved")
Check(mine and mine.ClassID == 2 and mine.SpecID == 3 and mine.Role == "DAMAGER", "on: scale added with class, tree and role")
Check(mine.Values.IsBow == IGNORE, "on: class template, items the class can't use")
Check(math.abs(mine.Values.Stamina - Sc.ValuesAt(ret, 25).Stamina) < 1e-9, "on: weights for the character's level")
Check(Shown(RET, BB), "on: Retribution shown for the Retribution tree")
Check(not Shown('"PawnForever":PALADIN2', BB) and not Shown('"Classic":PALADIN3', BB), "on: the class's other shown scales hidden")
Check(Shown('"PawnForever":DRUID2', BB) and Shown("My own scale", BB), "on: other classes and own scales left alone")
Check(not Shown('"AuctionArmory":PALADIN_holy', BB), "on: only the trees that were shown")
local settled = true
for _, scale in ipairs(Data) do
	local name = Sc.ScaleName(scale)
	settled = settled and checked[name] and totalled[name] or false
end
Check(settled, "on mid-session: every scale checked and totalled, as Pawn's start-up does")
Check(shownUnsettled == 0, "on mid-session: no scale shown before it is checked and totalled")

-- The next login: the player's own choices stand.
local db = AuctionArmory_PawnDB
PawnCommon.Scales['"PawnForever":PALADIN2'].PerCharacterOptions[BB].Visible = true
Sc = Session(BB, db)
Check(providers.AuctionArmory and PawnCommon.Scales[RET].ProviderActive, "next login: registered from the saved setting")
Check(Shown('"PawnForever":PALADIN2', BB) and Shown(RET, BB), "next login: the player's choice stands")

-- A level-up moves the weights.
resets = 0
OnEvent(nil, "PLAYER_LEVEL_UP", 35)
for _, fn in ipairs(timers) do fn() end
timers = {}
Check(math.abs(PawnCommon.Scales[RET].Values.Stamina - Sc.ValuesAt(ret, 35).Stamina) < 1e-9 and resets > 0, "level-up: new weights, tooltips reset")

-- A druid that showed cat and bear: cat in, bear out.
class = { "Druid", "DRUID", 11 }
Other('"PawnForever":DRUID2', 11, 2, MM, true)
Other('"PawnForever":DRUID3', 11, 3, MM, true)
Sc = Session(MM, db)
Check(Shown('"AuctionArmory":DRUID_cat', MM) and not Shown('"AuctionArmory":DRUID_balance', MM), "druid: cat shown, not balance")
Check(not Shown('"PawnForever":DRUID3', MM) and not Shown('"PawnForever":DRUID2', MM), "druid: Pawn Forever's hidden")

---------------------------------------------------------------------------------------------
-- Turned off: undone at once for the played character, at login for the others
---------------------------------------------------------------------------------------------

Sc.Set(false)
Check(not Shown('"AuctionArmory":DRUID_cat', MM) and Shown('"PawnForever":DRUID2', MM) and Shown('"PawnForever":DRUID3', MM),
	"off: the druid's scales back at once")
Check(AuctionArmory_PawnDB.swapped[MM] == nil and AuctionArmory_PawnDB.swapped[BB], "off: only the played character undone yet")

class = { "Paladin", "PALADIN", 2 }
Sc = Session(BB, AuctionArmory_PawnDB)
Check(next(providers) == nil, "off, next login: no provider")
Check(not Shown(RET, BB) and Shown('"Classic":PALADIN3', BB) and Shown('"PawnForever":PALADIN2', BB),
	"off, next login: the paladin's scales back")
Check(AuctionArmory_PawnDB.swapped[BB] == nil, "off, next login: nothing left to undo")

-- On again in the same session: swapped in again.
Sc.Set(true)
Check(Shown(RET, BB) and not Shown('"Classic":PALADIN3', BB), "on again: swapped in again")

-- A paladin that only showed a tank scale gets the class's first.
_G.PawnCommon = { Scales = {} }
Other('"PawnForever":PALADIN2', 2, 2, BB, true)
Sc, Data = Session(BB, { levelingScales = true })
local first
for _, scale in ipairs(Data) do if scale.classID == 2 and scale.default then first = first or scale end end
Check(Shown(Sc.ScaleName(first), BB), "only a tank shown: the class's first scale")

say(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
