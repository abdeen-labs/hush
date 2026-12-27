#!/usr/bin/env python3
"""Check LISTING.md against Apple's limits. Usage: python3 AppStore/check_listing.py"""
import re
from pathlib import Path

# field: limit, and whether Apple counts bytes instead of characters
LIMITS = {
    "name": (30, False), "subtitle": (30, False), "promo": (170, False), "promo-mac": (170, False),
    "keywords": (100, True), "keywords-mac": (100, True), "description": (4000, False),
    "description-mac": (4000, False), "whats-new": (4000, False), "review-notes": (4000, True),
}

text = (Path(__file__).parent / "LISTING.md").read_text()
fields = dict(re.findall(r"```([a-z-]+)\n(.*?)\n```", text, re.S))
problems = [f"{name} is missing" for name in LIMITS if name not in fields]
for name, (limit, in_bytes) in LIMITS.items():
    length = len(fields.get(name, "").encode() if in_bytes else fields.get(name, ""))
    print(f"{name}: {length} of {limit}")
    if length > limit:
        problems.append(f"{name} is {length - limit} too long")
taken = set(re.findall(r"[a-z]+", (fields["name"] + " " + fields["subtitle"]).lower()))
for name in ("keywords", "keywords-mac"):
    words = fields[name].split(",")
    problems += [f"{name}: '{w}' is already in the name or subtitle" for w in words if w in taken]
    problems += [f"{name}: '{w}' is too short" for w in words if len(w) < 3]
    if len(set(words)) != len(words):
        problems.append(f"{name}: a word is repeated")
raise SystemExit("\n".join(problems) or 0)
