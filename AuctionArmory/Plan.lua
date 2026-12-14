-- AuctionArmory: Plan
-- The best set for a budget: the set of offers that, bought together, adds the most points
-- for no more than the budget (buyout), and no more than the net-cost limit when one is
-- given. Exact, not greedy. Pure: no game calls.
--
--   Without a net limit: a "ladder" over (buyout, gain), built once for all the gold there
--   is, so another budget just picks another rung.
--   With a net limit: a front over (buyout, net, gain), no thinning.
--   With a scorer whose points don't add up, and the setting on: P.Refine, which scores
--   whole outfits (see "Simulating the set" below).

local _, ns = ...
local P = {}
ns.Plan = P

local Compare = ns.Compare
local Results = ns.Results

local function Net(offer) return Results.Net(offer.buyout, offer.sell) end

---------------------------------------------------------------------------------------------
-- Pruning
---------------------------------------------------------------------------------------------

-- The slots an offer can take in the snapshot (whether or not it gains there), as a set,
-- and how many stronger offers it takes to drop it: as many as the kind has slots, since the
-- set may hold one other item of the kind beside it (a shield only goes in the off hand, but
-- a stronger one-hander there can be wanted in the main hand beside it). A two-hander is worn
-- alone: one. 0 when it can't be worn.
local function Role(snap, offer)
	local set, any = {}, false
	for _, p in ipairs(Compare.Placements(snap, offer)) do
		set[p.slot] = true
		any = true
	end
	if not any then return set, 0 end
	if Compare.IsTwoHand(offer.equipLoc) then
		set.two = true
		return set, 1
	end
	return set, Compare.Capacity(Compare.GroupOf(offer.equipLoc))
end

-- Can an offer of role a stand in for one of role b? A two-hander only for a two-hander.
local function Covers(a, b)
	if (a.two or false) ~= (b.two or false) then return false end
	for k in pairs(b) do
		if not a[k] then return false end
	end
	return true
end

