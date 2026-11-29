-- AuctionArmory: Bought
-- One account-wide record of gear bought here and not yet worn, each entry saying which
-- character it is for. Gear counts it as worn; the mail helper sends it.
--   entry = { link, itemID, to = card key, by = buyer's key, at = time(), sent = time() or nil }
-- An entry is cleared when that character wears the item, or when the item is clearly gone:
-- not in that character's bags, bank or mail once the game has listed them (after the entry
-- was made or sent).

local _, ns = ...
local B = {}
ns.Bought = B

local function List() return ns.db and ns.db.bought or {} end

local function Changed() ns.Send("BOUGHT_CHANGED") end

function B.Add(link, toKey)
	if not link or not toKey then return end
	local list = List()
	list[#list + 1] = { link = link, itemID = ns.ItemID(link), to = toKey, by = ns.Roster.MyKey(), at = time() }
	Changed()
end

-- The entries for a character, oldest first.
function B.For(key)
	local out = {}
	for _, e in ipairs(List()) do
		if e.to == key then out[#out + 1] = e end
	end
	return out
end

-- Entries the played character holds for others, not sent yet.
function B.ToSend()
	local me = ns.Roster.MyKey()
	local out = {}
	for _, e in ipairs(List()) do
		if e.to ~= me and e.by == me and not e.sent then out[#out + 1] = e end
	end
	return out
end

function B.MarkSent(entry)
	entry.sent = time()
	Changed()
end

function B.Remove(entry)
	local list = List()
	for i = #list, 1, -1 do
		if list[i] == entry then table.remove(list, i) end
	end
	Changed()
end

function B.ForgetCharacter(key)
	local list = List()
	for i = #list, 1, -1 do
		if list[i].to == key then table.remove(list, i) end
	end
	Changed()
end

---------------------------------------------------------------------------------------------
-- Where things are: bags, bank, mail
---------------------------------------------------------------------------------------------

local NUM_BAGS = NUM_BAG_SLOTS or 4
local BANK = BANK_CONTAINER or -1
local NUM_BANK_BAGS = NUM_BANKBAGSLOTS or 6

local function CountContainer(bag, counts)
	local n = C_Container.GetContainerNumSlots(bag) or 0
	for slot = 1, n do
		local id = C_Container.GetContainerItemID(bag, slot)
		if id then counts[id] = (counts[id] or 0) + 1 end
	end
end

-- Item IDs in the bags, with counts.
function B.BagCounts()
	local counts = {}
	for bag = 0, NUM_BAGS do CountContainer(bag, counts) end
	if REAGENTBAG_CONTAINER then pcall(CountContainer, REAGENTBAG_CONTAINER, counts) end
	return counts
end

-- When the bank and the mail were last listed in full this session.
local listed = { bank = nil, mail = nil }
local bankCounts, mailCounts = {}, {}

local function ReadBank()
	local counts = {}
	CountContainer(BANK, counts)
	for bag = NUM_BAGS + 1, NUM_BAGS + NUM_BANK_BAGS do pcall(CountContainer, bag, counts) end
	bankCounts = counts
	listed.bank = time()
end

local function ReadMail()
	local counts = {}
	if not GetInboxNumItems then return end
	local n, total = GetInboxNumItems()
	n = n or 0
	for i = 1, n do
		for j = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
			local link = GetInboxItemLink(i, j)
			local id = link and ns.ItemID(link)
			if id then counts[id] = (counts[id] or 0) + 1 end
		end
	end
	mailCounts = counts
	-- More letters than the mailbox shows: not listed in full.
	if not total or total <= n then listed.mail = time() end
end

-- Is the bought item in this character's bags (not worn)? bag, slot of a copy, or nil.
-- `taken` keeps one copy from answering for two entries.
function B.FindInBags(entry, taken)
	for bag = 0, NUM_BAGS do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			local key = bag .. ":" .. slot
			if not (taken and taken[key]) and C_Container.GetContainerItemID(bag, slot) == entry.itemID then
				return bag, slot
			end
		end
	end
end

-- Clears the played character's entries that are worn or clearly gone.
local function Sweep()
	local me = ns.Roster.MyKey()
	if not me then return end
	local worn = {}
	for slot = 1, 19 do
		local id = GetInventoryItemID("player", slot)
		if id then worn[id] = (worn[id] or 0) + 1 end
	end
	local bags = B.BagCounts()
	local list = List()
	local changed = false
	for i = #list, 1, -1 do
		local e = list[i]
		if e.to == me then
			local since = e.sent or e.at or 0
			if worn[e.itemID] and worn[e.itemID] > 0 then
				worn[e.itemID] = worn[e.itemID] - 1
				table.remove(list, i)
				changed = true
			elseif not bags[e.itemID] and listed.bank and listed.bank >= since and not bankCounts[e.itemID]
				and listed.mail and listed.mail >= since and not mailCounts[e.itemID] then
				table.remove(list, i)
				changed = true
			end
		end
	end
	if changed then Changed() end
end
local SweepSoon = ns.Debounce(1, Sweep)

ns.Listen("LOGIN", function() SweepSoon() end)
ns.On("PLAYER_EQUIPMENT_CHANGED", function() SweepSoon() end)
ns.On("BAG_UPDATE_DELAYED", function() SweepSoon() end)
ns.On("BANKFRAME_OPENED", function()
	C_Timer.After(0.5, function() ReadBank(); SweepSoon() end)
end)
ns.On("PLAYERBANKSLOTS_CHANGED", function()
	if BankFrame and BankFrame:IsShown() then ReadBank() end
end)
ns.On("MAIL_INBOX_UPDATE", function()
	if MailFrame and MailFrame:IsShown() then ReadMail(); SweepSoon() end
end)
