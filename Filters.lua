-- AuctionArmory: Filters
-- The Filters dropdown and its menu, for both tabs. The menu stays open while you tick.
-- The names of the active filters are listed beside the field.
--   Upgrades, the buyer's (account): afford, Top N, hide worse deals.
--   Upgrades, the character's (on its card, so they follow the character whoever shops
--   for it): buyout up to, best armor type, upgrade at least N %, gear at most N levels
--   below, how the hands are filled, which weapon kinds (per scale).
--   Consumables (account): afford, best for me, everything I can use.
-- Number fields: typing a number ticks the box; unticking keeps the number, dimmed.

local _, ns = ...
local F = {}
ns.Filters = F

local W = ns.Widgets

local function Changed() ns.Send("FILTERS_CHANGED") end

local HANDS = {
	{ "ANY", "Any way" },
	{ "TWO", "A two-hander" },
	{ "ONE", "One hand and the off hand" },
}

local function WeaponWord(sub)
	return C_Item.GetItemSubClassInfo(ns.Roster.WEAPON_CLASS, sub) or ("Weapon " .. sub)
end

-- The Upgrades tab's menu. ctx: { card, scale, setShown }
function F.BuildUpgrades(menu, ctx)
	local u = ns.db.upgrades
	local card = ctx.card
	local dimPrice = ctx.setShown
	local tip = dimPrice and "Greyed out while the best set is shown." or nil

	menu:Heading("Shopping")
	menu:Tick("Only what I can afford", u.afford, function(on) u.afford = on; Changed() end,
		{ dim = dimPrice, tip = tip })
	menu:NumberTick("Top", u.topOn, u.topN, function(on, n)
		u.topOn = on
		if n and n > 0 then u.topN = n end
		Changed()
	end, "per slot")
	if dimPrice then menu.entries[menu.used].tick:SetDim(true) end
	menu:Tick("Hide worse deals", u.hideWorse, function(on) u.hideWorse = on; Changed() end,
		{ dim = dimPrice, tip = "A row stays only if its net cost per point is lower than that of everything stronger." })

	if not card then return end
	local f = card.filters
	menu:Gap()
	menu:Heading(card.name or card.key)
	local e = menu:MoneyTick("Buyout up to", f.buyoutOn, f.buyout, function(on, c)
		f.buyoutOn = on
		if c then f.buyout = c end
		Changed()
	end)
	if dimPrice then e.tick:SetDim(true) end
	menu:Tick("Best armor type for the class", f.bestArmor, function(on) f.bestArmor = on; Changed() end,
		{ tip = "Only the heaviest armor the character has learned." })
	menu:NumberTick("Upgrade at least", f.minGainOn, f.minGain, function(on, n)
		f.minGainOn = on
		if n then f.minGain = n end
		Changed()
	end, "%")
	menu:NumberTick("Gear at most", f.levelsOn, f.levels, function(on, n)
		f.levelsOn = on
		if n then f.levels = n end
		Changed()
	end, "levels below its own")

	menu:Gap()
	menu:Heading("Hands")
	for _, h in ipairs(HANDS) do
		menu:Choice(h[2], f.hands == h[1], function()
			f.hands = h[1]
			Changed()
			ns.Send("HANDS_CHANGED")
			if ctx.reopen then ctx.reopen() end
		end)
	end

	local kinds = ns.Roster.WeaponKinds(card)
	if #kinds > 0 then
		menu:Gap()
		menu:Heading("Weapons on " .. ns.Pawn.ScaleLabel(ctx.scale))
		for _, k in ipairs(kinds) do
			local label = WeaponWord(k.sub)
			if not k.learned then label = label .. " |cff8c8780(not trained yet)|r" end
			menu:Tick(label, ns.Roster.KindOffered(card, ctx.scale, k.sub), function(on)
				ns.Roster.SetKindOffered(card, ctx.scale, k.sub, on)
			end, { tip = not k.learned and "Tick it to see this kind; you'll train it." or nil })
		end
	end
end

-- The names of the active filters on the Upgrades tab.
function F.UpgradesActive(card, setShown)
	local u = ns.db.upgrades
	local out = {}
	if not setShown then
		if u.afford then out[#out + 1] = "Afford" end
		if u.topOn and u.topN then out[#out + 1] = "Top " .. u.topN end
		if u.hideWorse then out[#out + 1] = "Hide worse" end
	end
	if card then
		local f = card.filters
		if f.buyoutOn and f.buyout and not setShown then out[#out + 1] = "Up to " .. W.Money(f.buyout, 1, 10) end
		if f.bestArmor then out[#out + 1] = "Best armor" end
		if f.minGainOn and f.minGain then out[#out + 1] = "≥" .. f.minGain .. "%" end
		if f.levelsOn and f.levels then out[#out + 1] = "≤" .. f.levels .. " levels below" end
		if f.hands == "TWO" then out[#out + 1] = "Two-handers" elseif f.hands == "ONE" then out[#out + 1] = "One-handers" end
	end
	return table.concat(out, ", ")
end

-- The options Results takes from the filters.
function F.UpgradesOptions(card, scale, setShown)
	local u = ns.db.upgrades
	local f = card.filters
	return {
		money = GetMoney(),
		afford = not setShown and u.afford or false,
		topN = not setShown and u.topOn and u.topN or nil,
		hideWorse = not setShown and u.hideWorse or false,
		buyoutMax = not setShown and f.buyoutOn and f.buyout or nil,
		minGain = f.minGainOn and f.minGain or nil,
		minLevel = f.levelsOn and f.levels and math.max(1, (card.level or 1) - f.levels) or nil,
		heaviestArmor = f.bestArmor and ns.Roster.HeaviestArmor(card) or nil,
		kindOffered = function(sub) return ns.Roster.KindOffered(card, scale, sub) end,
	}
end

-- The Consumables tab's menu.
function F.BuildConsumables(menu)
	local c = ns.db.consumables
	menu:Heading("Consumables")
	menu:Tick("Only what I can afford", c.afford, function(on) c.afford = on; Changed() end)
	menu:Tick("Best for me", c.best, function(on) c.best = on; Changed() end,
		{ tip = "One row per kind, its best, and nothing of no use." })
	menu:Tick("Everything I can use", c.all, function(on) c.all = on; Changed() end,
		{ tip = "Also what has no score: food, restoring potions, bandages, and what the data doesn't know." })
end

function F.ConsumablesActive()
	local c = ns.db.consumables
	local out = {}
	if c.afford then out[#out + 1] = "Afford" end
	if c.best then out[#out + 1] = "Best for me" end
	if c.all then out[#out + 1] = "Everything" end
	return table.concat(out, ", ")
end
