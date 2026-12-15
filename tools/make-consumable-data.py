#!/usr/bin/env python3
"""Writes ConsumableData.lua: what each consumable's effect adds and what it restores.

Reads the game's tables for the current Forever build from wago.tools (product "wowf"):
  Item                    which items are consumables (class 0)
  ItemXItemEffect         item -> item effects
  ItemEffect              item effect -> spell (on use)
  SpellEffect             what a spell does (auras, heals, triggered spells, enchants)
  SpellMisc, SpellDuration  how long a spell lasts
  SpellItemEnchantment    what a temporary enchant (an oil, a stone) adds
  SpellEquippedItems      which weapons an enchant can go on (a scope: ranged ones)

Per item it writes, in the game's stat names (Pawn.lua maps them to Pawn's):
  s = { ITEM_MOD_AGILITY_SHORT = 25, ... }  what its effect adds
  h = health restored, m = mana restored, f = true for food or drink with a bonus,
  d = how long the stats last, in seconds (none: permanent, an armor kit)
  wd = weapon damage it adds (a scope, a sharpening stone), wm = the weapon subclasses it can
       go on, as the game's bit mask (bit n: weapon subclass n; none: any weapon)
Items whose effect isn't understood are left out: the list shows them without a score.

Run from the addon folder:   python3 tools/make-consumable-data.py [--build 1.60.1.71139]
Downloads are kept in --cache (default: a temporary folder) and only read as data.
"""
import argparse
import csv
import json
import os
import sys
import tempfile
import urllib.request

TABLES = ["Item", "ItemXItemEffect", "ItemEffect", "SpellEffect", "SpellMisc", "SpellDuration",
          "SpellItemEnchantment", "SpellEquippedItems"]
WEAPON_CLASS = 2
UA = {"User-Agent": "AuctionArmory-data-script"}

# Spell effects and auras (the game's numbering).
EFFECT_HEAL = 10
EFFECT_APPLY_AURA = 6
EFFECT_ENERGIZE = 30
EFFECT_TRIGGER_SPELL = 64
EFFECT_ENCHANT_TEMP = 54
EFFECT_ENCHANT = 53

AURA_PERIODIC_HEAL = 8
AURA_MOD_DAMAGE_DONE = 13
AURA_MOD_RESISTANCE = 22
AURA_PERIODIC_TRIGGER = 23
AURA_MOD_STAT = 29
AURA_MOD_SKILL = 30
AURA_MOD_INCREASE_HEALTH = 34
AURA_MOD_INCREASE_ENERGY = 35
AURA_MOD_PARRY = 47
AURA_MOD_DODGE = 49
AURA_MOD_BLOCK = 51
AURA_MOD_WEAPON_CRIT = 52
AURA_MOD_HIT = 54
AURA_MOD_SPELL_HIT = 55
AURA_MOD_SPELL_CRIT = 57
AURA_MOD_BASE_RESISTANCE = 83
AURA_MOD_REGEN = 84
AURA_MOD_POWER_REGEN = 85
AURA_MOD_ATTACK_POWER = 99
AURA_MOD_HEALING = 115
AURA_MOD_RANGED_ATTACK_POWER = 124
AURA_MOD_HEALING_DONE = 135
AURA_MOD_HEALTH_REGEN_IN_COMBAT = 161
AURA_PERIODIC_TRIGGER_2 = 226
AURA_PERIODIC_TRIGGER_VALUE = 227
AURA_MOD_CRIT_ALL = 290
AURA_MOD_RESISTANCE_2 = 674   # armor on this client (Elixir of Greater Defense)

DEFENSE_SKILL = 95
SHORT_SPELL_MS = 60000        # a regen aura this short is food or drink: a restore

STATS = {0: "ITEM_MOD_STRENGTH_SHORT", 1: "ITEM_MOD_AGILITY_SHORT", 2: "ITEM_MOD_STAMINA_SHORT",
         3: "ITEM_MOD_INTELLECT_SHORT", 4: "ITEM_MOD_SPIRIT_SHORT"}
SCHOOLS = {1: "RESISTANCE0_NAME", 2: "SPELL_SCHOOL1", 4: "SPELL_SCHOOL2", 8: "SPELL_SCHOOL3",
           16: "SPELL_SCHOOL4", 32: "SPELL_SCHOOL5", 64: "SPELL_SCHOOL6"}
