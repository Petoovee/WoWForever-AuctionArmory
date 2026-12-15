# AuctionArmory: maintenance notes

How to keep the addon working. What it does and why is in `DESIGN.md`.

## License

AuctionArmory, AuctionArmory_Pawn, AuctionArmory_GearJudge and AuctionArmory_Professions are free software under the GNU Lesser General Public
License, version 3 or (at your option) any later version. The LGPL is a set of extra
permissions on top of the GPL, so both texts ship together: `COPYING.LESSER` (the LGPL) and
`COPYING` (the GPL), at the top of the repository and in each addon folder, so a release zip
carries them.

    Copyright (C) 2026 petoovee

Contributors add their own copyright line above when they contribute.

What it means: changes to these files stay LGPL and open. Another addon that only works with
AuctionArmory (a scorer of its own, say) can have any license.

The bundled libraries keep their own licenses: LibAHTab is MIT
(`AuctionArmory/Libs/LibAHTab/LICENSE`), LibStub is public domain.

## Layout

The repository (`~/src/AuctionArmory`) holds one folder per addon, each linked into the
game's AddOns folder:

```sh
ADDONS="/games/battlenet/pfx/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"
ln -s ~/src/AuctionArmory/AuctionArmory      "$ADDONS/AuctionArmory"
ln -s ~/src/AuctionArmory/AuctionArmory_Pawn "$ADDONS/AuctionArmory_Pawn"
ln -s ~/src/AuctionArmory/AuctionArmory_GearJudge "$ADDONS/AuctionArmory_GearJudge"
ln -s ~/src/AuctionArmory/AuctionArmory_Professions "$ADDONS/AuctionArmory_Professions"
```

- `AuctionArmory/`: the addon
- `AuctionArmory_Pawn/`: the Pawn scorer, loaded on demand (see "Scorers" below)
- `AuctionArmory_GearJudge/`: the Sharpie's Gear Judge scorer, loaded on demand
- `AuctionArmory_Professions/`: the crafter: bind-on-pickup gear the professions make (see
  "Crafts" below). It depends on AuctionArmory only and loads with it.
- `tools/`, `DESIGN.md`, `NOTES.md`, `.luarc.json`: not part of either addon

A release is a zip of the four addon folders side by side.
To release: bump `## Version` in all four TOC files, commit, then push a tag of that
version. CurseForge packages the tag (`.pkgmeta` lifts the four folders to the top of the zip
and leaves the tools and notes out); "alpha" or "beta" in a tag makes that kind of file. This
needs the repository's webhook to CurseForge (an API token from CurseForge, added as a webhook
in the GitHub repository's settings).

```sh
V=1.2.0
git tag -a "v$V" -m "AuctionArmory $V" && git push origin "v$V"
```

The same zip by hand, from what is committed (for an upload without the webhook):

```sh
git archive --format=zip -o "$ADDONS/AuctionArmory-$V.zip" "v$V" \
  AuctionArmory AuctionArmory_Pawn AuctionArmory_GearJudge AuctionArmory_Professions
```

## Checks to run after any change

From the repository's top folder:

```sh
lua5.1 tools/test.lua         # offline tests: Compare, Results, Plan (against brute force), Consumables
lua5.1 tools/test-crafts.lua  # offline tests: crafting costs, and the generated craft data
lua5.1 tools/smoke.lua        # loads every TOC file against a stand-in game and drives the main flows
```

`tools/smoke.lua` only catches load errors, typos and broken wiring. It proves nothing about the
real client, so a change to anything that talks to the game still needs a look in-game.

**Companion addons kept elsewhere.** AuctionArmory hands its own namespace out as
`AuctionArmory.Internals`, for an addon outside this repository that builds on its parts. It is
not a stable interface. Such an addon can run its own checks inside the smoke test's stand-in
game: `AUCTIONARMORY_SMOKE=path/to/its-smoke.lua lua5.1 tools/smoke.lua` (the hook is described
where `tools/smoke.lua` reads it). Run that too after changing anything such an addon uses.

## Scorers

A scorer is an addon AuctionArmory loads on demand to score with. Its TOC needs:

```
## Dependencies: AuctionArmory, <what it scores with>
## LoadOnDemand: 1
## Group: AuctionArmory
## X-AuctionArmory-Scorer: <its name in the interface>
```

