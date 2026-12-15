-- AuctionArmory: BudgetStrip
-- The strip under the Upgrades list:
--   [x] Best set for [ 50 ]g [ 00 ]s   Net cost of [ 10 ]g [ 00 ]s   ... summary
-- The summary is one short line ("Simulated: +43 from 6 items for 4g 30s 63c"); hovering it
-- shows the rest (net cost, how the set was found, a mismatch).
-- Empty budget fields mean all the gold you have; empty net fields mean no limit. A net
-- limit at or above the budget does nothing and is shown dimmed. Typing waits for a pause
-- before the set is rebuilt with a net limit; leaving the field applies it at once. Buying
-- lowers the budget by the buyout and the net limit by the net cost. While the set is shown
-- the list holds only the set.
-- With "Simulate the best set" on (Settings, under Gear Judge) and a scorer that can value a
-- whole outfit and the totals that make it not add up (Gear Judge), the set is the best
-- outfit by simulation (Plan.Simulate). The search runs a slice a frame (ns.WorkUntil); until
-- it is done the summary says how far it is and the list shows the added-up set.

local _, ns = ...
local BS = {}
ns.BudgetStrip = BS

local W = ns.Widgets

local strip, tick, budgetField, netField, netLabel, summary, summaryHover
local summaryTip = {}   -- the summary's tooltip lines: { text, red }
local cache = { sig = nil, plan = nil, simKey = nil, sim = nil }
local lastSet
local job        -- the simulation running: { key, co, done, kinds, deadline }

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

-- Is the set simulated? The setting is on and the scorer can value a whole outfit and its
-- totals.
function BS.Simulated()
	local S = ns.Scorer
	return ns.db and ns.db.budget.simulate and S.Has("GearValue") and S.Has("Totals") and S.Has("TotalsValue") or false
end

-- What a whole snapshot is worth on the scale, by the scorer: nil when it can't say.
local function OutfitValue(scale)
	return function(snap)
		local links = {}
		for slot, item in pairs(snap.slots) do links[slot] = item.link end
		return ns.Scorer.GearValue(links, scale)
	end
end

local function Progress()
	if summary and job then
		summary:SetText(job.kinds and ("Simulating… %d of %d kinds"):format(job.done, job.kinds) or "Simulating…")
	end
end

-- Runs the simulation a slice a frame. When it is done the set is chosen again.
local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self)
	if not job then self:Hide() return end
	local started
	job.deadline, started = ns.WorkUntil()
	local ok, err = coroutine.resume(job.co)
	ns.WorkDone(started)
	if not ok then
		cache.sim = { failed = true }
		local handler = geterrorhandler and geterrorhandler()
		if handler then handler(err) end
	end
	if coroutine.status(job.co) == "dead" then
		job = nil
		self:Hide()
		Changed()
	else
		Progress()
	end
end)

local function StartJob(key, offers, extra, snap, budget, maxN, scale)
	local mine = { key = key, done = 0 }
	mine.co = coroutine.create(function()
		local result = ns.Plan.Simulate(offers, snap, budget, maxN, OutfitValue(scale),
			function(item, slot) return ns.Scorer.Totals(item.link, scale, slot) end,
			function(totals) return ns.Scorer.TotalsValue(totals, scale) end,
			function(done, kinds)
				mine.done, mine.kinds = done, kinds
				if debugprofilestop() > mine.deadline then coroutine.yield() end
			end, extra)
		-- A newer search took over: this one's answer is for something else.
		if job == mine then cache.sim = result or { failed = true } end
	end)
	job = mine
	driver:Show()
end

