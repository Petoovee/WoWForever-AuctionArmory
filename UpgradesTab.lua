-- AuctionArmory: UpgradesTab
-- The Upgrades tab inside the auction house: one block per slot group with an amber heading
-- that folds away, the row tooltip, the status line, the scale field, and the Scan and
-- settings buttons. The best-set strip below the list is BudgetStrip's.
--   Columns: Item | Pick | Gain + meter | Buyout | Net cost | Per point | Buy

local _, ns = ...
local T = {}
ns.UpgradesTab = T

local W = ns.Widgets
local LibAHTab = LibStub("LibAHTab-1-0")

local ROW_HEIGHT = 20
local COLUMNS = {
	{ key = "item", title = "Item", width = 262 },
	{ key = "pick", title = "Pick", width = 92 },
	{ key = "gain", title = "Gain", width = 104 },
	{ key = "buyout", title = "Buyout", width = 84, right = true },
	{ key = "net", title = "Net cost", width = 84, right = true },
	{ key = "per", title = "Per point", width = 76, right = true },
	{ key = "buy", title = "", width = 46 },
}

local GROUP_NAMES = {
	HEAD = "INVTYPE_HEAD", NECK = "INVTYPE_NECK", SHOULDER = "INVTYPE_SHOULDER", BACK = "INVTYPE_CLOAK",
	CHEST = "INVTYPE_CHEST", WRIST = "INVTYPE_WRIST", HANDS = "INVTYPE_HAND", WAIST = "INVTYPE_WAIST",
	LEGS = "INVTYPE_LEGS", FEET = "INVTYPE_FEET", FINGER = "INVTYPE_FINGER", TRINKET = "INVTYPE_TRINKET",
	WEAPON = "AUCTION_CATEGORY_WEAPONS", RANGED = "INVTYPE_RANGED",
}
local GROUP_FALLBACK = { WEAPON = "Weapons", BACK = "Back", HANDS = "Hands" }

function T.GroupName(id)
	return _G[GROUP_NAMES[id] or ""] or GROUP_FALLBACK[id] or id
end

local PICKS = {
	upgrade = { "Best upgrade", "amber" },
	value = { "Best value", "green" },
	both = { "Best of both", "blue" },
}

local REASONS = {
	kind = "weapon kinds", untrained = "not trained", armor = "armor type", level = "level",
	gain = "too small a gain", afford = "can't afford", buyout = "buyout limit",
	worse = "worse deals", top = "Top N",
}

local frame, list, statusText, scaleField, filterField, activeText, scanButton
local view, current = nil, {}   -- current: card, scale, snap
local shownOnce = false

---------------------------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------------------------

local function Muted(card, fn)
	if card and not ns.Roster.IsMe(card) then ns.Pawn.Muted(fn) else fn() end
end

