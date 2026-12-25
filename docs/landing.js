(function () {
  'use strict';

  var reduceMotion = !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
  var faNum = new Intl.NumberFormat('fa-IR');
  var faDec = new Intl.NumberFormat('fa-IR', { minimumFractionDigits: 1, maximumFractionDigits: 1 });

  /* ---------- Mobile menu ---------- */
  var header = document.getElementById('site-header');
  var menuBtn = document.getElementById('menu-btn');
  var mobileNav = document.getElementById('mobile-nav');

  function closeMenu() {
    if (!menuBtn || !mobileNav) return;
    mobileNav.classList.remove('open');
    menuBtn.setAttribute('aria-expanded', 'false');
    menuBtn.setAttribute('aria-label', 'باز کردن منو');
  }

  if (menuBtn && mobileNav) {
    menuBtn.addEventListener('click', function () {
      var open = mobileNav.classList.toggle('open');
      menuBtn.setAttribute('aria-expanded', open ? 'true' : 'false');
      menuBtn.setAttribute('aria-label', open ? 'بستن منو' : 'باز کردن منو');
    });
    mobileNav.querySelectorAll('a').forEach(function (a) {
      a.addEventListener('click', closeMenu);
    });
    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape') closeMenu();
    });
    document.addEventListener('click', function (e) {
      if (!mobileNav.classList.contains('open')) return;
      if (header && !header.contains(e.target)) closeMenu();
    });
    window.addEventListener('resize', function () {
      if (window.innerWidth > 900) closeMenu();
    });
  }

  /* ---------- Header state + scroll progress ---------- */
  var scrollBar = document.getElementById('scroll-bar');
  var ticking = false;

  function onScroll() {
    if (ticking) return;
    ticking = true;
    window.requestAnimationFrame(function () {
      ticking = false;
      var y = window.scrollY || window.pageYOffset || 0;
      if (header) header.classList.toggle('scrolled', y > 12);
      if (scrollBar) {
        var doc = document.documentElement;
        var max = doc.scrollHeight - window.innerHeight;
        var p = max > 0 ? Math.min(1, Math.max(0, y / max)) : 0;
        scrollBar.style.transform = 'scaleX(' + p.toFixed(4) + ')';
      }
    });
  }
  onScroll();
  window.addEventListener('scroll', onScroll, { passive: true });
  window.addEventListener('resize', onScroll);

  /* ---------- Active nav link ---------- */
  var navLinks = Array.prototype.slice.call(document.querySelectorAll('.nav-desktop a'));
  var sections = ['features', 'webapp', 'downloads', 'screens', 'faq']
    .map(function (id) { return document.getElementById(id); })
    .filter(Boolean);

  if ('IntersectionObserver' in window && navLinks.length && sections.length) {
    var navIo = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (!entry.isIntersecting) return;
        var id = entry.target.id;
        navLinks.forEach(function (a) {
          if (a.getAttribute('href') === '#' + id) a.setAttribute('aria-current', 'true');
          else a.removeAttribute('aria-current');
        });
      });
    }, { rootMargin: '-42% 0px -52% 0px', threshold: 0 });
    sections.forEach(function (sec) { navIo.observe(sec); });
  }

  /* ---------- FAQ accordion ---------- */
  var faqItems = Array.prototype.slice.call(document.querySelectorAll('.faq-item'));
  faqItems.forEach(function (item) {
    var btn = item.querySelector('.faq-q');
    if (!btn) return;
    btn.addEventListener('click', function () {
      var wasOpen = item.classList.contains('open');
      faqItems.forEach(function (other) {
        other.classList.remove('open');
        var b = other.querySelector('.faq-q');
        if (b) b.setAttribute('aria-expanded', 'false');
      });
      if (!wasOpen) {
        item.classList.add('open');
        btn.setAttribute('aria-expanded', 'true');
      }
    });
  });

  /* ---------- Scroll reveal ---------- */
  var revealEls = Array.prototype.slice.call(document.querySelectorAll('.reveal'));
  if (!('IntersectionObserver' in window) || reduceMotion) {
    revealEls.forEach(function (el) { el.classList.add('visible'); });
  } else {
    var revealIo = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) {
          entry.target.classList.add('visible');
          revealIo.unobserve(entry.target);
        }
      });
    }, { rootMargin: '0px 0px -6% 0px', threshold: 0.12 });
    revealEls.forEach(function (el) { revealIo.observe(el); });
  }

  /* ---------- Count-up stats ---------- */
  var counters = Array.prototype.slice.call(document.querySelectorAll('[data-count]'));
  function animateCount(el) {
    var target = parseInt(el.getAttribute('data-count'), 10);
    if (!isFinite(target)) return;
    var duration = target > 100 ? 1400 : 750;
    var start = performance.now();
    function step(now) {
      var k = Math.min(1, (now - start) / duration);
      var eased = 1 - Math.pow(1 - k, 3);
      el.textContent = faNum.format(Math.round(target * eased));
      if (k < 1) window.requestAnimationFrame(step);
      else el.textContent = faNum.format(target);
    }
    window.requestAnimationFrame(step);
  }
  if (counters.length && !reduceMotion && 'IntersectionObserver' in window) {
    var countIo = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) {
          animateCount(entry.target);
          countIo.unobserve(entry.target);
        }
      });
    }, { threshold: 0.5 });
    counters.forEach(function (el) { countIo.observe(el); });
  }

  /* ---------- Live dashboard simulation ---------- */
  var arc = document.getElementById('rpm-arc');
  var tip = document.getElementById('rpm-tip');
  var rpmVal = document.getElementById('rpm-val');
  var speedVal = document.getElementById('speed-val');
  var tempVal = document.getElementById('temp-val');
  var voltVal = document.getElementById('volt-val');
  var speedBar = document.getElementById('speed-bar');
  var tempBar = document.getElementById('temp-bar');
  var voltBar = document.getElementById('volt-bar');
  var sparkLine = document.getElementById('spark-line');
  var sparkArea = document.getElementById('spark-area');
  var hero = document.getElementById('hero');

  function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }

  function valueAt(t) {
    var base = 1450 + Math.sin(t * 0.5) * 130 + Math.sin(t * 1.62 + 0.8) * 55 + Math.sin(t * 0.19 + 1.4) * 90;
    var rev = Math.pow(Math.max(0, Math.sin(t * 0.36 - 1.2)), 14) * 1250;
    var rpm = clamp(base + rev, 820, 4200);
    var speed = Math.max(0, 66 + (rpm - 1500) * 0.028 + Math.sin(t * 0.27) * 4 + rev * 0.018);
    var temp = 89 + Math.sin(t * 0.11 + 0.4) * 1.4;
    var volt = 14.1 + Math.sin(t * 0.7) * 0.08;
    return { rpm: rpm, speed: speed, temp: temp, volt: volt };
  }

  function setGauge(rpm) {
    if (!arc || !tip) return;
    var p = clamp(rpm / 8000, 0, 1);
    arc.style.strokeDasharray = (p * 75).toFixed(2) + ' 100';
    var angle = (135 + p * 270) * Math.PI / 180;
    tip.setAttribute('cx', (100 + 78 * Math.cos(angle)).toFixed(2));
    tip.setAttribute('cy', (100 + 78 * Math.sin(angle)).toFixed(2));
    if (rpmVal) rpmVal.textContent = faNum.format(Math.round(rpm / 10) * 10);
  }

  function buildChart(values) {
    if (!sparkLine || !sparkArea) return;
    var W = 320, H = 110, padTop = 10, padBottom = 10, n = values.length;
    var step = W / (n - 1);
    var pts = values.map(function (v, i) {
      return [i * step, H - padBottom - clamp(v, 0, 1) * (H - padTop - padBottom)];
    });
    var d = 'M' + pts[0][0].toFixed(1) + ' ' + pts[0][1].toFixed(1);
    for (var i = 1; i < n - 1; i++) {
      var xc = (pts[i][0] + pts[i + 1][0]) / 2;
      var yc = (pts[i][1] + pts[i + 1][1]) / 2;
      d += ' Q ' + pts[i][0].toFixed(1) + ' ' + pts[i][1].toFixed(1) + ' ' + xc.toFixed(1) + ' ' + yc.toFixed(1);
    }
    var last = pts[n - 1];
    d += ' L ' + last[0].toFixed(1) + ' ' + last[1].toFixed(1);
    sparkLine.setAttribute('d', d);
    sparkArea.setAttribute('d', d + ' L ' + W + ' ' + H + ' L 0 ' + H + ' Z');
  }

  var simRunning = false;
  var simRaf = 0;
  var lastGauge = 0;
  var lastChart = 0;
  var chartData = [];
  var heroInView = true;

  function seedChart(t) {
    chartData = [];
    for (var i = 0; i < 44; i++) {
      var v = valueAt(t - (43 - i) * 0.42);
      chartData.push(clamp((v.rpm - 700) / 2800, 0.08, 0.94));
    }
    buildChart(chartData);
  }

  function simFrame(now) {
    if (!simRunning) return;
    if (now - lastGauge > 60) {
      var t = now / 1000;
      var v = valueAt(t);
      setGauge(v.rpm);
      if (speedVal) speedVal.textContent = faNum.format(Math.round(v.speed));
      if (tempVal) tempVal.textContent = faNum.format(Math.round(v.temp));
      if (voltVal) voltVal.textContent = faDec.format(v.volt);
      if (speedBar) speedBar.style.inlineSize = clamp(v.speed / 180 * 100, 4, 100).toFixed(1) + '%';
      if (tempBar) tempBar.style.inlineSize = clamp((v.temp - 50) / 60 * 100, 4, 100).toFixed(1) + '%';
      if (voltBar) voltBar.style.inlineSize = clamp((v.volt - 11) / 4 * 100, 4, 100).toFixed(1) + '%';
      if (now - lastChart > 420) {
        chartData.push(clamp((v.rpm - 700) / 2800, 0.08, 0.94));
        chartData.shift();
        buildChart(chartData);
        lastChart = now;
      }
      lastGauge = now;
    }
    simRaf = window.requestAnimationFrame(simFrame);
  }

  function startSim() {
    if (reduceMotion || simRunning || !arc || !sparkLine) return;
    if (document.hidden || !heroInView) return;
    simRunning = true;
    if (!chartData.length) seedChart((window.performance ? performance.now() : Date.now()) / 1000);
    lastGauge = 0;
    lastChart = 0;
    simRaf = window.requestAnimationFrame(simFrame);
  }

  function stopSim() {
    simRunning = false;
    if (simRaf) window.cancelAnimationFrame(simRaf);
  }

  if (!reduceMotion && arc && sparkLine) {
    if ('IntersectionObserver' in window && hero) {
      var heroIo = new IntersectionObserver(function (entries) {
        heroInView = entries[0].isIntersecting;
        if (heroInView) startSim();
        else stopSim();
      }, { threshold: 0.05 });
      heroIo.observe(hero);
    } else {
      startSim();
    }
    document.addEventListener('visibilitychange', function () {
      if (document.hidden) stopSim();
      else startSim();
    });
  }
})();
