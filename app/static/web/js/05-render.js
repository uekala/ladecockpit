  // --- Render ------------------------------------------------------------------------------------
  function render() {
    const d = state.data;
    document.documentElement.lang = lang();
    $("#tagline").textContent = T("tagline");
    renderChips(d);
    renderBanners(d);
    const costs = areaOn("costs");
    $("#content").innerHTML = `
      <div style="display:grid;gap:16px">
        ${stepsPanel(d) || setupPanel(d)}
        ${d.car || d.setup?.ha_configured ? `<section class="hero" aria-labelledby="${d.car ? "h-car" : "h-batt"}">
          ${d.car ? `<div class="car-panel" id="car-panel">${carPanelBody()}</div>` : ""}
          ${d.setup?.ha_configured ? batteryPanel(d) : ""}
        </section>` : ""}
        ${d.setup?.ha_configured ? `<div class="grid-2">${nextStopPanel(d)}${costs ? receiptPanel(d) : ""}</div>` : costs ? receiptPanel(d) : ""}
        ${checkPanel(d)}
        ${costs ? monthPanel(d) : ""}
        ${tipsPanel(d)}
        ${costs ? `${radarPanel(d)}
        <div class="grid-2">${sitesPanel(d)}${historyPanel(d)}</div>
        ${multipassPanel(d)}` : ""}
        ${(d.setup?.ha_configured && (d.battery_health || d.climate)) || d.seasons ? `<div class="grid-2">${d.setup?.ha_configured ? healthPanel(d) + climatePanel(d) : ""}${seasonPanel(d)}</div>` : ""}
        ${d.unplug?.profile || d.preheat ? `<div class="grid-2">${unplugPanel(d)}${preheatPanel(d)}</div>` : ""}
        ${yearPanel(d)}
        ${d.standby || d.records ? `<div class="grid-2">${standbyPanel(d)}${recordsPanel(d)}</div>` : ""}
        ${d.driving || d.yoy ? `<div class="grid-2">${drivingPanel(d)}${yoyPanel(d)}</div>` : ""}
        ${sessionsPanel(d)}
        ${exportsPanel(d)}
        <div class="grid-2">${costs && d.setup?.ha_configured && d.reconcile ? reconcilePanel(d) : ""}${opsPanel(d)}</div>
      </div>`;
    $("#footer").innerHTML = `<span>${T("footerSrc")}</span>
      <div class="look-pick" role="group" aria-label="${T("lookLabel")}"><span>${T("lookLabel")}</span><span class="seg">
        <button type="button" data-look="classic" aria-pressed="${!dynamic()}">${T("lookClassic")}</button>
        <button type="button" data-look="dynamic" aria-pressed="${dynamic()}">${T("lookDynamic")}</button>
      </span></div>
      ${areasButton()}
      <span>${esc(T("stand", { d: fmtDate(d.generated_at, { day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" }) }))}</span>`;
    bindTooltips();
    bindActions();
    bindCar();
    dynAfterRender();
    labelScrollers();
    applyFolds();
    renderJump();
    loadCurves();
  }

  // Sprungleiste: Die Seite ist auf dem Handy über zehn Bildschirme lang. Die Leiste nennt die Bereiche, die es
  // gerade gibt, springt hin und zeigt beim Scrollen, wo man ist.
  const JUMPS = [["jumpCar", ["h-car", "h-batt"]], ["jumpMonth", ["h-month"]], ["jumpTips", ["h-tips"]], ["jumpPrices", ["h-radar"]],
    ["jumpSites", ["h-sites"]], ["jumpCosts", ["h-hist"]], ["jumpBattery", ["h-health", "h-unplug", "h-preheat", "h-standby", "h-climate"]],
    ["jumpDriving", ["h-year", "h-driving", "h-records", "h-season"]], ["jumpSessions", ["h-list"]], ["jumpSystem", ["h-rec", "h-ops"]]];
  let jumpKey = "", jumpQueued = false;
  function renderJump() {
    const nav = $("#jump");
    const items = JUMPS.map(([key, ids]) => [key, ids.find((id) => document.getElementById(id))]).filter(([, id]) => id);
    const key = lang() + items.map(([, id]) => id).join();
    nav.hidden = items.length < 4;
    if (key !== jumpKey) {
      jumpKey = key;
      nav.setAttribute("aria-label", T("jumpLabel"));
      nav.innerHTML = items.map(([k, id]) => `<a href="#${id}" data-jump="${id}">${esc(T(k))}</a>`).join("");
    }
    markJump();
  }
  function markJump() {
    jumpQueued = false;
    const nav = $("#jump");
    if (!nav || nav.hidden) return;
    const links = [...nav.querySelectorAll("a")];
    let current = links[0];
    links.forEach((a) => {
      const el = document.getElementById(a.dataset.jump);
      if (el && (el.closest("section") || el).getBoundingClientRect().top < 120) current = a;
    });
    links.forEach((a) => {
      if (a !== current) a.removeAttribute("aria-current");
      else if (!a.hasAttribute("aria-current")) {
        a.setAttribute("aria-current", "true");
        nav.scrollLeft = a.offsetLeft - (nav.clientWidth - a.offsetWidth) / 2;
      }
    });
  }
  window.addEventListener("scroll", () => { if (!jumpQueued) { jumpQueued = true; requestAnimationFrame(markJump); } }, { passive: true });
  document.addEventListener("click", (event) => {
    const link = event.target.closest?.("#jump a");
    if (!link) return;
    event.preventDefault();
    const el = document.getElementById(link.dataset.jump);
    if (!el) return;
    unfold(el);
    const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
    (el.closest("section") || el).scrollIntoView({ behavior: calm ? "auto" : "smooth", block: "start" });
    el.tabIndex = -1;
    el.focus({ preventScroll: true });
  });

  // Waagrecht scrollende Tabellen per Tastatur erreichbar machen (Pfeiltasten scrollen, sobald fokussiert).
  function labelScrollers() {
    document.querySelectorAll("#content .scroll").forEach((el) => {
      const section = el.closest("section");
      const head = section?.querySelector("h2");
      const all = section ? [...section.querySelectorAll(".scroll")] : [el];
      const word = lang() === "de" ? "Tabelle" : "table";
      el.tabIndex = 0;
      el.setAttribute("role", "region");
      // Eigener Name, damit er sich vom Abschnitt (gleiche Überschrift) und von Nachbartabellen unterscheidet.
      if (head) el.setAttribute("aria-label", `${head.textContent.trim()} – ${word}${all.length > 1 ? ` ${all.indexOf(el) + 1}` : ""}`);
    });
  }

  const offline = () => state.preview || state.data?.mode === "demo";

  // Wo ein Preis gegenüber deinem durchschnittlichen Listenpreis liegt: A (viel günstiger) … D (etwa Durchschnitt) … G
  // (viel teurer). Das dynamische Design färbt Preise damit; das klassische Design ignoriert es.
  const avgPrice = (d) => d.totals?.list_price ?? d.totals?.avg_price;
  function tone(price, avg) {
    if (price == null || !avg) return "";
    const r = price / avg;
    const i = [0.8, 0.88, 0.96, 1.04, 1.12, 1.2].findIndex((x) => r < x);
    return "ABCDEFG"[i < 0 ? 6 : i];
  }

