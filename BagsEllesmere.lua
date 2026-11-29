-- AuctionArmory: BagsEllesmere
-- EllesmereUI Bags hides the game's bag windows and draws its own. Its slots get the same
-- arrow through its hook for other addons (EUI_Bags.RegisterItemOverlayIcon); the arrow goes
-- on button._textOverlay. We never ask it to redraw (its redraw re-sorts the bags): we keep
-- what each slot was last drawn with and repaint our own arrows when the answers change.

local _, ns = ...

local painted = setmetatable({}, { __mode = "k" })   -- button -> { link, tex }

local function Texture(btn, rec)
	if rec.tex then return rec.tex end
	local host = btn._textOverlay or btn
	local tex = host:CreateTexture(nil, "OVERLAY", nil, 7)
	tex:SetPoint("TOPLEFT", host, "TOPLEFT", 1, -1)
	tex:SetSize(14, 14)
	tex:Hide()
	rec.tex = tex
	return tex
end

-- Called by EllesmereUI Bags for each slot it draws. data is valid during the call only.
local function Paint(btn, data)
	local rec = painted[btn]
	if not rec then
		rec = {}
		painted[btn] = rec
	end
	rec.link = data and data.itemLink or nil
	ns.Bags.Style(Texture(btn, rec), ns.Bags.Answer(rec.link))
end

local function Repaint()
	for btn, rec in pairs(painted) do
		if rec.tex then
			if btn:IsVisible() then
				ns.Bags.Style(rec.tex, ns.Bags.Answer(rec.link))
			elseif not ns.Bags.Enabled() then
				rec.tex:Hide()
			end
		end
	end
end

ns.Listen("LOGIN", function()
	if EUI_Bags and EUI_Bags.RegisterItemOverlayIcon then
		EUI_Bags.RegisterItemOverlayIcon("AuctionArmory", Paint)
		ns.Listen("ARROWS_CHANGED", Repaint)
	end
end)
