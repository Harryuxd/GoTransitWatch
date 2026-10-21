(() => {
  const navigation = document.querySelector('.gtw-nav');
  if (!navigation) return;

  const toggle = navigation.querySelector('.gtw-nav-toggle');
  const menu = navigation.querySelector('.gtw-nav-menu');
  const desktop = window.matchMedia('(min-width: 1100px)');
  if (!toggle || !menu) return;

  const setOpen = (open, restoreFocus = false) => {
    toggle.setAttribute('aria-expanded', String(open));
    toggle.setAttribute('aria-label', open ? 'Close navigation' : 'Open navigation');
    menu.hidden = !open;
    navigation.classList.toggle('is-open', open);
    if (restoreFocus) toggle.focus();
  };

  // Read scroll position on load as well, including restored browser history.
  let scrollScheduled = false;
  const updateScroll = () => {
    navigation.classList.toggle('is-scrolled', window.scrollY > 24);
    scrollScheduled = false;
  };
  window.addEventListener('scroll', () => {
    if (!scrollScheduled) {
      scrollScheduled = true;
      window.requestAnimationFrame(updateScroll);
    }
  }, { passive: true });
  window.addEventListener('pageshow', updateScroll);
  updateScroll();

  const normalizePath = (path) => path.replace(/\/+$/, '') || '/';
  const currentPath = normalizePath(window.location.pathname);
  navigation.querySelectorAll('a[href]').forEach((link) => {
    const destination = new URL(link.href, window.location.href);
    if (destination.origin === window.location.origin &&
        !destination.hash && normalizePath(destination.pathname) === currentPath &&
        link.closest('.gtw-nav-links, .gtw-nav-menu')) {
      link.setAttribute('aria-current', 'page');
    }
  });

  toggle.addEventListener('click', () => {
    setOpen(toggle.getAttribute('aria-expanded') !== 'true');
  });
  navigation.addEventListener('click', (event) => {
    if (event.target.closest('a')) setOpen(false);
  });
  document.addEventListener('click', (event) => {
    if (!navigation.contains(event.target)) setOpen(false);
  });
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape' && toggle.getAttribute('aria-expanded') === 'true') {
      event.preventDefault();
      setOpen(false, true);
    }
  });
  desktop.addEventListener('change', (event) => {
    if (event.matches) setOpen(false);
  });
})();
