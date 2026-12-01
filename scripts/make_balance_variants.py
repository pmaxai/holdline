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

def bastion(b, **values):
    b["bastion"].update(values)

def scaled(*changes):
    def apply(b):
        for change in changes:
            change(b)
    return apply

def enemy_scale(b, hp, damage):
    for e in b["enemies"]:
        if not e.get("isBoss"):
            e["hp"] = round(e["hp"] * hp, 1)
            e["damage"] = round(e["damage"] * damage, 1)

WALL6 = lambda b: bastion(b, wallAttackers=6)
BOSS = lambda hp: (lambda b: boss(b, hp=hp))

# Round 6c: keep the ward and a wall limit of 6 (last stand about 27 s) and
# make the early waves harder, since the ward helps most there.
VARIANTS = {
    "r6o-hp2-g106": scaled(WALL6, BOSS(3500), lambda b: enemy_scale(b, 2, 1.3)),
    "r6p-hp2-g1065": scaled(WALL6, BOSS(3500), lambda b: enemy_scale(b, 2, 1.3), lambda b: enemy_growth(b, 1.065, 1.04)),
    "r6q-hp25-g106": scaled(WALL6, BOSS(3500), lambda b: enemy_scale(b, 2.5, 1.5)),
    "r6r-hp15-g107": scaled(WALL6, BOSS(3500), lambda b: enemy_scale(b, 1.5, 1.2), lambda b: enemy_growth(b, 1.07, 1.045)),
    "r6s-hp2-g107": scaled(WALL6, BOSS(3500), lambda b: enemy_scale(b, 2, 1.3), lambda b: enemy_growth(b, 1.07, 1.045)),
    "r6t-hp3-g105": scaled(WALL6, BOSS(3500), lambda b: enemy_scale(b, 3, 1.5), lambda b: enemy_growth(b, 1.05, 1.035)),
    "r6u-hp2-boss4700": scaled(WALL6, BOSS(4700), lambda b: enemy_scale(b, 2, 1.3)),
    "r6v-hp25-g1055": scaled(WALL6, BOSS(3500), lambda b: enemy_scale(b, 2.5, 1.4), lambda b: enemy_growth(b, 1.055, 1.04)),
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
