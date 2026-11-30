#!/usr/bin/env python3
"""Writes AuctionArmory_Professions/CraftData.lua: the bind-on-pickup gear the professions make,
what goes into it, and how its recipe is learned.

Reads the game's tables for the current Forever build from wago.tools (product "wowf"):
  SkillLine, SkillLineAbility   which profession spell makes what, and in which profession
  SpellEffect                   what a spell makes (effect 24) and how many
  SpellReagents                 what a spell uses up
  Item, ItemSparse              item class, binding, vendor price, a recipe's skill requirement
  ItemEffect, ItemXItemEffect   which recipe item teaches which spell

What it writes (see the top of the generated file):
  G   the bind-on-pickup gear (weapons and armor) the professions make
  W   every way to make an item: that gear, and the materials that go into it, followed down
  V   reagents a vendor sells, at the vendor's price for one (a hand-made list, below)
  P   the professions' names, as the game shows them

Run from the repository's top folder:   python3 tools/make-craft-data.py [--build 1.60.1.71139]
Downloads are kept in --cache (default: a temporary folder) and only read as data.
"""
import argparse
import csv
import json
import os
import sys
import tempfile
import urllib.request

TABLES = ["SkillLine", "SkillLineAbility", "SpellEffect", "SpellReagents", "Item", "ItemSparse",
          "ItemEffect", "ItemXItemEffect"]
UA = {"User-Agent": "AuctionArmory-data-script"}
OUT = os.path.join("AuctionArmory_Professions", "CraftData.lua")

# The professions whose spells make things to keep: gear, or what goes into it.
PROFESSIONS = {164: "Blacksmithing", 165: "Leatherworking", 171: "Alchemy", 197: "Tailoring",
               202: "Engineering", 333: "Enchanting", 186: "Mining"}

EFFECT_CREATE_ITEM = 24
WEAPON, ARMOR, RECIPE = "2", "4", "9"
BIND_ON_PICKUP = "1"
DEPTH = 4   # materials are followed this many steps down

# Reagents sold by vendors everywhere, with no limit. Their price is the vendor's; the auction
# house isn't asked. A vendor seen in the game adds to this (AuctionArmory_Professions keeps it).
VENDOR = [
    2320, 2321, 4291, 8343, 14341,                         # threads
    2324, 2325, 2604, 2605, 4340, 4341, 4342, 6260, 6261, 10290,   # bleach and dyes
    4289, 2880, 3466,                                      # salt, fluxes
    3371, 3372, 8925, 18256,                               # vials
    4470, 11291, 6217, 4399, 4400,                         # wood, rods, stocks
    10647, 10648,                                          # engineer's ink, parchment
    2678, 159, 1179, 3713,                                 # spices, water, milk
]


def latest_build():
    req = urllib.request.Request("https://wago.tools/api/builds", headers=UA)
    with urllib.request.urlopen(req, timeout=60) as r:
        builds = json.load(r)
    return builds["wowf"][0]["version"]


