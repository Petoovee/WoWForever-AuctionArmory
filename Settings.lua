-- AuctionArmory: Settings
-- The settings page, a page in the game's own Settings window (AddOns list), opened from
-- the button on the tabs. It holds the characters on the account, each with a Forget
-- button, and the bag-arrow switch. Everything else lives on the tabs.

local _, ns = ...
local S = {}
ns.Settings = S

local W = ns.Widgets
local panel, category, arrows
local rows = {}

local function Ago(t)
	if not t then return "never" end
	local d = time() - t
	if d < 3600 then return "just now" end
	if d < 86400 then return math.floor(d / 3600) .. " h ago" end
	return math.floor(d / 86400) .. " days ago"
end

local function Refresh()
	if not panel or not panel:IsVisible() then return end
	arrows:SetChecked(ns.db.arrows)
	local cards = ns.Roster.All()
	for _, r in ipairs(rows) do r:Hide() end
	local y = -150
	for i, card in ipairs(cards) do
		local r = rows[i]
		if not r then
			r = CreateFrame("Frame", nil, panel)
			r:SetHeight(24)
			r.name = W.Text(r, 13)
			r.name:SetPoint("LEFT", 4, 0)
			r.name:SetWidth(220)
			r.info = W.Text(r, 12, "dim")
			r.info:SetPoint("LEFT", 230, 0)
			r.info:SetWidth(260)
			r.forget = W.Button(r, "Forget", 80, 20, function(self)
				local key = self:GetParent().key
				ns.Bought.ForgetCharacter(key)
				ns.Roster.Forget(key)
				Refresh()
			end)
			r.forget:SetPoint("RIGHT", -4, 0)
			rows[i] = r
		end
		r.key = card.key
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 16, y)
		r:SetPoint("RIGHT", -16, 0)
		local isMe = ns.Roster.IsMe(card)
		r.name:SetText(ns.Roster.Colored(card, card.key) .. (isMe and " |cff8c8780(you)|r" or ""))
		local bought = #ns.Bought.For(card.key)
		local className = card.class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[card.class] or card.class or "?"
		r.info:SetText(("Level %s %s · seen %s%s"):format(tostring(card.level or "?"), className,
			isMe and "now" or Ago(card.seen), bought > 0 and (" · %d bought"):format(bought) or ""))
		r.forget:SetEnabled(not isMe)
		r.forget.tip = isMe and "This is the character you are playing." or
			"Forget this character's card and what was bought for it. Log in with it to write it down again."
		r:Show()
		y = y - 26
	end
end

local function Create()
	panel = CreateFrame("Frame")
	panel.name = ns.TITLE

	local title = W.Heading(panel, ns.TITLE, 16)
	title:SetPoint("TOPLEFT", 16, -16)
	local sub = W.Text(panel, 12, "dim")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	sub:SetText("Upgrades and consumables from the auction house, scored with Pawn. Filters and the scale live on the tabs.")

	arrows = W.Tick(panel, "Upgrade arrows in the bags", function(on)
		ns.db.arrows = on
		ns.Bags.Changed()
	end)
	arrows:SetPoint("TOPLEFT", 18, -70)
	arrows.tip = "Green: an upgrade you can put on now. Grey: an upgrade for when you reach its level."

	local heading = W.Heading(panel, "Characters", 12)
	heading:SetPoint("TOPLEFT", 16, -110)
	local note = W.Text(panel, 11, "dim")
	note:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -4)
	note:SetText("A character is written down while it is played. Log in with an alt once to make lists for it.")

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
ns.Listen("CARDS_CHANGED", Refresh)
ns.Listen("BOUGHT_CHANGED", Refresh)
