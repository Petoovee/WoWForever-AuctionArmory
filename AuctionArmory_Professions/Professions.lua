-- AuctionArmory_Professions
-- Hands AuctionArmory the bind-on-pickup gear the character's professions can make, priced
-- by its materials (and its recipe, when it doesn't know it yet). AuctionArmory does the
-- rest: it prices the materials on the auction house, scores the gear with its scorer, and
-- lists what is an upgrade. What a crafter gives is listed at the top of AuctionArmory's
-- Crafts.lua.
--
-- Here: what each character knows (its professions and their rank, the recipes it has
-- learned), written down while it is played, so lists for an alt work too; and the vendor
-- prices of materials and recipes seen at merchants.

local ADDON, ns = ...
local API = AuctionArmory
local Cost = ns.Cost
local D = ns.Data

local P = { label = "Professions" }

local db              -- AuctionArmory_ProfessionsDB
local SPELLS = {}     -- every recipe spell in the data (and the abilities recipes ask for) -> line
local USEFUL          -- items a vendor may sell that the costing uses
local NAME_TO_LINE = {}
for line, name in pairs(D.P) do NAME_TO_LINE[name] = line end
for _, ways in pairs(D.W) do
	for _, way in ipairs(ways) do
		SPELLS[way.s] = way.p
		if way.a then SPELLS[way.a] = SPELLS[way.a] or false end
	end
end

local function Safe(fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		local handler = geterrorhandler and geterrorhandler()
		if handler then handler(err) end
	end
end

local frame = CreateFrame("Frame")
local handlers = {}
frame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(handlers[event] or {}) do Safe(fn, event, ...) end
end)
local function On(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		pcall(frame.RegisterEvent, frame, event)
	end
	table.insert(handlers[event], fn)
end

local function Debounce(delay, fn)
	local timer
	return function()
		if timer then timer:Cancel() end
		timer = C_Timer.NewTimer(delay, function()
			timer = nil
			Safe(fn)
		end)
	end
end

---------------------------------------------------------------------------------------------
-- What the played character knows
---------------------------------------------------------------------------------------------

local function Knows(spell)
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, yes = pcall(C_SpellBook.IsSpellKnown, spell)
		if ok and yes then return true end
	end
	if IsPlayerSpell then
		local ok, yes = pcall(IsPlayerSpell, spell)
		if ok and yes then return true end
	end
	if IsSpellKnown then
		local ok, yes = pcall(IsSpellKnown, spell)
		if ok and yes then return true end
	end
	return false
end

-- The professions and their rank: { [line] = rank }, or nil when the game didn't say.
local function ProfessionRanks()
	local out, any = {}, false
	if GetProfessions and GetProfessionInfo then
		local list = { GetProfessions() }
		for i = 1, select("#", GetProfessions()) do
			local index = list[i]
			if index then
				local name, _, rank, _, _, _, line = GetProfessionInfo(index)
				line = (line and D.P[line] and line) or NAME_TO_LINE[name or ""]
				if line then
					out[line] = rank or -1
					any = true
				end
			end
		end
		if any then return out end
	end
	if GetNumSkillLines and GetSkillLineInfo then
		for i = 1, GetNumSkillLines() or 0 do
			local name, header, _, rank = GetSkillLineInfo(i)
			local line = not header and NAME_TO_LINE[name or ""]
			if line then
				out[line] = rank or -1
				any = true
			end
		end
	end
	return any and out or nil
end

local function Record(key)
	local rec = db.chars[key]
	if not rec then
		rec = { ranks = {}, known = {}, window = {} }
		db.chars[key] = rec
	end
	rec.window = rec.window or {}
	return rec
end

local function Signature(rec)
	local parts = {}
	for line, rank in pairs(rec.ranks or {}) do parts[#parts + 1] = "p" .. line .. "=" .. rank end
	for spell in pairs(rec.known or {}) do parts[#parts + 1] = "s" .. spell end
	table.sort(parts)
	return table.concat(parts, ",")
end

-- Writes down what the played character knows. Tells AuctionArmory when it changed.
local function Update()
	local key = API.PlayerKey and API.PlayerKey()
	if not key or not db then return end
	local rec = Record(key)
	local before = Signature(rec)
	local ranks = ProfessionRanks()
	if ranks then
		rec.ranks = ranks
	end
	local known = {}
	for spell, line in pairs(SPELLS) do
		if Knows(spell) then
			known[spell] = true
			-- Known recipes of a profession the skill list didn't show: the profession is there.
			if line and not rec.ranks[line] then rec.ranks[line] = -1 end
		end
	end
	-- What the profession window listed counts too, while the character keeps the profession.
	for spell in pairs(rec.window) do
		local line = SPELLS[spell]
		if line and (not ranks or ranks[line]) then known[spell] = true else rec.window[spell] = nil end
	end
	rec.known = known
	rec.seen = time()
	if Signature(rec) ~= before then API.CraftsChanged() end
end
local UpdateSoon = Debounce(0.5, Update)

---------------------------------------------------------------------------------------------
-- The profession window: the recipes it lists are known
---------------------------------------------------------------------------------------------

local function ReadWindow()
	local key = API.PlayerKey and API.PlayerKey()
	if not key or not db then return end
	local rec = Record(key)
	local seen = false
	local T = C_TradeSkillUI
	if T and T.GetAllRecipeIDs then
		for _, spell in ipairs(T.GetAllRecipeIDs() or {}) do
			local info = T.GetRecipeInfo and T.GetRecipeInfo(spell)
			if SPELLS[spell] and (not info or info.learned ~= false) then
				rec.window[spell] = true
				seen = true
			end
		end
	end
	if not seen and GetNumTradeSkills and GetTradeSkillLine then
		local name, rank = GetTradeSkillLine()
		local line = NAME_TO_LINE[name or ""]
		if line then
			if rank and rank > 0 then rec.ranks[line] = rank end
			for i = 1, GetNumTradeSkills() or 0 do
				local _, kind = GetTradeSkillInfo(i)
				if kind ~= "header" then
					local spell = GetTradeSkillRecipeLink and tonumber(tostring(GetTradeSkillRecipeLink(i) or ""):match("enchant:(%d+)"))
					if spell and SPELLS[spell] then
						rec.window[spell] = true
					else
						local link = GetTradeSkillItemLink and GetTradeSkillItemLink(i)
						local id = link and tonumber(link:match("item:(%d+)"))
						for _, way in ipairs(id and D.W[id] or {}) do
							if way.p == line then rec.window[way.s] = true end
						end
					end
				end
			end
		end
	end
	UpdateSoon()
end
local ReadWindowSoon = Debounce(0.3, ReadWindow)

---------------------------------------------------------------------------------------------
-- Vendor prices seen at merchants
---------------------------------------------------------------------------------------------

-- A reagent counts only when the merchant has no limit; a recipe counts either way (one is enough).
local function ReadMerchant()
	if not db or not GetMerchantNumItems then return end
	USEFUL = USEFUL or Cost.Useful()
	local changed = false
	for i = 1, GetMerchantNumItems() or 0 do
		local id = GetMerchantItemID and GetMerchantItemID(i)
		local kind = id and USEFUL[id]
		if kind then
			local price, stack, available, extended
			if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
				local info = C_MerchantFrame.GetItemInfo(i)
				if type(info) == "table" then
					price, stack, available, extended = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
				end
			end
			if price == nil and GetMerchantItemInfo then
				local _, _, p, q, n, _, _, ext = GetMerchantItemInfo(i)
				price, stack, available, extended = p, q, n, ext
			end
			if price and price > 0 and not extended and (kind == "recipe" or (available or -1) < 0) then
				local each = math.max(1, math.floor(price / math.max(1, stack or 1) + 0.5))
				if db.vendor[id] ~= each then
					db.vendor[id] = each
					changed = true
				end
			end
		end
	end
	if changed then API.CraftsChanged() end
end

---------------------------------------------------------------------------------------------
-- What AuctionArmory asks
---------------------------------------------------------------------------------------------

local function Who(card)
	if not db or not card then return nil end
	if API.PlayerKey and card.key == API.PlayerKey() and not db.chars[card.key] then Update() end
	local rec = db.chars[card.key]
	if not rec or not next(rec.ranks or {}) then return nil end
	return { ranks = rec.ranks, known = rec.known or {} }
end

function P.Wanted(card)
	return Cost.Wanted(Who(card), db and db.vendor)
end

function P.Crafts(card, prices)
	return Cost.Crafts(Who(card), prices, db and db.vendor)
end

-- The professions written down for a character: { { line, name, rank }, ... }.
function P.Professions(card)
	local rec = db and card and db.chars[card.key]
	local out = {}
	for line, rank in pairs(rec and rec.ranks or {}) do
		out[#out + 1] = { line = line, name = D.P[line], rank = rank }
	end
	table.sort(out, function(a, b) return a.name < b.name end)
	return out
end

function P.Forget(key)
	if db and key then db.chars[key] = nil end
end

---------------------------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------------------------

On("ADDON_LOADED", function(_, name)
	if name ~= ADDON then return end
	db = type(AuctionArmory_ProfessionsDB) == "table" and AuctionArmory_ProfessionsDB or {}
	AuctionArmory_ProfessionsDB = db
	db.version = db.version or 1
	db.chars = type(db.chars) == "table" and db.chars or {}
	db.vendor = type(db.vendor) == "table" and db.vendor or {}
end)
On("PLAYER_LOGIN", function() UpdateSoon() end)
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "SKILL_LINES_CHANGED", "SPELLS_CHANGED",
	"LEARNED_SPELL_IN_TAB", "NEW_RECIPE_LEARNED", "TRADE_SKILL_NAME_UPDATE" }) do
	On(event, function() UpdateSoon() end)
end
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE",
	"TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
	On(event, function() ReadWindowSoon() end)
end
On("MERCHANT_SHOW", function() C_Timer.After(0.3, function() Safe(ReadMerchant) end) end)
On("MERCHANT_UPDATE", function() Safe(ReadMerchant) end)

API.RegisterCrafter(P)
