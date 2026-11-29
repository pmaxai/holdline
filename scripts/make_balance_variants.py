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

def boss(b, hp=None, damage=None, speed=None):
    for e in b["enemies"]:
        if e["kind"] == "monolith":
            if hp is not None: e["hp"] = hp
            if damage is not None: e["damage"] = damage
            if speed is not None: e["speed"] = speed

VARIANTS = {
    "v4-enemy-106": lambda b: enemy_growth(b, 1.06, 1.04),
    "v7-v4-boss1500": lambda b: (enemy_growth(b, 1.06, 1.04), boss(b, hp=1500)),
    "v8-1065-boss1200-dmg20": lambda b: (enemy_growth(b, 1.065, 1.045), boss(b, hp=1200, damage=20)),
    "v9-106-1045-ws-01": lambda b: (enemy_growth(b, 1.06, 1.045), growth(b, -0.01)),
    "v10-v4-ws-02": lambda b: (enemy_growth(b, 1.06, 1.04), growth(b, -0.02)),
    "v11-1062-boss1400-dmg24": lambda b: (enemy_growth(b, 1.062, 1.042), boss(b, hp=1400, damage=24)),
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
