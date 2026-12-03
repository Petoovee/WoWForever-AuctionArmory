# AuctionArmory: design

AuctionArmory is a WoW Forever addon that finds upgrades on the auction house. It scores gear
through a scorer addon (AuctionArmory_Pawn, which uses the player's Pawn scales) and shows the
best buys slot by slot. With AuctionArmory_Professions it also lists the bind-on-pickup gear
the character's professions can make, priced by its materials. It can put together the
best set of upgrades for a budget, and lists the consumables worth buying. With
AuctionArmory_Selling it also works out what the gear in the bags is worth, and posts it.

**Status:** built (version 1.0.0). The offline tests and the smoke test pass; it has not been
tried in the game yet. `NOTES.md` lists what still needs confirming there.

Target: WoW Forever client, TOC interface 16001, Lua 5.1. Pawn 2.14.8 is installed (for AuctionArmory_Pawn).

Sections 1–12 (and 9a, crafted gear, and 9b, selling gear) say what the addon does. Sections 13–15 map it onto files and say which
pieces are shared and which stay inside one file. Section 16 is what is still open.

---

## 1. Scope

**In:**
- an **Upgrades** tab at the auction house: a scan, a list per slot, filters, buying
- the best set for a budget, with a net-cost limit
- a **Consumables** tab at the auction house
- scoring through one scorer addon at a time; AuctionArmory_Pawn (Pawn) is the one there is
- bind-on-pickup gear the character's professions make, through AuctionArmory_Professions
- a **Sell** tab: what the gear in the bags is worth, and posting it, through
  AuctionArmory_Selling
- lists for the account's other characters
- a mail helper for gear bought for another character
- upgrade arrows in the bags, the game's and EllesmereUI Bags'
- a settings page

**Out:**
- weights of its own
- bidding: everything is bought at buyout
- a minimap button
- a slash command
- languages other than English
- score lines in tooltips around the game (Pawn writes those)
- bag addons other than EllesmereUI Bags
- crafted gear that is bind-on-equip: auction-house sellers keep it at the price of its
  materials, so crafting it saves nothing
- a catalogue of the auction house's items scored ahead of time (looked at and dropped: it
  only saves the score step, 2–14 s of a 25–75 s scan, and variants "of the Tiger" can only
  be scored from a live auction's link anyway)

---

## 2. Scoring: a scorer addon

AuctionArmory never holds weights of its own. Every score comes from a **scorer**: a separate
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
it is ready; the scales a character can be scored on, their names, and a default scale; an
item's points (nil while loading, 0 for no record); optionally the points of a set of stats
(consumables), weapon options per scale, the bag-arrow rule, and muting its own tooltip lines.
It tells AuctionArmory when it is ready and when its scales change. Every call into it is
guarded: an error is reported once and reads as no answer, never as an error in the middle
of a scan. Without the optional parts, consumables are listed without a score, both hands
are allowed, and there are no bag arrows.

**Scale per character:**
1. the scale chosen for that character in the tab's scale field,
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
| Should a bag item have an upgrade arrow? | `PawnShouldItemLinkHaveUpgradeArrow` | bag arrows |
| Notice when scales change | hook `PawnResetTooltips` | the change watcher |

- **A guarded wrapper:** every Pawn function is looked up by name in one table. If a Pawn
  update renames one, that reads as "Pawn not ready", not as a Lua error in the middle of a scan.
- **Pawn's answer stands:** if Pawn keeps no record of an item (a shirt, a use-only trinket),
  the item scores 0. It is not "still loading", otherwise a worn item like that would keep the
  gear snapshot from ever being complete.
- **Scales:** the default scale is Pawn's scale for the talent tree the character had the most
  points in. For the character being played, the choices are the scales Pawn shows. For another
  character, Pawn's own notes say which scales that character has switched on
  (`PerCharacterOptions`, account-wide). With no notes, the class's scales are used.
- **Pawn's weapon options are respected:** a Pawn scale can hide one-hand or two-hand
  upgrades (a tank's scale). Those options feed the hand rules in section 3.
- **Scale changes:** Pawn calls `PawnResetTooltips` for many reasons, including purely
  cosmetic ones. So the scorer keeps a text snapshot of what the scores depend on: scale
  names, weights, which characters have them, the weapon options. Only when that snapshot
  changes does it rescore, once per burst of changes.
- **Tooltips belong to Pawn.** Pawn already writes the score and the upgrade % into every item
  tooltip for the character being played. The exception is a row of a list made for another
  character: Pawn's lines would describe the wrong character, so they are muted for that
  tooltip only. Pawn's own two tooltip options are flipped for the duration of the call and
  always restored.
- **Consumables:** Pawn doesn't score consumables. Their stats come from generated data
  (section 7) under the game's stat names (`ITEM_MOD_AGILITY_SHORT`). One table maps those
  to Pawn's names (`Agility`), chance ratings to Pawn's percent, health to Stamina and mana to
  Intellect where the scale weighs neither. Pawn then sums them with `PawnGetItemValue`, so a
  consumable's score is in the same points as gear. A chance that only works with weapons or
  only with spells counts on a scale of that kind: a caster's scale weighs Intellect, Spirit,
  spell damage and healing above Strength, Agility and attack power.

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
- **Bought but not worn yet:** an item bought here counts as worn by the character it was
  bought for (section 10), so the list doesn't offer a second chest to replace the one on
  its way.

---

## 4. The gear scan

Two steps:

1. **Browse:** one search for all weapons and armor. It gives one row per item and variant,
   with that row's lowest price.
2. **Score:** every row is scored from a real auction's link (`GetItemKeySampleLink`; a link
   built from the row's key would lose the variant). Rows that can beat the worn gear become
   *offers*, at the row's lowest price; the rest drop out.

- **One request queue:** the auction house takes one request at a time, so everything that
  talks to the server goes through a single queue that waits its turn and respects
  `AUCTION_HOUSE_THROTTLED_SYSTEM_READY`.
- **The browse price is the price:** the game can only look up one item's auctions per
  search, and the server paces those searches, so checking every offer took longer than the
  scan. The list, the picks and the best set go by the browse's lowest price. The real price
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
- **What a scan covers:** a list for another character reuses the rows only when the scan
  covered it: its level within the ceiling, its kinds asked for, its level floor not lower.
  Otherwise the list starts a new scan for it.
- **Scoring runs a few milliseconds per frame,** so the game stays smooth.
- **"Can equip right now"** comes from the item's tooltip data (`C_TooltipInfo`): any red
  line means no.
  - **Untrained weapons:** if the only red line is a weapon kind the character can train but
    hasn't, the item is kept aside as *untrained*. It appears once the player says they'll
    train that kind.
  - **Other characters:** for a list made for one, the same lines are judged from what that
    character's card knows.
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

| Item | Pick | Gain | Buyout | Net cost | Per point | Buy |
|---|---|---|---|---|---|---|

- **Net cost is the price every value judgement uses:** the buyout minus what a vendor pays
  for the item later, never below 0. An item listed at or below its vendor price costs nothing
  in the end. The per-point price, the Best value pick, Top N and "hide worse deals" all go by
  net cost. What the player can afford, "Buyout up to" and the budget go by the buyout, because
  that is what leaves the purse now. Two offers with the same net cost per point are ordered
  by gain.
- **Item:** name in its quality color. Weapons also say how they're held ("One-Hand",
  "Two-Hand"), so mixed main-hand lists read clearly.
- **Picks:**
  - **Best upgrade:** the biggest gain.
  - **Best value:** the lowest net cost per point. It only counts items that give at least
    25% of the slot's best gain, so a +0.1 upgrade for 2 copper never wins.
  - **Best of both:** when one item is both.
- **Gain:** "+49%", the gain over what is worn.
- **Per point:** net cost divided by gain, rounded to the copper. An item that costs anything
  never shows 0 (a fraction of a copper reads as 1c).
- **Prices** always show gold, silver and copper with coin icons, zeros included (0g 40s 0c),
  everywhere. A price too wide for its column gets smaller coins; the amounts are never
  shortened.
- **Row tooltip:** the item, with the worn item it replaces beside it (the alt's item when
  the list is for an alt). Nothing is added to either: the columns already say it.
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
- Top N per slot (N can be typed). Always keeps the best upgrade and the best value.
- Hide worse deals: a row stays only if its net cost per point is lower than that of
  everything stronger
- Gear at most N levels below the character's own (on, 5, by default): the same N for
  every character

**Upgrades, the character's** (saved on that character's card, so they follow the character
whoever is shopping for it):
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
character can use it (no red line, or for an alt nothing its card falls short of) and its
tooltip has a "Use:" line. There is no verify step: consumables are sold by the piece out of
one pile, so the browse row's lowest price is the price of one piece.

