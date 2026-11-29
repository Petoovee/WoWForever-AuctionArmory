-- AuctionArmory: Plan
-- The best set for a budget: the set of offers that, bought together, adds the most points
-- for no more than the budget (buyout), and no more than the net-cost limit when one is
-- given. Exact, not greedy. Pure: no game calls.
--
--   Without a net limit: a "ladder" over (buyout, gain), built once for all the gold there
--   is, so another budget just picks another rung.
--   With a net limit: a front over (buyout, net, gain), no thinning.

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
-- and how many of them it could fill at once.
local function Role(snap, offer)
	local set, n = {}, 0
	for _, p in ipairs(Compare.Placements(snap, offer)) do
		if not set[p.slot] then
			set[p.slot] = true
			n = n + 1
		end
	end
	if Compare.IsTwoHand(offer.equipLoc) then
		set.two = true
		n = 1
	end
	return set, n
end

-- Can an offer of role a stand in for one of role b? A two-hander only for a two-hander.
local function Covers(a, b)
	if (a.two or false) ~= (b.two or false) then return false end
	for k in pairs(b) do
		if not a[k] then return false end
	end
	return true
end

-- Drops an offer up front when, for each slot the kind has room for, another offer is at
-- least as strong and costs no more (now, and in the end when there is a net limit).
local function Prune(snap, offers, useNet)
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
				if j ~= i and Covers(roles[j].set, roles[i].set)
					and d.score >= o.score and d.buyout <= o.buyout
					and (not useNet or Net(d) <= Net(o)) then
					local strictly = d.score > o.score or d.buyout < o.buyout or (useNet and Net(d) < Net(o))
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
	local front = { { b = 0, n = 0, g = 0 } }
	for _, g in ipairs(Compare.GROUPS) do
		local list = byGroup[g.id]
		if list then
			local ways = Reduce(Ways(snap, g.id, Prune(snap, list, useNet), maxB, maxN))
			if #ways > 0 then
				local nextFront = {}
				for _, f in ipairs(front) do
					nextFront[#nextFront + 1] = f
					for _, w in ipairs(ways) do
						local b, n = f.b + w.b, f.n + w.n
						if b <= maxB and (not useNet or n <= maxN) then
							nextFront[#nextFront + 1] = { b = b, n = n, g = f.g + w.g, way = w, prev = f }
						end
					end
				end
				front = Reduce(nextFront)
			end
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
		for _, a in ipairs(e.way.assign) do
			table.insert(out.items, 1, { offer = a.item, slot = a.slot, gain = a.gain })
		end
		e = e.prev
	end
	return out
end
