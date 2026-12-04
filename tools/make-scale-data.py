#!/usr/bin/env python3
"""Writes AuctionArmory_Pawn/ScaleData.lua: the AA leveling scales, Pawn scales for WoW Forever, from simulated stat weights.

Source: Swing Timer's stat weights (https://swingtimer.com/wow-forever/stat-weights/), simulated at
level 60 against a level 63 raid target with WoWSims Forever (healers: Forever Sims and a reference
model). Each build lists a handful of stats as "points of the reference stat" (attack power, ranged
attack power, spell power or healing); chances are per 1%, as in Pawn on Forever.

The sims leave gaps. The rules that fill them are here, in one place (RULES below), so a new set of
sims is one run of this script:
  - hit the sim measured at the cap (0) is worth as much as crit: below the cap a percent of either
    turns about a percent of attacks into more damage;
  - expertise (melee) is worth as much as hit: from behind, 1% less dodge is 1% more attacks landing;
  - 1 weapon DPS = 14 attack power (ranged: 14 ranged attack power). Cat and bear count it too: on
    Forever, weapon DPS powers the forms;
  - mana per 5 for a damage dealer is worth 1.5 intellect;
  - school damage (+shadow damage) is the spec's share of spell damage, as Pawn Forever (MIT,
    turlockmike) splits it;
  - Retribution's spell damage, which its sim doesn't measure, is WoW Handbook's (2.64 attack power;
    https://wowhandbook.com/classes/paladin/stat-priority/);
  - leveling: stamina and armor count for more, and wands and (for healers) damage spells count,
    fading to the level-60 values by level 60 (the "leveling" table is what is added at level 10).
Left out: tanks (their sims measure threat only, stamina comes out 0) and Shockadin (its spell
damage isn't measured, and it lives on it).

Each scale is divided by its main stat, so that stat is 1.

Run from the repository's top folder:   python3 tools/make-scale-data.py [--json stat-weights.json]
The download is only read as data.
"""
import argparse
import json
import os
import urllib.request

SOURCE = "https://swingtimer.com/data/answers/stat-weights.json"
UA = {"User-Agent": "AuctionArmory-data-script"}
OUT = os.path.join("AuctionArmory_Pawn", "ScaleData.lua")

# Swing Timer's spec -> Pawn's class file name, class ID, spec ID (Pawn Forever numbers them the same
# way), kind of scale, the spec's name. The default build of a spec is named after the spec alone
# ("Paladin: Retribution (AA)"); the others keep Swing Timer's build name ("Warrior: Fury
# (two-hander) (AA)"). "(AA)" tells them from Pawn's stock scales, which have the same names.
SPECS = {
    "warrior-arms":         ("WARRIOR", 1, 1, "melee", "Arms"),
    "warrior-fury":         ("WARRIOR", 1, 2, "melee", "Fury"),
    "paladin-holy":         ("PALADIN", 2, 1, "healer", "Holy"),
    "paladin-retribution":  ("PALADIN", 2, 3, "melee", "Retribution"),
    "hunter-beast-mastery": ("HUNTER", 3, 1, "hunter", "Beast Mastery"),
    "hunter-marksmanship":  ("HUNTER", 3, 2, "hunter", "Marksmanship"),
    "hunter-survival":      ("HUNTER", 3, 3, "hunter", "Survival"),
    "rogue-assassination":  ("ROGUE", 4, 1, "melee", "Assassination"),
    "rogue-combat":         ("ROGUE", 4, 2, "melee", "Combat"),
    "rogue-subtlety":       ("ROGUE", 4, 3, "melee", "Subtlety"),
    "priest-discipline":    ("PRIEST", 5, 1, "healer", "Discipline"),
    "priest-holy":          ("PRIEST", 5, 2, "healer", "Holy"),
    "priest-shadow":        ("PRIEST", 5, 3, "caster", "Shadow"),
    "shaman-elemental":     ("SHAMAN", 7, 1, "caster", "Elemental"),
    "shaman-enhancement":   ("SHAMAN", 7, 2, "melee", "Enhancement"),
    "shaman-restoration":   ("SHAMAN", 7, 3, "healer", "Restoration"),
    "mage-arcane":          ("MAGE", 8, 1, "caster", "Arcane"),
    "mage-fire":            ("MAGE", 8, 2, "caster", "Fire"),
    "mage-frost":           ("MAGE", 8, 3, "caster", "Frost"),
    "warlock-affliction":   ("WARLOCK", 9, 1, "caster", "Affliction"),
    "warlock-demonology":   ("WARLOCK", 9, 2, "caster", "Demonology"),
    "warlock-destruction":  ("WARLOCK", 9, 3, "caster", "Destruction"),
    "druid-balance":        ("DRUID", 11, 1, "caster", "Balance"),
    "druid-feral-dps":      ("DRUID", 11, 2, "melee", "Feral Cat"),
    "druid-restoration":    ("DRUID", 11, 4, "healer", "Restoration"),
}
CLASS_NAMES = {"WARRIOR": "Warrior", "PALADIN": "Paladin", "HUNTER": "Hunter", "ROGUE": "Rogue",
               "PRIEST": "Priest", "SHAMAN": "Shaman", "MAGE": "Mage", "WARLOCK": "Warlock",
               "DRUID": "Druid"}
