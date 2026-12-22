"""
Recipe URL slugs, shared by tools/merge_recipes.py and web/recipes/generate.py.

to_slug() turns accented letters into plain ones before slugging, so
"Corn Crème Brûlée" becomes "corn-creme-brulee" (not "corn-cr-me-br-l-e").

legacy_slug() is the old rule, which turned every non-ASCII letter into a
hyphen. It is kept only so generate.py can publish redirects from the old
URLs to the new ones. Don't use it for anything else.
"""

import re, unicodedata

# Letters that Unicode doesn't split into "base letter + accent".
_EXTRA = str.maketrans({
    'ß': 'ss', 'æ': 'ae', 'œ': 'oe', 'ø': 'o', 'ł': 'l', 'đ': 'd',
    'ð': 'd', 'þ': 'th', 'ı': 'i', 'ħ': 'h',
})

def legacy_slug(name: str) -> str:
    return re.sub(r'[^a-z0-9]+', '-', name.lower()).strip('-')

def to_slug(name: str) -> str:
    text = name.lower().translate(_EXTRA)
    text = unicodedata.normalize('NFKD', text)
    text = ''.join(c for c in text if not unicodedata.combining(c))
    return re.sub(r'[^a-z0-9]+', '-', text).strip('-')
