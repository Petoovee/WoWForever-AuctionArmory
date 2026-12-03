#!/usr/bin/env python3
"""Writes AuctionArmory_Selling/SellData.lua: what gear is worth on one auction house, for the
Sell tab.

Reads:
  - an UltimateAH history database (history.db): per auction house and day, each item's and
    each suffix variant's ("10261:b12718") lowest ask. Download it yourself; see NOTES.md.
  - the game's tables for the current Forever build from wago.tools (product "wowf"):
      Item, ItemSparse   class, subclass, slot, item level, required level, quality, vendor price
      ItemBonus          the stats each suffix bonus adds (its share of the item's stat budget)
    Forever's ItemSparse lacks most of the old items, so the latest Classic Era build's
    (product "wow_classic_era") fills in what it lacks; Forever's own rows come first.

What it writes (see the top of the generated file):
  S   suffix bonus -> its stats: Agility, Strength, Intellect, Spirit, Stamina, other, count
  I   item -> "level,reqLevel,quality,class*100+subclass,slot,vendor,price,days"
      (price: the recent lowest ask of the item, all its variants together; days: days listed)
  V   item -> "bonus,price,days;..." the same for each suffix variant seen
  M0  a model of an item's price from what it is (for items with no history of their own)
  M1  a model of a variant's price from what it is and its item's price
  K   a few inputs with the price each model gives, so the addon can check it reads them right

The models are gradient-boosted trees (scikit-learn), trained on this house's variants and
items, and written out as plain tables the addon walks. Their error on items they were not
trained on is printed and written to the file.

The output is built from other people's data: it stays on your computer. The repository is
public, so SellData.lua is in .gitignore; don't commit it.

Run from the repository's top folder (needs numpy and scikit-learn):
    python3 tools/make-sell-data.py --history PATH/history.db [--region eu --house 113]
"""
import argparse
import csv
import json
import math
import os
import sqlite3
import statistics
import sys
import tempfile
import time
import urllib.request

UA = {"User-Agent": "AuctionArmory-data-script"}
OUT = os.path.join("AuctionArmory_Selling", "SellData.lua")
TABLES = ["Item", "ItemSparse", "ItemBonus"]
WEAPON, ARMOR = 2, 4
BONUS_STAT = "2"
MAIN = [3, 4, 5, 6, 7]   # Agility, Strength, Intellect, Spirit, Stamina (ITEM_MOD_*)
WINDOW = 14              # days: an item's price is the median of its lowest ask on the last ones
TREES, LEAVES, RATE = 150, 15, 0.1

# The inputs, in this order, in the addon as well (AuctionArmory_Selling/Model.lua).
FEATURES0 = ["itemLevel", "reqLevel", "quality", "kind", "slot", "logVendor",
             "agility", "strength", "intellect", "spirit", "stamina", "other", "stats"]
FEATURES1 = FEATURES0 + ["logItemPrice"]


def latest_build(product):
    req = urllib.request.Request("https://wago.tools/api/builds", headers=UA)
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)[product][0]["version"]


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


def suffixes(bonus_rows):
    """bonus id -> [agility, strength, intellect, spirit, stamina, other, count]"""
    out = {}
    for r in bonus_rows:
        if r["Type"] != BONUS_STAT:
            continue
        s = out.setdefault(num(r["ParentItemBonusListID"]), [0] * 7)
        stat, share = num(r["Value_0"]), num(r["Value_1"])
        if stat in MAIN:
            s[MAIN.index(stat)] += share
        else:
            s[5] += share
        s[6] += 1
    return out


def items(item_rows, sparse_rows):
    """item id -> dict of what it is, for weapons and armor that go in a slot"""
    cls = {num(r["ID"]): (num(r["ClassID"]), num(r["SubclassID"])) for r in item_rows}
    out = {}
    for r in sparse_rows:
        i = num(r["ID"])
        c, sub = cls.get(i, (0, 0))
        slot = num(r["InventoryType"])
        if c not in (WEAPON, ARMOR) or slot == 0:
            continue
        out[i] = dict(level=num(r["ItemLevel"]), req=num(r["RequiredLevel"]), q=num(r["OverallQualityID"]),
                      kind=c * 100 + sub, slot=slot, vendor=num(r["SellPrice"]))
    return out


