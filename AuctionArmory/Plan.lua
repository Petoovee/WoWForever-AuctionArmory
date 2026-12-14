-- AuctionArmory: Plan
-- The best set for a budget: the set of offers that, bought together, adds the most points
-- for no more than the budget (buyout), and no more than the net-cost limit when one is
-- given. Exact, not greedy. Pure: no game calls.
--
--   Without a net limit: a "ladder" over (buyout, gain), built once for all the gold there
--   is, so another budget just picks another rung.
--   With a net limit: a front over (buyout, net, gain), no thinning.
--   With a scorer whose points don't add up, and the setting on: P.Simulate, which scores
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
-- compare(d, o), optional: 1 when d is stronger than o, 0 when as strong, nil otherwise; by
-- score unless given.
local function ByScore(d, o)
	local a, b = d.score or 0, o.score or 0
	if a > b then return 1 end
	if a == b then return 0 end
	return nil
end

local function Prune(snap, offers, useNet, compare)
	compare = compare or ByScore
	local roles = {}
	for i, o in ipairs(offers) do
		local set, n = Role(snap, o)
		roles[i] = { set = set, n = n }
	end
	local kept = {}
	for i, o in ipairs(offers) do
		local need = roles[i].n
		local count, uniqueSeen = 0, {}
		if need > 0 then
			for j, d in ipairs(offers) do
				local c = j ~= i and Covers(roles[j].set, roles[i].set) and compare(d, o) or nil
				if c and d.buyout <= o.buyout and (not useNet or Net(d) <= Net(o)) then
					local strictly = c > 0 or d.buyout < o.buyout or (useNet and Net(d) < Net(o))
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
local function Ways(snap, groupID, offers, maxB, maxN)
	local ways = {}
	local function Add(items)
		local b, n = 0, 0
		for _, it in ipairs(items) do
			b = b + it.buyout
			n = n + Net(it)
		end
		if b > maxB or (maxN and n > maxN) then return end
		local gain, assign = Compare.BestWay(snap, items)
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
-- With some scorers (Gear Judge) items change what other items are worth: hit past a cap
-- counts for less, a set bonus needs its pieces, a meta gem its colors. Such a scorer splits
-- an outfit's worth in two: points that add up item by item, and what some totals across
-- the outfit are worth (total hit, pieces of each set, and so on). It says each item's part
-- of the totals (totalsFn), what a set of totals is worth (totalsValueFn), and what a whole
-- outfit is worth (valueFn): the outfit's worth less what its totals are worth adds up.
--
-- One choice is made per kind, as above: nothing, or one way to wear one or two of its
-- offers. A choice's own points are what it adds to the whole outfit less what its change
-- of the totals is worth. Two outfits with the same totals then differ by points that add
-- up, so the search goes kind by kind keeping, for each set of totals reached, the best
-- outfits at each price (as the ladder does). At the end each set of totals is worth what
-- the scorer says, and the best outfit wins: exact. The winner is scored whole once more,
-- and if that disagrees with the search's total the result says so.

-- More sets of totals than this: the search stops and says so.
P.MAX_STATES = 20000

-- The snapshot with the items put on, in order: { { item | offer, slot }, ... }.
local function Wear(snap, assign)
	for _, a in ipairs(assign) do
		local item = a.item or a.offer
		for _, p in ipairs(Compare.Placements(snap, item)) do
			if p.slot == a.slot then
				snap = Compare.Apply(snap, item, p)
				break
			end
		end
	end
	return snap
end