SKIP = {("paladin-retribution", "shockadin"): "its spell damage isn't measured"}
WANDS = {"MAGE", "PRIEST", "WARLOCK"}

# What a point of school damage is worth, as a share of a point of spell damage (Pawn Forever's split).
SCHOOLS = {
    "paladin-retribution": {"Holy": 1},
    "priest-shadow":       {"Shadow": 0.95, "Holy": 0.03},
    "shaman-elemental":    {"Nature": 0.8, "Fire": 0.08, "Frost": 0.05},
    "mage-arcane":         {"Arcane": 0.5, "Frost": 0.35, "Fire": 0.05},
    "mage-fire":           {"Fire": 0.92, "Frost": 0.03},
    "mage-frost":          {"Frost": 0.92, "Fire": 0.03},
    "warlock-affliction":  {"Shadow": 0.95, "Fire": 0.03},
    "warlock-demonology":  {"Shadow": 0.7, "Fire": 0.5},
    "warlock-destruction": {"Fire": 0.95, "Shadow": 0.2},
    "druid-balance":       {"Nature": 0.5, "Arcane": 0.45},
}

RULES = {
    "weaponDpsPerAp": 14,          # 1 weapon DPS = 14 attack power
    "mp5PerInt": 1.5,              # damage dealers: mana per 5 = 1.5 intellect
    "retSpellDamageAp": 2.64,      # WoW Handbook, in attack power (its strength: 2.43)
    "retHandbookStrength": 2.43,
    # Share of the scale's main stat (healers: of intellect) at level 60, and what is added at level 10.
    "stamina": (0.15, 0.25),
    "armor": (0.005, 0.01),
    "wandPerSpellPoint": 1.0,      # leveling: 1 wand DPS = 1 spell damage (healers: 1 healing)
    "healerSpellDamage": 0.5,      # leveling healers: 1 spell damage = 0.5 healing
}


def Weights(build):
    return {w["key"]: w["relative"] for w in build["weights"]}