def history(path, region, house):
    """key -> (recent median lowest ask, days listed), and the days covered"""
    db = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    row = db.execute("select hk, name, faction from house where region = ? and id = ?", (region, house)).fetchone()
    if not row:
        sys.exit(f"no house {region} {house} in {path}")
    hk = row[0]
    days = [d for (d,) in db.execute("select distinct day from daily where house = ? order by day", (hk,))]
    if not days:
        sys.exit("the history has no days for that house")
    recent = set(days[-WINDOW:])
    asks = {}
    for key, day, low in db.execute("select key, day, min from daily where house = ? and min > 0", (hk,)):
        asks.setdefault(key, []).append((day, low))
    out = {}
    for key, rows in asks.items():
        r = [low for day, low in rows if day in recent] or [low for _, low in rows]
        out[key] = (round(statistics.median(r)), len(rows))
    return out, days, f"{row[2]} {row[1]}".strip()


def features(it, sfx):
    s = sfx or [0] * 7
    return [it["level"], it["req"], it["q"], it["kind"], it["slot"], math.log(max(1, it["vendor"])), *s]


def train(X, y, groups, label):
    import numpy as np
    from sklearn.ensemble import HistGradientBoostingRegressor
    from sklearn.model_selection import GroupKFold

    X, y = np.asarray(X, float), np.asarray(y, float)

    def model():
        return HistGradientBoostingRegressor(max_iter=TREES, max_leaf_nodes=LEAVES, learning_rate=RATE,
                                             random_state=0)

    pred = np.zeros_like(y)
    for tr, te in GroupKFold(5).split(X, y, groups):
        pred[te] = model().fit(X[tr], y[tr]).predict(X[te])
    err = float(np.median(np.abs(np.exp(pred - y) - 1)))
    within = float(np.mean(np.abs(np.exp(pred - y) - 1) <= 0.25))
    print(f"{label}: {len(y)} rows, median error {err:.0%} on items it wasn't trained on, within 25%: {within:.0%}")
    m = model().fit(X, y)
    return m, err


def export(m):
    """{ b = baseline, t = { tree, ... } }: a tree is a flat list, 4 numbers a node:
    feature (1-based; 0 = leaf), threshold (or the leaf's value), left, right (1-based nodes).
    Going left is x <= threshold."""
    trees = []
    for (p,) in m._predictors:
        flat = []
        for n in p.nodes:
            if n["is_leaf"]:
                flat += [0, float(n["value"]), 0, 0]
            else:
                if n["is_categorical"]:
                    raise SystemExit("categorical split: not supported by the addon")
                flat += [int(n["feature_idx"]) + 1, float(n["num_threshold"]), int(n["left"]) + 1, int(n["right"]) + 1]
        trees.append(flat)
    return {"b": float(m._baseline_prediction.ravel()[0]), "t": trees}


def walk(model, x):
    """The addon's evaluation, in Python, to check the export."""
    total = model["b"]
    for t in model["t"]:
        i = 1
        while t[(i - 1) * 4] != 0:
            f, th, l, r = t[(i - 1) * 4:(i - 1) * 4 + 4]
            i = l if x[f - 1] <= th else r
        total += t[(i - 1) * 4 + 1]
    return total


def g(x):
    s = f"{x:.9g}"
    return s


