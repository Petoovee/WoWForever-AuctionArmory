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

-- The data's stats as the Effect column says them, in this order. pct: a chance, in percent.
local STAT_TEXT = {
	{ "ITEM_MOD_STRENGTH_SHORT", "Strength" },
	{ "ITEM_MOD_AGILITY_SHORT", "Agility" },
	{ "ITEM_MOD_STAMINA_SHORT", "Stamina" },
	{ "ITEM_MOD_INTELLECT_SHORT", "Intellect" },
	{ "ITEM_MOD_SPIRIT_SHORT", "Spirit" },
	{ "ITEM_MOD_HEALTH_SHORT", "Health" },
	{ "ITEM_MOD_MANA_SHORT", "Mana" },
	{ "ITEM_MOD_ATTACK_POWER_SHORT", "Attack Power" },
	{ "ITEM_MOD_RANGED_ATTACK_POWER_SHORT", "Ranged Attack Power" },
	{ "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT", "Spell Damage" },
	{ "SPELL_SCHOOL1_DAMAGE", "Holy Spell Damage" },
	{ "SPELL_SCHOOL2_DAMAGE", "Fire Spell Damage" },
	{ "SPELL_SCHOOL3_DAMAGE", "Nature Spell Damage" },
	{ "SPELL_SCHOOL4_DAMAGE", "Frost Spell Damage" },
	{ "SPELL_SCHOOL5_DAMAGE", "Shadow Spell Damage" },
	{ "SPELL_SCHOOL6_DAMAGE", "Arcane Spell Damage" },
	{ "ITEM_MOD_SPELL_HEALING_DONE_SHORT", "Healing" },
	{ "CRIT_ANY", "Crit", pct = true },
	{ "ITEM_MOD_CRIT_RATING_SHORT", "Crit", pct = true },
	{ "ITEM_MOD_CRIT_SPELL_RATING_SHORT", "Spell Crit", pct = true },
	{ "HIT_ANY", "Hit", pct = true },
	{ "ITEM_MOD_HIT_RATING_SHORT", "Hit", pct = true },
	{ "ITEM_MOD_HIT_SPELL_RATING_SHORT", "Spell Hit", pct = true },
	{ "ITEM_MOD_DODGE_RATING_SHORT", "Dodge", pct = true },
	{ "ITEM_MOD_PARRY_RATING_SHORT", "Parry", pct = true },
	{ "ITEM_MOD_BLOCK_RATING_SHORT", "Block", pct = true },
	{ "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "Defense" },
	{ "RESISTANCE0_NAME", "Armor" },
	{ "RESIST_ALL", "All Resistances" },
	{ "RESISTANCE1_NAME", "Holy Resistance" },
	{ "RESISTANCE2_NAME", "Fire Resistance" },
	{ "RESISTANCE3_NAME", "Nature Resistance" },
	{ "RESISTANCE4_NAME", "Frost Resistance" },
	{ "RESISTANCE5_NAME", "Shadow Resistance" },
	{ "RESISTANCE6_NAME", "Arcane Resistance" },
	{ "ITEM_MOD_MANA_REGENERATION_SHORT", "Mana per 5 sec" },
	{ "ITEM_MOD_HEALTH_REGEN_SHORT", "Health per 5 sec" },
}
local STAT_KNOWN = {}
for _, st in ipairs(STAT_TEXT) do STAT_KNOWN[st[1]] = true end

-- Subcategories whose stats are the buyer's own: Potions, Elixirs, Flasks, Scrolls, Food &
-- Drink, and what goes on gear (kits, enchants). Not Other: a Bag of Marbles' -25% Hit is the
-- target's.
local STATS_SAID = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true }

-- What more weapon damage (a scope, a sharpening stone) is worth: on each worn weapon it fits
-- (mask: bit n for weapon subclass n; nil for any), as damage per second at that weapon's
-- speed, valued in that slot; the best of them. 0 when no worn weapon fits; nil when the
-- scorer can't say.
--   value  function(stats, slot) -> the scorer's points, or nil
local WEAPON_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Weapon or 2

local function Fits(mask, subClassID)
	if not mask then return true end
	return math.floor(mask / 2 ^ subClassID) % 2 == 1
end

local function Speed(slot)
	if slot == 18 then
		local speed = UnitRangedDamage and UnitRangedDamage("player")
		return speed
	end
	if not UnitAttackSpeed then return nil end
	local main, off = UnitAttackSpeed("player")
	if slot == 16 then return main end
	return off
