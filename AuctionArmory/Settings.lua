-- AuctionArmory: Settings
-- The settings page, a page in the game's own Settings window (AddOns list), opened from
-- the button on the tabs. It holds the scorer to use, with Gear Judge's own option under it
-- (whether the best set is simulated). Everything else lives on the tabs.

local _, ns = ...
local S = {}
ns.Settings = S

local W = ns.Widgets
local panel, category
local scorerTicks = {}
local scorerHeading, scorerNote, reload
local simTick

-- The scorer whose entry has the simulation option under it: the one whose points don't
-- simply add up.
local SIM_SCORER = "AuctionArmory_GearJudge"

local function Refresh()
	if not panel or not panel:IsVisible() then return end
	-- The scorers installed, one tick each. A change takes a reload: a loaded addon can't
	-- be unloaded.
	local installed = ns.Scorer.Installed()
	local loaded = ns.Scorer.Chosen()
	local want = ns.db.scorer or (loaded and loaded.addon)
	for _, t in ipairs(scorerTicks) do t:Hide() end
	simTick:Hide()
	local y = -92
	for i, s in ipairs(installed) do
		local t = scorerTicks[i]
		if not t then
			t = W.Tick(panel, "", function(_, self)
				ns.db.scorer = self.addon
				Refresh()
			end)
			scorerTicks[i] = t
		end
		t.addon = s.addon
		t:SetLabel(s.label .. "  |cff8c8780" .. s.addon .. (s.loadable and "" or ", can't load") .. "|r")
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", 18, y)
		t:SetChecked(s.addon == want)
		t:Show()
		y = y - 24
		if s.addon == SIM_SCORER then
			-- Its option, indented under it; dimmed while it isn't the scorer in use.
			simTick:ClearAllPoints()
			simTick:SetPoint("TOPLEFT", 42, y)
			simTick:SetChecked(ns.db.budget.simulate)
			simTick:SetDim(not (loaded and loaded.addon == s.addon and ns.Scorer.Has("GearValue")))
			simTick:Show()
			y = y - 24
		end
	end
	local switching = loaded and want ~= loaded.addon
	if #installed == 0 then
		scorerNote:SetText("None installed. Without one nothing is scored; AuctionArmory_Pawn scores with Pawn, AuctionArmory_GearJudge with Sharpie's Gear Judge.")
	elseif switching then
		scorerNote:SetText("Reload to switch. Until then " .. loaded.label .. " keeps scoring.")
	else
		scorerNote:SetText(ns.Scorer.Problem() or "Scoring with " .. ns.Scorer.Label() .. ".")
	end
	scorerNote:ClearAllPoints()
	scorerNote:SetPoint("TOPLEFT", 16, y - 2)
	reload:SetShown(switching and true or false)
end

local function Create()
	panel = CreateFrame("Frame")
	panel.name = ns.TITLE

	local title = W.Heading(panel, ns.TITLE, 16)
	title:SetPoint("TOPLEFT", 16, -16)
	local sub = W.Text(panel, 12, "dim")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	sub:SetText("Upgrades and consumables from the auction house, scored by a scorer addon. Filters and the scale live on the tabs.")

	scorerHeading = W.Heading(panel, "Scored with", 12)
	scorerHeading:SetPoint("TOPLEFT", 16, -70)
	scorerNote = W.Text(panel, 11, "dim")
	scorerNote:SetWidth(520)
	reload = W.Button(panel, "Reload", 80, 20, function() ReloadUI() end)
	reload:SetPoint("TOPLEFT", scorerNote, "BOTTOMLEFT", 0, -6)
	reload:Hide()

	simTick = W.Tick(panel, "Simulate the best set (testing)", function(on)
		ns.db.budget.simulate = on
		ns.Send("BUDGET_CHANGED")
	end)
	simTick.tip = "Finds the best outfit from what you wear and the offers within the budget: "
		.. "every slot keeps its item or takes an offer, and each outfit is scored whole by Gear "
		.. "Judge, so hit past a cap, set bonuses and meta gems count. Off: each item's gain is "
		.. "added up as if it were bought alone."
	simTick:Hide()

	panel:SetScript("OnShow", Refresh)

	if Settings and Settings.RegisterCanvasLayoutCategory then
		category = Settings.RegisterCanvasLayoutCategory(panel, ns.TITLE)
		Settings.RegisterAddOnCategory(category)
	elseif InterfaceOptions_AddCategory then
		InterfaceOptions_AddCategory(panel)
	end
end

function S.Open()
	if not panel then return end
	if Settings and Settings.OpenToCategory and category then
		Settings.OpenToCategory(category:GetID())
	elseif InterfaceOptionsFrame_OpenToCategory then
		InterfaceOptionsFrame_OpenToCategory(panel)
	end
end

ns.Listen("LOGIN", Create)
ns.Listen("SCORER_CHANGED", Refresh)
ns.Listen("SCORER_READY", Refresh)
