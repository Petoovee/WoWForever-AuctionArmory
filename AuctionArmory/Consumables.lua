-- AuctionArmory: Consumables
-- Kinds, values, order, best per kind, rows. Pure: no game calls; the score of a set of
-- stats comes in as a function (the scorer's, in the game).
--
-- A scan row (ConsumableScan):
--   { id, itemID, name, quality, icon, link, subClassID, reqLevel, minPrice, quantity,
--     useText, stack }
-- The data (ConsumableData) per item:
--   { s = { ITEM_MOD_..._SHORT = amount, ... },   -- what its effect adds
--     h = health restored, m = mana restored, f = true for food or drink with a bonus,
--     d = how long the stats last, in seconds (none: permanent),
--     wd = weapon damage it adds, wm = the weapon subclasses it goes on (bit n: subclass n) }

local _, ns = ...
local K = {}
ns.Consumables = K

-- The game's subcategories of Consumable, in the order the list shows them: Potions,
-- Elixirs, Flasks, Food & Drink, Bandages, Scrolls, then what goes on gear, then the rest.
local SUB_ORDER = { [1] = 1, [2] = 2, [3] = 3, [5] = 4, [7] = 5, [4] = 6, [6] = 7, [0] = 8, [8] = 9 }
K.SUB_ORDER = SUB_ORDER

local PLAIN_FOOD = "\1plain food"

-- Two consumables are of one kind when their effect text is the same but for the numbers.
function K.KindText(text)
	text = (text or ""):gsub("%d[%d,%.]*", "#")
	return text
end

-- The biggest number in the effect text (bandages ask for a skill, not a level).
local function BiggestNumber(text)
	local most = 0
	for n in (text or ""):gmatch("%d[%d,]*") do
		local v = tonumber((n:gsub(",", ""))) or 0
		if v > most then most = v end
	end
	return most
end

-- What one row is worth to the character.
--   ctx.data      the generated data
--   ctx.value     function(stats) -> score in the scorer's points, or nil
--   ctx.weaponValue  function(damage, mask) -> what that much more damage on the best worn
--                 weapon it fits is worth (0 when none fits), or nil
--   ctx.hasMana   does the character have mana
-- Returns { class = "score" | "restore" | "unknown" | "useless", score, health, mana, kind }
function K.Judge(row, ctx)
	local d = ctx.data and ctx.data[row.itemID]
	local out = { kind = K.KindText(row.useText), number = BiggestNumber(row.useText) }
	if not d then
		out.class = "unknown"
		return out
	end
	local score
	if d.s and next(d.s) then score = ctx.value(d.s) end
	-- A scope or a sharpening stone: more weapon damage, on a weapon it fits.
	if d.wd and ctx.weaponValue then
		local w = ctx.weaponValue(d.wd, d.wm)
		if w then score = (score or 0) + w end
	end
	local health = d.h or 0
	local mana = ctx.hasMana and (d.m or 0) or 0
	out.health, out.mana = health, mana
	if score and score > 0 then
		out.class, out.score = "score", score
	elseif health > 0 or mana > 0 then
		out.class = "restore"
		-- Food whose bonus is worth nothing counts as plain food, all in one kind.
		if d.f and health > 0 then out.kind = PLAIN_FOOD end
	else
		out.class = "useless"
		out.score = score
	end
	return out
end

local CLASS_ORDER = { score = 1, restore = 2, unknown = 3, useless = 4 }

-- The order within a subcategory, which doesn't depend on stock or price: what has a
-- score, highest first; then what restores, health before mana; then what the data doesn't
-- know, highest level first; then what is of no use.
local function Before(a, b)
	local ja, jb = a.judged, b.judged
	if ja.class ~= jb.class then return CLASS_ORDER[ja.class] < CLASS_ORDER[jb.class] end
	if ja.class == "score" then
		if ja.score ~= jb.score then return ja.score > jb.score end
	elseif ja.class == "restore" then
		local ha, hb = (ja.health or 0) > 0, (jb.health or 0) > 0
		if ha ~= hb then return ha end
		local va = ha and ja.health or ja.mana or 0
		local vb = hb and jb.health or jb.mana or 0
		if va ~= vb then return va > vb end
	end
	if (a.reqLevel or 0) ~= (b.reqLevel or 0) then return (a.reqLevel or 0) > (b.reqLevel or 0) end
	if ja.number ~= jb.number then return ja.number > jb.number end
	if a.name ~= b.name then return (a.name or "") < (b.name or "") end
	return tostring(a.id) < tostring(b.id)
end

-- Within a kind the best is the highest score; without one, the higher level asked for;
-- then the bigger number in the text.
local function Better(a, b)
	local sa, sb = a.judged.score or -1, b.judged.score or -1
	if a.judged.class == "score" or b.judged.class == "score" then
		if sa ~= sb then return sa > sb end
	end
	if a.judged.class == "restore" and b.judged.class == "restore" then
		local va = (a.judged.health or 0) + (a.judged.mana or 0)
		local vb = (b.judged.health or 0) + (b.judged.mana or 0)
		if va ~= vb then return va > vb end
	end
	if (a.reqLevel or 0) ~= (b.reqLevel or 0) then return (a.reqLevel or 0) > (b.reqLevel or 0) end
	if a.judged.number ~= b.judged.number then return a.judged.number > b.judged.number end
	return Before(a, b)
end

-- Builds the Consumables list.
--   rows  scan rows
--   ctx   data, value, hasMana, and the filters: afford (with money), best, all
-- Returns { groups = { { subClassID, rows }, ... }, leftOut = n }
function K.Build(rows, ctx)
	local kept, leftOut = {}, 0
	for _, row in ipairs(rows) do
		row.judged = K.Judge(row, ctx)
		local c = row.judged.class
		local show = c == "score" or (ctx.all and (c ~= "useless" or not ctx.best))
		if show and ctx.afford and (row.minPrice or 0) > (ctx.money or 0) then show = false end
		if show then kept[#kept + 1] = row else leftOut = leftOut + 1 end
	end

	-- "Best for me": one row per kind, its best.
	if ctx.best then
		local bestOf, order = {}, {}
		for _, row in ipairs(kept) do
			local key = (row.subClassID or 0) .. "\0" .. row.judged.kind
			local cur = bestOf[key]
			if not cur then
				bestOf[key] = row
				order[#order + 1] = key
			elseif Better(row, cur) then
				bestOf[key] = row
			end
		end
		local out = {}
		for _, key in ipairs(order) do out[#out + 1] = bestOf[key] end
		leftOut = leftOut + (#kept - #out)
		kept = out
	end

	local bySub = {}
	for _, row in ipairs(kept) do
		local sub = row.subClassID or 0
		bySub[sub] = bySub[sub] or { subClassID = sub, rows = {}, scored = false }
		table.insert(bySub[sub].rows, row)
		if row.judged.class == "score" then bySub[sub].scored = true end
	end
	local groups = {}
	for _, g in pairs(bySub) do
		table.sort(g.rows, Before)
		groups[#groups + 1] = g
	end
	-- Subcategories with something that has a score come first.
	table.sort(groups, function(a, b)
		if a.scored ~= b.scored then return a.scored end
		return (SUB_ORDER[a.subClassID] or 99) < (SUB_ORDER[b.subClassID] or 99)
	end)
	return { groups = groups, leftOut = leftOut }
end
