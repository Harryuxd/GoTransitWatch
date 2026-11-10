// gotransitwatch.ca · small UI helpers (no framework / build step).
(function () {
  // Current year in footer
  var y = document.getElementById("year");
  if (y) y.textContent = String(new Date().getFullYear());

  // Mobile nav toggle
  var toggle = document.getElementById("navToggle");
  var nav = document.getElementById("nav");
  if (toggle && nav) {
    toggle.addEventListener("click", function () {
      var open = nav.classList.toggle("nav--open");
      toggle.setAttribute("aria-expanded", open ? "true" : "false");
    });
    // Close after tapping a link
    nav.addEventListener("click", function (e) {
      if (e.target.tagName === "A") {
        nav.classList.remove("nav--open");
        toggle.setAttribute("aria-expanded", "false");
      }
    });
  }

  // Nav app icon: cycle Default → Fall → Winter → Spring (same previews as in-app Settings).
  var appIconCycle = document.getElementById("appIconCycle");
  var appIconImg = document.getElementById("appIconImg");
  if (appIconCycle && appIconImg) {
    var appIcons = [
      { src: "/assets/brand/app-icons/default.png", label: "Default" },
      { src: "/assets/brand/app-icons/fall.png", label: "Fall" },
      { src: "/assets/brand/app-icons/winter.png", label: "Winter" },
      { src: "/assets/brand/app-icons/spring.png", label: "Spring" }
    ];
    var iconIndex = 0;
    try {
      var saved = localStorage.getItem("gtw-site-app-icon");
      if (saved !== null) iconIndex = parseInt(saved, 10) || 0;
    } catch (e) { /* private mode */ }

    function applyAppIcon(index) {
      iconIndex = ((index % appIcons.length) + appIcons.length) % appIcons.length;
      var icon = appIcons[iconIndex];
      appIconImg.src = icon.src;
      appIconCycle.setAttribute(
        "aria-label",
        "App icon: " + icon.label + ". Click for the next seasonal icon."
      );
      try { localStorage.setItem("gtw-site-app-icon", String(iconIndex)); } catch (e) { /* noop */ }
      var favicon = document.querySelector('link[rel="icon"]');
      if (favicon) favicon.setAttribute("href", icon.src);
    }

    applyAppIcon(iconIndex);
    appIconCycle.addEventListener("click", function () {
      applyAppIcon(iconIndex + 1);
    });
  }

  // Content entrance: cards earn attention as they enter the viewport.
  var revealables = Array.prototype.slice.call(
    document.querySelectorAll(".tp-proof article, .tp-work-card, .tp-faq-item")
  );
  if ("IntersectionObserver" in window) {
    revealables.forEach(function (node) { node.classList.add("reveal"); });
    var observer = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (!entry.isIntersecting) return;
        entry.target.classList.add("is-visible");
        observer.unobserve(entry.target);
      });
    }, { threshold: 0.12 });
    revealables.forEach(function (node) { observer.observe(node); });
  }
})();

// Enhance the static FAQ only as it approaches the viewport.
(() => {
  const mount = document.getElementById('faq-pro');
  if (!mount) return;
  let loading = false;
  const loadFAQ = async () => {
    if (loading) return;
    loading = true;
    const stylesheet = document.createElement('link');
    stylesheet.rel = 'stylesheet';
    stylesheet.href = '/assets/faq-pro.css?v=20261027-launch1';
    const stylesReady = new Promise((resolve, reject) => {
      stylesheet.onload = resolve;
      stylesheet.onerror = reject;
    });
    document.head.append(stylesheet);
    try {
      const [component] = await Promise.all([import('/assets/faq-pro.js?v=20261027-launch1'), stylesReady]);
      component.mountFAQ(mount);
    } catch {
      // Keep the existing native disclosures usable if loading fails.
      loading = false;
      stylesheet.remove();
    }
  };
  if ('IntersectionObserver' in window) {
    const observer = new IntersectionObserver((entries) => {
      if (entries.some((entry) => entry.isIntersecting)) {
        observer.disconnect();
        loadFAQ();
      }
    }, { rootMargin: '800px' });
    observer.observe(mount);
  } else {
    loadFAQ();
  }
})();