-- Every way to wear one, or two where the kind has room, of the items: each placement its
-- own way (putting a ring over one worn ring or the other are different outfits).
-- { { assign = { { item, slot }, ... }, after = snap, b, n }, ... }
local function AllWays(snap, groupID, items, maxB, maxN)
	local slots = Compare.GROUP_BY_ID[groupID].slots
	local out, seen = {}, {}
	local function Holds(s)
		local parts = {}
		for i, slot in ipairs(slots) do parts[i] = tostring(s.slots[slot] or "") end
		return table.concat(parts, "|")
	end
	local function Worn(s, item)
		for _, slot in ipairs(slots) do
			if s.slots[slot] == item then return true end
		end
		return false
	end
	local function Walk(s, order, i, assign, b, n)
		if i > #order then
			for _, it in ipairs(order) do
				if not Worn(s, it) then return end
			end
			local key = Holds(s)
			if seen[key] then return end
			seen[key] = true
			local copy = {}
			for k, a in ipairs(assign) do copy[k] = a end
			out[#out + 1] = { assign = copy, after = s, b = b, n = n }
			return
		end
		local item = order[i]
		for _, p in ipairs(Compare.Placements(s, item)) do
			assign[i] = { item = item, slot = p.slot }
			Walk(Compare.Apply(s, item, p), order, i + 1, assign, b, n)
			assign[i] = nil
		end
	end
	local function Add(list)
		local b, n = 0, 0
		for _, it in ipairs(list) do
			b = b + it.buyout
			n = n + Net(it)
		end
		if b > maxB or (maxN and n > maxN) then return end
		Walk(snap, list, 1, {}, b, n)
		if #list == 2 then Walk(snap, { list[2], list[1] }, 1, {}, b, n) end
	end
	for i = 1, #items do Add({ items[i] }) end
	if Compare.Capacity(groupID) >= 2 then
		for i = 1, #items do
			for j = i + 1, #items do
				local a, c = items[i], items[j]
				if not (a.unique and c.unique and a.itemID == c.itemID) then Add({ a, c }) end
			end
		end
	end
	return out
end

-- Totals: { [name] = number }, added name by name.
local function AddTotals(a, b, sign)
	local out = {}
	for k, v in pairs(a) do out[k] = v end
	for k, v in pairs(b) do out[k] = (out[k] or 0) + v * (sign or 1) end
	return out
end

-- The same text for the same totals ("" for none).
local function TotalsKey(t)
	local names = {}
	for k, v in pairs(t) do
		if math.abs(v) > 1e-9 then names[#names + 1] = k end
	end
	table.sort(names)
	for i, k in ipairs(names) do names[i] = k .. "=" .. string.format("%.4f", t[k]) end
	return table.concat(names, ";")
end

-- Every entry of a front with one of the ways (not the entry alone).
local function Extend(front, ways, maxB, maxN)
	local out = {}
	for _, f in ipairs(front) do
		for _, w in ipairs(ways) do
			local b, n = f.b + w.b, f.n + w.n
			if b <= maxB and (not maxN or n <= maxN) then
				out[#out + 1] = { b = b, n = n, g = f.g + w.g, way = w, prev = f }
			end
		end
	end
	return out
end

-- The best outfit for a budget, by simulation.
--   offers         eligible offers (Results.Eligible)
--   snap           the gear snapshot
--   budget         the most buyout the set may cost
--   netLimit       the net-cost limit, or nil
--   valueFn        valueFn(snap): what the whole snapshot is worth
--   totalsFn       totalsFn(item, slot): the item's part of the totals in that slot
--   totalsValueFn  totalsValueFn(totals): what the totals are worth
--   step           step(done, kinds), optional: called as the search goes (to pause it
--                  between frames)
--   extra          more offers, optional: ones that aren't upgrades alone. Only those with a
--                  part of the totals (two set pieces each worse than what is worn can be
--                  better together) and those for the hands (a one-hander and a shield can
--                  beat a worn two-hander together) are tried; the others never help.
-- Each function answers nil when the scorer can't say. Returns what P.Choose returns, each
-- item's gain being what it adds when the set's items are put on in order, plus mismatch
-- (the whole outfit's score less the search's total, when they disagree). { tooMany = true }
-- past P.MAX_STATES sets of totals. nil when the scorer gave no answer.
function P.Simulate(offers, snap, budget, netLimit, valueFn, totalsFn, totalsValueFn, step, extra)
	snap = Compare.Normalize(snap)
	local useNet = netLimit ~= nil
	local Reduce = useNet and Front3 or Front2
	local failed = false
	local function Value(s)
		local v = valueFn(s)
		if type(v) ~= "number" then failed = true; return 0 end
		return v
	end
	local totalsMemo = {}
	local function TotalsOf(item, slot)
		local bySlot = totalsMemo[item]
		if not bySlot then bySlot = {}; totalsMemo[item] = bySlot end
		local t = bySlot[slot]
		if t == nil then
			t = totalsFn(item, slot)
			if type(t) ~= "table" then failed = true; t = {} end
			bySlot[slot] = t
		end
		return t
	end

	local base = Value(snap)
	local t0 = {}
	for slot, item in pairs(snap.slots) do t0 = AddTotals(t0, TotalsOf(item, slot)) end
	local tv0 = totalsValueFn(t0)
	if failed or type(tv0) ~= "number" then return nil end
	-- What a change of the totals is worth.
	local shiftMemo = {}
	local function Shift(delta)
		local key = TotalsKey(delta)
		local v = shiftMemo[key]
		if v == nil then
			v = totalsValueFn(AddTotals(t0, delta))
			if type(v) ~= "number" then failed = true; v = tv0 end
			v = v - tv0
			shiftMemo[key] = v
		end
		return v, key
	end

	local byGroup, kinds, isExtra = {}, 0, {}
	local function Take(o)
		local groupID = Compare.GroupOf(o.equipLoc)
		if groupID and o.buyout and o.buyout <= budget and (not useNet or Net(o) <= netLimit) then
			if not byGroup[groupID] then kinds = kinds + 1 end
			byGroup[groupID] = byGroup[groupID] or {}
			table.insert(byGroup[groupID], o)
		end
	end
	for _, o in ipairs(offers) do Take(o) end
	for _, o in ipairs(extra or {}) do
		isExtra[o] = true
		Take(o)
	end

	-- For each set of totals reached (by its key): the totals, and the best outfits at each price.
	local states, done = { [""] = { delta = {}, front = NewFront() } }, 0
	local function Pause() if step then step(done, kinds) end end
	for _, g in ipairs(Compare.GROUPS) do
		local list = byGroup[g.id]
		if list then
			-- What each offer adds alone, and its part of the totals, in each slot it can take.
			local gainAt, keyAt, kept = {}, {}, {}
			for _, o in ipairs(list) do
				local at, keys, top, counts, own = {}, {}, nil, false, false
				for _, p in ipairs(Compare.Placements(snap, o)) do
					local v = Value(Compare.Apply(snap, o, p)) - base
					at[p.slot] = math.max(at[p.slot] or -math.huge, v)
					keys[p.slot] = TotalsKey(TotalsOf(o, p.slot))
					if keys[p.slot] ~= "" then own = true end
					local worn = snap.slots[p.slot]
					if keys[p.slot] ~= "" or (worn and TotalsKey(TotalsOf(worn, p.slot)) ~= "") then counts = true end
					if not top or v > top then top = v end
				end
				gainAt[o], keyAt[o] = at, keys
				Pause()
				-- One that loses points alone and changes no totals never helps (hands: it can
				-- still be half of a better pair). One that isn't an upgrade alone: only with a
				-- part of the totals, or for the hands.
				if isExtra[o] then
					if top and (own or g.id == "WEAPON") then kept[#kept + 1] = o end
				elseif top and (top > 0 or counts or g.id == "WEAPON") then
					kept[#kept + 1] = o
				end
			end
			if failed then return nil end
			-- Only offers with the same part of the totals stand in for each other.
			local function Stronger(d, o)
				local more = false
				for slot, v in pairs(gainAt[o]) do
					local w = gainAt[d][slot]
					if not w or keyAt[d][slot] ~= keyAt[o][slot] or w < v then return nil end
					if w > v then more = true end
				end
				return more and 1 or 0
			end
			-- Each way: its own points, and how it changes the totals.
			local plain, byDelta = {}, {}
			for _, w in ipairs(AllWays(snap, g.id, Prune(snap, kept, useNet, Stronger), budget, netLimit)) do
				local delta = {}
				for _, a in ipairs(w.assign) do delta = AddTotals(delta, TotalsOf(a.item, a.slot)) end
				for _, slot in ipairs(g.slots) do
					local was = snap.slots[slot]
					if was then
						local still = false
						for _, s2 in ipairs(g.slots) do
							if w.after.slots[s2] == was then still = true end
						end
						if not still then delta = AddTotals(delta, TotalsOf(was, slot), -1) end
					end
				end
				local shift, key = Shift(delta)
				w.g = Value(w.after) - base - shift
				Pause()
				if key == "" then
					if w.g > 0 then plain[#plain + 1] = w end
				else
					byDelta[key] = byDelta[key] or { delta = delta }
					table.insert(byDelta[key], w)
				end
			end
			if failed then return nil end
			plain = Reduce(plain)
			for key, ways in pairs(byDelta) do
				local delta = ways.delta
				byDelta[key] = Reduce(ways)
				byDelta[key].delta = delta
			end

			-- Every set of totals so far, with nothing of this kind, a plain way, or a way that
			-- changes the totals.
			local nextStates = {}
			local function Put(key, delta, entries)
				local st = nextStates[key]
				if not st then
					st = { delta = delta, entries = {} }
					nextStates[key] = st
				end
				for _, e in ipairs(entries) do st.entries[#st.entries + 1] = e end
			end
			for key, st in pairs(states) do
				Put(key, st.delta, AddWays(st.front, plain, budget, netLimit, Reduce))
				for _, ways in pairs(byDelta) do
					local delta = AddTotals(st.delta, ways.delta)
					Put(TotalsKey(delta), delta, Extend(st.front, ways, budget, netLimit))
				end
				Pause()
			end
			states = {}
			local count = 0
			for key, st in pairs(nextStates) do
				local front = Reduce(st.entries)
				if #front > 0 then
					states[key] = { delta = st.delta, front = front }
					count = count + 1
				end
			end
			if count > P.MAX_STATES then return { tooMany = true } end
			done = done + 1
			Pause()
		end
	end

	-- The best: what its totals are worth plus its own points.
	local best
	for _, st in pairs(states) do
		local shift = Shift(st.delta)
		for _, e in ipairs(st.front) do
			local total = shift + e.g
			if not best or total > best.total + 1e-9 or (math.abs(total - best.total) <= 1e-9 and e.b < best.e.b) then
				best = { total = total, e = e }
			end
		end
	end
	if failed then return nil end

	-- The set, in the game's slot order, each item's gain what it adds put on in that order.
	local assign = {}
	local e = best.e
	while e and e.way do
		for _, a in ipairs(e.way.assign) do assign[#assign + 1] = a end
		e = e.prev
	end
	local rank = {}
	for i, g in ipairs(Compare.GROUPS) do rank[g.id] = i end
	for i, a in ipairs(assign) do a.order = i end
	table.sort(assign, function(x, y)
		local gx, gy = rank[Compare.GroupOf(x.item.equipLoc)], rank[Compare.GroupOf(y.item.equipLoc)]
		if gx ~= gy then return gx < gy end
		return x.order < y.order
	end)
	local out = { b = 0, n = 0, g = 0, items = {} }
	local s, last = snap, base
	for _, a in ipairs(assign) do
		s = Wear(s, { a })
		local v = Value(s)
		out.items[#out.items + 1] = { offer = a.item, slot = a.slot, gain = v - last }
		last = v
		out.b = out.b + a.item.buyout
		out.n = out.n + Net(a.item)
	end
	out.g = last - base
	if failed then return nil end
	if math.abs(out.g - best.total) > 1e-6 then out.mismatch = out.g - best.total end
	return out
end
