# AuctionArmory: maintenance notes

How to keep the addon working. What it does and why is in `DESIGN.md`.

## Checks to run after any change

From the addon folder:

```sh
lua5.1 tools/test.lua     # offline tests: Compare, Results, Plan (against brute force), Consumables
lua5.1 tools/smoke.lua    # loads every TOC file against a stand-in game and drives the main flows
```

`tools/smoke.lua` only catches load errors, typos and broken wiring. It proves nothing about the
real client, so a change to anything that talks to the game still needs a look in-game.

## After a Pawn update

1. Check that every function in the `NAMES` list at the top of `Pawn.lua` still exists in
   Pawn (`grep -n "^function PawnIsReady" ../Pawn/*.lua` and so on). A renamed function reads
   as "Pawn not ready": the status line says "Waiting for Pawn…" and nothing is scored.
2. Tooltip muting flips `PawnCommon.ShowUpgradesOnTooltips` and
   `PawnCommon.ShowValuesForUpgradesOnly`. If Pawn renames either, alt rows show Pawn's lines
   for the wrong character again.
3. The change watcher (`Snapshot` in `Pawn.lua`) reads `Scale.Values`,
   `Scale.PerCharacterOptions`, `DoNotShow1HUpgrades` and `DoNotShow2HUpgrades`.
4. Run both checks above.

## Regenerating the consumable data

When the game gets new consumables:

```sh
python3 tools/make-consumable-data.py               # the latest Forever build on wago.tools
python3 tools/make-consumable-data.py --build 1.60.1.71139
```

It downloads seven tables from wago.tools (product `wowf`) and rewrites `ConsumableData.lua`.
The aura and effect numbers it understands are listed at the top of the script. A consumable
whose effect it doesn't understand is left out of the data and is listed without a score.
Build 1.60.1.71139 gives 833 of 2484 consumables.

Values were spot-checked against the game: Morning Glory Dew 2934 mana, Dirge's Kickin'
Chimaerok Chops 2550 health and +25 Stamina, Heavy Runecloth Bandage 2000 health, Brilliant
Wizard Oil +36 spell damage and 1% spell crit.

## Regenerating the textures

```sh
python3 tools/make-textures.py     # needs Pillow; writes Textures/*.tga
```

The nine-slice corner sizes in the script must match `STYLES` in `Widgets.lua`.

## Reading scan statistics

Each scan's timings and counts are saved per character in
`WTF/Account/<account>/<character>/SavedVariables/AuctionArmory.lua`, under
`AuctionArmoryCharDB.scans` (the last 20 runs). Fields:

| Field | Meaning |
|---|---|
| `browse`, `score`, `verify` | seconds spent in each step |
| `browsed`, `rows`, `candidates` | rows the browse read; rows scored; rows that can beat the worn gear |
| `early` | true when the level-sorted browse stopped above the character's level |
| `inversions`, `orderBroken` | rows that came out of level order; true if a wearable row came after a run above the level (then no early stop) |
| `unasked` | rows of a kind the browse didn't ask for (the server ignored the filter) |
| `lookups`, `skipped` | prices looked up; candidates the list didn't show |
| `pending` | rows the client still hadn't loaded when scoring ended |
| `rescore` | true when no new search was made (another character or scale) |

## Not yet confirmed in the game

The code checks these, and falls back where it can, but nobody has watched them work yet:

- `C_AuctionHouse.GetItemKeySampleLink` and `ITEM_KEY_ITEM_INFO_RECEIVED`. Without a sample
  link, a row with no variant uses the plain item link after 4 seconds; a row with a variant
  waits.
- The browse query's `minLevel` (the level floor) filters by required level.
- The level sort (`Enum.AuctionHouseSortOrder.Level`) orders rows by the same level
  `GetItemKeyRequiredLevel` reports. If it doesn't, `inversions` or `orderBroken` in the
  statistics show it, and the browse reads everything.
- The subclass filters in `itemClassFilters` are applied by the server. If they aren't,
  `unasked` counts the extra rows. Rows the server wrongly leaves out can't be noticed.
- Bag arrow placement on the game's bag buttons (copied from `button.UpgradeIcon`) and on the
  bank's `BankFrameItem` buttons.
- The mail recipient format, `First` + `CHARACTERNAME_SURNAME_SEPARATOR` + `Surname`.
- The talent-tree reading through `C_Traits` groups.

## Files outside the TOC

- `tools/test.lua`, `tools/test-consumables.lua`: offline tests
- `tools/smoke.lua`: the stand-in game
- `tools/make-consumable-data.py`, `tools/make-textures.py`: generators
- `.luarc.json`: tells the editor's Lua server this is Lua 5.1 with WoW globals
