-- AuctionArmory: CraftBox
-- The materials box for a craft on the Upgrades list: the recipe (known, or what buying it
-- costs), the materials to make first, and what to buy, each with what it costs. What the auction
-- house sells has a Buy button on its line that buys the count the craft needs in two clicks:
-- Buy asks the server the price of that many (a stack), or finds the cheapest auction (no
-- stack); Confirm pays it. The game takes each of those only from a click of its own. Vendor
-- materials are bought at a vendor. What is in the bags is not counted. Also the same cost
-- lines for the row tooltip.

local _, ns = ...
local CB = {}
ns.CraftBox = CB

local W = ns.Widgets
local LINE_HEIGHT = 20
local WIDTH = 480

local box
local shown        -- { offer, card, parts = { line data } }
local engaged      -- a purchase step of ours holds the request queue

local FROM = { auction = "auction house", vendor = "vendor" }
local TRAINER_ICON = "Interface\\Icons\\INV_Misc_Book_09"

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
	if craft.known then
		local text = "Recipe known"
		if craft.known.itemID then text = text .. ": " .. Item(craft.known.itemID).name end
		tooltip:AddLine(text, dim[1], dim[2], dim[3])
	elseif craft.recipe then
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

local function ItemKey(id)
	if C_AuctionHouse.MakeItemKey then
		local ok, key = pcall(C_AuctionHouse.MakeItemKey, id)
		if ok and key then return key end
	end
	return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
end

---------------------------------------------------------------------------------------------
-- Buying a line: Buy, then Confirm
---------------------------------------------------------------------------------------------

local WHY = {
	gold = "not enough gold", timeout = "no answer", closed = "closed", busy = "busy",
	unavailable = "too few for sale", failed = "failed", ["no auction"] = "sold out",
}

-- What the line's source column says in place of the source; nil for the source.
local function Say(part, text, color)
	part.note = text and ("|cff" .. (color == "red" and "f2594d" or "ffbd47") .. text .. "|r") or nil
end

-- Lets the request queue go on, and drops a quote the server still holds.
local function Release()
	if engaged then
		engaged = false
		ns.Buy.Cancel()
	end
end

-- Drops what the other lines were asked (one purchase at a time).
local function Forget(but)
	if not shown then return end
	for _, p in ipairs(shown.parts) do
		if p ~= but then p.quote = nil end
	end
end

-- The answer to a step came after the box closed.
local function Gone()
	if box and box:IsShown() and shown then return false end
	Release()
	return true
end

local function Paid(part, ok, why)
	-- The purchase lets the queue go on; one refused before it was sent may not have.
	engaged = true
	Release()
	part.quote = nil
	if ok then part.cap = nil end
	Say(part, not ok and (WHY[why] or "failed") or nil, "red")
	if box and box:IsShown() then CB.Refresh() end
end

local function Asked(part, quote)
	if Gone() then return end
	if not quote then
		Release()
	elseif GetMoney() < quote.total then
		Release()
		Say(part, "not enough gold", "red")
	else
		part.quote = quote
		Say(part, "price for " .. quote.n)
	end
	CB.Refresh()
end

local function OnBuy(self)
	local part = self.line.part
	if not part or part.quantity <= 0 or ns.Buy.Busy() then return end
	local quote = part.quote
	if quote and part.stack then
		-- Confirm: the purchase first (see Buy.Auction), the box after.
		ns.Buy.Confirm(part, quote.n, function(ok, why) Paid(part, ok, why) end)
	elseif quote then
		ns.Buy.Auction(quote.auction, nil, function(ok, why)
			if ok then ns.ConsumableScan.Bought(part, 1) end
			Paid(part, ok, why)
		end)
	elseif part.stack then
		-- Buy: the server names the price of exactly what the craft still needs (or what
		-- is for sale, when there was too little). The request first, the box after.
		local n = math.min(part.quantity, part.cap or part.quantity)
		ns.Buy.Quote(part, n, function(unit, total)
			if Gone() then return end
			if unit then return Asked(part, { n = n, total = total }) end
			if total ~= "unavailable" then
				Say(part, WHY[total] or "failed", "red")
				return Asked(part, nil)
			end
			-- Too few for sale: how many are?
			Say(part, "counting…")
			ns.Buy.Lookup(part, function(list)
				local available = list and ns.Buy.Available(list) or 0
				part.cap = available > 0 and available or nil
				Say(part, not list and "no answer" or available > 0 and ("only " .. available .. " for sale")
					or "sold out", "red")
				Asked(part, nil)
			end)
			CB.Refresh()
		end)
		engaged = true
		Forget(part)
		Say(part, "asking…")
	else
		-- Separate auctions: find the cheapest, bought like gear.
		Release()
		Forget(part)
		ns.Buy.Lookup(part, function(list)
			if Gone() then return end
			local first = list and list[1]
			if not first then
				Say(part, list and "sold out" or "no answer", "red")
				return Asked(part, nil)
			end
			Asked(part, { n = 1, total = first.buyout,
				auction = { auctionID = first.auctionID, buyout = first.buyout, link = first.link } })
		end)
		engaged = true
		Say(part, "asking…")
	end
	CB.Refresh()