**What one is worth:** generated data (`ConsumableData.lua`) says, per item, what its effect
adds (stats, scored by the scorer as in section 2) and what it restores (health, mana). Mana is no
use to a character without mana. One the data says nothing about is listed without a score.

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

**Effect** is the item's use text without "Use:" and a trailing cooldown. Food and drink with
a well-fed buff say only the buff ("Well fed: 3 Intellect"): they are bought for it, so the
health or mana they restore, the buff's 15 minutes and the 5% experience bonus are left out.
The item's tooltip still has the whole text.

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

**What each character knows,** saved account-wide (`AuctionArmory_ProfessionsDB`) so lists
for an alt work too:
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
pays for the item), says which profession makes it, and joins the picks and the best set.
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
A line shows how many are still to buy. For another character the box says that it has to make the item
itself (it binds when made), so the materials go over by mail.

## 9b. Selling gear

Gear rarely comes twice, and its variants ("of the Tiger", "of the Owl") are worth very
different amounts: on EU Horde the dearest variant of an item asks 6.5 times the cheapest
(median over items). So a piece's price can't be the item's market value, and it shouldn't be
"1 copper under the cheapest": that only follows whoever posted lowest. AuctionArmory_Selling
works out what the piece itself is worth.

**The split,** as with the crafter (9a): the knowing is a separate addon, AuctionArmory_Selling
(`## Dependencies: AuctionArmory`), loaded with AuctionArmory. It hands itself over with
`AuctionArmory.RegisterSeller` and answers one question, what a link is worth. AuctionArmory
lists the bags, asks the auction house, advises and posts. The contract is at the top of
`Sell.lua`. Without a seller there is no Sell tab.

