-- AuctionArmory: Mail
-- The mail helper. At a mailbox, a strip with one button per alt that has bought items in
-- your bags. A button opens Send Mail, fills in the name and a subject and attaches the
-- items the way a right-click does. You still press Send yourself. An entry sent in a
-- letter, by the button or by hand, is marked as on its way to that character.

local _, ns = ...
local M = {}
ns.Mail = M

local W = ns.Widgets
local strip
local buttons = {}
local MAX_ATTACH = ATTACHMENTS_MAX_SEND or 12
local SUBJECT = "AuctionArmory"

-- What the bags hold for others: { { card, entries = { entry, ... }, places = { {bag, slot} } }, ... }
local function Parcels()
	local byKey, order = {}, {}
	local taken = {}
	for _, e in ipairs(ns.Bought.ToSend()) do
		local bag, slot = ns.Bought.FindInBags(e, taken)
		if bag then
			taken[bag .. ":" .. slot] = true
			local group = byKey[e.to]
			if not group then
				local card = ns.Roster.Get(e.to)
				group = { key = e.to, card = card, entries = {}, places = {} }
				byKey[e.to] = group
				order[#order + 1] = group
			end
			group.entries[#group.entries + 1] = e
			group.places[#group.places + 1] = { bag = bag, slot = slot }
		end
	end
	return order
end

local function Address(group)
	if group.card then return ns.Roster.Address(group.card) end
	return group.key
end

local function Attach(group)
	if not (MailFrame and MailFrame:IsShown()) then return end
	-- The Send Mail page takes a right-clicked item as an attachment only while it is up.
	if MailFrameTab2 and not (SendMailFrame and SendMailFrame:IsShown()) then MailFrameTab2:Click() end
	if not (SendMailFrame and SendMailFrame:IsShown()) then return end
	local to = Address(group)
	local written = SendMailNameEditBox and SendMailNameEditBox:GetText() or ""
	local hasItems = false
	for i = 1, MAX_ATTACH do
		if GetSendMailItem(i) then hasItems = true end
	end
	-- Never into a letter that is going to someone else.
	if hasItems and written ~= "" and written:lower() ~= to:lower() then
		ns.Print("The letter on the Send Mail page is for " .. written .. ". Send or clear it first.")
		return
	end
	if SendMailNameEditBox then SendMailNameEditBox:SetText(to) end
	if SendMailSubjectEditBox and (SendMailSubjectEditBox:GetText() or "") == "" then
		SendMailSubjectEditBox:SetText(SUBJECT)
	end
	local free = 0
	for i = 1, MAX_ATTACH do
		if not GetSendMailItem(i) then free = free + 1 end
	end
	for i = 1, math.min(free, #group.places) do
		local p = group.places[i]
		C_Container.UseContainerItem(p.bag, p.slot)
	end
	if #group.places > free then
		ns.Print(("%d more for %s next letter."):format(#group.places - free, to))
	end
end

local function Refresh()
	if not strip or not (MailFrame and MailFrame:IsShown()) then return end
	local groups = Parcels()
	for _, b in ipairs(buttons) do b:Hide() end
	if #groups == 0 then
		strip:Hide()
		return
	end
	local y = -30
	for i, group in ipairs(groups) do
		local b = buttons[i]
		if not b then
			b = W.Button(strip, "", 236, 22, function(self) if self.group then Attach(self.group) end end)
			buttons[i] = b
		end
		b.group = group
		local name = group.card and ns.Roster.Colored(group.card, group.card.key) or group.key
		b:SetLabel(("Send %d to %s"):format(#group.places, name))
		b:ClearAllPoints()
		b:SetPoint("TOP", strip, "TOP", 0, y)
		b:Show()
		y = y - 26
	end
	strip:SetHeight(-y + 8)
	strip:Show()
end
local RefreshSoon = ns.Debounce(0.2, Refresh)

local function Create()
	strip = W.Panel(MailFrame)
	strip:SetWidth(256)
	strip:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 4, 0)
	strip.title = W.Heading(strip, "Bought for your alts", 11)
	strip.title:SetPoint("TOP", 0, -12)
	strip:Hide()
end

ns.On("MAIL_SHOW", function()
	if not strip then Create() end
	RefreshSoon()
end)
ns.On("MAIL_CLOSED", function() if strip then strip:Hide() end end)
ns.On("BAG_UPDATE_DELAYED", function() RefreshSoon() end)
ns.Listen("BOUGHT_CHANGED", function() RefreshSoon() end)

---------------------------------------------------------------------------------------------
-- Noticing what was sent, by the button or by hand
---------------------------------------------------------------------------------------------

local sending   -- { to = recipient, ids = { itemID = count } } until the server answers

local function ReadLetter(recipient)
	local ids = {}
	for i = 1, MAX_ATTACH do
		local link = GetSendMailItemLink and GetSendMailItemLink(i)
		local id = link and ns.ItemID(link)
		if id then ids[id] = (ids[id] or 0) + 1 end
	end
	sending = next(ids) and { to = (recipient or ""):lower(), ids = ids } or nil
end
if SendMail then hooksecurefunc("SendMail", ReadLetter) end

local function Matches(entry, to)
	local card = ns.Roster.Get(entry.to)
	if card then
		if ns.Roster.Address(card):lower() == to then return true end
		if (card.name or ""):lower() == to then return true end
	end
	return entry.to:lower() == to
end

ns.On("MAIL_SEND_SUCCESS", function()
	local letter = sending
	sending = nil
	if not letter then return end
	for _, e in ipairs(ns.Bought.ToSend()) do
		local n = letter.ids[e.itemID]
		if n and n > 0 and Matches(e, letter.to) then
			letter.ids[e.itemID] = n - 1
			ns.Bought.MarkSent(e)
		end
	end
	RefreshSoon()
end)
ns.On("MAIL_FAILED", function() sending = nil end)
