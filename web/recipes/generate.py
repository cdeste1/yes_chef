#!/usr/bin/env python3
"""
YesChef Recipe Page Generator
===============================
Reads recipes.json and recipe-template.html, outputs one
  <OUTPUT_DIR>/<slug>/index.html  per recipe.

SEO enhancements (v2):
  1. <title> prepends the source restaurant name when available
     e.g. "Don Angie Pinwheel Lasagna – Yes Chef"
  2. <meta description> also mentions the restaurant/chef
  3. Recipe JSON-LD schema injected into <head> (invisible to visitors,
     read by Google for rich results)

Usage (local):
  cd web/recipes
  python3 generate.py

Usage (CI / SEO folder):
  OUTPUT_DIR_OVERRIDE=output python3 generate.py
"""

import json, os, re, html, sys
from urllib.parse import quote

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools'))
from slugs import to_slug, legacy_slug
sys.dont_write_bytecode = True  # this folder is published, so leave no cache files in it
import pass_page

# ── Config ────────────────────────────────────────────────────────────────────
RECIPES_FILE  = "recipes.json"
TEMPLATE_FILE = "recipe-template.html"
SITE_URL      = "https://tryyeschef.app"

# CI sets OUTPUT_DIR_OVERRIDE env var; locally falls back to original default
OUTPUT_DIR = os.environ.get("OUTPUT_DIR_OVERRIDE", "web/recipes")

# Gate for the PDF/copy-export upsell and the light copy-blocking on recipe
# pages. Keep False until the app update (1.0.27, PDF export + the updated
# Cook Mode IAP) is approved and live on the App Store, then flip to True.
PDF_PROMO_ENABLED = True

PDF_CTA_HTML = (
    '<a class="app-cta" href="https://apps.apple.com/us/app/yes-chef-by-chris/id6759258837" '
    'target="_blank" rel="noopener">'
    '<img class="app-cta-icon" src="/icons/applelogosmall.png" alt="">'
    '<span class="app-cta-text">'
    '<span class="app-cta-title">Print or save this recipe as a PDF</span>'
    '<span class="app-cta-sub">Get the Yes Chef! app: PDF export, copy, and hands-free Cook Mode</span>'
    '</span><span class="app-cta-arrow">&rsaquo;</span></a>'
) if PDF_PROMO_ENABLED else ''
PDF_GATE_CLASS = ' pdf-gate' if PDF_PROMO_ENABLED else ''

# The Showstopper Dinner (web/showstopper-dinner/), a PDF menu made of these five
# recipes. The link on their pages and the sitemap entry appear only once
# tools/launch_showstopper_dinner.py has taken noindex off the sales page.
DINNER_PAGE  = os.path.join(OUTPUT_DIR, '..', 'showstopper-dinner', 'index.html')
DINNER_LIVE  = os.path.exists(DINNER_PAGE) and 'content="noindex"' not in open(DINNER_PAGE, encoding='utf-8').read()
DINNER_SLUGS = {
    'smoked-chestnut-boulevardier',
    'lobster-arancini-with-sherry-lemon-tarragon-aioli',
    'troubadour-beef-ribs',
    'pinwheel-lasagna',
    'deconstructed-chocolate-chip-cookie-sphere',
}
# Styled inline so both recipe page templates can use it.
DINNER_LINK_HTML = (
    '<a href="/showstopper-dinner/" data-dinner-link style="display:flex;align-items:center;gap:16px;'
    'margin:28px 0;padding:16px;background:#ffe3c2;border-radius:22px;color:#15110d;text-decoration:none">'
    '<img src="/showstopper-dinner/img/lasagna.webp" alt="" width="84" height="84" loading="lazy" '
    'style="width:84px;height:84px;object-fit:cover;border-radius:14px;flex:none">'
    '<span style="flex:1;min-width:0">'
    '<strong style="display:block;font-size:17px;font-weight:700;line-height:1.3">This dish is part of The Showstopper Dinner</strong>'
    '<span style="display:block;margin-top:4px;font-size:15px;font-weight:400;line-height:1.45">'
    'A PDF menu for eight with five dishes, one shopping list and a minute-by-minute plan.</span></span>'
    '<span aria-hidden="true" style="flex:none;font-size:24px;line-height:1">&rsaquo;</span></a>'
)

