"""
The 'on the pass' look (option 5), used by generate.py for every recipe page
and for the parts of the home page that come from the recipes. With "enabled"
false in pass.json the recipe pages go back to recipe-template.html.

The whole recipe is in the HTML, so search engines and people without
JavaScript get all of it. /assets/pass/pass.js adds Cook Mode on top by reading
the same steps from the page, so there is no second copy of the text.

Preview locally without switching it on:  PASS_PREVIEW=1 python3 generate.py
"""
import html, itertools, json, os, re, unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
SITE_URL = 'https://tryyeschef.app'

with open(os.path.join(HERE, 'pass.json'), encoding='utf-8') as f:
    CONFIG = json.load(f)
ENABLED = CONFIG.get('enabled') is True or os.environ.get('PASS_PREVIEW') == '1'

# Someone cooking a one-part recipe on the site gets this many steps of Cook
# Mode before the hand-over to the app. With several parts they get the first.
FREE_STEPS = 4


def uses_pass_page(slug: str) -> bool:
    return ENABLED


def h(text) -> str:
    return html.escape(str(text or ''))


# ── Words ────────────────────────────────────────────────────────────────────
def tidy(text: str) -> str:
    """Small typos in the recipe files: 'steak!.' and '1 1/2cup'."""
    text = re.sub(r'!\.(?=\s|$)', '!', (text or '').strip())
    return re.sub(r'(\d)(cups?|tablespoons?|teaspoons?)\b', r'\1 \2', text)


def pretty_time(minutes: float) -> str:
    if minutes >= 1440:
        days = round(minutes / 1440 * 2) / 2
        return '1 day' if days == 1 else f'{days:g} days'
    if minutes < 60:
        return f'{max(5, round(minutes / 5) * 5)} min'
    return f'{round(minutes / 30) / 2:g} hr'


def even_lines(name: str):
    """Break the name into even lines. Returns the lines and a font factor
    that makes the longest one fit the bubble."""
    words = name.split()
    want = 1 if len(name) <= 9 else 2 if len(name) <= 26 else 3
    best = None
    for n in range(min(want, len(words))):
        for cuts in itertools.combinations(range(1, len(words)), n):
            edges = (0, *cuts, len(words))
            lines = [' '.join(words[a:b]) for a, b in zip(edges, edges[1:])]
            key = (max(map(len, lines)), len(lines))
            if best is None or key < best[0]:
                best = (key, lines)
    return best[1], round(min(14.6, 112 / best[0][0]), 2)


def amount_of(r: dict) -> str:
    """'4 parts', or '13 steps' for a dish that is made in one go."""
    parts = parts_of(r)
    count, total = len(parts), sum(len(p['steps']) for p in parts)
    return f'{count} parts' if count > 1 else f'{total} step{"" if total == 1 else "s"}'


def short_when(r: dict) -> str:
    """The line under a dish on a card: '6 hr, 13 steps'."""
    minutes = r.get('total_minutes')
    return f'<b>{pretty_time(minutes)}</b> {amount_of(r)}' if minutes else f'<b>{amount_of(r)}</b>'


def photo_html(src: str, name: str, slug: str, first: bool = False, css: str = '') -> str:
    """The dish photo in a bubble shaped like the Yes Chef logo. A photo whose
    dish is off center can be moved with "photo_position" in pass.json."""
    spot = CONFIG.get('photo_position', {}).get(slug)
    style = f' style="object-position:{h(spot)}"' if spot else ''
    load = 'fetchpriority="high"' if first else 'loading="lazy"'
    img = f'<img src="{h(src)}" alt="{h(name)}" {load} decoding="async"{style}>' if src else ''
    return f'<span class="pic{css}">{img}</span>'


def bubble_html(name: str, tag: str = 'h1') -> str:
    """The black bubble with the recipe name in it."""
    head, tail = split_name(name)
    lines, factor = even_lines(head)
    rest = f' <span class="rest">{h(tail)}</span>' if tail else ''
    return f'<{tag} class="bubble" style="--f:{factor}">{" <br>".join(map(h, lines))}{rest}</{tag}>'


