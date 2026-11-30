-- AuctionArmory: CraftBox
-- The materials box for a craft on the Upgrades list: the recipe when it has to be bought,
-- the materials to make first, and what to buy, each with what it costs. What the auction
-- house sells has a Buy button that opens the confirmation box (the four commodity steps)
-- at the count the craft needs. Vendor materials are bought at a vendor. What is in the
-- bags is not counted. Also the same cost lines for the row tooltip.

local _, ns = ...
local CB = {}
ns.CraftBox = CB

local W = ns.Widgets
local LINE_HEIGHT = 20
local WIDTH = 420

local box
local shown        -- { offer, card, parts = { line data } }

local FROM = { auction = "auction house", vendor = "vendor" }

-- The item's name in its color, its icon and its link; a stand-in while it loads.
local function Item(id)
	local name, link, quality, _, _, _, _, maxStack, _, icon = C_Item.GetItemInfo(id)
	if not name then
		ns.WhenItemLoaded(id, function() if box and box:IsShown() then CB.Refresh() end end)
		return { name = "item " .. id, quality = 1, icon = select(5, C_Item.GetItemInfoInstant(id)), maxStack = 1 }
	end
	return { name = name, link = link, quality = quality or 1, icon = icon, maxStack = maxStack or 1 }
end

---------------------------------------------------------------------------------------------
-- Cost lines in a tooltip
---------------------------------------------------------------------------------------------

-- Adds what the craft costs to a tooltip: the recipe, what to make first, what to buy.
function CB.AddCost(tooltip, craft)
	local gold, dim = W.COLORS.gold, W.COLORS.dim
	tooltip:AddLine(" ")
	tooltip:AddLine("Crafted with " .. (craft.profession or "a profession"), gold[1], gold[2], gold[3])
	if craft.recipe then
		local it = Item(craft.recipe.itemID)
		tooltip:AddDoubleLine(W.QualityName(it.name, it.quality) .. " |cff8c8780(" .. FROM[craft.recipe.from] .. ")|r",
			W.Money(craft.recipe.each), 1, 1, 1, 1, 1, 1)
	end
	for _, m in ipairs(craft.make or {}) do
		local it = Item(m.itemID)
		tooltip:AddLine("Make first: " .. m.count .. " × " .. it.name, dim[1], dim[2], dim[3])
	end
	for _, b in ipairs(craft.buy or {}) do
		local it = Item(b.itemID)
		tooltip:AddDoubleLine(b.count .. " × " .. W.QualityName(it.name, it.quality) .. " |cff8c8780(" .. FROM[b.from] .. ")|r",
			W.Money(b.total), 1, 1, 1, 1, 1, 1)
	end
	tooltip:AddDoubleLine("Total", W.Money(craft.cost), gold[1], gold[2], gold[3], 1, 1, 1)
	tooltip:AddLine("Materials in your bags are not counted.", dim[1], dim[2], dim[3])
end

---------------------------------------------------------------------------------------------
-- The box
---------------------------------------------------------------------------------------------

local function ItemKey(id)
	if C_AuctionHouse.MakeItemKey then
		local ok, key = pcall(C_AuctionHouse.MakeItemKey, id)
		if ok and key then return key end
	end
	return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
end

local function MakeLine(parent)
	local l = CreateFrame("Frame", nil, parent)
	l:SetHeight(LINE_HEIGHT)
	l.icon = l:CreateTexture(nil, "ARTWORK")
	l.icon:SetSize(16, 16)
	l.icon:SetPoint("LEFT", 0, 0)
	l.text = W.Text(l, 12)
	l.text:SetPoint("LEFT", 22, 0)
	l.text:SetWidth(200)
	l.from = W.Text(l, 11, "dim")
	l.from:SetPoint("LEFT", 226, 0)
	l.from:SetWidth(70)
	l.money = W.Text(l, 12, "text", "RIGHT")
	l.money:SetPoint("RIGHT", -50, 0)
	l.money:SetWidth(96)
	l.buy = W.Button(l, "Buy", 44, 18, function(self)
		local part = self:GetParent().part
		-- Step 1 of buying goes out from this click.
		if part and part.quantity > 0 then ns.BuyBox.Consumable(part, part.quantity) end
	end)
	l.buy:SetPoint("RIGHT", 0, 0)
	l:EnableMouse(true)
	l:SetScript("OnEnter", function(self)
		if self.part and self.part.link then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink(self.part.link)
			GameTooltip:Show()
		end
	end)
	l:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return l
end

local function Box()
	if box then return box end
	box = W.Panel(AuctionHouseFrame or UIParent)
	box:SetWidth(WIDTH)
	box:SetPoint("CENTER", AuctionHouseFrame or UIParent, "CENTER", 0, 20)
	box:SetFrameStrata("DIALOG")
	box:EnableMouse(true)
	box:Hide()

	box.title = W.Heading(box, "Craft", 13)
	box.title:SetPoint("TOP", 0, -12)
	box.icon = box:CreateTexture(nil, "ARTWORK")
	box.icon:SetSize(36, 36)
	box.icon:SetPoint("TOPLEFT", 16, -34)
	box.name = W.Text(box, 13)
	box.name:SetPoint("LEFT", box.icon, "RIGHT", 10, 6)
	box.name:SetPoint("RIGHT", -16, 0)
	box.sub = W.Text(box, 11, "dim")
	box.sub:SetPoint("TOPLEFT", box.name, "BOTTOMLEFT", 0, -3)
	box.sub:SetPoint("RIGHT", -16, 0)
	local hit = CreateFrame("Frame", nil, box)
	hit:SetAllPoints(box.icon)
	hit:EnableMouse(true)
	hit:SetScript("OnEnter", function(self)
		if shown then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink(shown.offer.link)
			GameTooltip:Show()
		end
	end)
	hit:SetScript("OnLeave", function() GameTooltip:Hide() end)

	box.lines = {}
	box.total = W.Text(box, 12, "gold")
	box.totalMoney = W.Text(box, 12, "text", "RIGHT")
	box.note = W.Text(box, 11, "dim")
	box.note:SetWidth(WIDTH - 32)
	box.close = W.Button(box, "Close", 110, 24, function() CB.Close() end)
	box.close:SetPoint("BOTTOM", 0, 12)

	box:SetScript("OnKeyDown", function(self, key)
		if key == "ESCAPE" then
			self:SetPropagateKeyboardInput(false)
			CB.Close()
		else
			self:SetPropagateKeyboardInput(true)
		end
	end)
	box:EnableKeyboard(true)
	return box
