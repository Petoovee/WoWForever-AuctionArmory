-- AuctionArmory: Gear
-- The gear snapshot: the played character's worn items (plus the ones bought here and not
-- put on yet) scored on a scale. Also an item's facts, read once from its link.

local _, ns = ...
local G = {}
ns.Gear = G

local GEAR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

-- What the client says about an item: nil while it is still loading.
--   { link, itemID, name, quality, icon, equipLoc, classID, subClassID, itemLevel,
--     reqLevel, sell, maxStack, unique }
function G.Facts(link)
	if not link then return nil end
	local itemID, _, _, equipLoc, icon, classID, subClassID = C_Item.GetItemInfoInstant(link)
	if not itemID then return nil end
	local name, _, quality, itemLevel, reqLevel, _, _, maxStack, _, _, sell = C_Item.GetItemInfo(link)
	if not name then
		ns.WhenItemLoaded(itemID)
		return nil
	end
	if C_Item.GetDetailedItemLevelInfo then
		itemLevel = C_Item.GetDetailedItemLevelInfo(link) or itemLevel
	end
	return {
		link = link, itemID = itemID, name = name, quality = quality or 1, icon = icon,
		equipLoc = equipLoc, classID = classID, subClassID = subClassID,
		itemLevel = itemLevel or 0, reqLevel = math.max(reqLevel or 1, 1), sell = sell or 0,   -- no requirement is level 1
		maxStack = maxStack or 1, unique = ns.Usable.IsUnique(link),
	}
end

-- A variant's item string, from its auction item key: the item with the bonus its suffix is
-- on (VariantData). The auction house gives no link for a variant. nil when not known.
function G.VariantString(itemID, suffix)
	local data = ns.VariantData
	if not (data and itemID and suffix and suffix ~= 0) then return nil end
	local tree = data.X[itemID]
	local bonus = tree and data.T[tree][suffix]
	if not bonus then return nil end
	return ("item:%d::::::::::::1:%d"):format(itemID, bonus)
end

-- The item scored on a scale, as Compare takes it. nil while loading.
function G.Item(link, scale)
	local facts = G.Facts(link)
	if not facts then return nil end
	local score = ns.Scorer.ItemValue(link, scale)
	if score == nil then return nil end
	facts.score = score
	return facts
end

---------------------------------------------------------------------------------------------
-- The snapshot
---------------------------------------------------------------------------------------------

local cache   -- { scale, hands, snap, missing }

local function Invalidate()
	cache = nil
	ns.Send("GEAR_CHANGED")
end

-- The snapshot of what the played character wears, scored on `scale`. `card` is its card.
-- Returns snap, missing (how many items are still loading; they score 0 until they arrive).
function G.Snapshot(card, scale)
	if not card or not scale then return nil, 0 end
	local hit = cache
	if hit and hit.scale == scale and hit.hands == card.filters.hands then return hit.snap, hit.missing end

	local slots, missing = {}, 0
	for _, slot in ipairs(GEAR_SLOTS) do
		local link = GetInventoryItemLink("player", slot)
		if link then
			local item = G.Item(link, scale)
			if item then
				slots[slot] = item
			else
				missing = missing + 1
				ns.WhenItemLoaded(link, function() Invalidate() end)
				local facts = G.Facts(link)
				slots[slot] = { link = link, itemID = ns.ItemID(link), score = 0,
					equipLoc = facts and facts.equipLoc or select(4, C_Item.GetItemInfoInstant(link)) }
			end
		end
	end
	local weapons = ns.Scorer.WeaponOptions(scale)
	local snap = {
		slots = slots,
		dualWield = card.dualWield and true or false,
		hands = card.filters.hands or "ANY",
		oneHand = weapons.oneHand, twoHand = weapons.twoHand,
	}
	snap = ns.Compare.Normalize(snap)

	-- Bought but not worn yet: counts as worn where it is an upgrade. One bought from the
	-- simulated best set counts as worn in the slot the set put it in, upgrade alone or not.
	for _, entry in ipairs(ns.Bought.Mine()) do
		local item = G.Item(entry.link, scale)
		if item then
			item.bought = entry
			local placements = ns.Compare.Placements(snap, item)
			local put
			if entry.slot then
				for _, p in ipairs(placements) do
					if p.slot == entry.slot then put = p end
				end
			end
			if not put then
				local best = ns.Compare.Best(placements)
				if best and ns.Compare.IsUpgrade(best) then put = best end
			end
			if put then snap = ns.Compare.Apply(snap, item, put) end
		else
			missing = missing + 1
			ns.WhenItemLoaded(entry.link, function() Invalidate() end)
		end
	end

	cache = { scale = scale, hands = card.filters.hands, snap = snap, missing = missing }
	return snap, missing
end

-- The worn item a row's item would replace, for the row tooltip: link or nil.
function G.Replaced(snap, slot)
	local item = snap and snap.slots[slot]
	return item and item.link
end

ns.Listen("CARD_CHANGED", function() Invalidate() end)
ns.Listen("SCALES_CHANGED", function() Invalidate() end)
ns.Listen("SCORER_READY", function() Invalidate() end)
ns.Listen("BOUGHT_CHANGED", function() Invalidate() end)
