-- AuctionArmory_Selling and the Sell tab's advice, offline: links, the models, worth, and post,
-- hold or vendor. Made-up data, then the generated SellData.lua if there is one (its K lines:
-- the prices scikit-learn gave, which the addon's tree walk must give too).
-- Run from the repository's top folder:   lua5.1 tools/test-selling.lua

local passed, failed = 0, 0
local function Check(cond, name, detail)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL: " .. name .. (detail and (" (" .. tostring(detail) .. ")") or ""))
	end
end
local function Near(a, b, tol) return a and b and math.abs(a - b) <= (tol or 1e-6) end

local ns = {}
assert(loadfile("AuctionArmory_Selling/Model.lua"))("AuctionArmory_Selling", ns)
assert(loadfile("AuctionArmory/SellAdvice.lua"))("AuctionArmory", ns)
local M, A = ns.Model, ns.SellAdvice

---------------------------------------------------------------------------------------------
-- Links (real ones from the game)
---------------------------------------------------------------------------------------------

local id, b = M.ParseLink("|cff1eff00|Hitem:10058::::::::14:1484::11:1:12747::::::|h[Duskwoven Sandals of the Channeler]|h|r")
Check(id == 10058 and #b == 1 and b[1] == 12747, "link: one bonus after the difficulty")
id, b = M.ParseLink("|Hitem:10060::::::::24:1490::1:1:12745:1:28:5252:::::|h[Duskwoven Cape of the Sorcerer]|h")
Check(id == 10060 and #b == 1 and b[1] == 12745, "link: a bonus, then a modifier")
id, b = M.ParseLink("|Hitem:10410::::::::21:1484::1::1:28:5254:::::|h[Leggings of the Fang]|h")
Check(id == 10410 and #b == 0, "link: no bonus, a modifier")
id, b = M.ParseLink("|Hitem:10289::::::::24:1490:::1:12746::::::|h[Durable Hat of the Elder]|h")
Check(id == 10289 and b[1] == 12746, "link: no difficulty")
Check(M.ParseLink("|Hitem:4236::::::::30:1489:::::::::|h[x]|h") == 4236, "link: plain")
Check(M.ParseLink(nil) == nil and M.ParseLink("junk") == nil, "link: not a link")

---------------------------------------------------------------------------------------------
-- The tree walk
---------------------------------------------------------------------------------------------

-- One tree: x1 <= 10 ? (x2 <= 5 ? 1 : 2) : 3, on a baseline of 0.5.
local tree = { 1, 10, 2, 3, 2, 5, 4, 5, 0, 3, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0 }
local model = { b = 0.5, t = { tree, { 0, 0.25, 0, 0 } } }
Check(Near(M.Walk(model, { 10, 5 }), 0.5 + 1 + 0.25), "walk: left left, and a one-leaf tree")
Check(Near(M.Walk(model, { 9, 6 }), 0.5 + 2 + 0.25), "walk: left right")
Check(Near(M.Walk(model, { 11, 0 }), 0.5 + 3 + 0.25), "walk: right")

local f = M.Features({ level = 30, req = 25, q = 2, kind = 402, slot = 1, vendor = 100 }, { 1, 2, 3, 4, 5, 6, 7 }, 1000)
Check(#f == 14 and Near(f[6], math.log(100)) and f[7] == 1 and f[13] == 7 and Near(f[14], math.log(1000)), "features: order")
Check(#M.Features({ vendor = 0 }) == 13 and M.Features({ vendor = 0 })[6] == 0, "features: no vendor price, no item price")

---------------------------------------------------------------------------------------------
-- Worth, on made-up data
---------------------------------------------------------------------------------------------

-- Models that answer a constant: M0 -> 1000c, M1 -> 2000c.
local function Const(c) return { b = math.log(c), t = {}, err = 0.2 } end
ns.SellData = {
	S = { [500] = { 6666, 0, 0, 0, 6666, 0, 2 } },
	I = {
		[1] = "20,15,2,402,1,100,3000,10",   -- an item with variants: its price is theirs together
		[2] = "20,15,3,402,1,100,8000,12",   -- an item without variants
		[3] = "20,15,2,402,1,100,0,0",       -- never seen
	},
	V = { [1] = "500,4000,6" },
	M0 = Const(1000), M1 = Const(2000),
}
M.Reset()

local w = M.Worth(1, { 500 })
Check(w.source == "variant" and w.own == 4000 and w.days == 6 and Near(w.estimate, 2000, 1e-6), "worth: variant seen, M1")
Check(w.worth == math.floor(math.exp((6 * math.log(4000) + 3 * math.log(2000)) / 9) + 0.5), "worth: own and estimate weighed by days", w.worth)

ns.SellData.V[1] = "500,4000,40"
M.Reset()
w = M.Worth(1, { 500 })
Check(w.worth == math.floor(math.exp((14 * math.log(4000) + 3 * math.log(2000)) / 17) + 0.5), "worth: days count up to 14", w.worth)

w = M.Worth(3, { 500 })
Check(w.source == "estimate" and w.own == nil and w.worth == 1000, "worth: variant of an unseen item: M0", w.worth)

w = M.Worth(2, {})
Check(w.source == "own" and w.own == 8000 and w.days == 12, "worth: plain item, its own price")

w = M.Worth(1, { 999 })
Check(w.source == "item" and w.own == 3000 and w.estimate == nil and w.worth == 3000, "worth: a suffix the data doesn't know")

w = M.Worth(77, { 500 }, { level = 20, req = 15, q = 2, kind = 402, slot = 1, vendor = 50 })
Check(w.source == "estimate" and w.worth == 1000, "worth: an item the data lacks, from the game's facts: M0")
Check(M.Worth(77, { 500 }).why == "item", "worth: nothing known")

ns.SellData = nil
M.Reset()
Check(M.Worth(1, { 500 }).why == "data", "worth: no data file")

---------------------------------------------------------------------------------------------
-- Advice
---------------------------------------------------------------------------------------------

local function Judge(worth, vendor, live, extra)
	local input = { worth = worth and { worth = worth } or nil, vendor = vendor, live = live, deposit = 0, duration = 2 }
	for k, v in pairs(extra or {}) do input[k] = v end
	return A.Judge(input)
end

Check(A.Price(123456) == 123400 and A.Price(9999) == 9999 and A.Price(0.4) == 1 and A.Price(nil) == nil, "price: whole silver from 1 gold")
Check(A.Deposit(nil, 1000, 2) == 600 and A.Deposit(nil, 1000, 1) == 300 and A.Deposit(nil, 1000, 3) == 1200
	and A.Deposit(77, 1000, 2) == 77, "deposit: the game's, or 60% of vendor a day")

local r = Judge(50000, 1000, {})
Check(r.verdict == "post" and r.price == 50000 and r.reason:find("None") ~= nil, "post: nothing listed", r.reason)
r = Judge(50000, 1000, { min = 60000, count = 2 })
Check(r.verdict == "post" and r.price == 50000, "post: at worth even when others ask more")
r = Judge(50000, 1000, { min = 45000, count = 1 })
Check(r.verdict == "post" and r.price == 50000 and r.reason:find("little under") ~= nil, "post: a little under: still at worth, no undercut")
r = Judge(50000, 1000, { min = 42400, count = 1 })
Check(r.verdict == "hold" and r.price == 50000, "hold: one under 85%")
r = Judge(50000, 1000, { min = 42500, count = 3 })
Check(r.verdict == "post", "post: at exactly 85%")
r = Judge(50000, 1000, { min = 1000, count = 3 })
Check(r.verdict == "hold" and r.reason:find("3 are") ~= nil, "hold: says how many", r.reason)
r = Judge(50000, 1000, { own = 1 })
Check(r.verdict == "post" and r.reason:find("You list 1") ~= nil, "post: says ours are listed")

-- Vendor: 0.5 * 0.95 * price + 0.5 * (vendor - deposit) - vendor < 5s.
r = Judge(2500, 1000, {}, { deposit = 600 })
Check(r.verdict == "vendor", "vendor: 25s against a 10s vendor price", r.gain)
local edge = math.ceil((500 + 1000 - 0.5 * (1000 - 600)) / (0.5 * 0.95))
Check(Judge(edge, 1000, {}, { deposit = 600 }).verdict == "post" and Judge(edge - 2, 1000, {}, { deposit = 600 }).verdict == "vendor",
	"vendor: the edge", edge)
Check(Judge(600, 0, {}).verdict == "post", "no vendor price: never vendor")
Check(Judge(2500, 1000, nil, { deposit = 600 }).verdict == "vendor", "vendor: needs no check")

r = Judge(50000, 1000, nil)
Check(r.verdict == "check" and r.price == 50000, "check: not asked yet")
Check(Judge(50000, 1000, nil, { failed = true }).reason:find("Check") ~= nil, "check: failed says so")
Check(A.Judge({ worth = nil }).verdict == "unknown", "unknown: no worth")
Check(A.Judge({ worth = { why = "data" } }).reason:find("SellData") ~= nil, "unknown: no data file says so")

---------------------------------------------------------------------------------------------
-- The generated data, if there is one
---------------------------------------------------------------------------------------------

local chunk = loadfile("AuctionArmory_Selling/SellData.lua")
if chunk then
	local dns = {}
	chunk("AuctionArmory_Selling", dns)
	local d = dns.SellData
	Check(d and d.M0 and d.M1 and d.K and #d.K > 0, "data: models and checks")
	local worst = 0
	for _, k in ipairs(d.K) do
		local got = M.Walk(d[k[1]], k[2])
		worst = math.max(worst, math.abs(got - k[3]))
	end
	Check(worst < 1e-6, "data: the walk gives scikit-learn's prices", worst)
	-- Every variant and item line reads.
	ns.SellData = d
	M.Reset()
	local items, variants, priced = 0, 0, 0
	for i, s in pairs(d.V) do
		for bonus in s:gmatch("(%d+),%d+,%d+") do
			variants = variants + 1
			local wv = M.Worth(i, { tonumber(bonus) })
			if wv.worth and wv.worth > 0 then priced = priced + 1 end
		end
	end
	for _ in pairs(d.I) do items = items + 1 end
	Check(priced == variants, "data: every variant gets a worth", priced .. " of " .. variants)
	print(("data: %s to %s, %d items, %d variants, model error %.0f%% (variants) and %.0f%% (items)"):format(
		d.from, d.to, items, variants, d.M1.err * 100, d.M0.err * 100))
else
	print("data: no SellData.lua (run tools/make-sell-data.py)")
end

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
