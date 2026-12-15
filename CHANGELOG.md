# AuctionArmory changelog

## Unreleased

- **Simulated best set (testing, off by default).** A new setting, "Simulate the best set", under
  Gear Judge in "Scored with" on the settings page. With Gear Judge as the scorer, the best set
  is then the best outfit from what you wear and the offers within the budget, scored as Gear
  Judge scores the whole character: hit past a cap, set bonuses and meta gems count, so two
  items that are each the best alone are no longer picked together when they are worth less
  together, and set pieces, or a one-hander and an off-hand, that aren't upgrades alone can be
  picked together.
- **Frame rate while working:** scanning and the simulated best set now work as much per frame
  as keeps the game at a frame rate you set on the settings page (59 unless changed), instead
  of a fixed few milliseconds.
- Consumables: scopes, sharpening stones and weightstones are scored, as more damage per
  second on a worn weapon they fit (a scope on a bow, gun or crossbow).
- Settings page: a scorer is no longer marked "can't load" just because it loads on demand.
- Best set: a shield is no longer passed over because a stronger, cheaper one-hander could go
  in the off hand; the set can now be that one-hander in the main hand beside the shield.

## 1.2.0

- **New scorer: AuctionArmory Connector: Gear Judge.** Scores your lists with Sharpie's Gear
  Judge instead of Pawn: an item's points are Gear Judge's own score for it, and the profile Gear
  Judge judges you by is the scale. Consumables are scored too. Pick it under "Scored with" on the
  settings page (a switch takes a reload).
- The scorers are now named **AuctionArmory Connector: Pawn** and **AuctionArmory Connector: Gear
  Judge** in the AddOns list.
- With no scorer picked, AuctionArmory uses the first one that can load, so the Pawn connector
  when Sharpie's Gear Judge isn't installed. The settings page marks a scorer that can't load.
- **The AA leveling scales are gone.** A character that turned them on gets its class's own Pawn
  scales shown again at its next login.

## 1.1.2

- Upgrades tab: when the game compares items (Shift held, or its option to always compare), a
  row's tooltip leaves both worn rings or trinkets where the game puts them, instead of moving one
  on top of the other.

## 1.1.1

- AA leveling scales: turning them on mid-session no longer leaves Pawn's tooltips and bag icons
  failing until a reload.
- Releases are packaged by CurseForge.