RESIST = {1: "RESISTANCE0_NAME", 4: "RESISTANCE2_NAME", 8: "RESISTANCE3_NAME", 16: "RESISTANCE4_NAME",
          32: "RESISTANCE5_NAME", 64: "RESISTANCE6_NAME"}
# Item stat types (ITEM_MOD_*) used by enchantments of type 5.
ITEM_MODS = {0: "ITEM_MOD_MANA_SHORT", 1: "ITEM_MOD_HEALTH_SHORT", 3: "ITEM_MOD_AGILITY_SHORT",
             4: "ITEM_MOD_STRENGTH_SHORT", 5: "ITEM_MOD_INTELLECT_SHORT", 6: "ITEM_MOD_SPIRIT_SHORT",
             7: "ITEM_MOD_STAMINA_SHORT", 12: "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT",
             13: "ITEM_MOD_DODGE_RATING_SHORT", 14: "ITEM_MOD_PARRY_RATING_SHORT",
             15: "ITEM_MOD_BLOCK_RATING_SHORT", 31: "HIT_ANY", 32: "CRIT_ANY",
             38: "ITEM_MOD_ATTACK_POWER_SHORT", 39: "ITEM_MOD_RANGED_ATTACK_POWER_SHORT",
             41: "ITEM_MOD_SPELL_HEALING_DONE_SHORT", 42: "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT",
             43: "ITEM_MOD_MANA_REGENERATION_SHORT", 45: "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT",
             46: "ITEM_MOD_HEALTH_REGEN_SHORT"}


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
        f = float(v)
    except (TypeError, ValueError):
        return 0
    return int(f) if f == int(f) else f