# ── Helpers ───────────────────────────────────────────────────────────────────
def h(text) -> str:
    return html.escape(str(text or ''))

def ing_line(ing: dict) -> str:
    qty  = ing.get('quantity', '').strip()
    item = h(ing.get('item', ''))
    note = h(ing.get('note', ''))
    parts = []
    if qty:
        parts.append(f"{h(qty)} – {item}")
    else:
        parts.append(item)
    if note:
        parts.append(f"({note})")
    return ' '.join(parts)

def ing_plain(ing: dict) -> str:
    """Plain text ingredient string for schema (no HTML escaping)"""
    qty  = ing.get('quantity', '').strip()
    item = ing.get('item', '')
    note = ing.get('note', '')
    parts = []
    if qty:
        parts.append(f"{qty} – {item}")
    else:
        parts.append(item)
    if note:
        parts.append(f"({note})")
    return ' '.join(parts)

def extract_restaurant(source: str) -> str:
    """
    Pull the venue name from a source string for use in SEO title/description.
    Returns empty string for generic/internal sources.
    """
    if not source:
        return ''
    # Remove common prefixes (handles both "adapted from X" and "adapted from: X")
    s = re.sub(r'^(adapted from|adpated from)(:\s*|\s+)', '', source, flags=re.IGNORECASE).strip()
    # Remove location suffixes after ( , or -
    s = re.sub(r'\s*[\(,\-].*$', '', s).strip()
    # Skip generic sources that don't add SEO value
    generic = {
        'Modern Italian', 'Modern fine dining technique', 'Modern Pastry',
        'Classic French Bistro', 'French Cuisine', 'Chef-inspired',
        'Gemini Culinary Laboratory', "Yes Chef! Kitchen", 'Chef'
    }
    if s in generic:
        return ''
    return s

# ── Load template ─────────────────────────────────────────────────────────────
with open(TEMPLATE_FILE, encoding='utf-8') as f:
    TEMPLATE = f.read()

# ── Load recipes ──────────────────────────────────────────────────────────────
with open(RECIPES_FILE, encoding='utf-8') as f:
    raw = json.load(f)

items   = raw if isinstance(raw, list) else raw.get('recipes', [])
recipes = [item.get('recipe', item) for item in items]

print(f"Loaded {len(recipes)} recipes → outputting to ./{OUTPUT_DIR}/")

# ── Crawlable homepage grid + related-recipe links ────────────────────────────
# The homepage's carousel/Top-10 are filled by JavaScript, so a crawler that
# doesn't run scripts used to see an almost empty page. We render every recipe
# into the static HTML (between markers in index.html) and give every recipe
# page links to related recipes. Everything is sorted, never random, so each
# deploy produces identical output.
CATEGORY_ORDER = ['Main', 'Starter', 'Cocktail', 'Sides', 'Brunch', 'Dessert', 'Bread']
CATEGORY_LABELS = {
    'Main': 'Main Courses', 'Starter': 'Starters', 'Cocktail': 'Cocktails',
    'Sides': 'Sides', 'Brunch': 'Brunch', 'Dessert': 'Desserts', 'Bread': 'Breads',
}
def cat_id(cat: str) -> str:
    return 'cat-' + to_slug(cat)

