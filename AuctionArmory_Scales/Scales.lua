-- AuctionArmory_Scales
-- Pawn scales for WoW Forever from simulated stat weights (ScaleData.lua, written by
-- tools/make-scale-data.py), registered as a Pawn scale provider. The weights follow the
-- character's level: what leveling adds counts in full at level 10 and fades to nothing by 60.
-- It needs Pawn only; AuctionArmory and anything else reading Pawn's scales use them as they are.

local _, S = ...
if not PawnAddPluginScaleProvider then return end

local PROVIDER = "AuctionArmory"
S.Provider = PROVIDER

-- How much of the leveling weights count at a level: all at 10 and below, none at 60.
function S.Fade(level)
	return math.max(0, math.min(1, (60 - (level or 60)) / 50))
end

-- One scale's weights at a level.
function S.ValuesAt(scale, level)
	local t, values = S.Fade(level), {}
	for stat, v in pairs(scale.at60) do values[stat] = v end
	for stat, v in pairs(scale.leveling) do values[stat] = (values[stat] or 0) + t * v end
	return values
end

function S.ScaleName(scale)
	return PawnGetProviderScaleName(PROVIDER, scale.key)
end

-- Adds (or updates) every scale with the weights for the character's level.
local function AddScales(level)
	S.Level = level
	for _, scale in ipairs(S.Scales) do
		-- Item types the class can never use, from Pawn's own class template.
		local values = {}
		local template = PawnFindScaleTemplate(scale.classID)
		if template then
			for stat, v in pairs(PawnGetStatValuesForTemplate(template, true)) do values[stat] = v end
		end
		for stat, v in pairs(S.ValuesAt(scale, level)) do values[stat] = v end

		local _, classFile = PawnGetClassInfo(scale.classID)
		local color = classFile and RAID_CLASS_COLORS[classFile] and RAID_CLASS_COLORS[classFile].colorStr
		color = color and strsub(color, 3) or "ffffff"
		PawnAddPluginScale(PROVIDER, scale.key, scale.label, color, values)

		-- AuctionArmory picks its default scale by class and talent tree.
		local pawnScale = PawnCommon.Scales[S.ScaleName(scale)]
		if pawnScale then
			pawnScale.ClassID, pawnScale.SpecID = scale.classID, scale.specID
			pawnScale.Role = select(5, PawnGetSpecializationInfoForClassID(scale.classID, scale.specID))
		end
	end
end

-- Once per character: show these scales in place of the ones it was using for its class (Pawn's
-- stock scales, Pawn Forever's): for each talent tree it had a scale shown for, this addon's
-- scale for that tree, and if there is none (a tank's tree), the class's first. Afterwards the
-- player's own choices in Pawn's Scale tab are left alone.
local function FirstRun()
	AuctionArmory_ScalesDB = AuctionArmory_ScalesDB or {}
	local db = AuctionArmory_ScalesDB
	db.setupDone = db.setupDone or {}
	local who = PawnPlayerFullName
	if not who or db.setupDone[who] then return end
	db.setupDone[who] = true

	local _, _, classID = UnitClass("player")
	local trees, hidden = {}, 0
	for name, scale in pairs(PawnCommon.Scales) do
		if scale.ClassID == classID and scale.Provider ~= PROVIDER and PawnIsScaleVisible(name) then
			if scale.SpecID then trees[scale.SpecID] = true end
			PawnSetScaleVisible(name, false)
			hidden = hidden + 1
		end
	end

	local shown, first = {}, nil
	for _, scale in ipairs(S.Scales) do
		if scale.classID == classID and scale.default then
			first = first or scale
			if trees[scale.specID] then shown[#shown + 1] = scale end
		end
	end
	if #shown == 0 and first then shown[1] = first end
	local names = {}
	for _, scale in ipairs(shown) do
		PawnSetScaleVisible(S.ScaleName(scale), true)
		names[#names + 1] = scale.label
	end
	if #names > 0 then
		print(("|cffe6cc80AuctionArmory:|r Pawn now shows %s in place of %d other scale(s). Pawn's Scale tab switches them back.")
			:format(table.concat(names, ", "), hidden))
	end
end

local function Refresh(level)
	AddScales(level)
	for _, scale in ipairs(S.Scales) do PawnRecalculateScaleTotal(S.ScaleName(scale)) end
	if PawnClearCache then PawnClearCache() end
	if PawnResetTooltips then PawnResetTooltips() end
end
S.Refresh = Refresh

PawnAddPluginScaleProvider(PROVIDER, "AuctionArmory (simulated)", function()
	AddScales(UnitLevel("player"))
	FirstRun()
end)

-- A new level moves the weights a step toward the level-60 ones.
local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LEVEL_UP")
frame:SetScript("OnEvent", function(_, _, level)
	if S.Level and level and level ~= S.Level then
		C_Timer.After(1, function() Refresh(level) end)
	end
end)