def split_name(name: str):
    """'Lobster Tacos with Saffron Tortilla' -> the dish, and the rest."""
    m = re.match(r'^(.{8,}?)( with |, | – )(.+)$', name)
    if not m or len(name) <= 30:
        return name, ''
    return m.group(1), ('with ' if m.group(2) == ' with ' else '') + m.group(3)


# ── Timers and per-step ingredients ──────────────────────────────────────────
DURATION = re.compile(
    r'(about |another )?(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*(\d+(?:\.\d+)?))?[\s-]*'
    r'(seconds?|secs?|minutes?|mins?|hours?|hrs?)\b', re.I)
TEMPERATURE = re.compile(r'\d{2,3}(?:\s*[-–]\s*\d{2,3})?\s?°\s?[FC]')


def timers_in(text: str):
    """[(seconds, '25 min')] for each time a step names. For a range the timer
    is the lower end, which is when to start checking."""
    found = {}
    for m in DURATION.finditer(text):
        unit = m.group(4)[0].lower()
        seconds = round(float(m.group(2)) * {'s': 1, 'm': 60, 'h': 3600}[unit])
        if seconds >= 20:
            found.setdefault(seconds, f"{m.group(2)} {({'s': 'sec', 'm': 'min', 'h': 'hr'})[unit]}")
    return list(found.items())


def bold_times(text: str) -> str:
    out = DURATION.sub(lambda m: f"{m.group(1) or ''}<b>{m.group(0)[len(m.group(1) or ''):]}</b>", h(text))
    return TEMPERATURE.sub(lambda m: f'<b>{m.group(0)}</b>', out)


STOP = set('fresh large small whole ground kosher unsalted salted extra virgin fine finely dried heavy black '
           'white yellow color ears granulated divided optional good quality powder sheet sheets leaves plus '
           'more with from into neutral pure high'.split())


def _norm(text: str) -> str:
    text = ''.join(c for c in unicodedata.normalize('NFKD', text.lower()) if not unicodedata.combining(c))
    text = text.replace('tomato paste', 'tomatopaste')
    text = re.sub(r'half (?:&|and) half', 'halfandhalf', text)
    # 'corn mixture' is something you already made, not the corn
    text = re.sub(r'\w+ mixture', '', text)
    return re.sub(r'\b(?:second|first|other)? ?half\b', '', text)


def used_in(ingredients: list, step: str):
    """Indexes of the ingredients a step names."""
    if re.search(r'\ball (?:the )?ingredients\b', step, re.I):
        return list(range(len(ingredients)))
    text = ' ' + _norm(step) + ' '
    hits = []
    for i, ing in enumerate(ingredients):
        words = [w for w in re.split(r'[^a-z]+', _norm(ing.get('item', ''))) if len(w) > 2 and w not in STOP]
        if any(' ' + re.sub(r'(es|s)$', '', w) in text for w in words):
            hits.append(i)
    return hits


# ── A name for each step, for Google ─────────────────────────────────────────
# Only in the recipe data. Nobody sees it on the page, and it can't go stale: it
# is always cut from the step itself, so a step edited in the portal just works.
NAME_LENGTH = 60
VERBS = ('add|adjust|allow|arrange|bake|baste|beat|blend|blitz|boil|bring|broil|brown|brush|char|chill|coat|combine|cook|cool|cover|cut|'
         'deglaze|dice|discard|divide|drain|dredge|drizzle|drop|dry|dust|emulsify|fill|finish|flip|fold|form|freeze|fry|garnish|grate|'
         'grind|heat|incorporate|keep|knead|ladle|lay|leave|let|lower|make|mash|melt|mince|mix|overlap|pat|peel|pipe|place|pour|press|'
         'proof|pulse|put|reduce|refrigerate|remove|rest|return|roast|roll|rub|sauté|scatter|scoop|score|scrape|seal|sear|season|'
         'serve|set|shake|shape|shred|sift|simmer|skim|slice|slide|smoke|soak|spoon|spread|sprinkle|squeeze|stand|steam|stir|store|'
         'strain|sweat|swirl|take|tap|tear|tie|toast|top|torch|toss|transfer|trim|turn|warm|whip|whisk|wipe|wrap')
