// The home page: swiping the big dishes, tonight's menu, filters and search.
// Everything shown is already in the page. The full recipes are only fetched
// when someone searches, because ingredients and steps aren't on this page.
(function () {
  var $ = function (s, el) { return (el || document).querySelector(s); };
  var $$ = function (s, el) { return Array.prototype.slice.call((el || document).querySelectorAll(s)); };
  var JSON_URL = 'https://pub-3ae50d56fa834654954be23601470560.r2.dev/assets/recipes.json';
  var calm = matchMedia('(prefers-reduced-motion: reduce)').matches;

  // ── The big dishes ────────────────────────────────────────────────────────
  var slides = $('#slides'), list = $$('.slide', slides), dots = $('#dots');
  list.forEach(function (s, i) {
    var b = document.createElement('button');
    b.type = 'button'; b.setAttribute('aria-label', 'Show ' + $('.bubble', s).textContent);
    b.onclick = function () { slides.scrollTo({ left: i * slides.clientWidth, behavior: calm ? 'auto' : 'smooth' }); };
    dots.append(b);
  });
  function mark() {
    var at = Math.round(slides.scrollLeft / (slides.clientWidth || 1));
    $$('button', dots).forEach(function (b, i) { b.setAttribute('aria-current', i === at); });
  }
  slides.addEventListener('scroll', mark, { passive: true }); mark();

  // ── Tonight's menu ────────────────────────────────────────────────────────
  var again = $('#again'); again.hidden = false;
  again.onclick = function () {
    $$('.course').forEach(function (c) {
      var pool = $$('.cat[data-category="' + c.dataset.course + '"] .grid-card').filter(function (x) { return x.getAttribute('href') !== c.getAttribute('href'); });
      var pick = pool[Math.floor(Math.random() * pool.length)];
      if (!pick) return;
      c.href = pick.getAttribute('href');
      $('.nm > b', c).textContent = $('.grid-card-name', pick).textContent;
      $('.grid-card-when', c).innerHTML = $('.grid-card-when', pick).innerHTML;
      $('.pic', c).replaceWith($('.pic', pick).cloneNode(true));
    });
    if (window.posthog) try { posthog.capture('web_menu_picked'); } catch (e) {}
  };

  // ── Filters and search ────────────────────────────────────────────────────
  var input = $('#search-input'), results = $('#results'), out = $('#results-list'), found = $('#found');
  var chips = $$('#chips a, #chips button'), rest = [$('#ideas'), $('#all-recipes')];
  $('#chips [data-hour]').hidden = false;
  chips.forEach(function (c) { if (c.dataset.cat) c.setAttribute('role', 'button'); });

  function press(chip) { chips.forEach(function (c) { c.setAttribute('aria-pressed', c === chip); }); }
  function show(cards, label) {
    out.replaceChildren.apply(out, cards.map(function (c) { return c.cloneNode(true); }));
    found.textContent = label;
    results.hidden = false; rest.forEach(function (x) { x.hidden = true; });
  }
  function clear() {
    results.hidden = true; out.replaceChildren(); rest.forEach(function (x) { x.hidden = false; }); press(null);
  }
  function count(n) { return n + (n === 1 ? ' recipe' : ' recipes'); }
  press(null);

  $('#chips').addEventListener('click', function (e) {
    var c = e.target.closest('[data-cat],[data-hour]'); if (!c) return;
    e.preventDefault(); input.value = ''; asked++;
    if (c.getAttribute('aria-pressed') === 'true') return clear();
    var cards = c.dataset.cat ? $$('.cat[data-category="' + c.dataset.cat + '"] .grid-card')
      : $$('#all-recipes .grid-card').filter(function (x) { return +x.dataset.minutes && +x.dataset.minutes < 60; });
    show(cards, c.textContent + ', ' + count(cards.length)); press(c);
  });

  // Same ranking as the app: a dish named after the word comes before one that
  // only uses it as an ingredient.
  function relevance(r, q) {
    var has = function (x) { return (x || '').toLowerCase().includes(q); }, score = 0, name = (r.name || '').toLowerCase();
    if (name === q) score += 100; else if (name.startsWith(q)) score += 70; else if (name.includes(q)) score += 50;
    if (has(r.keywords)) score += 40;
    if (has(r.category)) score += 30;
    if (has(r.chef)) score += 30;
    if (has(r.source)) score += 20;
    if (has(r.description)) score += 15;
    if ((r.ingredients || []).some(function (i) { return has(i.item) || has(i.note); })) score += 12;
    if ((r.specialtools || []).some(function (t) { return has(t.item); })) score += 8;
    (r.sub_recipes || []).forEach(function (s) {
      if (has(s.name)) score += 10;
      if ((s.ingredients || []).some(function (i) { return has(i.item); })) score += 6;
    });
    if ((r.steps || []).some(function (s) { return has(s.instruction); })) score += 5;
    return score;
  }

  var loading = null, asked = 0;
  function load() {
    loading = loading || fetch(JSON_URL, { cache: 'no-cache' }).then(function (r) { return r.json(); }).then(function (d) {
      return (Array.isArray(d) ? d : d.recipes).map(function (x) { return x.recipe || x; });
    }).catch(function () { loading = null; return null; });
    return loading;
  }
  // Names in the page stand in for the full recipes if those can't be fetched
  function fromPage() {
    return $$('#all-recipes .grid-card').map(function (c) {
      return { slug: c.getAttribute('href').split('/')[2], name: $('.grid-card-name', c).textContent,
               description: $('.grid-card-desc', c) ? $('.grid-card-desc', c).textContent : '' };
    });
  }
  function search() {
    var typed = input.value.trim(), q = typed.toLowerCase(), me = ++asked;
    if (!q) return clear();
    load().then(function (recipes) {
      if (me !== asked) return; // they typed on
      var hits = (recipes || fromPage()).map(function (r) { return { r: r, score: relevance(r, q) }; })
        .filter(function (x) { return x.score > 0; }).sort(function (a, b) { return b.score - a.score; })
        .map(function (x) { return $('#all-recipes .grid-card[href="/recipes/' + x.r.slug + '/"]'); }).filter(Boolean);
      press(null);
      show(hits, hits.length ? count(hits.length) + ' for “' + typed + '”' : 'Nothing for “' + typed + '” yet. Try a dish, a chef or an ingredient.');
    });
  }
  var wait;
  input.addEventListener('focus', load);
  input.addEventListener('input', function () { clearTimeout(wait); wait = setTimeout(search, input.value ? 200 : 0); });
  $('#search').addEventListener('submit', function (e) { e.preventDefault(); clearTimeout(wait); search(); input.blur(); });

  // /?q=truffle, from Google's search box or a shared link
  var q = new URLSearchParams(location.search).get('q');
  if (q) { input.value = q; search(); }

  addEventListener('load', function () { try { (window.adsbygoogle = window.adsbygoogle || []).push({}); } catch (e) {} });
})();
