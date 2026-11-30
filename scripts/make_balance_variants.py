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

def boss_growth(b, hp=None, damage=None):
    if hp is not None: b["waves"]["bossHpGrowth"] = hp
    if damage is not None: b["waves"]["bossDamageGrowth"] = damage

V4 = lambda b: enemy_growth(b, 1.06, 1.04)

def hold(b, position, ranged_offset=60):
    b["lane"]["troopHoldPosition"] = position
    b["lane"]["rangedHoldOffset"] = ranged_offset

def gem_price(b, gems_per_run):
    b["gemPrices"]["workshopGemsPerRun"] = gems_per_run

# Round 5b: the spender also pays to finish research (incl. workshop caps) at once.
VARIANTS = {
    "g5a-40-per-run": lambda b: gem_price(b, 40),
    "g5b-20-per-run": lambda b: gem_price(b, 20),
    "g5c-10-per-run": lambda b: gem_price(b, 10),
    "g5d-5-per-run": lambda b: gem_price(b, 5),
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