# 'Plating: ' and 'While they cook, ' say when, not what
LEAD_IN = re.compile(r'(?:[^\s:]+|for the [^:]+|plating layer \d+): +(?=\S)|(?:after|as|at|before|during|finally|first|for|if|in|'
                     r'just before|meanwhile|next|now|off|on|once|over|separately|then|to|using|when|while|with|working)\b[^,;:.]*, +(?=\S)', re.I)
# Where the first thing a step asks for ends
PHRASE_END = re.compile(r'[;(—]|:(?= )| [-–] |(?<=[^\d\s]{2})(?<! St)[.!?](?= |$)|,? (?:after|because|before|if|once|so|then|unless|until|when|which|while)(?= )|'
                        r',? (?:keeping|leaving|making|pulling|reserving|sealing|stirring|using) |, (?:(?:and|but|or) )?(?:\w+ly )?(?:%s)\b' % VERBS, re.I)
JOIN = re.compile(r' (?:along|and|around|at|between|by|for|from|in|into|on|onto|over|through|to|under|with|without) ')
# Words a phrase can't end on, and a second action that lost its object
LOOSE_END = re.compile(r'(?:,? and (?:\w+ly )?(?:%s)(?: (?:it|them|each|one|in))*|[\s,&–-]+(?:a|about|an|and|are|as|at|be|but|by|each|filled|for|'
                       r'from|in|into|is|its|just|lined|not|of|on|or|over|regulated|right|the|then|to|up|very|with|without|your))$' % VERBS, re.I)


def step_name(text: str) -> str:
    """A short name for a step, for Google: the first thing it asks for, in the
    step's own words. 'While they cook, melt the butter over medium heat. Let
    the sage...' -> 'Melt the butter over medium heat'."""
    whole = out = ' '.join(text.split()).strip(' .!')
    for _ in range(2):
        m = LEAD_IN.match(out)
        if m and ' ' in out[m.end():]:
            out = out[m.end():]
    ends = [m.start() for m in PHRASE_END.finditer(out) if ' ' in out[:m.start()].split(',')[0]]
    if ends:
        out = out[:ends[0]]
        if re.search(r'(?<!thin)(?<!thick)(?<! hot), ', out) and not re.search(r'\b(?:and|or)\b', out.rsplit(', ', 1)[1]):
            out = out.split(', ')[0]   # half a list
    if len(out) > NAME_LENGTH:
        head = out[:NAME_LENGTH + 1]
        joins = [m.start() for m in JOIN.finditer(head) if head[:m.start()].count(' ') > 1]
        out = head.split(', ')[0] if ' ' in head.split(', ')[0] and ', ' in head else head[:joins[-1] if joins else head.rfind(' ')]
        while LOOSE_END.search(out):
            out = LOOSE_END.sub('', out)
    # '... and keep', '... just', '... and into 2 inch' (pieces)
    out = re.sub(r'(?:,? (?:in|into) (?:a )?\d+ ?(?:inch|°C|°F))?(?:,? and (?:drop|keep|leave|put|set)|,? (?:and|or|just))?$', '',
                 out.strip(' .!,;:–-')) or whole
    return out[:1].upper() + out[1:]


# ── Pieces of the page ───────────────────────────────────────────────────────
def ticket_color(i: int, count: int) -> str:
    """Tickets warm from cream to Yes Chef orange, part by part."""
    share = 0 if count < 2 else (i / (count - 1)) ** 1.15
    cream, orange = (255, 244, 224), (245, 130, 32)
    return '#%02x%02x%02x' % tuple(round(c + (o - c) * share) for c, o in zip(cream, orange))


