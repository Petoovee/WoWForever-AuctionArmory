-- AuctionArmory: BuyBox
-- The confirmation box. Gear: the item, the buyout, the net cost, and the old price above
-- it if it changed; the price is looked up again just before buying. Consumables: the four
-- steps, lookup, choose how many, quote, confirm.

local _, ns = ...
local BB = {}
ns.BuyBox = BB

local W = ns.Widgets
local box

local function Box()
	if box then return box end
	box = W.Panel(AuctionHouseFrame or UIParent)
	box:SetSize(340, 210)
	box:SetPoint("CENTER", AuctionHouseFrame or UIParent, "CENTER", 0, 20)
	box:SetFrameStrata("DIALOG")
	box:SetToplevel(true)
	box:EnableMouse(true)
	box:Hide()

	box.title = W.Heading(box, "Buy", 13)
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
		if box.link then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink(box.link)
			GameTooltip:Show()
		end
	end)
	hit:SetScript("OnLeave", function() GameTooltip:Hide() end)

	-- Two lines of label + amount.
	local function Line(y)
		local l = W.Text(box, 12, "dim")
		l:SetPoint("TOPLEFT", 16, y)
		local v = W.Text(box, 12, "text", "RIGHT")
		v:SetPoint("TOPRIGHT", -16, y)
		return l, v
	end
	box.l1, box.v1 = Line(-100)
	box.l2, box.v2 = Line(-118)

	box.qty = W.NumberField(box, 50, function(n) if box.onQty then box.onQty(n) end end)
	box.qty:SetPoint("TOPLEFT", 16, -140)
	box.qtyLabel = W.Text(box, 12, "dim")
	box.qtyLabel:SetPoint("LEFT", box.qty, "RIGHT", 6, 0)
	box.one = W.Button(box, "1", 34, 20, function() box.SetQty(1) end)
	box.stack = W.Button(box, "Stack", 60, 20, function() box.SetQty(box.stackSize) end)
	box.all = W.Button(box, "All", 44, 20, function() box.SetQty(box.available) end)
	box.all:SetPoint("TOPRIGHT", -16, -139)
	box.stack:SetPoint("RIGHT", box.all, "LEFT", -4, 0)
	box.one:SetPoint("RIGHT", box.stack, "LEFT", -4, 0)

	box.status = W.Text(box, 11, "amber", "CENTER")
	box.status:SetPoint("BOTTOM", 0, 42)
	box.status:SetWidth(310)

	box.ok = W.Button(box, "Buy", 110, 24)
	box.ok:SetPoint("BOTTOMRIGHT", box, "BOTTOM", -6, 12)
	box.cancel = W.Button(box, "Cancel", 110, 24, function() BB.Close() end)
	box.cancel:SetPoint("BOTTOMLEFT", box, "BOTTOM", 6, 12)

	box:SetScript("OnKeyDown", function(self, key)
		if key == "ESCAPE" then
			self:SetPropagateKeyboardInput(false)
			BB.Close()
		else
			self:SetPropagateKeyboardInput(true)
		end
	end)
	box:EnableKeyboard(true)
	return box
end

local function Reset(b)
	b.onQty = nil
	b.SetQty = function() end
	for _, w in ipairs({ b.qty, b.qtyLabel, b.one, b.stack, b.all, b.l2, b.v2 }) do w:Hide() end
	b.status:SetText("")
	b.ok:Disable()
	b.ok:SetLabel("Buy")
	b.ok:SetScript("OnClick", nil)
	b.cancel:Enable()
end

function BB.Close()
	if not box or not box:IsShown() then return end
	ns.Buy.Cancel()
	box:Hide()
end

function BB.Shown() return box and box:IsShown() end

local function Status(text, color)
	box.status:SetText(text or "")
	W.SetColor(box.status, color or "amber")
end

local WHY = {
	gold = "You don't have enough gold.",
	timeout = "The auction house didn't answer.",
	closed = "The auction house was closed.",
	busy = "Another purchase is under way.",
	unavailable = "That many are no longer for sale.",
	["no auction"] = "There's no auction to buy.",
	failed = "The purchase failed.",
}

local function Why(why)
	if type(why) == "string" and WHY[why] then return WHY[why] end
	if type(why) == "number" and ERR_AUCTION_HOUSE_DISABLED then return "The auction house said no." end
	return "The purchase failed."
end

---------------------------------------------------------------------------------------------
-- Gear
---------------------------------------------------------------------------------------------

-- Opens the box for a row's offer, bought for the card's character.
function BB.Gear(row, card)
	local offer = row.offer
	local b = Box()
	Reset(b)
	local me = ns.Roster.IsMe(card)
	b.title:SetText(me and "BUY" or ("BUY FOR " .. (card.name or card.key):upper()))
	b.link = offer.link
	b.icon:SetTexture(offer.icon)
	b.name:SetText(W.QualityName(offer.name, offer.quality))
	b.sub:SetText("Gain " .. ns.GainText(row.gain, row.pct))
	b.l1:SetText("Buyout")
	b.v1:SetText(W.Money(offer.buyout))
	b.l2:SetText("Net cost (after selling it to a vendor later)")
	b.l2:Show()
	b.v2:Show()
	b.v2:SetText(W.Money(ns.Results.Net(offer.buyout, offer.sell)))
	Status("Checking the price…")
	b:Show()

	local function Ready()
		if not b:IsShown() then return end
		if offer.gone then
			Status("It's sold out.", "red")
			return
		end
		b.v1:SetText(W.Money(offer.buyout))
		b.v2:SetText(W.Money(ns.Results.Net(offer.buyout, offer.sell)))
		Status("")
		if GetMoney() < offer.buyout then
			Status("You don't have enough gold.", "red")
			return
		end
		b.ok:Enable()
		b.ok:SetScript("OnClick", function()
			-- The purchase first (see Buy.Auction), the box after.
			ns.Buy.Auction(offer, card.key, function(ok, why)
				b.cancel:Enable()
				if ok then
					ns.Prices.After(offer)
					Status("Bought.", "green")
					C_Timer.After(0.8, function() if b:IsShown() then b:Hide() end end)
				else
					Status(Why(why), "red")
					ns.Prices.Fresh(offer, Ready)
				end
			end)
			if ns.Buy.Busy() then
				b.ok:Disable()
				b.cancel:Disable()
				Status("Buying…")
			end
		end)
	end
	ns.Prices.Fresh(offer, Ready)