end

---------------------------------------------------------------------------------------------
-- The box
---------------------------------------------------------------------------------------------

local function MakeLine(parent)
	local l = CreateFrame("Frame", nil, parent)
	l:SetHeight(LINE_HEIGHT)
	l.icon = l:CreateTexture(nil, "ARTWORK")
	l.icon:SetSize(16, 16)
	l.icon:SetPoint("LEFT", 0, 0)
	l.text = W.Text(l, 12)
	l.text:SetPoint("LEFT", 22, 0)
	l.text:SetWidth(180)
	l.from = W.Text(l, 11, "dim")
	l.from:SetPoint("LEFT", 206, 0)
	l.from:SetWidth(90)
	l.money = W.Text(l, 12, "text", "RIGHT")
	l.money:SetPoint("RIGHT", -66, 0)
	l.money:SetWidth(86)
	-- The purchase must be the first thing the click does (see Buy.Auction): OnBuy is the click.
	l.buy = W.Button(l, "Buy", 60, 18, OnBuy)
	l.buy.line = l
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

-- The lines the box shows: { kind = "known" | "recipe" | "make" | "buy", ... }.
local function Parts(craft, forName)
	local parts = {}
	local function Part(id, count, each, from, total)
		local it = Item(id)
		return { itemID = id, key = ItemKey(id), link = it.link, icon = it.icon, name = it.name,
			quality = it.quality, minPrice = each, stack = (it.maxStack or 1) > 1, quantity = count,
			count = count, total = total, from = from, useText = "For " .. forName }
	end
	if craft.known then
		local id = craft.known.itemID
		local it = id and Item(id)
		parts[#parts + 1] = { kind = "known", itemID = id, icon = it and it.icon or TRAINER_ICON,
			name = it and it.name or "", quality = it and it.quality or 1, link = it and it.link }
	elseif craft.recipe then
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
		if part.itemID and part.name:find("^item %d") then
			local it = Item(part.itemID)
			part.name, part.quality, part.icon, part.link = it.name, it.quality, it.icon, it.link
			part.stack = (it.maxStack or 1) > 1
			l.icon:SetTexture(part.icon)
		end
		-- The known recipe's line has no price: its text may run the width of the box.
		l.text:SetWidth(part.kind == "known" and WIDTH - 54 or 180)
		if part.kind == "known" then
			l.text:SetText("|cff8c8780Recipe known|r"
				.. (part.itemID and (": " .. W.QualityName(part.name, part.quality)) or ""))
			l.from:SetText("")
			l.money:SetText("")
			l.buy:Hide()
		elseif part.kind == "make" then
			l.text:SetText("|cff8c8780Make first:|r " .. part.count .. " × " .. W.QualityName(part.name, part.quality))
			l.from:SetText("")
			l.money:SetText("")
			l.buy:Hide()
		else
			local label = W.QualityName(part.name, part.quality)
			if part.kind == "buy" then label = part.count .. " × " .. label end
			l.text:SetText(label)
			local done = part.quantity <= 0
			if part.note and not done then
				l.from:SetText(part.note)
			elseif done then
				l.from:SetText("|cff59d966bought|r")
			elseif part.quantity < part.count then
				l.from:SetText(part.quantity .. " left")
			else
				l.from:SetText(FROM[part.from] or "")
			end
			W.FitMoney(l.money, part.quote and part.quote.total or part.total, 86)
			l.buy:SetShown(part.from == "auction")
			l.buy:SetLabel(part.quote and "Confirm" or "Buy")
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
	box.totalMoney:SetPoint("TOPRIGHT", -82, y)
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
	local note = "Buy asks the price of what the craft needs; Confirm pays it. Vendor materials are "
		.. "bought at a vendor. Materials in your bags are not counted."
	if not me then
		note = "It binds when made: " .. who .. " has to craft it. Mail the materials over. " .. note
	end
	CB.Close()
	shown = { offer = offer, card = card, parts = Parts(craft, offer.name or "the craft"), note = note }
	b:Show()
	CB.Refresh()
end

function CB.Close()
	if box then box:Hide() end
	shown = nil
	-- A purchase under way settles by itself (and lets the queue go); a quote is dropped.
	if not ns.Buy.Busy() then Release() end
end

ns.Listen("CONSUMABLES_CHANGED", function() if box and box:IsShown() then CB.Refresh() end end)
ns.Listen("PURCHASED", function() if box and box:IsShown() then CB.Refresh() end end)
ns.Listen("AH_CLOSED", function() CB.Close() end)
