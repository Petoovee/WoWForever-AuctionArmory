-- AuctionArmory: Results
-- Offers into rows: net cost, per point, picks, Top N, hide worse deals, the character's
-- filters, and the "left out" summary. Pure: no game calls.
--
-- An offer is a Compare item with what the auction house says about it:
--   { id, score, equipLoc, itemID, unique, classID, subClassID, reqLevel,
--     buyout = lowest buyout known (copper), sell = vendor price, priceKnown = verified,
--     usable = "now" | "later" | "untrained", ... }

local _, ns = ...
local R = {}
ns.Results = R

local Compare = ns.Compare

local WEAPON_CLASS, ARMOR_CLASS = 2, 4
-- Best value only counts items that give at least this share of the slot's best gain.
R.VALUE_SHARE = 0.25

-- The price every value judgement uses: the buyout minus what a vendor pays for the item
-- later, never below 0.
function R.Net(buyout, sell)
	return math.max(0, (buyout or 0) - (sell or 0))
end

-- Net cost per point of gain, rounded to the copper. Anything that costs something never
-- comes out as 0 (a fraction of a copper is 1c).
function R.PerPoint(net, gain)
	if not gain or gain <= 0 then return math.huge end
	if net <= 0 then return 0 end
	return math.max(1, math.floor(net / gain + 0.5))
end

-- The exact value, for ordering.
local function RawPerPoint(net, gain)
	if not gain or gain <= 0 then return math.huge end
	return net / gain
end

-- Names of the reasons an offer is left out, in the order they are judged.
R.REASONS = { "kind", "untrained", "armor", "level", "gain", "afford", "buyout", "worse", "top" }

-- Why the character's own filters leave the offer out, or nil when they don't.
--   opts.kindOffered(sub) -> bool, opts.heaviestArmor (subclass), opts.minLevel
local function CharacterReason(offer, opts)
	if offer.classID == WEAPON_CLASS and opts.kindOffered and not opts.kindOffered(offer.subClassID) then
		return offer.usable == "untrained" and "untrained" or "kind"
	end
	if offer.usable == "untrained" then return "untrained" end
	if opts.heaviestArmor and offer.classID == ARMOR_CLASS and offer.equipLoc ~= "INVTYPE_CLOAK"
		and offer.subClassID and offer.subClassID >= 1 and offer.subClassID <= 4
		and offer.subClassID < opts.heaviestArmor then
		return "armor"
	end
	if opts.minLevel and (offer.reqLevel or 0) < opts.minLevel then return "level" end
	return nil
end
R.CharacterReason = CharacterReason

