-- AuctionArmory: ConsumableScan
-- One browse of the whole Consumables category. A row is kept if the character can use it
-- (no red line; for an alt, nothing its card falls short of) and its tooltip has a "Use:"
-- line. No verify step: consumables are sold by the piece out of one pile, so the browse
-- row's lowest price is the price of one piece.

local _, ns = ...
local CS = {}
ns.ConsumableScan = CS

local AH = C_AuctionHouse
local CONSUMABLE_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Consumable or 0
local FRAME_BUDGET_MS = 4

local run = { phase = "idle", rows = {}, order = {}, kept = {} }

local function Changed() ns.Send("CONSUMABLES_CHANGED") end

function CS.Phase() return run.phase end
function CS.Running() return run.phase == "browse" or run.phase == "read" end
-- The rows read so far (the list fills while stragglers are still read), nil before a scan.
function CS.Rows() return (run.phase == "done" or run.phase == "read") and run.kept or nil end
function CS.Who() return run.card end

function CS.Status()
	if run.phase == "browse" then return ("Searching the auction house… %d items"):format(#run.order) end
	if run.phase == "read" then return ("Reading %d of %d items…"):format(run.cursor or 0, #run.order) end
	return nil
end

-- Judges one row: "keep", "drop", or "pending".
local function Evaluate(row)
	local itemID = row.key.itemID
	local name, link, quality, _, reqLevel, _, _, maxStack, _, icon = C_Item.GetItemInfo(itemID)
	if not name then
		ns.WhenItemLoaded(itemID)
		return "pending"
	end
	link = (AH.GetItemKeySampleLink and AH.GetItemKeySampleLink(row.key)) or link
	local useText = ns.Usable.UseText(link)
	if useText == nil then return "pending" end
	if useText == false then return "drop" end
	local verdict = ns.Usable.Judge(link, run.card, run.isMe)
	if verdict == nil then return "pending" end
	if verdict ~= "now" then return "drop" end
	local _, _, _, _, _, _, subClassID = C_Item.GetItemInfoInstant(itemID)
	row.itemID, row.name, row.link, row.quality, row.icon = itemID, name, link, quality or 1, icon
	row.reqLevel, row.subClassID, row.useText = reqLevel or 0, subClassID or 0, useText
	row.stack = (maxStack or 1) > 1
	return "keep"
end

local worker = CreateFrame("Frame")
worker:Hide()

local function Finish()
	run.kept = {}
	for _, id in ipairs(run.order) do
		local row = run.rows[id]
		if row.state == "keep" then run.kept[#run.kept + 1] = row end
	end
	run.phase = "done"
	Changed()
end

worker:SetScript("OnUpdate", function()
	local start = debugprofilestop()
	while run.cursor <= #run.order do
		local row = run.rows[run.order[run.cursor]]
		if row.state ~= "keep" and row.state ~= "drop" then row.state = Evaluate(row) end
		run.cursor = run.cursor + 1
		if debugprofilestop() - start > FRAME_BUDGET_MS then return end
	end
	worker:Hide()
	-- Items still loading get a few more passes.
	local pending = 0
	for _, id in ipairs(run.order) do
		if run.rows[id].state == "pending" then pending = pending + 1 end
	end
	run.passes = (run.passes or 0) + 1
	if pending > 0 and run.passes < 6 then
		C_Timer.After(1, function()
			if run.phase ~= "read" then return end
			run.cursor = 1
			worker:Show()
		end)
		if run.passes == 1 then Finish(); run.phase = "read" end
		return
	end
	Finish()
end)

local function AddRow(r)
	local key = r.itemKey
	if not key then return end
	local id = ns.Queue.KeyText(key)
	local row = run.rows[id]
	if row then
		if r.minPrice and r.minPrice < row.minPrice then row.minPrice = r.minPrice end
		return
	end
	run.rows[id] = { id = id, key = key, minPrice = r.minPrice or 0, quantity = r.totalQuantity or 0, state = "new" }
	run.order[#run.order + 1] = id
end

local BrowseDone

local function Handler()
	for _, r in ipairs(AH.GetBrowseResults() or {}) do AddRow(r) end
	Changed()
	if AH.HasFullBrowseResults() then
		BrowseDone()
	else
		ns.Queue.Push({
			tag = "consumables",
			send = function() AH.RequestMoreBrowseResults() end,
			events = {
				AUCTION_HOUSE_BROWSE_RESULTS_ADDED = function(added)
					for _, r in ipairs(added or {}) do AddRow(r) end
					return Handler() or true
				end,
				AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = function() return Handler() or true end,
			},
			fail = function() BrowseDone() end,
		})
	end
	return true
end

function BrowseDone()
	if run.phase ~= "browse" then return end
	run.phase = "read"
	run.cursor = 1
	worker:Show()
	Changed()
end

function CS.Start(card)
	if not ns.Queue.IsOpen() or not card then return false end
	ns.Queue.Drop("consumables")
	worker:Hide()
	run = { phase = "browse", rows = {}, order = {}, kept = {}, card = card, isMe = ns.Roster.IsMe(card) }
	local filter = Enum.AuctionHouseFilter
	ns.Queue.Push({
		tag = "consumables",
		send = function()
			AH.SendBrowseQuery({
				searchString = "",
				sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } },
				filters = { filter.PoorQuality, filter.CommonQuality, filter.UncommonQuality,
					filter.RareQuality, filter.EpicQuality, filter.LegendaryQuality, filter.ArtifactQuality },
				itemClassFilters = { { classID = CONSUMABLE_CLASS } },
			})
		end,
		events = {
			AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = Handler,
			AUCTION_HOUSE_BROWSE_FAILURE = function()
				run.phase = "idle"
				Changed()
				return true
			end,
		},
		fail = function()
			if run.phase == "browse" then
				if #run.order > 0 then BrowseDone() else run.phase = "idle"; Changed() end
			end
		end,
	})
	Changed()
	return true
end

-- After buying: what's left of a pile, so the list shows the stock as it is.
function CS.Bought(row, quantity)
	row.quantity = math.max(0, (row.quantity or 0) - (quantity or 0))
	Changed()
end

ns.Listen("AH_CLOSED", function()
	if run.phase == "browse" then run.phase = "idle" end
	if run.phase == "read" then worker:Hide(); Finish() end
end)