end

function CT.WeaponDamageValue(damage, mask, value)
	local best = 0
	for _, slot in ipairs({ 16, 17, 18 }) do
		local link = GetInventoryItemLink("player", slot)
		local classID, subClassID
		if link then classID, subClassID = select(6, C_Item.GetItemInfoInstant(link)) end
		local speed = classID == WEAPON_CLASS and subClassID and Fits(mask, subClassID) and Speed(slot)
		if speed and speed > 0 then
			local v = value({ ITEM_MOD_DAMAGE_PER_SECOND_SHORT = damage / speed }, slot)
			if v == nil then return nil end
			if v > best then best = v end
		end
	end
	return best
end

-- 30 -> "30 sec", 900 -> "15 min", 7200 -> "2 hours".
function CT.DurationText(seconds)
	if seconds % 3600 == 0 then
		local h = seconds / 3600
		return h .. (h == 1 and " hour" or " hours")
	elseif seconds % 60 == 0 then
		return (seconds / 60) .. " min"
	end
	return seconds .. " sec"
end

-- The buff's stats from the data ("+25 Agility, +2% Crit for 30 min"), or nil when the data
-- doesn't have them all.
local function StatsText(d)
	local s = d and d.s
	if not s or not next(s) then return nil end
	for key, v in pairs(s) do
		if v ~= 0 and not STAT_KNOWN[key] then return nil end
	end
	local parts = {}
	for _, st in ipairs(STAT_TEXT) do
		local key, v = st[1], s[st[1]]
		-- Attack Power that counts for ranged too is said once.
		local same = key == "ITEM_MOD_RANGED_ATTACK_POWER_SHORT" and s.ITEM_MOD_ATTACK_POWER_SHORT == v
		if v and v ~= 0 and not same then
			parts[#parts + 1] = (v > 0 and "+" or "") .. ns.Num(v) .. (st.pct and "% " or " ") .. st[2]
		end
	end
	if #parts == 0 then return nil end
	local text = table.concat(parts, ", ")
	if d.d then text = text .. " for " .. CT.DurationText(d.d) end
	return text
end

-- What the Effect column says. What the buff gives, from the data, when it is known: the
-- health or mana food restores and the well-fed experience bonus are left out, since food is
-- bought for the buff. Else the use text without "Use:", a "(1 Sec Cooldown)" and "Must remain
-- seated while eating."; for food the data doesn't know, still only its well-fed buff
-- ("...you will become well fed and gain 3 Intellect for 15 min.").
--   row   a scan row: itemID, subClassID, useText
--   data  the generated data (ConsumableData)
function CT.EffectText(row, data)
	local said = STATS_SAID[row.subClassID] and StatsText(data and data[row.itemID])
	if said then return said end
	local text = (row.useText or ""):gsub("^[^:]*:%s*", "", 1)
	local fed, long = text:match("[Ww]ell [Ff]ed and gain (.-) for ([^.]*)%.")
	if fed then return fed .. " for " .. long end
	text = text:gsub("%s*%([^)]*[Cc]ooldown%)", ""):gsub("%s*Must remain seated while eating%.", "")
	return text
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
		GameTooltip:SetHyperlink(line.row.link)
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
	c.effect:SetText(CT.EffectText(r, ns.ConsumableData))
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
		if not ns.Scorer.Ready() then
			text = ns.Scorer.Problem()
		elseif not ns.ConsumableScan.Rows() then
			text = "Press Scan to search the auction house."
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
	local card = ns.Roster.Me()
	local scale = card and ns.Scorer.Ready() and ns.Scorer.ScaleFor(card) or nil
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
	local weaponScores = {}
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
		weaponValue = function(damage, mask)
			if not scale then return nil end
			local key = damage .. ":" .. tostring(mask)
			local v = weaponScores[key]
			if v == nil then
				v = CT.WeaponDamageValue(damage, mask, function(stats, slot)
					return ns.Scorer.StatsValue(stats, scale, card.mana, slot)
				end) or false
				weaponScores[key] = v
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
	local card = ns.Roster.Me()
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

for _, message in ipairs({ "CONSUMABLES_CHANGED", "FILTERS_CHANGED", "SCALE_CHOSEN", "SCALES_CHANGED",
	"SCORER_READY", "SCORER_CHANGED", "CARD_CHANGED", "PURCHASED" }) do
	ns.Listen(message, function() CT.Rebuild() end)
end
ns.On("PLAYER_MONEY", function() CT.Rebuild() end)