-- The offers the character's own filters let through (Plan works on these).
function R.Eligible(offers, opts)
	local out = {}
	for _, offer in ipairs(offers) do
		if not offer.gone and not CharacterReason(offer, opts) then out[#out + 1] = offer end
	end
	return out
end

local function MakeRow(offer, p, gain)
	gain = gain or p.gain
	local net = R.Net(offer.buyout, offer.sell)
	return {
		offer = offer, slot = p.slot, group = p.group, base = p.base, gain = gain,
		pct = p.base > 0 and gain / p.base * 100 or nil,
		net = net, perPoint = R.PerPoint(net, gain), rawPerPoint = RawPerPoint(net, gain),
	}
end

-- The rows an offer gives: its best place, or for a one-hand weapon each hand it betters.
local function RowsFor(offer, snap)
	local placements = Compare.Placements(snap, offer)
	local rows = {}
	if Compare.GroupOf(offer.equipLoc) == "WEAPON" then
		for _, p in ipairs(placements) do
			if Compare.IsUpgrade(p) then rows[#rows + 1] = MakeRow(offer, p) end
		end
	else
		local best = Compare.Best(placements)
		if best and Compare.IsUpgrade(best) then rows[1] = MakeRow(offer, best) end
	end
	return rows
end

local function ByGain(a, b)
	if a.gain ~= b.gain then return a.gain > b.gain end
	if a.net ~= b.net then return a.net < b.net end
	return tostring(a.offer.id) < tostring(b.offer.id)
end

-- Best upgrade: the biggest gain. Best value: the lowest net cost per point among rows that
-- give at least a quarter of the best gain; equal per point goes by gain.
local function Picks(rows)
	if #rows == 0 then return nil, nil end
	local best = rows[1]
	for _, r in ipairs(rows) do
		if r.gain > best.gain then best = r end
	end
	local value
	for _, r in ipairs(rows) do
		if r.gain >= best.gain * R.VALUE_SHARE then
			if not value or r.rawPerPoint < value.rawPerPoint
				or (r.rawPerPoint == value.rawPerPoint and r.gain > value.gain) then
				value = r
			end
		end
	end
	return best, value
end

-- Builds what the Upgrades list shows.
--   offers  every offer of the scan
--   snap    the gear snapshot (Gear) of the character the list is for
--   opts    money, afford, topN, hideWorse, buyoutMax, minGain (percent),
--           kindOffered, heaviestArmor, minLevel,
--           set = { { offer, slot, gain }, ... } while the best set is shown
-- Returns { groups = { { id, rows, best, value, bestGain }, ... }, leftOut = { reason = n },
--   visible = { offer, ... } in display order }
function R.Build(offers, snap, opts)
	local leftOut = {}
	local function Out(reason, offer, seen)
		if seen[offer] then return end
		seen[offer] = true
		leftOut[reason] = (leftOut[reason] or 0) + 1
	end
	local seen = {}
	local byGroup = {}
	local inSet
	if opts.set then
		inSet = {}
		for _, a in ipairs(opts.set) do
			inSet[a.offer] = inSet[a.offer] or {}
			inSet[a.offer][a.slot] = a.gain
		end
	end

	for _, offer in ipairs(offers) do
		if not offer.gone then
			local rows = RowsFor(offer, snap)
			local reason = #rows > 0 and CharacterReason(offer, opts) or nil
			if reason then
				Out(reason, offer, seen)
			elseif inSet then
				local slots = inSet[offer]
				if slots then
					for _, p in ipairs(Compare.Placements(snap, offer)) do
						if slots[p.slot] then
							local row = MakeRow(offer, p, slots[p.slot])
							byGroup[row.group] = byGroup[row.group] or {}
							table.insert(byGroup[row.group], row)
						end
					end
				end
			else
				for _, row in ipairs(rows) do
					local why
					if opts.minGain and row.pct and row.pct < opts.minGain then
						why = "gain"
					elseif opts.afford and (offer.buyout or 0) > (opts.money or 0) then
						why = "afford"
					elseif opts.buyoutMax and (offer.buyout or 0) > opts.buyoutMax then
						why = "buyout"
					end
					if why then
						Out(why, offer, seen)
					else
						byGroup[row.group] = byGroup[row.group] or {}
						table.insert(byGroup[row.group], row)
					end
				end
			end
		end
	end

	local groups, visible, shown = {}, {}, {}
	for _, g in ipairs(Compare.GROUPS) do
		local rows = byGroup[g.id]
		if rows and #rows > 0 then
			table.sort(rows, ByGain)
			local best, value = Picks(rows)
			if best then
				best.pick = "upgrade"
				if value == best then best.pick = "both" elseif value then value.pick = "value" end
			end
			local kept = rows
			if not inSet and opts.hideWorse then
				kept = {}
				local minAbove = math.huge
				local i = 1
				while i <= #rows do
					-- Rows of equal gain are judged against the stronger ones together.
					local j = i
					while j + 1 <= #rows and rows[j + 1].gain == rows[i].gain do j = j + 1 end
					local lowest = math.huge
					for k = i, j do
						local r = rows[k]
						if r.pick or r.rawPerPoint < minAbove then kept[#kept + 1] = r
						else Out("worse", r.offer, {}) end
						if r.rawPerPoint < lowest then lowest = r.rawPerPoint end
					end
					if lowest < minAbove then minAbove = lowest end
					i = j + 1
				end
			end
			if not inSet and opts.topN and opts.topN > 0 then
				local top = {}
				for i, r in ipairs(kept) do
					if i <= opts.topN or r.pick then top[#top + 1] = r
					else Out("top", r.offer, {}) end
				end
				kept = top
			end
			local bestGain = best and best.gain or 0
			for _, r in ipairs(kept) do
				r.meter = bestGain > 0 and r.gain / bestGain or 0
				if not shown[r.offer] then
					shown[r.offer] = true
					visible[#visible + 1] = r.offer
				end
			end
			groups[#groups + 1] = { id = g.id, rows = kept, best = best, value = value, bestGain = bestGain }
		end
	end
	return { groups = groups, leftOut = leftOut, visible = visible }
end