class Data:
    def __init__(self, build, cache):
        t = {name: fetch(name, build, cache) for name in TABLES}
        self.consumables = {r["ID"] for r in t["Item"] if r["ClassID"] == "0"}
        self.item_effects = {}
        for r in t["ItemXItemEffect"]:
            self.item_effects.setdefault(r["ItemID"], []).append(r["ItemEffectID"])
        self.effect = {r["ID"]: r for r in t["ItemEffect"]}
        self.spell_effects = {}
        for r in t["SpellEffect"]:
            if r.get("DifficultyID", "0") != "0":
                continue
            self.spell_effects.setdefault(r["SpellID"], []).append(r)
        durations = {r["ID"]: num(r["Duration"]) for r in t["SpellDuration"]}
        self.duration = {}
        for r in t["SpellMisc"]:
            if r.get("DifficultyID", "0") == "0":
                self.duration[r["SpellID"]] = durations.get(r["DurationIndex"], 0)
        self.enchant = {r["ID"]: r for r in t["SpellItemEnchantment"]}
        # The weapon subclasses a spell's target must be (bit mask), for weapon spells.
        self.weapon_mask = {}
        for r in t["SpellEquippedItems"]:
            if num(r["EquippedItemClass"]) == WEAPON_CLASS:
                self.weapon_mask[r["SpellID"]] = int(num(r["EquippedItemSubclass"]))

    def read_spell(self, spell, out, depth=0, seen=None, value=None):
        """Adds what a spell does to out: stats (s), health (h), mana (m); follows triggers.
        value: the amount a periodic-trigger-with-value aura hands the spell; it replaces the
        base points of each of its effects (a Well Fed buff's own base points are a stand-in 1)."""
        seen = seen if seen is not None else set()
        if spell in seen or depth > 3:
            return
        seen.add(spell)
        dur = self.duration.get(spell, 0)
        short = 0 < dur <= SHORT_SPELL_MS
        s = out.setdefault("s", {})

        def add(key, amount):
            if amount:
                s[key] = s.get(key, 0) + amount
                # The stats last as long as the spell that gives them (food: the well-fed
                # buff, not the eating).
                if dur > 0:
                    out["d"] = max(out.get("d", 0), dur)

        for e in self.spell_effects.get(spell, []):
            effect, aura = num(e["Effect"]), num(e["EffectAura"])
            base, misc = num(e["EffectBasePointsF"]), num(e["EffectMiscValue_0"])
            if value is not None:
                base = value
            trig = e["EffectTriggerSpell"]
            period = num(e["EffectAuraPeriod"])
            if effect == EFFECT_HEAL:
                out["h"] = out.get("h", 0) + base
            elif effect == EFFECT_ENERGIZE and misc == 0:
                out["m"] = out.get("m", 0) + base
            elif effect == EFFECT_TRIGGER_SPELL and trig != "0":
                out["triggered"] = True
                self.read_spell(trig, out, depth + 1, seen)
            elif effect in (EFFECT_ENCHANT_TEMP, EFFECT_ENCHANT):
                self.read_enchant(str(misc), out, depth, seen, spell)
            elif effect == EFFECT_APPLY_AURA:
                if aura == AURA_MOD_STAT:
                    if misc == -1:
                        for k in STATS.values():
                            add(k, base)
                    elif misc in STATS:
                        add(STATS[misc], base)
                elif aura == AURA_MOD_INCREASE_HEALTH:
                    add("ITEM_MOD_HEALTH_SHORT", base)
                elif aura == AURA_MOD_INCREASE_ENERGY and misc == 0:
                    add("ITEM_MOD_MANA_SHORT", base)
                elif aura == AURA_MOD_ATTACK_POWER:
                    add("ITEM_MOD_ATTACK_POWER_SHORT", base)
                elif aura == AURA_MOD_RANGED_ATTACK_POWER:
                    add("ITEM_MOD_RANGED_ATTACK_POWER_SHORT", base)
                elif aura == AURA_MOD_DAMAGE_DONE:
                    if misc & 126 == 126:
                        add("ITEM_MOD_SPELL_DAMAGE_DONE_SHORT", base)
                    else:
                        for bit, school in SCHOOLS.items():
                            if bit != 1 and misc & bit:
                                add(school + "_DAMAGE", base)
                elif aura in (AURA_MOD_HEALING_DONE, AURA_MOD_HEALING):
                    add("ITEM_MOD_SPELL_HEALING_DONE_SHORT", base)
                elif aura in (AURA_MOD_RESISTANCE, AURA_MOD_BASE_RESISTANCE, AURA_MOD_RESISTANCE_2):
                    if misc & 126 == 126:
                        add("RESIST_ALL", base)
                    else:
                        for bit, key in RESIST.items():
                            if misc & bit:
                                add(key, base)
                elif aura == AURA_MOD_SKILL and misc == DEFENSE_SKILL:
                    add("ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", base)
                elif aura == AURA_MOD_DODGE:
                    add("ITEM_MOD_DODGE_RATING_SHORT", base)
                elif aura == AURA_MOD_PARRY:
                    add("ITEM_MOD_PARRY_RATING_SHORT", base)
                elif aura == AURA_MOD_BLOCK:
                    add("ITEM_MOD_BLOCK_RATING_SHORT", base)
                elif aura == AURA_MOD_WEAPON_CRIT:
                    add("ITEM_MOD_CRIT_RATING_SHORT", base)
                elif aura == AURA_MOD_SPELL_CRIT:
                    add("ITEM_MOD_CRIT_SPELL_RATING_SHORT", base)
                elif aura == AURA_MOD_CRIT_ALL:
                    add("CRIT_ANY", base)
                elif aura == AURA_MOD_HIT:
                    add("ITEM_MOD_HIT_RATING_SHORT", base)
                elif aura == AURA_MOD_SPELL_HIT:
                    add("ITEM_MOD_HIT_SPELL_RATING_SHORT", base)
                elif aura == AURA_MOD_REGEN:
                    if short:
                        out["h"] = out.get("h", 0) + base * dur / 5000
                        out["eat"] = True
                    else:
                        add("ITEM_MOD_HEALTH_REGEN_SHORT", base)
                elif aura == AURA_MOD_POWER_REGEN and misc == 0:
                    if short:
                        out["m"] = out.get("m", 0) + base * dur / 5000
                        out["eat"] = True
                    else:
                        add("ITEM_MOD_MANA_REGENERATION_SHORT", base)
                elif aura == AURA_MOD_HEALTH_REGEN_IN_COMBAT:
                    add("ITEM_MOD_HEALTH_REGEN_SHORT", base)
                elif aura == AURA_PERIODIC_HEAL and period > 0 and dur > 0:
                    out["h"] = out.get("h", 0) + base * (dur // period)
                elif aura in (AURA_PERIODIC_TRIGGER, AURA_PERIODIC_TRIGGER_2) and trig != "0":
                    out["triggered"] = True
                    self.read_spell(trig, out, depth + 1, seen)
                elif aura == AURA_PERIODIC_TRIGGER_VALUE and trig != "0":
                    out["triggered"] = True
                    self.read_spell(trig, out, depth + 1, seen, value=base)

    def read_enchant(self, enchant_id, out, depth, seen, spell=None):
        en = self.enchant.get(enchant_id)
        if not en:
            return
        s = out.setdefault("s", {})
        for i in range(3):
            kind = num(en.get(f"Effect_{i}"))
            points = num(en.get(f"EffectPointsMin_{i}"))
            arg = num(en.get(f"EffectArg_{i}"))
            if kind == 3 and arg:            # an equip spell
                self.read_spell(str(arg), out, depth + 1, seen)
            elif kind == 4 and points:       # resistance: the school's number, 0 armor (a kit)
                if 0 <= arg <= 6:
                    key = f"RESISTANCE{arg}_NAME"
                    s[key] = s.get(key, 0) + points
            elif kind == 5 and points:       # a stat
                key = ITEM_MODS.get(arg)
                if key:
                    s[key] = s.get(key, 0) + points
            elif kind == 2 and points:       # weapon damage: on the weapons the spell allows
                out["wd"] = out.get("wd", 0) + points
                mask = self.weapon_mask.get(spell)
                if mask:
                    out["wm"] = mask

    def item(self, item_id):
        out = {}
        for eff in self.item_effects.get(item_id, []):
            e = self.effect.get(eff)
            if not e or e["TriggerType"] != "0":   # on use only
                continue
            self.read_spell(e["SpellID"], out)
        stats = {k: v for k, v in out.get("s", {}).items() if v}
        h, m = round(out.get("h", 0)), round(out.get("m", 0))
        wd = out.get("wd", 0)
        if not stats and not h and not m and not wd:
            return None
        rec = {}
        if stats:
            rec["s"] = stats
        if h:
            rec["h"] = h
        if m:
            rec["m"] = m
        if stats and out.get("eat"):
            rec["f"] = True
        if stats and out.get("d"):
            rec["d"] = round(out["d"] / 1000)
        if wd:
            rec["wd"] = wd
            if out.get("wm"):
                rec["wm"] = out["wm"]
        return rec


def lua_value(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(int(v)) if v == int(v) else repr(round(v, 3))
    if isinstance(v, dict):
        return "{" + ",".join(f"{k}={lua_value(v[k])}" for k in sorted(v)) + "}"
    raise TypeError(v)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--build", help="Forever build, e.g. 1.60.1.71139 (default: the latest)")
    ap.add_argument("--cache", help="folder for the downloaded tables")
    ap.add_argument("--out", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "AuctionArmory", "ConsumableData.lua"))
    args = ap.parse_args()
    build = args.build or latest_build()
    cache = args.cache or tempfile.mkdtemp(prefix="aa-wago-")
    os.makedirs(cache, exist_ok=True)
    data = Data(build, cache)
    records = {}
    for item_id in sorted(data.consumables, key=int):
        rec = data.item(item_id)
        if rec:
            records[int(item_id)] = rec
    lines = [
        "-- AuctionArmory: ConsumableData",
        f"-- Generated by tools/make-consumable-data.py from wago.tools, Forever build {build}.",
        "-- Not written by hand: run the script again when the game gets new consumables.",
        "-- Per item: s = what its effect adds (the game's stat names), h = health restored,",
        "-- m = mana restored, f = food or drink with a bonus, d = how long the stats last in",
        "-- seconds (none: permanent).",
        "",
        "local _, ns = ...",
        "ns.ConsumableData = {",
    ]
    for item_id in sorted(records):
        lines.append(f"\t[{item_id}] = {lua_value(records[item_id])},")
    lines.append("}")
    with open(args.out, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print(f"wrote {len(records)} of {len(data.consumables)} consumables ({os.path.relpath(args.out)})", file=sys.stderr)


if __name__ == "__main__":
    main()
