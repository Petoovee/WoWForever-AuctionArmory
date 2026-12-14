-- AuctionArmory offline tests: the files with no game calls (Compare, Results, Plan,
-- Consumables). Run from the repository's top folder:  lua5.1 tools/test.lua
-- Plan is checked against brute force.

local ns = {}
local function Load(file)
	local chunk = assert(loadfile("AuctionArmory/" .. file))
	chunk("AuctionArmory", ns)
end
Load("Compare.lua")
Load("Results.lua")
Load("Plan.lua")
if io.open("AuctionArmory/Consumables.lua") then Load("Consumables.lua") end

local C, R, P, K = ns.Compare, ns.Results, ns.Plan, ns.Consumables

local passed, failed = 0, 0
local function Check(cond, name)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL: " .. name .. "\n" .. debug.traceback("", 2))
	end
end
local function Near(a, b) return a and b and math.abs(a - b) < 1e-6 end

local nextID = 0
local function Item(equipLoc, score, extra)
	nextID = nextID + 1
	local it = { id = "o" .. nextID, itemID = 1000 + nextID, equipLoc = equipLoc, score = score,
		buyout = 100, sell = 0, classID = 4, subClassID = 1, reqLevel = 10, usable = "now" }
	for k, v in pairs(extra or {}) do it[k] = v end
	return it
end

local function Snap(slots, extra)
	local s = { slots = slots or {}, dualWield = false, hands = "ANY", oneHand = true, twoHand = true }
	for k, v in pairs(extra or {}) do s[k] = v end
	return s
end

---------------------------------------------------------------------------------------------
-- Compare
---------------------------------------------------------------------------------------------

