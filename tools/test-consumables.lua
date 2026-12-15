-- Offline tests of Consumables, run by tools/test.lua.
return function(K, Check)
	Check(K.KindText("Restores 70 to 90 health.") == K.KindText("Restores 700 to 900 health."), "kinds ignore numbers")
	Check(K.KindText("Restores 70 health.") ~= K.KindText("Restores 70 mana."), "kinds keep words")

	local data = {
		[1] = { s = { ITEM_MOD_AGILITY_SHORT = 25 } },               -- agility elixir
		[2] = { s = { ITEM_MOD_AGILITY_SHORT = 15 } },               -- a weaker one
		[3] = { s = { ITEM_MOD_INTELLECT_SHORT = 20 } },             -- worth nothing to a warrior
		[4] = { h = 500 },                                           -- healing potion
		[5] = { m = 600 },                                           -- mana potion
		[6] = { h = 800, f = true, s = { ITEM_MOD_SPIRIT_SHORT = 6 } },  -- food, spirit bonus
		[7] = { h = 1200, f = true, s = { ITEM_MOD_INTELLECT_SHORT = 6 } }, -- food, int bonus
		[8] = { h = 300 },                                           -- weaker healing potion
	}
	local weights = { ITEM_MOD_AGILITY_SHORT = 1, ITEM_MOD_INTELLECT_SHORT = 0, ITEM_MOD_SPIRIT_SHORT = 0 }
	local function value(stats)
		local total = 0
		for k, v in pairs(stats) do total = total + (weights[k] or 0) * v end
		return total
	end
	local function Row(id, sub, text, level)
		return { id = id, itemID = id, name = "item" .. id, subClassID = sub, useText = text, reqLevel = level or 1, minPrice = 100 }
	end
	local rows = {
		Row(1, 2, "Increases Agility by 25 for 1 hour.", 40),
		Row(2, 2, "Increases Agility by 15 for 1 hour.", 30),
		Row(3, 2, "Increases Intellect by 20 for 1 hour.", 40),
		Row(4, 1, "Restores 455 to 585 health.", 35),
		Row(5, 1, "Restores 700 to 900 mana.", 41),
		Row(6, 5, "Restores 874 health over 27 sec. Well fed: 6 Spirit.", 35),
		Row(7, 5, "Restores 1392 health over 27 sec. Well fed: 6 Intellect.", 45),
		Row(8, 1, "Restores 280 to 360 health.", 21),
		Row(9, 7, "Heals 1104 damage over 8 sec.", 0),
	}
	local base = { data = data, value = value, hasMana = false }
	local function Names(view)
		local out = {}
		for _, g in ipairs(view.groups) do
			for _, r in ipairs(g.rows) do out[#out + 1] = r.itemID end
		end
		return table.concat(out, ",")
	end
	local plain = K.Build(rows, base)
	Check(Names(plain) == "1,2", "by default only what has a score")
	local best = K.Build(rows, { data = data, value = value, hasMana = false, best = true })
	Check(Names(best) == "1", "best for me: one per kind")
	local all = K.Build(rows, { data = data, value = value, hasMana = false, all = true })
	-- Elixirs (scored) first; then potions (health before mana: mana is no use without mana
	-- -> useless last), food, bandages (unknown).
	Check(Names(all) == "1,2,3,4,8,5,7,6,9", "everything I can use, in order: " .. Names(all))
	local both = K.Build(rows, { data = data, value = value, hasMana = false, all = true, best = true })
	-- Both foods are plain food for a warrior: one kind, the higher level wins.
	Check(Names(both) == "1,4,7,9", "best and all: " .. Names(both))
	local afford = K.Build(rows, { data = data, value = value, all = true, afford = true, money = 50 })
	Check(#afford.groups == 0, "only what I can afford")

	-- A scope: weapon damage, valued on a worn weapon it fits; no use without one.
	local scope = { wd = 7, wm = 2 ^ 2 + 2 ^ 3 + 2 ^ 18 }
	local asked
	local function WithGun(damage, mask) asked = { damage, mask } return damage * 2 end
	local judged = K.Judge(Row(20, 14, "Attach a scope to a ranged weapon."), { data = { [20] = scope }, value = value,
		weaponValue = WithGun })
	Check(judged.class == "score" and judged.score == 14 and asked[1] == 7 and asked[2] == scope.wm, "a scope scores on a weapon it fits")
	local none = K.Judge(Row(20, 14, "Attach a scope to a ranged weapon."), { data = { [20] = scope }, value = value,
		weaponValue = function() return 0 end })
	Check(none.class == "useless", "a scope without a weapon it fits is no use")
end
