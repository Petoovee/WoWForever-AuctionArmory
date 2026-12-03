-- AuctionArmory_Selling: Selling
-- Hands the worth of gear over to AuctionArmory (AuctionArmory.RegisterSeller), which lists
-- the gear in the bags on its Sell tab, checks the auction house and posts. The contract is at
-- the top of AuctionArmory's Sell.lua.

local ADDON, ns = ...
local Model = ns.Model

local API = _G.AuctionArmory
if not API or not API.RegisterSeller then return end

-- The game's Enum.InventoryType numbers, from the slot names GetItemInfo gives.
local SLOTS = {
	INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4, INVTYPE_CHEST = 5,
	INVTYPE_WAIST = 6, INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10,
	INVTYPE_FINGER = 11, INVTYPE_TRINKET = 12, INVTYPE_WEAPON = 13, INVTYPE_SHIELD = 14,
	INVTYPE_RANGED = 15, INVTYPE_CLOAK = 16, INVTYPE_2HWEAPON = 17, INVTYPE_BAG = 18,
	INVTYPE_TABARD = 19, INVTYPE_ROBE = 20, INVTYPE_WEAPONMAINHAND = 21, INVTYPE_WEAPONOFFHAND = 22,
	INVTYPE_HOLDABLE = 23, INVTYPE_AMMO = 24, INVTYPE_THROWN = 25, INVTYPE_RANGEDRIGHT = 26,
	INVTYPE_QUIVER = 27, INVTYPE_RELIC = 28,
}

-- What the game says of the item, for items the data lacks; nil while it loads.
local function Game(id)
	local name, _, quality, level, req, _, _, _, equipLoc, _, vendor, classID, subClassID = C_Item.GetItemInfo(id)
	if not name then return nil end
	local slot = C_Item.GetItemInventoryTypeByID and C_Item.GetItemInventoryTypeByID(id) or SLOTS[equipLoc] or 0
	return { level = level or 0, req = req or 0, q = quality or 1, kind = (classID or 0) * 100 + (subClassID or 0),
		slot = slot, vendor = vendor or 0 }
end

local seller = { label = "History" }

-- The contract: see AuctionArmory's Sell.lua.
function seller.Worth(link)
	local id, bonuses = Model.ParseLink(link)
	if not id then return nil end
	local game
	if not Model.Item(id) then
		game = Game(id)
		if not game then return nil end   -- asked for: AuctionArmory tries again when it loads
	end
	return Model.Worth(id, bonuses, game)
end

function seller.Info()
	local d = ns.SellData
	if not d then return nil end
	return { from = d.from, to = d.to, house = d.house, region = d.region, houseName = d.houseName,
		err = d.M1 and d.M1.err, err0 = d.M0 and d.M0.err }
end

API.RegisterSeller(seller)
