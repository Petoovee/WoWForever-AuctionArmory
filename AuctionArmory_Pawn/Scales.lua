-- AuctionArmory_Pawn: the AA leveling scales
-- Pawn scales for WoW Forever from simulated stat weights (ScaleData.lua, written by
-- tools/make-scale-data.py), handed to Pawn as a scale provider when the setting "Add AA
-- Leveling Scales" is on. The weights follow the character's level: what leveling adds counts
-- in full at level 10 and fades to nothing by 60.
--
-- On, each character gets these scales once, in place of the ones it showed for its class
-- (Pawn's stock scales, Pawn Forever's); what was swapped is kept, per character. Off, that
-- swap is undone: for the played character at once, for the others at their next login. Pawn
-- can't take a provider back within a session, so the scales stay listed in Pawn (switched
-- off) until the next reload; after it, Pawn leaves them out.

local addonName, ns = ...
local Sc = {}
ns.Scales = Sc

local PROVIDER = "AuctionArmory"
Sc.Provider = PROVIDER

-- Every Pawn function this uses. Without one of them (a Pawn update renamed it) the setting is
-- not offered and nothing is touched.
local NAMES = {
	"PawnAddPluginScaleProvider", "PawnAddPluginScale", "PawnGetProviderScaleName",
	"PawnFindScaleTemplate", "PawnGetStatValuesForTemplate", "PawnGetClassInfo",
	"PawnGetSpecializationInfoForClassID", "PawnIsScaleVisible", "PawnSetScaleVisible",
	"PawnRecalculateScaleTotal",
}

function Sc.Available()
	for _, name in ipairs(NAMES) do
		if type(_G[name]) ~= "function" then return false end
	end
	return true
end

local function DB()
	AuctionArmory_PawnDB = type(AuctionArmory_PawnDB) == "table" and AuctionArmory_PawnDB or {}
	local db = AuctionArmory_PawnDB
	db.swapped = type(db.swapped) == "table" and db.swapped or {}
	return db
end

function Sc.On() return DB().levelingScales == true end

---------------------------------------------------------------------------------------------
-- The weights
---------------------------------------------------------------------------------------------

-- How much of the leveling weights count at a level: all at 10 and below, none at 60.
function Sc.Fade(level)
	return math.max(0, math.min(1, (60 - (level or 60)) / 50))
end

-- One scale's weights at a level.
function Sc.ValuesAt(scale, level)
	local t, values = Sc.Fade(level), {}
	for stat, v in pairs(scale.at60) do values[stat] = v end
	for stat, v in pairs(scale.leveling) do values[stat] = (values[stat] or 0) + t * v end
	return values
end

function Sc.ScaleName(scale)
	return PawnGetProviderScaleName(PROVIDER, scale.key)
end

-- Adds (or updates) every scale with the weights for a level.
local function AddScales(level)
	Sc.Level = level
	for _, scale in ipairs(ns.ScaleData) do
		-- Item types the class can never use, from Pawn's own class template.
		local values = {}
		local template = PawnFindScaleTemplate(scale.classID)
		if template then
			for stat, v in pairs(PawnGetStatValuesForTemplate(template, true)) do values[stat] = v end
		end
		for stat, v in pairs(Sc.ValuesAt(scale, level)) do values[stat] = v end

		local _, classFile = PawnGetClassInfo(scale.classID)
		local color = classFile and RAID_CLASS_COLORS[classFile] and RAID_CLASS_COLORS[classFile].colorStr
		color = color and color:sub(3) or "ffffff"
		PawnAddPluginScale(PROVIDER, scale.key, scale.label, color, values)

		-- The default scale (DefaultScale in Pawn.lua) is picked by class and talent tree.
		local pawnScale = PawnCommon.Scales[Sc.ScaleName(scale)]
		if pawnScale then
			pawnScale.ClassID, pawnScale.SpecID = scale.classID, scale.specID
			pawnScale.Role = select(5, PawnGetSpecializationInfoForClassID(scale.classID, scale.specID))
		end
	end
end

---------------------------------------------------------------------------------------------
-- Swapping them in and out, per character
---------------------------------------------------------------------------------------------

