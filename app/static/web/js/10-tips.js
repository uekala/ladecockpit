  // --- Tipps als Karten, jede mit einem Weg zu dem Bereich, um den es geht --------------------
  const tipTargets = { radar: "#radar-panel", sessions: "#sessions-panel", month: "#h-month", climate: "#h-climate", season: "#h-season", standby: "#h-standby", records: "#h-records", unplug: "#h-unplug", preheat: "#h-preheat", year: "#h-year", nearby: "#h-nearby" };
  function tipButton(i, d) {
    const a = i.action || {};
    if (a.go === "radar" && a.site && (d.site_radar || []).some((r) => r.site_name === a.site)) {
      const r = d.site_radar.find((x) => x.site_name === a.site);
      return `<button type="button" data-go="radar" data-site="${esc(a.site)}">${esc(T("goSite", { site: r.site }))} →</button>`;
    }
    const label = { radar: "goRadar", sessions: "goSessions", month: "goMonth", climate: "goClimate", season: "goSeason", standby: "goStandby", records: "goRecords", unplug: "goUnplug", preheat: "goPreheat", year: "goYear", nearby: "goNearby" }[a.go];
    if (!label || (a.go === "climate" && !d.climate) || (a.go === "season" && !d.seasons) || (a.go === "month" && !areaOn("costs"))) return "";
    return `<button type="button" data-go="${esc(a.go)}">${T(label)} →</button>`;
  }
  function tipsPanel(d) {
    const tips = (d.insights || []).filter((i) => i.kind !== "fuel");   // the fuel tip is the month panel itself
    if (!tips.length) return "";
    return `<section class="panel" aria-labelledby="h-tips">
      <div><span class="eyebrow">${T("tipsEyebrow")}</span><h2 id="h-tips">${T("tipsTitle")}</h2></div>
      <div class="tip-cards">${tips.map((i) => `<article class="tip-card ${esc(i.kind)}">
        <div class="tip-head" aria-hidden="true">${insightIcon[i.kind] || ico.bolt}</div>
        <p>${esc(i.text)}</p>
        ${tipButton(i, d)}
      </article>`).join("")}</div>
    </section>`;
  }
  function goTo(go, site) {
    if (go === "radar") state.radarSite = site || null;
    if (site !== undefined || go === "radar") render();
    const el = $(tipTargets[go]);
    const box = el && (el.closest("section") || el);
    if (!box) return;
    unfold(el);
    box.scrollIntoView({ behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth", block: "start" });
    box.classList.remove("hit-flash");
    void box.offsetWidth;
    box.classList.add("hit-flash");
  }

