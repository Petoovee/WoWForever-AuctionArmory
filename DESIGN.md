# AuctionArmory: design

AuctionArmory is a WoW Forever addon that finds upgrades on the auction house. It scores gear
through a scorer addon (AuctionArmory_Pawn, which uses the player's Pawn scales) and shows the
best buys slot by slot. With AuctionArmory_Professions it also lists the bind-on-pickup gear
the character's professions can make, priced by its materials. AuctionArmory_Pawn can also
add Pawn scales built from simulated stat weights. It can put together the
best set of upgrades for a budget, and lists the consumables worth buying.

**Status:** built (version 1.1.0). The offline tests and the smoke test pass; it has not been
tried in the game yet. `NOTES.md` lists what still needs confirming there.

Target: WoW Forever client, TOC interface 16001, Lua 5.1. Pawn 2.14.8 is installed (for AuctionArmory_Pawn).

Sections 1–12 (and 9a, crafted gear) say what the addon does. Sections 13–15 map it onto files and say which
pieces are shared and which stay inside one file. Section 16 is what is still open.

---

## 1. Scope

**In:**
- an **Upgrades** tab at the auction house: a scan, a list per slot, filters, buying
- the best set for a budget, with a net-cost limit
- a **Consumables** tab at the auction house
- scoring through one scorer addon at a time; AuctionArmory_Pawn (Pawn) is the one there is
- bind-on-pickup gear the character's professions make, through AuctionArmory_Professions
- a settings page

**Out:**
- weights of its own
- bidding: everything is bought at buyout
- a minimap button
- a slash command
- languages other than English
- score lines in tooltips around the game (Pawn writes those)
- upgrade arrows in the bags: that is the gear scorer's job
- crafted gear that is bind-on-equip: auction-house sellers keep it at the price of its
  materials, so crafting it saves nothing
- a catalogue of the auction house's items scored ahead of time (looked at and dropped: it
  only saves the score step, 2–14 s of a 25–75 s scan, and variants "of the Tiger" can only
  be scored from a live auction's link anyway)
- lists for the account's other characters, and a mail helper for gear bought for them
  (built, then taken out on 3 December 2026: nobody shops for an alt and mails it over, and
  Pawn Forever's weights and tooltip reading follow the character being played, so an alt's
  scores would be off anyway)
- a **Sell** tab pricing the gear in the bags (built, then taken out of this repository on
  3 December 2026: its prices need a data file each player builds from an auction-history
  database this repository can't share, so it wouldn't work for anyone else as published)

---

## 2. Scoring: a scorer addon

AuctionArmory never holds weights of its own (AuctionArmory_Pawn can hand Pawn scales, below;
they are scored through Pawn like any other). Every score comes from a **scorer**: a separate
addon in its own folder, loaded on demand. AuctionArmory_Pawn is the one there is; another
can replace it without both being loaded at once.

**Layout,** as EllesmereUI ships its modules: one repository with a folder per addon at its
top (`AuctionArmory/`, `AuctionArmory_Pawn/`), each linked into `Interface/AddOns`. A
scorer's TOC has `## Dependencies: AuctionArmory` plus whatever it scores with,
`## LoadOnDemand: 1`, `## Group: AuctionArmory` (listed under AuctionArmory in the game's
AddOns list), and `## X-AuctionArmory-Scorer: <name>`, which is how AuctionArmory finds it.

**Choosing and loading** (`Scorer.lua`):
- At login AuctionArmory lists the installed scorers by that TOC field and loads the one
  chosen on the settings page, or the only one there is. The scorer hands itself over with
  `AuctionArmory.RegisterScorer`, from the one public table AuctionArmory sets up for scorers.
- Switching scorer takes a reload: a loaded addon can't be unloaded.
- With none installed, or when it can't load (Pawn missing or switched off, say), nothing is
  scored and the status lines say why, with the game's own reason.

**What a scorer gives** (the full contract is at the top of `Scorer.lua`): its name; whether
it is ready; the scales the character can be scored on, their names, and a default scale; an
item's points (nil while loading, 0 for no record); optionally the points of a set of stats
(consumables) and weapon options per scale.
It tells AuctionArmory when it is ready and when its scales change. Every call into it is
guarded: an error is reported once and reads as no answer, never as an error in the middle
of a scan. Without the optional parts, consumables are listed without a score and both hands
are allowed.

**The scale** (each character keeps its own):
1. the scale chosen in the tab's scale field, while the scorer still offers it,
2. else the scorer's default scale,
3. else the first of its scales.

### AuctionArmory_Pawn

Pawn is this scorer's dependency (`## Dependencies: AuctionArmory, Pawn`). It asks Pawn every
time, so the numbers always match what Pawn shows in its own tooltips.

**What Pawn is asked** (all confirmed present in Pawn 2.14.8):

| Need | Pawn function | Asked by |
|---|---|---|
| Is Pawn loaded and has it read its scales? | `PawnIsReady` | everything below |
| Which scales exist, and their weights | `PawnGetAllScalesEx`, `PawnCommon.Scales` | scale field, consumables |
| Pawn's record of an item, read as for sale (no enchant) | `PawnGetItemData` | gear scoring |
| An item's value on one scale | `PawnGetSingleValueFromItem` | gear scoring |
| A set of stats that is not an item (an elixir) | `PawnGetItemValue` | consumables |
| Whether the item type can have stats at all | `PawnCanItemHaveStats` | gear scoring |
| Notice when scales change | hook `PawnResetTooltips` | the change watcher |

- **A guarded wrapper:** every Pawn function is looked up by name in one table. If a Pawn
  update renames one, that reads as "Pawn not ready", not as a Lua error in the middle of a scan.
- **Pawn's answer stands:** if Pawn keeps no record of an item (a shirt, a use-only trinket),
  the item scores 0. It is not "still loading", otherwise a worn item like that would keep the
  gear snapshot from ever being complete.
- **Scales:** the choices are the scales Pawn shows (switched on in Pawn's Scale tab). The
  default is the first of them, by name, made for the talent tree the character has the most
  points in. Pawn's own `PawnFindScaleForSpec` is not asked: with two scales for a tree (Pawn's
  stock one and Pawn Forever's) it answers with either, as its table walk happens to go.
- **Pawn's weapon options are respected:** a Pawn scale can hide one-hand or two-hand
  upgrades (a tank's scale). Those options feed the hand rules in section 3.
- **Scale changes:** Pawn calls `PawnResetTooltips` for many reasons, including purely
  cosmetic ones. So the scorer keeps a text snapshot of what the scores depend on: scale
  names, weights, which characters have them switched on, the weapon options. Only when that snapshot
  changes does it rescore, once per burst of changes.
- **Tooltips belong to Pawn.** Pawn already writes the score and the upgrade % into every item
  tooltip, the rows' included.
- **Consumables:** Pawn doesn't score consumables. Their stats come from generated data
  (section 7) under the game's stat names (`ITEM_MOD_AGILITY_SHORT`). One table maps those
  to Pawn's names (`Agility`), chance ratings to Pawn's percent, health to Stamina and mana to
  Intellect where the scale weighs neither. Pawn then sums them with `PawnGetItemValue`, so a
  consumable's score is in the same points as gear. A chance that only works with weapons or
  only with spells counts on a scale of that kind: a caster's scale weighs Intellect, Spirit,
  spell damage and healing above Strength, Agility and attack power.

### The AA leveling scales (in AuctionArmory_Pawn)

The setting "Add AA Leveling Scales" under Pawn in the settings page (off by default) makes the
scorer a Pawn scale provider too, because Pawn's stock Forever scales and Pawn Forever's don't
hold up: Pawn Forever's leveling scales triple stamina for every spec, so its leveling
Protection scale counts 1 stamina as 10 strength. They live in the scorer, not an addon of
their own, so everyone with AuctionArmory_Pawn has them a tick away. They don't need Pawn
Forever; without it, Pawn reads the Forever tooltip lines it can't parse as 0, as it does for
any scale.

- **Where the weights come from:** Swing Timer's simulated weights (WoWSims Forever, level 60,
  raid target), turned into `ScaleData.lua` by `tools/make-scale-data.py`. What the sims don't
  measure is filled by rules at the top of that script, each with its source: hit at the cap =
  crit, melee expertise = hit, 1 weapon DPS = 14 attack power (forms included: Forever's
  druid forms use weapon DPS), school damage as Pawn Forever splits it, Retribution's spell
  damage from WoW Handbook.
- **Leveling:** each scale has its level-60 weights and what leveling adds (stamina, armor, a
  wand, a healer's damage spells). The addition counts in full at level 10 and fades to nothing
  by 60, recomputed at each level-up; Pawn Forever instead switches once, at 60.
- **One default per talent tree:** the first build Swing Timer lists for it, named after the
  spec alone ("(AA) Paladin: Retribution", though Swing Timer's build is "Retribution
  (Unsealed Wrath)"). The others keep Swing Timer's build name ("(AA) Warrior: Fury
  (two-hander)") and are there to switch on in Pawn. "(AA)" tells them from Pawn's stock scales, which
  have the same names. Each scale sets `ClassID`,
  `SpecID` and `Role`, which AuctionArmory_Pawn's default scale reads.
- **Left out:** tanks (the sims measure threat only; stamina comes out 0) and Shockadin (its
  spell damage isn't measured). A character that showed only a tank scale gets its class's
  first scale.
- **Swapping in, once per character:** the class's shown scales from other providers are
  hidden, and the AA scale for each tree they covered is shown. Other classes' scales and the
  player's own are left alone; afterwards the choices are the player's. What was swapped is
  kept per character (`AuctionArmory_PawnDB`).
- **Added mid-session:** ticking the setting registers the provider after Pawn has started, so
  Pawn adds the scales without the error check, totals and best gems its start-up gives every
  scale. Without those its tooltips and bag icons failed until a reload; the scales now get them
  every time they're added, before any is shown.
- **Off undoes it:** the swap is reversed for the played character at once and for each other
  one at its next login. Pawn can't drop a provider within a session; after a reload it leaves
  the provider's saved scales out of its lists and tooltips by itself.
- **Settings of a scorer:** a scorer may give `Options()` (Scorer.lua); the settings page draws
  them as ticks under the loaded scorer. This is the Pawn scorer's one.

---

## 3. Comparing with what's worn

The scorer gives one number per item. Where the item goes and how much it gains there is
AuctionArmory's job. This logic is pure: it takes a scored item and a snapshot of the worn
gear, and calls no game functions, so it can be tested offline.

- **Slot groups,** listed in the game's order. Most item types fill one slot. Rings and
  trinkets come two at a time. Everything held in the hands is one kind: a two-hander, a
  shield and two one-handers all compete for the same place.
- **Gain is measured against what it replaces:**
  - **The figure:** gain as a percent of what is there now. When the slot is empty, or what's
    there scores 0, it is shown in points instead.
  - **The noise floor:** anything under a 0.5% gain is not an upgrade.
- **Hands:**
  - a two-hander empties the off hand
  - an off-hand weapon is only offered to a character that can dual wield
  - a one-hand weapon can show up twice, once for the main hand and once for the off hand
- **How the character fills its hands:** "TWO", "ONE" or "ANY". This changes what counts as
  an upgrade. A character holding a two-hander who says "ONE" gets offered a one-hander plus a
  shield as the hands will be, without the two-hander.
- **Unique-equipped:** a second copy can't go beside the first.
- **Bought but not worn yet:** an item bought here counts as worn (section 10), so the list
  doesn't offer a second chest to replace the one in the mailbox.

---

## 4. The gear scan

Two steps:

1. **Browse:** one search for all weapons and armor. It gives one row per item and variant,
   with that row's lowest price.
2. **Score:** every row is scored from a real auction's link (`GetItemKeySampleLink`). The
   game gives none for a variant: its key names the suffix, not the bonus a link needs, so
   the link is built from the bonus that suffix is on for that item (`VariantData.lua`, from
   the game's bonus trees). Rows that can beat the worn gear become *offers*, at the row's
   lowest price; the rest drop out.

- **One request queue:** the auction house takes one request at a time, so everything that
  talks to the server goes through a single queue that waits its turn and respects
  `AUCTION_HOUSE_THROTTLED_SYSTEM_READY`.
- **The browse price is the price:** the game can only look up one item's auctions per
  search, and the server paces those searches, so checking every offer took longer than the
  scan. The list and the best set go by the browse's lowest price. The real price
  is looked up when the player presses Buy (section 9). The one exception: a shown offer
  whose row holds one of the player's own auctions is looked up, as the browse price may be
  theirs.
- **List at once:** offers go into the list as soon as step 2 finishes. The player can buy
  during the scan.
- **Level floor:** with "gear at most N levels below" (on at 5 by default), the browse query
  doesn't ask for gear below that level, so the scan gets shorter. Gear with no level
  requirement counts as level 1.
- **Level ceiling, checked as it goes:** the browse is sorted by required level, read from
  each row with `GetItemKeyRequiredLevel` (no item loading). It stops once it has read at least
  200 rows and the last 100 rows in a row are above the character's level. This only happens
  while the order holds: no more than 2% of rows out of level order, and no wearable row after
  a run of 20 above-level rows. Otherwise it reads to the end.
- **Only kinds the character can wear:** the browse asks only for the subclasses it can wear
  now or once trained. That means weapons its class can learn (plus miscellaneous weapons and
  fishing poles), rings, necks, trinkets and held items, cloth (every cloak is cloth), the
  armor it has learned, and its class's relics. Rows the server sends of other kinds are
  counted, then dropped.
- **Cheap rejections first:** a row above the character's level or of a kind it can't learn
  is dropped before its sample link, item data or tooltip is asked for.
- **What a scan covers:** after a level up, newly learned kinds or a lower level floor, the
  rows read already are reused only when the scan covered them: the level within the ceiling,
  the kinds asked for, the level floor not lower. Otherwise the list starts a new scan.
- **Scoring runs a few milliseconds per frame,** so the game stays smooth.
- **"Can equip right now"** comes from the item's tooltip data (`C_TooltipInfo`): any red
  line means no.
  - **Untrained weapons:** if the only red line is a weapon kind the character can train but
    hasn't, the item is kept aside as *untrained*. It appears once the player says they'll
    train that kind.
- **Slow item loading:** the client hadn't loaded about two rows in three when first asked.
  They are requested and read as they arrive. A few stragglers are read in the background
  while prices are checked. Many of them mean the client is still loading after a patch, so
  the scan waits and says so in the status line.
- **Scan statistics:** each scan's timings and counts are saved per character, for diagnosing
  slow scans. Nothing shows them in the game; they are read from the saved file.

APIs: `C_AuctionHouse.SendBrowseQuery`, `GetBrowseResults`, `RequestMoreBrowseResults`,
`GetItemKeySampleLink`, `SendSearchQuery`, `GetItemSearchResultInfo`,
`RequestMoreItemSearchResults`, and the `ITEM_SEARCH_RESULTS_*` and `AUCTION_HOUSE_*` events.

---

## 5. The Upgrades list

One block per slot group, with an amber heading that folds away. Columns:

| Item | Gain | Buyout | Net cost | Per point | Buy |
|---|---|---|---|---|---|

- **Net cost is the price every value judgement uses:** the buyout minus what a vendor pays
  for the item later, never below 0. An item listed at or below its vendor price costs nothing
  in the end. The per-point price, Top N and "hide worse deals" all go by
  net cost. What the player can afford, "Buyout up to" and the budget go by the buyout, because
  that is what leaves the purse now. Two offers with the same net cost per point are ordered
  by gain.
- **Item:** name in its quality color. Weapons also say how they're held ("One-Hand",
  "Two-Hand"), so mixed main-hand lists read clearly.
- **Gain:** "+49%", the gain over what is worn.
- **Per point:** net cost divided by gain, rounded to the copper. An item that costs anything
  never shows 0 (a fraction of a copper reads as 1c).
- **Prices** always show gold, silver and copper with coin icons, zeros included (0g 40s 0c),
  everywhere. A price too wide for its column gets smaller coins; the amounts are never
  shortened.
- **Row tooltip:** the item, with the worn item it replaces beside it. Nothing is added to
  either: the columns already say it.
- **Status line:** what the scan is doing and how far along it is, or why the list is short
  (left out by a filter, or not yet loaded).
- **A settings button** on the tab opens the settings page (section 12).

---

## 6. Filters

One Filters dropdown with tick boxes, on each tab. The menu stays open while you tick. The
names of the active filters are listed beside the field, so it's clear why the list looks the
way it does.

**Upgrades, the buyer's** (account settings):
- Only what I can afford
- Top N per slot by gain (N can be typed).
- Hide worse deals: a row stays only if its net cost per point is lower than that of
  everything stronger
- Gear at most N levels below the character's own (on, 5, by default): the same N for
  every character

**Upgrades, the character's** (saved on its card, so each character keeps its own):
- Buyout up to (a sum)
- Best armor type for the class: the heaviest armor it has learned
- Upgrade at least N %
- Weapons:
  - how the hands are filled (TWO / ONE / ANY)
  - which weapon kinds to offer, saved per scale

  A rogue on a Combat scale wants swords; the same rogue on a Subtlety scale wants daggers.

**Consumables** (account settings):
- Only what I can afford
- Best for me: one row per kind, its best, and nothing of no use
- Everything I can use: also lists what has no score (food, restoring potions, bandages,
  what the data doesn't know)

**Number fields in the menu:** typing a number ticks the box. Unticking keeps the number,
dimmed.

---

## 7. Consumables

**The scan:** one browse of the whole Consumables category. Each row is kept if the
character can use it (no red line) and its tooltip has a "Use:" line. There is no verify step: consumables are sold by the piece out of
one pile, so the browse row's lowest price is the price of one piece.

**What one is worth:** generated data (`ConsumableData.lua`) says, per item, what its effect
adds (stats, scored by the scorer as in section 2), how long that lasts, and what it restores
(health, mana). An armor kit's armor counts too. Mana is no use to a character without mana. One the data says nothing about is listed without a score.

**Kinds:** two consumables are of one kind when their effect text is the same but for the
numbers ("Restores 70 to 90 health." and "Restores 700 to 900 health."). Food whose bonus is
worth nothing to the character counts as plain food, all in one kind, so a warrior isn't shown
the best Intellect meal, the best Spirit meal and so on. Within a kind the best is the highest
score; without a score, the higher level asked for; then the bigger number in the text
(bandages ask for a skill, not a level).

**The list:** one block per subcategory (the game's own names: Potions, Elixirs, Flasks, Food
& Drink, Bandages, Scrolls, then what goes on gear). Subcategories with something that has a
score come first. Within one: what has a score, highest first; then what restores, health
before mana; then what the data doesn't know, highest level first; then what is of no use
(only with "Everything I can use"). The order doesn't depend on stock, so it stays put from
scan to scan. Columns:

| Item | Effect | Score | Price each | In stock | Buy |
|---|---|---|---|---|---|

**Effect** says what the buff gives, from the data, and how long it lasts: "+3 Intellect for
15 min" (food), "+25 Agility, +2% Crit for 30 min" (an elixir), "+1 Stamina, +8 Armor" (an armor
kit, for good). Chances are in percent; Attack Power that counts for ranged too is said once.
Food is bought for its buff, so the health or mana it restores and the well-fed experience bonus
are left out. This is for Potions, Elixirs, Flasks, Scrolls, Food & Drink and what goes on gear;
not Other, where a stat can be the target's (a Bag of Marbles' -25% Hit). An item the data
doesn't know all the stats of shows its use text, without "Use:", the cooldown and "Must remain
seated while eating." (food: still only its buff). The item's tooltip has the whole text.

Consumables have no net cost: they are used up, not sold back.

**Buying** goes in four steps, as on the game's Buy tab. Each is called straight from a click,
because the game only takes these requests from one:
1. **lookup:** a commodity search reads who sells how many at what price
2. **choose:** the player says how many (a stack, or what's left)
3. **quote:** the server names the price of exactly that many (`StartCommoditiesPurchase`)
4. **confirm:** the player agrees (`ConfirmCommoditiesPurchase`), or it's cancelled

Consumables that don't stack are separate auctions and are bought like gear.

**The data** comes from a script (`tools/make-consumable-data.py`) that reads the game's
tables from wago.tools for the current Forever build. It is run again when the game gets
new consumables. Which tables hold the effects is confirmed when the script is written.

---

## 8. Best set for a budget

A strip under the Upgrades list:

**[✓] Best set for [ 50 ]g [ 00 ]s  Net cost of [ 10 ]g [ 00 ]s** … *summary*

The strip finds the set of offers that, bought together, adds the most points for no more than
the budget, and for no more than the net-cost limit when one is given. A set never holds more
of a kind than can be worn at once.

- **Exact, not greedy.** For each kind of item, every way to wear its offers is tried (one,
  or two for rings and trinkets) on a copy of the gear, using the rules from section 3. The
  kinds are then combined one after another, dropping any combination that costs more and
  gives no more.
  - **Without a net limit,** that leaves a "ladder" sorted by cost. It is built once for all
    the gold you have, so a different budget just picks another rung.
  - **With a net limit,** it becomes a front over three things: buyout, net cost and gain. No
    thinning, so the result is always the best set. (Expected cost: a stall of up to
    ~0.3 s for 3 000 offers, up to ~2.7 s for loose limits on huge auction houses.)
- **Pruning:** an offer is dropped up front when, for each slot the kind has room for,
  another offer is at least as strong and costs no more, both now and in the end with a net
  limit.
- **Empty budget fields** mean all the gold you have. Empty net fields mean no limit. A net
  limit at or above the budget does nothing (net cost is never more than the buyout) and is
  shown dimmed.
- **Typing waits for a pause** (0.4 s) before the set is rebuilt with a net limit. Leaving
  the field applies it at once.
- **Buying** lowers the budget by the buyout and the net limit by the net cost.
- **While the set is shown,** the list holds only the set, and the price filters and Top N
  are greyed out. The character's own filters (armor, weapons and so on) still apply.

---

## 9. Buying gear

- A confirmation box shows the item, the buyout and the net cost. Buyout only, no bidding
  (`PlaceBid` with the buyout, from a click).
- The price is looked up when the box opens, so the box shows the real price, and again after
  buying, because more copies may be for sale at a higher price.
- The purchase is written down as *bought* (section 10).

---

## 9a. Crafted gear

A priest with Tailoring can make bind-on-pickup gear for itself that no auction house sells.
AuctionArmory_Professions knows that gear; AuctionArmory lists it on the Upgrades tab beside
what the auction house sells, as an offer whose buyout is what crafting it costs.

**The split,** as with the scorer (section 2): the crafting knowledge is a separate addon,
AuctionArmory_Professions (`## Dependencies: AuctionArmory` only, so not on Pawn: crafted
gear is scored by whichever scorer AuctionArmory has). It loads with AuctionArmory, not on
demand, because it writes down what every character knows while it is played. It hands
itself over with `AuctionArmory.RegisterCrafter`. AuctionArmory prices the materials, scores
the gear, lists it, and runs the buying. The contract is at the top of `Crafts.lua`.

**The data** (`AuctionArmory_Professions/CraftData.lua`) comes from a script
(`tools/make-craft-data.py`) that reads the game's tables from wago.tools, as the consumable
data does. Per item: every way to make it (the spell, the profession, how many one makes,
the reagents), and the recipe item that teaches it, with its skill requirement and whether
it binds on pickup. It holds the bind-on-pickup weapons and armor of Blacksmithing,
Leatherworking, Tailoring, Engineering, Enchanting and Alchemy, and the materials that go
into them followed down four steps (Bolt of Mageweave from Mageweave Cloth, bars from ore).
Build 1.60.1.71139: 377 pieces of gear, 81 materials that can be made.

**What each character knows,** saved account-wide by character (`AuctionArmory_ProfessionsDB`),
so recipes read from the profession window are remembered between sessions:
- its professions and their rank: from the game's profession list, or its skill list
- the recipes it knows: every recipe spell in the data, asked of the game (`IsPlayerSpell`);
  what the profession window lists counts too, while the character keeps the profession

**What it costs.** Each material comes the cheapest way there is:
- **vendor:** reagents a vendor sells everywhere, with no limit (threads, dyes, flux, vials,
  wood). A hand-made list in the script, plus what the character sees at merchants. The
  auction house isn't asked for these: the player buys them at a vendor.
- **auction house:** the lowest price of one, from one browse of the materials' item
  classes (trade goods, recipes, …). It runs after the gear browse, because a browse
  replaces the one before. As with gear, the browse price is the price (section 4).
- **made by the character,** when it knows the recipe, from its own materials, if that is
  cheaper than buying them.

Materials already in the bags are not counted: the cost is everything bought.

**The recipe:**
- **known:** the cost is the materials.
- **a bind-on-equip recipe** the character has the skill for: the recipe's price (auction
  house, or a vendor seen selling it) is added, and the row says "+ recipe".
- **anything else** (a bind-on-pickup recipe, a trainer's or a quest's, or not enough
  skill): not listed. Those that would be upgrades are counted in the status line:
  "Crafts left out: recipe not learned 3, the recipe needs more skill 1, no price 2."

**On the list:** a crafted row reads like any other (net cost is the cost minus what a vendor
pays for the item), says which profession makes it, and joins the best set.
Its tooltip adds the recipe, the materials to make first, and what to buy, each with its cost.
Its button says **Craft** and opens the materials box.

**The materials box:** the recipe, what to make first, and what to buy, with the source and
the cost of each. What the auction house sells has a Buy button on its line, and no
confirmation box: the count is what the craft needs, so there is nothing to choose. **Buy**
asks the server the price of that many (section 7's quote), or for a material that doesn't
stack finds the cheapest auction; the line shows that price and the button turns to
**Confirm**, which pays it. Two clicks, because the game takes the quote and the purchase each
only from a click of its own. When fewer are for sale, the line says how many, and the next
Buy asks for those. One line is asked at a time; closing the box drops an unconfirmed price.
A line shows how many are still to buy.

---

## 10. The character's card and bought gear

- **The card:** the character being played is written down on a "card" (account-wide saved
  data, by full name "First Surname": Forever has no realms), so each character keeps its own
  filters and scale.
  - **On the card:** level, class, whether it has mana, dual wield, its gear links
    (slots 1–18, to notice a change), the weapon and armor kinds it has learned, the talent
    tree with the most points, the chosen scale, and its filters from section 6.
- **Bought:** a record of gear bought here and not yet worn, each entry saying which character
  bought it. It is what section 3 counts as worn. An entry is cleared when that character
  wears the item, or when the item is clearly gone: not in its bags, bank or mail once the
  game has listed them. Only gear is recorded: consumables stack with what the player
  already has.

---

## 11. Bag arrows (taken out)

Upgrade arrows in the bags were here, from the scorer's rule (for Pawn,
`PawnShouldItemLinkHaveUpgradeArrow`), on the game's bags and EllesmereUI Bags'. Taken out on
2026-12-03: painting bag arrows is the gear scorer's job, and in practice none showed.

---

## 12. Look, settings page, saved data

- **Look:** its own style, a dark plate with a fine gold edge, gold capitals for headings,
  and gold-rimmed buttons. The frames are nine-sliced textures drawn by a script
  (`tools/make-textures.py`). The tabs sit inside the auction house window (800×538) and are
  added with LibAHTab (MIT, bundled unmodified, already handles Forever's client).
- **Settings page:** opened from the button on the Upgrades tab, and listed in the game's
  own AddOns settings. It holds the scorer to use and, under the loaded one, that scorer's own
  settings (the Pawn scorer's: "Add AA Leveling Scales"). Everything else lives on the tabs
  (filters, scale).
- **Two save files:** account settings and cards in `AuctionArmoryDB`, the per-character
  rest (scan statistics) in `AuctionArmoryCharDB`.
- **Debounced events:** gear, bags and skills fire in bursts, so the work runs once after the
  burst. Every event handler runs isolated, so an error in one doesn't stop the others.
- **Money and numbers:**
  - Money is written the game's way, with coin icons and no zero parts.
  - Small gains keep about two significant digits ("+0.048", not "+0").
- **English only.** Text is written where it is used; there is no strings table. Where the
  game has its own word (slot names, subcategory names, stat names), that is used.
- **Lua 5.1 limit:** a chunk can have at most 200 local variables, and one big UI file
  reaches that quickly. Files stay small with one job each, so this never comes close.

---

## 13. Files

Load order is the TOC order. Sizes are rough guesses, to show which files are small enough
to keep everything inline.

| File | Owns | Game calls? | ~Lines |
|---|---|---|---|
| `Libs/LibStub`, `Libs/LibAHTab` | third-party, unmodified | | |
| `Core.lua` | namespace, saved-data defaults, isolated event dispatch, messages between files, debounce, item-load waiting, number text | yes | 200 |
| `Scorer.lua` | finding and loading the scorer, the public table scorers register with (and `Internals`, AuctionArmory's namespace for companion addons kept elsewhere), guarded calls into the scorer, the status text when there is none | yes | 200 |
| `Roster.lua` | the played character's card: writing it, what it can wear, its weapon kinds | yes | 300 |
| `Bought.lua` | the bought-not-worn record: add, clear | yes | 120 |
| `Usable.lua` | reading an item's tooltip lines: now / later (level only) / untrained / no | yes | 150 |
| `Gear.lua` | the gear snapshot: worn items (plus bought ones) scored on a scale | yes | 150 |
| `Compare.lua` | slot groups, hand rules, unique-equipped, gain and noise floor | no | 250 |
| `Queue.lua` | the one auction-house request queue: turns, throttle, timeouts, retries | yes | 150 |
| `Scan.lua` | gear scan steps 1–2, candidates, slow-loading rows, scan statistics | yes | 500 |
| `Prices.lua` | real prices: before and after a purchase, and for rows holding the player's own auctions | yes | 200 |
| `Results.lua` | offers into rows: net cost, per point, Top N, hide worse deals, character filters, the "left out" summary | no | 300 |
| `Plan.lua` | best set: ladder, 3-D front, pruning, choosing a rung | no | 350 |
| `ConsumableData.lua` | generated, not written by hand | no | data |
| `ConsumableScan.lua` | consumables browse and the can-use check | yes | 200 |
| `Consumables.lua` | kinds, values, order, best per kind, rows | no | 250 |
| `Buy.lua` | gear purchase, the four consumable steps | yes | 250 |
| `Widgets.lua` | the look and the parts: nine-slice frames, text, buttons, tick boxes, money fields, list rows, money text with fitting | yes | 450 |
| `Filters.lua` | the Filters dropdown and its menu, for both tabs | yes | 450 |
| `UpgradesTab.lua` | the Upgrades tab: list, row tooltip, status line, scale field, scan and settings buttons | yes | 600 |
| `BudgetStrip.lua` | the strip under the Upgrades list | yes | 250 |
| `ConsumablesTab.lua` | the Consumables tab | yes | 400 |
| `BuyBox.lua` | the confirmation box, gear and consumables | yes | 200 |
| `Crafts.lua` | the crafter's registration, pricing the materials (one browse), crafts as scored offers, the crafts left out | yes | 300 |
| `CraftBox.lua` | the materials box (buying its lines), and the cost lines of a crafted row's tooltip | yes | 400 |
| `Settings.lua` | the settings page and its entry in the game's AddOns settings, the scorers and the loaded one's settings | yes | 250 |

The scorer, `AuctionArmory_Pawn/`:

| File | Owns | Game calls? | ~Lines |
|---|---|---|---|
| `ScaleData.lua` | the AA leveling scales: generated, not written by hand | no | data |
| `Scales.lua` | the AA leveling scales: the Pawn scale provider, weights for the character's level, the swap per character and undoing it, level-ups | yes | 200 |
| `Pawn.lua` | everything else that touches Pawn: guarded wrapper, the character's scales and the default one, item value, stat-set value and its name table, weapon options, change watcher, the setting | yes | 350 |

The crafter, `AuctionArmory_Professions/`:

| File | Owns | Game calls? | ~Lines |
|---|---|---|---|
| `CraftData.lua` | generated, not written by hand | no | data |
| `Cost.lua` | what a character can craft and what it costs: cheapest source per material, made materials followed down, the recipe | no | 250 |
| `Professions.lua` | what each character knows (professions, ranks, recipes, the profession window), vendor prices seen at merchants, the crafter contract | yes | 300 |

Outside the addons, at the repository's top:
- `tools/test.lua`: offline tests of the files with no game calls (Compare, Results, Plan,
  Consumables), run with `lua5.1`. Plan is checked against brute force.
- `tools/test-crafts.lua`: offline tests of AuctionArmory_Professions' Cost, and of the
  generated craft data
- `tools/test-scales.lua`: offline tests of the AA leveling scales: the generated data, the
  fade with level, the setting on and off in a stand-in Pawn
- `tools/make-consumable-data.py`, `tools/make-craft-data.py`, `tools/make-variant-data.py`,
  `tools/make-scale-data.py`, `tools/make-textures.py`
- `NOTES.md`: how to maintain it (regenerating data, re-running tests after a Pawn update).

---

## 14. Shared pieces

A piece is shared, and gets a function of its own that other files call, only when at least
two files need it. Everything else stays inline in the one file that uses it (section 15).

| Shared piece | Lives in | Used by |
|---|---|---|
| Event dispatch, messages | Core | nearly every file |
| Debounce (run once after a burst) | Core | Roster, Gear, Bags, BudgetStrip typing |
| Waiting for the client to load an item | Core | Scan, ConsumableScan, Gear, Bags |
| Number text (two significant digits) | Core | UpgradesTab, ConsumablesTab, BudgetStrip |
| Scorer calls | Scorer | Gear, Scan, Consumables, Bags, Filters, UpgradesTab, ConsumablesTab, Settings |
| The character's card | Roster | Gear, Usable, Filters, Bought, Scan, UpgradesTab, ConsumablesTab |
| Bought record | Bought | Gear, Buy |
| Tooltip-line reading | Usable | Scan, Prices, ConsumableScan, Bags |
| Gear snapshot | Gear | Scan, Results, Plan, UpgradesTab (row tooltip) |
| Where an item goes, and its gain | Compare | Scan, Results, Plan |
| Net cost | Results | Results, Plan, Prices, BuyBox, BudgetStrip |
| Request queue | Queue | Scan, Prices, ConsumableScan, Buy |
| UI parts, money text | Widgets | UpgradesTab, ConsumablesTab, BudgetStrip, BuyBox, Filters, Settings |
| Filters menu | Filters | UpgradesTab, ConsumablesTab |
| Confirmation box | BuyBox | UpgradesTab, ConsumablesTab |
| Craft offers, materials pricing | Crafts | Scan, UpgradesTab, Settings |

---

## 15. Kept inside one file

These have one user, so they get no helper of their own and nothing is prepared for a
second user:

- browse paging and row bookkeeping (Scan)
- the skip rules (Prices)
- the ladder, the front and pruning (Plan)
- effect-text kinds and their order (Consumables)
- the four commodity steps (Buy)
- price fitting (Widgets' money text)
- scan statistics (Scan)

Not built at all, because nothing needs it: a strings table, a slash command, a general
migration system (the one migration so far, to version 2, is a few lines in Core), a general
interface for bag addons, thinning of the best-set search, importing another addon's saved
data.

---

## 16. Decided while building

1. **Settings page form:** a page inside the game's own Settings window (AddOns list), drawn
   with the addon's own parts. The button on each tab opens it.
2. **Prices are looked up at Buy only** (section 4), not for every offer the list shows.
   Earlier, every shown offer was looked up after the scan; that took longer than the scan.
3. **Untrained weapons** are ticked on in the Filters menu's weapon kinds, where each one says
   "(not trained yet)".
4. **First scan:** a tab scans on its own the first time it is shown at each visit to the
   auction house. The Scan button starts the next one.
5. **Scoring moved into a scorer addon** (section 2): Pawn's part is AuctionArmory_Pawn,
   loaded on demand, so another scorer can replace it without both being loaded. The
   repository holds one folder per addon, as EllesmereUI ships its modules.
6. **Crafted gear** (section 9a) is bind-on-pickup only: bind-on-equip crafts are sold on the
   auction house at about the price of their materials. Vendor reagents are bought at a
   vendor, and materials in the bags are not counted. Crafts whose recipe can't be bought
   are left out of the list and counted in the status line.