-- What Pawn's start-up does for every scale once its providers have added theirs: its error
-- check, then the totals and best gems; then its item cache and tooltips start over. Pawn does
-- none of it for a provider that registers later (the setting ticked mid-session), and a scale
-- without it breaks Pawn's tooltips and bag icons until a reload.
local function Settle()
	for _, scale in ipairs(ns.ScaleData) do
		local name = Sc.ScaleName(scale)
		if PawnCorrectScaleErrors then PawnCorrectScaleErrors(name) end
		PawnRecalculateScaleTotal(name)
	end
	if PawnClearCache then PawnClearCache() end
	if PawnResetTooltips then PawnResetTooltips() end
end

local registered = false -- the provider is registered with Pawn this session
local added = false      -- and Pawn has asked it for its scales

-- On: for each talent tree the character showed a scale for (from another provider), this
-- addon's scale for that tree; with none (a tank's tree), the class's first. The class's other
-- shown scales are hidden. Other classes' scales and the player's own are left alone.
local function SwapIn(who)
	local _, _, classID = UnitClass("player")
	local trees, hid = {}, {}
	for name, scale in pairs(PawnCommon.Scales) do
		if scale.ClassID == classID and scale.Provider ~= PROVIDER and PawnIsScaleVisible(name) then
			if scale.SpecID then trees[scale.SpecID] = true end
			PawnSetScaleVisible(name, false)
			hid[#hid + 1] = name
		end
	end
	local show, first = {}, nil
	for _, scale in ipairs(ns.ScaleData) do
		if scale.classID == classID and scale.default then
			first = first or scale
			if trees[scale.specID] then show[#show + 1] = scale end
		end
	end
	if #show == 0 and first then show[1] = first end
	local showed, labels = {}, {}
	for _, scale in ipairs(show) do
		PawnSetScaleVisible(Sc.ScaleName(scale), true)
		showed[#showed + 1] = Sc.ScaleName(scale)
		labels[#labels + 1] = scale.label
	end
	DB().swapped[who] = { hid = hid, showed = showed }
	if #labels > 0 then
		print(("|cffe6cc80AuctionArmory:|r Pawn now shows %s in place of %d other scale(s).")
			:format(table.concat(labels, ", "), #hid))
	end
end

-- Off: the character's swap undone. A scale that is gone since is skipped.
local function SwapOut(who, record)
	for _, name in ipairs(record.showed or {}) do
		if PawnCommon.Scales[name] then PawnSetScaleVisible(name, false) end
	end
	for _, name in ipairs(record.hid or {}) do
		if PawnCommon.Scales[name] then PawnSetScaleVisible(name, true) end
	end
	DB().swapped[who] = nil
	print("|cffe6cc80AuctionArmory:|r Pawn shows the scales it showed before the AA leveling scales.")
end

-- Brings the played character in line with the setting. Needs Pawn set up; does nothing
-- until it is.
function Sc.Sync()
	if not (Sc.Available() and type(PawnCommon) == "table" and type(PawnCommon.Scales) == "table") then return end
	local who = PawnPlayerFullName
	if not who then return end
	local record = DB().swapped[who]
	if Sc.On() then
		if added and not record then SwapIn(who) end
	elseif record then
		SwapOut(who, record)
	end
end

local function Register()
	if registered then return end
	registered = true
	PawnAddPluginScaleProvider(PROVIDER, "AuctionArmory leveling scales", function()
		AddScales(UnitLevel("player"))
		Settle()
		added = true
		Sc.Sync()
	end)
end

-- The setting. On registers the provider (Pawn then adds the scales, at once if it is set
-- up); either way the played character follows.
function Sc.Set(on)
	if not Sc.Available() then return end
	DB().levelingScales = on and true or false
	if on then Register() end
	Sc.Sync()
end

---------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------

local function Refresh(level)
	AddScales(level)
	Settle()
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LEVEL_UP")
frame:SetScript("OnEvent", function(_, event, arg)
	if event == "ADDON_LOADED" then
		-- The saved setting is there from now on.
		if arg == addonName and Sc.On() and Sc.Available() then Register() end
	elseif event == "PLAYER_LEVEL_UP" then
		-- A new level moves the weights a step toward the level-60 ones.
		if added and arg and arg ~= Sc.Level then
			C_Timer.After(1, function() Refresh(arg) end)
		end
	end
end)