When it loads it calls `AuctionArmory.RegisterScorer(scorer)`, then
`AuctionArmory.ScorerReady()` once it can score and `AuctionArmory.ScoresChanged()` when its
weights change. What the scorer table holds is listed at the top of `AuctionArmory/Scorer.lua`;
`AuctionArmory_Pawn/Pawn.lua` is a complete example, `AuctionArmory_GearJudge/GearJudge.lua` a
short one. The scorer to load is picked on the settings page (saved as `AuctionArmoryDB.scorer`);
a switch takes a reload. With none picked, the first by name that the game can load is used.

## Crafts

AuctionArmory_Professions hands itself over with `AuctionArmory.RegisterCrafter(crafter)` and
calls `AuctionArmory.CraftsChanged()` when what a character knows, or a vendor price, changed.
What the crafter table holds is listed at the top of `AuctionArmory/Crafts.lua`. Its saved
data, `AuctionArmory_ProfessionsDB`, keeps per character key its professions (`ranks`, -1 when
the rank isn't known), the recipe spells it knows (`known`) and those the profession window
listed (`window`), and account-wide the vendor prices seen at merchants (`vendor`).

The vendor reagents that are never looked for on the auction house are the `VENDOR` list in
`tools/make-craft-data.py`. A reagent a vendor sells without limit, seen at a merchant in the
game, is added to that in the saved data.

## Regenerating the craft data

When the game gets new recipes:

```sh
python3 tools/make-craft-data.py               # the latest Forever build on wago.tools
python3 tools/make-craft-data.py --build 1.60.1.71139
```

It downloads eight tables from wago.tools (product `wowf`) and rewrites
`AuctionArmory_Professions/CraftData.lua`. Build 1.60.1.71139 gives 377 pieces of
bind-on-pickup gear (369 with a recipe item; the rest come from a trainer or a quest), 81
materials that can be made, and 33 vendor reagents. The skill a recipe asks for is the recipe
item's `RequiredSkillRank`; `SkillLineAbility.MinSkillLineRank` is 0 or 1 in this build.

## After a Pawn update

1. Check that every function in the `NAMES` list at the top of `AuctionArmory_Pawn/Pawn.lua`
   still exists in Pawn (`grep -n "^function PawnIsReady" "$ADDONS"/Pawn/*.lua` and so on).
   A renamed function reads as "Pawn not ready": the status line says "Waiting for Pawn…"
   and nothing is scored.
2. The scale field reads `PawnGetAllScalesEx()` entries' `Name` and `IsVisible`, and the
   default scale each scale's `ClassID` and `SpecID` (Pawn Forever's scales set them too). If
   those go, the field lists nothing, or the default falls back to the first scale.
3. The change watcher (`Snapshot` in `AuctionArmory_Pawn/Pawn.lua`) reads `Scale.Values`,
   `Scale.PerCharacterOptions`, `DoNotShow1HUpgrades` and `DoNotShow2HUpgrades`.
4. `AuctionArmory_Pawn/Undo.lua` (see below) uses `PawnSetScaleVisible` and `PawnPlayerFullName`.
5. Run the checks above.

## After a Sharpie's Gear Judge update

1. Items go through Gear Judge's public API (`SharpiesGearJudgeAPI`: `IsReady`, `GetSpec`,
   `ScoreItem`, `RegisterCallback`), which keeps its names within an API version.
   `SharpiesGearJudgeAPI.GetVersion()` returns it (1 so far); a new one may need changes.
2. Consumables use Gear Judge's internals: `MSC.GetCurrentWeights`, `MSC.GetItemScore`,
   `MSC.RatingIndexMap`, `MSC:GetRatingPercent`, `MSC.IsForever` (`grep -n "function
   MSC.GetItemScore" "$ADDONS"/SharpiesGearJudge/*.lua` and so on). If one goes, consumables
   are listed without a score; an error from them is reported once.
   The simulated best set uses `MSC:GetTotalCharacterScore`, `MSC.GetItemScore`,
   `MSC.SetBonusScores`, `MSC:CheckMetaRequirements`, `MSC.GetGemStatsByID`,
   `MSC.SafeGetItemStats`, `MSC:GetItemGems`, `SGJ_Settings.GemMode`,
   `MSC.ForeverHitCapCorrection`, `MSC.ForeverExpertiseCorrection`, `MSC.HitRatingOf` and
   `MSC.ExpertiseRatingOf`. If one goes, the best set adds items' points up instead. The
   connector's split mirrors how `MSC:GetTotalCharacterScore` adds up set bonuses and the
   meta gem: if Gear Judge changes that, the best set's summary shows a mismatch in red.
