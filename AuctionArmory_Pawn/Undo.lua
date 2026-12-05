-- AuctionArmory_Pawn: undoing the AA leveling scales
-- Versions 1.1.0 to 1.1.2 could add AA leveling scales to Pawn; a character that took them had
-- its class's own scales hidden in their place, and what was hidden is kept in
-- AuctionArmory_PawnDB.swapped, per character. The scales are gone, and Pawn leaves out their
-- saved copies by itself; this shows each character's own scales again at its next login and
-- forgets the record. When no character has one left, the saved data goes too.

local _, ns = ...

function ns.UndoLevelingScales()
	local db = AuctionArmory_PawnDB
	if type(db) ~= "table" then return end
	local swapped = type(db.swapped) == "table" and db.swapped or {}
	local who = PawnPlayerFullName
	local record = who and swapped[who]
	if type(record) == "table" and type(PawnCommon) == "table" and type(PawnCommon.Scales) == "table"
		and type(PawnSetScaleVisible) == "function" then
		local shown = 0
		for _, name in ipairs(type(record.hid) == "table" and record.hid or {}) do
			if PawnCommon.Scales[name] and pcall(PawnSetScaleVisible, name, true) then shown = shown + 1 end
		end
		swapped[who] = nil
		if shown > 0 then
			print(("|cffe6cc80AuctionArmory:|r the AA leveling scales are gone; Pawn shows this character's %d scale(s) again.")
				:format(shown))
		end
	end
	if next(swapped) == nil then AuctionArmory_PawnDB = nil end
end
