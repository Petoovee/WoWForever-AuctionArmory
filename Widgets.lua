-- AuctionArmory: Widgets
-- The look and the parts: nine-slice frames, text, buttons, tick boxes, number and money
-- fields, the meter bar, a scrolling list, a dropdown with its menu, and money text with
-- fitting. Its own style: a dark plate with a fine gold edge, gold capitals for headings,
-- gold-rimmed buttons. The textures are drawn by tools/make-textures.py.

local _, ns = ...
local W = {}
ns.Widgets = W

local MEDIA = "Interface\\AddOns\\AuctionArmory\\Textures\\"
W.MEDIA = MEDIA

W.COLORS = {
	gold = { 0.90, 0.76, 0.42 },
	amber = { 1.00, 0.74, 0.28 },
	text = { 0.92, 0.90, 0.86 },
	dim = { 0.55, 0.53, 0.50 },
	green = { 0.35, 0.85, 0.40 },
	red = { 0.95, 0.35, 0.30 },
	blue = { 0.45, 0.70, 1.00 },
}
local C = W.COLORS

local FONT = (GameFontNormal and GameFontNormal:GetFont()) or "Fonts\\FRIZQT__.TTF"
W.FONT = FONT

---------------------------------------------------------------------------------------------
-- Nine-slice
---------------------------------------------------------------------------------------------

-- Each texture is 64x64 with corners of `corner` pixels.
local STYLES = {
	plate = { file = "Plate", corner = 12 },
	inset = { file = "Inset", corner = 8 },
	button = { file = "Button", corner = 8 },
	buttonHover = { file = "ButtonHover", corner = 8 },
	buttonDown = { file = "ButtonDown", corner = 8 },
	field = { file = "Field", corner = 6 },
	tick = { file = "Tick", corner = 4 },
}

-- The nine pieces: texture column and row (0, 1, 2), and their anchors as
-- { point, xSign, ySign } where the offset is the corner size times the sign.
local PIECES = {
	{ 0, 0, { "TOPLEFT", 0, 0 } },
	{ 1, 0, { "TOPLEFT", 1, 0 }, { "TOPRIGHT", -1, 0 } },
	{ 2, 0, { "TOPRIGHT", 0, 0 } },
	{ 0, 1, { "TOPLEFT", 0, -1 }, { "BOTTOMLEFT", 0, 1 } },
	{ 1, 1, { "TOPLEFT", 1, -1 }, { "BOTTOMRIGHT", -1, 1 } },
	{ 2, 1, { "TOPRIGHT", 0, -1 }, { "BOTTOMRIGHT", 0, 1 } },
	{ 0, 2, { "BOTTOMLEFT", 0, 0 } },
	{ 1, 2, { "BOTTOMLEFT", 1, 0 }, { "BOTTOMRIGHT", -1, 0 } },
	{ 2, 2, { "BOTTOMRIGHT", 0, 0 } },
}

-- Puts a nine-slice skin on a frame (or replaces the one there). size is the corner's size
-- on screen.
function W.Skin(frame, style, size, layer)
	local s = STYLES[style]
	local px = size or s.corner
	local c = s.corner / 64
	local edges = { [0] = 0, c, 1 - c, 1 }
	frame.aaSkin = frame.aaSkin or {}
	local parts = frame.aaSkin
	for i, piece in ipairs(PIECES) do
		local col, row = piece[1], piece[2]
		local t = parts[i]
		if not t then
			t = frame:CreateTexture(nil, layer or "BACKGROUND")
			parts[i] = t
		end
		t:SetTexture(MEDIA .. s.file)
		t:SetTexCoord(edges[col], edges[col + 1], edges[row], edges[row + 1])
		t:ClearAllPoints()
		for k = 3, #piece do
			local a = piece[k]
			t:SetPoint(a[1], frame, a[1], a[2] * px, a[3] * px)
		end
		if col ~= 1 then t:SetWidth(px) end
		if row ~= 1 then t:SetHeight(px) end
	end
	return parts
end

function W.SkinAlpha(frame, alpha)
	for _, t in ipairs(frame.aaSkin or {}) do t:SetAlpha(alpha) end
end

---------------------------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------------------------

function W.SetColor(fs, color)
	color = type(color) == "string" and C[color] or color or C.text
	fs:SetTextColor(color[1], color[2], color[3], color[4] or 1)
end

