-- AuctionArmory: SellAdvice
-- Post, hold or vendor, for one piece of gear. Pure: no game calls, so tools/test-selling.lua
-- can run it.
--
-- The price is the piece's worth (the seller's answer), never "1 copper under the cheapest":
--   VENDOR  when posting gains too little over selling to a vendor, on average. A post sells
--           (CHANCE) and pays the worth after the auction house's cut, or doesn't and the
--           deposit is lost; the piece then goes to a vendor anyway.
--   HOLD    when someone lists the same variant for well under its worth (HOLD): it would sit
--           behind theirs, and every 24 h that it doesn't sell costs the deposit.
--   POST    otherwise, at its worth.
--   CHECK   until the auction house has been asked what's listed now.
--   UNKNOWN when there's no worth.

local _, ns = ...
local A = {}
ns.SellAdvice = A

A.CUT = 0.05          -- the auction house's cut of a sale
A.CHANCE = 0.5        -- how likely a post at worth sells before it runs out (a guess)
A.MIN_GAIN = 500      -- copper: posting must beat the vendor by this much, on average
A.HOLD = 0.85         -- someone else's price under this share of the worth: hold
A.DEPOSIT_DAY = 0.6   -- the deposit for 24 h as a share of the vendor price, when the game won't say

local HOURS = { [1] = 12, [2] = 24, [3] = 48 }

-- A posting price: whole silver from 1 gold up.
function A.Price(worth)
	if not worth or worth <= 0 then return nil end
	if worth >= 10000 then return math.floor(worth / 100) * 100 end
	return math.max(1, math.floor(worth))
end

-- The deposit, from the game or worked out from the vendor price.
function A.Deposit(deposit, vendor, duration)
	if deposit then return deposit end
	local hours = HOURS[duration or 2] or 24
	return math.ceil(A.DEPOSIT_DAY * (vendor or 0) * hours / 24)
end

-- What posting gains over selling to a vendor now, on average.
function A.Gain(price, vendor, deposit)
	vendor = vendor or 0
	return A.CHANCE * (1 - A.CUT) * price + (1 - A.CHANCE) * (vendor - deposit) - vendor
end

-- input = { worth = the seller's answer (or nil), vendor = copper, deposit = copper or nil,
--           duration = 1 | 2 | 3, live = { min, count, others, own } or nil (not asked yet),
--           failed = the check failed }
-- Returns { verdict, price, reason, gain }.
function A.Judge(input)
	local w = input.worth
	if not w or not w.worth then
		local why = w and w.why == "data" and "No price data: build SellData.lua (see NOTES.md)."
			or "Nothing known about its price."
		return { verdict = "unknown", reason = why }
	end
	local price = A.Price(w.worth)
	local vendor = input.vendor or 0
	local deposit = A.Deposit(input.deposit, vendor, input.duration)
	local gain = A.Gain(price, vendor, deposit)
	if vendor > 0 and gain < A.MIN_GAIN then
		return { verdict = "vendor", price = price, gain = gain,
			reason = "Posting gains too little over the vendor, on average." }
	end
	local live = input.live
	if not live then
		return { verdict = "check", price = price, gain = gain,
			reason = input.failed and "Couldn't check the auction house: press Check." or "Checking the auction house…" }
	end
	if live.min and live.min < A.HOLD * price then
		local n = live.count or 1
		return { verdict = "hold", price = price, gain = gain,
			reason = n == 1 and "One is listed for well under its worth." or (n .. " are listed, from well under its worth.") }
	end
	local reason
	if not live.min then
		reason = "None of this variant listed now."
	elseif live.min >= price then
		reason = "The cheapest listed now costs more."
	else
		reason = "The cheapest listed now is a little under."
	end
	if (live.own or 0) > 0 then reason = reason .. " You list " .. live.own .. " already." end
	return { verdict = "post", price = price, gain = gain, reason = reason }
end
