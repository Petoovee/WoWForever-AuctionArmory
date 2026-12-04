-- AuctionArmory: Settings
-- The settings page, a page in the game's own Settings window (AddOns list), opened from
-- the button on the tabs. It holds the scorer to use and, under the loaded one, that scorer's
-- own settings (Options in Scorer.lua). Everything else lives on the tabs.

local _, ns = ...
local S = {}
ns.Settings = S

local W = ns.Widgets
local panel, category
local scorerTicks = {}
local optionTicks, optionNotes = {}, {}
local scorerHeading, scorerNote, reload

local function Refresh()
	if not panel or not panel:IsVisible() then return end
	-- The scorers installed, one tick each. A change takes a reload: a loaded addon can't
	-- be unloaded.
	local installed = ns.Scorer.Installed()
	local loaded = ns.Scorer.Chosen()
	local want = ns.db.scorer or (loaded and loaded.addon)
	for _, t in ipairs(scorerTicks) do t:Hide() end
	for _, t in ipairs(optionTicks) do t:Hide() end
	for _, n in ipairs(optionNotes) do n:Hide() end
	local y = -92
	local shownOption = 0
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
		t:SetLabel(s.label .. "  |cff8c8780" .. s.addon .. "|r")
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", 18, y)
		t:SetChecked(s.addon == want)
		t:Show()
		y = y - 24
		-- The loaded scorer's own settings, indented under it. They take effect at once.
		if loaded and s.addon == loaded.addon then
			for _, o in ipairs(ns.Scorer.Options()) do
				shownOption = shownOption + 1
				local ot = optionTicks[shownOption]
				if not ot then
					ot = W.Tick(panel, "", function(on, self)
						local ok, err = pcall(self.option.Set, on and true or false)
						if not ok then
							local handler = geterrorhandler and geterrorhandler()
							if handler then handler(err) end
						end
						Refresh()
					end)
					optionTicks[shownOption] = ot
					local note = W.Text(panel, 11, "dim")
					note:SetWidth(480)
					note:SetWordWrap(true)
					optionNotes[shownOption] = note
				end
				ot.option = o
				ot:SetLabel(o.label)
				ot:ClearAllPoints()
				ot:SetPoint("TOPLEFT", 40, y)
				local okGet, on = pcall(o.Get)
				ot:SetChecked(okGet and on == true)
				ot:Show()
				y = y - 22
				local note = optionNotes[shownOption]
				if o.note then
					note:SetText(o.note)
					note:ClearAllPoints()
					note:SetPoint("TOPLEFT", 62, y)
					note:Show()
					y = y - (note:GetStringHeight() or 12) - 6
				end
			end
		end
	end
	local switching = loaded and want ~= loaded.addon
	if #installed == 0 then
		scorerNote:SetText("None installed. Without one nothing is scored; AuctionArmory_Pawn scores with Pawn.")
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
