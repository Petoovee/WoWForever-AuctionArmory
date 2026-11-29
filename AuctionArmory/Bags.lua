-- AuctionArmory: Bags
-- Upgrade arrows in the bags. The rule is the scorer's (its IsUpgrade; for Pawn,
-- PawnShouldItemLinkHaveUpgradeArrow), so an arrow agrees with what hovering the item says:
--   green  an upgrade, and nothing in its tooltip is red: it can be put on now
--   grey   an upgrade whose only red line is the level: one to keep for later
--   none   anything else red (class, skill, reputation, armor not learned), or no upgrade
-- This file has the rule and the game's own bag and bank buttons; the arrow is the game's
-- own upgrade-arrow art on a texture of ours, in the place the slot has for it, so an addon
-- that hides the game's arrow doesn't take ours with it.

local _, ns = ...
local A = {}
ns.Bags = A

local RETRIES = 5
local answers = {}    -- link -> "green" | "grey" | "none"
local tries = {}      -- link -> how often the scorer said "not sure yet"

function A.Enabled() return ns.db and ns.db.arrows and ns.Scorer.Ready() and ns.Scorer.Has("IsUpgrade") end

local Retry

-- The arrow for a link: "green", "grey" or nil; and true as a second value when the answer
-- isn't known yet (the caller is told again through ARROWS_CHANGED).
function A.Answer(link)
	if not link or not A.Enabled() then return nil end
	local known = answers[link]
	if known then return known ~= "none" and known or nil end
	local upgrade = ns.Scorer.IsUpgrade(link)
	local answer
	if upgrade == nil then
		tries[link] = (tries[link] or 0) + 1
		if tries[link] <= RETRIES then
			if not ns.ItemLoaded(link) then ns.WhenItemLoaded(link) end
			Retry()
			return nil, true
		end
		answer = "none"
	elseif not upgrade then
		answer = "none"
	else
		local verdict = ns.Usable.ForBags(link)
		if verdict == nil then
			Retry()
			return nil, true
		end
		answer = verdict == "now" and "green" or verdict == "later" and "grey" or "none"
	end
	answers[link] = answer
	return answer ~= "none" and answer or nil
end

-- The look of an arrow on a texture: the game's art, greyed for "later".
local ATLAS = "bags-greenarrow"
local hasAtlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(ATLAS) ~= nil

function A.Style(tex, answer, model)
	if not answer then
		tex:Hide()
		return
	end
	local atlas = model and model.GetAtlas and model:GetAtlas()
	if atlas then
		tex:SetAtlas(atlas)
	elseif model and model.GetTexture and model:GetTexture() then
		tex:SetTexture(model:GetTexture())
		tex:SetTexCoord(model:GetTexCoord())
	elseif hasAtlas then
		tex:SetAtlas(ATLAS)
	else
		tex:SetTexture("Interface\\Buttons\\UI-MicroStream-Green")
	end
	tex:SetDesaturated(answer == "grey")
	if answer == "grey" then tex:SetVertexColor(0.85, 0.85, 0.85) else tex:SetVertexColor(1, 1, 1) end
	tex:Show()
end

-- A burst of changes, once: drop every answer and repaint.
local Changed = ns.Debounce(0.3, function()
	wipe(answers)
	wipe(tries)
	ns.Send("ARROWS_CHANGED")
end)
A.Changed = Changed

Retry = ns.Debounce(0.5, function() ns.Send("ARROWS_CHANGED") end)

ns.Listen("SCALES_CHANGED", Changed)
ns.Listen("SCORER_READY", Changed)
ns.Listen("CARD_CHANGED", function(key)
	if key == ns.Roster.MyKey() then Changed() end
end)
ns.On("PLAYER_LEVEL_UP", function() Changed() end)
ns.On("SKILL_LINES_CHANGED", function() Changed() end)
ns.On("PLAYER_EQUIPMENT_CHANGED", function() Changed() end)

---------------------------------------------------------------------------------------------
-- The game's bag and bank buttons
---------------------------------------------------------------------------------------------

local function Arrow(button)
	local tex = button.AuctionArmoryArrow
	if tex then return tex end
	tex = button:CreateTexture(nil, "OVERLAY", nil, 3)
	local model = button.UpgradeIcon
	if model and model:GetNumPoints() > 0 then
		for i = 1, model:GetNumPoints() do tex:SetPoint(model:GetPoint(i)) end
		local w, h = model:GetSize()
		tex:SetSize(w > 0 and w or 16, h > 0 and h or 16)
	else
		tex:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
		tex:SetSize(16, 16)
	end
	tex:Hide()
	button.AuctionArmoryArrow = tex
	return tex
end

local function BagOf(button)
	if button.GetBagID then return button:GetBagID() end
	local parent = button:GetParent()
	return parent and parent.GetID and parent:GetID()
end

local function PaintButton(button, bag)
	if not button or not button.GetID then return end
	bag = bag or BagOf(button)
	if not bag then return end
	local link = C_Container.GetContainerItemLink(bag, button:GetID())
	local answer = A.Answer(link)
	A.Style(Arrow(button), answer, button.UpgradeIcon)
end

local function PaintFrame(frame)
	if not frame or not frame:IsShown() then return end
	if frame.EnumerateValidItems then
		for _, button in frame:EnumerateValidItems() do PaintButton(button) end
	elseif frame.GetName and frame:GetName() then
		local prefix = frame:GetName() .. "Item"
		for i = 1, frame.size or 36 do
			local button = _G[prefix .. i]
			if button then PaintButton(button, frame:GetID()) end
		end
	end
end

local NUM_FRAMES = NUM_TOTAL_BAG_FRAMES or NUM_CONTAINER_FRAMES or 13

local function Frames()
	local list = {}
	if ContainerFrameCombinedBags then list[#list + 1] = ContainerFrameCombinedBags end
	for i = 1, NUM_FRAMES do
		local f = _G["ContainerFrame" .. i]
		if f then list[#list + 1] = f end
	end
	return list
end

local function PaintBank()
	if not (BankFrame and BankFrame:IsShown()) then return end
	local bank = BANK_CONTAINER or -1
	for i = 1, NUM_BANKGENERIC_SLOTS or 28 do
		local button = _G["BankFrameItem" .. i]
		if button then PaintButton(button, bank) end
	end
end

local function PaintAll()
	for _, f in ipairs(Frames()) do PaintFrame(f) end
	PaintBank()
end

local hooked = false
local function Hook()
	if hooked then return end
	hooked = true
	for _, f in ipairs(Frames()) do
		if f.UpdateItems then hooksecurefunc(f, "UpdateItems", PaintFrame) end
	end
	if not (ContainerFrame1 and ContainerFrame1.UpdateItems) and ContainerFrame_Update then
		hooksecurefunc("ContainerFrame_Update", PaintFrame)
	end
	if BankFrameItemButton_Update then
		hooksecurefunc("BankFrameItemButton_Update", function(button)
			local parent = button:GetParent()
			local bag = parent and parent.GetID and parent:GetID()
			if bag == 0 and BankFrame and parent == BankFrame then bag = BANK_CONTAINER or -1 end
			PaintButton(button, bag)
		end)
	end
end

ns.Listen("LOGIN", Hook)
ns.Listen("ARROWS_CHANGED", PaintAll)
ns.On("BANKFRAME_OPENED", function() C_Timer.After(0.1, PaintBank) end)

function A.Repaint() PaintAll() end
