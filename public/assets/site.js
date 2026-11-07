// Castle website enhancements. No dependencies. Every page works without this file:
// the theme follows the system, the menu is a native popover, docs disclosures are <details>.
(function () {
  'use strict';
  var doc = document.documentElement;
  var KEY = 'castle-theme';

  // Theme toggle: light <-> dark, starting from the system theme; the choice is kept on this device.
  function current() {
    var set = doc.getAttribute('data-theme');
    if (set === 'light' || set === 'dark') return set;
    return window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
  }
  function label(btn) {
    var next = current() === 'dark' ? 'light' : 'dark';
    btn.setAttribute('aria-label', 'Switch to ' + next + ' theme');
  }
  document.querySelectorAll('[data-theme-toggle]').forEach(function (btn) {
    label(btn);
    btn.addEventListener('click', function () {
      var next = current() === 'dark' ? 'light' : 'dark';
      doc.setAttribute('data-theme', next);
      try { localStorage.setItem(KEY, next); } catch (e) { /* storage blocked: the choice lasts for this page */ }
      document.querySelectorAll('[data-theme-toggle]').forEach(label);
    });
  });

  // Menu sheet: native popover where supported; otherwise a hidden toggle.
  var sheet = document.getElementById('site-sheet');
  if (sheet) {
    var supportsPopover = typeof sheet.showPopover === 'function';
    if (!supportsPopover) {
      sheet.hidden = true;
      document.querySelectorAll('[popovertarget="site-sheet"]').forEach(function (b) {
        b.addEventListener('click', function () {
          var hide = b.getAttribute('popovertargetaction') === 'hide' || !sheet.hidden;
          sheet.hidden = hide;
          if (!hide) { var first = sheet.querySelector('a'); if (first) first.focus(); }
        });
      });
      document.addEventListener('keydown', function (e) { if (e.key === 'Escape') sheet.hidden = true; });
    }
    sheet.addEventListener('click', function (e) {
      var a = e.target.closest && e.target.closest('a');
      if (!a) return;
      if (supportsPopover) { try { sheet.hidePopover(); } catch (err) { /* already closed */ } } else sheet.hidden = true;
    });
    // Keep aria-expanded in step for assistive tech.
    var opener = document.querySelector('.dock-button[popovertarget="site-sheet"]');
    if (opener) {
      opener.setAttribute('aria-expanded', 'false');
      sheet.addEventListener('toggle', function (e) { opener.setAttribute('aria-expanded', e.newState === 'open' ? 'true' : 'false'); });
    }
  }


  // Landing page: look tabs (all panels show without JavaScript).
  var tablist = document.querySelector('.look-tabs');
  if (tablist) {
    doc.classList.add('js');
    var tabs = Array.prototype.slice.call(tablist.querySelectorAll('[role="tab"]'));
    var select = function (tab, focus) {
      tabs.forEach(function (t) {
        var on = t === tab;
        t.setAttribute('aria-selected', on ? 'true' : 'false');
        t.tabIndex = on ? 0 : -1;
        var panel = document.getElementById(t.getAttribute('aria-controls'));
        if (panel) panel.hidden = !on;
      });
      if (focus) tab.focus();
    };
    tabs.forEach(function (t, i) {
      t.addEventListener('click', function () { select(t, false); });
      t.addEventListener('keydown', function (e) {
        var n = e.key === 'ArrowRight' ? i + 1 : e.key === 'ArrowLeft' ? i - 1 : e.key === 'Home' ? 0 : e.key === 'End' ? tabs.length - 1 : null;
        if (n === null) return;
        e.preventDefault();
        select(tabs[(n + tabs.length) % tabs.length], true);
      });
    });
    select(tabs[0], false);
  }

  // Primary colour: any page; the landing page offers the picker. Kept on this device.
  var PKEY = 'castle-primary';
  var name = document.querySelector('[data-primary-name]');
  var choices = Array.prototype.slice.call(document.querySelectorAll('[data-primary-choice]'));
  function applyPrimary(fam) {
    if (fam && fam !== 'pink') doc.setAttribute('data-primary', fam); else doc.removeAttribute('data-primary');
    choices.forEach(function (c) { var on = c.getAttribute('data-primary-choice') === (fam || 'pink'); c.setAttribute('aria-checked', on ? 'true' : 'false'); c.tabIndex = on ? 0 : -1; });
    if (name) name.textContent = (fam || 'pink').charAt(0).toUpperCase() + (fam || 'pink').slice(1);
  }
  var saved = null;
  try { saved = localStorage.getItem(PKEY); } catch (e) { /* storage blocked */ }
  if (choices.length || saved) applyPrimary(saved);
  choices.forEach(function (c, i) {
    c.addEventListener('click', function () {
      var fam = c.getAttribute('data-primary-choice');
      applyPrimary(fam);
      try { localStorage.setItem(PKEY, fam); } catch (e) { /* the choice lasts for this page */ }
    });
    c.addEventListener('keydown', function (e) {
      var n = e.key === 'ArrowRight' || e.key === 'ArrowDown' ? i + 1 : e.key === 'ArrowLeft' || e.key === 'ArrowUp' ? i - 1 : null;
      if (n === null) return;
      e.preventDefault();
      var next = choices[(n + choices.length) % choices.length];
      next.focus(); next.click();
    });
  });

  // Docs disclosures: close after choosing a link on the same page.
  document.querySelectorAll('[data-docs-disclosure]').forEach(function (d) {
    d.addEventListener('click', function (e) {
      var a = e.target.closest && e.target.closest('a[href^="#"]');
      if (a) d.open = false;
    });
  });

  // Scrollspy: mark the section being read in "On this page".
  var links = document.querySelectorAll('.toc-list a[href^="#"]');
  if (links.length && 'IntersectionObserver' in window) {
    var byId = {};
    links.forEach(function (a) {
      var id = decodeURIComponent(a.getAttribute('href').slice(1));
      (byId[id] = byId[id] || []).push(a);
    });
    var heads = Object.keys(byId).map(function (id) { return document.getElementById(id); }).filter(Boolean);
    var visible = new Set();
    var mark = function () {
      var active = null;
      for (var i = 0; i < heads.length; i++) {
        if (visible.has(heads[i])) { active = heads[i]; break; }
      }
      if (!active) {
        // Between headings: the last one above the viewport top.
        for (var j = heads.length - 1; j >= 0; j--) {
          if (heads[j].getBoundingClientRect().top < window.innerHeight * 0.3) { active = heads[j]; break; }
        }
      }
      links.forEach(function (a) { a.removeAttribute('aria-current'); });
      if (active) byId[active.id].forEach(function (a) { a.setAttribute('aria-current', 'location'); });
    };
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (en) { if (en.isIntersecting) visible.add(en.target); else visible.delete(en.target); });
      mark();
    }, { rootMargin: '-80px 0px -60% 0px' });
    heads.forEach(function (h) { io.observe(h); });
  }

  // Search page: filter the full list of pages.
  var input = document.querySelector('[data-search-input]');
  if (input) {
    var items = Array.prototype.slice.call(document.querySelectorAll('[data-search-list] > li'));
    var count = document.querySelector('[data-search-count]');
    var empty = document.querySelector('[data-search-empty]');
    var form = document.querySelector('[data-search-form]');
    var run = function () {
      var terms = input.value.toLowerCase().split(/\s+/).filter(Boolean);
      var shown = 0;
      items.forEach(function (li) {
        var text = li.getAttribute('data-search');
        var ok = terms.every(function (t) { return text.indexOf(t) !== -1; });
        li.hidden = !ok;
        if (ok) shown++;
      });
      if (count) count.textContent = shown + (shown === 1 ? ' page' : ' pages');
      if (empty) empty.hidden = shown !== 0;
    };
    var q = new URLSearchParams(window.location.search).get('q');
    if (q) input.value = q;
    input.addEventListener('input', run);
    if (form) form.addEventListener('submit', function (e) { e.preventDefault(); run(); });
    run();
  }
})();