-- Drops an offer up front when as many other offers as the kind has slots can go where it
-- goes, are at least as strong and cost no more (now, and in the end when there is a net
-- limit). A two-hander needs one.
-- strength(offer): how strong it is, its score unless given. slack: how many more than the
-- slots it must be beaten by (the simulation keeps a few spares, since two items of one kind
-- can be worth less together than apart).
local function Prune(snap, offers, useNet, strength, slack)
	strength = strength or function(o) return o.score or 0 end
	local power = {}
	for _, o in ipairs(offers) do power[o] = strength(o) end
	local roles = {}
	for i, o in ipairs(offers) do
		local set, n = Role(snap, o)
		roles[i] = { set = set, n = n }
	end
	local kept = {}
	for i, o in ipairs(offers) do
		local need = roles[i].n
		if slack and need >= 2 then need = need + slack end
		local count, uniqueSeen = 0, {}
		if need > 0 then
			for j, d in ipairs(offers) do
				if j ~= i and Covers(roles[j].set, roles[i].set)
					and power[d] >= power[o] and d.buyout <= o.buyout
					and (not useNet or Net(d) <= Net(o)) then
					local strictly = power[d] > power[o] or d.buyout < o.buyout or (useNet and Net(d) < Net(o))
					-- Equal ones: the earlier one stands.
					if strictly or j < i then
						if d.unique then
							if not uniqueSeen[d.itemID] then
								uniqueSeen[d.itemID] = true
								count = count + 1
							end
						else
							count = count + 1
						end
						if count >= need then break end
					end
				end
			end
		end
		if need > 0 and count < need then kept[#kept + 1] = o end
	end
	return kept
end

---------------------------------------------------------------------------------------------
-- Fronts
---------------------------------------------------------------------------------------------

-- 2-D: sorted by buyout, gain strictly rising.
local function Front2(entries)
	table.sort(entries, function(a, b)
		if a.b ~= b.b then return a.b < b.b end
		return a.g > b.g
	end)
	local out, top = {}, -math.huge
	for _, e in ipairs(entries) do
		if e.g > top then
			out[#out + 1] = e
			top = e.g
		end
	end
	return out
end

-- 3-D: an entry stays unless another has buyout <=, net <= and gain >=.
local function Front3(entries)
	table.sort(entries, function(a, b)
		if a.b ~= b.b then return a.b < b.b end
		if a.n ~= b.n then return a.n < b.n end
		return a.g > b.g
	end)
	-- The (net, gain) staircase of what is kept so far: net rising, gain rising.
	local ns_, gs = {}, {}
	local out = {}
	for _, e in ipairs(entries) do
		-- The best gain among kept entries with net <= e.n: the last step at or below e.n.
		local lo, hi = 1, #ns_
		local at = 0
		while lo <= hi do
			local mid = math.floor((lo + hi) / 2)
			if ns_[mid] <= e.n then at = mid; lo = mid + 1 else hi = mid - 1 end
		end
		if at == 0 or gs[at] < e.g then
			out[#out + 1] = e
			-- Insert (e.n, e.g); drop the steps it now covers (net >= e.n and gain <= e.g).
			local pos = at + 1
			local stop = pos
			while stop <= #ns_ and gs[stop] <= e.g do stop = stop + 1 end
			local newN, newG = {}, {}
			for k = 1, pos - 1 do newN[#newN + 1] = ns_[k]; newG[#newG + 1] = gs[k] end
			if at > 0 and ns_[at] == e.n then
				newN[#newN] = e.n; newG[#newG] = e.g
			else
				newN[#newN + 1] = e.n; newG[#newG + 1] = e.g
			end
			for k = stop, #ns_ do newN[#newN + 1] = ns_[k]; newG[#newG + 1] = gs[k] end
			ns_, gs = newN, newG
		end
	end
	return out
end

---------------------------------------------------------------------------------------------
-- Ways to wear one kind
---------------------------------------------------------------------------------------------

-- Every way to wear the group's offers: one, or two where the kind has room for two.
-- valueFn: as Compare.BestWay takes it (the simulation), or nil.
local function Ways(snap, groupID, offers, maxB, maxN, valueFn)
	local ways = {}
	local function Add(items)
		local b, n = 0, 0
		for _, it in ipairs(items) do
			b = b + it.buyout
			n = n + Net(it)
		end
		if b > maxB or (maxN and n > maxN) then return end
		local gain, assign = Compare.BestWay(snap, items, valueFn)
		if not gain or gain <= 0 then return end
		ways[#ways + 1] = { b = b, n = n, g = gain, assign = assign }
	end
	for i = 1, #offers do Add({ offers[i] }) end
	if Compare.Capacity(groupID) >= 2 then
		for i = 1, #offers do
			for j = i + 1, #offers do
				local a, c = offers[i], offers[j]
				if not (a.unique and c.unique and a.itemID == c.itemID) then Add({ a, c }) end
			end
		end
	end
	return ways
end

---------------------------------------------------------------------------------------------
-- Building and choosing
---------------------------------------------------------------------------------------------

local function NewFront() return { { b = 0, n = 0, g = 0 } } end

-- The front with one more kind: each entry alone, or with one of the kind's ways.
local function AddWays(front, ways, maxB, maxN, Reduce)
	if #ways == 0 then return front end
	local nextFront = {}
	for _, f in ipairs(front) do
		nextFront[#nextFront + 1] = f
		for _, w in ipairs(ways) do
			local b, n = f.b + w.b, f.n + w.n
			if b <= maxB and (not maxN or n <= maxN) then
				nextFront[#nextFront + 1] = { b = b, n = n, g = f.g + w.g, way = w, prev = f }
			end
		end
	end
	return Reduce(nextFront)
end

-- Builds the plan.
--   offers  eligible offers (Results.Eligible), each with buyout and sell
--   snap    the gear snapshot
--   maxB    the most buyout any set may cost (all the gold there is)
--   maxN    the net-cost limit, or nil
-- Returns a plan for P.Choose.
function P.Build(offers, snap, maxB, maxN)
	snap = Compare.Normalize(snap)
	local useNet = maxN ~= nil
	local byGroup = {}
	for _, o in ipairs(offers) do
		local groupID = Compare.GroupOf(o.equipLoc)
		if groupID and o.buyout and o.buyout <= maxB and (not useNet or Net(o) <= maxN) then
			-- Hands: an offer that gains nothing alone can still be half of a better pair.
			local keep
			if groupID == "WEAPON" then
				keep = (o.score or 0) > 0
			else
				local best = Compare.Best(Compare.Placements(snap, o))
				keep = best and best.gain > 0
			end
			if keep then
				byGroup[groupID] = byGroup[groupID] or {}
				table.insert(byGroup[groupID], o)
			end
		end
	end

	local Reduce = useNet and Front3 or Front2
	local front = NewFront()
	for _, g in ipairs(Compare.GROUPS) do
		local list = byGroup[g.id]
		if list then
			local ways = Reduce(Ways(snap, g.id, Prune(snap, list, useNet), maxB, maxN))
			front = AddWays(front, ways, maxB, maxN, Reduce)
		end
	end
	return { front = front, maxB = maxB, maxN = maxN }
end

-- The set for a budget: { b = buyout, n = net, g = gain, items = { { offer, slot, gain } } }.
-- budget nil means all the gold the plan was built for.
function P.Choose(plan, budget, netLimit)
	budget = budget or plan.maxB
	netLimit = netLimit or plan.maxN
	local best
	for _, e in ipairs(plan.front) do
		if e.b <= budget and (not netLimit or e.n <= netLimit) then
			if not best or e.g > best.g or (e.g == best.g and e.b < best.b) then best = e end
		end
	end
	local out = { b = 0, n = 0, g = 0, items = {} }
	if not best then return out end
	out.b, out.n, out.g = best.b, best.n, best.g
	local e = best
	while e and e.way do
		-- Back to front, so each way's items keep the order they were put on in.
		local assign = e.way.assign
		for k = #assign, 1, -1 do
			local a = assign[k]
			table.insert(out.items, 1, { offer = a.item, slot = a.slot, gain = a.gain })
		end
		e = e.prev
	end
	return out
end

---------------------------------------------------------------------------------------------
-- Simulating the set
---------------------------------------------------------------------------------------------
-- With some scorers (Gear Judge) an item's worth depends on the rest of the gear: hit past a
-- cap counts for less, a set bonus needs its pieces, a meta gem its colors. The ladder above
-- adds each item's gain as if it were bought alone. P.Refine looks for the best outfit
-- instead: each slot keeps what is worn or takes an offer, and an outfit is worth what the
-- scorer says the whole of it is worth.
--
-- Starting from the ladder's set, one round goes kind by kind: with the rest of the set
-- worn, every offer of that kind (and every pair, for rings, trinkets and hands) is scored
-- as a whole outfit, and the set is chosen again from those gains. Each new set is scored
-- whole, rounds go on until the set stops changing, and the best-scoring set is kept. Not
-- exact: a set bonus that pays only when two or more new pieces come together is found only
-- when one of them is worth having on its own.

local ROUNDS = 5
local SLACK = 2          -- spare offers kept per slot beyond plain pruning, for pairs

local SLOT_ORDER = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

-- A snapshot's gear as a key: what is worn where.
local function GearKey(snap)
	local parts = {}
	for i, slot in ipairs(SLOT_ORDER) do
		local it = snap.slots[slot]
		parts[i] = it and (it.link or tostring(it)) or ""
	end
	return table.concat(parts, "|")
end

-- The snapshot with the set's items put on, in order: { { offer, slot }, ... }.
local function Wear(snap, items)
	for _, a in ipairs(items) do
		for _, p in ipairs(Compare.Placements(snap, a.offer)) do
			if p.slot == a.slot then
				snap = Compare.Apply(snap, a.offer, p)
				break
			end
		end
	end
	return snap
end

local function SetKey(items)
	local parts = {}
	for i, a in ipairs(items) do parts[i] = tostring(a.offer) .. "@" .. a.slot end
	table.sort(parts)
	return table.concat(parts, ",")
end

-- The best outfit for a budget, by simulation.
--   offers    eligible offers (Results.Eligible)
--   snap      the gear snapshot
--   budget    the most buyout the set may cost
--   netLimit  the net-cost limit, or nil
--   valueFn   valueFn(snap): what the whole snapshot is worth; nil when the scorer can't say
--   start     the set to start from (P.Choose's items), or nil
-- Returns what P.Choose returns, each item's gain being what it adds when the set's items are
-- put on in order (so the gains add up to the set's), or nil when valueFn gave no answer.
function P.Refine(offers, snap, budget, netLimit, valueFn, start)
	snap = Compare.Normalize(snap)
	local useNet = netLimit ~= nil
	local Reduce = useNet and Front3 or Front2

	local memo, failed = {}, false
	local function Value(s)
		local key = GearKey(s)
		local v = memo[key]
		if v == nil then
			v = valueFn(s)
			if type(v) ~= "number" then
				failed = true
				v = 0
			end
			memo[key] = v
		end
		return v
	end

	local base = Value(snap)
	if failed then return nil end
	local function Worth(items) return Value(Wear(snap, items)) - base end

	local byGroup = {}
	for _, o in ipairs(offers) do
		local groupID = Compare.GroupOf(o.equipLoc)
		if groupID and o.buyout and o.buyout <= budget and (not useNet or Net(o) <= netLimit) then
			byGroup[groupID] = byGroup[groupID] or {}
			table.insert(byGroup[groupID], o)
		end
	end

	-- The set again, each kind judged with the rest of the set worn.
	local function Round(set)
		local front = NewFront()
		for _, g in ipairs(Compare.GROUPS) do
			local list = byGroup[g.id]
			if list then
				local others = {}
				for _, a in ipairs(set) do
					if Compare.GroupOf(a.offer.equipLoc) ~= g.id then others[#others + 1] = a end
				end
				local around = Wear(snap, others)
				local before = Value(around)
				-- An offer's strength here: the most it adds alone. Hands: one that adds
				-- nothing alone can still be half of a better pair.
				local power, kept = {}, {}
				for _, o in ipairs(list) do
					local best
					for _, p in ipairs(Compare.Placements(around, o)) do
						local v = Value(Compare.Apply(around, o, p)) - before
						if not best or v > best then best = v end
					end
					if best and (best > 0 or (g.id == "WEAPON" and (o.score or 0) > 0)) then
						power[o] = best
						kept[#kept + 1] = o
					end
				end
				local pruned = Prune(around, kept, useNet, function(o) return power[o] end, SLACK)
				front = AddWays(front, Reduce(Ways(around, g.id, pruned, budget, netLimit, Value)),
					budget, netLimit, Reduce)
			end
		end
		return P.Choose({ front = front, maxB = budget, maxN = netLimit }, budget, netLimit).items
	end

	local best = { items = {}, g = 0 }
	local function Consider(items)
		local g = Worth(items)
		if g > best.g + 1e-9 then best = { items = items, g = g } end
	end
	local set = start or {}
	Consider(set)
	local seen = { [SetKey(set)] = true }
	for _ = 1, ROUNDS do
		set = Round(set)
		local key = SetKey(set)
		if seen[key] then break end
		seen[key] = true
		Consider(set)
	end
	if failed then return nil end

	local out = { b = 0, n = 0, g = 0, items = {} }
	local s, last = snap, base
	for _, a in ipairs(best.items) do
		s = Wear(s, { a })
		local v = Value(s)
		out.items[#out.items + 1] = { offer = a.offer, slot = a.slot, gain = v - last }
		last = v
		out.b = out.b + a.offer.buyout
		out.n = out.n + Net(a.offer)
	end
	out.g = last - base
	return out
end
