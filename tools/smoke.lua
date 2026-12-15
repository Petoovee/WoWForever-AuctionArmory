-- AuctionArmory smoke test: loads every file of the TOC, in order, against a small stand-in
-- for the game, and drives login, a gear scan, price checks, a purchase, the best set,
-- crafts (AuctionArmory_Professions) and consumables. It catches load errors, typos and broken wiring; it
-- proves nothing about the real client. Run from the repository's top folder:
--   lua5.1 tools/smoke.lua

local clock = 0
local timers = {}
local errors = {}

---------------------------------------------------------------------------------------------
-- The stand-in game
---------------------------------------------------------------------------------------------

local function noop() end
_G.geterrorhandler = function() return function(e) errors[#errors + 1] = tostring(e) .. "\n" .. debug.traceback() end end
_G.seterrorhandler = noop
function _G.GetTime() return clock end
function _G.debugprofilestop() return clock * 1000 end
function _G.time() return 1800000000 + math.floor(clock) end
function _G.wipe(t) for k in pairs(t) do t[k] = nil end return t end
function _G.strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
_G.strmatch = string.match
_G.tinsert = table.insert
function _G.issecretvalue() return false end
function _G.securecallfunction(fn, ...) return fn(...) end
-- As the game's: an error for a number that isn't finite.
function _G.BreakUpLargeNumbers(n)
	if type(n) ~= "number" or n ~= n or n == math.huge or n == -math.huge then
		error("bad argument #1 to 'BreakUpLargeNumbers' (must be a finite number)", 2)
	end
	return tostring(n)
end
function _G.IsModifiedClick() return false end
_G.ChatEdit_InsertLink = noop

function _G.hooksecurefunc(a, b, c)
	local t, name, fn = _G, a, b
	if type(a) == "table" then t, name, fn = a, b, c end
	local orig = t[name]
	t[name] = function(...)
		local r = { orig(...) }
		fn(...)
		return unpack(r)
	end
end

local Timer = {}
Timer.__index = Timer
function Timer:Cancel() self.cancelled = true end
_G.C_Timer = {
	After = function(d, fn) timers[#timers + 1] = { at = clock + d, fn = fn } end,
	NewTimer = function(d, fn)
		local t = setmetatable({ at = clock + d, fn = fn }, Timer)
		timers[#timers + 1] = t
		return t
	end,
	NewTicker = function(d, fn, n)
		local t = setmetatable({}, Timer)
		local count = 0
		local function Tick()
			if t.cancelled then return end
			count = count + 1
			fn(t)
			if not n or count < n then timers[#timers + 1] = { at = clock + d, fn = Tick, owner = t } end
		end
		timers[#timers + 1] = { at = clock + d, fn = Tick, owner = t }
		return t
	end,
}

-- Frames: every method exists; the ones that matter keep state.
local frames = {}
local Frame = {}
local function MakeObject(kind, parent)
	local o = { kind = kind, shown = kind ~= "Frame" or true, scripts = {}, parent = parent, points = 0,
		w = 100, h = 20, text = "", checked = false, enabled = true, id = 0 }
	return setmetatable(o, Frame)
end
local METHOD = { "^Set", "^Get", "^Is", "^Enable", "^Disable", "^Register", "^Unregister", "^Create",
	"^Clear", "^Hook", "^Add", "^Lock", "^Unlock", "^Start", "^Stop", "^Play", "^Raise", "^Lower" }
Frame.__index = function(self, k)
	local v = rawget(Frame, k)
	if v ~= nil then return v end
	if type(k) == "string" then
		for _, p in ipairs(METHOD) do if k:find(p) then return noop end end
	end
	return nil
end
function Frame:SetScript(name, fn) self.scripts[name] = fn end
function Frame:GetScript(name) return self.scripts[name] end
function Frame:HookScript(name, fn)
	local old = self.scripts[name]
	self.scripts[name] = function(...) if old then old(...) end fn(...) end
end
function Frame:Show()
	if self.shown then return end
	self.shown = true
	if self.scripts.OnShow then self.scripts.OnShow(self) end
end
function Frame:Hide()
	if not self.shown then return end
	self.shown = false
	if self.scripts.OnHide then self.scripts.OnHide(self) end
end
function Frame:SetShown(on) if on then self:Show() else self:Hide() end end
function Frame:IsShown() return self.shown end
function Frame:IsVisible()
	local f = self
	while f do
		if not f.shown then return false end
		f = f.parent
	end
	return true
end
function Frame:GetParent() return self.parent end
function Frame:SetParent(p) self.parent = p end
function Frame:CreateTexture() return MakeObject("Texture", self) end
function Frame:CreateFontString() return MakeObject("FontString", self) end
function Frame:SetText(t) self.text = t end
function Frame:GetText() return self.text end
function Frame:GetStringWidth() return #(tostring(self.text or "")) * 6 end
function Frame:GetUnboundedStringWidth() return #(tostring(self.text or "")) * 6 end
function Frame:SetWidth(w) self.w = w end
function Frame:SetHeight(h) self.h = h end
function Frame:SetSize(w, h) self.w, self.h = w, h end
function Frame:GetWidth() return self.w end
function Frame:GetHeight() return self.h end
function Frame:GetSize() return self.w, self.h end
function Frame:SetPoint() self.points = self.points + 1 end
function Frame:ClearAllPoints() self.points = 0 end
function Frame:GetNumPoints() return self.points end
function Frame:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
function Frame:GetFrameLevel() return 1 end
function Frame:GetID() return self.id end
function Frame:SetID(id) self.id = id end
function Frame:IsEnabled() return self.enabled end
function Frame:Enable() self.enabled = true end
function Frame:Disable() self.enabled = false end
function Frame:SetEnabled(on) self.enabled = on and true or false end
function Frame:IsMouseOver() return false end
function Frame:GetValue() return self.value or 0 end
function Frame:SetValue(v) self.value = v; if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, v) end end
function Frame:GetMinMaxValues() return 0, 0 end
function Frame:HasFocus() return false end
function Frame:GetFont() return "Fonts\\FRIZQT__.TTF", 12 end
function Frame:IsObjectType() return true end
function Frame:GetName() return self.name end
function Frame:GetAtlas() return nil end
function Frame:GetTexture() return nil end
function Frame:Click(...) if self.scripts.OnClick then self.scripts.OnClick(self, ...) end end
function Frame:RegisterEvent(e) self.events = self.events or {}; self.events[e] = true end
function Frame:UnregisterEvent(e) if self.events then self.events[e] = nil end end

function _G.CreateFrame(kind, name, parent)
	local f = MakeObject(kind, parent)
	f.name = name
	if kind ~= "Frame" or true then f.shown = true end
	frames[#frames + 1] = f
	if name then _G[name] = f end
	return f
end

local function Fire(event, ...)
	for _, f in ipairs(frames) do
		if f.events and f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
	end
end

local function Step(dt)
	clock = clock + (dt or 0.05)
	local due = {}
	for i = #timers, 1, -1 do
		local t = timers[i]
		if t.at <= clock then
			table.remove(timers, i)
			due[#due + 1] = t
		end
	end
	for i = #due, 1, -1 do
		local t = due[i]
		if not t.cancelled and not (t.owner and t.owner.cancelled) then t.fn() end
	end
	for _, f in ipairs(frames) do
		if f.scripts.OnUpdate and f:IsVisible() then f.scripts.OnUpdate(f, dt or 0.05) end
	end
end
local function Run(seconds)
	for _ = 1, math.floor(seconds / 0.05) do Step(0.05) end
end

-- Constants and enums.
_G.Enum = {
	ItemClass = { Consumable = 0, Weapon = 2, Armor = 4 },
	AuctionHouseFilter = { PoorQuality = 0, CommonQuality = 1, UncommonQuality = 2, RareQuality = 3, EpicQuality = 4, LegendaryQuality = 5, ArtifactQuality = 6 },
	AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4 },
	PowerType = { Mana = 0 },
}
_G.RAID_CLASS_COLORS = { SHAMAN = { colorStr = "ff0070de" } }
_G.LOCALIZED_CLASS_NAMES_MALE = { SHAMAN = "Shaman" }
_G.ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" }, [2] = { hex = "|cff1eff00" }, [3] = { hex = "|cff0070dd" } }
_G.ITEM_MIN_LEVEL = "Requires Level %d"
_G.ITEM_CLASSES_ALLOWED = "Classes: %s"
_G.ITEM_SPELL_TRIGGER_ONUSE = "Use:"
_G.INVTYPE_HEAD, _G.INVTYPE_FINGER, _G.INVTYPE_WEAPON = "Head", "Finger", "One-Hand"
_G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) print("chat: " .. m) end }
_G.GameFontNormal = MakeObject("Font")
_G.UIParent = CreateFrame("Frame", "UIParent")
_G.GameTooltip = CreateFrame("GameTooltip", "GameTooltip")
_G.ShoppingTooltip1 = CreateFrame("GameTooltip", "ShoppingTooltip1")
_G.ShoppingTooltip2 = CreateFrame("GameTooltip", "ShoppingTooltip2")
_G.PanelTemplates_TabResize, _G.PanelTemplates_DeselectTab, _G.PanelTemplates_SelectTab = noop, noop, noop
_G.Settings = {
	RegisterCanvasLayoutCategory = function() return { GetID = function() return 1 end } end,
	RegisterAddOnCategory = noop, OpenToCategory = function() print("settings opened") end,
}
_G.WOW_PROJECT_ID, _G.WOW_PROJECT_MAINLINE = 1, 1

-- The character.
local money = 50 * 10000
function _G.GetMoney() return money end
function _G.UnitName() return "Oxxy", "Mendhand" end
function _G.UnitClass() return "Shaman", "SHAMAN", 7 end
function _G.UnitRace() return "Troll", "Troll" end
function _G.UnitLevel() return 30 end
function _G.UnitPowerMax() return 1000 end
function _G.CanDualWield() return false end
-- Armor and weapon skills, and two Tailoring recipes: Silk Hood and Bolt of Silk Cloth.
function _G.IsPlayerSpell(id) return id == 9078 or id == 9077 or id == 9116 or id == 198 or id == 227 or id == 1180
	or id == 5001 or id == 5002 end
function _G.GetNumSkillLines() return 2 end
function _G.GetSkillLineInfo(i)
	if i == 1 then return "Professions", true end
	return "Tailoring", false, nil, 100
end
function _G.GetRealmName() return "" end

-- Items: id -> { name, equipLoc, class, sub, req, sell, score, stack }
local ITEMS = {
	[100] = { "Worn Cap", "INVTYPE_HEAD", 4, 2, 20, 100, 10 },
	[101] = { "Fine Cap", "INVTYPE_HEAD", 4, 2, 25, 300, 15 },
	[102] = { "Grand Cap", "INVTYPE_HEAD", 4, 2, 28, 500, 22 },
	[103] = { "Plate Cap", "INVTYPE_HEAD", 4, 4, 28, 500, 40 },          -- can't wear plate
	[110] = { "Old Ring", "INVTYPE_FINGER", 4, 0, 10, 50, 3 },
	[111] = { "Nice Ring", "INVTYPE_FINGER", 4, 0, 25, 200, 8 },
	[112] = { "Great Ring", "INVTYPE_FINGER", 4, 0, 29, 900, 12 },
	[120] = { "Old Mace", "INVTYPE_WEAPON", 2, 4, 20, 100, 10 },
	[121] = { "Good Mace", "INVTYPE_WEAPON", 2, 4, 27, 400, 16 },
	[122] = { "Big Axe", "INVTYPE_2HWEAPON", 2, 1, 27, 600, 30 },        -- untrained 2H axe
	[130] = { "High Helm", "INVTYPE_HEAD", 4, 2, 40, 900, 50 },           -- too high
	[200] = { "Elixir of Agility", nil, 0, 2, 20, 10, nil, 20 },
	[201] = { "Healing Potion", nil, 0, 1, 15, 10, nil, 20 },
	[202] = { "Mystery Draught", nil, 0, 1, 10, 10, nil, 20 },
	-- Crafts (made-up CraftData below) and their materials.
	[300] = { "Silk Hood", "INVTYPE_HEAD", 4, 1, 26, 200, 35 },
	[301] = { "Moon Robe", "INVTYPE_CHEST", 4, 1, 25, 100, 20 },
	[302] = { "Star Belt", "INVTYPE_WAIST", 4, 1, 25, 100, 12 },
	[310] = { "Bolt of Silk Cloth", nil, 7, 5, 1, 10, nil, 20 },
	[311] = { "Silk Cloth", nil, 7, 5, 1, 10, nil, 20 },
	[320] = { "Pattern: Star Belt", nil, 9, 2, 1, 10, nil },
	[2321] = { "Fine Thread", nil, 7, 5, 1, 10, nil, 20 },
	-- A variant ("of the Monkey"): the game gives no sample link; the scan builds it from
	-- VariantData (item 6548, suffix 14300 is bonus 12718).
	[6548] = { "Monkey Cuffs", "INVTYPE_WRIST", 4, 2, 25, 300, 15 },
}
-- Plenty of gear above the character's level, as on a real auction house.
for i = 1, 300 do
	ITEMS[1000 + i] = { "Filler " .. i, "INVTYPE_HEAD", 4, 2, 31 + (i % 30), 100, 60 }
end
local function IDOf(x)
	if type(x) == "number" then return x end
	return tonumber(tostring(x):match("item:(%d+)"))
end
local function Link(id) return ("|cff1eff00|Hitem:%d::::::::30:::::|h[%s]|h|r"):format(id, ITEMS[id][1]) end
_G.C_Item = {
	GetItemInfoInstant = function(x)
		local id = IDOf(x)
		local it = ITEMS[id]
		if not it then return nil end
		return id, "", "", it[2] or "", 1000 + id, it[3], it[4]
	end,
	GetItemInfo = function(x)
		if type(x) == "string" and x:find("^item:6548:+1:12718$") then _G.VARIANT_BUILT = true end
		local id = IDOf(x)
		local it = ITEMS[id]
		if not it then return nil end
		return it[1], Link(id), 2, 30, it[5], "", "", it[8] or 1, it[2] or "", 1000 + id, it[6]
	end,
	IsItemDataCachedByID = function() return true end,
	RequestLoadItemDataByID = noop,
	GetItemMaxStackSizeByID = function(id) return ITEMS[id] and ITEMS[id][8] or 1 end,
	GetItemSubClassInfo = function(c, s) return "Kind" .. c .. "." .. s end,
	GetDetailedItemLevelInfo = function() return 30 end,
}
local RED = { r = 1, g = 0.125, b = 0.125 }
local WHITE = { r = 1, g = 1, b = 1 }
_G.C_TooltipInfo = {
	GetHyperlink = function(link)
		local id = IDOf(link)
		local it = ITEMS[id]
		local lines = { { leftText = it[1], leftColor = WHITE } }
		if it[4] == 4 and it[3] == 4 then lines[#lines + 1] = { leftText = "Head", rightText = "Plate", leftColor = WHITE, rightColor = RED } end
		if it[3] == 2 and it[4] == 1 then lines[#lines + 1] = { leftText = "Two-Hand", rightText = "Axe", leftColor = WHITE, rightColor = RED } end
		lines[#lines + 1] = { leftText = "Requires Level " .. it[5], leftColor = it[5] > 30 and RED or WHITE }
		if id == 200 then lines[#lines + 1] = { leftText = "Use: Increases Agility by 25 for 1 hour.", leftColor = WHITE } end
		if id == 201 then lines[#lines + 1] = { leftText = "Use: Restores 455 to 585 health.", leftColor = WHITE } end
		if id == 202 then lines[#lines + 1] = { leftText = "Use: Does something odd.", leftColor = WHITE } end
		return { lines = lines }
	end,
}
_G.C_Container = {
	GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
	GetContainerItemID = function(bag, slot) local l = _G.BAGS[slot] return bag == 0 and l and IDOf(l) or nil end,
	GetContainerItemLink = function(bag, slot) return bag == 0 and _G.BAGS[slot] or nil end,
	UseContainerItem = function(bag, slot) print("attached bag " .. bag .. " slot " .. slot) end,
}
_G.BAGS = {}

local WORN = { [1] = Link(100), [11] = Link(110), [16] = Link(120) }
function _G.UnitAttackSpeed() return 2.5, nil end   -- the Old Mace's
function _G.UnitRangedDamage() return 0 end
function _G.GetInventoryItemLink(_, slot) return WORN[slot] end
function _G.GetInventoryItemID(_, slot) return WORN[slot] and IDOf(WORN[slot]) end

-- Pawn.
_G.PawnCommon = { Scales = {
	["\"Classic\":SHAMAN2"] = { LocalizedName = "Shaman: Enhancement", ClassID = 7, SpecID = 2, Provider = "Classic", ProviderActive = true,
		Values = { Agility = 1, Strength = 1, Intellect = 0.2, Stamina = 0.5 }, PerCharacterOptions = { ["Oxxy Mendhand"] = { Visible = true } } },
}, ShowUpgradesOnTooltips = true, ShowValuesForUpgradesOnly = false }
-- A character 1.1.x swapped for AA leveling scales: its Elemental scale is still hidden.
_G.PawnCommon.Scales["\"Classic\":SHAMAN1"] = { LocalizedName = "Shaman: Elemental", ClassID = 7, SpecID = 1, Provider = "Classic",
	ProviderActive = true, Values = { Intellect = 1 }, PerCharacterOptions = { ["Oxxy Mendhand"] = { Visible = false } } }
_G.AuctionArmory_PawnDB = { levelingScales = true, swapped = {
	["Oxxy Mendhand"] = { hid = { "\"Classic\":SHAMAN1" }, showed = { "\"AuctionArmory\":SHAMAN_enh" } } } }
_G.PawnPlayerFullName = "Oxxy Mendhand"
function _G.PawnSetScaleVisible(name, on) PawnCommon.Scales[name].PerCharacterOptions[PawnPlayerFullName].Visible = on end
function _G.PawnIsReady() return true end
function _G.PawnGetAllScalesEx() return { { Name = "\"Classic\":SHAMAN2", IsVisible = true } } end
function _G.PawnGetItemData(link) return { link = link, id = IDOf(link) } end
function _G.PawnGetSingleValueFromItem(item) local s = ITEMS[item.id][7] return s, s end
function _G.PawnCanItemHaveStats(link) return ITEMS[IDOf(link)][2] ~= nil end
function _G.PawnGetItemValue(stats, _, _, scale)
	local v, total = PawnCommon.Scales[scale].Values, 0
	for k, n in pairs(stats) do total = total + (v[k] or 0) * n end
	return total
end
_G.PawnResetTooltips = noop

-- The auction house.
local AHF = CreateFrame("Frame", "AuctionHouseFrame")
AHF.Tabs = { CreateFrame("Button") }
AHF.SetDisplayMode = noop
AHF.SetTitle = noop
local browse, searches = {}, {}
local function Key(id) return { itemID = id, itemLevel = 30, itemSuffix = id == 6548 and 14300 or 0, battlePetSpeciesID = 0 } end
local OWN_ITEM = 111   -- one of the Nice Ring auctions is ours
local AUCTIONS = {   -- id -> { buyouts }
	[101] = { 2000, 2500 }, [102] = { 9000 }, [103] = { 100 }, [111] = { 1500 }, [112] = { 30000 },
	[121] = { 4000 }, [122] = { 3000 }, [130] = { 100 }, [110] = { 10 },
	[311] = { 150 }, [320] = { 700 }, [6548] = { 2600 },
}
for i = 1, 300 do AUCTIONS[1000 + i] = { 500 + i } end
local nextAuction = 1
local auctionRows = {}
for id, list in pairs(AUCTIONS) do
	auctionRows[id] = {}
	for _, b in ipairs(list) do
		auctionRows[id][#auctionRows[id] + 1] = { auctionID = nextAuction, buyoutAmount = b, itemLink = Link(id), quantity = 1 }
		nextAuction = nextAuction + 1
	end
end
local lastSearch
local allRows, shown = {}, 0
local gearRows = {}   -- the last gear browse's rows (a materials browse comes after it)
local PAGE = 50
local sampleAsked = {}
_G.SHUFFLE = false
_G.C_AuctionHouse = {
	IsThrottledMessageSystemReady = function() return true end,
	SendBrowseQuery = function(q)
		allRows, browse = {}, {}
		local consumables = q.itemClassFilters[1].classID == 0
		local function Asked(it)
			for _, f in ipairs(q.itemClassFilters) do
				if f.classID == it[3] and (f.subClassID == nil or f.subClassID == it[4]) then return true end
			end
			return false
		end
		for id, it in pairs(ITEMS) do
			if (it[3] == 0) == consumables and (consumables or AUCTIONS[id]) and Asked(it)
				and (not q.minLevel or q.minLevel == 0 or it[5] >= q.minLevel) then
				local min = consumables and 150 or math.huge
				for _, r in ipairs(auctionRows[id] or {}) do min = math.min(min, r.buyoutAmount) end
				allRows[#allRows + 1] = { itemKey = Key(id), minPrice = min, totalQuantity = 5, level = it[5],
					containsOwnerItem = id == OWN_ITEM }
			end
		end
		local byLevel = q.sorts[1].sortOrder == Enum.AuctionHouseSortOrder.Level
		table.sort(allRows, function(a, b)
			if byLevel and a.level ~= b.level then return a.level < b.level end
			if a.minPrice ~= b.minPrice then return a.minPrice < b.minPrice end
			return a.itemKey.itemID < b.itemKey.itemID
		end)
		if _G.SHUFFLE then
			local seed = 12345
			for i = #allRows, 2, -1 do
				seed = (seed * 1103515245 + 12345) % 2147483648
				local j = seed % i + 1
				allRows[i], allRows[j] = allRows[j], allRows[i]
			end
		end
		if q.itemClassFilters[1].classID == 2 or q.itemClassFilters[1].classID == 4 then gearRows = allRows end
		shown = math.min(PAGE, #allRows)
		for i = 1, shown do browse[i] = allRows[i] end
		C_Timer.After(0.1, function() Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
	end,
	GetBrowseResults = function() return browse end,
	HasFullBrowseResults = function() return shown >= #allRows end,
	RequestMoreBrowseResults = function()
		local added = {}
		for i = shown + 1, math.min(shown + PAGE, #allRows) do
			browse[#browse + 1] = allRows[i]
			added[#added + 1] = allRows[i]
		end
		shown = shown + #added
		C_Timer.After(0.1, function() Fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", added) end)
	end,
	GetItemKeyRequiredLevel = function(key) return ITEMS[key.itemID][5] end,
	GetItemKeySampleLink = function(key)
		sampleAsked[key.itemID] = (sampleAsked[key.itemID] or 0) + 1
		if key.itemSuffix ~= 0 then return nil end   -- as in the game
		return Link(key.itemID)
	end,
	GetItemKeyInfo = noop,
	SendSearchQuery = function(key)
		lastSearch = key
		searches[#searches + 1] = key.itemID
		C_Timer.After(0.1, function()
			if ITEMS[key.itemID][8] then Fire("COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID)
			else Fire("ITEM_SEARCH_RESULTS_UPDATED", key) end
		end)
	end,
	GetNumItemSearchResults = function(key) return #(auctionRows[key.itemID] or {}) end,
	GetItemSearchResultInfo = function(key, i) return auctionRows[key.itemID][i] end,
	HasFullItemSearchResults = function() return true end,
	RequestMoreItemSearchResults = noop,
	GetNumCommoditySearchResults = function() return 2 end,
	GetCommoditySearchResultInfo = function(_, i) return { unitPrice = 100 * i, quantity = 3 } end,
	StartCommoditiesPurchase = function(_, n)
		_G.QUOTES = (_G.QUOTES or 0) + 1
		C_Timer.After(0.1, function()
			if n > 6 then Fire("COMMODITY_PRICE_UNAVAILABLE")   -- 2 sellers of 3 each
			else Fire("COMMODITY_PRICE_UPDATED", 120, 120 * n) end
		end)
	end,
	ConfirmCommoditiesPurchase = function() C_Timer.After(0.1, function() Fire("COMMODITY_PURCHASE_SUCCEEDED") end) end,
	CancelCommoditiesPurchase = noop,
	PlaceBid = function(auctionID, amount)
		money = money - amount
		for id, rows in pairs(auctionRows) do
			for i = #rows, 1, -1 do
				if rows[i].auctionID == auctionID then table.remove(rows, i); _G.BAGS[1] = Link(id) end
			end
		end
		C_Timer.After(0.1, function() Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", auctionID) end)
	end,
}

---------------------------------------------------------------------------------------------
-- Load the TOC
---------------------------------------------------------------------------------------------

-- Loads an addon's files in TOC order, each with the addon's own namespace. `instead`
-- replaces a file by a function of the namespace (made-up data).
local function LoadTOC(addon, instead, folder)
	folder = folder or addon
	local ns = {}
	for line in io.lines(folder .. "/" .. addon .. ".toc") do
		if not line:match("^##") and line:match("%.lua%s*$") then
			local path = line:gsub("\\", "/"):gsub("%s+$", "")
			if instead and instead[path] then
				instead[path](ns)
			else
				local chunk = assert(loadfile(folder .. "/" .. path))
				chunk(addon, ns)
			end
		end
	end
	return ns
end

-- AuctionArmory_Professions with made-up data: Silk Hood (known; 2 Bolt of Silk Cloth, made
-- from 4 Silk Cloth each, and 3 Fine Thread from a vendor), Moon Robe (a BoP recipe not
-- known), Star Belt (a BoE recipe on the auction house; 1 bolt).
local CRAFT_DATA = {
	P = { [197] = "Tailoring" },
	G = { [300] = true, [301] = true, [302] = true },
	W = {
		[300] = { { s = 5001, p = 197, r = { 310, 2, 2321, 3 } } },
		[301] = { { s = 5003, p = 197, i = 330, k = 1, b = 1, r = { 310, 3 } } },
		[302] = { { s = 5004, p = 197, i = 320, k = 50, r = { 310, 1 } } },
		[310] = { { s = 5002, p = 197, r = { 311, 4 } } },
	},
	V = { [2321] = 100 },
}

-- The scorer addons are installed but load only on demand, when AuctionArmory asks.
-- AuctionArmory_GearJudge can't load: Sharpie's Gear Judge isn't installed. With no scorer
-- chosen, Pawn's is picked although "Gear Judge" comes first by name.
local ADDONS = { "AuctionArmory", "AuctionArmory_GearJudge", "AuctionArmory_Pawn", "AuctionArmory_Professions" }
local META = { AuctionArmory_Pawn = { ["X-AuctionArmory-Scorer"] = "Pawn" },
	AuctionArmory_GearJudge = { ["X-AuctionArmory-Scorer"] = "Gear Judge" } }
local LOADABLE = { AuctionArmory_GearJudge = false }
local demanded = {}
_G.C_AddOns = {
	GetNumAddOns = function() return #ADDONS end,
	-- As the game answers: every load-on-demand addon is "not loadable", the reason saying why.
	GetAddOnInfo = function(i)
		return ADDONS[i], ADDONS[i], "", false, LOADABLE[ADDONS[i]] == false and "DEP_MISSING" or "DEMAND_LOADED"
	end,
	GetAddOnMetadata = function(name, field) return META[name] and META[name][field] end,
	LoadAddOn = function(name)
		demanded[#demanded + 1] = name
		LoadTOC(name)
		return true
	end,
}

local ns = LoadTOC("AuctionArmory")
-- It depends on AuctionArmory and loads right after it.
local pns = LoadTOC("AuctionArmory_Professions", { ["CraftData.lua"] = function(n) n.Data = CRAFT_DATA end })
-- A companion addon kept outside this repository can try itself in this stand-in game:
--   AUCTIONARMORY_SMOKE=path/to/its-smoke.lua lua5.1 tools/smoke.lua
-- That file returns { Load = function(env), Check = function(env) }: Load runs here, once the
-- addons above are loaded and before they start; Check near the end, with the auction house
-- still open. env holds the stand-in's pieces (LoadTOC takes the addon's folder third).
local companion = os.getenv("AUCTIONARMORY_SMOKE")
companion = companion and assert(loadfile(companion))()
local env = { ns = ns, LoadTOC = LoadTOC, Fire = Fire, Run = Run, frames = frames, ITEMS = ITEMS,
	auctionRows = auctionRows, Link = Link, Key = Key, IDOf = IDOf }
if companion and companion.Load then companion.Load(env) end

local function Check(cond, what)
	if cond then print("ok   " .. what) else print("FAIL " .. what); errors[#errors + 1] = what end
end
env.Check = Check

-- Saved data from version 2: gear bought for an alt and the "lists are for" choice go.
_G.AuctionArmoryDB = { version = 2, cards = {}, target = "Oxxy Lightgiver", bought = {
	{ link = "x", itemID = 1, to = "Oxxy Lightgiver", by = "Oxxy Lightgiver", at = 0 },
	{ link = "y", itemID = 2, to = "Oxxy Lightgiver", by = "Oxxy Mendhand", at = 0, sent = 1 },
} }
Fire("ADDON_LOADED", "AuctionArmory")
Check(#ns.db.bought == 1 and ns.db.bought[1].itemID == 1 and ns.db.bought[1].by == nil and ns.db.target == nil
	and ns.db.version == 3, "saved data v3: gear bought for another character dropped")
table.remove(ns.db.bought, 1)
Fire("ADDON_LOADED", "AuctionArmory_Professions")
Fire("PLAYER_LOGIN")
Run(2)
Check(#demanded == 1 and demanded[1] == "AuctionArmory_Pawn", "scorer loaded on demand at login (the one that can load)")
Check(ns.Scorer.Ready(), "scorer ready")
Check(ns.Scorer.Label() == "Pawn", "scorer is Pawn")
Check(ns.GainText(12) == "+12" and ns.GainText(-3) == "-3" and ns.GainText(-3, -10) == "-10%", "gain text signs a loss")
do
	local marks = {}
	for _, sc in ipairs(ns.Scorer.Installed()) do marks[sc.addon] = sc.loadable end
	Check(marks.AuctionArmory_Pawn == true and marks.AuctionArmory_GearJudge == false,
		"scorers: one that loads on demand can load; one missing what it scores with can't")
end
Check(PawnCommon.Scales["\"Classic\":SHAMAN1"].PerCharacterOptions["Oxxy Mendhand"].Visible == true,
	"1.1.x's AA leveling scales undone: the hidden scale shown again")
Check(AuctionArmory_PawnDB == nil, "1.1.x's AA leveling scales undone: the record forgotten")
Check(ns.Roster.Me() and ns.Roster.Me().level == 30, "card written")

-- The auction house opens and the Upgrades tab is shown: it scans.
Fire("AUCTION_HOUSE_SHOW")
local up = _G.AuctionArmoryUpgradesFrame
Check(up ~= nil, "Upgrades tab made")
LibStub("LibAHTab-1-0"):SetSelected("AuctionArmoryUpgrades")
Run(5)
Check(ns.Scan.Phase() == "done", "scan done (" .. tostring(ns.Scan.Phase()) .. ")")
local offers = ns.Scan.Offers() or {}
local names = {}
for _, o in ipairs(offers) do names[o.name] = o end
Check(names["Fine Cap"] and names["Grand Cap"] and names["Nice Ring"] and names["Good Mace"], "candidates found")
Check(not names["Plate Cap"] and not names["High Helm"], "unwearable gear left out")
Check(names["Monkey Cuffs"] and _G.VARIANT_BUILT, "a variant with no sample link scored from its built link")
Check((ns.Scan.Stats().pending or 0) == 0, "nothing left waiting", ns.Scan.Stats().pending)
Check(names["Big Axe"] and names["Big Axe"].usable == "untrained", "untrained weapon kept aside")
Check(not names["Fine Cap"].priceKnown and names["Fine Cap"].buyout == 2000, "browse price used, no search")
local searched = {}
for _, id in ipairs(searches) do searched[id] = true end
Check(searched[OWN_ITEM] and not searched[101], "only the row with our own auction was looked up")
local st = ns.Scan.Stats()
Check(st.early == true and st.browsed < #gearRows, ("browse stopped early (%d of %d rows)"):format(st.browsed or 0, #gearRows))
Check(not sampleAsked[130], "above-level row dropped before its sample link")
local platesSent = false
for _, r in ipairs(gearRows) do if r.itemKey.itemID == 103 then platesSent = true end end
Check(not platesSent, "plate not asked for")

-- The list shows rows; only what it shows was looked up.
local lines = 0
for _, f in ipairs(frames) do
	if rawget(f, "lines") and rawget(f, "rowHeight") == 20 and #f.lines > lines then lines = #f.lines end
end
Check(lines >= 6, "list has rows (" .. lines .. ")")
local searchedAxe = false
for _, id in ipairs(searches) do if id == 122 then searchedAxe = true end end
Check(not searchedAxe, "untrained axe not looked up (" .. table.concat(searches, ",") .. ")")
-- A row tooltip for the played character leaves Pawn's options as they were.
for _, f in ipairs(frames) do
	if rawget(f, "line") and f.line.row and f.scripts.OnEnter then f.scripts.OnEnter(f) break end
end
Check(PawnCommon.ShowUpgradesOnTooltips == true and PawnCommon.ShowValuesForUpgradesOnly == false, "Pawn options untouched")

-- The worn item beside a row's tooltip; when the game compares already (shift, or its option to
-- always compare), it shows every worn item of the slot (both rings) and its layout stands.
local wornRow
for _, f in ipairs(frames) do
	if rawget(f, "lines") and rawget(f, "rowHeight") == 20 then
		for _, line in ipairs(f.lines) do
			if line.row and line.row.slot and WORN[line.row.slot] then wornRow = { line = line } break end
		end
	end
	if wornRow then break end
end
for _, f in ipairs(frames) do
	if wornRow and rawget(f, "cells") and f.scripts.OnEnter and f.scripts.OnLeave then
		f.line, wornRow = wornRow.line, f
		break
	end
end
wornRow = wornRow and rawget(wornRow, "scripts") and wornRow or nil
Check(wornRow, "a row replacing a worn item")
if wornRow then
	local shown1
	ShoppingTooltip1.SetHyperlink = function(self, link) self.link = link end
	wornRow.scripts.OnLeave(wornRow)
	Check(not ShoppingTooltip1:IsShown() and not ShoppingTooltip2:IsShown(), "row tooltip: leaving hides both worn-item tooltips")
	wornRow.scripts.OnEnter(wornRow)
	shown1 = ShoppingTooltip1:IsShown() and ShoppingTooltip1.link
	Check(shown1 == WORN[wornRow.line.row.slot], "row tooltip: the worn item it replaces beside it")
	wornRow.scripts.OnLeave(wornRow)

	-- The game's comparison of two rings: ShoppingTooltip2 beside the item, ShoppingTooltip1 beyond.
	GameTooltip.Show = function(self)
		Frame.Show(self)
		ShoppingTooltip1.link = "game: ring 1"
		ShoppingTooltip1:Show()
		ShoppingTooltip2:Show()
		ShoppingTooltip1:ClearAllPoints()
		ShoppingTooltip1:SetPoint("TOPLEFT", ShoppingTooltip2, "TOPRIGHT")
		ShoppingTooltip1.anchor = "beside ShoppingTooltip2"
	end
	local SetPoint = ShoppingTooltip1.SetPoint
	ShoppingTooltip1.SetPoint = function(self, point, rel, ...)
		if rel == GameTooltip then self.anchor = "beside GameTooltip" end
		return SetPoint(self, point, rel, ...)
	end
	wornRow.scripts.OnEnter(wornRow)
	Check(ShoppingTooltip1.link == "game: ring 1" and ShoppingTooltip1.anchor == "beside ShoppingTooltip2",
		"row tooltip: the game's comparison of both rings left as it laid it out")
	wornRow.scripts.OnLeave(wornRow)
	GameTooltip.Show, ShoppingTooltip1.SetHyperlink, ShoppingTooltip1.SetPoint = nil, nil, nil
end

-- Crafts: the materials were priced after the gear browse.
Check(AuctionArmory_ProfessionsDB.chars["Oxxy Mendhand"].ranks[197] == 100, "tailoring 100 written down")
Check(not ns.Crafts.Running() and ns.Crafts.Status() == nil, "materials priced")
local hood, belt
for _, o in ipairs(ns.Scan.Offers() or {}) do
	if o.id == "craft:300" then hood = o end
	if o.id == "craft:302" then belt = o end
end
Check(hood and hood.buyout == 2 * 4 * 150 + 3 * 100, "Silk Hood offered at its materials: " .. tostring(hood and hood.buyout))
Check(hood and hood.craft.make[1] and hood.craft.make[1].itemID == 310, "bolts are made from silk first")
Check(belt and belt.buyout == 700 + 4 * 150 and belt.craft.recipe.itemID == 320, "Star Belt with its recipe from the auction house")
Check((ns.Crafts.LeftOut().recipe or 0) == 1, "Moon Robe counted: recipe not learned")
-- The stand-in list shows one row at a time: scroll to the first craft.
local craftRow
for _, f in ipairs(frames) do
	if rawget(f, "lines") and rawget(f, "rowHeight") == 20 and f.Refresh then
		for i, line in ipairs(f.lines) do
			if line.row and line.row.offer.craft then
				f.offset = i - 1
				f:Refresh()
				craftRow = f.rows[1]
				break
			end
		end
	end
end
Check(craftRow and craftRow.buy.label.text == "Craft", "a craft row has a Craft button")
if craftRow then
	craftRow.scripts.OnEnter(craftRow)
	craftRow.buy:Click()
end
local silkLine
for _, f in ipairs(frames) do
	if rawget(f, "part") and f.part.itemID == 311 and f:IsShown() then silkLine = f end
end
Check(silkLine and silkLine.part.count == 8, "materials box: 8 silk cloth")
local knownLine
for _, f in ipairs(frames) do
	if rawget(f, "part") and f.part.kind == "known" and f:IsShown() then knownLine = f end
end
Check(hood.craft.known and knownLine, "materials box: the known recipe is said")


ns.db.upgrades.topOn, ns.db.upgrades.topN = true, 1
ns.Send("FILTERS_CHANGED")
Run(1)
ns.db.upgrades.topOn = false
ns.Send("FILTERS_CHANGED")
Run(1)

-- Buy the Fine Cap.
local cap = names["Fine Cap"]
ns.BuyBox.Gear({ offer = cap, gain = 5, pct = 50 })
Run(1)
local box
for _, f in ipairs(frames) do if f.ok and f.cancel and f.qty then box = f end end
Check(box and box.ok.enabled, "buy box ready")
box.ok:Click()
Run(2)
Check(#ns.db.bought == 1, "purchase written down as bought")
Check(cap.buyout == 2500, "price looked up again after buying (" .. tostring(cap.buyout) .. ")")

-- Bought gear counts as worn where it is an upgrade; one bought from the simulated set, in its
-- slot even if it isn't (the Worn Cap, below the Fine Cap just bought).
do
	local card = ns.Roster.Me()
	local scale = ns.Scorer.ScaleFor(card)
	local function Head()
		local snap = ns.Gear.Snapshot(card, scale)
		return snap and snap.slots[1] and snap.slots[1].itemID
	end
	Check(Head() == 101, "bought upgrade counts as worn")
	local entry = { link = Link(100), itemID = 100, to = ns.Roster.MyKey(), at = 0 }
	table.insert(ns.db.bought, entry)
	ns.Send("BOUGHT_CHANGED")
	Check(Head() == 101, "a bought item that isn't an upgrade doesn't count as worn")
	entry.slot = 1
	ns.Send("BOUGHT_CHANGED")
	Check(Head() == 100, "one bought from the simulated set counts as worn in its slot")
	table.remove(ns.db.bought)
	ns.Send("BOUGHT_CHANGED")
end

-- The best set.
ns.db.budget.on, ns.db.budget.buyout = true, 6000
ns.Send("BUDGET_CHANGED")
Run(2)
local set = ns.BudgetStrip.LastSet()
Check(set and set.b <= 6000 and #set.items > 0, "best set chosen (" .. (set and #set.items or 0) .. " items, " .. (set and set.b or 0) .. "c)")

-- The simulated best set, with a scorer that can value a whole outfit and has no totals that
-- don't add up: here Pawn's points added up, so it must come to the same gain as the ladder's
-- set.
do
	local S = ns.Scorer
	local has, gearValue, totals, totalsValue = S.Has, S.GearValue, S.Totals, S.TotalsValue
	S.Has = function(name) return name == "GearValue" or name == "Totals" or name == "TotalsValue" or has(name) end
	ns.Scorer.GearValue = function(links, scale)
		local total = 0
		for _, link in pairs(links) do total = total + (ns.Scorer.ItemValue(link, scale) or 0) end
		return total
	end
	S.Totals = function() return {} end
	S.TotalsValue = function() return 0 end
	ns.db.budget.simulate = true
	ns.Send("BUDGET_CHANGED")
	Run(2)
	local sim = ns.BudgetStrip.LastSet()
	Check(sim and set and sim ~= set and math.abs(sim.g - set.g) < 1e-6 and sim.b <= 6000,
		"simulated best set (" .. tostring(sim and sim.g) .. " points, added up " .. tostring(set and set.g) .. ")")
	S.Has, S.GearValue, S.Totals, S.TotalsValue = has, gearValue, totals, totalsValue
	ns.db.budget.simulate = false
	ns.Send("BUDGET_CHANGED")
	Run(2)
end

-- The row tooltip, with the worn item beside it.
for _, f in ipairs(frames) do
	if rawget(f, "line") and f.line.row and f.scripts.OnEnter then f.scripts.OnEnter(f) break end
end

-- The scale field: only the scales Pawn shows. With none chosen, the first shown (by name) for
-- the character's talent tree; a chosen scale is kept while Pawn shows it.
local ENH, FOREVER, RESTO = "\"Classic\":SHAMAN2", "\"PawnForever\":SHAMAN2", "\"Classic\":SHAMAN3"
PawnCommon.Scales[FOREVER] = { LocalizedName = "Enhancement Forever", ClassID = 7, SpecID = 2, Provider = "PawnForever",
	ProviderActive = true, Values = PawnCommon.Scales[ENH].Values }
PawnCommon.Scales[RESTO] = { LocalizedName = "Shaman: Restoration", ClassID = 7, SpecID = 3, Provider = "Classic",
	ProviderActive = true, Values = { Intellect = 1 } }
local shown = { [ENH] = true, [FOREVER] = true }
local allScales = _G.PawnGetAllScalesEx
_G.PawnGetAllScalesEx = function()
	local out = {}
	for name in pairs(PawnCommon.Scales) do out[#out + 1] = { Name = name, IsVisible = shown[name] or false } end
	return out
end
local me = ns.Roster.Me()
local tree, chosen = me.tree, me.scale
Check(#ns.Scorer.ScalesFor(me) == 2, "scale field: only the scales Pawn shows")
me.tree, me.scale = 2, nil
Check(ns.Scorer.ScaleFor(me) == FOREVER, "default: the first shown scale for the tree (" .. tostring(ns.Scorer.ScaleFor(me)) .. ")")
me.scale = ENH
Check(ns.Scorer.ScaleFor(me) == ENH, "the chosen scale is kept")
me.scale = RESTO
Check(ns.Scorer.ScaleFor(me) == FOREVER, "a chosen scale Pawn doesn't show is passed over")
PawnCommon.Scales[FOREVER], PawnCommon.Scales[RESTO] = nil, nil
_G.PawnGetAllScalesEx = allScales
me.tree, me.scale = tree, chosen

-- A lower level floor than the scan's: gear below level 25 was never asked for, so a new scan.
ns.db.upgrades.levels = 10
ns.Send("FILTERS_CHANGED")
Run(3)
Check(ns.Scan.Stats().rescore == nil, "a lower level floor gets a new scan")
Check(ns.Scan.Stats().floor == 20, "new scan asks from level 20")
ns.db.upgrades.levels = 5
ns.Send("FILTERS_CHANGED")
Run(3)
-- A level up past what the scan read: a new scan.
_G.UnitLevel = function() return 45 end
Fire("PLAYER_LEVEL_UP")
Run(3)
Check(ns.Roster.Me().level == 45 and ns.Scan.Stats().rescore == nil and ns.Scan.Stats().floor == 40, "a level up gets a new scan")
_G.UnitLevel = function() return 30 end
Fire("PLAYER_LEVEL_UP")
Run(6)

-- An order that can't be trusted: the browse reads to the end.
_G.SHUFFLE = true
ns.Scan.Start(ns.Roster.Me(), "\"Classic\":SHAMAN2")
Run(8)
local st2 = ns.Scan.Stats()
Check(st2.early == false and st2.browsed == #gearRows, ("shuffled order read in full (%d of %d)"):format(st2.browsed or 0, #gearRows))
_G.SHUFFLE = false

-- Consumables.
LibStub("LibAHTab-1-0"):SetSelected("AuctionArmoryConsumables")
Run(5)
local rows = ns.ConsumableScan.Rows() or {}
Check(#rows == 3, "consumables read (" .. #rows .. ")")
-- The Effect column: what the buff gives, from the data, with how long it lasts; else the
-- use text, cut down.
local Effect = ns.ConsumablesTab.EffectText
local D = {
	[1] = { d = 900, f = true, h = 244, s = { ITEM_MOD_INTELLECT_SHORT = 3 } },
	[2] = { d = 1800, s = { CRIT_ANY = 2, ITEM_MOD_AGILITY_SHORT = 25 } },
	[3] = { s = { ITEM_MOD_STAMINA_SHORT = 1, RESISTANCE0_NAME = 8 } },
	[4] = { d = 900, f = true, s = { ITEM_MOD_ATTACK_POWER_SHORT = 6, ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 6 } },
	[5] = { d = 300, s = { ITEM_MOD_INTELLECT_SHORT = 4, ITEM_MOD_STAMINA_SHORT = -5 } },
	[6] = { d = 7200, s = { SOMETHING_NEW = 3 } },
	[7] = { d = 3600, s = { ITEM_MOD_HEALTH_REGEN_SHORT = 2 } },
	[8] = { s = { ITEM_MOD_HIT_RATING_SHORT = -25 } },
}
local CRAB = "Use: Restores 294 health over 21 sec.  Must remain seated while eating. If you spend at least 10 sec eating, you will become well fed and gain 3 Intellect for 15 min. Additionally, experience gained from kills is increased by 5%. (1 Sec Cooldown)"
local function E(id, sub, text) return Effect({ itemID = id, subClassID = sub, useText = text }, D) end
Check(E(1, 5, CRAB) == "+3 Intellect for 15 min", "food: the buff and how long (" .. E(1, 5, CRAB) .. ")")
Check(E(2, 2, "x") == "+25 Agility, +2% Crit for 30 min", "elixir: stats in order, a chance in percent")
Check(E(3, 6, "x") == "+1 Stamina, +8 Armor", "armor kit: permanent, no duration")
Check(E(4, 5, "x") == "+6 Attack Power for 15 min", "attack power that counts for ranged too, said once")
Check(E(5, 5, "x") == "-5 Stamina, +4 Intellect for 5 min", "a stat it lowers")
Check(E(7, 2, "x") == "+2 Health per 5 sec for 1 hour", "regeneration")
Check(E(6, 3, "Use: Increases something for 2 hours.") == "Increases something for 2 hours.", "a stat with no words: the text")
Check(E(8, 8, "Use: Throw them at your enemies' feet.") == "Throw them at your enemies' feet.", "Other: the text")
Check(E(99, 5, CRAB) == "3 Intellect for 15 min", "food the data doesn't know: the buff from the text")
Check(E(99, 5, "Use: Restores 61 health over 18 sec.  Must remain seated while eating.") == "Restores 61 health over 18 sec.",
	"food with no buff: what it restores")
Check(E(99, 8, "Use: Increases armor by 50 for 1 hour. (1 Sec Cooldown)") == "Increases armor by 50 for 1 hour.", "cooldown dropped")
Check(ns.ConsumablesTab.DurationText(30) == "30 sec" and ns.ConsumablesTab.DurationText(3600) == "1 hour"
	and ns.ConsumablesTab.DurationText(90) == "90 sec", "durations")
ns.db.consumables.all = true
ns.Send("FILTERS_CHANGED")
Run(1)
local elixir
for _, r in ipairs(rows) do if r.itemID == 200 then elixir = r end end
-- Buy the silk for the hood on its line: Buy asks the price of the 8 the craft needs. Only 6
-- are for sale, so the line says so, and the next Buy asks for those 6. Confirm pays.
if silkLine then
	silkLine.buy:Click()
	Run(1)
	Check(not silkLine.part.quote and silkLine.part.cap == 6, "silk: only 6 of the 8 for sale")
	Check(silkLine.from.text and silkLine.from.text:find("only 6") ~= nil, "silk line says only 6 (" .. tostring(silkLine.from.text) .. ")")
	Check(silkLine.buy.label.text == "Buy", "no price to confirm yet")
	silkLine.buy:Click()   -- quote 6
	Run(1)
	Check(silkLine.part.quote and silkLine.part.quote.n == 6 and silkLine.part.quote.total == 720, "silk: price for 6")
	Check(silkLine.buy.label.text == "Confirm", "the line's button confirms")
	silkLine.buy:Click()   -- confirm
	Run(1)
	Check(silkLine.part.quantity == 2 and not silkLine.part.quote, "2 silk still to buy")
	Check(silkLine.buy.label.text == "Buy", "the line's button buys again")
	Check(not ns.BuyBox.Shown(), "no confirmation box for a craft's materials")
	-- A price asked for and not confirmed is dropped when the box closes; the queue goes on.
	local quotes = _G.QUOTES
	silkLine.buy:Click()
	Run(1)
	Check(_G.QUOTES == quotes + 1 and silkLine.part.quote and silkLine.part.quote.n == 2, "silk: price for the last 2")
	ns.CraftBox.Close()
	Check(not ns.Buy.Busy(), "closing the box drops the price")
end

-- The belt's recipe doesn't stack: Buy finds the cheapest auction, Confirm buys it.
if belt then
	ns.CraftBox.Open({ offer = belt, gain = 1, pct = 0.1 })
	local recipeLine
	for _, f in ipairs(frames) do
		if rawget(f, "part") and f.part.kind == "recipe" and f:IsShown() then recipeLine = f end
	end
	Check(recipeLine and recipeLine.buy:IsShown(), "materials box: the recipe has a Buy button")
	if recipeLine then
		local slot1 = _G.BAGS[1]   -- the bought cap stays in the bags
		recipeLine.buy:Click()
		Run(1)
		Check(recipeLine.part.quote and recipeLine.part.quote.total == 700, "recipe: cheapest auction found ("
			.. tostring(recipeLine.part.quote and recipeLine.part.quote.total) .. ")")
		recipeLine.buy:Click()
		Run(1)
		Check(recipeLine.part.quantity == 0 and recipeLine.from.text:find("bought") ~= nil, "recipe bought")
		_G.BAGS[1] = slot1
	end
	ns.CraftBox.Close()
end

-- A merchant sells the belt's recipe for less: the belt gets cheaper.
_G.GetMerchantNumItems = function() return 1 end
_G.GetMerchantItemID = function() return 320 end
_G.GetMerchantItemInfo = function() return "Pattern: Star Belt", 0, 500, 1, 1, true, true, false end
Fire("MERCHANT_SHOW")
Run(1)
local belt2
for _, o in ipairs(ns.Scan.Offers() or {}) do if o.id == "craft:302" then belt2 = o end end
Check(belt2 and belt2.buyout == 500 + 4 * 150, "recipe bought from the merchant seen: " .. tostring(belt2 and belt2.buyout))

if elixir then
	ns.BuyBox.Consumable(elixir)
	Run(1)
	box.ok:Click()   -- quote
	Run(1)
	box.ok:Click()   -- confirm
	Run(1)
	Check(elixir.quantity == 4, "consumable bought")
	-- Weapon damage: as damage per second on the worn mace (a one-handed mace, subclass 4, 2.5
	-- speed), in its slot; a scope fits no worn weapon.
	local slotAsked
	local function Value(stats, slot) slotAsked = slot return stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT * 10 end
	Check(ns.ConsumablesTab.WeaponDamageValue(5, 2 ^ 4, Value) == 20 and slotAsked == 16, "a weightstone on the worn mace: 2 DPS")
	Check(ns.ConsumablesTab.WeaponDamageValue(5, 2 ^ 2 + 2 ^ 3 + 2 ^ 18, Value) == 0, "a scope without a gun or bow: nothing")
end

if companion and companion.Check then
	print("-- " .. os.getenv("AUCTIONARMORY_SMOKE"))
	companion.Check(env)
end

-- AuctionArmory_GearJudge, against a stand-in Sharpie's Gear Judge. The real AuctionArmory has
-- Pawn's scorer already, so it registers with a stand-in AuctionArmory.
do
	local realAA = _G.AuctionArmory
	local got = { ready = 0, changed = 0 }
	_G.AuctionArmory = {
		RegisterScorer = function(s) got.scorer = s return true end,
		ScorerReady = function() got.ready = got.ready + 1 end,
		ScoresChanged = function() got.changed = got.changed + 1 end,
		ItemLoaded = function(link) return link ~= "item:loading" end,
	}
	local spec, changedFn, asked = "ENH_LEVELING", nil, 0
	local sgjReady = false
	_G.SharpiesGearJudgeAPI = {
		IsReady = function() return sgjReady end,
		GetSpec = function() return spec, "Enhancement: Leveling" end,
		ScoreItem = function(link)
			asked = asked + 1
			if link == "item:notcached" then return nil, "NOT_CACHED" end
			if link == "item:plate" then return nil, "NOT_USABLE" end
			return { itemScore = 42, upgradePct = 1.5 }
		end,
		RegisterCallback = function(event, fn) if event == "SCORES_CHANGED" then changedFn = fn end return true end,
	}
	-- Gear Judge's internals as StatsValue uses them: 14 crit rating is 1% crit.
	_G.MSC = {
		IsForever = true,
		RatingIndexMap = { ITEM_MOD_CRIT_RATING_SHORT = 7 },
		GetRatingPercent = function(_, stat, v) return v / 14 end,
		GetCurrentWeights = function() return { ITEM_MOD_STRENGTH_SHORT = 2, ITEM_MOD_CRIT_RATING_SHORT = 10, ITEM_MOD_STAMINA_SHORT = 1 }, spec end,
		GetItemScore = function(stats, w)
			local total = 0
			for k, v in pairs(stats) do
				if k == "ITEM_MOD_CRIT_RATING_SHORT" then v = v / 14 end
				total = total + v * (w[k] or 0)
			end
			return total
		end,
		-- A whole outfit: 10 points an item; 3 hit rating on each. item:8 and item:10 are set
		-- 501, whose two pieces give 3.5 Strength (7 points) and 2 hit rating.
		GetTotalCharacterScore = function(_, gear)
			local n, set = 0, 0
			for _, link in pairs(gear) do
				n = n + 1
				local id = tonumber(link:match("item:(%d+)"))
				if id == 8 or id == 10 then set = set + 1 end
			end
			local score, hit = n * 10, n * 3
			if set >= 2 then score, hit = score + 7, hit + 2 end
			return score, { ITEM_MOD_HIT_RATING_SHORT = hit }, nil, set > 0 and { [501] = set } or {}
		end,
		SetBonusScores = { [501] = { [2] = { stats = { ITEM_MOD_STRENGTH_SHORT = 3.5, ITEM_MOD_HIT_RATING_SHORT = 2 } } } },
		HitRatingOf = function(t) return t.ITEM_MOD_HIT_RATING_SHORT or 0 end,
		ExpertiseRatingOf = function() return 0 end,
		-- Past 6 hit rating, hit counts for nothing: -1 a point here.
		ForeverHitCapCorrection = function(_, old, new) return -(math.max(new, 6) - math.max(old, 6)) end,
		ForeverExpertiseCorrection = function() return 0 end,
		SafeGetItemStats = function() return { ITEM_MOD_STRENGTH_SHORT = 5 } end,
	}
	LoadTOC("AuctionArmory_GearJudge")
	local G = got.scorer
	Check(G and G.label == "Gear Judge", "Gear Judge: scorer registered")
	Run(1)
	Check(got.ready == 0 and not G.Ready() and #G.ScalesFor({}) == 0, "Gear Judge: not ready while Gear Judge loads")
	sgjReady = true
	Run(1)
	Check(got.ready == 1 and G.Ready(), "Gear Judge: ready once Gear Judge is")
	local scales = G.ScalesFor({})
	Check(#scales == 1 and scales[1] == spec and G.DefaultScale({}) == spec, "Gear Judge: its profile is the one scale")
	Check(G.ScaleLabel(spec) == "Enhancement: Leveling", "Gear Judge: the scale is labelled with the profile's name")
	Check(G.ItemValue("item:1", spec) == 42, "Gear Judge: an item's points are Gear Judge's score")
	G.ItemValue("item:1", spec)
	Check(asked == 1, "Gear Judge: an answer is kept")
	Check(G.ItemValue("item:loading", spec) == nil and G.ItemValue("item:notcached", spec) == nil, "Gear Judge: nil while loading")
	Check(G.ItemValue("item:plate", spec) == 0, "Gear Judge: 0 for what the class can't use")
	Check(G.ItemValue("item:1", "PAWN_SCALE") == nil, "Gear Judge: nothing for another scale")
	-- 10 Strength (20) and 1% crit (10); 50 health is 5 Stamina (5); mana without a mana bar: nothing
	local v = G.StatsValue({ ITEM_MOD_STRENGTH_SHORT = 10, CRIT_ANY = 1, ITEM_MOD_HEALTH_SHORT = 50, ITEM_MOD_MANA_SHORT = 150 }, spec, false)
	Check(v and math.abs(v - 35) < 1e-9, "Gear Judge: a set of stats valued: " .. tostring(v))
	local one = G.GearValue({ [1] = "item:1" }, spec)
	local three = G.GearValue({ [1] = "item:1", [2] = "item:2", [3] = "item:3" }, spec)
	Check(one and three and math.abs((three - one) - 17) < 1e-9, "Gear Judge: whole outfits, hit past the cap discounted: " .. tostring(one) .. ", " .. tostring(three))
	Check(G.GearValue({}, "PAWN_SCALE") == nil, "Gear Judge: no outfit value on another scale")
	local t8 = G.Totals("item:8", spec, 1)
	Check(t8 and t8.hit == 3 and t8["set:501"] == 1, "Gear Judge: an item's part of the totals")
	-- The whole less what its totals are worth adds up: 10 points an item, set bonus and hit
	-- past the cap (on the totals' side) and all.
	for _, outfit in ipairs({ { [1] = "item:1" }, { [1] = "item:8", [3] = "item:10", [5] = "item:1" } }) do
		local sum, n = {}, 0
		for slot, link in pairs(outfit) do
			n = n + 1
			for k, v in pairs(G.Totals(link, spec, slot)) do sum[k] = (sum[k] or 0) + v end
		end
		local rest = G.GearValue(outfit, spec) - G.TotalsValue(sum, spec)
		Check(math.abs(rest - n * 10) < 1e-9, ("Gear Judge: %d item(s) less their totals add up: %s"):format(n, tostring(rest)))
	end
	Check(G.Totals("item:loading", spec, 1) == nil and G.Totals("item:1", "PAWN_SCALE", 1) == nil
		and G.TotalsValue({}, "PAWN_SCALE") == nil, "Gear Judge: no totals while loading or on another scale")
	local before = asked
	changedFn()
	Check(got.changed == 0, "Gear Judge: a change waits a moment")
	Run(1)
	Check(got.changed == 1, "Gear Judge: AuctionArmory told of the change")
	G.ItemValue("item:1", spec)
	Check(asked == before + 1, "Gear Judge: kept answers forgotten on a change")
	spec = "ENH_RAID"
	Check(not G.ScaleExists("ENH_LEVELING") and G.ScaleExists("ENH_RAID"), "Gear Judge: a new profile is the new scale")
	_G.AuctionArmory, _G.SharpiesGearJudgeAPI, _G.MSC = realAA, nil, nil
end

-- Work over frames, kept to the target frame rate: the slice is what a frame at that rate
-- leaves once the game's own part (a frame's time less the work in it) is taken off.
do
	-- In the game GetTime() holds one value a frame while debugprofilestop() runs on.
	local getTime, frameAt = _G.GetTime, nil
	_G.GetTime = function() return frameAt end
	local function NextFrame() frameAt = clock end
	ns.db.targetFps = 50   -- 20 ms frames
	local function Slice() local stopAt, started = ns.WorkUntil() return stopAt - started, started end
	clock = clock + 10      -- long after any work: the game's part is not measured from that gap
	NextFrame()
	local first, s1 = Slice()
	clock = clock + 0.004   -- 4 ms of work
	ns.WorkDone(s1)
	clock = clock + 0.008   -- the next frame, 12 ms after its start: the game took 8 ms
	NextFrame()
	local second, s2 = Slice()
	Check(math.abs(second - 12) < 1e-6, "work slice: 20 ms frame less the game's 8 ms: " .. second)
	local more = Slice()
	Check(math.abs(more - 12) < 1e-6, "work slice: none spent yet this frame")
	clock = clock + 0.005
	ns.WorkDone(s2)
	Check(math.abs(Slice() - 7) < 1e-6, "work slice: less what was spent this frame")
	clock = clock + 0.025   -- a heavy frame: 30 ms after its start, 5 ms of it work
	NextFrame()
	Check(math.abs(Slice() - 2) < 1e-6, "work slice: at least 2 ms when the game alone is slower")
	Check(first > 0, "work slice on the first frame")
	ns.db.targetFps = 59
	_G.GetTime = getTime
end

-- Settings.
ns.Settings.Open()
do
	local page, sim
	for _, f in ipairs(frames) do
		if rawget(f, "name") == ns.TITLE and f.scripts.OnShow then page = f end
		if type(rawget(f, "tip")) == "string" and f.tip:find("^Finds the best outfit") then sim = f end
	end
	if page then page.scripts.OnShow(page) end
	-- Gear Judge's entry is in the list (its addon can't load here): its option under it, dimmed.
	Check(page and sim and sim:IsShown(), "settings: the simulation option under Gear Judge")
	-- The frame rate field shows the setting; emptied, it goes back to 59.
	Run(1)
	local fps
	for _, f in ipairs(frames) do
		if rawget(f, "SetNumber") and f.parent == page then fps = f end
	end
	Check(fps and fps:GetText() == "59", "settings: the frame rate field shows 59: " .. tostring(fps and fps:GetText()))
	if fps then
		ns.db.targetFps = 30
		fps:SetText("")
		fps.scripts.OnEditFocusLost(fps)
		Check(ns.db.targetFps == 59 and fps:GetText() == "59", "settings: an emptied frame rate is 59 again")
	end
end
Fire("AUCTION_HOUSE_CLOSED")
Run(1)

print(("%d errors"):format(#errors))
for _, e in ipairs(errors) do print(e) end
os.exit(#errors == 0 and 0 or 1)