def parts_of(r: dict):
    """Parts in cooking order: the sub-recipes, then the dish itself."""
    parts = [{'name': s.get('name', ''), 'ingredients': s.get('ingredients', []),
              'steps': s.get('steps', s.get('instructions', [])), 'yield': s.get('yield', '').strip()}
             for s in r.get('sub_recipes', [])]
    parts.append({'name': 'Put it together' if parts else 'Method', 'ingredients': r.get('ingredients', []),
                  'steps': r.get('steps', r.get('instructions', []))})
    return [p for p in parts if p['steps'] or p['ingredients']]


ARROW = ('<svg class="arrow" width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
         'stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m15 5-7 7 7 7"/></svg>')


def ticket_html(p: dict, i: int, count: int) -> str:
    ings = []
    for j, g in enumerate(p['ingredients']):
        qty, note = tidy(g.get('quantity', '')), tidy(g.get('note', ''))
        ings.append(f'<li id="i{i + 1}-{j + 1}">' + (f'<b>{h(qty)}</b> ' if qty else '')
                    + f'<span>{h(g.get("item", "").strip())}</span>' + (f'<small>, {h(note)}</small>' if note else '') + '</li>')
    steps = []
    for j, s in enumerate(p['steps']):
        text, note = s.get('instruction', '').strip(), (s.get('note') or '').strip()
        timers = '|'.join(f'{sec}:{label}' for sec, label in timers_in(text))
        use = ' '.join(str(k + 1) for k in used_in(p['ingredients'], text))
        steps.append(f'<li id="s{i + 1}-{j + 1}" data-use="{use}" data-timers="{h(timers)}"><i>{j + 1}</i><div>'
                     f'<p class="t">{bold_times(text)}</p>' + (f'<p class="n">{h(note)}</p>' if note else '') + '</div></li>')
    makes = f'<p class="makes">Yield: {h(p["yield"])}</p>' if p.get('yield') else ''
    need = f'<div><h3>You need</h3>{makes}<ul class="ing-list">{"".join(ings)}</ul></div>' if ings else makes
    return (f'<details class="tick" data-part="{i + 1}" data-tone="{ticket_color(i, count)}" style="--c:{ticket_color(i, count)}"'
            f'{" open" if i == 0 else ""}><summary><span class="no">{i + 1}</span><span class="nm"><b>{h(p["name"])}</b>'
            f'<small>{len(steps)} step{"" if len(steps) == 1 else "s"}</small></span>{ARROW}</summary><div class="open">{need}'
            f'<div><h3>Do this</h3><ol class="steps-list">{"".join(steps)}</ol></div></div></details>')


NUMBERS = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten']
GOALS = {'Cocktail': 'to your drink', 'Dessert': 'to dessert', 'Brunch': 'to brunch', 'Bread': 'to the table'}


def schema_tag(r: dict, slug: str, parts: list, restaurant: str) -> str:
    """Recipe data for Google. The recipe is Yes Chef's own version, so Yes Chef
    is the author; the restaurant and chef it draws on are credited as such."""
    url = f'{SITE_URL}/recipes/{slug}/'
    source, chef = r.get('source', '').strip(), r.get('chef', '').strip()
    sections = []
    for i, p in enumerate(parts):
        # No picture per step: the only photo is of the finished dish, and Google
        # asks for one that shows the step itself.
        steps = [{'@type': 'HowToStep', 'name': step_name(s.get('instruction', '')),
                  'text': s.get('instruction', '').strip(), 'url': f'{url}#s{i + 1}-{j + 1}'}
                 for j, s in enumerate(p['steps'])]
        sections.append({'@type': 'HowToSection', 'name': p['name'], 'itemListElement': steps})
    data = {
        '@context': 'https://schema.org', '@type': 'Recipe',
        'name': r.get('name', ''), 'description': tidy(r.get('description', '')), 'url': url,
        'author': {'@type': 'Organization', 'name': 'Yes Chef!', 'url': SITE_URL},
        'publisher': {'@type': 'Organization', 'name': 'Yes Chef!', 'url': SITE_URL},
        'recipeCategory': r.get('category', ''), 'keywords': r.get('keywords', ''),
        'recipeYield': r.get('yield', ''),
        'recipeIngredient': [' '.join(filter(None, [tidy(g.get('quantity', '')), g.get('item', '').strip(),
                                                    f"({tidy(g['note'])})" if g.get('note') else '']))
                             for p in parts for g in p['ingredients']],
        'recipeInstructions': sections if len(sections) > 1 else sections[0]['itemListElement'],
    }
    if r.get('imageUrl'):
        data['image'] = r['imageUrl']
    # Google only gets a time that a person has confirmed
    if r.get('total_minutes') and slug in CONFIG.get('minutes_checked', []):
        data['totalTime'] = f"PT{int(r['total_minutes'])}M"
    if restaurant:
        data['isBasedOn'] = {'@type': 'CreativeWork', 'name': restaurant}
    credit = '. '.join(filter(None, [source[:1].upper() + source[1:], f'Inspiring chef: {chef}' if chef else '']))
    if credit:
        data['creditText'] = credit
    # '</' must not appear inside a script tag
    return ('<script type="application/ld+json">\n'
            + json.dumps(data, ensure_ascii=False, indent=2).replace('</', '<\\/') + '\n</script>')