do -- one slot, percent and points
	local snap = Snap({ [1] = Item("INVTYPE_HEAD", 20) })
	local p = C.Best(C.Placements(snap, Item("INVTYPE_HEAD", 30)))
	Check(p.slot == 1 and Near(p.gain, 10) and Near(p.pct, 50), "head +50%")
	local empty = C.Best(C.Placements(Snap({}), Item("INVTYPE_HEAD", 7)))
	Check(empty.pct == nil and Near(empty.gain, 7) and C.IsUpgrade(empty), "empty slot in points")
	local tiny = C.Best(C.Placements(snap, Item("INVTYPE_HEAD", 20.05)))
	Check(not C.IsUpgrade(tiny), "under the noise floor")
	local justAbove = C.Best(C.Placements(snap, Item("INVTYPE_HEAD", 20.2)))
	Check(C.IsUpgrade(justAbove), "above the noise floor")
	Check(#C.Placements(snap, Item("INVTYPE_BODY", 5)) == 0, "shirts are not compared")
end

do -- rings: replace the weaker, unique can't go beside itself
	local r1 = Item("INVTYPE_FINGER", 10, { itemID = 77, unique = true })
	local r2 = Item("INVTYPE_FINGER", 4)
	local snap = Snap({ [11] = r1, [12] = r2 })
	local p = C.Best(C.Placements(snap, Item("INVTYPE_FINGER", 8)))
	Check(p.slot == 12 and Near(p.gain, 4), "ring replaces the weaker")
	local copy = Item("INVTYPE_FINGER", 12, { itemID = 77, unique = true })
	local places = C.Placements(snap, copy)
	Check(#places == 1 and places[1].slot == 11, "unique copy only replaces itself")
end

do -- hands
	local two = Item("INVTYPE_2HWEAPON", 40)
	local snap = Snap({ [16] = two })
	local one = Item("INVTYPE_WEAPON", 25)
	local p = C.Placements(snap, one)
	Check(#p == 1 and p[1].slot == 16 and Near(p[1].gain, -15), "1H against a 2H, no dual wield")
	local shield = Item("INVTYPE_SHIELD", 20)
	local ps = C.Placements(snap, shield)
	Check(#ps == 1 and ps[1].slot == 17 and ps[1].removes == 16 and Near(ps[1].gain, -20), "shield puts the 2H away")
	-- Saying ONE: judged without the two-hander.
	local oneSnap = Snap({ [16] = two }, { hands = "ONE" })
	local q = C.Placements(oneSnap, one)
	Check(#q == 1 and q[1].pct == nil and Near(q[1].gain, 25), "ONE: 1H against empty hands")
	Check(#C.Placements(oneSnap, Item("INVTYPE_2HWEAPON", 99)) == 0, "ONE: no two-handers")
	local twoSnap = Snap({ [16] = Item("INVTYPE_WEAPON", 10), [17] = Item("INVTYPE_SHIELD", 10) }, { hands = "TWO" })
	local t = C.Placements(twoSnap, Item("INVTYPE_2HWEAPON", 30))
	Check(#t == 1 and Near(t[1].gain, 10) and Near(t[1].pct, 50), "2H replaces both hands")
	Check(#C.Placements(twoSnap, Item("INVTYPE_WEAPON", 30)) == 0, "TWO: no one-handers")
	-- Dual wield: a one-hander twice.
	local dw = Snap({ [16] = Item("INVTYPE_WEAPON", 10), [17] = Item("INVTYPE_WEAPON", 5) }, { dualWield = true })
	local d = C.Placements(dw, Item("INVTYPE_WEAPON", 12))
	Check(#d == 2, "one-hander shows for both hands")
	Check(#C.Placements(Snap({}), Item("INVTYPE_WEAPONOFFHAND", 9)) == 0, "off-hand weapon needs dual wield")
	Check(#C.Placements(Snap({}, { oneHand = false }), Item("INVTYPE_WEAPON", 9)) == 0, "Pawn hides 1H")
	Check(#C.Placements(Snap({}, { twoHand = false }), Item("INVTYPE_2HWEAPON", 9)) == 0, "Pawn hides 2H")
	-- Pairs: main hand and shield together beat a two-hander.
	local mh, sh = Item("INVTYPE_WEAPON", 25), Item("INVTYPE_SHIELD", 20)
	local gain, assign = C.BestWay(snap, { mh, sh })
	Check(Near(gain, 5) and #assign == 2, "1H + shield over a 2H")
	local g2 = C.BestWay(snap, { Item("INVTYPE_2HWEAPON", 50), sh })
	Check(g2 == nil, "a 2H and a shield can't be worn together")
	local rings = Snap({ [11] = Item("INVTYPE_FINGER", 3), [12] = Item("INVTYPE_FINGER", 5) })
	local rg = C.BestWay(rings, { Item("INVTYPE_FINGER", 9), Item("INVTYPE_FINGER", 7) })
	Check(Near(rg, 8), "two rings replace both")
	local u = Item("INVTYPE_FINGER", 9, { itemID = 5, unique = true })
	local u2 = Item("INVTYPE_FINGER", 9, { itemID = 5, unique = true })
	Check(C.BestWay(rings, { u, u2 }) == nil, "two unique copies can't be worn together")
end

---------------------------------------------------------------------------------------------
-- Results
---------------------------------------------------------------------------------------------

do
	Check(R.Net(500, 600) == 0, "net never below 0")
	Check(R.Net(500, 100) == 400, "net is buyout minus vendor")
	Check(R.PerPoint(1, 1000) == 1, "a fraction of a copper is 1c")
	Check(R.PerPoint(0, 10) == 0, "free is 0")
	Check(R.PerPoint(1005, 10) == 101, "per point rounds")
end

do -- Top N, hide worse deals
	local snap = Snap({ [1] = Item("INVTYPE_HEAD", 10) })
	local big = Item("INVTYPE_HEAD", 30, { buyout = 100000 })   -- +20 for 1000/pt
	local mid = Item("INVTYPE_HEAD", 20, { buyout = 2000 })     -- +10 for 200/pt
	local small = Item("INVTYPE_HEAD", 15, { buyout = 500 })    -- +5 for 100/pt
	local tiny = Item("INVTYPE_HEAD", 11, { buyout = 1 })       -- +1, under a quarter of the best
	local worse = Item("INVTYPE_HEAD", 14, { buyout = 5000 })   -- +4 for 1250/pt
	local offers = { big, mid, small, tiny, worse }
	local view = R.Build(offers, snap, {})
	local g = view.groups[1]
	Check(g and #g.rows == 5, "all rows")
	Check(g.rows[1].offer == big and g.bestGain == 20, "strongest first")
	local hw = R.Build(offers, snap, { hideWorse = true })
	local names = {}
	for _, r in ipairs(hw.groups[1].rows) do names[r.offer] = true end
	Check(names[big] and names[mid] and names[small] and names[tiny] and not names[worse], "hide worse deals")
	Check(hw.leftOut.worse == 1, "left out by hide worse")
	local top = R.Build(offers, snap, { topN = 1 })
	Check(#top.groups[1].rows == 1 and top.groups[1].rows[1].offer == big and top.leftOut.top == 4, "Top 1 keeps only the strongest")
	local afford = R.Build(offers, snap, { afford = true, money = 1000 })
	Check(#afford.groups[1].rows == 2 and afford.leftOut.afford == 3, "only what I can afford")
	local gain = R.Build(offers, snap, { minGain = 60 })
	Check(#gain.groups[1].rows == 2, "upgrade at least 60%")
	local free = Item("INVTYPE_HEAD", 16, { buyout = 50, sell = 80 })
	local fv = R.Build({ big, free }, snap, {})
	local freeRow
	for _, r in ipairs(fv.groups[1].rows) do if r.offer == free then freeRow = r end end
	Check(freeRow and freeRow.net == 0, "an item at vendor price costs nothing")
end

do -- the character's filters
	local snap = Snap({})
	local plate = Item("INVTYPE_CHEST", 10, { classID = 4, subClassID = 4 })
	local cloth = Item("INVTYPE_CHEST", 12, { classID = 4, subClassID = 1 })
	local cloak = Item("INVTYPE_CLOAK", 5, { classID = 4, subClassID = 1 })
	local sword = Item("INVTYPE_WEAPON", 8, { classID = 2, subClassID = 7 })
	local axe = Item("INVTYPE_WEAPON", 9, { classID = 2, subClassID = 0, usable = "untrained" })
	local low = Item("INVTYPE_FEET", 9, { reqLevel = 5, subClassID = 4 })
	local opts = { heaviestArmor = 4, minLevel = 8, kindOffered = function(sub) return sub == 7 end }
	local view = R.Build({ plate, cloth, cloak, sword, axe, low }, snap, opts)
	local shown = {}
	for _, g in ipairs(view.groups) do for _, r in ipairs(g.rows) do shown[r.offer] = true end end
	Check(shown[plate] and shown[cloak] and shown[sword], "kept")
	Check(not shown[cloth] and not shown[axe] and not shown[low], "left out")
	Check(view.leftOut.armor == 1 and view.leftOut.untrained == 1 and view.leftOut.level == 1, "reasons")
end

---------------------------------------------------------------------------------------------
-- Plan against brute force
---------------------------------------------------------------------------------------------

math.randomseed(12345)

local function BruteForce(snap, offers, maxB, maxN)
	-- Every subset that holds no more of a kind than can be worn at once.
	local byGroup, order = {}, {}
	for _, o in ipairs(offers) do
		local g = C.GroupOf(o.equipLoc)
		if not byGroup[g] then byGroup[g] = {}; order[#order + 1] = g end
		table.insert(byGroup[g], o)
	end
	-- For each group, every option: none, one, or two.
	local options = {}
	for gi, g in ipairs(order) do
		local list, opts = byGroup[g], { { b = 0, n = 0, g = 0 } }
		for i = 1, #list do
			local gain = C.BestWay(snap, { list[i] })
			if gain then opts[#opts + 1] = { b = list[i].buyout, n = R.Net(list[i].buyout, list[i].sell), g = gain } end
			if C.Capacity(g) >= 2 then
				for j = i + 1, #list do
					local gg = C.BestWay(snap, { list[i], list[j] })
					if gg then
						opts[#opts + 1] = { b = list[i].buyout + list[j].buyout,
							n = R.Net(list[i].buyout, list[i].sell) + R.Net(list[j].buyout, list[j].sell), g = gg }
					end
				end
			end
		end
		options[gi] = opts
	end
	local best = 0
	local function Walk(i, b, n, g)
		if b > maxB or (maxN and n > maxN) then return end
		if i > #order then
			if g > best then best = g end
			return
		end
		for _, o in ipairs(options[i]) do Walk(i + 1, b + o.b, n + o.n, g + math.max(0, o.g) * (o.g > 0 and 1 or 0)) end
	end
	-- A way that loses points is never part of a best set (wearing nothing new is free).
	for _, opts in ipairs(options) do
		for k = #opts, 2, -1 do if opts[k].g <= 0 then table.remove(opts, k) end end
	end
	Walk(1, 0, 0, 0)
	return best
end

local LOCS = { "INVTYPE_HEAD", "INVTYPE_FINGER", "INVTYPE_TRINKET", "INVTYPE_WEAPON",
	"INVTYPE_2HWEAPON", "INVTYPE_SHIELD", "INVTYPE_CHEST" }

local planRuns, planFails = 0, 0
for trial = 1, 300 do
	local snap = Snap({
		[1] = Item("INVTYPE_HEAD", math.random(0, 20)),
		[11] = Item("INVTYPE_FINGER", math.random(0, 10)),
		[12] = Item("INVTYPE_FINGER", math.random(0, 10)),
		[13] = Item("INVTYPE_TRINKET", math.random(0, 10)),
		[5] = math.random() < 0.3 and nil or Item("INVTYPE_CHEST", math.random(0, 25)),
	}, { dualWield = math.random() < 0.5, hands = ({ "ANY", "ONE", "TWO" })[math.random(1, 3)] })
	if math.random() < 0.5 then
		snap.slots[16] = Item("INVTYPE_2HWEAPON", math.random(5, 40))
	else
		snap.slots[16] = Item("INVTYPE_WEAPON", math.random(0, 20))
		snap.slots[17] = Item("INVTYPE_SHIELD", math.random(0, 15))
	end
	local offers = {}
	for i = 1, math.random(3, 9) do
		local loc = LOCS[math.random(1, #LOCS)]
		local unique = loc == "INVTYPE_FINGER" and math.random() < 0.3
		offers[i] = Item(loc, math.random(0, 40), { buyout = math.random(1, 200), sell = math.random(0, 60),
			unique = unique, itemID = unique and 9 or nil })
		if not unique then offers[i].itemID = 5000 + i end
	end
	local maxB = math.random(20, 600)
	local maxN = math.random() < 0.5 and math.random(0, 400) or nil
	local plan = P.Build(offers, snap, maxB, maxN)
	local chosen = P.Choose(plan)
	local brute = BruteForce(snap, offers, maxB, maxN)
	planRuns = planRuns + 1
	-- The set chosen must be what it says it is.
	local b, n = 0, 0
	for _, a in ipairs(chosen.items) do b = b + a.offer.buyout; n = n + R.Net(a.offer.buyout, a.offer.sell) end
	local ok = Near(chosen.g, brute) and b == chosen.b and n == chosen.n and b <= maxB and (not maxN or n <= maxN)
	if not ok then
		planFails = planFails + 1
		if planFails <= 3 then
			print(("plan trial %d: plan %.2f (b %d n %d), brute %.2f, maxB %d maxN %s"):format(
				trial, chosen.g, chosen.b, chosen.n, brute, maxB, tostring(maxN)))
		end
	end
	-- A smaller budget picks another rung of the same ladder.
	if not maxN then
		local smaller = math.random(0, maxB)
		local rung = P.Choose(plan, smaller)
		local brute2 = BruteForce(snap, offers, smaller, nil)
		if not Near(rung.g, brute2) then
			planFails = planFails + 1
			if planFails <= 3 then print(("ladder trial %d: %.2f vs %.2f"):format(trial, rung.g, brute2)) end
		end
	end
end
Check(planFails == 0, ("plan matches brute force (%d of %d failed)"):format(planFails, planRuns))

-- A stronger, cheaper one-hander doesn't drop a shield: the best pair is the one-hander in the
-- main hand beside the shield (36 + 17), not the one-hander in the off hand alone (40).
do
	local snap = Snap({ [16] = Item("INVTYPE_WEAPON", 4), [17] = Item("INVTYPE_SHIELD", 0) }, { dualWield = true })
	local offers = { Item("INVTYPE_SHIELD", 17, { buyout = 82 }), Item("INVTYPE_WEAPON", 40, { buyout = 8 }) }
	local chosen = P.Choose(P.Build(offers, snap, 117, nil))
	Check(Near(chosen.g, 53) and #chosen.items == 2, "one-hander and shield together: " .. chosen.g)
end

---------------------------------------------------------------------------------------------
-- Plan: simulating the set
---------------------------------------------------------------------------------------------

-- A whole snapshot's worth when points add up: the simulation must then find the best set.
local function Sum(snap)
	local total = 0
	for _, it in pairs(snap.slots) do total = total + (it.score or 0) end
	return total
end

local simFails = 0
for trial = 1, 200 do
	local snap = Snap({
		[1] = Item("INVTYPE_HEAD", math.random(0, 20)),
		[11] = Item("INVTYPE_FINGER", math.random(0, 10)),
		[12] = Item("INVTYPE_FINGER", math.random(0, 10)),
		[13] = Item("INVTYPE_TRINKET", math.random(0, 10)),
		[16] = Item("INVTYPE_WEAPON", math.random(0, 20)),
		[17] = Item("INVTYPE_SHIELD", math.random(0, 15)),
	}, { dualWield = math.random() < 0.5 })
	local offers = {}
	for i = 1, math.random(3, 9) do
		local loc = LOCS[math.random(1, #LOCS)]
		offers[i] = Item(loc, math.random(0, 40), { buyout = math.random(1, 200), sell = math.random(0, 60), itemID = 6000 + i })
	end
	local maxB = math.random(20, 600)
	local maxN = math.random() < 0.5 and math.random(0, 400) or nil
	-- From nothing, and from the ladder's set.
	for _, from in ipairs({ "nothing", "ladder" }) do
		local start = from == "ladder" and P.Choose(P.Build(offers, snap, maxB, maxN)).items or nil
		local got = P.Refine(offers, snap, maxB, maxN, Sum, start)
		local brute = BruteForce(snap, offers, maxB, maxN)
		local b, n, g = 0, 0, 0
		for _, a in ipairs(got.items) do
			b = b + a.offer.buyout; n = n + R.Net(a.offer.buyout, a.offer.sell); g = g + a.gain
		end
		if not (Near(got.g, brute) and Near(g, got.g) and b == got.b and n == got.n and b <= maxB and (not maxN or n <= maxN)) then
			simFails = simFails + 1
			if simFails <= 3 then
				print(("sim trial %d from %s: %.2f (items add to %.2f), brute %.2f"):format(trial, from, got.g, g, brute))
			end
		end
	end
end
Check(simFails == 0, ("simulation finds the best set when points add up (%d failed)"):format(simFails))

-- A hit cap: hit counts in full up to 10, nothing past it. Two hit rings, each the best ring
-- alone, are worth less together than one of them with a plain ring.
do
	local function Capped(snap)
		local total, hit = 0, 0
		for _, it in pairs(snap.slots) do
			total = total + (it.score or 0) - (it.hit or 0)
			hit = hit + (it.hit or 0)
		end
		return total + math.min(hit, 10)
	end
	local snap = Snap({ [11] = Item("INVTYPE_FINGER", 0), [12] = Item("INVTYPE_FINGER", 0) })
	local hitA = Item("INVTYPE_FINGER", 12, { hit = 8, buyout = 10 })
	local hitB = Item("INVTYPE_FINGER", 12, { hit = 8, buyout = 10 })
	local plain = Item("INVTYPE_FINGER", 9, { buyout = 10 })
	local offers = { hitA, hitB, plain }
	local ladder = P.Choose(P.Build(offers, snap, 100, nil))
	Check(Near(ladder.g, 24), "the ladder adds the two hit rings up: " .. ladder.g)
	local got = P.Refine(offers, snap, 100, nil, Capped, ladder.items)
	local has = {}
	for _, a in ipairs(got.items) do has[a.offer] = true end
	-- hit A + hit B: 4 + 4 + 10 hit = 18; a hit ring + plain: 4 + 8 + 9 = 21
	Check(Near(got.g, 21) and has[plain] and #got.items == 2, "the simulation takes one hit ring and the plain one: " .. got.g)
	-- A helmet full of hit makes a hit ring worth less, across kinds.
	local helm = Item("INVTYPE_HEAD", 20, { hit = 10, buyout = 10 })
	local snap2 = Snap({ [1] = Item("INVTYPE_HEAD", 0), [11] = Item("INVTYPE_FINGER", 0), [12] = Item("INVTYPE_FINGER", 0) })
	local offers2 = { helm, hitA, plain }
	local got2 = P.Refine(offers2, snap2, 100, nil, Capped, P.Choose(P.Build(offers2, snap2, 100, nil)).items)
	-- helm 20 + plain 9 + hit ring 4 (its hit wasted) = 33
	Check(Near(got2.g, 33), "a hit ring beside a hit helmet counts its hit as nothing: " .. got2.g)
	-- A budget for one ring only.
	local got3 = P.Refine(offers, snap, 10, nil, Capped, P.Choose(P.Build(offers, snap, 100, nil), 10).items)
	Check(Near(got3.g, 12) and #got3.items == 1, "one ring for the budget of one")
	-- No answer from the scorer: nil, and the ladder's set is used.
	Check(P.Refine(offers, snap, 100, nil, function() return nil end, ladder.items) == nil, "no answer: nil")
end

---------------------------------------------------------------------------------------------
-- Consumables
---------------------------------------------------------------------------------------------

if K and io.open("tools/test-consumables.lua") then dofile("tools/test-consumables.lua")(K, Check) end

-- The generated data: a Well Fed buff gets its amount from the food's trigger aura, not its
-- own stand-in 1 (Goretusk Liver Pie: 3 Strength; Slitherskin Mackerel: 6 Attack Power).
if io.open("AuctionArmory/ConsumableData.lua") then
	Load("ConsumableData.lua")
	local D = ns.ConsumableData
	Check(D[724] and D[724].s.ITEM_MOD_STRENGTH_SHORT == 3, "Well Fed amount comes from the food (Strength)")
	Check(D[787] and D[787].s.ITEM_MOD_ATTACK_POWER_SHORT == 6, "Well Fed amount comes from the food (Attack Power)")
	-- An armor kit's enchantment: its armor (school 0) counts, and it lasts for good.
	Check(D[2304] and D[2304].s.RESISTANCE0_NAME == 8 and D[2304].s.ITEM_MOD_STAMINA_SHORT == 1, "Light Armor Kit: 8 Armor, 1 Stamina")
	Check(D[2304] and D[2304].d == nil, "an armor kit has no duration")
	-- How long: the well-fed buff, not the eating; an elixir's own.
	Check(D[724] and D[724].d == 900, "food lasts as long as its Well Fed buff (15 min)")
	Check(D[3390] and D[3390].d == 3600, "an elixir lasts its hour")
end

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