def Build(build):
    spec, variant = build["specId"], build["variantId"]
    cls, _, _, kind, _ = SPECS[spec]
    s = Weights(build)
    at60, leveling = {}, {}

    if kind in ("melee", "hunter"):
        ap = s["rap"] if build["reference"] == "rap" else s["ap"]
        at60["Ap"] = ap
        if build["reference"] == "rap":
            at60["Rap"] = ap
        for key, stat in (("str", "Strength"), ("agi", "Agility"), ("int", "Intellect"),
                          ("crit", "CritRating"), ("haste", "HasteRating")):
            if key in s:
                at60[stat] = s[key]
        at60["HitRating"] = s["hit"] if s.get("hit", 0) > 0 else s["crit"]
        if build["reference"] == "rap":
            at60["RangedDps"] = RULES["weaponDpsPerAp"] * ap
        else:
            at60["MeleeDps"] = RULES["weaponDpsPerAp"] * ap
            at60["ExpertiseRating"] = at60["HitRating"]
        if spec == "druid-feral-dps":
            at60["FeralAp"] = ap
        if "int" in s:
            at60["Mp5"] = RULES["mp5PerInt"] * s["int"]
        if spec == "paladin-retribution":
            at60["SpellDamage"] = RULES["retSpellDamageAp"] * s["str"] / RULES["retHandbookStrength"]
        main = max(at60.get("Strength", 0), at60.get("Agility", 0))
        body = main
    elif kind == "caster":
        at60.update(SpellDamage=s["sp"], Intellect=s["int"], CritRating=s["spellCrit"],
                    HitRating=s["spellHit"], Mp5=RULES["mp5PerInt"] * s["int"])
        if s.get("spi", 0) > 0:
            at60["Spirit"] = s["spi"]
        if cls in WANDS:
            leveling["RangedDps"] = RULES["wandPerSpellPoint"] * s["sp"]
        main = body = s["sp"]
    else:  # healer
        at60.update(Healing=s["heal"], Intellect=s["int"], Mp5=s["mp5"], Spirit=s["spi"],
                    CritRating=s["spellCrit"])
        leveling["SpellDamage"] = RULES["healerSpellDamage"] * s["heal"]
        if cls in WANDS:
            leveling["RangedDps"] = RULES["wandPerSpellPoint"] * s["heal"]
        main, body = s["heal"], s["int"]

    for school, share in SCHOOLS.get(spec, {}).items():
        if "SpellDamage" in at60:
            at60[school + "SpellDamage"] = share * at60["SpellDamage"]

    at60["Stamina"] = RULES["stamina"][0] * body
    leveling["Stamina"] = RULES["stamina"][1] * body
    at60["Armor"] = RULES["armor"][0] * body
    leveling["Armor"] = RULES["armor"][1] * body

    def Norm(t):
        return {k: float("%.4g" % (v / main)) for k, v in sorted(t.items()) if v}
    return Norm(at60), Norm(leveling)


def Lua(t):
    return "{ " + ", ".join("%s = %s" % (k, ("%g" % v)) for k, v in t.items()) + " }"


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--json", help="a saved copy of " + SOURCE + " (default: download it)")
    args = ap.parse_args()
    if args.json:
        with open(args.json, encoding="utf-8") as f:
            data = json.load(f)
    else:
        with urllib.request.urlopen(urllib.request.Request(SOURCE, headers=UA), timeout=60) as r:
            data = json.load(r)

    meta = data["meta"]
    lines = [
        "-- GENERATED by tools/make-scale-data.py: do not edit; change the rules there and run it again.",
        "-- Swing Timer's simulated stat weights, computed %s (%s; %d fights a stat), with the gaps"
        % (meta["computed"], meta["inputs"]["engine"]["name"] + " " + meta["inputs"]["engine"]["version"],
           meta["fights"]),
        "-- filled as the script says. Main stat = 1. at60: the weights at level 60. leveling: added at",
        "-- level 10, fading to nothing by level 60.",
        "local _, ns = ...",
        "ns.ScaleDataComputed = %s" % json.dumps(meta["computed"]),
        "ns.ScaleData = {",
    ]
    seen, skipped = set(), []
    for build in data["builds"]:
        spec, variant = build["specId"], build["variantId"]
        if spec not in SPECS:
            skipped.append("%s (%s): no scale for it" % (build["build"], spec))
            continue
        if (spec, variant) in SKIP:
            skipped.append("%s: %s" % (build["build"], SKIP[(spec, variant)]))
            continue
        cls, classID, specID, _, specName = SPECS[spec]
        at60, leveling = Build(build)
        first = spec not in seen  # the first build listed for a spec is the one shown by default
        seen.add(spec)
        lines.append('\t{ key = "%s_%s", classID = %d, specID = %d, label = "%s: %s (AA)",%s'
                     % (cls, variant, classID, specID, CLASS_NAMES[cls], specName if first else build["build"],
                        " default = true," if first else ""))
        lines.append("\t\tat60 = %s," % Lua(at60))
        lines.append("\t\tleveling = %s }," % Lua(leveling))
    lines.append("}")
    missing = sorted(set(SPECS) - seen)
    if missing:
        raise SystemExit("no build in the data for: " + ", ".join(missing))

    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("wrote %s: %d scales" % (OUT, sum(1 for l in lines if l.startswith("\t{"))))
    for s in skipped:
        print("  left out: " + s)


if __name__ == "__main__":
    main()
