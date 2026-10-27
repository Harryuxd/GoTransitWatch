// gotransitwatch.ca/trip · shared trip recipient page.
// Ported from framer-components/TripSharePage.tsx to vanilla JS.
(function () {
  var LINES = {
    LW: { name: "Lakeshore West", color: "#98002E" },
    LE: { name: "Lakeshore East", color: "#EE3124" },
    KI: { name: "Kitchener", color: "#008652" },
    BR: { name: "Barrie", color: "#003768" },
    RH: { name: "Richmond Hill", color: "#0097A9" },
    ST: { name: "Stouffville", color: "#7C4D25" },
    MI: { name: "Milton", color: "#F58220" },
  };
  var TZ = "America/Toronto";
  var stopLocations = {};
  var stopLocationsReady = fetch("/assets/trip-stop-locations.json", { credentials: "same-origin" })
    .then(function (r) {
      return r.ok ? r.json() : {};
    })
    .then(function (data) {
      stopLocations = data && typeof data === "object" ? data : {};
      return stopLocations;
    })
    .catch(function () {
      stopLocations = {};
      return stopLocations;
    });

  function isAppleMobile() {
    return /iPhone|iPad|iPod/i.test(navigator.userAgent || "");
  }

  function mapsHref(name, stopCode) {
    var code = String(stopCode || "").toUpperCase();
    var loc = stopLocations[code];
    var label = encodeURIComponent(name);
    if (loc && typeof loc.lat === "number" && typeof loc.lng === "number") {
      if (isAppleMobile()) {
        return "https://maps.apple.com/?ll=" + loc.lat + "," + loc.lng + "&q=" + label;
      }
      return (
        "https://www.google.com/maps/search/?api=1&query=" +
        encodeURIComponent(loc.lat + "," + loc.lng + " (" + name + ")")
      );
    }
    var search = encodeURIComponent(name + ", Ontario, Canada");
    if (isAppleMobile()) {
      return "https://maps.apple.com/?q=" + search;
    }
    return "https://www.google.com/maps/search/?api=1&query=" + search;
  }

  function placeLink(name, stopCode) {
    var link = el(
      "a",
      {
        class: "place-link",
        href: mapsHref(name, stopCode),
        target: "_blank",
        rel: "noopener noreferrer",
      },
      [name]
    );
    link.setAttribute("aria-label", "Open " + name + " in Maps");
    return link;
  }

  var yearEl = document.getElementById("year");
  if (yearEl) yearEl.textContent = String(new Date().getFullYear());

  function isId(value) {
    return !!value && /^[A-Za-z0-9_-]{1,32}$/.test(value);
  }

  function parseTrip(search) {
    var params = new URLSearchParams(search);
    if (search.length > 4096 || params.get("v") !== "1") return null;
    var allowed = ["v", "from", "to", "fromName", "toName", "depart", "arrive", "trip", "line", "mode"];
    for (var key of params.keys()) if (!allowed.includes(key) || params.getAll(key).length !== 1) return null;
    for (var nameKey of ["fromName", "toName"]) if (params.has(nameKey) && (!params.get(nameKey).trim() || params.get(nameKey).length > 100 || /[\x00-\x1f\x7f]/.test(params.get(nameKey)))) return null;
    for (var idKey of ["trip", "line"]) if (params.has(idKey) && !isId(params.get(idKey))) return null;
    var from = params.get("from");
    var to = params.get("to");
    if (!isId(from) || !isId(to) || from === to) return null;
    var mode = params.get("mode");
    if (mode !== "train" && mode !== "bus") return null;
    var depart = Number(params.get("depart"));
    var arrive = Number(params.get("arrive"));
    if (
      !/^\d{10}$/.test(params.get("depart") || "") ||
      !/^\d{10}$/.test(params.get("arrive") || "") ||
      depart < 1577836800 || arrive > 4102444800 ||
      !Number.isSafeInteger(depart) ||
      !Number.isSafeInteger(arrive) ||
      arrive <= depart ||
      arrive - depart > 86400
    ) {
      return null;
    }
    var line = params.get("line") || undefined;
    var lineMeta = line ? LINES[line] : undefined;
    return {
      from: from,
      to: to,
      fromName: (params.get("fromName") || "").trim() || from,
      toName: (params.get("toName") || "").trim() || to,
      depart: depart,
      arrive: arrive,
      trip: params.get("trip") || undefined,
      line: line,
      mode: mode,
      lineName: (lineMeta && lineMeta.name) || (mode === "bus" ? "GO Bus" : "GO Train"),
      color: (lineMeta && lineMeta.color) || (mode === "bus" ? "#98002E" : "#236B43"),
    };
  }

  function formatTime(epoch) {
    return new Intl.DateTimeFormat("en-US", {
      timeZone: TZ,
      hour: "numeric",
      minute: "2-digit",
      hour12: true,
    }).format(epoch * 1000);
  }

  /** Matches app `GOStation.compactGlanceStationName` for tab titles and headers. */
  function compactHeadlineName(name) {
    var trimmed = String(name || "").trim();
    if (trimmed.indexOf("Brampton Innovation District") === 0) return "Brampton";
    if (trimmed.slice(-3) === " GO") trimmed = trimmed.slice(0, -3);
    return trimmed.replace(/ Station/g, "").trim();
  }

  function formatDay(epoch) {
    return new Intl.DateTimeFormat("en-CA", {
      timeZone: TZ,
      weekday: "short",
      month: "short",
      day: "numeric",
      year: "numeric",
    }).format(epoch * 1000);
  }

  function dateKey(epoch) {
    return new Intl.DateTimeFormat("en-CA", {
      timeZone: TZ,
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
    }).format(epoch * 1000);
  }

  function appURL(routeOnly) {
    var base = routeOnly
      ? "gotransitwatch://route"
      : "gotransitwatch://shared-trip";
    var url = new URL(base);
    var params = new URLSearchParams(window.location.search);
    params.forEach(function (value, key) {
      if (!routeOnly || key === "from" || key === "to") {
        url.searchParams.set(key, value);
      }
    });
    return url.href;
  }

  function el(tag, attrs, children) {
    var node = document.createElement(tag);
    if (attrs) {
      Object.keys(attrs).forEach(function (k) {
        if (k === "style") node.setAttribute("style", attrs[k]);
        else if (k === "class") node.className = attrs[k];
        else if (k === "text") node.textContent = attrs[k];
        else node.setAttribute(k, attrs[k]);
      });
    }
    (children || []).forEach(function (c) {
      if (c) node.appendChild(typeof c === "string" ? document.createTextNode(c) : c);
    });
    return node;
  }

  function setMeta(property, content) {
    var m = document.querySelector('meta[property="' + property + '"]');
    if (!m) {
      m = document.createElement("meta");
      m.setAttribute("property", property);
      document.head.appendChild(m);
    }
    m.setAttribute("content", content);
  }

  function renderInvalid(root) {
    root.innerHTML = "";
    root.appendChild(
      el("div", null, [
        el("h1", { class: "trip__title", style: "font-size: clamp(28px,5vw,44px);" }, ["This trip link isn't valid."]),
        el("p", { class: "muted", style: "margin-top:16px;" }, ["Ask the sender to share the trip again."]),
        el("p", { style: "margin-top:24px;" }, [
          el("a", { class: "btn btn--primary", href: "/" }, ["Go to GO transit watch"]),
        ]),
      ])
    );
  }

  function paintTrip(root, trip) {
    // Update metadata (human-facing; crawlers get Worker HTML before this).
    var titleFrom = compactHeadlineName(trip.fromName);
    var titleTo = compactHeadlineName(trip.toName);
    var title = titleFrom + " \u2192 " + titleTo + " \u00b7 GO transit watch";
    document.title = title;
    var description = trip.lineName + " \u00b7 " + formatDay(trip.depart) + " \u00b7 Departure " + formatTime(trip.depart);
    setMeta("og:title", title);
    setMeta("og:description", description);
    setMeta("og:url", window.location.href);

    var now = Date.now() / 1000;
    var past = now > trip.arrive;
    var overnight = dateKey(trip.depart) !== dateKey(trip.arrive);

    root.innerHTML = "";

    root.style.setProperty("--route-color", trip.color);
    var durationMinutes = Math.round((trip.arrive - trip.depart) / 60);
    var duration = durationMinutes >= 60 ? Math.floor(durationMinutes / 60) + " h" + (durationMinutes % 60 ? " " + durationMinutes % 60 + " min" : "") : durationMinutes + " min";
    var minutesUntil = Math.max(1, Math.ceil((trip.depart - now) / 60));
    var countdown = minutesUntil >= 1440 ? Math.floor(minutesUntil / 1440) + (minutesUntil >= 2880 ? " days" : " day") : minutesUntil >= 60 ? Math.floor(minutesUntil / 60) + " h " + minutesUntil % 60 + " min" : minutesUntil + " min";
    var serviceName = trip.mode === "bus" ? (trip.line ? "Route " + trip.line : "GO Bus") : trip.lineName;
    var header = el("header", { class: "detail-header" });
    if (trip.mode === "train") header.appendChild(el("div", { class: "detail-line", "aria-label": trip.lineName + " line" }, [el("i", { class: "detail-go", "aria-hidden": "true" }), el("span", { text: trip.line || "GO" })]));
    header.appendChild(el("div", { class: "detail-heading" }, [
      el("p", { class: "detail-meta" }, [(trip.trip ? "Trip " + trip.trip + " · " : "") + formatDay(trip.depart)]),
      el("h1", { class: "detail-title" }, [
        titleFrom,
        el("span", { class: "detail-to" }, [" to "]),
        titleTo,
      ]),
    ]));
    header.appendChild(el("a", { class: "detail-close", href: "/", "aria-label": "Go to GO transit watch homepage" }, ["×"]));
    root.appendChild(el("div", { class: "sheet-handle", "aria-hidden": "true" }));
    root.appendChild(header);

    function endpoint(name, epoch, label, note, platformSlot, stopCode) {
      var children = [
        el("p", { class: "endpoint-label" }, [label]),
        el("h2", { class: "endpoint-name" }, [placeLink(name, stopCode)]),
        el("time", { class: "endpoint-time", datetime: new Date(epoch * 1000).toISOString() }, [formatTime(epoch)]),
        el("p", { class: "endpoint-note" }, [note]),
      ];
      if (platformSlot) children.push(platformSlot);
      return el("div", { class: "detail-endpoint" }, children);
    }

    function platformChip(label, scheduled) {
      var chip = el("span", {
        class: "platform-chip" + (scheduled ? " platform-chip--scheduled" : ""),
        role: "status",
      });
      if (scheduled) {
        chip.appendChild(el("span", { class: "platform-chip__sparkle", "aria-hidden": "true", text: "✦" }));
      }
      chip.appendChild(document.createTextNode(label));
      return el("div", { class: "endpoint-platform" }, [chip]);
    }

    function applyLivePlatform(slot, data) {
      if (!slot || !data || !data.platformLabel) return;
      slot.innerHTML = "";
      slot.appendChild(platformChip(data.platformLabel, !!data.platformScheduled));
    }

    function fallbackSpineStops(trip) {
      return [
        {
          code: trip.from,
          name: compactHeadlineName(trip.fromName),
          epoch: trip.depart,
          isEndpoint: true,
          passed: false,
          notStopping: false,
        },
        {
          code: trip.to,
          name: compactHeadlineName(trip.toName),
          epoch: trip.arrive,
          isEndpoint: true,
          passed: false,
          notStopping: false,
        },
      ];
    }

    function renderShellStopSpine(container, stops, routeColor) {
      container.innerHTML = "";
      var color = routeColor || "#236B43";
      var spine = el("div", { class: "shell-stop-spine" });
      var railHeight = Math.max(14, (stops.length - 1) * 30 + 14);
      var rail = el("div", {
        class: "shell-stop-spine__rail",
        "aria-hidden": "true",
        style:
          "min-height:" +
          railHeight +
          "px;background-color:" +
          color +
          ";--route-color:" +
          color,
      });
      var list = el("div", { class: "shell-stop-spine__list", role: "list" });
      stops.forEach(function (stop) {
        var rowClass = "shell-stop-spine__row";
        if (stop.passed) rowClass += " shell-stop-spine__row--passed";
        if (stop.isEndpoint) rowClass += " shell-stop-spine__row--endpoint";
        if (stop.notStopping) rowClass += " shell-stop-spine__row--skip";
        var row = el("div", { class: rowClass, role: "listitem" });
        var dot = el("span", { class: "shell-stop-spine__dot", "aria-hidden": "true" });
        if (stop.passed && !stop.notStopping) {
          dot.style.setProperty("--dot-fill", color);
        }
        row.appendChild(dot);
        var body = el("div", { class: "shell-stop-spine__body" });
        var label = el("div", { class: "shell-stop-spine__label" });
        label.appendChild(placeLink(stop.name, stop.code));
        if (stop.notStopping) {
          label.appendChild(el("span", { class: "shell-stop-spine__skip", text: "Not stopping" }));
        }
        body.appendChild(label);
        body.appendChild(
          el("time", {
            class: "shell-stop-spine__time",
            datetime: new Date(stop.epoch * 1000).toISOString(),
          }, [formatTime(stop.epoch)])
        );
        row.appendChild(body);
        list.appendChild(row);
      });
      spine.appendChild(rail);
      spine.appendChild(list);
      spine.style.setProperty("--route-color", color);
      container.appendChild(spine);
    }

    function applyTripLive(trip, spineHost, platformSlot, data) {
      if (data && data.platformLabel) applyLivePlatform(platformSlot, data);
      var stops =
        data && data.stops && data.stops.length >= 2 ? data.stops : fallbackSpineStops(trip);
      spineHost.innerHTML = "";
      spineHost.setAttribute("aria-busy", "false");
      renderShellStopSpine(spineHost, stops, trip.color);
    }

    function fetchTripLive(trip, spineHost, platformSlot) {
      var url = "/trip/live.json" + window.location.search;
      fetch(url, { credentials: "same-origin" })
        .then(function (r) {
          if (!r.ok) return null;
          return r.json();
        })
        .then(function (data) {
          applyTripLive(trip, spineHost, platformSlot, data);
        })
        .catch(function () {
          applyTripLive(trip, spineHost, platformSlot, null);
        });
    }
    var departurePlatformSlot = el("div", { class: "endpoint-platform", "aria-live": "polite" });
    root.appendChild(el("section", { class: "journey-card", "aria-label": "Scheduled departure and arrival" }, [
      el("div", { class: "journey-service" }, [el("span", { class: "service-dot", "aria-hidden": "true" }), serviceName + (trip.mode === "bus" && !trip.line ? "" : " · " + (trip.mode === "bus" ? "GO Bus" : "GO Train"))]),
      endpoint(
        trip.fromName,
        trip.depart,
        "Departure",
        now < trip.depart ? "Scheduled · Departs in " + countdown : "Scheduled departure",
        departurePlatformSlot,
        trip.from
      ),
      el("div", { class: "journey-duration" }, [el("span", { "aria-hidden": "true" }, ["↓"]), duration + " journey", el("span", { class: "duration-zone" }, ["Toronto time"])]),
      endpoint(
        trip.toName,
        trip.arrive,
        "Arrival",
        overnight ? "Scheduled · " + formatDay(trip.arrive) : "Scheduled arrival",
        null,
        trip.to
      ),
    ]));

    var spineHost = el("div", {
      class: "shell-stop-spine-host",
      "aria-busy": "true",
      "aria-live": "polite",
    });
    spineHost.appendChild(el("p", { class: "muted spine-loading", text: "Loading stops…" }));
    root.appendChild(el("section", { class: "timeline-card", "aria-labelledby": "timeline-title" }, [
      el("h2", { id: "timeline-title" }, ["Your journey"]),
      spineHost,
      el("p", { class: "timeline-note" }, ["Stop times from GO Transit. Open the app for live tracking and alerts."]),
    ]));
    root.appendChild(el("section", { class: "shared-status", "aria-label": "Schedule information" }, [
      el("span", { class: "status-symbol", "aria-hidden": "true" }, ["i"]),
      el("div", null, [el("h2", null, [past ? "This trip’s arrival time has passed" : "Shared schedule"]), el("p", null, [past ? "These are the sender’s shared times. Find another departure in the app." : "Times came from the sender’s share link. Check live updates before boarding."])]),
    ]));
    root.appendChild(el("div", { class: "detail-actions" }, [
      el("a", { class: "detail-primary", href: appURL(past) }, [past ? "Find another departure" : "Open trip in the app", el("span", { "aria-hidden": "true" }, ["↗"])]),
    ]));
    fetchTripLive(trip, spineHost, departurePlatformSlot);
  }

  function render() {
    var root = document.getElementById("trip-root");
    if (!root) return;
    var trip = parseTrip(window.location.search);
    if (!trip) {
      document.title = "Shared trip · GO transit watch";
      renderInvalid(root);
      return;
    }
    stopLocationsReady.then(function () {
      paintTrip(root, trip);
    });
  }

  render();
})();
