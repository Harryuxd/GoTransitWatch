// gotrainwatch.ca/trip — shared trip recipient page.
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

  var yearEl = document.getElementById("year");
  if (yearEl) yearEl.textContent = String(new Date().getFullYear());

  function isId(value) {
    return !!value && /^[A-Za-z0-9_-]{1,32}$/.test(value);
  }

  function parseTrip(search) {
    var params = new URLSearchParams(search);
    if (params.get("v") !== "1") return null;
    var from = params.get("from");
    var to = params.get("to");
    if (!isId(from) || !isId(to) || from === to) return null;
    var mode = params.get("mode");
    if (mode !== "train" && mode !== "bus") return null;
    var depart = Number(params.get("depart"));
    var arrive = Number(params.get("arrive"));
    if (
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
      color: (lineMeta && lineMeta.color) || "#236B43",
    };
  }

  function formatTime(epoch) {
    return new Intl.DateTimeFormat("en-CA", {
      timeZone: TZ,
      hour: "numeric",
      minute: "2-digit",
      hour12: true,
    }).format(epoch * 1000);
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

  function render() {
    var root = document.getElementById("trip-root");
    if (!root) return;
    var trip = parseTrip(window.location.search);
    if (!trip) {
      document.title = "Shared trip · GO transit watch";
      renderInvalid(root);
      return;
    }

    // Update metadata (human-facing; crawlers get Worker HTML before this).
    var title = trip.fromName + " \u2192 " + trip.toName + " \u00b7 GO transit watch";
    document.title = title;
    var description = trip.lineName + " \u00b7 " + formatDay(trip.depart) + " \u00b7 Departure " + formatTime(trip.depart);
    setMeta("og:title", title);
    setMeta("og:description", description);
    setMeta("og:url", window.location.href);

    var now = Date.now() / 1000;
    var past = now > trip.arrive;
    var overnight = dateKey(trip.depart) !== dateKey(trip.arrive);

    root.innerHTML = "";

    // Line row
    root.appendChild(
      el("div", { class: "trip__line" }, [
        el("span", { class: "trip__swatch", style: "background:" + trip.color + ";" }),
        el("span", { class: "trip__linelabel" }, [
          trip.lineName + (trip.trip ? " \u00b7 " + (trip.mode === "bus" ? "Bus" : "Train") + " " + trip.trip : ""),
        ]),
      ])
    );

    root.appendChild(el("p", { class: "trip__date" }, [formatDay(trip.depart)]));

    root.appendChild(
      el("h1", { class: "trip__title" }, [
        el("span", null, [trip.fromName]),
        el("span", { class: "trip__arrow", "aria-hidden": "true" }, ["\u2193"]),
        el("span", null, [trip.toName]),
      ])
    );

    // Times
    var arrivalChildren = [
      el("span", { class: "label" }, ["Arrival"]),
      el("strong", null, [formatTime(trip.arrive)]),
    ];
    if (overnight) {
      arrivalChildren.push(el("span", { class: "muted", style: "font-size:13px;" }, [formatDay(trip.arrive)]));
    }
    root.appendChild(
      el("div", { class: "trip__times" }, [
        el("div", null, [
          el("span", { class: "label" }, ["Departure"]),
          el("strong", null, [formatTime(trip.depart)]),
        ]),
        el("span", { class: "mid", "aria-hidden": "true" }, ["\u2192"]),
        el("div", null, arrivalChildren),
      ])
    );

    root.appendChild(
      el("p", { class: "trip__note" }, ["Times in Toronto \u00b7 Trip details shared by the sender"])
    );

    // Status
    root.appendChild(
      el("section", { class: "trip__status" }, [
        el("h2", null, [past ? "This trip's arrival time has passed" : "Shared schedule"]),
        el("p", { class: "muted", style: "margin:0;" }, [
          past
            ? "These are the shared trip times. Find another departure to plan your next trip."
            : "Times came from the sender's share link. Open the app for live platform and delay updates before you travel.",
        ]),
      ])
    );

    // Actions
    root.appendChild(
      el("div", { class: "trip__actions" }, [
        el("a", { class: "btn btn--primary", href: appURL(past) }, [
          past ? "Find another departure in the app \u2197" : "Open trip in GO transit watch \u2197",
        ]),
        el("a", { class: "btn btn--ghost", href: "https://www.gotransit.com/en/plan-your-trip" }, [
          "Plan with GO Transit \u2197",
        ]),
      ])
    );

    root.appendChild(
      el("p", { class: "trip__privacy" }, ["This shares a train or bus service, never someone's location."])
    );
  }

  render();
})();