**The data** (`AuctionArmory_Selling/SellData.lua`) comes from `tools/make-sell-data.py`. It
reads an UltimateAH history database (per house and day, the lowest ask of each item and of
each variant, keyed `10261:b12718`) and the game's item tables from wago.tools. Forever's
ItemSparse lacks most old items, so Classic Era's fills in. Per item and per variant it keeps
the median lowest ask of the last 14 days and the days it was listed. It is built from other
people's data, so it stays on the player's computer: `.gitignore` keeps it out of the
repository.

**The models.** Two sets of gradient-boosted trees (150 trees of 15 leaves), trained by the
script and written out as tables the addon walks:
- **M1**, for a variant: the item's level, required level, quality, kind, slot and vendor
  price, the suffix's stats (each stat's share of the item's stat budget, from `ItemBonus`),
  and the item's own price (all its variants together). On items it wasn't trained on it is
  off by 16% (median), within 25% two times in three.
- **M0**, for anything else: the same without the item's price. 21% off.

Tried and left out: Pawn values of the suffix (1–2 points better, but they need Pawn's scales
outside the game), and the item's details alone (33% off: the suffix is most of the price).
Blues and epics mostly have fixed stats, so for them the item's own history is the variant's.

**Worth** = the variant's own price and the model's, weighed by days seen: own price × days
(up to 14) against the estimate × 3. A variant listed every day keeps mostly its own price; one
never seen gets the estimate. An item without variants weighs its own price against M0 the same
way. A suffix the data doesn't know gets the item's price, all variants together.

**What is listed now.** When the tab opens, one item search per variant in the bags (through the
queue; Check asks again): the cheapest buyout of the same variant by others (bonuses compared
from the links), how many, the other variants, and ours.

**The advice** (`SellAdvice.lua`, constants at its top):
- **Vendor** when posting gains under 5 silver over a vendor, on average: it sells (taken as
  1 in 2) and pays the worth less the 5% cut, or doesn't, loses the deposit, and goes to a
  vendor anyway.
- **Hold** when someone lists the same variant under 85% of its worth: ours would wait behind
  it and lose a deposit each time it runs out.
- **Post** otherwise, at its worth (whole silver from 1 gold), never undercutting.

**Posting:** Post, then Sure? within 4 seconds; one piece, buyout only, 12, 24 or 48 hours
(the button beside Check; saved). The post is the first thing the second click does.

---

## 10. Other characters and the mail helper

- **Character cards:** every character is written down on a "card" (account-wide saved data)
  while it's being played. The game only reports on the logged-in character, so an alt has to
  be logged in once before lists can be made for it.
  - **On the card:** level, class, race, whether it has mana, dual wield, its gear links
    (slots 1–18), the weapon and armor kinds it has learned, the chosen scale, and its
    filters from section 6.