end

---------------------------------------------------------------------------------------------
-- Consumables
---------------------------------------------------------------------------------------------

-- Opens the box for a consumable row. Called straight from the Buy button's click: the
-- lookup (step 1) goes out from that click. `want`: how many to start with (a craft's
-- materials); 1 when absent.
function BB.Consumable(row, want)
	local b = Box()
	Reset(b)
	b.title:SetText("BUY")
	b.link = row.link
	b.icon:SetTexture(row.icon)
	b.name:SetText(W.QualityName(row.name, row.quality))
	b.sub:SetText(row.useText or "")
	b.l1:SetText("Price each")
	b.v1:SetText(W.Money(row.minPrice))
	Status("Looking up who sells how many…")
	b:Show()
	b:Raise()

	if not row.stack then
		-- Separate auctions: bought like gear.
		ns.Buy.Lookup(row, function(list)
			if not b:IsShown() then return end
			local first = list and list[1]
			if not first then
				Status("It's sold out.", "red")
				return
			end
			b.v1:SetText(W.Money(first.buyout))
			Status("")
			if GetMoney() < first.buyout then
				Status("You don't have enough gold.", "red")
				return
			end
			b.ok:Enable()
			b.ok:SetScript("OnClick", function()
				-- The purchase first (see Buy.Auction), the box after.
				ns.Buy.Auction({ auctionID = first.auctionID, buyout = first.buyout, link = first.link }, nil, function(ok, why)
					if ok then
						ns.ConsumableScan.Bought(row, 1)
						Status("Bought.", "green")
						C_Timer.After(0.8, function() if b:IsShown() then BB.Close() end end)
					else
						Status(Why(why), "red")
					end
				end)
				if ns.Buy.Busy() then
					b.ok:Disable()
					Status("Buying…")
				end
			end)
		end)
		return
	end

	ns.Buy.Lookup(row, function(list)
		if not b:IsShown() then return end
		if not list then
			Status("The auction house didn't answer.", "red")
			return
		end
		local available = ns.Buy.Available(list)
		if available == 0 then
			Status("It's sold out.", "red")
			return
		end
		Status("")
		-- Step 2: how many.
		b.available = available
		b.stackSize = math.min(available, select(8, C_Item.GetItemInfo(row.itemID)) or 20)
		b.stack:SetLabel("Stack (" .. b.stackSize .. ")")
		b.all:SetLabel("All")
		b.qtyLabel:SetText(("of %d for sale"):format(available))
		for _, w in ipairs({ b.qty, b.qtyLabel, b.one, b.stack, b.all, b.l2, b.v2 }) do w:Show() end
		b.l2:SetText("Total (estimate)")

		local quoted
		local function Estimate(n)
			quoted = nil
			b.ok:SetLabel("Get price")
			local total = n and n > 0 and ns.Buy.Estimate(list, n)
			if total then
				b.v2:SetText(W.Money(total))
				b.ok:Enable()
				Status("")
			else
				b.v2:SetText("")
				b.ok:Disable()
				if n and n > available then Status("Only " .. available .. " for sale.", "red") end
			end
		end
		b.onQty = Estimate
		b.SetQty = function(n)
			b.qty:SetNumber(n)
			Estimate(n)
		end
		b.SetQty(math.max(1, math.min(want or 1, available)))

		b.ok:SetScript("OnClick", function()
			local n = b.qty:GetNumberOrNil()
			if not n or n <= 0 then return end
			if not quoted then
				-- Step 3: the server names the price of exactly that many. The request first (see
				-- Buy.Auction), the box after.
				ns.Buy.Quote(row, n, function(unit, total)
					if not b:IsShown() then return end
					if not unit then
						Status(Why(total), "red")
						Estimate(n)
						return
					end
					quoted = n
					b.l2:SetText("Total")
					b.v2:SetText(W.Money(total))
					b.v1:SetText(W.Money(unit))
					if GetMoney() < (total or 0) then
						Status("You don't have enough gold.", "red")
						return
					end
					Status("Buy " .. n .. " for this price?")
					b.ok:SetLabel("Buy")
					b.ok:Enable()
				end)
				if ns.Buy.Busy() then
					b.ok:Disable()
					Status("Asking the price of " .. n .. "…")
				end
			else
				-- Step 4: confirm. The purchase first, the box after.
				ns.Buy.Confirm(row, quoted, function(ok, why)
					b.cancel:Enable()
					if ok then
						Status("Bought " .. quoted .. ".", "green")
						C_Timer.After(0.8, function() if b:IsShown() then BB.Close() end end)
					else
						Status(Why(why), "red")
						Estimate(quoted)
					end
				end)
				if ns.Buy.Busy() then
					b.ok:Disable()
					b.cancel:Disable()
					Status("Buying…")
				end
			end
		end)
	end)
end

ns.Listen("AH_CLOSED", function() if box then box:Hide() end end)