def lua_model(name, model, err, features_):
    lines = [f"{name} = {{ err = {err:.3f}, f = {{ {', '.join(json.dumps(f) for f in features_)} }}, b = {g(model['b'])}, t = {{"]
    for t in model["t"]:
        lines.append("\t{ " + ", ".join(g(v) if isinstance(v, float) else str(v) for v in t) + " },")
    lines.append("} },")
    return lines


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--history", required=True, help="UltimateAH history.db")
    ap.add_argument("--region", default="eu")
    ap.add_argument("--house", type=int, default=113, help="Blizzard's auction house id (113: EU Horde, PvP)")
    ap.add_argument("--build", help="Forever build (default: the latest)")
    ap.add_argument("--era-build", help="Classic Era build to fill in items (default: the latest)")
    ap.add_argument("--cache", default=tempfile.gettempdir())
    ap.add_argument("--out", default=OUT)
    args = ap.parse_args()

    build = args.build or latest_build("wowf")
    era = args.era_build or latest_build("wow_classic_era")
    t = {name: fetch(name, build, args.cache) for name in TABLES}
    sfx = suffixes(t["ItemBonus"])
    gear = items(fetch("Item", era, args.cache), fetch("ItemSparse", era, args.cache))
    gear.update(items(t["Item"], t["ItemSparse"]))
    hist, days, house_name = history(args.history, args.region, args.house)

    I, V = {}, {}
    for key, (price, n) in hist.items():
        if ":b" in key:
            i, b = key.split(":b")
            i, b = int(i), int(b)
            if i in gear and b in sfx:
                V.setdefault(i, {})[b] = (price, n)
        elif int(key) in gear:
            I[int(key)] = (price, n)

    # M0: an item's price from what it is. Rows: every variant, and every item seen without
    # variants (its own key is then that item). An item with variants has a key that adds them
    # all up: not a thing one holds, so not a row.
    X0, y0, g0, X1, y1, g1 = [], [], [], [], [], []
    for i, vs in V.items():
        for b, (price, n) in vs.items():
            if n < 2:
                continue
            x = features(gear[i], sfx[b])
            X0.append(x); y0.append(math.log(price)); g0.append(i)
            if i in I:
                X1.append(x + [math.log(I[i][0])]); y1.append(math.log(price)); g1.append(i)
    for i, (price, n) in I.items():
        if i not in V and n >= 2:
            X0.append(features(gear[i], None)); y0.append(math.log(price)); g0.append(i)
    m0, e0 = train(X0, y0, g0, "M0 (what the item is)")
    m1, e1 = train(X1, y1, g1, "M1 (what the item is, and its item's price)")
    M0, M1 = export(m0), export(m1)

    # The export walks to the same prices as scikit-learn.
    import numpy as np
    checks = []
    for name, m, M, X in (("M0", m0, M0, X0), ("M1", m1, M1, X1)):
        sample = X[:: max(1, len(X) // 25)][:25]
        want = m.predict(np.asarray(sample, float))
        for x, w in zip(sample, want):
            got = walk(M, x)
            if abs(got - w) > 1e-6:
                raise SystemExit(f"{name}: the export gives {got}, scikit-learn {w}")
            checks.append((name, x, float(w)))

    first, last = (time.strftime("%Y-%m-%d", time.gmtime(d * 86400)) for d in (days[0], days[-1]))
    out = [
        f"-- Generated by tools/make-sell-data.py: do not edit, and don't commit (other people's data).",
        f"-- Prices: UltimateAH history, {args.region.upper()} {house_name} (house {args.house}), {first} to {last}.",
        f"-- Items: wago.tools, Forever build {build}, filled in from Classic Era build {era}.",
        "",
        "local _, ns = ...",
        "ns.SellData = {",
        f"from = {json.dumps(first)}, to = {json.dumps(last)}, house = {args.house}, region = {json.dumps(args.region)},",
        f"houseName = {json.dumps(house_name)}, window = {WINDOW}, build = {json.dumps(build)},",
        "S = {",
    ]
    used = {b for vs in V.values() for b in vs}
    for b in sorted(used):
        out.append(f"[{b}] = {{ {', '.join(str(v) for v in sfx[b])} }},")
    out.append("},")
    out.append("I = {")
    seen = set(I) | set(V)
    for i in sorted(seen):
        it = gear[i]
        price, n = I.get(i, (0, 0))
        out.append(f'[{i}] = "{it["level"]},{it["req"]},{it["q"]},{it["kind"]},{it["slot"]},{it["vendor"]},{price},{n}",')
    out.append("},")
    out.append("V = {")
    for i in sorted(V):
        out.append(f'[{i}] = "' + ";".join(f"{b},{p},{n}" for b, (p, n) in sorted(V[i].items())) + '",')
    out.append("},")
    out += lua_model("M0", M0, e0, FEATURES0)
    out += lua_model("M1", M1, e1, FEATURES1)
    out.append("K = {")
    for name, x, w in checks:
        out.append(f"{{ {json.dumps(name)}, {{ {', '.join(g(float(v)) for v in x)} }}, {g(w)} }},")
    out.append("},")
    out.append("}")
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print(f"wrote {args.out}: {len(seen)} items, {sum(len(v) for v in V.values())} variants, "
          f"{len(used)} suffixes; history {first} to {last}")


if __name__ == "__main__":
    main()
