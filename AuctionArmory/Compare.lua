-- AuctionArmory: Compare
-- Slot groups, hand rules, unique-equipped, gain and the noise floor.
-- Pure: it takes a scored item and a snapshot of the worn gear and calls no game function,
-- so it can be tested offline.
--
-- A snapshot:
--   { slots = { [slotID] = item }, dualWield = bool, hands = "TWO"|"ONE"|"ANY",
--     oneHand = bool, twoHand = bool }   -- the last two: the scale's weapon options
-- An item:
--   { score = number, equipLoc = "INVTYPE_...", itemID = number, unique = bool }
-- A placement:
--   { slot = slotID, group = groupID, base = what it replaces scores, gain = score - base,
--     pct = gain as percent of base (nil when base is 0), removes = slotID or nil }

local _, ns = ...
local C = {}
ns.Compare = C

local MAINHAND, OFFHAND = 16, 17
C.MAINHAND, C.OFFHAND = MAINHAND, OFFHAND

-- Slot groups in the game's order (the character window's).
local GROUPS = {
	{ id = "HEAD", slots = { 1 } },
	{ id = "NECK", slots = { 2 } },
	{ id = "SHOULDER", slots = { 3 } },
	{ id = "BACK", slots = { 15 } },
	{ id = "CHEST", slots = { 5 } },
	{ id = "WRIST", slots = { 9 } },
	{ id = "HANDS", slots = { 10 } },
	{ id = "WAIST", slots = { 6 } },
	{ id = "LEGS", slots = { 7 } },
	{ id = "FEET", slots = { 8 } },
	{ id = "FINGER", slots = { 11, 12 } },
	{ id = "TRINKET", slots = { 13, 14 } },
	{ id = "WEAPON", slots = { MAINHAND, OFFHAND } },
	{ id = "RANGED", slots = { 18 } },
}
C.GROUPS = GROUPS
local GROUP_BY_ID = {}
for i, g in ipairs(GROUPS) do
	g.order = i
	GROUP_BY_ID[g.id] = g
end
C.GROUP_BY_ID = GROUP_BY_ID

local GROUP_OF = {
	INVTYPE_HEAD = "HEAD", INVTYPE_NECK = "NECK", INVTYPE_SHOULDER = "SHOULDER",
	INVTYPE_CLOAK = "BACK", INVTYPE_CHEST = "CHEST", INVTYPE_ROBE = "CHEST",
	INVTYPE_WRIST = "WRIST", INVTYPE_HAND = "HANDS", INVTYPE_WAIST = "WAIST",
	INVTYPE_LEGS = "LEGS", INVTYPE_FEET = "FEET", INVTYPE_FINGER = "FINGER",
	INVTYPE_TRINKET = "TRINKET",
	INVTYPE_WEAPON = "WEAPON", INVTYPE_2HWEAPON = "WEAPON", INVTYPE_WEAPONMAINHAND = "WEAPON",
	INVTYPE_WEAPONOFFHAND = "WEAPON", INVTYPE_SHIELD = "WEAPON", INVTYPE_HOLDABLE = "WEAPON",
	INVTYPE_RANGED = "RANGED", INVTYPE_RANGEDRIGHT = "RANGED", INVTYPE_THROWN = "RANGED",
	INVTYPE_RELIC = "RANGED",
}

-- The group an item type goes in, or nil for one that isn't compared (shirt, tabard, bag).
function C.GroupOf(equipLoc)
	return GROUP_OF[equipLoc or ""]
end

function C.Handles(equipLoc) return GROUP_OF[equipLoc or ""] ~= nil end

local ONE_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true,
	INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }
local MAIN_OK = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }

function C.IsTwoHand(equipLoc) return equipLoc == "INVTYPE_2HWEAPON" end

-- Anything under a 0.5% gain is not an upgrade.
C.NOISE_FLOOR = 0.005

local function Score(item) return item and item.score or 0 end

-- What the hands hold, as the character says it will fill them: a character holding a
-- two-hander who says "ONE" has its hands judged without the two-hander.
function C.Normalize(snap)
	if snap.normalized then return snap end
	local mh = snap.slots[MAINHAND]
	if snap.hands == "ONE" and mh and C.IsTwoHand(mh.equipLoc) then
		local slots = {}
		for k, v in pairs(snap.slots) do slots[k] = v end
		slots[MAINHAND] = nil
		local copy = {}
		for k, v in pairs(snap) do copy[k] = v end
		copy.slots = slots
		snap = copy
	end
	snap.normalized = true
	return snap
end

local function Placement(item, slot, group, base, removes)
	local gain = Score(item) - base
	return { slot = slot, group = group, base = base, gain = gain,
		pct = base > 0 and gain / base * 100 or nil, removes = removes }
end