def card_html(r: dict, css_class: str = 'grid-card') -> str:
    img = pass_page.photo_html(r['image'], '', r['slug'])  # the name is right below it
    desc = f'<span class="grid-card-desc">{h(r["desc"])}</span>' if r['desc'] else ''
    return (
        f'<a class="{css_class}" href="/recipes/{r["slug"]}/" data-minutes="{r["minutes"] or ""}">{img}'
        f'<span class="grid-card-body"><span class="grid-card-name">{h(r["name"])}</span>'
        f'<span class="grid-card-when">{r["when"]}</span>{desc}</span></a>'
    )

CARDS = []
for _r in recipes:
    _name = _r.get('name', 'Untitled')
    CARDS.append({
        'name': _name,
        'slug': _r.get('slug') or to_slug(_name),
        'desc': _r.get('description', ''),
        'image': _r.get('imageUrl', ''),
        'category': _r.get('category', ''),
        'restaurant': extract_restaurant(_r.get('source', '')),
        'chef': _r.get('chef', '').strip(),
        'minutes': _r.get('total_minutes'),
        'when': pass_page.short_when(_r),
    })
CARDS.sort(key=lambda c: c['name'].lower())

def build_grid_html() -> str:
    cats = CATEGORY_ORDER + sorted({c['category'] for c in CARDS if c['category'] and c['category'] not in CATEGORY_ORDER})
    parts = [
        '<section class="all-recipes" id="all-recipes" aria-label="All recipes">',
        '<h2 class="all-recipes-title">All recipes</h2>',
        '<p class="all-recipes-intro">Every dish on Yes Chef! is a restaurant-inspired recipe rewritten for the home cook, '
        'with full ingredient lists, step-by-step method and technique notes. Browse by category below.</p>',
    ]
    for cat in cats:
        group = [c for c in CARDS if c['category'] == cat]
        if not group:
            continue
        label = CATEGORY_LABELS.get(cat, cat)
        parts.append(f'<section class="cat" data-category="{h(cat)}">'
                     f'<h3 class="grid-cat-heading" id="{cat_id(cat)}">{h(label)} <span class="grid-cat-count">{len(group)}</span></h3>')
        parts.append('<div class="recipe-grid">' + ''.join(card_html(c) for c in group) + '</div></section>')
    parts.append('</section>')
    return '\n'.join(parts)

def related_for(card: dict, limit: int = 4) -> list:
    """Same restaurant/chef first, then same category, cyclic from this
    recipe's position so link equity spreads across the whole category."""
    picked, seen = [], {card['slug']}
    def add(c):
        if c['slug'] not in seen and len(picked) < limit:
            seen.add(c['slug']); picked.append(c)
    if card['restaurant']:
        for c in CARDS:
            if c['restaurant'] == card['restaurant']: add(c)
    if card['chef']:
        for c in CARDS:
            if c['chef'] == card['chef']: add(c)
    same_cat = [c for c in CARDS if c['category'] == card['category']]
    idx = next((i for i, c in enumerate(same_cat) if c['slug'] == card['slug']), 0)
    for c in same_cat[idx + 1:] + same_cat[:idx]:
        add(c)
    for c in CARDS:  # tiny categories: top up from the rest of the catalogue
        add(c)
    return picked

def build_related_html(card: dict) -> str:
    rel = related_for(card)
    dinner = DINNER_LINK_HTML if DINNER_LIVE and card['slug'] in DINNER_SLUGS else ''
    if not rel:
        return dinner
    cat = card['category']
    label = CATEGORY_LABELS.get(cat, cat)
    heading = f'More {label}' if cat else 'More Recipes'
    see_all = (f'<a class="related-all" href="/#{cat_id(cat)}">See all {h(label)} &rsaquo;</a>' if cat
               else '<a class="related-all" href="/#all-recipes">See all recipes &rsaquo;</a>')
    return (
        f'{dinner}<section class="related" aria-label="Related recipes">'
        f'<h2 class="section-heading">{h(heading)}</h2>'
        '<div class="related-grid">' + ''.join(card_html(c, 'grid-card') for c in rel) + '</div>'
        f'{see_all}</section>'
    )

CARD_BY_SLUG = {c['slug']: c for c in CARDS}

