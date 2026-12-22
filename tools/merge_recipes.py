#!/usr/bin/env python3
"""
YesChef — Recipe Merger
=========================
Merges all individual recipe JSON files from the recipes/ folder
into a single recipes.json for upload to Cloudflare R2.

This is the file the Flutter app reads. It is auto-generated on
every deploy — never edit it manually.

Usage:
  python3 merge_recipes.py
  python3 merge_recipes.py --input recipes/ --output merged/recipes.json
"""

import json, os, glob, argparse, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from slugs import to_slug

parser = argparse.ArgumentParser()
parser.add_argument("--input",  default="recipes",          help="Folder of individual recipe JSONs")
parser.add_argument("--output", default="recipes.json",     help="Output merged file path")
args = parser.parse_args()

# ── Load all individual files ─────────────────────────────────────────────────
recipe_files = sorted(glob.glob(os.path.join(args.input, "*.json")))
if not recipe_files:
    print(f"❌ No recipe JSON files found in {args.input}/")
    exit(1)

recipes = []
for path in recipe_files:
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    recipes.append(data.get("recipe", data))

print(f"✓ Merged {len(recipes)} recipes from {args.input}/")

# ── Give every recipe its URL slug (accents become plain letters) ────────────
# The website and the app's share links both read this, so they always match.
slug_owner = {}
for r in recipes:
    r["slug"] = to_slug(r.get("name", "Untitled"))
    if r["slug"] in slug_owner:
        print(f"❌ Two recipes share the URL /recipes/{r['slug']}/: "
              f"{slug_owner[r['slug']]!r} and {r.get('name')!r}")
        exit(1)
    slug_owner[r["slug"]] = r.get("name")

# ── Hide links the daily checker has marked as dead / out of stock ───────────
# The source recipe files keep the real affiliate URL; only the published
# copy gets link="" so the app and website render a plain, non-tappable chip.
# tools/link_status.json is maintained by tools/check_links.py.
STATUS_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "link_status.json")
disabled = set()
if os.path.exists(STATUS_FILE):
    with open(STATUS_FILE, encoding="utf-8") as f:
        disabled = {u for u, s in json.load(f).items() if s.get("disabled")}

hidden = 0
def blank_links(node):
    global hidden
    if isinstance(node, dict):
        for k, v in node.items():
            if k == "link" and isinstance(v, str) and v.strip() in disabled:
                node[k] = ""
                hidden += 1
            else:
                blank_links(v)
    elif isinstance(node, list):
        for item in node:
            blank_links(item)

if disabled:
    blank_links(recipes)
    print(f"✓ Hid {hidden} link(s) across {len(disabled)} disabled URL(s)")

# ── Swap in our own affiliate tag (reversible) ───────────────────────────────
# tools/affiliate_overrides.json maps original links -> links tagged with our
# account (built by tools/build_affiliate_overrides.py). Source recipe files are
# never touched; set "enabled": false in that file and redeploy to undo it.
# Runs after the dead-link blanking above, which matches on the ORIGINAL url.
OVERRIDES_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "affiliate_overrides.json")
if os.path.exists(OVERRIDES_FILE):
    with open(OVERRIDES_FILE, encoding="utf-8") as f:
        _ov = json.load(f)
    if _ov.get("enabled"):
        _map = _ov.get("overrides", {})
        swapped = 0
        def swap_links(node):
            global swapped
            if isinstance(node, dict):
                for k, v in node.items():
                    if k == "link" and isinstance(v, str) and v.strip() in _map:
                        node[k] = _map[v.strip()]
                        swapped += 1
                    else:
                        swap_links(v)
            elif isinstance(node, list):
                for item in node:
                    swap_links(item)
        swap_links(recipes)
        print(f"✓ Re-tagged {swapped} link(s) to {_ov.get('my_tag')}")
    else:
        print("✓ Affiliate overrides present but disabled")

# ── Write merged file ─────────────────────────────────────────────────────────
os.makedirs(os.path.dirname(args.output) or ".", exist_ok=True)
with open(args.output, "w", encoding="utf-8") as f:
    json.dump(recipes, f, indent=2, ensure_ascii=False)
    f.write("\n")

size_kb = os.path.getsize(args.output) / 1024
print(f"✓ Written to {args.output} ({size_kb:.1f} KB)")
print(f"\nExample recipes included:")
for r in recipes[:3]:
    print(f"  • {r.get('name', 'Untitled')}")
