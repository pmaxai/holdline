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

def no_ward(b):
    for key in ["turretTargets", "damageTaken", "wardRange", "wardDamageBonus", "wardDamageReduction", "wardSpawnSpeed"]:
        b["bastion"].pop(key, None)

def old_curves(b):
    old = {"troopDamage": (20, 1.15), "attackSpeed": (30, 1.17), "archerRange": (40, 1.18), "critChance": (50, 1.18),
           "turretDamage": (20, 1.15), "troopHP": (20, 1.15), "bastionHP": (20, 1.15), "bastionRegen": (30, 1.16),
           "shieldBlock": (40, 1.18), "fieldCap": (200, 1.6), "coinsPerKill": (25, 1.15), "scrapPerRun": (40, 1.17),
           "startingCoins": (30, 1.15), "offlineRate": (60, 1.2), "bossBounty": (35, 1.17)}
    for w in b["workshop"]:
        w["baseCost"], w["growth"] = old[w["kind"]]

# Round 6: individual targeting, the Citadel ward, flatter forge curves and
# no in-battle field cap. Which enemy growth keeps the pacing in band?
VARIANTS = {
    "r6a-as-is": lambda b: None,
    "r6b-no-ward": no_ward,
    "r6c-old-curves": old_curves,
    "r6d-hp1065": lambda b: enemy_growth(b, 1.065, 1.04),
    "r6e-hp107": lambda b: enemy_growth(b, 1.07, 1.045),
    "r6f-hp1055": lambda b: enemy_growth(b, 1.055, 1.04),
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
