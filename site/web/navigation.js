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

// Liquid glass behind the scrolled nav pill. Vanilla port of React Bits GlassSurface
// (SVG refraction in Chromium, frosted glass in Safari and Firefox).
(() => {
  const shell = document.querySelector('.gtw-nav-shell');
  if (!shell) return;

  const o = {
    borderWidth: 0.07,
    brightness: 50,
    opacity: 0.93,
    blur: 11,
    displace: 0.5,
    backgroundOpacity: 0.55,
    saturation: 1,
    distortionScale: -180,
    redOffset: 0,
    greenOffset: 10,
    blueOffset: 20,
    xChannel: 'R',
    yChannel: 'G',
    mixBlendMode: 'difference'
  };

  const ua = navigator.userAgent;
  const svgFilters = (() => {
    if ((/Safari/.test(ua) && !/Chrome/.test(ua)) || /Firefox/.test(ua)) return false;
    const probe = document.createElement('div');
    probe.style.backdropFilter = 'url(#gtw-glass-probe)';
    return probe.style.backdropFilter !== '';
  })();

  const uid = Math.random().toString(36).slice(2, 8);
  const filterId = `gtw-glass-filter-${uid}`;
  const glass = document.createElement('span');
  glass.className = `gtw-glass ${svgFilters ? 'gtw-glass--svg' : 'gtw-glass--fallback'}`;
  glass.setAttribute('aria-hidden', 'true');
  glass.style.setProperty('--glass-frost', o.backgroundOpacity);
  glass.style.setProperty('--glass-saturation', o.saturation);
  glass.style.setProperty('--filter-id', `url(#${filterId})`);

  const channel = (name, matrix) => `
    <feDisplacementMap in="SourceGraphic" in2="map" result="disp${name}" data-ch="${name}" />
    <feColorMatrix in="disp${name}" type="matrix" values="${matrix}" result="${name}" />`;

  if (svgFilters) {
    glass.innerHTML = `
      <svg class="gtw-glass__filter" xmlns="http://www.w3.org/2000/svg">
        <defs>
          <filter id="${filterId}" color-interpolation-filters="sRGB" x="0%" y="0%" width="100%" height="100%">
            <feImage x="0" y="0" width="100%" height="100%" preserveAspectRatio="none" result="map" />
            ${channel('red', '1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0')}
            ${channel('green', '0 0 0 0 0 0 1 0 0 0 0 0 0 0 0 0 0 0 1 0')}
            ${channel('blue', '0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0 0 1 0')}
            <feBlend in="red" in2="green" mode="screen" result="rg" />
            <feBlend in="rg" in2="blue" mode="screen" result="output" />
            <feGaussianBlur in="output" stdDeviation="${o.displace}" />
          </filter>
        </defs>
      </svg>`;
    const offsets = { red: o.redOffset, green: o.greenOffset, blue: o.blueOffset };
    glass.querySelectorAll('feDisplacementMap').forEach((node) => {
      node.setAttribute('scale', String(o.distortionScale + offsets[node.dataset.ch]));
      node.setAttribute('xChannelSelector', o.xChannel);
      node.setAttribute('yChannelSelector', o.yChannel);
    });
  } else {
    glass.innerHTML = '<span class="gtw-glass__sheen"></span><span class="gtw-glass__rim"></span>';
  }

  shell.prepend(glass);
  shell.closest('.gtw-nav').classList.add('has-glass');
  if (!svgFilters) return;

  const feImage = glass.querySelector('feImage');
  let lastKey = '';
  const updateMap = () => {
    const w = glass.offsetWidth;
    const h = glass.offsetHeight;
    if (!w || !h) return;
    const r = Math.min(parseFloat(getComputedStyle(glass).borderTopLeftRadius) || 0, h / 2);
    const key = `${w}x${h}r${r}`;
    if (key === lastKey) return;
    lastKey = key;
    const edge = Math.min(w, h) * (o.borderWidth * 0.5);
    const svg = `<svg width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" xmlns="http://www.w3.org/2000/svg">
      <defs>
        <linearGradient id="r" x1="100%" y1="0%" x2="0%" y2="0%"><stop offset="0%" stop-color="#0000"/><stop offset="100%" stop-color="red"/></linearGradient>
        <linearGradient id="b" x1="0%" y1="0%" x2="0%" y2="100%"><stop offset="0%" stop-color="#0000"/><stop offset="100%" stop-color="blue"/></linearGradient>
        <filter id="s" filterUnits="userSpaceOnUse" x="0" y="0" width="${w}" height="${h}" color-interpolation-filters="sRGB"><feGaussianBlur stdDeviation="${o.blur}"/></filter>
      </defs>
      <rect width="${w}" height="${h}" fill="black"/>
      <rect width="${w}" height="${h}" rx="${r}" fill="url(#r)"/>
      <rect width="${w}" height="${h}" rx="${r}" fill="url(#b)" style="mix-blend-mode:${o.mixBlendMode}"/>
      <rect x="${edge}" y="${edge}" width="${w - edge * 2}" height="${h - edge * 2}" rx="${r}" fill="hsl(0 0% ${o.brightness}% / ${o.opacity})" filter="url(#s)"/>
    </svg>`;
    feImage.setAttribute('href', `data:image/svg+xml,${encodeURIComponent(svg)}`);
  };

  new ResizeObserver(updateMap).observe(glass);
  shell.addEventListener('transitionend', updateMap);
  updateMap();
})();