local function RowTooltip(rowFrame)
	local line = rowFrame.line
	if not line or not line.row then return end
	local r = line.row
	local o = r.offer
	local card = current.card
	GameTooltip:SetOwner(rowFrame, "ANCHOR_RIGHT")
	Muted(card, function() GameTooltip:SetHyperlink(o.link) end)
	-- Notes: what the player is short of, and whom it is for.
	local notes = {}
	if not ns.Roster.IsMe(card) then notes[#notes + 1] = { "For " .. ns.Roster.Colored(card, card.key), "text" } end
	if o.usable == "untrained" then
		notes[#notes + 1] = { "Not trained yet: " .. (C_Item.GetItemSubClassInfo(o.classID, o.subClassID) or "?"), "amber" }
	end
	local money = GetMoney()
	if (o.buyout or 0) > money then
		notes[#notes + 1] = { "Short of " .. W.Money(o.buyout - money) .. " to buy it", "red" }
	end
	if not o.priceKnown then notes[#notes + 1] = { "Lowest price seen; not checked yet", "dim" } end
	if r.pct then
		notes[#notes + 1] = { ("Gain %s over what it replaces"):format(ns.GainText(r.gain, r.pct)), "green" }
	else
		notes[#notes + 1] = { ("Gain %s points (nothing there now)"):format(ns.Num(r.gain)), "green" }
	end
	if #notes > 0 then GameTooltip:AddLine(" ") end
	for _, n in ipairs(notes) do
		local c = W.COLORS[n[2]]
		GameTooltip:AddLine(n[1], c[1], c[2], c[3], true)
	end
	GameTooltip:Show()

	-- The worn item it replaces beside it (the alt's item when the list is for an alt).
	local replaced = current.snap and current.snap.slots[r.slot]
	if replaced and replaced.link and ShoppingTooltip1 then
		ShoppingTooltip1:SetOwner(GameTooltip, "ANCHOR_NONE")
		ShoppingTooltip1:ClearAllPoints()
		ShoppingTooltip1:SetPoint("TOPLEFT", GameTooltip, "TOPRIGHT", 4, 0)
		Muted(card, function() ShoppingTooltip1:SetHyperlink(replaced.link) end)
		ShoppingTooltip1:AddLine(" ")
		ShoppingTooltip1:AddLine(replaced.bought and "Bought, on its way" or "Worn now", 0.6, 0.6, 0.6)
		ShoppingTooltip1:Show()
	end
end

local function HideTooltips()
	GameTooltip:Hide()
	if ShoppingTooltip1 then ShoppingTooltip1:Hide() end
end

local function MakeRow(row)
	W.RowHighlight(row)
	row.cells = {}
	local x = 4
	for _, col in ipairs(COLUMNS) do
		if col.key == "item" then
			row.icon = row:CreateTexture(nil, "ARTWORK")
			row.icon:SetSize(16, 16)
			row.icon:SetPoint("LEFT", x, 0)
			row.fold = W.Fold(row)
			row.fold:SetPoint("LEFT", x + 2, 0)
			local fs = W.Text(row, 12)
			fs:SetPoint("LEFT", x + 20, 0)
			fs:SetWidth(col.width - 24)
			row.cells.item = fs
		elseif col.key == "gain" then
			local fs = W.Text(row, 12, "green", "RIGHT")
			fs:SetPoint("LEFT", x, 0)
			fs:SetWidth(42)
			row.cells.gain = fs
			row.meter = W.Meter(row, col.width - 52, 6)
			row.meter:SetPoint("LEFT", x + 48, 0)
		elseif col.key == "buy" then
			row.buy = W.Button(row, "Buy", col.width - 6, 18, function(self)
				local r = self:GetParent().line and self:GetParent().line.row
				if r then ns.BuyBox.Gear(r, current.card) end
			end)
			row.buy:SetPoint("LEFT", x + 2, 0)
		else
			local fs = W.Text(row, 12, "text", col.right and "RIGHT" or "LEFT")
			fs:SetPoint("LEFT", x, 0)
			fs:SetWidth(col.width - 8)
			row.cells[col.key] = fs
		end
		x = x + col.width
	end
	row:SetScript("OnEnter", RowTooltip)
	row:SetScript("OnLeave", HideTooltips)
	row:SetScript("OnClick", function(self)
		local line = self.line
		if line and line.heading then
			local c = ns.db.upgrades.collapsed
			c[line.group.id] = not c[line.group.id] or nil
			T.Refresh()
		elseif line and line.row and IsModifiedClick("CHATLINK") then
			ChatEdit_InsertLink(line.row.offer.link)
		end
	end)
end

local function HELD(equipLoc)
	return _G[equipLoc or ""] or ""
end

local function FillRow(row, line)
	local cells = row.cells
	if line.heading then
		row.icon:Hide()
		row.fold:Show()
		row.fold:SetOpen(not line.collapsed)
		cells.item:SetText(T.GroupName(line.group.id):upper() .. "  |cff8c8780" .. #line.group.rows .. "|r")
		W.SetColor(cells.item, "amber")
		for _, k in ipairs({ "pick", "gain", "buyout", "net", "per" }) do cells[k]:SetText("") end
		row.meter:Hide()
		row.buy:Hide()
		return
	end
	local r = line.row
	local o = r.offer
	row.fold:Hide()
	row.icon:Show()
	row.icon:SetTexture(o.icon)
	W.SetColor(cells.item, "text")
	local text = W.QualityName(o.name, o.quality)
	if line.groupID == "WEAPON" then
		local held = HELD(o.equipLoc)
		local hand = r.slot == ns.Compare.OFFHAND and (o.equipLoc == "INVTYPE_WEAPON") and " → off hand" or ""
		text = text .. " |cff8c8780" .. held .. hand .. "|r"
	end
	cells.item:SetText(text)
	local pick = r.pick and PICKS[r.pick]
	cells.pick:SetText(pick and pick[1] or "")
	if pick then W.SetColor(cells.pick, pick[2]) end
	cells.gain:SetText(ns.GainText(r.gain, r.pct))
	row.meter:Show()
	row.meter:SetValue(r.meter or 0)
	local priceColor = o.priceKnown and "text" or "dim"
	W.SetColor(cells.buyout, (o.buyout or 0) > GetMoney() and "red" or priceColor)
	W.FitMoney(cells.buyout, o.buyout or 0, COLUMNS[4].width - 8)
	W.SetColor(cells.net, priceColor)
	W.FitMoney(cells.net, r.net, COLUMNS[5].width - 8)
	W.SetColor(cells.per, priceColor)
	W.FitMoney(cells.per, r.perPoint, COLUMNS[6].width - 8)
	row.buy:Show()
	row.buy:SetEnabled(o.priceKnown and not o.gone and (o.buyout or 0) <= GetMoney() and not ns.Buy.Busy())
end

---------------------------------------------------------------------------------------------
-- Status line
---------------------------------------------------------------------------------------------

local function Summary()
	local parts = {}
	local n, slots = 0, 0
	for _, g in ipairs(view.groups) do
		n = n + #g.rows
		slots = slots + 1
	end
	if n == 0 then
		parts[1] = "No upgrades shown."
	else
		parts[1] = ("%d upgrade%s in %d slot%s."):format(n, n == 1 and "" or "s", slots, slots == 1 and "" or "s")
	end
	local out = {}
	for _, reason in ipairs(ns.Results.REASONS) do
		local k = view.leftOut[reason]
		if k and k > 0 then out[#out + 1] = REASONS[reason] .. " " .. k end
	end
	if #out > 0 then parts[#parts + 1] = "Left out: " .. table.concat(out, ", ") .. "." end
	return table.concat(parts, " ")
end

local function Status()
	if not statusText then return end
	local text, color = nil, "dim"
	local card = current.card
	if not ns.Pawn.Ready() then
		text = "Waiting for Pawn to finish loading…"
	elseif not current.scale then
		text = "Pawn has no scale for " .. (card and card.key or "this character") .. "."
	else
		text = ns.Scan.Status() or ns.Prices.Status()
		if text then color = "amber" end
		if not text then
			if not ns.Scan.HasResults() then
				text = "Press Scan to search the auction house."
			elseif view then
				text = Summary()
				local _, missing = ns.Gear.Snapshot(card, current.scale)
				if missing and missing > 0 then text = text .. (" %d worn items not loaded yet."):format(missing) end
			end
		end
	end
	statusText:SetText(text or "")
	W.SetColor(statusText, color)
end

---------------------------------------------------------------------------------------------
-- Building the list
---------------------------------------------------------------------------------------------

local function Lines()
	local lines = {}
	local collapsed = ns.db.upgrades.collapsed
	for _, g in ipairs(view.groups) do
		local closed = collapsed[g.id] and true or false
		lines[#lines + 1] = { heading = true, group = g, collapsed = closed }
		if not closed then
			for _, r in ipairs(g.rows) do lines[#lines + 1] = { row = r, groupID = g.id } end
		end
	end
	return lines
end

function T.Refresh()
	if not list then return end
	list:SetLines(view and Lines() or {}, true)
	Status()
end

local function Rebuild()
	if not frame or not frame:IsShown() then return end
	local card = ns.Roster.Target()
	local isMe = ns.Roster.IsMe(card)
	local scale = card and ns.Pawn.Ready() and ns.Pawn.ScaleFor(card, isMe) or nil
	current.card, current.scale = card, scale
	T.UpdateScaleField()
	filterField:SetLabel("Filters")
	local setShown = ns.BudgetStrip.Shown()
	activeText:SetText(ns.Filters.UpgradesActive(card, setShown))
	scanButton:SetEnabled(ns.Queue.IsOpen() and scale ~= nil and not ns.Scan.Running())

	if not scale then
		view = nil
		current.snap = nil
		T.Refresh()
		return
	end
	-- Rows the last scan didn't read (it stopped below this character's level, didn't ask for
	-- a kind it wears, or started above its level floor): a new scan. Otherwise, for another
	-- character or another scale, the rows read already are scored again.
	local who, whoScale = ns.Scan.Who()
	if ns.Scan.HasResults() and not ns.Scan.Running() and not ns.Scan.Covers(card) then
		ns.Scan.Start(card, scale)
	elseif ns.Scan.HasResults() and (who ~= card or whoScale ~= scale) then
		ns.Scan.Rescore(card, scale)
	end
	local offers = ns.Scan.Offers()
	local snap = ns.Gear.Snapshot(card, scale)
	current.snap = snap
	if not offers or not snap then
		view = nil
		T.Refresh()
		return
	end
	local opts = ns.Filters.UpgradesOptions(card, scale, setShown)
	if setShown then
		opts.set = ns.BudgetStrip.Set(ns.Results.Eligible(offers, opts), snap)
	end
	view = ns.Results.Build(offers, snap, opts)
	ns.Prices.Want(view.visible, #offers - #view.visible)
	T.Refresh()
end

T.Rebuild = ns.Debounce(0.1, Rebuild)

---------------------------------------------------------------------------------------------
-- The scale field: whom the lists are for and on which scale
---------------------------------------------------------------------------------------------

-- The scale field's text for a card and scale.
function T.ScaleLabel(card, scale)
	if not card then return "" end
	local label = scale and ns.Pawn.ScaleLabel(scale) or "No scale"
	if not ns.Roster.IsMe(card) then label = (card.name or card.key) .. ": " .. label end
	return label
end

function T.UpdateScaleField()
	if not scaleField then return end
	scaleField:SetLabel(T.ScaleLabel(current.card, current.scale))
end

local function BuildScaleMenu(menu)
	T.FillScaleMenu(menu)
end

-- The scale field's menu, shared with the Consumables tab.
function T.FillScaleMenu(menu)
	local target = ns.Roster.Target()
	for _, card in ipairs(ns.Roster.All()) do
		local isMe = ns.Roster.IsMe(card)
		local scales = ns.Pawn.ScalesFor(card, isMe)
		menu:Heading(card.key .. (isMe and " (you)" or ""))
		if #scales == 0 then
			menu:Tick("|cff8c8780No Pawn scale|r", false, function() end, { dim = true })
		end
		local chosen = ns.Pawn.ScaleFor(card, isMe)
		for _, scale in ipairs(scales) do
			menu:Choice(ns.Pawn.ScaleLabel(scale), card == target and scale == chosen, function()
				card.scale = scale
				ns.Roster.SetTarget(card.key)
				W.CloseMenu()
				T.Rebuild()
			end)
		end
		menu:Gap()
	end
end

---------------------------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------------------------

local function Create()
	frame = W.Panel(AuctionHouseFrame, "AuctionArmoryUpgradesFrame")
	frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 4, -24)
	frame:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, 4)
	frame:SetFrameLevel(AuctionHouseFrame:GetFrameLevel() + 20)
	frame:EnableMouse(true)

	scaleField = W.Dropdown(frame, 230, BuildScaleMenu, 260)
	scaleField:SetPoint("TOPLEFT", 12, -12)

	filterField = W.Dropdown(frame, 100, function(menu)
		ns.Filters.BuildUpgrades(menu, { card = current.card, scale = current.scale,
			setShown = ns.BudgetStrip.Shown(), reopen = function() filterField:Reopen() end })
	end, 260)
	filterField:SetPoint("LEFT", scaleField, "RIGHT", 8, 0)
	filterField:SetLabel("Filters")

	activeText = W.Text(frame, 11, "dim")
	activeText:SetPoint("LEFT", filterField, "RIGHT", 8, 0)
	activeText:SetWidth(270)

	local settings = W.Button(frame, "Settings", 74, 22, function() ns.Settings.Open() end)
	settings:SetPoint("TOPRIGHT", -12, -12)
	scanButton = W.Button(frame, "Scan", 90, 22, function()
		local card = ns.Roster.Target()
		local scale = current.scale
		if card and scale then ns.Scan.Start(card, scale) end
		T.Rebuild()
	end)
	scanButton:SetPoint("RIGHT", settings, "LEFT", -6, 0)

	statusText = W.Text(frame, 12, "dim")
	statusText:SetPoint("TOPLEFT", 14, -42)
	statusText:SetPoint("RIGHT", -14, 0)

	-- Column titles.
	local x = 18
	for _, col in ipairs(COLUMNS) do
		local h = W.Heading(frame, col.title, 10)
		h:SetJustifyH(col.right and "RIGHT" or "LEFT")
		h:SetWidth(col.width - 8)
		h:SetPoint("TOPLEFT", x + (col.key == "item" and 20 or 0), -64)
		x = x + col.width
	end

	local inset = CreateFrame("Frame", nil, frame)
	W.Skin(inset, "inset", 8)
	inset:SetPoint("TOPLEFT", 8, -78)
	inset:SetPoint("BOTTOMRIGHT", -8, 44)

	list = W.List(inset, ROW_HEIGHT, MakeRow, FillRow)
	list:SetPoint("TOPLEFT", 6, -4)
	list:SetPoint("BOTTOMRIGHT", -4, 4)

	ns.BudgetStrip.Create(frame)

	frame:SetScript("OnShow", function()
		T.Rebuild()
		-- The first time the tab is shown at an auction house, it scans.
		if not shownOnce and not ns.Scan.Running() then
			shownOnce = true
			C_Timer.After(0.2, function()
				local card = ns.Roster.Target()
				if frame:IsShown() and card and current.scale and not ns.Scan.HasResults() then
					ns.Scan.Start(card, current.scale)
					T.Rebuild()
				end
			end)
		end
	end)
	frame:SetScript("OnHide", function()
		W.CloseMenu()
		HideTooltips()
	end)
	frame:Hide()
end

-- The game loads its auction house window on this event too: if it isn't there yet, the
-- tab is made a moment later.
local function MakeTab()
	if frame then return end
	if not AuctionHouseFrame then
		C_Timer.After(0, MakeTab)
		return
	end
	Create()
	LibAHTab:CreateTab("AuctionArmoryUpgrades", frame, "Upgrades", "AuctionArmory: Upgrades")
end

ns.On("AUCTION_HOUSE_SHOW", function()
	shownOnce = false
	MakeTab()
end)

for _, message in ipairs({ "OFFERS_CHANGED", "FILTERS_CHANGED", "GEAR_CHANGED", "TARGET_CHANGED",
	"SCALES_CHANGED", "PAWN_READY", "CARDS_CHANGED", "BUDGET_CHANGED", "PURCHASED" }) do
	ns.Listen(message, function() T.Rebuild() end)
end
ns.Listen("SCAN_CHANGED", function()
	if frame and frame:IsShown() then
		scanButton:SetEnabled(ns.Queue.IsOpen() and current.scale ~= nil and not ns.Scan.Running())
		Status()
	end
end)
ns.On("PLAYER_MONEY", function() T.Rebuild() end)