def fetch(table, build, cache):
    path = os.path.join(cache, f"{table}-{build}.csv")
    if not os.path.exists(path):
        url = f"https://wago.tools/db2/{table}/csv?build={build}"
        print("downloading", table, file=sys.stderr)
        req = urllib.request.Request(url, headers=UA)
        with urllib.request.urlopen(req, timeout=600) as r, open(path, "wb") as f:
            f.write(r.read())
    with open(path, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def num(v):
    try:
        return int(float(v))
    except (TypeError, ValueError):
        return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--build")
    ap.add_argument("--cache", default=tempfile.gettempdir())
    args = ap.parse_args()
    build = args.build or latest_build()
    t = {name: fetch(name, build, args.cache) for name in TABLES}

    item = {r["ID"]: r for r in t["Item"]}
    sparse = {r["ID"]: r for r in t["ItemSparse"]}

    makes, made = {}, {}           # spell -> item made, how many
    for r in t["SpellEffect"]:
        if r.get("DifficultyID", "0") == "0" and num(r["Effect"]) == EFFECT_CREATE_ITEM and r["EffectItemType"] != "0":
            makes[r["SpellID"]] = r["EffectItemType"]
            made[r["SpellID"]] = max(1, num(r["EffectBasePointsF"]))

    reagents = {}
    for r in t["SpellReagents"]:
        parts = []
        for i in range(8):
            rid, n = r.get(f"Reagent_{i}", "0"), num(r.get(f"ReagentCount_{i}", 0))
            if rid not in ("0", "") and n > 0:
                parts.append((rid, n))
        reagents[r["SpellID"]] = parts

    # Recipe items: an item of the Recipe class whose effect is the spell it teaches.
    effect_spell = {r["ID"]: r["SpellID"] for r in t["ItemEffect"]}
    recipe_of = {}
    for r in t["ItemXItemEffect"]:
        spell = effect_spell.get(r["ItemEffectID"])
        i = r["ItemID"]
        if spell and item.get(i, {}).get("ClassID") == RECIPE and i in sparse:
            recipe_of.setdefault(spell, []).append(i)

    ways = {}                       # item -> [ way ]
    for r in t["SkillLineAbility"]:
        line = num(r["SkillLine"])
        spell = r["Spell"]
        if line not in PROFESSIONS or spell not in makes or spell not in reagents:
            continue
        way = {"s": int(spell), "p": line, "n": made[spell], "r": reagents[spell]}
        recipes = sorted(recipe_of.get(spell, []), key=int)
        if recipes:
            # A BoE copy of the recipe, if there is one: that one can be bought.
            recipes.sort(key=lambda i: sparse[i]["Bonding"] == BIND_ON_PICKUP)
            rec = sparse[recipes[0]]
            way["i"] = int(recipes[0])
            way["k"] = num(rec["RequiredSkillRank"])
            if rec["Bonding"] == BIND_ON_PICKUP:
                way["b"] = 1
            if num(rec["RequiredAbility"]):
                way["a"] = num(rec["RequiredAbility"])
        ways.setdefault(makes[spell], []).append(way)

    gear = sorted((i for i in ways
                   if item.get(i, {}).get("ClassID") in (WEAPON, ARMOR) and sparse.get(i, {}).get("Bonding") == BIND_ON_PICKUP),
                  key=int)

    # Keep the ways to make the gear and, followed down, its materials.
    keep, frontier = set(gear), list(gear)
    for _ in range(DEPTH):
        nxt = []
        for i in frontier:
            for w in ways.get(i, []):
                for rid, _n in w["r"]:
                    if rid in ways and rid not in keep and int(rid) not in VENDOR:
                        keep.add(rid)
                        nxt.append(rid)
        frontier = nxt

    vendor = {}
    for i in VENDOR:
        s = sparse.get(str(i))
        if s and num(s["BuyPrice"]) > 0:
            vendor[i] = max(1, round(num(s["BuyPrice"]) / max(1, num(s["VendorStackCount"]))))

    def way_text(w):
        parts = ",".join(f"{rid},{n}" for rid, n in w["r"])
        out = [f"s={w['s']}", f"p={w['p']}"]
        if w["n"] != 1:
            out.append(f"n={w['n']}")
        for k in ("i", "k", "b", "a"):
            if k in w:
                out.append(f"{k}={w[k]}")
        out.append("r={" + parts + "}")
        return "{" + ",".join(out) + "}"

    lines = [
        "-- AuctionArmory_Professions: CraftData",
        f"-- Generated by tools/make-craft-data.py from wago.tools, Forever build {build}.",
        "-- Not written by hand: run the script again when the game gets new recipes.",
        "--   G[item] = true    bind-on-pickup gear a profession makes",
        "--   W[item] = { way, ... }  the ways to make it (the gear, and its materials followed down):",
        "--     s = the spell, p = the profession (skill line), n = how many one makes (1 if absent),",
        "--     r = { reagent, count, ... }, i = the recipe item that teaches it (none: a trainer",
        "--     or a quest), k = the skill that recipe asks for, b = 1 when the recipe is",
        "--     bind-on-pickup, a = a spell the recipe also asks for (a specialization)",
        "--   V[item] = what a vendor asks for one",
        "--   P[skill line] = the profession's name",
        "",
        "local _, ns = ...",
        "ns.Data = {}",
        "local D = ns.Data",
        "",
        "D.P = {",
    ]
    for line, name in sorted(PROFESSIONS.items()):
        lines.append(f'\t[{line}] = "{name}",')
    lines.append("}")
    lines.append("")
    lines.append("D.G = {")
    for i in gear:
        lines.append(f"\t[{i}] = true, -- {sparse[i]['Display_lang']}")
    lines.append("}")
    lines.append("")
    lines.append("D.W = {")
    for i in sorted(keep, key=int):
        ws = ",".join(way_text(w) for w in ways[i])
        lines.append(f"\t[{i}] = {{{ws}}}, -- {sparse.get(i, {}).get('Display_lang', '?')}")
    lines.append("}")
    lines.append("")
    lines.append("D.V = {")
    for i, price in sorted(vendor.items()):
        lines.append(f"\t[{i}] = {price}, -- {sparse[str(i)]['Display_lang']}")
    lines.append("}")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    known_recipe = sum(1 for i in gear if any("i" in w for w in ways[i]))
    print(f"{OUT}: {len(gear)} pieces of gear ({known_recipe} with a recipe item), "
          f"{len(keep) - len(gear)} materials that can be made, {len(vendor)} vendor reagents", file=sys.stderr)


if __name__ == "__main__":
    main()
