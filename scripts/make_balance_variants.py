#!/usr/bin/env python3
"""Writes candidate balance files for the balancing bot to compare.

Usage: python3 scripts/make_balance_variants.py OUT_DIR
Each variant starts from the bundled balance.json and changes a few knobs.
"""
import copy, json, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = os.path.join(ROOT, "Packages/HoldlineCore/Sources/HoldlineCore/Resources/balance.json")

def load():
    with open(BASE) as f:
        return json.load(f)

def growth(b, delta):
    for w in b["workshop"]:
        if w["kind"] != "fieldCap":
            w["growth"] = round(w["growth"] + delta, 3)

def enemy_growth(b, hp, dmg):
    b["waves"]["hpGrowth"] = hp
    b["waves"]["damageGrowth"] = dmg

def boss_hp(b, hp):
    for e in b["enemies"]:
        if e["kind"] == "monolith":
            e["hp"] = hp

VARIANTS = {
    "v1-enemy-1065": lambda b: enemy_growth(b, 1.065, 1.045),
    "v2-workshop-minus02": lambda b: growth(b, -0.02),
    "v3-both": lambda b: (enemy_growth(b, 1.065, 1.045), growth(b, -0.02)),
    "v4-enemy-106": lambda b: enemy_growth(b, 1.06, 1.04),
    "v5-enemy-1065-boss1200": lambda b: (enemy_growth(b, 1.065, 1.045), boss_hp(b, 1200)),
    "v6-workshop-minus02-boss1200": lambda b: (growth(b, -0.02), boss_hp(b, 1200)),
}

def main(out):
    os.makedirs(out, exist_ok=True)
    for name, change in VARIANTS.items():
        b = load()
        change(b)
        with open(os.path.join(out, name + ".json"), "w") as f:
            json.dump(b, f, indent=1)
        print(name)

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "balance-variants")