def serves(amount: str) -> str:
    """Some recipes only say '4'."""
    amount = amount.strip()
    return f'Serves {amount}' if re.fullmatch(r'\d+(?:\s*[-–]\s*\d+)?', amount) else amount


def when_html(r: dict) -> str:
    minutes = r.get('total_minutes')
    if minutes:
        return f'<b>{pretty_time(minutes)}</b><span>start to finish, {amount_of(r)}</span>'
    return f'<b>{amount_of(r)}</b>'


def render(r: dict, slug: str, seo_title: str, seo_description: str, related_html: str, pdf_gate_class: str,
           restaurant: str = '') -> str:
    parts = parts_of(r)
    count, total = len(parts), sum(len(p['steps']) for p in parts)
    # Cook Mode on the site covers the first ticket. A ticket with a step or two
    # is too short to show what it does, so then it's the first few steps.
    whole_ticket = count > 1 and len(parts[0]['steps']) >= 3
    free = len(parts[0]['steps']) if whole_ticket else max(1, min(FREE_STEPS, total - 1))
    credit = []
    if r.get('source', '').strip():
        s = r['source'].strip()
        credit.append(h(s[:1].upper() + s[1:]))
    if r.get('chef', '').strip():
        credit.append('Inspiring chef: ' + h(r['chef'].strip()))

    tools = ''
    if r.get('specialtools'):
        rows, any_link = [], False
        for t in r['specialtools']:
            link = t.get('link', '').strip()
            any_link = any_link or bool(link)
            shop = (f'<a href="{h(link)}" target="_blank" rel="noopener sponsored" data-gear="{h(t.get("item", ""))}" '
                    f'aria-label="Shop for {h(t.get("item", ""))}">Shop</a>') if link else ''
            rows.append(f'<li><span>{h(t.get("item", ""))}</span>{shop}</li>')
        note = '<p>“Shop” links can pay Yes Chef a commission, at no extra cost to you.</p>' if any_link else ''
        tools = f'<section class="gear"><h2>Gear</h2>{note}<ul>{"".join(rows)}</ul></section>'

    wine = ''
    if r.get('winePairings'):
        items = []
        for w in r['winePairings']:
            link = w.get('link', '').strip()
            shop = f' <a href="{h(link)}" target="_blank" rel="noopener sponsored">Shop this wine</a>' if link else ''
            items.append(f'<p><b>{h(w.get("name", ""))}</b> {h(w.get("notes", ""))}{shop}</p>')
        wine = f'<section class="why"><h2>To drink</h2>{"".join(items)}</section>'

    why = (f'<section class="why"><h2>The part that matters</h2><p>{h(r["headnote"])}</p></section>'
           if r.get('headnote') else '')
    values = {
        'SEO_TITLE': h(seo_title), 'SEO_DESCRIPTION': h(seo_description), 'KEYWORDS': h(r.get('keywords', '')),
        'NAME': h(r.get('name', '')), 'SLUG': slug, 'DESCRIPTION': h(tidy(r.get('description', ''))),
        'IMAGE_URL': h(r.get('imageUrl', '')), 'SCHEMA_TAG': schema_tag(r, slug, parts, restaurant),
        'PHOTO_HTML': photo_html(r.get('imageUrl', ''), r.get('name', ''), slug, first=True),
        'BUBBLE_HTML': bubble_html(r.get('name', '')), 'WHEN_HTML': when_html(r), 'YIELD_HTML': f'<p class="m">{h(serves(r["yield"]))}</p>' if r.get('yield') else '',
        'START_NOTE': 'Cook the first ticket right here' if whole_ticket else 'Try the first steps right here',
        'TICKETS_TITLE': f'{NUMBERS[count] if count < len(NUMBERS) else count} ticket{"s" if count > 1 else ""} '
                         f'{GOALS.get(r.get("category"), "to dinner")}',
        'TICKETS_HTML': ''.join(ticket_html(p, i, count) for i, p in enumerate(parts)),
        'WHY_HTML': why, 'GEAR_HTML': tools, 'WINE_HTML': wine,
        'CREDIT_HTML': f'<p class="credit">{". ".join(credit)}.</p>' if credit else '',
        'RELATED_HTML': related_html, 'PDF_GATE_CLASS': pdf_gate_class,
        'FREE_STEPS': str(free),
        'GATE_TITLE': f'One ticket down, {count - 1} to go.' if whole_ticket else 'You’ve got the hang of it.',
    }
    with open(os.path.join(HERE, 'recipe-template-pass.html'), encoding='utf-8') as f:
        page = f.read()
    # One pass, so recipe text can never be mistaken for a placeholder
    return re.sub(r'\{\{([A-Z_]+)\}\}', lambda m: values[m.group(1)], page)