-- Every place the item can go in the snapshot, upgrade or not.
function C.Placements(snap, item)
	local out = {}
	local groupID = C.GroupOf(item.equipLoc)
	if not groupID then return out end
	snap = C.Normalize(snap)
	local slots = snap.slots
	local group = GROUP_BY_ID[groupID]

	if groupID == "WEAPON" then
		local loc = item.equipLoc
		local mh, oh = slots[MAINHAND], slots[OFFHAND]
		local mhTwo = mh and C.IsTwoHand(mh.equipLoc)
		local total = Score(mh) + Score(oh)
		if C.IsTwoHand(loc) then
			if snap.twoHand ~= false and snap.hands ~= "ONE" then
				out[#out + 1] = Placement(item, MAINHAND, groupID, total, oh and OFFHAND or nil)
			end
			return out
		end
		if not ONE_HAND[loc] or snap.oneHand == false or snap.hands == "TWO" then return out end
		-- The main hand. Beside a unique copy of itself in the off hand it can't go.
		if MAIN_OK[loc] and not (item.unique and oh and oh.itemID == item.itemID) then
			out[#out + 1] = Placement(item, MAINHAND, groupID, mhTwo and total or Score(mh))
		end
		-- The off hand: shields and held items always; weapons only for one that can dual wield.
		local offOK = loc == "INVTYPE_SHIELD" or loc == "INVTYPE_HOLDABLE"
			or ((loc == "INVTYPE_WEAPONOFFHAND" or loc == "INVTYPE_WEAPON") and snap.dualWield)
		if offOK and not (item.unique and mh and not mhTwo and mh.itemID == item.itemID) then
			if mhTwo then
				-- Something in the off hand puts the two-hander away.
				out[#out + 1] = Placement(item, OFFHAND, groupID, total, MAINHAND)
			else
				out[#out + 1] = Placement(item, OFFHAND, groupID, Score(oh))
			end
		end
		return out
	end

	local list = group.slots
	for i, slot in ipairs(list) do
		local other = list[3 - i] and slots[list[3 - i]]
		if #list == 1 or not (item.unique and other and other.itemID == item.itemID) then
			out[#out + 1] = Placement(item, slot, groupID, Score(slots[slot]))
		end
	end
	return out
end

-- Is a placement an upgrade? A gain above the noise floor.
function C.IsUpgrade(p)
	if not p or p.gain <= 0 then return false end
	if p.base > 0 and p.gain / p.base < C.NOISE_FLOOR then return false end
	return true
end

-- The placement with the biggest gain, or nil.
function C.Best(placements)
	local best
	for _, p in ipairs(placements) do
		if not best or p.gain > best.gain then best = p end
	end
	return best
end

-- The snapshot with the item put in place (a copy; the original stays as it was).
function C.Apply(snap, item, placement)
	snap = C.Normalize(snap)
	local slots = {}
	for k, v in pairs(snap.slots) do slots[k] = v end
	slots[placement.slot] = item
	if placement.removes then slots[placement.removes] = nil end
	if placement.slot == MAINHAND and C.IsTwoHand(item.equipLoc) then slots[OFFHAND] = nil end
	local copy = {}
	for k, v in pairs(snap) do copy[k] = v end
	copy.slots = slots
	return copy
end

-- What the group's slots score together.
function C.GroupScore(snap, groupID)
	local total = 0
	for _, slot in ipairs(GROUP_BY_ID[groupID].slots) do
		total = total + Score(snap.slots[slot])
	end
	return total
end

-- The best way to wear one or two items of one group together: the gain over the group as
-- it is, and where each goes ({ { item, slot, gain }, ... }, gain being what that item
-- adds in that order). nil when they can't all be worn at once.
-- valueFn(snap), optional: what a whole snapshot is worth, for a scorer whose points don't
-- simply add up (Plan's simulation). Without it the group's own scores are added.
function C.BestWay(snap, items, valueFn)
	snap = C.Normalize(snap)
	local groupID = C.GroupOf(items[1].equipLoc)
	local function Worth(s)
		if valueFn then return valueFn(s) end
		return C.GroupScore(s, groupID)
	end
	local before = Worth(snap)
	local bestGain, bestAssign

	local function Worn(s, item)
		for _, slot in ipairs(GROUP_BY_ID[groupID].slots) do
			if s.slots[slot] == item then return true end
		end
		return false
	end

	local function Try(order)
		local function Step(s, i, assign, last)
			if i > #order then
				for _, it in ipairs(order) do
					if not Worn(s, it) then return end
				end
				local gain = Worth(s) - before
				if not bestGain or gain > bestGain then
					bestGain = gain
					bestAssign = {}
					for k, a in ipairs(assign) do bestAssign[k] = a end
				end
				return
			end
			local item = order[i]
			for _, p in ipairs(C.Placements(s, item)) do
				local after = C.Apply(s, item, p)
				local worth = Worth(after)
				assign[i] = { item = item, slot = p.slot, gain = worth - last }
				Step(after, i + 1, assign, worth)
				assign[i] = nil
			end
		end
		Step(snap, 1, {}, before)
	end

	Try(items)
	if #items == 2 then Try({ items[2], items[1] }) end
	if not bestGain then return nil end
	return bestGain, bestAssign
end

-- How many items of a group can be worn at once.
function C.Capacity(groupID)
	return #GROUP_BY_ID[groupID].slots
end
