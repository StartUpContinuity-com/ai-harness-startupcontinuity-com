(function () {
  'use strict';

  // Copy buttons — copy the exact text of the referenced <pre> block.
  document.addEventListener('click', function (e) {
    var btn = e.target.closest('[data-copy-target]');
    if (!btn) return;
    var src = document.getElementById(btn.getAttribute('data-copy-target'));
    if (!src) return;
    var text = src.innerText;
    function done(ok) {
      var prev = btn.textContent;
      btn.classList.add('done');
      btn.textContent = ok ? 'Copied ✓' : 'Press Ctrl+C';
      setTimeout(function () { btn.classList.remove('done'); btn.textContent = prev; }, 1800);
    }
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(function () { done(true); }, function () { fallback(text, done); });
    } else { fallback(text, done); }
  });

  function fallback(text, done) {
    var ta = document.createElement('textarea');
    ta.value = text;
    ta.style.position = 'fixed';
    ta.style.opacity = '0';
    document.body.appendChild(ta);
    ta.select();
    var ok = false;
    try { ok = document.execCommand('copy'); } catch (err) { ok = false; }
    document.body.removeChild(ta);
    done(ok);
  }

  // Quickstart tabs
  var tabs = [
    { tab: document.getElementById('tab-cli'), panel: document.getElementById('panel-cli') },
    { tab: document.getElementById('tab-ai'), panel: document.getElementById('panel-ai') }
  ];
  tabs.forEach(function (pair) {
    if (!pair.tab) return;
    pair.tab.addEventListener('click', function () {
      tabs.forEach(function (p) {
        var sel = p.tab === pair.tab;
        p.tab.setAttribute('aria-selected', sel ? 'true' : 'false');
        p.panel.hidden = !sel;
      });
    });
  });

  // Mobile navigation
  var menu = document.querySelector('.menu');
  var links = document.getElementById('nav-links');
  if (menu && links) {
    menu.addEventListener('click', function () {
      var open = links.classList.toggle('open');
      menu.setAttribute('aria-expanded', open ? 'true' : 'false');
    });
    links.addEventListener('click', function (e) {
      if (e.target.tagName === 'A') { links.classList.remove('open'); menu.setAttribute('aria-expanded', 'false'); }
    });
  }

  var year = document.getElementById('year');
  if (year) year.textContent = String(new Date().getFullYear());
})();
