// Cook Mode in the browser, for the 'on the pass' recipe page.
// It reads the steps, timers and ingredients from the recipe on the page.
(function () {
  var $ = function (s, el) { return (el || document).querySelector(s); };
  var $$ = function (s, el) { return Array.prototype.slice.call((el || document).querySelectorAll(s)); };
  var recipe = $('.recipe'), name = recipe.dataset.recipe, free = +recipe.dataset.free;
  var ck = $('#ck'), paper = $('#ck-paper'), under = $('#ck-under'), gate = $('#ck-gate'), hang = $('#ck-hang');
  var X = '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18"/></svg>';

  function track(event, props) {
    if (!window.posthog) return;
    props = props || {}; props.recipe_name = name;
    try { posthog.capture(event, props); } catch (e) {}
  }

  // ── The recipe, read from the page ────────────────────────────────────────
  var parts = $$('.tick').map(function (t) { return { title: $('.nm b', t).textContent, tone: t.dataset.tone, items: $$('.steps-list > li', t) }; });
  var steps = [];
  parts.forEach(function (p, i) {
    if (parts.length > 1) steps.push({ part: i, intro: true });
    p.items.forEach(function (li, j) {
      steps.push({
        part: i, n: j + 1, of: p.items.length, html: $('.t', li).innerHTML, text: $('.t', li).textContent,
        tip: $('.n', li) ? $('.n', li).textContent : '',
        timers: li.dataset.timers ? li.dataset.timers.split('|').map(function (x) { var a = x.split(':'); return { sec: +a[0], label: a[1] }; }) : [],
        use: (li.dataset.use || '').split(' ').filter(Boolean).map(function (k) { return $('#i' + (i + 1) + '-' + k).innerHTML; })
      });
    });
  });
  if (!steps.length) return;

  var at = 0, open = false, gated = false, seenGate = false, say = false, timers = [], tick = null, lock = null, opener = null;

  function clock(s) {
    s = Math.max(0, Math.ceil(s));
    var hr = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), x = ('0' + s % 60).slice(-2);
    return hr ? hr + ':' + ('0' + m).slice(-2) + ':' + x : m + ':' + x;
  }
  function left(t) { return (t.end - Date.now()) / 1000; }
  function esc(s) { var d = document.createElement('i'); d.textContent = s; return d.innerHTML; }
  function cooked(upTo) { return steps.slice(0, upTo).filter(function (s) { return !s.intro; }).length; }

  // ── Drawing ───────────────────────────────────────────────────────────────
  function pageHTML(s) {
    if (s.intro) {
      var all = $$('.tick')[s.part].querySelectorAll('.ing-list li');
      return '<div class="part"><span>Part ' + (s.part + 1) + ' of ' + parts.length + '</span><p>' + esc(parts[s.part].title) + '</p>' +
        '<ul class="use">' + $$('.ing-list li', $$('.tick')[s.part]).slice(0, 8).map(function (l) { return '<li>' + l.innerHTML + '</li>'; }).join('') +
        (all.length > 8 ? '<li>and ' + (all.length - 8) + ' more</li>' : '') + '</ul></div>';
    }
    var next = steps[at + 1], size = s.text.length < 60 ? 9.6 : s.text.length < 110 ? 8 : 7;
    var running = timers.filter(function (t) { return t.at === at; });
    return '<div class="wh"><span>' + esc(parts[s.part].title) + '</span><span>Step ' + s.n + ' of ' + s.of + '</span></div>' +
      '<p class="step" style="--fs:' + size + 'vw">' + s.html + '</p>' + (s.tip ? '<p class="tip">' + esc(s.tip) + '</p>' : '') +
      running.map(function (t) { return '<div class="pill"><b data-timer="' + t.id + '"></b><button type="button" data-stop="' + t.id + '" aria-label="Stop timer">' + X + '</button></div>'; }).join('') +
      (s.timers.length && !running.length ? '<div class="sets">' + s.timers.map(function (t, i) { return '<button type="button" data-set="' + i + '">Start ' + t.label + ' timer</button>'; }).join('') + '</div>' : '') +
      (s.use.length ? '<ul class="use">' + s.use.slice(0, 8).map(function (u) { return '<li>' + u + '</li>'; }).join('') + '</ul>' : '') +
      (next ? '<p class="nx"><b>Next:</b> ' + esc(next.intro ? parts[next.part].title : next.text) + '</p>' : '');
  }

  function draw() {
    var s = steps[at], more = s.part < parts.length - 1;
    hang.hidden = gated; gate.hidden = !gated; $('#ck-ft').hidden = gated;
    $('#ck-seg').innerHTML = parts.map(function (p, i) {
      var L = steps.filter(function (x) { return x.part === i; }), d = L.filter(function (x) { return steps.indexOf(x) <= at; }).length;
      return '<i style="flex:' + L.length + ';--p:' + d / L.length * 100 + '%"></i>';
    }).join('');
    $('#ck-seg').setAttribute('aria-label', 'Step ' + (at + 1) + ' of ' + steps.length);
    paper.style.setProperty('--c', parts[s.part].tone);
    under.hidden = !more; if (more) under.style.setProperty('--c', parts[s.part + 1].tone);
    paper.innerHTML = '<div class="fade" style="display:contents">' + pageHTML(s) + '</div>'; paper.scrollTop = 0;
    $('[data-act=back]', ck).disabled = !at;
    $('[data-act=next]', ck).textContent = s.intro ? 'Start' : 'Next';
    drawTimers();
  }

  function drawTimers() {
    $('#ck-tray').innerHTML = timers.filter(function (t) { return gated || t.at !== at; }).map(function (t) {
      return '<div class="tm' + (left(t) <= 0 ? ' up' : '') + '"><b data-timer="' + t.id + '"></b>' + esc(t.label) + '<button type="button" data-stop="' + t.id + '" aria-label="Stop the ' + esc(t.label) + ' timer">' + X + '</button></div>';
    }).join('');
    paintTimers();
  }
  function paintTimers() {
    $$('[data-timer]', ck).forEach(function (el) {
      var t = timers.filter(function (x) { return x.id === +el.dataset.timer; })[0];
      if (t) { el.textContent = left(t) > 0 ? clock(left(t)) : 'Done'; el.classList.toggle('long', left(t) >= 3600); }
    });
  }

  // ── Timers ────────────────────────────────────────────────────────────────
  var audio = null;
  function chime() {
    try {
      if (navigator.vibrate) navigator.vibrate([200, 100, 200]);
      [0, .35, .7].forEach(function (d) {
        var o = audio.createOscillator(), g = audio.createGain(), t = audio.currentTime + d;
        o.frequency.value = 880; o.connect(g); g.connect(audio.destination);
        g.gain.setValueAtTime(.3, t); g.gain.exponentialRampToValueAtTime(.001, t + .3); o.start(t); o.stop(t + .3);
      });
    } catch (e) {}
  }
  function startTimer(t) {
    // Browsers only allow sound that starts from a tap, so open it here
    try { audio = audio || new (window.AudioContext || window.webkitAudioContext)(); audio.resume(); } catch (e) {}
    timers.push({ id: Date.now(), at: at, end: Date.now() + t.sec * 1000, label: t.label });
    if (!tick) tick = setInterval(beat, 500);
    track('web_cook_mode_timer_started', { seconds: t.sec, step: steps[at].n });
    draw();
  }
  function beat() {
    paintTimers();
    timers.forEach(function (t) { if (!t.rang && left(t) <= 0) { t.rang = true; chime(); drawTimers(); } });
  }
  function stopTimer(id) {
    timers = timers.filter(function (t) { return t.id !== id; });
    if (!timers.length) { clearInterval(tick); tick = null; }
    draw();
  }

  // ── Reading aloud, and keeping the screen on ──────────────────────────────
  function speak() {
    if (!window.speechSynthesis) return;
    speechSynthesis.cancel();
    if (!say || !open || gated) return;
    var s = steps[at];
    speechSynthesis.speak(new SpeechSynthesisUtterance((s.intro ? parts[s.part].title : s.text).replace(/(\d)\s*[-–]\s*(\d)/g, '$1 to $2')));
  }
  function stayAwake() {
    if (navigator.wakeLock && open && !document.hidden) navigator.wakeLock.request('screen').then(function (l) { if (open) lock = l; else l.release(); }).catch(function () {});
  }
  document.addEventListener('visibilitychange', stayAwake);
  if (!window.speechSynthesis) $('[data-act=say]', ck).hidden = true;

  // ── Moving through it ─────────────────────────────────────────────────────
  function show(source) {
    opener = document.activeElement; open = true; gated = false;
    // Coming back after the hand-over starts again; otherwise carry on where they were
    if (cooked(at + 1) >= free && seenGate) at = 0;
    ck.hidden = false; $('#page').inert = true; document.documentElement.style.overflow = 'hidden';
    try { history.pushState({ cook: 1 }, ''); } catch (e) {}   // so the phone's back gesture closes Cook Mode, not the page
    draw(); paper.focus(); stayAwake(); speak();
    track('web_cook_mode_started', { source: source });
  }
  function hide(fromHistory) {
    if (!open) return;
    open = false; ck.hidden = true; $('#page').inert = false; document.documentElement.style.overflow = '';
    if (lock) { lock.release(); lock = null; }
    speak(); if (window.speechSynthesis) speechSynthesis.cancel();
    if (opener) opener.focus({ preventScroll: true });
    track('web_cook_mode_closed', { step: at + 1, of: steps.length, saw_handover: gated });
    if (!fromHistory && history.state && history.state.cook) history.back();
  }
  function move(d) {
    if (gated) return;
    if (d > 0 && (cooked(at + 1) >= free || at === steps.length - 1)) {
      gated = true; seenGate = true; draw(); speak(); $('h2', gate).focus();
      return track('web_cook_mode_handover_shown', { step: at + 1 });
    }
    at = Math.min(steps.length - 1, Math.max(0, at + d)); draw(); paper.focus(); speak();
  }

  document.addEventListener('click', function (e) {
    var b = e.target.closest('button'); if (!b) return; var d = b.dataset;
    if (d.cook) show(d.cook);
    else if (d.act === 'close') hide();
    else if (d.act === 'next') move(1);
    else if (d.act === 'back') move(-1);
    else if (d.act === 'say') { say = !say; b.setAttribute('aria-pressed', say); $('span', b).textContent = say ? 'Reading' : 'Read aloud'; speak(); }
    else if (d.set) startTimer(steps[at].timers[+d.set]);
    else if (d.stop) stopTimer(+d.stop);
  });
  document.addEventListener('keydown', function (e) {
    if (!open) return;
    if (e.key === 'Escape') hide(); else if (e.key === 'ArrowRight') move(1); else if (e.key === 'ArrowLeft') move(-1);
  });
  addEventListener('popstate', function () { hide(true); });

  // ── The page itself ───────────────────────────────────────────────────────
  $$('.start').forEach(function (b) { b.hidden = false; });
  var hero = $('.rh .start'), low = $('#low');
  function stick() { var r = hero.getBoundingClientRect(); low.hidden = r.bottom > 0 && r.bottom <= innerHeight; }
  addEventListener('scroll', stick, { passive: true }); addEventListener('resize', stick); stick();

  // "Start Cook Mode" on the home page lands here with Cook Mode open
  if (location.hash === '#cook') {
    history.replaceState(null, '', location.pathname + location.search);
    show('home');
  }

  $('#share').onclick = function () {
    if (navigator.share) return navigator.share({ title: name, text: name, url: location.href }).catch(function () {});
    navigator.clipboard.writeText(location.href).then(function () {
      var t = document.createElement('div'); t.className = 'toast'; t.setAttribute('role', 'status'); t.textContent = 'Link copied'; document.body.append(t);
      setTimeout(function () { t.remove(); }, 2000);
    }).catch(function () {});
  };
  addEventListener('load', function () {
    $$('.adsbygoogle').forEach(function () { try { (window.adsbygoogle = window.adsbygoogle || []).push({}); } catch (e) {} });
  });
})();