3. Run the checks above.

## The AA leveling scales, gone

Versions 1.1.0 to 1.1.2 had a setting, "Add AA Leveling Scales", that added Pawn scales of their
own and hid each character's class scales in their place, keeping what it hid in
`AuctionArmory_PawnDB.swapped`. The scales were taken out; the connector only scores again.
`Undo.lua` shows each such character's hidden scales again at its next login and forgets its
record; `AuctionArmory_PawnDB` goes once no character has one. Pawn leaves the old scales' saved
copies out of its lists by itself (their provider no longer registers). Once nobody can still be
on 1.1.x, `Undo.lua` and the SavedVariables line can go.

## Regenerating the consumable data

When the game gets new consumables:

```sh
python3 tools/make-consumable-data.py               # the latest Forever build on wago.tools
python3 tools/make-consumable-data.py --build 1.60.1.71139
```

It downloads seven tables from wago.tools (product `wowf`) and rewrites
`AuctionArmory/ConsumableData.lua`.

## Regenerating the variant data

When the game gets new gear with random stats ("of the Tiger"):

```sh
python3 tools/make-variant-data.py               # the latest Forever build on wago.tools
python3 tools/make-variant-data.py --build 1.60.1.71139
```

It downloads three tables (ItemXBonusTree, ItemBonusTreeNode, ItemBonus) and rewrites
`AuctionArmory/VariantData.lua`: which bonus each suffix is on, per item. The game gives no
sample link for a variant, so the scan builds the variant's link from this; a variant missing
from it waits and is counted under `waits` in the scan statistics.
The aura and effect numbers it understands are listed at the top of the script. A consumable
whose effect it doesn't understand is left out of the data and is listed without a score.
Build 1.60.1.71139 gives 833 of 2484 consumables.

Values were spot-checked against the game: Morning Glory Dew 2934 mana, Dirge's Kickin'
Chimaerok Chops 2550 health and +25 Stamina, Heavy Runecloth Bandage 2000 health, Brilliant
Wizard Oil +36 spell damage and 1% spell crit.

## Regenerating the textures

```sh
python3 tools/make-textures.py     # needs Pillow; writes AuctionArmory/Textures/*.tga
```

The nine-slice corner sizes in the script must match `STYLES` in `AuctionArmory/Widgets.lua`.

## Reading scan statistics

Each scan's timings and counts are saved per character in
`WTF/Account/<account>/<character>/SavedVariables/AuctionArmory.lua`, under
`AuctionArmoryCharDB.scans` (the last 20 runs). Fields:

| Field | Meaning |
|---|---|
| `browse`, `score` | seconds spent in each step |
| `verify` | seconds spent looking prices up for rows holding your own auctions |
| `browsed`, `rows`, `candidates` | rows the browse read; rows scored; rows that can beat the worn gear |
| `early` | true when the level-sorted browse stopped above the character's level |
| `inversions`, `orderBroken` | rows that came out of level order; true if a wearable row came after a run above the level (then no early stop) |
| `breaks`, `firstBreak` | how many times that happened; the first one: row number, item ID, its level and item level, the run length before it and the last level of that run |
| `ilvlInversions` | rows out of item-level order (compare with `inversions` to see which level the sort follows) |
| `unknownLevel` | rows whose required level the client didn't report |
| `floor` | the lowest required level the browse asked for ("gear at most N levels below"); missing when off |
| `unasked` | rows of a kind the browse didn't ask for (the server ignored the filter) |
| `lookups`, `skipped` | prices looked up (own-auction rows only); candidates the list didn't show |
| `pending` | rows the client still hadn't loaded when scoring ended |
| `rescore` | true when no new search was made (another scale, or the scales changed) |

## Buying: the purchase comes first

`PlaceBid`, `StartCommoditiesPurchase` and `ConfirmCommoditiesPurchase` must be the first thing
the Buy button's click does. With other work before it in the same click (disabling the
buttons, setting the status text, starting a timer), the game blocked the purchase with
`ADDON_ACTION_BLOCKED ... UNKNOWN()`. Called first, it works (confirmed in game for gear).
Keep it that way: no `pcall`, no timer, no callback and no other call before it.

## Not yet confirmed in the game

The code checks these, and falls back where it can, but nobody has watched them work yet:

- Finding the scorer: `C_AddOns.GetAddOnMetadata(name, "X-AuctionArmory-Scorer")` for an
  addon that isn't loaded yet, and the game following the links into `~/src` (Wine follows
  Linux links). If either fails, the status line says no scorer is installed.