# ── The home page ────────────────────────────────────────────────────────────
MIC = ('<i><svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" '
       'stroke-linecap="round" aria-hidden="true"><rect x="9" y="3" width="6" height="11" rx="3" fill="currentColor"/>'
       '<path d="M5 11a7 7 0 0 0 14 0M12 18v3"/></svg></i>')


def hero_html(dishes: list) -> str:
    """The big dishes at the top. dishes is a list of (slug, recipe)."""
    slides = []
    for i, (slug, r) in enumerate(dishes):
        url = f'/recipes/{slug}/'
        slides.append(
            f'<article class="slide rh"><div class="in">'
            f'<a class="pic-link" href="{url}" tabindex="-1" aria-hidden="true">{photo_html(r.get("imageUrl", ""), "", slug, first=i == 0)}</a>'
            f'<a class="bubble-link" href="{url}">{bubble_html(r.get("name", ""), "h2")}</a>'
            f'<div class="tx"><p class="when">{when_html(r)}</p>'
            f'<a class="start" href="{url}#cook" aria-label="Start Cook Mode for {h(r.get("name", ""))}">{MIC}'
            f'<span>Start Cook Mode<small>Try it right here</small></span></a></div></div></article>')
    return f'<div class="slides" id="slides">{"".join(slides)}</div>'


def menu_html(courses: list) -> str:
    """One dish for each course, on tickets. courses is a list of (label, category, slug, recipe)."""
    rows = []
    for i, (label, category, slug, r) in enumerate(courses):
        rows.append(
            f'<li><a class="course" data-course="{h(category)}" href="/recipes/{slug}/" style="--c:{ticket_color(i, len(courses))}">'
            f'{photo_html(r.get("imageUrl", ""), "", slug)}<span class="nm"><small>{h(label)}</small>'
            f'<b>{h(r.get("name", ""))}</b><span class="grid-card-when">{short_when(r)}</span></span></a></li>')
    return f'<ol class="menu" id="menu">{"".join(rows)}</ol>'