-- The best set from the eligible offers: { { offer, slot, gain }, ... }. more: eligible
-- offers that aren't upgrades alone, for the simulation (it tries the ones with hit, set
-- pieces and the like, and those for the hands).
function BS.Set(offers, snap, scale, more)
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
	-- How the set was found, for the summary: its first word and the tooltip's line.
	local note, how, red
	if BS.Simulated() and scale then
		local extra, listed = {}, {}
		for _, o in ipairs(offers) do listed[o] = true end
		local parts = { sig, budget, tostring(scale) }
		for _, o in ipairs(more or {}) do
			if not listed[o] and not o.gone then
				extra[#extra + 1] = o
				parts[#parts + 1] = o.id .. "=" .. (o.buyout or 0)
			end
		end
		local key = table.concat(parts, "|")
		if key ~= cache.simKey then
			cache.simKey, cache.sim = key, nil
			StartJob(key, offers, extra, snap, budget, maxN, scale)
		end
		local sim = cache.sim
		note = "Added up"
		if not sim then
			note = "running"
		elseif sim.tooMany then
			how = ("Added up: over %s different totals to try."):format(ns.Num(ns.Plan.MAX_STATES))
		elseif sim.failed then
			how = ("Added up: %s gave no answer."):format(ns.Scorer.Label())
		else
			chosen = sim
			note = "Simulated"
			how = ("Simulated: the best outfit, scored whole by %s."):format(ns.Scorer.Label())
			local d = sim.mismatch
			if d then
				red = ("Scored whole, the set is worth %s points %s than the search said: %s's split of the score doesn't add up."):format(
					ns.Num(math.abs(d)), d > 0 and "more" or "less", ns.Scorer.Label())
			end
		end
	elseif job then
		job = nil   -- the setting went off: the running search is dropped
	end
	how = how or "Added up: each item's gain as if it were bought alone."
	lastSet = chosen
	wipe(summaryTip)
	summaryTip[1] = { ("%d item%s, +%s points"):format(#chosen.items, #chosen.items == 1 and "" or "s", ns.Num(chosen.g)) }
	summaryTip[2] = { ("Buyout %s, net cost %s"):format(W.Money(chosen.b), W.Money(chosen.n)) }
	summaryTip[3] = { how }
	if red then summaryTip[4] = { red, true } end
	if summary then
		local lead = note and note ~= "running" and (note .. ": ") or ""
		local mark = red and " |cffff6060!|r" or ""
		if note == "running" then
			Progress()
		elseif #chosen.items == 0 then
			summary:SetText((lead ~= "" and lead .. "nothing fits" or "Nothing fits") .. mark)
		else
			summary:SetText(("%s+%s from %d item%s for %s"):format(lead, ns.Num(chosen.g), #chosen.items,
				#chosen.items == 1 and "" or "s", W.Money(chosen.b)) .. mark)
		end
	end
	return chosen.items
end

function BS.LastSet() return lastSet end

-- Where the simulated set shown puts the offer: its slot, or nil (not simulated, or not in it).
function BS.SimulatedSlot(offer)
	if not (lastSet and lastSet == cache.sim) then return nil end
	for _, a in ipairs(lastSet.items) do
		if a.offer == offer then return a.slot end
	end
	return nil
end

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
	-- Hovering the summary shows the rest.
	summaryHover = CreateFrame("Frame", nil, strip)
	summaryHover:SetPoint("TOPLEFT", summary, "TOPLEFT", 0, 4)
	summaryHover:SetPoint("BOTTOMRIGHT", summary, "BOTTOMRIGHT", 0, -4)
	summaryHover:EnableMouse(true)
	summaryHover:SetScript("OnEnter", function(self)
		if not summaryTip[1] or (summary:GetText() or "") == "" then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		for i, line in ipairs(summaryTip) do
			if i == 1 then
				GameTooltip:SetText(line[1], 1, 1, 1, 1, true)
			elseif line[2] then
				GameTooltip:AddLine(line[1], 1, 0.38, 0.38, true)
			else
				GameTooltip:AddLine(line[1], 0.85, 0.82, 0.75, true)
			end
		end
		GameTooltip:Show()
	end)
	summaryHover:SetScript("OnLeave", function() GameTooltip:Hide() end)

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