# ── Generate pages ────────────────────────────────────────────────────────────
generated  = 0
all_slugs  = []
for r in recipes:
    name       = r.get('name', 'Untitled')
    slug       = r.get('slug') or to_slug(name)
    all_slugs.append(slug)
    desc       = r.get('description', '')
    headnote   = r.get('headnote', '')
    source     = r.get('source', '')
    chef       = r.get('chef', '').strip()
    yield_     = r.get('yield', '')
    category   = r.get('category', '')
    keywords   = r.get('keywords', '')
    image      = r.get('imageUrl', '')
    ingredients = r.get('ingredients', [])
    steps      = r.get('steps', r.get('instructions', []))

    # ── SEO: extract restaurant for title/description ─────────────────────────
    restaurant = extract_restaurant(source)

    # 1. SEO title — prepend restaurant if available
    if restaurant:
        seo_title = f"{restaurant} {name} – Yes Chef"
    else:
        seo_title = f"{name} – Yes Chef"

    # 2. SEO meta description — mention restaurant/chef for relevance
    if desc:
        base_desc = desc.rstrip('.')
        if restaurant:
            seo_description = f"Inspired by {restaurant} — {base_desc}."
        elif chef:
            seo_description = f"Inspired by {chef}: {base_desc}."
        else:
            seo_description = desc
    else:
        seo_description = f"{name} recipe on Yes Chef."

    # ── Visible page content (unchanged) ─────────────────────────────────────
    hero_html = (
        f'<img class="recipe-hero-img" src="{h(image)}" alt="{h(name)}" itemprop="image" loading="eager">'
        if image else ''
    )

    meta_parts = []
    if source: meta_parts.append(f"Source: {h(source)}")
    if chef:   meta_parts.append(f"Inspiring Chef: {h(chef)}")
    meta_html = '<br>'.join(meta_parts)

    desc_html  = f'<p class="recipe-description" itemprop="description">{h(desc)}</p>' if desc else ''
    headnote_html = f'<p class="recipe-headnote">{h(headnote)}</p>' if headnote else ''
    yield_html = f'<p class="recipe-yield" itemprop="recipeYield">{h(yield_)}</p>' if yield_ else ''

    ing_html = '\n'.join(f'<li>{ing_line(i)}</li>' for i in ingredients)
    ingredients_section_html = (
        '<h2 class="section-heading">Ingredients:</h2>'
        f'<ul class="ing-list" itemprop="recipeIngredient">{ing_html}</ul>'
    ) if ingredients else ''

    # Specialty items render as a wrapping row of compact chips rather than
    # repeating a full "Need it? Click here to start cooking" sentence per
    # item — at 8-10 items that sentence repeated reads as spammy. Matches
    # the same chip treatment used in the app (recipe_detail_screen.dart).
    tools = r.get('specialtools', [])
    if tools:
        bag_icon = (
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" '
            'stroke-linecap="round" stroke-linejoin="round">'
            '<path d="M6 7h12l1 13H5L6 7z"/><path d="M9 7a3 3 0 0 1 6 0"/></svg>'
        )
        tool_items = []
        for t in tools:
            item_text = h(t.get('item', ''))
            link      = t.get('link', '').strip()
            if link:
                tool_items.append(
                    f'<li><a href="{h(link)}" class="tool-chip has-link" '
                    f'target="_blank" rel="noopener sponsored">{item_text}{bag_icon}</a></li>'
                )
            else:
                tool_items.append(f'<li><span class="tool-chip">{item_text}</span></li>')
        tools_html = (
            '<hr class="divider">'
            '<h2 class="section-heading">Speciality Items:</h2>'
            f'<ul class="tools-list">{"".join(tool_items)}</ul>'
            '<p class="affiliate-disclosure">Yes Chef! may earn a commission from qualifying purchases made through links on this page.</p>'
        )
    else:
        tools_html = ''

    wine = r.get('winePairings', [])
    if wine:
        wine_parts = []
        for w in wine:
            w_link = w.get('link', '').strip()
            w_link_html = (
                f'<p><a href="{h(w_link)}" class="affiliate-link" target="_blank" rel="noopener sponsored">Shop this wine</a></p>'
            ) if w_link else ''
            wine_parts.append(
                f'<div class="wine-item"><strong>{h(w.get("name",""))}</strong>'
                f'<p>{h(w.get("notes",""))}</p>{w_link_html}</div>'
            )
        wine_items = ''.join(wine_parts)
        sommelier_html = (
            '<div class="sommelier-block">'
            '<p>🍷Sommelier\'s Recommendation</p>'
            f'{wine_items}</div>'
        )
    else:
        sommelier_html = ''

    steps_html = '\n'.join(
        f'<li>{h(s.get("instruction", ""))}</li>'
        for s in steps
    )

    sub_recipes = r.get('sub_recipes', [])
    sub_parts = []
    for sr in sub_recipes:
        sr_name  = h(sr.get('name', ''))
        sr_yield = sr.get('yield', '')
        sr_ings  = sr.get('ingredients', [])
        sr_steps = sr.get('steps', sr.get('instructions', []))
        sr_yield_html = f'<p>Yield: {h(sr_yield)}</p>' if sr_yield else ''
        sr_ing_html   = '\n'.join(f'<li>{ing_line(i)}</li>' for i in sr_ings)
        sr_steps_html = '\n'.join(
            f'<li>{h(s.get("instruction", ""))}</li>' for s in sr_steps
        )
        sub_parts.append(
            f'<div class="sub-recipe">'
            f'<h3>{sr_name}</h3>'
            f'{sr_yield_html}'
            f'<h4>Ingredients:</h4><ul>{sr_ing_html}</ul>'
            f'<h4>Steps:</h4><ol>{sr_steps_html}</ol>'
            f'</div>'
        )
    sub_recipes_html = ''.join(sub_parts)

    # ── 3. Recipe JSON-LD Schema ──────────────────────────────────────────────
    schema = {
        "@context": "https://schema.org",
        "@type": "Recipe",
        "name": name,
        "description": desc,
        "url": f"{SITE_URL}/recipes/{slug}/",
        "author": {
            "@type": "Organization" if not chef else "Person",
            "name": chef if chef else "Yes Chef!"
        },
        "publisher": {
            "@type": "Organization",
            "name": "Yes Chef!",
            "url": SITE_URL
        },
        "recipeCategory": category,
        "keywords": keywords,
        "recipeYield": yield_,
        "recipeIngredient": [ing_plain(i) for i in ingredients],
        "recipeInstructions": [
            {"@type": "HowToStep", "text": s.get('instruction', '')}
            for s in steps
        ]
    }
    if image:
        schema["image"] = image
    if restaurant:
        schema["creditText"] = source
        schema["isBasedOn"] = {"@type": "CreativeWork", "name": restaurant}

    schema_json = json.dumps(schema, ensure_ascii=False, indent=2)
    schema_tag  = f'<script type="application/ld+json">\n{schema_json}\n</script>'

    # ── Inject into template ──────────────────────────────────────────────────
    page = TEMPLATE

    # SEO meta replacements
    page = page.replace('{{SEO_TITLE}}',        h(seo_title))
    page = page.replace('{{SEO_DESCRIPTION}}',  h(seo_description))
    page = page.replace('{{SCHEMA_TAG}}',       schema_tag)

    # Existing replacements (keep all of these the same as before)
    page = page.replace('{{NAME}}',             h(name))
    page = page.replace('{{SLUG}}',             slug)
    page = page.replace('{{DESCRIPTION}}',      h(desc))
    page = page.replace('{{KEYWORDS}}',         h(keywords))
    page = page.replace('{{IMAGE_URL}}',        h(image))
    page = page.replace('{{HERO_IMAGE_HTML}}',  hero_html)
    page = page.replace('{{META_HTML}}',        meta_html)
    page = page.replace('{{DESCRIPTION_HTML}}', desc_html)
    page = page.replace('{{HEADNOTE_HTML}}',    headnote_html)
    page = page.replace('{{YIELD_HTML}}',       yield_html)
    page = page.replace('{{INGREDIENTS_SECTION_HTML}}', ingredients_section_html)
    page = page.replace('{{TOOLS_HTML}}',       tools_html)
    page = page.replace('{{SOMMELIER_HTML}}',   sommelier_html)
    page = page.replace('{{STEPS_HTML}}',       steps_html)
    page = page.replace('{{SUB_RECIPES_HTML}}', sub_recipes_html)
    page = page.replace('{{PDF_CTA_HTML}}',    PDF_CTA_HTML)
    page = page.replace('{{RELATED_HTML}}',    build_related_html(CARD_BY_SLUG[slug]))
    page = page.replace('{{PDF_GATE_CLASS}}',  PDF_GATE_CLASS)

    # The new page, unless it is switched off in pass.json.
    if pass_page.uses_pass_page(slug):
        page = pass_page.render(r, slug, seo_title, seo_description,
                                build_related_html(CARD_BY_SLUG[slug]), PDF_GATE_CLASS, restaurant)

    out_dir  = os.path.join(OUTPUT_DIR, slug)
    out_file = os.path.join(out_dir, 'index.html')
    os.makedirs(out_dir, exist_ok=True)
    with open(out_file, 'w', encoding='utf-8') as f:
        f.write(page)

    print(f"  ✓  {slug}/")
    generated += 1