- **Lists for an alt:** the scale field also lists other characters, and picking one makes
  the lists for that character. Characters are named by full name ("First Surname"). Forever
  has no realms.
- **Forgetting a character:** on the settings page.
- **Bought:** one account-wide record of gear bought here and not yet worn, each entry saying
  which character it is for. It is what section 3 counts as worn, and what the mail helper
  sends. An entry is cleared when that character wears the item, or when the item is clearly
  gone: not in that character's bags, bank or mail once the game has listed them. Only gear
  is recorded. Consumables stack with what the player already has, and a stack can't be split
  into "bought for the other one" and "mine".
- **The mail helper:** at a mailbox, a strip with one button per alt that has bought items in
  your bags. A button opens Send Mail, fills in the name and a subject and attaches the items
  the way a right-click does. You still press Send yourself. An entry sent in a letter, by the
  button or by hand, is marked as on its way to that character.

---

## 11. Bag arrows

- **The rule is the scorer's** (its `IsUpgrade`; no arrows with a scorer that has none). For
  Pawn it is `PawnShouldItemLinkHaveUpgradeArrow`, the same judgement as the upgrade % in
  Pawn's tooltip, so an arrow always agrees with what hovering the item says. Pawn's own arrow
  doesn't reach this game's bags; ours does.
  - **Green:** an upgrade, and nothing in its tooltip is red: it can be put on now.
  - **Grey:** an upgrade whose only red line is the level: one to keep for later.
  - Anything else red (class, skill, reputation, armor not learned): no arrow.
- **The game's bags and bank:** the arrow is the game's own upgrade-arrow art, drawn on a
  texture of our own in the place the slot has for it, so an addon that hides the game's
  arrow doesn't take ours with it.
- **EllesmereUI Bags:** it hides the game's bag windows and draws its own. Its slots get the
  same arrow through its hook for other addons (`EUI_Bags:RegisterItemOverlayIcon(name, func)`;
  the arrow goes on `button._textOverlay`). We never ask it to redraw, because its redraw
  re-sorts the bags. Instead we keep what each slot was last drawn with and repaint our own
  arrows when the answers change.
- **When answers change:** gear, level, skills or the scorer's scales, once per burst. Items the
  client hasn't loaded yet are retried a few times.
- **Off switch** on the settings page.

---

## 12. Look, settings page, saved data

