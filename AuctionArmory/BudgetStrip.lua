-- AuctionArmory: BudgetStrip
-- The strip under the Upgrades list:
--   [x] Best set for [ 50 ]g [ 00 ]s   Net cost of [ 10 ]g [ 00 ]s   ... summary
-- Empty budget fields mean all the gold you have; empty net fields mean no limit. A net
-- limit at or above the budget does nothing and is shown dimmed. Typing waits for a pause
-- before the set is rebuilt with a net limit; leaving the field applies it at once. Buying
-- lowers the budget by the buyout and the net limit by the net cost. While the set is shown
-- the list holds only the set.
-- With "Simulate the best set" on (Settings) and a scorer that can value a whole outfit (Gear
-- Judge), the set is the best outfit by simulation (Plan.Refine): every slot keeps what is
-- worn or takes an offer, and outfits are scored whole.

local _, ns = ...
local BS = {}
ns.BudgetStrip = BS

local W = ns.Widgets

local strip, tick, budgetField, netField, netLabel, summary
local cache = { sig = nil, plan = nil, simKey = nil, sim = nil }
local lastSet

function BS.Shown() return ns.db and ns.db.budget.on or false end

local function Changed() ns.Send("BUDGET_CHANGED") end

-- The net limit that applies: nil when none, or when it is at or above the budget.
local function NetLimit(budget)
	local net = ns.db.budget.net
	if not net then return nil end
	if net >= budget then return nil end
	return net
end

local function UpdateDim()
	if not strip then return end
	local b = ns.db.budget
	local budget = b.buyout or GetMoney()
	netField:SetDim(not b.on or (b.net ~= nil and b.net >= budget))
	budgetField:SetDim(not b.on)
	W.SetColor(netLabel, b.on and "text" or "dim")
end

-- The plan's signature: rebuilt only when what it depends on changed.
local function Signature(offers, snap, maxB, maxN)
	local parts = { tostring(snap), maxB, tostring(maxN) }
	for _, o in ipairs(offers) do
		parts[#parts + 1] = o.id .. "=" .. (o.buyout or 0) .. (o.gone and "x" or "")
	end
	return table.concat(parts, ",")
end

-- Is the set simulated? The setting is on and the scorer can value a whole outfit.
function BS.Simulated()
	return ns.db and ns.db.budget.simulate and ns.Scorer.Has("GearValue") or false
end

-- What a whole snapshot is worth on the scale, by the scorer: nil when it can't say.
local function OutfitValue(scale)
	return function(snap)
		local links = {}
		for slot, item in pairs(snap.slots) do links[slot] = item.link end
		return ns.Scorer.GearValue(links, scale)
	end
end

-- The best set from the eligible offers: { { offer, slot, gain }, ... }.
function BS.Set(offers, snap, scale)
	local b = ns.db.budget
	local money = GetMoney()
	local budget = math.min(b.buyout or money, money)
	local maxN = NetLimit(budget)
	local sig = Signature(offers, snap, money, maxN)
	if sig ~= cache.sig then
		cache.sig = sig
		cache.plan = ns.Plan.Build(offers, snap, money, maxN)
	end
	local chosen = ns.Plan.Choose(cache.plan, budget, maxN)
	if BS.Simulated() and scale then
		local key = sig .. "|" .. budget .. "|" .. tostring(scale)
		if key ~= cache.simKey then
			cache.simKey = key
			cache.sim = ns.Plan.Refine(offers, snap, budget, maxN, OutfitValue(scale), chosen.items)
		end
		-- No answer from the scorer: the set adds items' points up.
		chosen = cache.sim or chosen
	end
	lastSet = chosen
	if summary then
		if #chosen.items == 0 then
			summary:SetText("Nothing fits.")
		else
			summary:SetText(("%d item%s, +%s points for %s (net %s)"):format(#chosen.items,
				#chosen.items == 1 and "" or "s", ns.Num(chosen.g), W.Money(chosen.b), W.Money(chosen.n)))
		end
	end
	return chosen.items
end

function BS.LastSet() return lastSet end

local NetTyped = ns.Debounce(0.4, Changed)

function BS.Create(parent)
	strip = CreateFrame("Frame", nil, parent)
	strip:SetPoint("BOTTOMLEFT", 10, 10)
	strip:SetPoint("BOTTOMRIGHT", -10, 10)
	strip:SetHeight(26)

	tick = W.Tick(strip, "Best set for", function(on)
		ns.db.budget.on = on
		UpdateDim()
		if not on then summary:SetText("") end
		Changed()
	end)
	tick:SetPoint("LEFT", 2, 0)
	tick.tip = "The set of upgrades that, bought together, adds the most points for no more than this."

	budgetField = W.MoneyField(strip, function(c)
		ns.db.budget.buyout = c
		if c then tick:SetChecked(true); ns.db.budget.on = true end
		UpdateDim()
		Changed()
	end)
	budgetField:SetPoint("LEFT", tick.label, "RIGHT", 8, 0)

	netLabel = W.Text(strip, 12)
	netLabel:SetText("Net cost of")
	netLabel:SetPoint("LEFT", budgetField, "RIGHT", 12, 0)

	netField = W.MoneyField(strip, function(c)
		ns.db.budget.net = c
		UpdateDim()
		NetTyped()
	end, function(c)
		ns.db.budget.net = c
		UpdateDim()
		NetTyped.now()
	end)
	netField:SetPoint("LEFT", netLabel, "RIGHT", 8, 0)

	summary = W.Text(strip, 12, "amber")
	summary:SetPoint("LEFT", netField, "RIGHT", 12, 0)
	summary:SetPoint("RIGHT", strip, "RIGHT", -4, 0)

	strip:SetScript("OnShow", function()
		local b = ns.db.budget
		tick:SetChecked(b.on)
		budgetField:SetCopper(b.buyout)
		netField:SetCopper(b.net)
		UpdateDim()
	end)
end

-- Buying lowers the budget by the buyout and the net limit by the net cost.
ns.Listen("PURCHASED", function(offer, gear)
	if not gear or not BS.Shown() or not offer.buyout then return end
	local b = ns.db.budget
	if b.buyout then b.buyout = math.max(0, b.buyout - offer.buyout) end
	if b.net then b.net = math.max(0, b.net - ns.Results.Net(offer.buyout, offer.sell)) end
	if strip and strip:IsVisible() then
		budgetField:SetCopper(b.buyout)
		netField:SetCopper(b.net)
		UpdateDim()
	end
	Changed()
end)

ns.On("PLAYER_MONEY", function() UpdateDim() end)
