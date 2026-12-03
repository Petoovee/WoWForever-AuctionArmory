-- AuctionArmory_Professions offline tests: Cost (what a character can craft and what it
-- costs), on made-up data, and the generated CraftData. Run from the repository's top folder:
--   lua5.1 tools/test-crafts.lua

local passed, failed = 0, 0
local function Check(cond, name)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL: " .. name .. "\n" .. debug.traceback("", 2))
	end
end

local ns = {}
assert(loadfile("AuctionArmory_Professions/Cost.lua"))("AuctionArmory_Professions", ns)
local Cost = ns.Cost

-- Made-up data: Tailoring (197) and Mining (186).
--   1 Silk Hood: 2 Bolt (10) + 3 Thread (20, vendor); recipe known
--   2 Moon Robe: BoP recipe (30)
--   3 Star Belt: BoE recipe (31) asking for skill 150; 1 Bolt (10)
--   4 Odd Boots: 1 Lump (40), which has no price anywhere
--   5 Twin Cord: made two ways: 1 Bolt, or 5 Thread
--   10 Bolt: 4 Silk (11) each, one made per craft; also on the auction house
--   12 Loop A <-> 13 Loop B: each made from the other (a loop must not hang)
--   6 Loop Cap: 1 Loop A
ns.Data = {
	P = { [197] = "Tailoring", [186] = "Mining" },
	G = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true },
	W = {
		[1] = { { s = 101, p = 197, r = { 10, 2, 20, 3 } } },
		[2] = { { s = 102, p = 197, i = 30, k = 1, b = 1, r = { 10, 1 } } },
		[3] = { { s = 103, p = 197, i = 31, k = 150, r = { 10, 1 } } },
		[4] = { { s = 104, p = 197, r = { 40, 1 } } },
		[5] = { { s = 105, p = 197, r = { 10, 1 } }, { s = 106, p = 197, r = { 20, 5 } } },
		[6] = { { s = 107, p = 197, r = { 12, 1 } } },
		[10] = { { s = 110, p = 197, r = { 11, 4 } } },
		[12] = { { s = 112, p = 197, r = { 13, 1 } } },
		[13] = { { s = 113, p = 197, r = { 12, 1 } } },
	},
	V = { [20] = 50 },
}

local function By(list)
	local t = {}
	for _, e in ipairs(list) do t[e.itemID] = e end
	return t
end

local function Who(rank, known)
	local k = {}
	for _, s in ipairs(known) do k[s] = true end
	return { ranks = { [197] = rank }, known = k }
end

local prices = { [10] = 1000, [11] = 100, [30] = 5, [31] = 7000, [20] = 1 }

do -- the bolt is made from silk when that's cheaper than buying it
	local c = By(Cost.Crafts(Who(200, { 101, 104, 105, 106, 107, 110, 112, 113 }), prices, {}))
	local hood = c[1]
	Check(hood and hood.cost == 2 * 400 + 3 * 50, "hood: 2 bolts made (800) + 3 vendor thread (150): " .. tostring(hood and hood.cost))
	Check(hood.make[1] and hood.make[1].itemID == 10 and hood.make[1].count == 2, "hood: make 2 bolts first")
	local silk
	for _, b in ipairs(hood.buy) do if b.itemID == 11 then silk = b end end
	Check(silk and silk.count == 8 and silk.from == "auction", "hood: buy 8 silk on the auction house")
	local thread
	for _, b in ipairs(hood.buy) do if b.itemID == 20 then thread = b end end
	Check(thread and thread.from == "vendor" and thread.each == 50, "thread from the vendor, though the auction house lists it for 1")
	Check(c[2] and c[2].why == "recipe" and not c[2].cost, "BoP recipe not known: left out for the recipe")
	Check(c[3] and c[3].cost == 7000 + 400 and c[3].recipe and c[3].recipe.itemID == 31, "BoE recipe bought on the auction house")
	Check(hood.known and not hood.recipe, "hood: the recipe is known, not bought")
	Check(c[3].known == nil, "a recipe to buy isn't known")
	Check(c[4] and c[4].why == "price", "a material with no price: no cost")
	Check(c[5] and c[5].cost == 250 and c[5].way.s == 106, "the cheaper of two ways (5 thread at 50 beat a 400 bolt)")
	Check(c[6] and c[6].why == "price", "a loop with no way out has no price, and doesn't hang")
end

do -- without the bolt recipe, the bolt is bought
	local c = By(Cost.Crafts(Who(200, { 101 }), prices, {}))
	Check(c[1].cost == 2 * 1000 + 150 and #c[1].make == 0, "bolt bought when not known: " .. tostring(c[1].cost))
	Check(not c[5] or c[5].why == "recipe", "twin cord: neither way known")
end

do -- skill
	local c = By(Cost.Crafts(Who(100, { 101 }), prices, {}))
	Check(c[3].why == "skill", "the recipe asks for 150, the character has 100")
	local u = By(Cost.Crafts(Who(-1, { 101 }), prices, {}))
	Check(u[3].cost, "an unknown rank doesn't stop it")
end

do -- vendor prices seen in the game: a recipe bought at a vendor when cheaper
	local c = By(Cost.Crafts(Who(200, {}), prices, { [31] = 3000 }))
	Check(c[3].recipe.from == "vendor" and c[3].recipe.each == 3000, "recipe from a vendor seen in the game")
end

do -- no profession, no crafts
	Check(#Cost.Crafts({ ranks = { [186] = 50 }, known = {} }, prices, {}) == 0, "a miner makes none of this gear")
	Check(#Cost.Crafts(nil, prices, {}) == 0, "nothing known about the character")
end

do -- what to price
	local w = Cost.Wanted(Who(200, { 101, 110 }), {})
	Check(w[10] and w[11] and w[31] and not w[20] and not w[30], "wanted: bolt, silk, the BoE recipe; not the vendor thread or the BoP recipe")
	local u = Cost.Useful()
	Check(u[30] == "recipe" and u[11] == "reagent", "useful at merchants: recipes and reagents")
end

---------------------------------------------------------------------------------------------
-- The generated data
---------------------------------------------------------------------------------------------

do
	local real = {}
	assert(loadfile("AuctionArmory_Professions/CraftData.lua"))("AuctionArmory_Professions", real)
	local D = real.Data
	local gear, broken = 0, 0
	for id in pairs(D.G) do
		gear = gear + 1
		if not D.W[id] then broken = broken + 1 end
	end
	Check(gear > 300 and broken == 0, ("every piece of gear has a way to make it (%d pieces)"):format(gear))
	local bad = 0
	for _, ways in pairs(D.W) do
		for _, w in ipairs(ways) do
			if not (w.s and D.P[w.p] and #w.r > 0 and #w.r % 2 == 0) then bad = bad + 1 end
		end
	end
	Check(bad == 0, "every way has a spell, a profession and reagents in pairs")
	-- A tailor who knows everything: the costing runs over the whole data.
	ns.Data = D
	local known = {}
	for _, ways in pairs(D.W) do for _, w in ipairs(ways) do known[w.s] = true end end
	local all = {}
	for line in pairs(D.P) do all[line] = 300 end
	local crafts = Cost.Crafts({ ranks = all, known = known }, setmetatable({}, { __index = function() return 100 end }), {})
	local costed = 0
	for _, c in ipairs(crafts) do if c.cost then costed = costed + 1 end end
	Check(costed == gear, ("with every price there, every piece has a cost (%d of %d)"):format(costed, gear))
end

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