- **Look:** its own style, a dark plate with a fine gold edge, gold capitals for headings,
  and gold-rimmed buttons. The frames are nine-sliced textures drawn by a script
  (`tools/make-textures.py`). The tabs sit inside the auction house window (800×538) and are
  added with LibAHTab (MIT, bundled unmodified, already handles Forever's client).
- **Settings page:** opened from the button on the Upgrades tab, and listed in the game's
  own AddOns settings. It holds the characters on the account, each with a Forget button,
  and the bag-arrow switch. Everything else lives on the tabs (filters, scale).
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
| `Scorer.lua` | finding and loading the scorer, the public table scorers register with, guarded calls into the scorer, the status text when there is none | yes | 200 |
| `Roster.lua` | character cards: writing the played one, reading any, forgetting, whom the lists are for | yes | 300 |
| `Bought.lua` | the bought-not-worn record: add, mark sent, clear | yes | 120 |
| `Usable.lua` | reading an item's tooltip lines: now / later (level only) / untrained / no, for the played character or a card | yes | 150 |
| `Gear.lua` | the gear snapshot: worn items (plus bought ones) scored on a scale, for the played character or a card | yes | 150 |
| `Compare.lua` | slot groups, hand rules, unique-equipped, gain and noise floor | no | 250 |
| `Queue.lua` | the one auction-house request queue: turns, throttle, timeouts, retries | yes | 150 |
| `Scan.lua` | gear scan steps 1–2, candidates, slow-loading rows, scan statistics | yes | 500 |
| `Prices.lua` | real prices: before and after a purchase, and for rows holding the player's own auctions | yes | 200 |
| `Results.lua` | offers into rows: net cost, per point, picks, Top N, hide worse deals, character filters, the "left out" summary | no | 300 |
| `Plan.lua` | best set: ladder, 3-D front, pruning, choosing a rung | no | 350 |
| `ConsumableData.lua` | generated, not written by hand | no | data |
| `ConsumableScan.lua` | consumables browse and the can-use check | yes | 200 |
| `Consumables.lua` | kinds, values, order, best per kind, rows | no | 250 |
| `Buy.lua` | gear purchase, the four consumable steps | yes | 250 |
| `Bags.lua` | arrow rule and the game's bag and bank buttons | yes | 200 |
| `BagsEllesmere.lua` | the EllesmereUI Bags hook only | yes | 120 |
| `Mail.lua` | the mailbox strip, filling a letter, noticing what was sent | yes | 300 |
| `Widgets.lua` | the look and the parts: nine-slice frames, text, buttons, tick boxes, money fields, list rows, money text with fitting | yes | 450 |
| `Filters.lua` | the Filters dropdown and its menu, for both tabs | yes | 450 |
| `UpgradesTab.lua` | the Upgrades tab: list, row tooltip, status line, scale field, scan and settings buttons | yes | 600 |
| `BudgetStrip.lua` | the strip under the Upgrades list | yes | 250 |
| `ConsumablesTab.lua` | the Consumables tab | yes | 400 |
| `BuyBox.lua` | the confirmation box, gear and consumables | yes | 200 |
| `SellAdvice.lua` | post, hold or vendor for one piece, and its price | no | 90 |
| `Sell.lua` | the seller's registration, the gear in the bags, what is listed now (item searches), posting | yes | 300 |
| `SellTab.lua` | the Sell tab | yes | 330 |
| `Crafts.lua` | the crafter's registration, pricing the materials (one browse), crafts as scored offers, the crafts left out | yes | 300 |
| `CraftBox.lua` | the materials box (buying its lines), and the cost lines of a crafted row's tooltip | yes | 400 |
| `Settings.lua` | the settings page and its entry in the game's AddOns settings | yes | 200 |

The scorer, `AuctionArmory_Pawn/`:

| File | Owns | Game calls? | ~Lines |
|---|---|---|---|
| `Pawn.lua` | everything that touches Pawn: guarded wrapper, scales per character and the default scale, item value, stat-set value and its name table, weapon options, the bag-arrow rule, change watcher, tooltip muting | yes | 340 |

The crafter, `AuctionArmory_Professions/`:

| File | Owns | Game calls? | ~Lines |
|---|---|---|---|
| `CraftData.lua` | generated, not written by hand | no | data |
| `Cost.lua` | what a character can craft and what it costs: cheapest source per material, made materials followed down, the recipe | no | 250 |
| `Professions.lua` | what each character knows (professions, ranks, recipes, the profession window), vendor prices seen at merchants, the crafter contract | yes | 300 |

The seller, `AuctionArmory_Selling/`:

| File | Owns | Game calls? | ~Lines |
|---|---|---|---|
| `SellData.lua` | generated on the player's computer, not in the repository | no | data |
| `Model.lua` | links, the data, walking the trees, worth | no | 200 |
| `Selling.lua` | the item's facts from the game when the data lacks them, the seller contract | yes | 60 |

Outside the addons, at the repository's top:
- `tools/test.lua`: offline tests of the files with no game calls (Compare, Results, Plan,
  Consumables), run with `lua5.1`. Plan is checked against brute force.
- `tools/test-crafts.lua`: offline tests of AuctionArmory_Professions' Cost, and of the
  generated craft data
- `tools/test-selling.lua`: offline tests of AuctionArmory_Selling's Model and of the advice,
  and of SellData.lua when there is one
- `tools/make-consumable-data.py`, `tools/make-craft-data.py`, `tools/make-sell-data.py`,
  `tools/make-textures.py`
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
| Character cards | Roster | Gear, Usable, Filters, Mail, Bought, UpgradesTab, Settings |
| Bought record | Bought | Gear, Buy, Mail |
| Tooltip-line reading | Usable | Scan, Prices, ConsumableScan, Bags |
| Gear snapshot | Gear | Scan, Results, Plan, UpgradesTab (row tooltip) |
| Where an item goes, and its gain | Compare | Scan, Results, Plan |
| Net cost | Results | Results, Plan, Prices, BuyBox, BudgetStrip |
| Request queue | Queue | Scan, Prices, ConsumableScan, Buy |
| UI parts, money text | Widgets | UpgradesTab, ConsumablesTab, BudgetStrip, BuyBox, Filters, Mail, Settings |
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
- matching sent letters to bought entries (Mail)
- the EllesmereUI hook and its repaint bookkeeping (BagsEllesmere)
- muting the scorer's tooltip lines (the scorer's Muted, called only by the row tooltips)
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