print(f"\nDone — {generated} recipe pages generated.")

# ── Redirect old URLs to the new ones ─────────────────────────────────────────
# Recipe URLs used to turn accented letters into hyphens
# (/recipes/corn-cr-me-br-l-e/). They now use plain letters
# (/recipes/corn-creme-brulee/). GitHub Pages can't send server redirects, so
# each old URL gets a small page with an instant meta refresh and a canonical
# tag pointing at the new URL; search engines treat that as a permanent move.
# Keep noindex off these pages: it tells Google to drop the old URL instead of
# passing it on to the new one.
REDIRECT_TEMPLATE = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>{title}</title>
<link rel="canonical" href="{url}">
<meta http-equiv="refresh" content="0; url={url}">
<script>location.replace({url_js} + location.search + location.hash);</script>
</head>
<body>
<p>This recipe has moved to <a href="{url}">{url}</a>.</p>
</body>
</html>
"""
live_slugs = set(all_slugs)
redirects  = 0
for r in recipes:
    name = r.get('name', 'Untitled')
    new  = r.get('slug') or to_slug(name)
    old  = legacy_slug(name)
    if old == new or not old or old in live_slugs:
        continue
    url = f"{SITE_URL}/recipes/{new}/"
    old_dir = os.path.join(OUTPUT_DIR, old)
    os.makedirs(old_dir, exist_ok=True)
    with open(os.path.join(old_dir, 'index.html'), 'w', encoding='utf-8') as f:
        f.write(REDIRECT_TEMPLATE.format(title=h(name), url=h(url), url_js=json.dumps(url)))
    print(f"  ↪  {old}/ → {new}/")
    redirects += 1
print(f"✓ {redirects} old recipe URLs redirect to their new URLs")

# ── Render the recipes into the homepage's static HTML ────────────────────────
# The dishes at the top, and the menu shown until someone asks for another one.
# A recipe that is renamed or removed is skipped, so neither list can break the build.
HOME_DISHES = ['corn-creme-brulee', 'pinwheel-lasagna', 'beef-wellington', 'miso-chocolate-tuile-with-caramelized-cocoa-nibs']
HOME_MENU = [
    ('To drink', 'Cocktail', 'caramelized-fig-manhattan'),
    ('To start', 'Starter', 'burrata-sphere-with-basil-oil-tomato-water-snow'),
    ('Main', 'Main', 'beef-wellington'),
    ('On the side', 'Sides', 'corn-creme-brulee'),
    ('Dessert', 'Dessert', 'brown-butter-sable-with-tonka-bean-ganache'),
]
RECIPE_BY_SLUG = {_r.get('slug') or to_slug(_r.get('name', 'Untitled')): _r for _r in recipes}

# The card under the slideshow that leads to the dinner page. It says "Coming soon"
# until the page is on sale.
def build_home_dinner_html() -> str:
    if not os.path.exists(DINNER_PAGE):
        return ''
    tag, go = ('New', 'See the menu') if DINNER_LIVE else ('Coming soon', 'Take a peek')
    return (
        '<div class="w"><a class="teaser" href="/showstopper-dinner/">'
        '<img src="/showstopper-dinner/img/lasagna.webp" alt="" width="720" height="540">'
        f'<span class="teaser-tx"><span class="teaser-tag">{tag}</span>'
        '<strong>The Showstopper Dinner</strong>'
        '<span>Five dishes for eight, one shopping list and a minute-by-minute plan.</span>'
        f'<span class="teaser-go">{go}</span></span></a></div>'
    )

def build_home_parts() -> dict:
    dishes = [(s, RECIPE_BY_SLUG[s]) for s in HOME_DISHES if s in RECIPE_BY_SLUG]
    menu   = [(label, cat, s, RECIPE_BY_SLUG[s]) for label, cat, s in HOME_MENU if s in RECIPE_BY_SLUG]
    return {
        'HOME_HERO':   pass_page.hero_html(dishes),
        'HOME_DINNER': build_home_dinner_html(),
        'HOME_COUNT':  f'<h2 id="count">{len(CARDS)} recipes to choose from</h2>',
        'HOME_MENU':   pass_page.menu_html(menu),
        'RECIPE_GRID': build_grid_html(),
    }

index_path = os.path.join(OUTPUT_DIR, '..', 'index.html')
if os.path.exists(index_path):
    with open(index_path, encoding='utf-8') as f:
        index_src = f.read()
    for part, part_html in build_home_parts().items():
        start, end = f'<!-- {part}_START -->', f'<!-- {part}_END -->'
        pat = re.compile(re.escape(start) + r'.*?' + re.escape(end), re.S)
        if pat.search(index_src):
            index_src = pat.sub(lambda m: f'{start}\n{part_html}\n{end}', index_src, count=1)
        else:
            print(f"! index.html has no {part} markers — not rendered")
    with open(index_path, 'w', encoding='utf-8') as f:
        f.write(index_src)
    print(f"✓ homepage rendered ({len(CARDS)} recipes) → {index_path}")

# ── Regenerate sitemap.xml so it never drifts out of sync with the site ───────
# (previously a hand-maintained file that silently fell behind as recipes
# were added — it stayed at 58 URLs while the site grew to 110 recipes)
sitemap_urls = [f"{SITE_URL}/", f"{SITE_URL}/about.html", f"{SITE_URL}/cook-mode.html"] +[f"{SITE_URL}/recipes/{s}/" for s in all_slugs]
if DINNER_LIVE:
    sitemap_urls.append(f"{SITE_URL}/showstopper-dinner/")
sitemap_body = "\n".join(f"  <url>\n    <loc>{h(u)}</loc>\n  </url>" for u in sitemap_urls)
sitemap_xml = (
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
    f'{sitemap_body}\n'
    '</urlset>\n'
)
sitemap_path = os.path.join(OUTPUT_DIR, '..', 'sitemap.xml')
with open(sitemap_path, 'w', encoding='utf-8') as f:
    f.write(sitemap_xml)
print(f"✓ sitemap.xml regenerated ({len(sitemap_urls)} URLs) → {sitemap_path}")