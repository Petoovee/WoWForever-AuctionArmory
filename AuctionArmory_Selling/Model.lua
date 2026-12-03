-- AuctionArmory_Selling: Model
-- What a piece of gear is worth, from SellData.lua (tools/make-sell-data.py): the recent lowest
-- ask of the piece's own variant ("of the Tiger") and of its item, and two models that work a
-- price out from what the piece is. No game calls, so tools/test-selling.lua can run it.
--
-- Worth = the variant's own price and the model's estimate, weighed by how many days the
-- variant was seen: a variant seen every day mostly keeps its own price, one never seen gets
-- the estimate.
--   M1 (variants): the item's level, required level, quality, kind, slot, vendor price, the
--      suffix's stats (shares of the item's stat budget), and the item's own price (all its
--      variants together).
--   M0 (anything else): the same without the item's price.

local _, ns = ...
local M = {}
ns.Model = M

local WEIGHT = 3          -- days of own history worth as much as the estimate
local DAYS_CAP = 14       -- more days than this count no more

local function Data() return ns.SellData end

---------------------------------------------------------------------------------------------
-- Links
---------------------------------------------------------------------------------------------

-- item:ID:enchant:gem1:gem2:gem3:gem4:suffix:unique:linkLevel:spec:upgrade:difficulty:
-- numBonus:bonus1:...  ->  itemID, { bonus, ... }
function M.ParseLink(link)
	if type(link) ~= "string" then return nil end
	local body = link:match("item:([%-%d:]+)")
	if not body then return nil end
	local f, i = {}, 0
	for v in (body .. ":"):gmatch("([^:]*):") do
		i = i + 1
		f[i] = tonumber(v)
	end
	local id = f[1]
	if not id then return nil end
	local bonuses = {}
	local n = f[13] or 0
	for k = 1, n do
		local b = f[13 + k]
		if b then bonuses[#bonuses + 1] = b end
	end
	return id, bonuses
end

---------------------------------------------------------------------------------------------
-- The data
---------------------------------------------------------------------------------------------

local items, variants = {}, {}   -- parsed on first use

-- { level, req, q, kind, slot, vendor, price, days } of an item in the data, or nil.
function M.Item(id)
	local d = Data()
	if not d or not d.I then return nil end
	local it = items[id]
	if it == nil then
		local s = d.I[id]
		if s then
			local v = {}
			for x in s:gmatch("[^,]+") do v[#v + 1] = tonumber(x) end
			it = { level = v[1], req = v[2], q = v[3], kind = v[4], slot = v[5], vendor = v[6],
				price = (v[7] or 0) > 0 and v[7] or nil, days = v[8] or 0 }
		end
		items[id] = it or false
	end
	return it or nil
end

-- The variant's recent lowest ask and the days it was listed, or nil.
function M.Variant(id, bonus)
	local d = Data()
	if not d or not d.V then return nil end
	local t = variants[id]
	if t == nil then
		t = false
		local s = d.V[id]
		if s then
			t = {}
			for b, p, n in s:gmatch("(%d+),(%d+),(%d+)") do t[tonumber(b)] = { tonumber(p), tonumber(n) } end
		end
		variants[id] = t
	end
	local v = t and t[bonus]
	if v then return v[1], v[2] end
	return nil
end

-- The suffix bonus among the link's bonuses, and its stats, or nil.
function M.Suffix(bonuses)
	local d = Data()
	local S = d and d.S
	if not S then return nil end
	for _, b in ipairs(bonuses or {}) do
		if S[b] then return b, S[b] end
	end
	return nil
end

---------------------------------------------------------------------------------------------
-- The models
---------------------------------------------------------------------------------------------

-- The inputs, in the generator's order (FEATURES0, FEATURES1).
function M.Features(it, sfx, itemPrice)
	local s = sfx or { 0, 0, 0, 0, 0, 0, 0 }
	local x = { it.level or 0, it.req or 0, it.q or 0, it.kind or 0, it.slot or 0,
		math.log(math.max(1, it.vendor or 0)), s[1], s[2], s[3], s[4], s[5], s[6], s[7] }
	if itemPrice then x[#x + 1] = math.log(itemPrice) end
	return x
end

-- A model's answer (log copper). A tree is a flat list, 4 numbers a node: feature (0: leaf),
-- threshold or leaf value, left, right.
function M.Walk(model, x)
	local total = model.b
	for _, t in ipairs(model.t) do
		local i = 1
		while true do
			local base = (i - 1) * 4
			local f = t[base + 1]
			if f == 0 then
				total = total + t[base + 2]
				break
			end
			if x[f] <= t[base + 2] then i = t[base + 3] else i = t[base + 4] end
		end
	end
	return total
end

---------------------------------------------------------------------------------------------
-- Worth
---------------------------------------------------------------------------------------------

local function Blend(own, days, estimate)
	if not estimate then return own end
	if not own then return estimate end
	local d = math.min(days or 0, DAYS_CAP)
	return math.exp((d * math.log(own) + WEIGHT * math.log(estimate)) / (d + WEIGHT))
end

-- What the piece is worth. `game` is what the game says of the item, for items the data
-- lacks: { level, req, q, kind, slot, vendor }. Returns
--   { worth = copper or nil, own = the variant's (or plain item's) own price, days,
--     estimate = the model's price, err = the model's usual error, source, suffix = bonus,
--     why = when there's no worth: "data" (no data file), "item" (nothing known) }
function M.Worth(id, bonuses, game)
	local d = Data()
	if not d then return { why = "data" } end
	local it = M.Item(id)
	local known = it ~= nil
	it = it or game
	if not it then return { why = "item" } end
	local bonus, sfx = M.Suffix(bonuses)
	local r = { suffix = bonus }
	local hasBonus = bonuses and #bonuses > 0
	if bonus then
		r.own, r.days = M.Variant(id, bonus)
		local itemPrice = known and it.price or nil
		local model = itemPrice and d.M1 or d.M0
		if model then
			r.estimate = math.exp(M.Walk(model, M.Features(it, sfx, itemPrice)))
			r.err = model.err
		end
		r.source = r.own and "variant" or "estimate"
	elseif hasBonus and d.V and d.V[id] then
		-- A suffix the data doesn't know: the item's price, all variants together, is all there is.
		r.own, r.days = it.price, it.days
		r.source = r.own and "item" or nil
	else
		r.own, r.days = known and it.price or nil, known and it.days or 0
		if d.M0 then
			r.estimate = math.exp(M.Walk(d.M0, M.Features(it, nil)))
			r.err = d.M0.err
		end
		r.source = r.own and "own" or "estimate"
	end
	local w = Blend(r.own, r.days, r.estimate)
	if not w then
		r.why = "item"
		return r
	end
	r.worth = math.floor(w + 0.5)
	return r
end

-- Forget the parsed data (a new data file in the tests).
function M.Reset()
	items, variants = {}, {}
end