end

-- The lines the box shows: { kind = "recipe" | "make" | "buy", ... }.
local function Parts(craft, forName)
	local parts = {}
	local function Part(id, count, each, from, total)
		local it = Item(id)
		return { itemID = id, key = ItemKey(id), link = it.link, icon = it.icon, name = it.name,
			quality = it.quality, minPrice = each, stack = (it.maxStack or 1) > 1, quantity = count,
			count = count, total = total, from = from, useText = "For " .. forName }
	end
	if craft.recipe then
		local p = Part(craft.recipe.itemID, 1, craft.recipe.each, craft.recipe.from, craft.recipe.each)
		p.kind = "recipe"
		parts[#parts + 1] = p
	end
	for _, m in ipairs(craft.make or {}) do
		local it = Item(m.itemID)
		parts[#parts + 1] = { kind = "make", itemID = m.itemID, icon = it.icon, name = it.name,
			quality = it.quality, link = it.link, count = m.count }
	end
	for _, b in ipairs(craft.buy or {}) do
		local p = Part(b.itemID, b.count, b.each, b.from, b.total)
		p.kind = "buy"
		parts[#parts + 1] = p
	end
	return parts
end

function CB.Refresh()
	if not box or not shown then return end
	local y = -82
	for i, part in ipairs(shown.parts) do
		local l = box.lines[i]
		if not l then
			l = MakeLine(box)
			box.lines[i] = l
		end
		l.part = part
		l:ClearAllPoints()
		l:SetPoint("TOPLEFT", 16, y)
		l:SetPoint("RIGHT", -16, 0)
		l.icon:SetTexture(part.icon)
		-- Names may arrive after the box opened.
		if part.name:find("^item %d") then
			local it = Item(part.itemID)
			part.name, part.quality, part.icon, part.link = it.name, it.quality, it.icon, it.link
			part.stack = (it.maxStack or 1) > 1
			l.icon:SetTexture(part.icon)
		end
		if part.kind == "make" then
			l.text:SetText("|cff8c8780Make first:|r " .. part.count .. " × " .. W.QualityName(part.name, part.quality))
			l.from:SetText("")
			l.money:SetText("")
			l.buy:Hide()
		else
			local label = W.QualityName(part.name, part.quality)
			if part.kind == "buy" then label = part.count .. " × " .. label end
			l.text:SetText(label)
			local done = part.quantity <= 0
			if done then
				l.from:SetText("|cff59d966bought|r")
			elseif part.quantity < part.count then
				l.from:SetText(part.quantity .. " left")
			else
				l.from:SetText(FROM[part.from] or "")
			end
			W.FitMoney(l.money, part.total, 96)
			l.buy:SetShown(part.from == "auction")
			l.buy:SetEnabled(not done and not ns.Buy.Busy())
		end
		l:Show()
		y = y - LINE_HEIGHT
	end
	for i = #shown.parts + 1, #box.lines do box.lines[i]:Hide() end
	y = y - 6
	box.total:ClearAllPoints()
	box.total:SetPoint("TOPLEFT", 16, y)
	box.total:SetText("Total")
	box.totalMoney:ClearAllPoints()
	box.totalMoney:SetPoint("TOPRIGHT", -66, y)
	box.totalMoney:SetText(W.Money(shown.offer.craft.cost))
	y = y - 20
	box.note:ClearAllPoints()
	box.note:SetPoint("TOPLEFT", 16, y)
	box.note:SetText(shown.note)
	box:SetHeight(-y + 30 + 48)
end

-- Opens the box for a row's craft, for the card's character.
function CB.Open(row, card)
	local offer = row.offer
	local craft = offer.craft
	local b = Box()
	local me = ns.Roster.IsMe(card)
	local who = card.name or card.key
	b.title:SetText(me and "CRAFT" or ("MATERIALS FOR " .. who:upper()))
	b.icon:SetTexture(offer.icon)
	b.name:SetText(W.QualityName(offer.name, offer.quality))
	b.sub:SetText((craft.profession or "Crafted") .. " · gain " .. ns.GainText(row.gain, row.pct)
		.. " · net cost " .. W.Money(ns.Results.Net(offer.buyout, offer.sell), 10))
	local note = "Vendor materials are bought at a vendor. Materials in your bags are not counted."
	if not me then
		note = "It binds when made: " .. who .. " has to craft it. Mail the materials over. " .. note
	end
	shown = { offer = offer, card = card, parts = Parts(craft, offer.name or "the craft"), note = note }
	b:Show()
	CB.Refresh()
end

function CB.Close()
	if box then box:Hide() end
	shown = nil
end

ns.Listen("CONSUMABLES_CHANGED", function() if box and box:IsShown() then CB.Refresh() end end)
ns.Listen("PURCHASED", function() if box and box:IsShown() then CB.Refresh() end end)
ns.Listen("AH_CLOSED", function() CB.Close() end)
