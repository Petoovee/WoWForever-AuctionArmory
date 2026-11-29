-- AuctionArmory: Queue
-- The one auction-house request queue. The auction house takes one request at a time, so
-- everything that talks to the server goes through here: it waits its turn, respects the
-- throttle (AUCTION_HOUSE_THROTTLED_SYSTEM_READY), times out and retries.
--
-- A job:
--   { tag = "scan" | "price" | ..., send = function() end,   -- makes exactly one request
--     events = { EVENT = function(...) return done end },   -- done = true ends the job
--     timeout = seconds (default 10), retries = n (default 2),
--     fail = function(why) end }                            -- after the last retry

local _, ns = ...
local Q = {}
ns.Queue = Q

local AH = C_AuctionHouse
local jobs = {}
local current, timer
local held = false      -- a purchase in the four commodity steps holds the queue
local open = false
local ours = false      -- true while we are the ones sending

local Pump

local function Ready()
	if not open or held then return false end
	if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then return false end
	return true
end

local function Finish()
	if timer then timer:Cancel() end
	timer = nil
	current = nil
	C_Timer.After(0, Pump)
end

local function Send(job)
	current = job
	job.tries = (job.tries or 0) + 1
	job.disturbed = false
	ours = true
	local ok = ns.Safe(job.send)
	ours = false
	if not ok then
		Finish()
		return
	end
	if timer then timer:Cancel() end
	timer = C_Timer.NewTimer(job.timeout or 10, function()
		timer = nil
		if current ~= job then return end
		current = nil
		if job.tries <= (job.retries or 2) then
			table.insert(jobs, 1, job)
		elseif job.fail then
			ns.Safe(job.fail, "timeout")
		end
		Pump()
	end)
end

function Pump()
	if current or #jobs == 0 or not Ready() then return end
	Send(table.remove(jobs, 1))
end

-- Adds a job; at the front when `urgent`.
function Q.Push(job, urgent)
	if urgent then table.insert(jobs, 1, job) else jobs[#jobs + 1] = job end
	Pump()
	return job
end

-- Drops waiting jobs with this tag (or all). The one in flight finishes on its own.
function Q.Drop(tag)
	for i = #jobs, 1, -1 do
		if not tag or jobs[i].tag == tag then table.remove(jobs, i) end
	end
end

function Q.Count(tag)
	local n = 0
	for _, j in ipairs(jobs) do
		if not tag or j.tag == tag then n = n + 1 end
	end
	if current and (not tag or current.tag == tag) then n = n + 1 end
	return n
end

function Q.Busy() return current ~= nil end
function Q.IsOpen() return open end

-- Holds the queue while the player buys a consumable (each step comes from a click).
function Q.Hold(on)
	held = on and true or false
	if not held then Pump() end
end

-- Are two item keys the same?
function Q.SameKey(a, b)
	if a == b then return true end
	if type(a) ~= "table" or type(b) ~= "table" then return false end
	return a.itemID == b.itemID and (a.itemLevel or 0) == (b.itemLevel or 0)
		and (a.itemSuffix or 0) == (b.itemSuffix or 0)
		and (a.battlePetSpeciesID or 0) == (b.battlePetSpeciesID or 0)
end

function Q.KeyText(key)
	return ("%d:%d:%d"):format(key.itemID or 0, key.itemLevel or 0, key.itemSuffix or 0)
end

-- Sends a request as ours, outside a job (the buying steps): the queue won't take it for
-- someone else's search.
function Q.Direct(fn, ...)
	ours = true
	local ok, a, b = pcall(fn, ...)
	ours = false
	if not ok then error(a, 0) end
	return a, b
end

---------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------

local EVENTS = {
	"AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
	"AUCTION_HOUSE_BROWSE_FAILURE", "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED",
	"COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED",
	"AUCTION_HOUSE_SHOW_ERROR", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
}

for _, event in ipairs(EVENTS) do
	ns.On(event, function(_, ...)
		local job = current
		if not job then return end
		if event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
			-- The server dropped our request: send it again when the throttle allows.
			if timer then timer:Cancel() end
			timer = nil
			current = nil
			table.insert(jobs, 1, job)
			return
		end
		local handler = job.events and job.events[event]
		if not handler then return end
		local ok, done = ns.Safe(handler, ...)
		if current == job and (not ok or done) then Finish() end
	end)
end

ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() Pump() end)

ns.On("AUCTION_HOUSE_SHOW", function()
	open = true
	Pump()
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
	open = false
	held = false
	if timer then timer:Cancel() end
	timer = nil
	local job = current
	current = nil
	wipe(jobs)
	if job and job.fail then ns.Safe(job.fail, "closed") end
	ns.Send("AH_CLOSED")
end)

-- Someone else's search (the game's own Browse tab, another addon) replaces the results
-- ours was waiting for: ours is sent again.
local function Foreign()
	if ours or not current then return end
	local job = current
	if timer then timer:Cancel() end
	timer = nil
	current = nil
	job.tries = (job.tries or 1) - 1
	table.insert(jobs, 1, job)
	C_Timer.After(0.5, Pump)
end
if AH then
	for _, name in ipairs({ "SendBrowseQuery", "SendSearchQuery", "SendSellSearchQuery" }) do
		if AH[name] then hooksecurefunc(AH, name, Foreign) end
	end
end
