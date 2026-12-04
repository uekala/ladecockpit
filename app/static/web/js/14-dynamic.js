  // --- Dynamisches Design ---------------------------------------------------------------------------
  // Läuft nach jedem Rendern, nur im dynamischen Design: Akkuzustand und Tageszeit gehen an <html> für
  // das Licht der Seite; beim Öffnen zählen Ziffern hoch, Kacheln steigen auf und Balken wachsen (nicht
  // beim Aktualisieren jede Minute); ein geänderter Akkustand zählt zu seinem neuen Wert; der Zeiger
  // beleuchtet die Kachel darunter; Radarzeilen, Monatssäulen und die Liste der Ladungen reagieren auf Tippen.
  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
  const dyn = { intro: true, soc: null, allSessions: false, month: null, openSlots: new Set(), introTimer: 0 };
  const SESSIONS_FOLDED = 6;
  const SLOT_HOURS = { night: [0, 6], morning: [6, 11], midday: [11, 16], afternoon: [16, 20], evening: [20, 24] };
  const COUNT_SEL = ".ring .big, .ring-range, .month-total .big, .kpi b, .fact b, .radar-val, .col .v, .readout b";

  function hourIn(tz) {
    try { return Number(new Intl.DateTimeFormat("en-GB", { timeZone: tz, hour: "2-digit", hourCycle: "h23" }).format(new Date())); }
    catch { return new Date().getHours(); }
  }
  const isNowSlot = (id, tz) => { const h = hourIn(tz), r = SLOT_HOURS[id]; return !!r && h >= r[0] && h < r[1]; };
  const daypart = (h) => (h >= 5 && h < 9 ? "dawn" : h >= 9 && h < 17 ? "day" : h >= 17 && h < 21 ? "dusk" : "night");
  function battState(s) {
    if (s.charging) return "charging";
    if (s.soc == null) return "ok";
    const floor = s.floor ?? 10;
    return s.soc <= floor ? "critical" : s.soc <= floor + 8 ? "low" : s.soc >= (s.target ?? 80) ? "full" : "ok";
  }
  function readoutHtml(m) {
    const total = (m.cost || 0) + (m.home_cost || 0);
    const bits = [m.label, num((m.kwh || 0) + (m.home_kwh || 0), 1) + " kWh"];
    if (m.sessions) bits.push(sessionsText(m.sessions));
    if (m.distance) bits.push(num(m.distance, 0) + " " + unit());
    if (m.avg_price) bits.push(ppk(m.avg_price));
    return `<b>${money(total)}</b><span>${esc(bits.join(" · "))}</span>`;
  }

  // Zählt die erste Zahl in einem Element ab `from` hoch, im Zahlenformat der Seite.
  function countUp(el, from) {
    const walk = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    let node;
    while ((node = walk.nextNode()) && !/\d/.test(node.nodeValue));
    if (!node) return;
    const parts = new Intl.NumberFormat(locale()).formatToParts(12345.6);
    const group = parts.find((x) => x.type === "group")?.value || ",";
    const dec = parts.find((x) => x.type === "decimal")?.value || ".";
    const rx = new RegExp("\\d[\\d" + group.replace(/[\\\]^-]/g, "\\$&") + dec.replace(/[\\\]^-]/g, "\\$&") + "]*\\d|\\d");
    const text = node.nodeValue, m = rx.exec(text);
    if (!m) return;
    const raw = m[0];
    const decimals = raw.includes(dec) ? raw.length - raw.lastIndexOf(dec) - 1 : 0;
    const value = Number(raw.split(group).join("").replace(dec, "."));
    if (!Number.isFinite(value) || value === from) return;
    const fmt = new Intl.NumberFormat(locale(), { minimumFractionDigits: decimals, maximumFractionDigits: decimals, useGrouping: raw.includes(group) });
    const start = performance.now(), dur = 1100;
    const step = (t) => {
      if (!node.isConnected) return;
      const k = Math.min(1, Math.max(0, (t - start) / dur)), e = 1 - Math.pow(1 - k, 3);
      node.nodeValue = k < 1 ? text.slice(0, m.index) + fmt.format(from + (value - from) * e) + text.slice(m.index + raw.length) : text;
      if (k < 1) requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
  }

  function dynAfterRender() {
    const root = document.documentElement;
    if (!dynamic()) { delete root.dataset.batt; delete root.dataset.daypart; return; }
    const d = state.data, s = d.status || {};
    root.dataset.batt = battState(s);
    root.dataset.daypart = daypart(hourIn(d.tz));
    document.querySelectorAll("#content .hero, #content .panel").forEach((el, i) => el.style.setProperty("--i", i));
    const motion = !reduceMotion.matches;
    if (dyn.intro && motion) {
      const c = $("#content");
      c.classList.add("dyn-intro");
      clearTimeout(dyn.introTimer);
      dyn.introTimer = setTimeout(() => c.classList.remove("dyn-intro"), 2600);
      document.querySelectorAll(COUNT_SEL).forEach((el) => countUp(el, 0));
    } else if (motion && dyn.soc != null && s.soc != null && s.soc !== dyn.soc) {
      const el = $(".ring .big");
      if (el) countUp(el, dyn.soc);
    }
    dyn.intro = false;
    dyn.soc = s.soc ?? null;
  }

  function selectMonth(key) {
    const m = (state.data.monthly || []).find((x) => x.key === key);
    const out = $("#readout");
    if (!m || !out) return;
    dyn.month = key;
    out.innerHTML = readoutHtml(m);
    document.querySelectorAll(".col[data-month]").forEach((c) => c.classList.toggle("sel", c.dataset.month === key));
    if (!reduceMotion.matches) countUp(out.querySelector("b"), 0);
  }

  document.addEventListener("pointermove", (e) => {
    if (!dynamic() || e.pointerType !== "mouse") return;
    const p = e.target.closest?.(".panel");
    if (!p) return;
    const r = p.getBoundingClientRect();
    p.style.setProperty("--mx", e.clientX - r.left + "px");
    p.style.setProperty("--my", e.clientY - r.top + "px");
  }, { passive: true });
  document.addEventListener("pointerover", (e) => {
    if (!dynamic() || e.pointerType !== "mouse") return;
    const col = e.target.closest?.(".col[data-month]");
    if (col && col.dataset.month !== dyn.month) selectMonth(col.dataset.month);
  });
  function dynActivate(e) {
    if (!dynamic()) return;
    const row = e.target.closest(".radar-row[data-slot]");
    if (row) {
      const open = row.classList.toggle("open");
      row.setAttribute("aria-expanded", open);
      dyn.openSlots[open ? "add" : "delete"](row.dataset.slot);
      return;
    }
    const col = e.target.closest(".col[data-month]");
    if (col) { selectMonth(col.dataset.month); return; }
    const more = e.target.closest("#more-sessions");
    if (more) {
      dyn.allSessions = !dyn.allSessions;
      $("#sessions-panel").classList.toggle("show-all", dyn.allSessions);
      more.setAttribute("aria-expanded", dyn.allSessions);
      more.textContent = dyn.allSessions ? T("showFewer") : T("showAll", { n: (state.data.sessions || []).length });
    }
  }
  document.addEventListener("click", dynActivate);
  document.addEventListener("keydown", (e) => {
    if ((e.key === "Enter" || e.key === " ") && e.target.closest?.(".radar-row[data-slot], .col[data-month]")) {
      e.preventDefault();
      dynActivate(e);
    }
  });