function W.Text(parent, size, color, justify, layer)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY")
	fs:SetFont(FONT, size or 12, "")
	fs:SetShadowOffset(1, -1)
	fs:SetShadowColor(0, 0, 0, 0.9)
	W.SetColor(fs, color or "text")
	fs:SetJustifyH(justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

-- Gold capitals, as headings are written.
function W.Heading(parent, text, size)
	local fs = W.Text(parent, size or 12, "gold")
	fs:SetText(text and text:upper() or "")
	return fs
end

---------------------------------------------------------------------------------------------
-- Money text
---------------------------------------------------------------------------------------------

local GOLD = "|TInterface\\MoneyFrame\\UI-GoldIcon:%d:%d:1:0|t"
local SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:%d:%d:1:0|t"
local COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:%d:%d:1:0|t"

local function Group(n)
	if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
	return tostring(n)
end

-- Money the game's way, with coin icons and no zero parts.
-- drop: 0 keeps everything, 1 drops the copper, 2 drops the silver too.
function W.Money(copper, drop, icon)
	copper = math.floor((copper or 0) + 0.5)
	icon = icon or 12
	local g = math.floor(copper / 10000)
	local s = math.floor(copper / 100) % 100
	local c = copper % 100
	local parts = {}
	if g > 0 then parts[#parts + 1] = Group(g) .. GOLD:format(icon, icon) end
	if s > 0 and (drop or 0) < 2 then parts[#parts + 1] = s .. SILVER:format(icon, icon) end
	if c > 0 and (drop or 0) < 1 then parts[#parts + 1] = c .. COPPER:format(icon, icon) end
	if #parts == 0 then
		if copper == 0 then return "0" .. COPPER:format(icon, icon) end
		-- Everything dropped (under a gold, too wide): the biggest part there is.
		if s > 0 then return s .. SILVER:format(icon, icon) end
		return c .. COPPER:format(icon, icon)
	end
	return table.concat(parts, " ")
end

-- Puts money into a font string so it never spills over `width`: if it's too wide, it
-- drops its copper, then its silver.
function W.FitMoney(fs, copper, width)
	for drop = 0, 2 do
		fs:SetText(W.Money(copper, drop))
		local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
		if w <= width then return end
	end
end

---------------------------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------------------------

function W.Button(parent, text, width, height, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width or 90, height or 22)
	W.Skin(b, "button", 8)
	b.label = W.Text(b, 12, "gold", "CENTER")
	b.label:SetPoint("CENTER", 0, 0)
	b.label:SetText(text or "")
	b:SetScript("OnEnter", function(self)
		if self:IsEnabled() then W.Skin(self, "buttonHover", 8) end
		if self.tip then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
			GameTooltip:Show()
		end
	end)
	b:SetScript("OnLeave", function(self)
		W.Skin(self, "button", 8)
		if self.tip then GameTooltip:Hide() end
	end)
	b:SetScript("OnMouseDown", function(self) if self:IsEnabled() then W.Skin(self, "buttonDown", 8) end end)
	b:SetScript("OnMouseUp", function(self)
		W.Skin(self, self:IsMouseOver() and self:IsEnabled() and "buttonHover" or "button", 8)
	end)
	b:SetScript("OnClick", function(self, ...)
		if onClick then onClick(self, ...) end
	end)
	b:SetScript("OnEnable", function(self) W.SetColor(self.label, "gold"); W.SkinAlpha(self, 1) end)
	b:SetScript("OnDisable", function(self) W.SetColor(self.label, "dim"); W.SkinAlpha(self, 0.5) end)
	function b:SetLabel(t) self.label:SetText(t) end
	return b
end

-- A tick box with a label. onChange(checked).
function W.Tick(parent, label, onChange)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(16, 16)
	W.Skin(b, "tick", 4)
	b.mark = b:CreateTexture(nil, "OVERLAY")
	b.mark:SetTexture(MEDIA .. "TickMark")
	b.mark:SetPoint("CENTER")
	b.mark:SetSize(14, 14)
	b.mark:Hide()
	b.label = W.Text(b, 12, "text")
	b.label:SetPoint("LEFT", b, "RIGHT", 6, 0)
	b.label:SetText(label or "")
	b:SetHitRectInsets(0, -((b.label:GetStringWidth() or 0) + 8), 0, 0)
	b.checked = false
	function b:SetChecked(on)
		self.checked = on and true or false
		self.mark:SetShown(self.checked)
	end
	function b:GetChecked() return self.checked end
	function b:SetDim(dim)
		W.SetColor(self.label, dim and "dim" or "text")
		self.mark:SetAlpha(dim and 0.5 or 1)
		W.SkinAlpha(self, dim and 0.5 or 1)
	end
	function b:SetLabel(t)
		self.label:SetText(t)
		self:SetHitRectInsets(0, -((self.label:GetStringWidth() or 0) + 8), 0, 0)
	end
	b:SetScript("OnClick", function(self)
		if not self:IsEnabled() then return end
		self:SetChecked(not self.checked)
		if onChange then onChange(self.checked, self) end
	end)
	b:SetScript("OnEnter", function(self)
		if self.tip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
			GameTooltip:Show()
		end
	end)
	b:SetScript("OnLeave", function(self) if self.tip then GameTooltip:Hide() end end)
	return b
end

---------------------------------------------------------------------------------------------
-- Fields
---------------------------------------------------------------------------------------------

-- A box for a whole number. onChange(number or nil, typing) on every edit; onCommit(n)
-- when the field is left or Enter is pressed.
function W.NumberField(parent, width, onChange, onCommit)
	local e = CreateFrame("EditBox", nil, parent)
	e:SetSize(width or 40, 18)
	e:SetAutoFocus(false)
	e:SetNumeric(true)
	e:SetMaxLetters(7)
	e:SetFont(FONT, 12, "")
	e:SetTextColor(C.text[1], C.text[2], C.text[3])
	e:SetJustifyH("RIGHT")
	e:SetTextInsets(4, 4, 0, 0)
	W.Skin(e, "field", 6)
	e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	e:SetScript("OnEditFocusLost", function(self)
		if onCommit then onCommit(tonumber(self:GetText()), self) end
	end)
	e:SetScript("OnTextChanged", function(self, user)
		if user and onChange then onChange(tonumber(self:GetText()), self) end
	end)
	function e:SetNumber(n)
		self:SetText(n and tostring(n) or "")
	end
	function e:GetNumberOrNil() return tonumber(self:GetText()) end
	function e:SetDim(dim)
		if dim then self:SetTextColor(C.dim[1], C.dim[2], C.dim[3]) else self:SetTextColor(C.text[1], C.text[2], C.text[3]) end
		W.SkinAlpha(self, dim and 0.5 or 1)
	end
	return e
end

-- Gold and silver boxes. onChange(copper or nil, typing); onCommit(copper or nil) on leaving.
-- Both boxes empty is nil.
function W.MoneyField(parent, onChange, onCommit)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(108, 18)
	local function Value()
		local g, s = f.gold:GetNumberOrNil(), f.silver:GetNumberOrNil()
		if not g and not s then return nil end
		return (g or 0) * 10000 + math.min(s or 0, 99) * 100
	end
	f.gold = W.NumberField(f, 56, function() if onChange then onChange(Value(), true) end end,
		function() if onCommit then onCommit(Value()) end end)
	f.gold:SetPoint("LEFT")
	f.goldIcon = f:CreateTexture(nil, "OVERLAY")
	f.goldIcon:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
	f.goldIcon:SetSize(12, 12)
	f.goldIcon:SetPoint("LEFT", f.gold, "RIGHT", 2, 0)
	f.silver = W.NumberField(f, 30, function() if onChange then onChange(Value(), true) end end,
		function() if onCommit then onCommit(Value()) end end)
	f.silver:SetMaxLetters(2)
	f.silver:SetPoint("LEFT", f.goldIcon, "RIGHT", 4, 0)
	f.silverIcon = f:CreateTexture(nil, "OVERLAY")
	f.silverIcon:SetTexture("Interface\\MoneyFrame\\UI-SilverIcon")
	f.silverIcon:SetSize(12, 12)
	f.silverIcon:SetPoint("LEFT", f.silver, "RIGHT", 2, 0)
	f.gold:SetScript("OnTabPressed", function() f.silver:SetFocus() end)
	f.silver:SetScript("OnTabPressed", function() f.gold:SetFocus() end)
	function f:SetCopper(c)
		if not c then
			self.gold:SetText("")
			self.silver:SetText("")
			return
		end
		self.gold:SetNumber(math.floor(c / 10000))
		local s = math.floor(c / 100) % 100
		self.silver:SetText(s > 0 and tostring(s) or "")
	end
	f.GetCopper = Value
	function f:SetDim(dim)
		self.gold:SetDim(dim)
		self.silver:SetDim(dim)
		self.goldIcon:SetAlpha(dim and 0.5 or 1)
		self.silverIcon:SetAlpha(dim and 0.5 or 1)
	end
	function f:HasFocus() return self.gold:HasFocus() or self.silver:HasFocus() end
	return f
end

---------------------------------------------------------------------------------------------
-- The meter bar
---------------------------------------------------------------------------------------------

function W.Meter(parent, width, height)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(width or 60, height or 6)
	f.bg = f:CreateTexture(nil, "BACKGROUND")
	f.bg:SetAllPoints()
	f.bg:SetColorTexture(0, 0, 0, 0.5)
	f.fill = f:CreateTexture(nil, "ARTWORK")
	f.fill:SetTexture(MEDIA .. "Bar")
	f.fill:SetPoint("TOPLEFT")
	f.fill:SetPoint("BOTTOMLEFT")
	function f:SetValue(v)
		v = math.max(0, math.min(1, v or 0))
		local w = self:GetWidth() * v
		self.fill:SetWidth(math.max(1, w))
		self.fill:SetShown(v > 0)
	end
	return f
end

---------------------------------------------------------------------------------------------
-- A scrolling list of rows
---------------------------------------------------------------------------------------------

-- A list that draws only the rows in view.
--   make(row)            builds a row frame once
--   fill(row, line, i)   shows a line of data in a row
function W.List(parent, rowHeight, make, fill)
	local list = CreateFrame("Frame", nil, parent)
	list.rowHeight = rowHeight
	list.lines = {}
	list.rows = {}
	list.offset = 0
	list:EnableMouseWheel(true)

	local bar = CreateFrame("Slider", nil, list)
	bar:SetOrientation("VERTICAL")
	bar:SetWidth(10)
	bar:SetPoint("TOPRIGHT", 0, 0)
	bar:SetPoint("BOTTOMRIGHT", 0, 0)
	local track = bar:CreateTexture(nil, "BACKGROUND")
	track:SetAllPoints()
	track:SetColorTexture(0, 0, 0, 0.35)
	local thumb = bar:CreateTexture(nil, "OVERLAY")
	thumb:SetTexture(MEDIA .. "Thumb")
	thumb:SetSize(10, 30)
	bar:SetThumbTexture(thumb)
	bar:SetMinMaxValues(0, 0)
	bar:SetValueStep(1)
	bar:SetObeyStepOnDrag(true)
	list.bar = bar

	local function Count() return math.max(1, math.floor(list:GetHeight() / rowHeight)) end

	function list:Refresh()
		local n = Count()
		for i = 1, n do
			local row = self.rows[i]
			if not row then
				row = CreateFrame("Button", nil, self)
				row:SetHeight(rowHeight)
				row:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
				row:SetPoint("RIGHT", bar, "LEFT", -2, 0)
				make(row)
				self.rows[i] = row
			end
			local line = self.lines[self.offset + i]
			if line then
				row.line = line
				fill(row, line, self.offset + i)
				row:Show()
			else
				row.line = nil
				row:Hide()
			end
		end
		for i = n + 1, #self.rows do self.rows[i]:Hide() end
		local max = math.max(0, #self.lines - n)
		bar:SetMinMaxValues(0, max)
		bar:SetShown(max > 0)
		if bar:GetValue() ~= self.offset then bar:SetValue(self.offset) end
	end

	function list:SetLines(lines, keepOffset)
		self.lines = lines or {}
		if not keepOffset then self.offset = 0 end
		local max = math.max(0, #self.lines - Count())
		if self.offset > max then self.offset = max end
		self:Refresh()
	end

	function list:Scroll(delta)
		local max = math.max(0, #self.lines - Count())
		self.offset = math.max(0, math.min(max, self.offset - delta * 3))
		self:Refresh()
	end

	list:SetScript("OnMouseWheel", function(self, delta) self:Scroll(delta) end)
	list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
	bar:SetScript("OnValueChanged", function(_, value)
		value = math.floor(value + 0.5)
		if value ~= list.offset then
			list.offset = value
			list:Refresh()
		end
	end)
	return list
end

-- A row's highlight, the gold glow under the mouse.
function W.RowHighlight(row)
	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetTexture(MEDIA .. "RowHighlight")
	hl:SetAllPoints()
	hl:SetBlendMode("ADD")
	return hl
end

---------------------------------------------------------------------------------------------
-- Dropdown and menu
---------------------------------------------------------------------------------------------

local catcher   -- closes the open menu on a click elsewhere
local openMenu

function W.CloseMenu()
	if openMenu then
		local m = openMenu
		openMenu = nil
		m:Hide()
		if m.onClose then m.onClose() end
	end
	if catcher then catcher:Hide() end
end

-- A popup menu that stays open while you tick. build(menu) adds entries with:
--   menu:Heading(text), menu:Tick(label, checked, onChange, opts), menu:Choice(label, chosen,
--   onPick), menu:NumberTick(label, checked, number, onChange), menu:Gap()
-- opts.dim greys an entry out.
function W.Menu(anchor, width, build)
	W.CloseMenu()
	if not catcher then
		catcher = CreateFrame("Button", nil, UIParent)
		catcher:SetAllPoints(UIParent)
		catcher:SetFrameStrata("FULLSCREEN")
		catcher:RegisterForClicks("AnyDown")
		catcher:SetScript("OnClick", W.CloseMenu)
	end
	local m = W.menuFrame
	if not m then
		m = CreateFrame("Frame", nil, UIParent)
		m:SetFrameStrata("FULLSCREEN_DIALOG")
		m:EnableMouse(true)
		W.Skin(m, "plate", 12)
		m.entries = {}
		m:SetScript("OnKeyDown", function(self, key)
			if key == "ESCAPE" then
				self:SetPropagateKeyboardInput(false)
				W.CloseMenu()
			else
				self:SetPropagateKeyboardInput(true)
			end
		end)
		W.menuFrame = m
	end
	for _, e in ipairs(m.entries) do e:Hide() end
	m.used = 0
	m.y = -10
	m.width = width or 220

	local function Take(kind, maker)
		m.used = m.used + 1
		local e = m.entries[m.used]
		if not e or e.kind ~= kind then
			e = maker()
			e.kind = kind
			if m.entries[m.used] then m.entries[m.used]:Hide() end
			m.entries[m.used] = e
		end
		e:ClearAllPoints()
		e:Show()
		return e
	end

	function m:Heading(text)
		local e = Take("heading", function()
			local f = CreateFrame("Frame", nil, m)
			f:SetHeight(18)
			f.text = W.Heading(f, "", 11)
			f.text:SetPoint("LEFT", 2, 0)
			return f
		end)
		e:SetPoint("TOPLEFT", 10, m.y)
		e:SetPoint("RIGHT", -10, 0)
		e.text:SetText(text:upper())
		m.y = m.y - 20
	end

	function m:Gap() m.y = m.y - 6 end

	function m:Tick(label, checked, onChange, opts)
		local e = Take("tick", function()
			local f = CreateFrame("Frame", nil, m)
			f:SetHeight(20)
			f.tick = W.Tick(f, "", function(on) if f.onChange then f.onChange(on) end end)
			f.tick:SetPoint("LEFT", 2, 0)
			return f
		end)
		e:SetPoint("TOPLEFT", 10, m.y)
		e:SetPoint("RIGHT", -10, 0)
		e.tick:SetLabel(label)
		e.tick:SetChecked(checked)
		e.tick:SetDim(opts and opts.dim)
		e.tick.tip = opts and opts.tip
		e.onChange = onChange
		m.y = m.y - 22
		return e
	end

	function m:Choice(label, chosen, onPick)
		local e = self:Tick(label, chosen, function()
			onPick()
		end)
		return e
	end

	-- A tick box with a number: typing a number ticks the box; unticking keeps the number,
	-- dimmed.
	function m:NumberTick(label, checked, number, onChange, suffix)
		local e = Take("number", function()
			local f = CreateFrame("Frame", nil, m)
			f:SetHeight(20)
			f.tick = W.Tick(f, "", function(on)
				f.field:SetDim(not on)
				if f.onChange then f.onChange(on, f.field:GetNumberOrNil()) end
			end)
			f.tick:SetPoint("LEFT", 2, 0)
			f.field = W.NumberField(f, 40, function(n)
				if n then
					f.tick:SetChecked(true)
					f.field:SetDim(false)
				end
				if f.onChange then f.onChange(f.tick:GetChecked(), n) end
			end)
			f.suffix = W.Text(f, 12, "text")
			return f
		end)
		e:SetPoint("TOPLEFT", 10, m.y)
		e:SetPoint("RIGHT", -10, 0)
		e.tick:SetLabel(label)
		e.tick:SetChecked(checked)
		e.field:ClearAllPoints()
		e.field:SetPoint("LEFT", e.tick.label, "RIGHT", 6, 0)
		e.field:SetNumber(number)
		e.field:SetDim(not checked)
		e.suffix:SetText(suffix or "")
		e.suffix:ClearAllPoints()
		e.suffix:SetPoint("LEFT", e.field, "RIGHT", 4, 0)
		e.onChange = onChange
		m.y = m.y - 22
		return e
	end

	-- Money: like NumberTick, but gold and silver.
	function m:MoneyTick(label, checked, copper, onChange)
		local e = Take("money", function()
			local f = CreateFrame("Frame", nil, m)
			f:SetHeight(20)
			f.tick = W.Tick(f, "", function(on)
				f.field:SetDim(not on)
				if f.onChange then f.onChange(on, f.field:GetCopper()) end
			end)
			f.tick:SetPoint("LEFT", 2, 0)
			f.field = W.MoneyField(f, function(c)
				if c then
					f.tick:SetChecked(true)
					f.field:SetDim(false)
				end
				if f.onChange then f.onChange(f.tick:GetChecked(), c) end
			end)
			return f
		end)
		e:SetPoint("TOPLEFT", 10, m.y)
		e:SetPoint("RIGHT", -10, 0)
		e.tick:SetLabel(label)
		e.tick:SetChecked(checked)
		e.field:ClearAllPoints()
		e.field:SetPoint("LEFT", e.tick.label, "RIGHT", 6, 0)
		e.field:SetCopper(copper)
		e.field:SetDim(not checked)
		e.onChange = onChange
		m.y = m.y - 22
		return e
	end

	build(m)
	m:SetSize(m.width, -m.y + 8)
	m:ClearAllPoints()
	m:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	m:SetClampedToScreen(true)
	m.onClose = nil
	m.anchor = anchor
	catcher:Show()
	m:Show()
	m:EnableKeyboard(true)
	openMenu = m
	return m
end

-- Rebuilds the open menu in place (after a tick changed what it shows).
function W.MenuOpenOn(anchor) return openMenu and openMenu.anchor == anchor end

-- A field-like button with a chevron that opens a menu. build(menu) as for W.Menu.
function W.Dropdown(parent, width, build, menuWidth)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width or 140, 22)
	W.Skin(b, "field", 6)
	b.text = W.Text(b, 12, "text")
	b.text:SetPoint("LEFT", 8, 0)
	b.text:SetPoint("RIGHT", -20, 0)
	b.chevron = b:CreateTexture(nil, "OVERLAY")
	b.chevron:SetTexture(MEDIA .. "Chevron")
	b.chevron:SetSize(12, 12)
	b.chevron:SetPoint("RIGHT", -6, 0)
	b:SetScript("OnClick", function(self)
		if W.MenuOpenOn(self) then
			W.CloseMenu()
		else
			W.Menu(self, menuWidth or math.max(self:GetWidth(), 220), build)
		end
	end)
	b:SetScript("OnEnter", function(self) self.chevron:SetVertexColor(1, 0.9, 0.6) end)
	b:SetScript("OnLeave", function(self) self.chevron:SetVertexColor(1, 1, 1) end)
	function b:SetLabel(t) self.text:SetText(t) end
	function b:Reopen()
		if W.MenuOpenOn(self) then W.Menu(self, menuWidth or math.max(self:GetWidth(), 220), build) end
	end
	return b
end

---------------------------------------------------------------------------------------------
-- A panel: the dark plate
---------------------------------------------------------------------------------------------

function W.Panel(parent, name)
	local f = CreateFrame("Frame", name, parent)
	W.Skin(f, "plate", 12)
	return f
end

-- The fold arrow of a heading: open or closed.
function W.Fold(parent)
	local t = parent:CreateTexture(nil, "OVERLAY")
	t:SetTexture(MEDIA .. "Chevron")
	t:SetSize(12, 12)
	function t:SetOpen(open)
		if open then self:SetRotation(0) else self:SetRotation(math.pi / 2) end
	end
	return t
end

-- An item's name in its quality color.
function W.QualityName(name, quality)
	local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1]
	if color and color.hex then return color.hex .. (name or "?") .. "|r" end
	return name or "?"
end
