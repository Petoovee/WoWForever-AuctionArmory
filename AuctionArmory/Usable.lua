-- AuctionArmory: Usable
-- Reading an item's tooltip lines: can the played character use it now, later (level only),
-- once a weapon kind is trained, or not at all (its red lines). Also the tooltip facts others
-- need: "Use:" text and uniqueness.

local _, ns = ...
local U = {}
ns.Usable = U

-- A pattern from one of the game's format strings: "Requires Level %d" -> "^Requires Level (%d+)".
local function Pattern(fmt)
	if type(fmt) ~= "string" then return nil end
	fmt = fmt:gsub("%%%d%$", "%%")                       -- "%1$s" -> "%s"
	local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
	p = p:gsub("%%d", "(%%d+)"):gsub("%%s", "(.+)")
	return "^" .. p .. "$"
end

local LEVEL = Pattern(ITEM_MIN_LEVEL or "Requires Level %d")
local CLASSES = Pattern(ITEM_CLASSES_ALLOWED or "Classes: %s")
local RACES = Pattern(ITEM_RACES_ALLOWED or "Races: %s")
local SKILL = Pattern(ITEM_MIN_SKILL or "Requires %s (%d)")
local REPUTATION = Pattern(ITEM_REQ_REPUTATION or "Requires %s - %s")
local USE = "^" .. (ITEM_SPELL_TRIGGER_ONUSE or "Use:")
local UNIQUE = ITEM_UNIQUE or "Unique"
local UNIQUE_EQUIPPED = ITEM_UNIQUE_EQUIPPABLE or "Unique-Equipped"

local function IsRed(color)
	if not color then return false end
	local r, g, b
	if color.GetRGB then r, g, b = color:GetRGB() else r, g, b = color.r, color.g, color.b end
	return r and r > 0.9 and g < 0.2 and b < 0.2
end

-- The tooltip's lines: { { left, right, leftRed, rightRed }, ... }, or nil when the client
-- can't say yet.
local function Lines(link)
	if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return nil end
	local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
	if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
	local out = {}
	for _, line in ipairs(data.lines) do
		if line.leftText == nil and line.args and TooltipUtil and TooltipUtil.SurfaceArgs then
			TooltipUtil.SurfaceArgs(line)
		end
		out[#out + 1] = { left = line.leftText or "", right = line.rightText or "",
			leftRed = IsRed(line.leftColor), rightRed = IsRed(line.rightColor) }
	end
	if #out == 0 then return nil end
	return out
end
U.Lines = Lines

local cache = {}   -- link .. "\0" .. level -> verdict, why
ns.Listen("CARD_CHANGED", function() wipe(cache) end)

-- Can the played character use the item? `card` is its card.
-- Returns verdict, why:
--   "now"        nothing in the way
--   "later"      only its level is short (why = the level asked for)
--   "untrained"  only a weapon kind it can train and hasn't (why = the weapon subclass)
--   "no"         anything else (why = a word: "class", "race", "skill", "reputation", "kind", "unique")
--   nil          the client can't say yet
function U.Judge(link, card)
	if not link or not card then return nil end
	local key = link .. "\0" .. (card.level or 0)
	local hit = cache[key]
	if hit then return hit[1], hit[2] end
	local lines = Lines(link)
	if not lines then return nil end
	local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(link)
	local verdict, why = U.JudgeLines(lines, card, classID, subClassID)
	cache[key] = { verdict, why }
	return verdict, why
end

-- Any red line means no, but for a level or an untrained weapon.
function U.JudgeLines(lines, card, classID, subClassID)
	local level, kind, other
	for _, l in ipairs(lines) do
		for side = 1, 2 do
			local text = side == 1 and l.left or l.right
			local red = side == 1 and l.leftRed or l.rightRed
			if red and text ~= "" then
				local lv = text:match(LEVEL)
				if lv then
					level = tonumber(lv)
				elseif classID == ns.Roster.WEAPON_CLASS
					and ns.Roster.Wields(card, classID, subClassID) == "untrained"
					and not text:match(CLASSES) and not text:match(RACES) then
					-- The weapon-kind word on the "One-Hand / Sword" line.
					kind = true
				else
					other = other or (text:match(CLASSES) and "class") or (text:match(RACES) and "race")
						or (text:match(SKILL) and "skill") or (text:match(REPUTATION) and "reputation")
						or ((text == UNIQUE or text:find("^" .. UNIQUE)) and "unique") or "kind"
				end
			end
		end
	end
	if other then return "no", other end
	if level and kind then return "no", "level" end
	if level then return "later", level end
	if kind then return "untrained", subClassID end
	return "now"
end

-- The item's "Use:" line, or nil.
function U.UseText(link)
	local lines = Lines(link)
	if not lines then return nil end
	for _, l in ipairs(lines) do
		if l.left:find(USE) then return l.left end
	end
	return false
end

local uniqueCache = {}
-- Is the item unique or unique-equipped (a second copy can't go beside the first)?
function U.IsUnique(link)
	local id = ns.ItemID(link)
	if id and uniqueCache[id] ~= nil then return uniqueCache[id] end
	local lines = Lines(link)
	if not lines then return false end
	local yes = false
	for _, l in ipairs(lines) do
		if l.left == UNIQUE or l.left:find("^" .. UNIQUE_EQUIPPED) or l.left:find("^" .. UNIQUE .. " %(") then
			yes = true
			break
		end
	end
	if id then uniqueCache[id] = yes end
	return yes
end

-- What red lines the played character has on an item: for the bag arrows.
-- "now" (none), "later" (only the level), or "no".
function U.ForBags(link, card)
	local lines = Lines(link)
	if not lines then return nil end
	local level, other = false, false
	for _, l in ipairs(lines) do
		for side = 1, 2 do
			local text = side == 1 and l.left or l.right
			if (side == 1 and l.leftRed or side == 2 and l.rightRed) and text ~= "" then
				if text:match(LEVEL) then level = true else other = true end
			end
		end
	end
	if other then return "no" end
	if level then return "later" end
	return "now"
end
