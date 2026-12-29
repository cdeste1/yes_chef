#!/usr/bin/env python3
"""Put The Showstopper Dinner sales page on sale, or take it off again.

  python3 tools/launch_showstopper_dinner.py https://payhip.com/b/XXXXX
  python3 tools/launch_showstopper_dinner.py --off

It edits web/showstopper-dinner/index.html only: the three "On sale soon"
labels become Payhip buttons and the noindex line goes, so Google can list
the page. Once noindex is gone, generate.py also adds the page to the sitemap
and puts a link to it on its five recipe pages. --off takes all of that back.
Nothing is live until the change is pushed to main.
"""
import os
import re
import sys

PAGE = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'web', 'showstopper-dinner', 'index.html')
NOINDEX = '  <meta name="robots" content="noindex">\n'
ANCHOR = 'turns the three "On sale soon" labels into Payhip buttons. -->\n'
SOON = re.compile(r'<span class="buy soon" data-buy="(\w+)">On sale soon</span>')
LIVE = re.compile(r'<a class="buy" href="[^"]*" data-buy="(\w+)">Get the PDF for \$9</a>')
LINK = re.compile(r'https://payhip\.com/b/([A-Za-z0-9]+)/?')


def main(arg):
    with open(PAGE, encoding='utf-8') as f:
        page = f.read()
    if arg == '--off':
        page = LIVE.sub(r'<span class="buy soon" data-buy="\1">On sale soon</span>', page)
        if NOINDEX not in page:
            page = page.replace(ANCHOR, ANCHOR + NOINDEX, 1)
        want, done = SOON, 'Off sale.'
    else:
        m = LINK.fullmatch(arg)
        if not m:
            sys.exit('Give the product link from Payhip, like https://payhip.com/b/XXXXX')
        page = LIVE.sub(r'<span class="buy soon" data-buy="\1">On sale soon</span>', page)
        page = SOON.sub(lambda s: f'<a class="buy" href="https://payhip.com/buy?link={m[1]}" data-buy="{s[1]}">Get the PDF for $9</a>', page)
        page = page.replace(NOINDEX, '')
        want, done = LIVE, f'On sale through Payhip product {m[1]}.'
    if len(want.findall(page)) != 3 or (NOINDEX in page) != (arg == '--off'):
        sys.exit('The page is not in the shape this script expects. Nothing was changed.')
    with open(PAGE, 'w', encoding='utf-8') as f:
        f.write(page)
    print(done, 'Push to main to make it live.')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
