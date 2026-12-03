-- AuctionArmory_Professions: Cost
-- What a character can craft of the bind-on-pickup gear, and what it costs. Pure: no game
-- calls, so it can be tested offline (tools/test-crafts.lua).
--
--   who     what is known of the character: { ranks = { [line] = rank, -1 when unknown },
--           known = { [spell] = true } }
--   prices  the lowest auction-house price of one, by item
--   vendor  vendor prices seen in the game, by item (they add to the data's list)
--
-- A material comes the cheapest way there is: from a vendor (a vendor reagent is never
-- looked for on the auction house), from the auction house, or made by the character from
-- its own materials when it knows the recipe. What is already in the bags is not counted.

local _, ns = ...
local C = {}
ns.Cost = C

local MAX_DEPTH = 4

local function Data() return ns.Data end

local function VendorPrice(ctx, id)
	return ctx.vendor[id] or Data().V[id]
end

local WayCost

-- The cheapest way to get one: { each, from = "vendor" | "auction" | "craft", way }, or false.
local function Unit(ctx, id, depth)
	local hit = ctx.memo[id]
	if hit ~= nil then return hit end
	if ctx.visiting[id] then
		ctx.cycle = true
		return false
	end
	ctx.visiting[id] = true
	local outerCycle = ctx.cycle
	ctx.cycle = false

	local best
	local v = VendorPrice(ctx, id)
	if v then
		best = { each = v, from = "vendor" }
	else
		local a = ctx.prices[id]
		if a and a > 0 then best = { each = a, from = "auction" } end
		if depth < MAX_DEPTH then
			for _, way in ipairs(Data().W[id] or {}) do
				if ctx.known[way.s] then
					local total = WayCost(ctx, way, depth + 1)
					if total then
						local each = total / (way.n or 1)
						if not best or each < best.each then best = { each = each, from = "craft", way = way } end
					end
				end
			end
		end
	end

	ctx.visiting[id] = nil
	local result = best or false
	-- An answer cut short by a loop is only right for this path: not kept.
	if not ctx.cycle then ctx.memo[id] = result end
	ctx.cycle = outerCycle or ctx.cycle
	return result
end

-- What one use of a way costs in materials, or nil when something has no price.
function WayCost(ctx, way, depth)
	local total = 0
	local r = way.r
	for i = 1, #r, 2 do
		local u = Unit(ctx, r[i], depth)
		if not u then return nil end
		total = total + u.each * r[i + 1]
	end
	return total
end

-- Adds what `count` of an item takes to `out`: what to buy, and what to make first.
local function Expand(ctx, id, count, out, depth)
	local u = Unit(ctx, id, depth)
	if not u then
		out.missing[#out.missing + 1] = id
		return
	end
	if u.from == "craft" then
		local way = u.way
		local times = math.ceil(count / (way.n or 1))
		out.make[id] = (out.make[id] or 0) + count
		for i = 1, #way.r, 2 do Expand(ctx, way.r[i], way.r[i + 1] * times, out, depth + 1) end
	else
		local b = out.buy[id]
		if not b then
			b = { itemID = id, count = 0, each = u.each, from = u.from }
			out.buy[id] = b
		end
		b.count = b.count + count
	end
end

local function Context(who, prices, vendor)
	return { known = who.known or {}, prices = prices or {}, vendor = vendor or {}, memo = {}, visiting = {} }
end

-- Does the character have the profession? Its rank, -1 when unknown, or nil.
local function Rank(who, line)
	return who.ranks and who.ranks[line]
end

-- How the character would come by a way's recipe:
--   "known", or "buy" (with the recipe item), or a reason it can't: "recipe" (only from a
--   trainer, a quest, or a bind-on-pickup recipe) or "skill" (the recipe asks for more).
local function RecipeState(who, way)
	if who.known[way.s] then return "known" end
	if not way.i or way.b then return "recipe" end
	if way.a and not who.known[way.a] then return "recipe" end
	local rank = Rank(who, way.p)
	if rank and rank >= 0 and rank < (way.k or 0) then return "skill" end
	return "buy"
end

-- Ordered by how close the character is: a price that's missing today may be there tomorrow.
local WHY_ORDER = { price = 1, skill = 2, recipe = 3 }

local function Sorted(set, key)
	local list = {}
	for _, v in pairs(set) do list[#list + 1] = v end
	table.sort(list, function(a, b)
		local x, y = a[key] or 0, b[key] or 0
		if x ~= y then return x > y end
		return a.itemID < b.itemID
	end)
	return list
end

-- The gear the character's professions make. A list of:
--   { itemID, line, profession, way,
--     cost = copper (nil when it can't be had: then why = "price" | "skill" | "recipe"),
--     recipe = { itemID, each, from } when the recipe has to be bought,
--     known = { itemID = the recipe item, or nil (a trainer) } when the recipe is known,
--     buy = { { itemID, count, each, from }, ... } dearest first,
--     make = { { itemID, count }, ... } the materials to make first,
--     missing = { itemID, ... } what has no price }
function C.Crafts(who, prices, vendor)
	local out = {}
	if not who or not who.ranks then return out end
	local ctx = Context(who, prices, vendor)
	local D = Data()
	for id in pairs(D.G) do
		local best
		for _, way in ipairs(D.W[id] or {}) do
			if Rank(who, way.p) then
				local entry = { itemID = id, line = way.p, profession = D.P[way.p], way = way }
				local state = RecipeState(who, way)
				if state == "recipe" or state == "skill" then
					entry.why = state
				else
					if state == "known" then entry.known = { itemID = way.i } end
					local total = 0
					if state == "buy" then
						local v = VendorPrice(ctx, way.i)
						local a = prices and prices[way.i]
						if v and (not a or v <= a) then
							entry.recipe = { itemID = way.i, each = v, from = "vendor" }
						elseif a and a > 0 then
							entry.recipe = { itemID = way.i, each = a, from = "auction" }
						end
						if entry.recipe then total = entry.recipe.each else entry.why = "price" end
					end
					local parts = { buy = {}, make = {}, missing = {} }
					for i = 1, #way.r, 2 do Expand(ctx, way.r[i], way.r[i + 1], parts, 1) end
					entry.missing = parts.missing
					if #parts.missing > 0 then entry.why = "price" end
					for _, b in pairs(parts.buy) do
						b.total = math.ceil(b.each * b.count)
						total = total + b.total
					end
					entry.buy = Sorted(parts.buy, "total")
					local make = {}
					for mid, n in pairs(parts.make) do make[#make + 1] = { itemID = mid, count = n } end
					table.sort(make, function(a, b) return a.itemID < b.itemID end)
					entry.make = make
					if not entry.why then entry.cost = total end
				end
				-- The cheapest way that can be had; else the one closest to being had.
				if not best then
					best = entry
				elseif entry.cost and (not best.cost or entry.cost < best.cost) then
					best = entry
				elseif not entry.cost and not best.cost and WHY_ORDER[entry.why] < WHY_ORDER[best.why] then
					best = entry
				end
			end
		end
		if best then out[#out + 1] = best end
	end
	table.sort(out, function(a, b) return a.itemID < b.itemID end)
	return out
end

-- The items whose auction-house price the costing may ask for: the materials (followed down
-- through what the character knows how to make) and the recipes it would have to buy.
function C.Wanted(who, vendor)
	local want = {}
	if not who or not who.ranks then return want end
	local D = Data()
	local known = who.known or {}
	vendor = vendor or {}
	local seen = {}
	local function Walk(id, depth)
		if seen[id] then return end
		seen[id] = true
		if vendor[id] or D.V[id] then return end
		want[id] = true
		if depth >= MAX_DEPTH then return end
		for _, way in ipairs(D.W[id] or {}) do
			if known[way.s] then
				for i = 1, #way.r, 2 do Walk(way.r[i], depth + 1) end
			end
		end
	end
	for id in pairs(D.G) do
		for _, way in ipairs(D.W[id] or {}) do
			if Rank(who, way.p) then
				local state = RecipeState(who, way)
				if state == "known" or state == "buy" then
					if state == "buy" and not vendor[way.i] then want[way.i] = true end
					for i = 1, #way.r, 2 do Walk(way.r[i], 1) end
				end
			end
		end
	end
	return want
end

-- Every item a vendor may be seen selling that the costing can use: materials and recipes.
function C.Useful()
	local set = {}
	for _, ways in pairs(Data().W) do
		for _, way in ipairs(ways) do
			if way.i then set[way.i] = "recipe" end
			for i = 1, #way.r, 2 do set[way.r[i]] = set[way.r[i]] or "reagent" end
		end
	end
	return set
end
