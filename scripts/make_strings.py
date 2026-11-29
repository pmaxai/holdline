#!/usr/bin/env python3
"""Writes App/Resources/Localizable.xcstrings from scripts/strings_de.py.

English is the source language (keys are the English strings); German comes
from the DE table. Run after adding UI strings: python3 scripts/make_strings.py
"""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from strings_de import DE

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "App", "Resources", "Localizable.xcstrings")

def specifiers(text):
    import re
    return re.findall(r"%(?:\d+\$)?(?:lld|@|lf|d)", text)

catalog = {"sourceLanguage": "en", "strings": {}, "version": "1.0"}
for key in sorted(DE, key=str.lower):
    value = DE[key]
    if sorted(specifiers(key)) != sorted(specifiers(value)):
        sys.exit(f"Format specifiers differ for {key!r}")
    catalog["strings"][key] = {
        "extractionState": "manual",
        "localizations": {"de": {"stringUnit": {"state": "translated", "value": value}}},
    }
with open(OUT, "w", encoding="utf-8") as f:
    json.dump(catalog, f, ensure_ascii=False, indent=2, sort_keys=False)
    f.write("\n")
print(f"{len(DE)} strings -> {OUT}")
