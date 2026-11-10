// Homepage interactions: scroll-driven hero stages, dock, iPhone Duo tabs,
// nav theme over dark sections, and reveal-on-scroll.
(() => {
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  /* ---------------- Hero stages ---------------- */
  const hero = document.querySelector('.fl-hero');
  const dockButtons = hero ? Array.from(hero.querySelectorAll('.fl-dock button')) : [];
  const STAGES = 4;
  let currentStage = -1;

  const setStage = (stage) => {
    if (!hero || stage === currentStage) return;
    currentStage = stage;
    hero.dataset.stage = String(stage);
    hero.dataset.navTheme = stage >= 2 ? 'dark' : 'light';
    dockButtons.forEach((btn, i) => btn.setAttribute('aria-pressed', String(i === stage)));
    updateNavTheme();
  };

  const heroRun = hero ? hero.querySelector('.fl-hero-run') : null;
  const heroSticky = hero ? hero.querySelector('.fl-hero-sticky') : null;
  const heroRange = () => {
    const stickyTop = parseFloat(getComputedStyle(heroSticky).top) || 0;
    const top = heroRun.getBoundingClientRect().top + window.scrollY - stickyTop;
    const range = Math.max(1, heroRun.offsetHeight - heroSticky.offsetHeight);
    return { top, range };
  };

  const updateHero = () => {
    if (!hero || !heroRun || !heroSticky) return;
    const { top, range } = heroRange();
    const progress = Math.min(1, Math.max(0, (window.scrollY - top) / range));
    setStage(Math.min(STAGES - 1, Math.floor(progress * STAGES)));
  };

  dockButtons.forEach((btn, i) => {
    btn.addEventListener('click', () => {
      if (!heroRun || !heroSticky) return;
      const { top, range } = heroRange();
      const target = top + (range / STAGES) * i + (i ? 8 : 0);
      window.scrollTo({ top: target, behavior: reduceMotion ? 'auto' : 'smooth' });
      setStage(i);
    });
  });

  /* ---------------- Nav theme over dark sections ---------------- */
  const nav = document.querySelector('.gtw-nav');
  const themed = Array.from(document.querySelectorAll('[data-nav-theme]'));
  function updateNavTheme() {
    if (!nav) return;
    const probe = 44; // vertical centre of the nav pill
    let dark = false;
    for (const el of themed) {
      const r = el.getBoundingClientRect();
      if (r.top <= probe && r.bottom > probe) {
        dark = el.dataset.navTheme === 'dark';
        // Sections nested inside the hero win, so keep scanning.
      }
    }
    nav.classList.toggle('is-dark', dark);
  }

  let scheduled = false;
  const onScroll = () => {
    if (scheduled) return;
    scheduled = true;
    requestAnimationFrame(() => {
      scheduled = false;
      updateHero();
      updateNavTheme();
    });
  };
  window.addEventListener('scroll', onScroll, { passive: true });
  window.addEventListener('resize', onScroll);
  window.addEventListener('pageshow', onScroll);
  updateHero();
  updateNavTheme();

  /* ---------------- iPhone Duo tabs ---------------- */
  document.querySelectorAll('[data-fl-tabs]').forEach((root) => {
    const tabs = Array.from(root.querySelectorAll('[role="tab"]'));
    const select = (tab, focus) => {
      tabs.forEach((t) => {
        const on = t === tab;
        t.setAttribute('aria-selected', String(on));
        t.tabIndex = on ? 0 : -1;
        const panel = document.getElementById(t.getAttribute('aria-controls'));
        if (panel) panel.hidden = !on;
      });
      if (focus) tab.focus();
    };
    tabs.forEach((tab, i) => {
      tab.addEventListener('click', () => select(tab));
      tab.addEventListener('keydown', (e) => {
        let next = null;
        if (e.key === 'ArrowRight') next = tabs[(i + 1) % tabs.length];
        if (e.key === 'ArrowLeft') next = tabs[(i - 1 + tabs.length) % tabs.length];
        if (e.key === 'Home') next = tabs[0];
        if (e.key === 'End') next = tabs[tabs.length - 1];
        if (next) { e.preventDefault(); select(next, true); }
      });
    });
  });

  /* ---------------- Reveal ---------------- */
  const reveal = Array.from(document.querySelectorAll('.fl-reveal'));
  if (!('IntersectionObserver' in window) || reduceMotion) {
    reveal.forEach((el) => el.classList.add('is-in'));
  } else {
    const io = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) {
          entry.target.classList.add('is-in');
          io.unobserve(entry.target);
        }
      });
    }, { rootMargin: '0px 0px -8% 0px', threshold: 0.08 });
    reveal.forEach((el) => io.observe(el));
  }
})();
