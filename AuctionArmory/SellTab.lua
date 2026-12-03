-- AuctionArmory: SellTab
-- The Sell tab: each piece of gear in the bags, what it is worth, what is listed now, and post,
-- hold or vendor. Columns: Item | Worth | From | Listed now | Advice | Post.
-- Made only when a seller (AuctionArmory_Selling) is installed.

local _, ns = ...
local T = {}
ns.SellTab = T

local W = ns.Widgets
local LibAHTab = LibStub("LibAHTab-1-0")

local ROW_HEIGHT = 20
local CONFIRM_SECONDS = 4
local COLUMNS = {
	{ key = "item", title = "Item", width = 214 },
	{ key = "worth", title = "Worth", width = 86, right = true },
	{ key = "from", title = "From", width = 96 },
	{ key = "now", title = "Listed now", width = 86, right = true },
	{ key = "advice", title = "Advice", width = 204 },
	{ key = "post", title = "", width = 56 },
}

local VERDICTS = {
	post = { "POST", "green" }, hold = { "HOLD", "amber" }, vendor = { "VENDOR", "blue" },
	check = { "…", "dim" }, unknown = { "?", "dim" },
}

local frame, list, statusText, checkButton, durationButton
local armed          -- { row, timer } the Post button waiting for its second click
local shownOnce = false

local function Pct(x) return math.floor((x or 0) * 100 + 0.5) .. "%" end