- Picking a scorer with none chosen: `C_AddOns.GetAddOnInfo`'s fourth value is false for every
  scorer, since they load on demand (seen 2026-12-15: both marked "can't load" on the settings
  page while Gear Judge scored). The reason, its fifth value, is taken to be "DEMAND_LOADED"
  for those and something else (such as "DEP_MISSING") for a scorer whose dependency is
  missing; only that reason has not been seen yet. If it's wrong, the settings page marks
  scorers wrongly again, and with none chosen the first by name is picked; ticking one on the
  settings page and reloading gets round it.
- AuctionArmory_GearJudge: how long a scan takes. Each `ScoreItem` is a whole-character
  evaluation (answers are kept per link, but every new item is one).
- AuctionArmory_GearJudge: consumable scores against what Gear Judge says of the same stats
  (the rating conversion for hit, crit and defense in particular).
- Pacing work to the target frame rate (`ns.WorkUntil` in Core.lua): it takes `GetTime()` to
  hold one value through a frame, so the gap between two values is one frame. If it doesn't,
  the game's part of a frame reads as nearly nothing and the work takes most of each frame
  (the frame rate drops well below the setting).
- Weapon damage consumables (scopes, sharpening stones, weightstones): the weapon speeds from
  `UnitAttackSpeed` and `UnitRangedDamage`, and with Pawn the stat names `Dps`, `MeleeDps`
  and `RangedDps` (Pawn wasn't installed when this was written; a wrong name scores 0).
- The simulated best set (setting "Simulate the best set" under Gear Judge in "Scored with",
  off by default): that the connector's split adds up against the real Gear Judge (no red
  mismatch in the summary), with set pieces, gems and a meta gem in particular; how long it
  takes in game; and whether its sets beat the added-up ones by what Gear Judge's tooltip says
  once worn.
- `ITEM_KEY_ITEM_INFO_RECEIVED`. `C_AuctionHouse.GetItemKeySampleLink` exists but was seen
  (2026-12-03) to give nothing for variants, even with the key's info loaded: a variant's
  link is built from VariantData instead, and a row with no variant uses the plain item link
  after 4 seconds.
- The browse query's `minLevel` (the level floor) filters by required level.
- The level sort (`Enum.AuctionHouseSortOrder.Level`) orders rows by the same level
  `GetItemKeyRequiredLevel` reports. If it doesn't, `inversions` or `orderBroken` in the
  statistics show it, and the browse reads everything.
- The subclass filters in `itemClassFilters` are applied by the server. If they aren't,
  `unasked` counts the extra rows. Rows the server wrongly leaves out can't be noticed.
- The talent-tree reading through `C_Traits` groups: it picks the default scale, so a wrong
  tree shows as the wrong spec in the scale field until one is chosen.
- Crafts: `IsPlayerSpell(spell)` answering for a known recipe spell. If it doesn't, the
  recipes come only from the profession window (`C_TradeSkillUI.GetAllRecipeIDs`, or the
  older `GetTradeSkillRecipeLink` / `GetTradeSkillItemLink`), so open each profession once.
- Crafts: the profession ranks from `GetProfessions` / `GetProfessionInfo`, else
  `GetSkillLineInfo` matched by the profession's English name.
- Crafts: vendor prices from `C_MerchantFrame.GetItemInfo`, else `GetMerchantItemInfo`.
- Crafts: one browse with several item classes in `itemClassFilters`, and its `minPrice` being
  the price of one for materials sold in stacks.
- Crafts: `C_AuctionHouse.MakeItemKey` for a material's search when it is bought from the
  materials box.
- Crafts: the materials box's Buy on a line asks `StartCommoditiesPurchase` for the count the
  craft needs with no search first, and counts what is for sale only after
  `COMMODITY_PRICE_UNAVAILABLE`. That the server answers too many with that event is assumed.

## Files outside the addons

- `tools/test.lua`, `tools/test-consumables.lua`, `tools/test-crafts.lua`: offline tests
- `tools/smoke.lua`: the stand-in game (it loads AuctionArmory_Pawn on demand, as the game does,
  and tries AuctionArmory_GearJudge against a stand-in Sharpie's Gear Judge)
- `tools/make-consumable-data.py`, `tools/make-craft-data.py`, `tools/make-variant-data.py`,
  `tools/make-textures.py`: generators
- `.luarc.json`: tells the editor's Lua server this is Lua 5.1 with WoW globals
