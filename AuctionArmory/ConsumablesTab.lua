-- AuctionArmory: ConsumablesTab
-- The Consumables tab: one block per subcategory (the game's own names), what has a score
-- first. Columns: Item | Effect | Score | Price each | In stock | Buy.
-- Consumables have no net cost: they are used up, not sold back.

local _, ns = ...
local CT = {}
ns.ConsumablesTab = CT

local W = ns.Widgets
local LibAHTab = LibStub("LibAHTab-1-0")

local ROW_HEIGHT = 20
local COLUMNS = {
	{ key = "item", title = "Item", width = 220 },
	{ key = "effect", title = "Effect", width = 250 },
	{ key = "score", title = "Score", width = 60, right = true },
	{ key = "price", title = "Price each", width = 92, right = true },
	{ key = "stock", title = "In stock", width = 70, right = true },
	{ key = "buy", title = "", width = 46 },
}

local frame, list, statusText, scaleField, filterField, activeText, scanButton
local view
local current = {}
local shownOnce = false

local CONSUMABLE_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Consumable or 0

-- The game's own name of a subcategory.
local function SubName(sub)
	return C_Item.GetItemSubClassInfo(CONSUMABLE_CLASS, sub) or "Other"
end

---------------------------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------------------------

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
		elseif col.key == "buy" then
			row.buy = W.Button(row, "Buy", col.width - 6, 18, function(self)
				local r = self:GetParent().line and self:GetParent().line.row
				-- Step 1 of buying goes out from this click.
				if r then ns.BuyBox.Consumable(r) end
			end)
			row.buy:SetPoint("LEFT", x + 2, 0)
		else
			local fs = W.Text(row, 12, col.key == "effect" and "dim" or "text", col.right and "RIGHT" or "LEFT")
			fs:SetPoint("LEFT", x, 0)
			fs:SetWidth(col.width - 8)
			row.cells[col.key] = fs
		end
		x = x + col.width
	end
	row:SetScript("OnEnter", function(self)
		local line = self.line
		if not line or not line.row then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		local card = current.card
		local function Set() GameTooltip:SetHyperlink(line.row.link) end
		if card and not ns.Roster.IsMe(card) then ns.Scorer.Muted(Set) else Set() end
		local j = line.row.judged
		GameTooltip:AddLine(" ")
		if j.class == "score" then
			GameTooltip:AddLine(("Worth %s points on %s"):format(ns.Num(j.score), ns.Scorer.ScaleLabel(current.scale)), 0.35, 0.85, 0.4)
		elseif j.class == "unknown" then
			GameTooltip:AddLine("AuctionArmory's data doesn't know this one.", 0.6, 0.6, 0.6)
		elseif j.class == "useless" then
			GameTooltip:AddLine("Of no use on this scale.", 0.6, 0.6, 0.6)
		end
		if (line.row.minPrice or 0) > GetMoney() then
			GameTooltip:AddLine("Short of " .. W.Money(line.row.minPrice - GetMoney()), 0.95, 0.35, 0.3)
		end
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	row:SetScript("OnClick", function(self)
		local line = self.line
		if line and line.heading then
			local c = ns.db.consumables.collapsed
			c[line.group.subClassID] = not c[line.group.subClassID] or nil
			CT.Refresh()
		elseif line and line.row and IsModifiedClick("CHATLINK") then
			ChatEdit_InsertLink(line.row.link)
		end
	end)
end

local function FillRow(row, line)
	local c = row.cells
	if line.heading then
		row.icon:Hide()
		row.fold:Show()
		row.fold:SetOpen(not line.collapsed)
		c.item:SetText(SubName(line.group.subClassID):upper() .. "  |cff8c8780" .. #line.group.rows .. "|r")
		W.SetColor(c.item, "amber")
		for _, k in ipairs({ "effect", "score", "price", "stock" }) do c[k]:SetText("") end
		row.buy:Hide()
		return
	end
	local r = line.row
	row.fold:Hide()
	row.icon:Show()
	row.icon:SetTexture(r.icon)
	W.SetColor(c.item, "text")
	c.item:SetText(W.QualityName(r.name, r.quality))
	local effect = (r.useText or ""):gsub("^[^:]*:%s*", "", 1)
	c.effect:SetText(effect)
	local j = r.judged
	if j.class == "score" then
		c.score:SetText(ns.Num(j.score))
		W.SetColor(c.score, "green")
	elseif j.class == "restore" then
		c.score:SetText(j.health and j.health > 0 and "health" or "mana")
		W.SetColor(c.score, "dim")
	else
		c.score:SetText(j.class == "unknown" and "?" or "–")
		W.SetColor(c.score, "dim")
	end
	W.SetColor(c.price, (r.minPrice or 0) > GetMoney() and "red" or "text")
	W.FitMoney(c.price, r.minPrice or 0, COLUMNS[4].width - 8)
	c.stock:SetText(BreakUpLargeNumbers and BreakUpLargeNumbers(r.quantity or 0) or tostring(r.quantity or 0))
	row.buy:Show()
	row.buy:SetEnabled((r.quantity or 0) > 0 and (r.minPrice or 0) <= GetMoney() and not ns.Buy.Busy())
end

---------------------------------------------------------------------------------------------
-- Building the list
---------------------------------------------------------------------------------------------

local function Lines()
	local lines = {}
	local collapsed = ns.db.consumables.collapsed
	for _, g in ipairs(view.groups) do
		local closed = collapsed[g.subClassID] and true or false
		lines[#lines + 1] = { heading = true, group = g, collapsed = closed }
		if not closed then
			for _, r in ipairs(g.rows) do lines[#lines + 1] = { row = r } end
		end
	end
	return lines
end

local function Status()
	local text, color = ns.ConsumableScan.Status(), "amber"
	if not text then
		color = "dim"
		local who = ns.ConsumableScan.Who()
		if not ns.Scorer.Ready() then
			text = ns.Scorer.Problem()
		elseif not ns.ConsumableScan.Rows() then
			text = "Press Scan to search the auction house."
		elseif who ~= current.card then
			text = "This list was made for " .. (who and who.key or "someone else") .. ". Scan again for " .. current.card.key .. "."
		elseif view then
			local n = 0
			for _, g in ipairs(view.groups) do n = n + #g.rows end
			text = ("%d consumable%s."):format(n, n == 1 and "" or "s")
			if view.leftOut > 0 then text = text .. (" %d left out by the filters."):format(view.leftOut) end
			if not next(ns.ConsumableData or {}) then text = text .. " No consumable data loaded: nothing can be scored." end
		end
	end
	statusText:SetText(text or "")
	W.SetColor(statusText, color)
end

function CT.Refresh()
	if not list then return end
	list:SetLines(view and Lines() or {}, true)
	Status()
end

local function Rebuild()
	if not frame or not frame:IsShown() then return end
	local card = ns.Roster.Target()
	local scale = card and ns.Scorer.Ready() and ns.Scorer.ScaleFor(card, ns.Roster.IsMe(card)) or nil
	current.card, current.scale = card, scale
	scaleField:SetLabel(ns.UpgradesTab.ScaleLabel(card, scale))
	activeText:SetText(ns.Filters.ConsumablesActive())
	scanButton:SetEnabled(ns.Queue.IsOpen() and card ~= nil and not ns.ConsumableScan.Running())
	local rows = ns.ConsumableScan.Rows()
	if not rows or not card then
		view = nil
		CT.Refresh()
		return
	end
	local c = ns.db.consumables
	local scores = {}
	view = ns.Consumables.Build(rows, {
		data = ns.ConsumableData or {},
		value = function(stats)
			if not scale then return nil end
			local v = scores[stats]
			if v == nil then
				v = ns.Scorer.StatsValue(stats, scale, card.mana) or false
				scores[stats] = v
			end
			return v or nil
		end,
		hasMana = card.mana,
		money = GetMoney(), afford = c.afford, best = c.best, all = c.all,
	})
	CT.Refresh()
end
CT.Rebuild = ns.Debounce(0.1, Rebuild)

local function Scan()
	local card = ns.Roster.Target()
	if card then ns.ConsumableScan.Start(card) end
	CT.Rebuild()
end

local function Create()
	frame = W.Panel(AuctionHouseFrame, "AuctionArmoryConsumablesFrame")
	frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 4, -24)
	frame:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, 4)
	frame:SetFrameLevel(AuctionHouseFrame:GetFrameLevel() + 20)
	frame:EnableMouse(true)

	scaleField = W.Dropdown(frame, 230, function(menu) ns.UpgradesTab.FillScaleMenu(menu) end, 260)
	scaleField:SetPoint("TOPLEFT", 12, -12)
	filterField = W.Dropdown(frame, 100, function(menu) ns.Filters.BuildConsumables(menu) end, 240)
	filterField:SetPoint("LEFT", scaleField, "RIGHT", 8, 0)
	filterField:SetLabel("Filters")
	activeText = W.Text(frame, 11, "dim")
	activeText:SetPoint("LEFT", filterField, "RIGHT", 8, 0)
	activeText:SetWidth(270)

	local settings = W.Button(frame, "Settings", 74, 22, function() ns.Settings.Open() end)
	settings:SetPoint("TOPRIGHT", -12, -12)
	scanButton = W.Button(frame, "Scan", 90, 22, Scan)
	scanButton:SetPoint("RIGHT", settings, "LEFT", -6, 0)

	statusText = W.Text(frame, 12, "dim")
	statusText:SetPoint("TOPLEFT", 14, -42)
	statusText:SetPoint("RIGHT", -14, 0)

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
	inset:SetPoint("BOTTOMRIGHT", -8, 10)
	list = W.List(inset, ROW_HEIGHT, MakeRow, FillRow)
	list:SetPoint("TOPLEFT", 6, -4)
	list:SetPoint("BOTTOMRIGHT", -4, 4)

	frame:SetScript("OnShow", function()
		CT.Rebuild()
		if not shownOnce then
			shownOnce = true
			C_Timer.After(0.2, function()
				if frame:IsShown() and not ns.ConsumableScan.Rows() and not ns.ConsumableScan.Running() then Scan() end
			end)
		end
	end)
	frame:SetScript("OnHide", function()
		W.CloseMenu()
		GameTooltip:Hide()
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
	LibAHTab:CreateTab("AuctionArmoryConsumables", frame, "Consumables", "AuctionArmory: Consumables")
end

ns.On("AUCTION_HOUSE_SHOW", function()
	shownOnce = false
	MakeTab()
end)

for _, message in ipairs({ "CONSUMABLES_CHANGED", "FILTERS_CHANGED", "TARGET_CHANGED", "SCALES_CHANGED",
	"SCORER_READY", "SCORER_CHANGED", "CARDS_CHANGED", "PURCHASED" }) do
	ns.Listen(message, function() CT.Rebuild() end)
end
ns.On("PLAYER_MONEY", function() CT.Rebuild() end)