local function Hex(color)
	local c = W.COLORS[color]
	return ("|cff%02x%02x%02x"):format(math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
end

-- Where the worth came from, short.
local function FromText(w)
	if not w or not w.worth then return "" end
	if w.source == "variant" then return "this variant, " .. (w.days or 0) .. " d" end
	if w.source == "own" then return "this item, " .. (w.days or 0) .. " d" end
	if w.source == "item" then return "all variants" end
	return "similar items"
end

local function Disarm()
	if armed and armed.timer then armed.timer:Cancel() end
	armed = nil
end

---------------------------------------------------------------------------------------------
-- The tooltip
---------------------------------------------------------------------------------------------

local function Money(c) return c and W.Money(c) or "–" end

local function AddDetails(r)
	local w, a = r.worth, r.advice
	GameTooltip:AddLine(" ")
	if w and w.worth then
		GameTooltip:AddDoubleLine("Worth", Money(w.worth), 1, 0.82, 0, 1, 1, 1)
		if w.own then
			local what = w.source == "variant" and "This variant" or w.source == "item" and "All its variants" or "This item"
			GameTooltip:AddDoubleLine(what .. ", seen " .. (w.days or 0) .. " days", Money(w.own), 0.8, 0.8, 0.8, 1, 1, 1)
		end
		if w.estimate then
			GameTooltip:AddDoubleLine("From similar items (usually within " .. Pct(w.err) .. ")", Money(math.floor(w.estimate + 0.5)),
				0.8, 0.8, 0.8, 1, 1, 1)
		end
	end
	local info = ns.Sell.Info()
	if info then
		GameTooltip:AddLine(("Lowest asks on %s, %s to %s"):format(info.houseName or "?", info.from or "?", info.to or "?"),
			0.55, 0.53, 0.5)
	end
	local l = r.variant and r.advice and r.advice.verdict ~= "check" and ns.Sell.Live and ns.Sell.Live(r.variant)
	if l then
		GameTooltip:AddLine(" ")
		if l.min then
			GameTooltip:AddDoubleLine(("Listed now: %d of this variant, from"):format(l.count or 0), Money(l.min), 0.8, 0.8, 0.8, 1, 1, 1)
		else
			GameTooltip:AddLine("None of this variant listed now.", 0.8, 0.8, 0.8)
		end
		if (l.others or 0) > 0 then GameTooltip:AddLine(l.others .. " of other variants.", 0.8, 0.8, 0.8) end
		if (l.own or 0) > 0 then GameTooltip:AddLine("Yours: " .. l.own .. ".", 0.8, 0.8, 0.8) end
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine("Vendor pays", Money(r.vendor), 0.8, 0.8, 0.8, 1, 1, 1)
	if a and a.price then
		local dep = ns.SellAdvice.Deposit(r.deposit, r.vendor, ns.db.sell.duration)
		GameTooltip:AddDoubleLine("Deposit (" .. ns.Sell.DURATIONS[ns.db.sell.duration] .. ")", Money(dep), 0.8, 0.8, 0.8, 1, 1, 1)
		GameTooltip:AddDoubleLine("After the cut, if it sells", Money(math.floor(a.price * (1 - ns.SellAdvice.CUT))),
			0.8, 0.8, 0.8, 1, 1, 1)
	end
	if a and a.reason then GameTooltip:AddLine(a.reason, 1, 1, 1, true) end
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
			local fs = W.Text(row, 12)
			fs:SetPoint("LEFT", x + 20, 0)
			fs:SetWidth(col.width - 24)
			row.cells.item = fs
		elseif col.key == "post" then
			row.post = W.Button(row, "Post", col.width - 6, 18, function(self)
				local r = self:GetParent().line and self:GetParent().line.row
				if not r then return end
				if armed and armed.row == r then
					-- The post goes out from this click, before anything else.
					local sent = ns.Sell.Post(r)
					Disarm()
					if sent then ns.Print(("Posted %s for %s."):format(r.link, W.Money(r.advice.price))) end
					T.Refresh()
					return
				end
				Disarm()
				armed = { row = r }
				armed.timer = C_Timer.NewTimer(CONFIRM_SECONDS, function()
					armed = nil
					T.Refresh()
				end)
				T.Refresh()
			end)
			row.post:SetPoint("LEFT", x + 2, 0)
		else
			local fs = W.Text(row, 12, col.key == "from" and "dim" or "text", col.right and "RIGHT" or "LEFT")
			fs:SetPoint("LEFT", x, 0)
			fs:SetWidth(col.width - 8)
			row.cells[col.key] = fs
		end
		x = x + col.width
	end
	row:SetScript("OnEnter", function(self)
		local r = self.line and self.line.row
		if not r then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetBagItem(r.bag, r.slot)
		AddDetails(r)
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	row:SetScript("OnClick", function(self)
		local r = self.line and self.line.row
		if r and IsModifiedClick("CHATLINK") then ChatEdit_InsertLink(r.link) end
	end)
end

local function FillRow(row, line)
	local r, c = line.row, row.cells
	row.icon:SetTexture(r.icon)
	c.item:SetText(W.QualityName(r.name or r.link, r.quality))
	local w, a = r.worth, r.advice or {}
	if w and w.worth then
		W.FitMoney(c.worth, w.worth, COLUMNS[2].width - 8)
	else
		c.worth:SetText(w == nil and "…" or "–")
	end
	c.from:SetText(FromText(w))
	local l = ns.Sell.Live(r.variant)
	if l then
		if l.min then W.FitMoney(c.now, l.min, COLUMNS[4].width - 8) else c.now:SetText("none") end
	else
		c.now:SetText(a.verdict == "check" and "…" or "")
	end
	W.SetColor(c.now, l and l.min and a.price and l.min < a.price * ns.SellAdvice.HOLD and "amber" or "text")
	local v = VERDICTS[a.verdict or "unknown"]
	c.advice:SetText(Hex(v[2]) .. v[1] .. "|r  " .. (a.reason or ""))
	local can, why = ns.Sell.CanPost(r)
	row.post:SetEnabled(can)
	row.post:SetLabel(armed and armed.row == r and "Sure?" or ns.Sell.Sent(r) and "Sent" or "Post")
	if can then
		local dep = ns.SellAdvice.Deposit(r.deposit, r.vendor, ns.db.sell.duration)
		row.post.tip = ("Post for %s (%s). Deposit %s. Click again to confirm."):format(W.Money(a.price),
			ns.Sell.DURATIONS[ns.db.sell.duration], W.Money(dep))
	else
		row.post.tip = why
	end
end

---------------------------------------------------------------------------------------------
-- Building the list
---------------------------------------------------------------------------------------------

local function Status()
	local text, color = nil, "dim"
	local info = ns.Sell.Info()
	local rows = ns.Sell.Rows()
	if not info then
		text, color = "AuctionArmory_Selling has no price data: run tools/make-sell-data.py (see NOTES.md).", "amber"
	elseif #rows == 0 then
		text = "No gear in your bags to sell."
	else
		local n = ns.Sell.Counts()
		text = ("%d piece%s: %d to post, %d to hold, %d for a vendor."):format(#rows, #rows == 1 and "" or "s",
			n.post, n.hold, n.vendor)
		if ns.Sell.Checking() then
			text, color = text .. " Checking the auction house…", "amber"
		end
		text = text .. ("  Prices: %s, %s to %s."):format(info.houseName or "?", info.from or "?", info.to or "?")
	end
	statusText:SetText(text)
	W.SetColor(statusText, color)
end

local ORDER = { post = 1, check = 2, hold = 3, unknown = 4, vendor = 5 }

function T.Refresh()
	if not list then return end
	local lines = {}
	for _, r in ipairs(ns.Sell.Rows()) do lines[#lines + 1] = { row = r } end
	table.sort(lines, function(a, b)
		local va, vb = a.row.advice and a.row.advice.verdict or "unknown", b.row.advice and b.row.advice.verdict or "unknown"
		if va ~= vb then return (ORDER[va] or 9) < (ORDER[vb] or 9) end
		local wa = a.row.worth and a.row.worth.worth or 0
		local wb = b.row.worth and b.row.worth.worth or 0
		if wa ~= wb then return wa > wb end
		return a.row.bag * 100 + a.row.slot < b.row.bag * 100 + b.row.slot
	end)
	list:SetLines(lines, true)
	Status()
	checkButton:SetEnabled(ns.Queue.IsOpen() and #ns.Sell.Rows() > 0 and not ns.Sell.Checking())
	durationButton:SetLabel(ns.Sell.DURATIONS[ns.db.sell.duration])
end

local function Create()
	frame = W.Panel(AuctionHouseFrame, "AuctionArmorySellFrame")
	frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 4, -24)
	frame:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, 4)
	frame:SetFrameLevel(AuctionHouseFrame:GetFrameLevel() + 20)
	frame:EnableMouse(true)

	checkButton = W.Button(frame, "Check", 90, 22, function() ns.Sell.Check(true) end)
	checkButton:SetPoint("TOPLEFT", 12, -12)
	checkButton.tip = "Ask the auction house again what is listed now."
	durationButton = W.Button(frame, "24 h", 60, 22, function()
		ns.db.sell.duration = ns.db.sell.duration % 3 + 1
		ns.Sell.Rebuild()
		T.Refresh()
	end)
	durationButton:SetPoint("LEFT", checkButton, "RIGHT", 6, 0)
	durationButton.tip = "How long posts last: 12, 24 or 48 hours. Longer costs a bigger deposit."
	local settings = W.Button(frame, "Settings", 74, 22, function() ns.Settings.Open() end)
	settings:SetPoint("TOPRIGHT", -12, -12)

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
		ns.Sell.Rebuild.now()
		if not shownOnce then
			shownOnce = true
			ns.Sell.Check()
		end
		T.Refresh()
	end)
	frame:SetScript("OnHide", function()
		Disarm()
		GameTooltip:Hide()
	end)
	frame:Hide()
end

local function MakeTab()
	if frame or not ns.Sell.Has() then return end
	if not AuctionHouseFrame then
		C_Timer.After(0, MakeTab)
		return
	end
	Create()
	LibAHTab:CreateTab("AuctionArmorySell", frame, "Sell", "AuctionArmory: Sell")
end

ns.On("AUCTION_HOUSE_SHOW", function()
	shownOnce = false
	MakeTab()
end)

ns.Listen("SELL_CHANGED", function()
	if frame and frame:IsShown() then
		-- New pieces in the bags are checked too, once the first check has run.
		if shownOnce then ns.Sell.Check() end
		T.Refresh()
	end
end)
