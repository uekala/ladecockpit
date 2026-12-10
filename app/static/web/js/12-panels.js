  // --- Alle Exporte und die Sicherung an einem Ort ---------------------------------------------
  function exportsPanel(d) {
    if (offline() || !(d.sessions || []).length) return "";
    const months = (d.monthly || []).filter((m) => m.sessions).reverse();
    const monthName = (key) => fmtDate(key + "-15T12:00:00Z", { month: "long", year: "numeric" });
    const live = d.mode === "live" && !state.preview;
    const logbook = d.totals?.distance != null;          // Fahrtenbuch nur mit Kilometerstand
    return `<section class="panel" aria-labelledby="h-ex">
      <div><span class="eyebrow">${T("exEyebrow")}</span><h2 id="h-ex">${T("exTitle")}</h2></div>
      <div class="ex-grid">
        <div><h3>${T("exAll")}</h3><div class="exports">
          <a href="api/export.csv" data-download target="_blank" rel="noopener">${T("csvAll")}</a>
          ${live ? `<a href="api/backup.zip" data-download target="_blank" rel="noopener">${T("backupDownload")}</a>
          <button class="link-btn" id="btn-restore" type="button">${T("backupRestore")}</button>
          <input type="file" id="restore-file" accept=".zip,application/zip" hidden>` : ""}
        </div>${live ? `<p class="sub" style="margin:6px 0 0">${T("backupHint")}</p>` : ""}</div>
        ${live ? `<div><h3>${T("exOther")}</h3><div class="exports"><button class="link-btn" id="btn-import" type="button">${T("importInvoice")}</button><input type="file" id="import-file" accept=".pdf,application/pdf" hidden></div><p class="sub" style="margin:6px 0 0">${T("importHint")}</p></div>` : ""}
        ${(d.years || []).length ? `<div><h3>${T("exYears")}</h3><div class="exports">${d.years.map((y) => `<a href="api/year/${y}.pdf" data-view="api/year/${y}" target="_blank" rel="noopener">${esc(T("exYear", { year: y }))}</a>${logbook ? `<a href="api/logbook/${y}.csv" data-download target="_blank" rel="noopener">${esc(T("exLogbook", { period: y }))}</a>` : ""}`).join("")}</div>${logbook ? `<p class="sub" style="margin:6px 0 0">${T("logbookHint")}</p>` : ""}</div>` : ""}
        ${months.length ? `<div><h3>${T("exMonths")}</h3><div class="ex-months">${months.map((m) => `<div><span>${esc(monthName(m.key))}</span><span class="links">
          <a href="api/report/${m.key}.pdf" data-view="api/report/${m.key}" target="_blank" rel="noopener">${T("exReport")}</a>
          <a href="api/invoices/${m.key}.zip" data-download target="_blank" rel="noopener">${T("exInvoices")}</a>${logbook && m.distance ? `
          <a href="api/logbook/${m.key}.csv" data-download target="_blank" rel="noopener">${T("exLogbookShort")}</a>` : ""}</span></div>`).join("")}</div></div>` : ""}
      </div>
    </section>`;
  }

  function bandLabel(b) {
    if (b.from == null) return T("bandBelow", { hi: num(b.to, 0) });
    if (b.to == null) return T("bandAbove", { lo: num(b.from, 0) });
    return T("bandRange", { lo: num(b.from, 0), hi: num(b.to, 0) });
  }

  function sparkline(values) {
    if (values.length < 2) return "";
    const w = 260, h = 46, lo = Math.min(...values), hi = Math.max(...values), span = hi - lo || 1;
    const pts = values.map((v, i) => `${(i / (values.length - 1)) * w},${h - 4 - ((v - lo) / span) * (h - 8)}`).join(" ");
    const area = dynamic() ? `<defs><linearGradient id="spark-grad" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="var(--accent)" stop-opacity=".35"/><stop offset="1" stop-color="var(--accent)" stop-opacity="0"/></linearGradient></defs><polygon class="spark-area" points="0,${h} ${pts} ${w},${h}"/>` : "";
    return `<svg viewBox="0 0 ${w} ${h}" width="100%" height="${h}" preserveAspectRatio="none" aria-hidden="true" style="margin-top:10px">${area}<polyline class="spark-line" points="${pts}" fill="none" stroke="var(--accent)" stroke-width="2" vector-effect="non-scaling-stroke"/></svg>`;
  }

  // Einheitliche, responsive SVG-Diagramme für die Fahrzeugstatistiken.
  function statBars(items, aria) {
    const valid = items.filter((x) => Number.isFinite(x.value) && x.value >= 0);
    if (!valid.length) return "";
    const max = Math.max(...valid.map((x) => x.value), 0.001);
    return `<div class="stat-bars" role="img" aria-label="${esc(aria)}" style="display:grid;gap:12px;margin:12px 0 4px">
      ${valid.map((x) => `<div style="display:grid;grid-template-columns:minmax(76px,1fr) minmax(70px,2fr) auto;gap:10px;align-items:center">
        <span class="sub" style="margin:0">${esc(x.label)}</span>
        <span style="height:10px;border-radius:8px;background:var(--sunk);overflow:hidden"><i style="display:block;height:100%;width:${Math.max(0, x.value / max * 100).toFixed(1)}%;border-radius:8px;background:var(--accent)"></i></span>
        <b style="font:600 .85rem var(--f-num);white-space:nowrap">${esc(x.display)}</b>
      </div>`).join("")}
    </div>`;
  }

  function healthChart(weeks) {
    const values = weeks.map((w) => Number(w.value)).filter(Number.isFinite);
    if (values.length < 2) return `<p class="sub">${esc(T("healthSub", { n: weeks.length }))}</p>`;
    const width = 320, height = 132, left = 8, right = 8, top = 12, bottom = 22;
    const min = Math.min(...values), max = Math.max(...values), span = max - min || 1;
    const points = weeks.map((w, i) => {
      const x = left + i / (weeks.length - 1) * (width - left - right);
      const y = top + (max - Number(w.value)) / span * (height - top - bottom);
      return [x, y];
    });
    const poly = points.map((p) => p.join(",")).join(" ");
    const dots = points.map(([x, y]) => `<circle cx="${x}" cy="${y}" r="2.8" fill="var(--accent)"/>`).join("");
    return `<svg viewBox="0 0 ${width} ${height}" role="img" aria-label="${esc(T("healthTitle"))}" style="display:block;width:100%;height:auto;max-height:180px;margin:12px 0">
      <line x1="${left}" y1="${top}" x2="${width-right}" y2="${top}" stroke="var(--line)" stroke-dasharray="3 4"/>
      <line x1="${left}" y1="${height-bottom}" x2="${width-right}" y2="${height-bottom}" stroke="var(--line)"/>
      <polyline points="${poly}" fill="none" stroke="var(--accent)" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>${dots}
      <text x="${left}" y="${height-4}" fill="var(--mute)" font-size="10">${esc(fmtDate(weeks[0].week + "T12:00:00Z", { month: "2-digit", year: "2-digit" }))}</text>
      <text x="${width-right}" y="${height-4}" text-anchor="end" fill="var(--mute)" font-size="10">${esc(fmtDate(weeks[weeks.length-1].week + "T12:00:00Z", { month: "2-digit", year: "2-digit" }))}</text>
    </svg>`;
  }

  function healthPanel(d) {
    const h = d.battery_health;
    if (!h) return "";
    let delta = T("healthWait");
    if (h.change_pct != null) {
      delta = T("healthSince", { d: fmtDate(h.since + "T12:00:00Z", { day: "2-digit", month: "2-digit", year: "numeric" }), sign: h.change_pct > 0 ? "+" : h.change_pct < 0 ? "−" : "±", p: num(Math.abs(h.change_pct), 1) });
    }
    const line = (lbl, val) => `<div class="line"><span class="lbl">${lbl}</span><span class="dots"></span><span class="val">${val}</span></div>`;
    return `<section class="panel" aria-labelledby="h-health">
      <div><span class="eyebrow">${T("health")}</span><h2 id="h-health">${T("healthTitle")}</h2></div>
      <div class="month-total"><div class="big">${num(h.range_at_100, 0)} ${unit()}</div><span class="delta">${esc(delta)}</span></div>
      ${(() => {
        const all = (h.weeks || []).filter((w) => w.week && Number.isFinite(Number(w.value))).slice().sort((a, b) => a.week.localeCompare(b.week));
        const latest = all.length ? new Date(all[all.length - 1].week + "T12:00:00Z") : null;
        const days = state.statRange === "all" ? null : Number(state.statRange);
        const filtered = days && latest ? all.filter((w) => new Date(w.week + "T12:00:00Z") >= new Date(latest.getTime() - (days - 1) * 86400000)) : all;
        const choices = [["30", "30 T"], ["90", "90 T"], ["365", "12 M"], ["all", lang() === "de" ? "Gesamt" : "All"]];
        return `<div class="pick" role="group" aria-label="${esc(T("healthTitle"))}">${choices.map(([v, label]) => `<button type="button" data-stat-range="${v}" aria-pressed="${state.statRange === v}">${label}</button>`).join("")}</div>${healthChart(filtered)}<p class="sub">${filtered.length} Messpunkte · ${esc(T("healthSub", { n: h.samples }))}</p>`;
      })()}
      ${h.dc_share != null ? `<div class="compare">${line(esc(T("dcShare")), num(h.dc_share, 0) + " %")}</div>` : ""}
    </section>`;
  }

  // Mehrverbrauch ohne Grund: die letzten Wochen gegen das, was die Temperatur erwarten ließ (drift.py)
  function driftBox(d) {
    const x = d.drift;
    if (!x) return "";
    const kwh = x.kwh_actual != null;
    const val = (v, k) => kwh ? num(k, 1) + " kWh" : num(v, 1) + " %";
    const line = T("driftLine", { d: x.days, a: val(x.actual, x.kwh_actual), e: val(x.expected, x.kwh_expected), unit: unit(),
      p: (x.more_pct > 0 ? "+" : "") + num(x.more_pct, 0), t: num(x.temp, 0) });
    const tip = x.flag ? (d.insights || []).find((i) => i.kind === "drift") : null;
    return `<h3>${T("driftTitle")}</h3><p>${esc(line)}</p>${tip ? `<div class="tip">${ico.bolt}<span>${esc(tip.text)}</span></div>` : ""}
      <p class="sub">${esc(T("driftSub", { n: x.base_days }))}</p>`;
  }

  function climatePanel(d) {
    const c = d.climate;
    if (!c) return "";
    const tip = (d.insights || []).find((i) => i.kind === "climate");
    return `<section class="panel" aria-labelledby="h-climate">
      <div><span class="eyebrow">${T("climate")}</span><h2 id="h-climate">${T("climateTitle")}</h2></div>
      ${statBars((c.bands || []).filter((b) => b.kwh_per_100 != null).map((b) => ({ label: bandLabel(b), value: Number(b.kwh_per_100), display: num(b.kwh_per_100, 1) + " kWh" })), T("climateTitle"))}
      <div class="scroll"><table>
        <thead><tr><th>${T("thTemp")}</th><th class="n">${T("thDays")}</th><th class="n">${unit()}</th><th class="n">${T("thPct", { unit: unit() })}</th><th class="n">${T("thKwh100", { unit: unit() })}</th></tr></thead>
        <tbody>${c.bands.map((b) => `<tr><td>${esc(bandLabel(b))}</td><td class="n">${b.days}</td><td class="n">${num(b.distance, 0)}</td><td class="n">${num(b.pct_per_100, 1)}</td><td class="n">${b.kwh_per_100 == null ? "–" : num(b.kwh_per_100, 1)}</td></tr>`).join("")}</tbody>
      </table></div>
      ${tip ? `<div class="tip">${ico.bolt}<span>${esc(tip.text)}</span></div>` : ""}
      ${driftBox(d)}
      <p class="sub">${T("climateSub")}</p>
    </section>`;
  }

  // Rechtzeitig abstecken: Minuten für 10 % je Bereich des Akkus, der Knick und der Rückblick (unplug.py)
  function unplugPanel(d) {
    const u = d.unplug;
    if (!u || !u.profile) return "";
    const p = u.profile, r = u.review;
    const bars = statBars(p.bins.map((b) => ({ label: `${b.from}–${b.to} %`,
      value: b.min_per_pct * 10, display: num(b.min_per_pct * 10, 1) + " min" })), T("unplugBarsAria"));
    const knee = p.knee != null ? T("unplugKnee", { k: p.knee, f: num(p.fast * 10, 1) }) : T("unplugNoKnee", { k: p.bins[p.bins.length - 1].to });
    const review = r && r.over ? T("unplugReview", { o: r.over, n: r.sessions, k: r.knee, m: r.over_min, p: r.over_pct, f: r.fast_min })
      : r ? T("unplugReviewNone", { n: r.sessions, k: r.knee }) : "";
    return `<section class="panel" aria-labelledby="h-unplug">
      <div><span class="eyebrow">${T("unplug")}</span><h2 id="h-unplug">${T("unplugTitle")}</h2></div>
      <p>${esc(knee)}</p>
      <h3>${T("unplugPer10")}</h3>
      ${bars}
      ${review ? `<div class="tip">${ico.plug}<span>${esc(review)}</span></div>` : ""}
      <p class="sub">${esc(T("unplugSub", { n: p.sessions }))}</p>
    </section>`;
  }

  // Hat sich das Vorheizen gelohnt? Schnellladungen bei Kälte mit und ohne vorgeheizten Akku (preheat.py)
  function preheatPanel(d) {
    const h = d.preheat;
    if (!h) return "";
    const col = (g) => g ? `<td class="n">${num(g.sessions, 0)}</td><td class="n">${g.min_per_10 != null ? num(g.min_per_10, 1) + " min" : "–"}</td><td class="n">${g.avg_kw != null ? num(g.avg_kw, 0) + " kW" : "–"}</td><td class="n">${g.temp != null ? num(g.temp, 0) + " °C" : "–"}</td>`
      : `<td class="n" colspan="4">${T("preheatNone")}</td>`;
    const verdict = h.saved_min == null ? T("preheatWait")
      : h.saved_min >= 2 ? T("preheatSaved", { m: h.saved_min }) : T("preheatNoGain");
    const cost = h.heat_kwh != null ? T("preheatCost", { k: num(h.heat_kwh, 1), c: h.heat_cost != null ? money(h.heat_cost) : "–" }) : "";
    return `<section class="panel" aria-labelledby="h-preheat">
      <div><span class="eyebrow">${T("preheat")}</span><h2 id="h-preheat">${T("preheatTitle")}</h2></div>
      <div class="scroll"><table>
        <thead><tr><th></th><th class="n">${T("preheatN")}</th><th class="n">${T("preheatPace")}</th><th class="n">${T("preheatKw")}</th><th class="n">${T("preheatTemp")}</th></tr></thead>
        <tbody><tr><td>${T("preheatWith")}</td>${col(h.with)}</tr><tr><td>${T("preheatWithout")}</td>${col(h.without)}</tr></tbody>
      </table></div>
      <div class="tip">${ico.bolt}<span>${esc(verdict + (cost ? " " + cost : ""))}</span></div>
      <p class="sub">${esc(h.cold ? T("preheatSubCold", { c: num(h.cold_c, 0) }) : T("preheatSub"))}</p>
    </section>`;
  }

  function standbyPanel(d) {
    const s = d.standby;
    if (!s) return "";
    const tip = (d.insights || []).find((i) => i.kind === "standby");
    const line = (lbl, val) => `<div class="line"><span class="lbl">${lbl}</span><span class="dots"></span><span class="val">${val}</span></div>`;
    const period = (p) => p ? `${esc(dShort(p.end))} · ${esc(T("standbyPeriod", { h: num(p.hours, 0), p: num(p.pct, 1) }))}` : "–";
    return `<section class="panel" aria-labelledby="h-standby">
      <div><span class="eyebrow">${T("standby")}</span><h2 id="h-standby">${T("standbyTitle")}</h2></div>
      <div class="month-total"><div class="big">${num(s.pct_day, 1)} %</div><span class="delta">${T("standbyPerDay")}</span></div>
      <div class="compare">
        ${s.kwh_day != null ? line(T("standbyKwhDay"), num(s.kwh_day, 2) + " kWh") : ""}
        ${s.cost_month != null ? line(T("standbyCostMonth"), money(s.cost_month)) : ""}
        ${line(T("standbyWorst"), period(s.worst))}
        ${line(T("standbyLast"), period(s.last))}
      </div>
      ${drainBlock(s.drain)}
      ${sentryLine(d)}
      ${tip ? `<div class="tip">${ico.bolt}<span>${esc(tip.text)}</span></div>` : ""}
      <p class="sub">${esc(T("standbySub", { days: s.days, n: s.periods, h: num(s.hours, 0), corr: T(s.corrected ? "standbyCorr" : "standbyNoCorr", { unit: unit() }) }))}</p>
    </section>`;
  }

  function drainBlock(dr) {
    if (!dr) return "";
    const miss = (dr.missing || []).filter((k) => k !== "precondition" || !(dr.missing || []).includes("climate"));
    const src = dr.sources || {};
    const missText = miss.length ? `<p class="sub">${esc(T("drainMissing", { list: miss.map((k) => T("drainState_" + k) + (src[k] ? ` (${src[k].entity})` : "")).join(", ") }))}</p>` : "";
    if (dr.source === "none") return `<h3>${T("drainTitle")}</h3><p class="sub">${esc(T(Object.keys(src).length ? "drainTooLittle" : "drainNone", { need: 3, n: 0 }))}</p>${missText}`;
    if (dr.source === "too_little") return `<h3>${T("drainTitle")}</h3><p class="sub">${esc(T("drainTooLittle", { need: dr.need, n: dr.periods }))}</p>${missText}`;
    const parts = (dr.parts || []).filter((x) => x.share >= 0.01);
    const max = Math.max(...parts.map((x) => x.share), 0.01);
    const rows = parts.map((x) => {
      const val = x.kwh_day != null ? T("drainKwh", { kwh: num(x.kwh_day, 2) }) : T("drainPct", { p: num(x.pct_day, 1) });
      return `<div class="drain-row" style="margin:.45rem 0">
        <div style="display:flex;justify-content:space-between;gap:.5rem;flex-wrap:wrap"><span>${esc(T("drain_" + x.key))}</span><span style="font-family:var(--f-num);margin-left:auto">${num(x.share * 100, 0)} % · ${esc(val)}</span></div>
        <div role="presentation" style="height:8px;border-radius:4px;background:var(--sunk);overflow:hidden"><div style="height:100%;width:${(x.share / max * 100).toFixed(1)}%;background:${x.key === "sleep" ? "var(--mute)" : x.key === "unknown" ? "var(--line)" : "var(--accent)"}"></div></div>
        <div class="sub" style="margin:.15rem 0 0;font-size:.85em">${esc(T("drainHours", { h: num(x.hours_day, 1) }))}${x.measured_kw != null ? " · " + esc(T("drainMeasured", { kw: num(x.measured_kw, 1) })) : ""}${x.cost_month != null ? " · " + esc(T("drainCost", { c: money(x.cost_month) })) : ""}</div>
      </div>`;
    }).join("");
    const recent = (dr.recent || []).map((p) => `<tr><td>${esc(dShort(p.end))}</td><td class="n">${num(p.hours, 0)} h</td><td class="n">−${num(p.pct, 1)} %</td><td class="n">${num(p.awake, 1)} h</td><td class="n">${num(p.sentry, 1)} h</td><td class="n">${num(p.climate + p.heater, 1)} h</td><td class="n">${p.wakes}×</td></tr>`).join("");
    return `<h3>${T("drainTitle")}</h3>
      <div class="drain">${rows}</div>
      <p class="sub">${esc(T("drainWakes", { n: num(dr.wakes_day, 1) }))}</p>
      ${recent ? `<details><summary>${T("drainRecent")}</summary><div class="scroll"><table>
        <thead><tr><th>${T("thParked")}</th><th class="n">h</th><th class="n">${T("thLoss")}</th><th class="n">${T("thAwake")}</th><th class="n">${T("thSentry")}</th><th class="n">${T("thClimate")}</th><th class="n">${T("thWakes")}</th></tr></thead>
        <tbody>${recent}</tbody></table></div></details>` : ""}
      <p class="sub">${esc(T(dr.source === "learned" ? "drainLearned" : "drainEstimate", { n: dr.source === "learned" ? dr.periods : 10 }))}</p>
      ${missText}`;
  }

  function yoyPanel(d) {
    const y = d.yoy;
    if (!y) return "";
    const chg = (v, lowerIsBetter) => {
      if (v == null) return "–";
      const color = v === 0 ? "" : (v < 0) === lowerIsBetter ? "color:var(--good)" : "color:var(--bad)";
      return `<span style="${color}">${v > 0 ? "+" : v < 0 ? "−" : "±"}${num(Math.abs(v), 0)} %</span>`;
    };
    const rows = [["cost", "yoyCost", money, true], ["kwh", "yoyKwh", (v) => num(v, 0) + " kWh", null],
      ["sessions", "yoySessions", (v) => num(v, 0), null], ["avg_price", "yoyPrice", ppk, true],
      ["distance", "yoyDist", (v) => num(v, 0) + " " + unit(), null], ["kwh_per_100", "yoyKwh100", (v) => num(v, 1), true],
      ["per_100", "yoyCost100", money, true]];
    const table = (key, title) => {
      const p = y[key];
      if (!p) return "";
      const body = rows.filter(([f]) => p.now[f] != null || p.before[f] != null).map(([f, lbl, fmt, low]) =>
        `<tr><td>${esc(T(lbl, { unit: unit() }))}</td><td class="n">${p.before[f] == null ? "–" : fmt(p.before[f])}</td><td class="n">${p.now[f] == null ? "–" : fmt(p.now[f])}</td><td class="n">${low == null ? (p.change[f] == null ? "–" : `${p.change[f] > 0 ? "+" : p.change[f] < 0 ? "−" : "±"}${num(Math.abs(p.change[f]), 0)} %`) : chg(p.change[f], low)}</td></tr>`).join("");
      return `<h3>${T(title)}</h3><div class="scroll"><table>
        <thead><tr><th>${T("thMetric")}</th><th class="n">${p.prev_year}</th><th class="n">${p.year}</th><th class="n">${T("thChange")}</th></tr></thead>
        <tbody>${body}</tbody></table></div>`;
    };
    return `<section class="panel" aria-labelledby="h-yoy">
      <div><span class="eyebrow">${T("yoy")}</span><h2 id="h-yoy">${T("yoyTitle")}</h2></div>
      ${table("month", "yoyMonth")}${table("year", "yoyYear")}
      <p class="sub">${T("yoySub")}</p>
    </section>`;
  }

  function recordsPanel(d) {
    const r = d.records;
    if (!r) return "";
    const isNew = (id) => (r.new || []).includes(id) ? ` <span class="chip info">${T("recNew")}</span>` : "";
    const monthName = (k) => fmtDate(k + "-15T12:00:00Z", { month: "long", year: "numeric" });
    const day = (iso) => fmtDate(iso, { day: "2-digit", month: "2-digit", year: "numeric" });
    const place = (x) => x.site ? ` · ${esc(x.site)}` : "";
    const items = [
      ["cheapest", "recCheapest", (x) => ppk(x.value), (x) => day(x.date) + place(x)],
      ["fastest", "recFastest", (x) => "Ø " + num(x.value, 0) + " kW", (x) => day(x.date) + place(x)],
      ["biggest", "recBiggest", (x) => num(x.value, 1) + " kWh", (x) => day(x.date) + place(x)],
      ["priciest", "recPriciest", (x) => ppk(x.value), (x) => day(x.date) + place(x)],
      ["longest_day", "recLongestDay", (x) => num(x.value, 0) + " " + unit(), (x) => day(x.date + "T12:00:00Z")],
      ["most_km_month", "recMostKm", (x) => num(x.value, 0) + " " + unit(), (x) => monthName(x.month)],
      ["efficient_month", "recEfficient", (x) => num(x.value, 1) + " kWh / 100 " + unit(), (x) => monthName(x.month)],
      ["cheapest_month", "recCheapestMonth", (x) => money(x.value) + " / 100 " + unit(), (x) => monthName(x.month)],
    ].filter(([id]) => r[id]);
    if (!items.length) return "";
    const tip = (d.insights || []).find((i) => i.kind === "record");
    return `<section class="panel" aria-labelledby="h-records">
      <div><span class="eyebrow">${T("records")}</span><h2 id="h-records">${T("recordsTitle")}</h2></div>
      <div class="scroll"><table><tbody>${items.map(([id, lbl, val, when]) =>
        `<tr><td>${esc(T(lbl, { unit: unit() }))}${isNew(id)}<div class="sub">${when(r[id])}</div></td><td class="n">${val(r[id])}</td></tr>`).join("")}</tbody></table></div>
      ${tip ? `<div class="tip">${ico.bolt}<span>${esc(tip.text)}</span></div>` : ""}
      <p class="sub">${T("recordsSub", { unit: unit() })}</p>
    </section>`;
  }

  // Dein Tesla-Jahr: Rückblick auf das Kalenderjahr (yearreview.py)
  function yearPanel(d) {
    const y = d.year_review;
    if (!y) return "";
    const day = (iso) => fmtDate(iso + "T12:00:00Z", { day: "2-digit", month: "2-digit" });
    const monthName = (k) => fmtDate(k + "-15T12:00:00Z", { month: "long" });
    const wd = new Intl.DateTimeFormat(locale(), { weekday: "long" }).format(new Date(Date.UTC(2024, 0, 1 + y.weekday, 12)));
    const big = [
      [y.distance == null ? "–" : num(y.distance, 0) + " " + unit(), T("yrDistance")],
      [num(y.sessions, 0), T("yrSessions")],
      [money(y.cost), T("yrCost")],
      [y.saved == null ? "–" : money(y.saved), T("yrSaved")],
    ];
    const rows = [
      y.favorite && [T("yrFavorite"), esc(y.favorite.site), T("yrTimes", { n: y.favorite.sessions })],
      y.litres && [T("yrLitres"), num(y.litres, 0) + " l", ""],
      y.per_100 != null && [T("yrPer100", { unit: unit() }), money(y.per_100),
        y.per_100_change == null ? "" : T("yrChange", { pct: (y.per_100_change > 0 ? "+" : "") + num(y.per_100_change, 0) })],
      y.longest_day && [T("yrLongest"), num(y.longest_day.km, 0) + " " + unit(), day(y.longest_day.date)],
      y.top_month && [T("yrTopMonth"), esc(monthName(y.top_month.key)), num(y.top_month.km, 0) + " " + unit()],
      y.fastest && [T("yrFastest"), num(y.fastest.kw, 0) + " kW", esc(y.fastest.site || "") + " · " + day(y.fastest.date)],
      y.cheapest && [T("yrCheapest"), ppk(y.cheapest.price), esc(y.cheapest.site || "") + " · " + day(y.cheapest.date)],
      [T("yrSites"), num(y.sites, 0), ""],
      [T("yrWeekday"), esc(wd), T("yrNight", { pct: num(y.night_pct, 0) })],
    ].filter(Boolean);
    return `<section class="panel year-panel" aria-labelledby="h-year">
      <div><span class="eyebrow">${T(y.complete ? "yrEyebrowDone" : "yrEyebrow")}</span><h2 id="h-year">${T("yrTitle", { year: y.year })}</h2></div>
      <div class="facts">${big.map(([v, l]) => `<div class="fact"><b>${v}</b><span>${l}</span></div>`).join("")}</div>
      <div class="scroll"><table><tbody>${rows.map(([l, v, s]) =>
        `<tr><td>${l}${s ? `<div class="sub">${s}</div>` : ""}</td><td class="n">${v}</td></tr>`).join("")}</tbody></table></div>
      <p class="sub">${T("yrSub")}</p>
    </section>`;
  }

  function drivingPanel(d) {
    const g = d.driving;
    if (!g) return "";
    const line = (lbl, val) => `<div class="line"><span class="lbl">${lbl}</span><span class="dots"></span><span class="val">${val}</span></div>`;
    const bar = (share) => `<div class="meter" style="min-width:60px"><i style="width:${Math.round((share || 0) * 100)}%"></i></div>`;
    const wd = (i) => new Intl.DateTimeFormat(locale(), { weekday: "short" }).format(new Date(Date.UTC(2024, 0, 1 + i, 12)));
    const maxDay = Math.max(...g.by_weekday.map((w) => w.share || 0), 0.0001);
    const maxSlot = Math.max(...g.by_slot.map((w) => w.share || 0), 0.0001);
    const slotName = Object.fromEntries((d.slots || []).map((s) => [s.id, `${s.label} (${s.range})`]));
    const lenName = { short: "drShort", city: "drCity", regional: "drRegional", long: "drLong" };
    return `<section class="panel" aria-labelledby="h-driving">
      <div><span class="eyebrow">${T("driving")}</span><h2 id="h-driving">${T("drivingTitle")}</h2></div>
      <div class="compare">
        ${line(T("drPerDay"), num(g.per_day, 0) + " " + unit())}
        ${line(T("drDrivingDays"), num(g.driving_days_share * 100, 0) + " %")}
        ${line(T("drTrips"), num(g.trips_per_week, 1))}
        ${g.trip_median != null ? line(T("drTripMedian"), num(g.trip_median, 0) + " " + unit()) : ""}
        ${g.longest_trip ? line(T("drLongest"), `${num(g.longest_trip.km, 0)} ${unit()} · ${esc(fmtDate(g.longest_trip.date, { day: "2-digit", month: "2-digit" }))}`) : ""}
      </div>
      <h3>${T("drByDay")}</h3>
      ${statBars((g.by_weekday || []).map((w) => ({ label: wd(w.day), value: Number(w.km || 0), display: num(w.km, 0) + " " + unit() })), T("drByDay"))}
      <div class="scroll"><table>
        <thead><tr><th></th><th class="n">${T("thAvgDay")}</th><th>${T("thShare")}</th></tr></thead>
        <tbody>${g.by_weekday.map((w) => `<tr><td>${esc(wd(w.day))}</td><td class="n">${w.km == null ? "–" : num(w.km, 0) + " " + unit()}</td><td>${bar((w.share || 0) / maxDay)}</td></tr>`).join("")}</tbody>
      </table></div>
      <h3>${T("drBySlot")}</h3>
      <div class="scroll"><table>
        <tbody>${g.by_slot.map((s) => `<tr><td>${esc(slotName[s.id] || s.id)}</td><td class="n">${num(s.share * 100, 0)} %</td><td>${bar(s.share / maxSlot)}</td></tr>`).join("")}</tbody>
      </table></div>
      <h3>${T("drByLength")}</h3>
      ${statBars((g.buckets || []).map((b) => ({ label: T(lenName[b.id], { unit: unit() }), value: Number(b.km || 0), display: num(b.km, 0) + " " + unit() })), T("drByLength"))}
      <div class="scroll"><table>
        <thead><tr><th></th><th class="n">${T("thTrips")}</th><th class="n">${unit()}</th><th class="n">${T("thShare")}</th></tr></thead>
        <tbody>${g.buckets.map((b) => `<tr><td>${esc(T(lenName[b.id], { unit: unit() }))}</td><td class="n">${b.trips}</td><td class="n">${num(b.km, 0)}</td><td class="n">${b.share_km == null ? "–" : num(b.share_km * 100, 0) + " %"}</td></tr>`).join("")}</tbody>
      </table></div>
      <p class="sub">${T("drivingSub", { days: g.days })}</p>
    </section>`;
  }

  function seasonPanel(d) {
    const c = d.seasons;
    if (!c) return "";
    const tip = (d.insights || []).find((i) => i.kind === "season");
    const name = { winter: T("seasonWinter"), summer: T("seasonSummer") };
    const dash = (v, f) => (v == null ? "–" : f(v));
    const row = (s) => `<tr><td>${esc(name[s.id])}${s.id === c.current ? ` <span class="chip info">${T("seasonNow")}</span>` : ""}</td>
      <td class="n">${num(s.distance, 0)}</td>
      ${s.kwh_per_100 == null ? `<td colspan="2" class="sub" style="text-align:right">${T("seasonWait")}</td>` : `<td class="n">${num(s.kwh_per_100, 1)}</td><td class="n">${dash(s.per_100, money)}</td>`}</tr>`;
    const qName = { winter: T("quarterWinter"), spring: T("quarterSpring"), summer: T("quarterSummer"), autumn: T("quarterAutumn") };
    const qRow = (s) => `<tr><td>${esc(qName[s.id])}${s.id === c.current_quarter ? ` <span class="chip info">${T("seasonNow")}</span>` : ""}</td>
      <td class="n">${num(s.distance, 0)}</td>
      ${s.kwh_per_100 == null ? `<td colspan="2" class="sub" style="text-align:right">${T("seasonWait")}</td>` : `<td class="n">${num(s.kwh_per_100, 1)}</td><td class="n">${dash(s.per_100, money)}</td>`}</tr>`;
    const quarters = (c.quarters || []).length ? `<h3>${T("quarterTitle")}</h3>
      <div class="scroll"><table>
        <thead><tr><th>${T("thQuarter")}</th><th class="n">${unit()}</th><th class="n">${T("thKwh100", { unit: unit() })}</th><th class="n">${T("thCost100")}</th></tr></thead>
        <tbody>${c.quarters.map(qRow).join("")}</tbody>
      </table></div>
      <p class="sub">${T("quarterSub")}</p>` : "";
    let delta = "";
    if (c.kwh_diff_pct != null && c.cost_diff_pct != null) {
      delta = T(c.kwh_diff_pct >= 0 ? "seasonMore" : "seasonLess", { kwh: num(Math.abs(c.kwh_diff_pct), 0), cost: num(Math.abs(c.cost_diff_pct), 0), unit: unit() });
    }
    return `<section class="panel" aria-labelledby="h-season">
      <div><span class="eyebrow">${T("season")}</span><h2 id="h-season">${T("seasonTitle")}</h2></div>
      ${statBars((c.seasons || []).filter((s) => s.kwh_per_100 != null).map((s) => ({ label: name[s.id], value: Number(s.kwh_per_100), display: num(s.kwh_per_100, 1) + " kWh" })), T("seasonTitle"))}
      <div class="scroll"><table>
        <thead><tr><th>${T("thSeason")}</th><th class="n">${unit()}</th><th class="n">${T("thKwh100", { unit: unit() })}</th><th class="n">${T("thCost100")}</th></tr></thead>
        <tbody>${c.seasons.map(row).join("")}</tbody>
      </table></div>
      ${tip ? `<div class="tip">${ico.bolt}<span>${esc(tip.text)}</span></div>` : delta ? `<p class="sub">${esc(delta)}</p>` : ""}
      <p class="sub">${T("seasonSub", { unit: unit() })}</p>
      ${quarters}
    </section>`;
  }

  // Den Betreiber einer Station von Hand zuordnen: für Fremdstationen, nur im Live-Betrieb.
  const opButton = (d, s) => (d.mode === "live" && !state.preview && s.site_name && (isMp(s) || s.operator_assigned)
    ? `<span class="when-sub"><button class="link-btn" type="button" data-op-site="${esc(s.site_name)}" data-op-now="${esc(s.operator_assigned ? s.operator : "")}" data-op-n="${s.sessions}">${T(s.operator_assigned ? "opChange" : (s.operator ? "opCorrect" : "opAssign"))}</button></span>` : "");

  async function openOperatorDialog(btn) {
    let dlg = document.getElementById("op-dialog");
    if (!dlg) {
      dlg = document.createElement("dialog");
      dlg.id = "op-dialog";
      dlg.className = "op-dialog";
      document.body.appendChild(dlg);
    }
    const site = btn.dataset.opSite, now = btn.dataset.opNow, n = Number(btn.dataset.opN) || 0;
    let known = [];
    try { known = (await (await fetch("api/operators", { cache: "no-store" })).json()).known || []; } catch (err) { /* the list is a convenience */ }
    dlg.innerHTML = `<form method="dialog">
      <h3>${T("opTitle")}</h3>
      <p class="sub">${esc(T("opHint", { site, n: sessionsText(n) }))}</p>
      <input id="op-name" list="op-known" maxlength="60" autocomplete="off" placeholder="${esc(T("opPlaceholder"))}" value="${esc(now)}">
      <datalist id="op-known">${known.map((k) => `<option value="${esc(k)}"></option>`).join("")}</datalist>
      <div class="op-actions">
        ${now ? `<button class="link-btn" value="remove">${T("opRemove")}</button>` : ""}
        <span style="flex:1"></span>
        <button class="btn" value="cancel">${T("opCancel")}</button>
        <button class="btn primary" value="save">${T("opSave")}</button>
      </div></form>`;
    dlg.onclose = async () => {
      const action = dlg.returnValue;
      const name = action === "remove" ? "" : dlg.querySelector("#op-name").value.trim();
      if (action !== "save" && action !== "remove") return;
      if (action === "save" && !name) return;
      try {
        const r = await fetch("api/operator", { method: "PUT", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ site, operator: name }) });
        if (!r.ok) throw new Error("HTTP " + r.status);
        toast(name ? T("opSaved", { name }) : T("opRemoved"));
        await load();
        render();
      } catch (err) {
        toast(T("opFailed", { e: err.message }), true);
      }
    };
    dlg.returnValue = "";
    dlg.showModal();
    dlg.querySelector("#op-name").focus();
  }

  function sitesPanel(d) {
    const sites = d.sites || [];
    if (!sites.length) return `<section class="panel"><span class="eyebrow">${T("sites")}</span><p class="sub">${T("noSessions")}</p></section>`;
    const maxP = Math.max(...sites.map((s) => s.avg_price || 0)) || 1;
    return `<section class="panel" aria-labelledby="h-sites">
      <div><span class="eyebrow">${T("sites")}</span><h2 id="h-sites">${T("sitesTitle")}</h2></div>
      <div class="scroll"><table>
        <thead><tr><th>${siteHead(d)}</th><th class="n">${T("thSessions")}</th><th class="n">${T("thKwh")}</th><th class="n">${T("thAvg")}</th><th class="n">Ø ${T("thKw")}</th></tr></thead>
        <tbody>${sites.map((s) => `<tr>
          <td class="site">${esc(siteName(s))}${mpChip(s)}${whereSub(s)}${opButton(d, s)}</td>
          <td class="n">${s.sessions}</td>
          <td class="n">${num(s.kwh, 1)}</td>
          <td class="n"><span class="minibar" aria-hidden="true"><i data-tone="${tone(s.avg_price, avgPrice(d))}" style="width:${((s.avg_price || 0) / maxP) * 100}%"></i></span>${s.avg_price == null ? "–" : money(s.avg_price)}${s.price_now != null ? `<div class="sub" tabindex="0" data-tip="${esc(T("priceNowTip"))}">${esc(T("priceNow", { p: money(s.price_now), d: fmtDate(s.price_since, { day: "2-digit", month: "2-digit" }) }))}</div>` : ""}</td>
          <td class="n">${s.avg_kw == null ? "–" : num(s.avg_kw, 0)}</td>
        </tr>`).join("")}</tbody>
      </table></div>
    </section>`;
  }

  function multipassPanel(d) {
    const mp = d.multipass;
    const list = mp?.stations || [];
    if (!list.length) return "";
    const day = (iso) => fmtDate(iso, { day: "2-digit", month: "2-digit", year: "numeric" });
    const ops = (mp.operators || []).map((o) => `<span class="chip info" tabindex="0" data-tip="${esc(T("mpOpTip", { name: o.name, stations: stationsText(o.stations), sessions: sessionsText(o.sessions), d: day(o.last) }))}">${esc(o.name)} · ${esc(stationsText(o.stations))}</span>`);
    return `<section class="panel" aria-labelledby="h-mp">
      <div><span class="eyebrow">${T("mpChip")}</span><h2 id="h-mp">${T("mpTitle")}</h2>
        <p class="sub">${esc(T("mpSub"))} · ${esc(sessionsText(mp.sessions))}${mp.avg_price ? " · Ø " + ppk(mp.avg_price) : ""}</p></div>
      ${ops.length ? `<div class="op-chips">${ops.join("")}</div>` : ""}
      <ul class="mp-list">${list.map((s) => `<li>
        <div class="who"><b>${esc(s.operator || s.site)}</b><span>${esc([s.address || (s.operator ? s.site : ""), sessionsText(s.sessions)].filter(Boolean).join(" · "))}</span></div>
        <div class="mp-val">${s.avg_price == null ? "–" : ppk(s.avg_price)}<small>${esc(T("mpLast"))} ${day(s.last)}</small></div>
        <a class="map-link" href="${esc(s.map_url)}" target="_blank" rel="noopener noreferrer" title="${esc(T("mpMapTitle", { site: s.address || s.site }))}">${ico.pin}<span>${T("mpMap")}</span><span class="sr-only"> – ${esc(s.address || s.site)}</span></a>
      </li>`).join("")}</ul>
      <p class="sub">${T("mpNote")}</p>
    </section>`;
  }

  function projectionLine(d) {
    const p = d.projection;
    if (!p) return "";
    let s = T("projection", { cost: money(p.cost, 0), dist: num(p.distance, 0), unit: unit() });
    if (p.savings != null) s += T("projectionFuel", { fuel: money(p.fuel_cost, 0), saved: money(p.savings, 0) });
    s += T("projectionBasis", { n: p.basis_days });
    return `<p class="sub" style="margin-top:6px">${esc(s)}</p>`;
  }

  function historyPanel(d) {
    const months = d.monthly || [];
    // Was die Balken zeigen: Kosten (Standard), Energie oder Kosten pro 100 km neben dem Verbrenner.
    const has100 = months.some((m) => m.per_100 != null);
    const hasFuel = months.some((m) => m.fuel_per_100 != null);
    const mode = state.histMode === "per100" && !has100 ? "cost" : state.histMode;
    const mc = (m) => mode === "kwh" ? (m.kwh || 0) + (m.home_kwh || 0)
      : mode === "per100" ? Math.max(m.per_100 || 0, m.fuel_per_100 || 0) : (m.cost || 0) + (m.home_cost || 0);
    const max = Math.max(mode === "kwh" ? 1 : 0.01, ...months.map(mc));
    const curKey = d.month?.key;
    const info = (m) => mode === "per100"
      ? T("histInfo100", { m: m.label, t: m.per_100 == null ? "–" : money(m.per_100), f: m.fuel_per_100 == null ? "–" : money(m.fuel_per_100), unit: unit() })
      : `${m.label}: ${money(m.cost)} · ${num(m.kwh, 1)} kWh · ${sessionsText(m.sessions)}${m.avg_price ? " · " + ppk(m.avg_price) : ""}${m.kwh_per_100 ? " · " + num(m.kwh_per_100, 1) + " kWh/100 " + unit() : ""}`;
    const sel = dynamic() ? months.find((m) => m.key === dyn.month) || months.find((m) => m.key === curKey) || months[months.length - 1] : null;
    const val = (m) => mode === "kwh" ? (mc(m) ? num(mc(m), 0) + " kWh" : "") : mode === "per100" ? (m.per_100 != null ? money(m.per_100) : "") : (mc(m) ? money(mc(m), 0) : "");
    const h = (v) => `${(v / max) * 100 * 0.82}%`;
    const bars = (m) => mode === "per100"
      ? `<div class="bars2"><div class="bar" style="height:${h(m.per_100 || 0)}"></div>${hasFuel ? `<div class="bar fuel" style="height:${h(m.fuel_per_100 || 0)}"></div>` : ""}</div>`
      : `<div class="bar" style="height:${h(mc(m))}"></div>`;
    const modes = [["cost", T("histCost")], ["kwh", T("histKwh")], ...(has100 ? [["per100", T("histPer100", { unit: unit() })]] : [])];
    return `<section class="panel" aria-labelledby="h-hist">
      <div><span class="eyebrow">${T("history")}</span><h2 id="h-hist">${T("historyTitle")}</h2>${projectionLine(d)}</div>
      <div class="pick" role="group" aria-label="${T("histShow")}">${modes.map(([k, l]) => `<button type="button" data-hist="${k}" aria-pressed="${mode === k}">${esc(l)}</button>`).join("")}</div>
      ${sel && mode === "cost" ? `<div class="readout" id="readout" aria-live="polite">${readoutHtml(sel)}</div>` : ""}
      ${mode === "per100" ? `<div class="hist-legend"><span><i></i>${T("histTesla")}</span>${hasFuel ? `<span><i class="fuel"></i>${T("histFuel")}</span>` : ""}</div>` : ""}
      <div class="cols" role="img" aria-label="${esc(T("perMonthAria") + ": " + months.map(info).join("; "))}">
        ${months.map((m) => `<div class="col ${m.key === curKey ? "cur" : ""} ${sel && mode === "cost" && sel.key === m.key ? "sel" : ""}" tabindex="0" data-month="${esc(m.key)}" ${sel && mode === "cost" ? "" : `data-tip="${esc(info(m))}"`}>
          <span class="v">${val(m)}</span>
          ${bars(m)}
        </div>`).join("")}
      </div>
      <div class="col-labels">${months.map((m) => `<span>${esc(m.label)}${m.key === curKey ? " " + T("current") : ""}</span>`).join("")}</div>
    </section>`;
  }

  // Gefahrene Strecke seit der ersten Ladung und was 100 km gekostet haben; „ab …“, wenn Kilometerstände erst später beginnen.
  function totalDistance(t) {
    if (!t.distance) return "";
    const since = t.distance_since ? " " + T("distFrom", { d: fmtDate(t.distance_since, { day: "2-digit", month: "2-digit", year: "numeric" }) }) : "";
    return ` · ${num(t.distance, 0)} ${unit()}${since}${t.per_100 != null ? " · " + money(t.per_100) + "/100 " + unit() : ""}`;
  }

  function sessionsPanel(d) {
    const list = d.sessions || [];
    const t = d.totals || {};
    const fold = dynamic() && list.length > SESSIONS_FOLDED + 1;
    return `<section class="panel ${fold && dyn.allSessions ? "show-all" : ""}" aria-labelledby="h-list" id="sessions-panel">
      <div style="display:flex;justify-content:space-between;gap:12px;flex-wrap:wrap;align-items:baseline">
        <div><span class="eyebrow">${T("allSessions")}</span><h2 id="h-list">${esc(sessionsText(t.sessions || 0))} · ${money(t.cost || 0)}</h2></div>
        <span class="sub">${t.since ? esc(T("sinceDate", { d: fmtDate(t.since, { day: "2-digit", month: "2-digit", year: "numeric" }) })) : ""}${t.avg_price ? " · " + ppk(t.avg_price) : ""}${totalDistance(t)}</span>
      </div>
      ${list.length ? `<div class="scroll"><table>
        <thead><tr><th>${T("thDate")}</th><th>${siteHead(d)}</th><th class="n">kWh</th><th class="n">/kWh</th><th class="n">${T("thKw")}</th><th class="n">${T("thAmount")}</th>${d.setup?.ha_configured ? `<th>${T("thHa")}</th>` : ""}<th>${T("thInvoice")}</th></tr></thead>
        <tbody>${list.map((s, i) => `<tr${fold && i >= SESSIONS_FOLDED ? ' class="more"' : ""}>
          <td>${esc(dShort(s.start))}<span class="when-sub">${esc(tShort(s.start))}${s.duration_min != null ? " · " + s.duration_min + " min" : ""}</span></td>
          <td class="site">${esc(siteName(s))}${mpChip(s)}${whereSub(s)}${s.idle ? `<span class="when-sub" style="color:var(--warn)">${esc(T("plusIdle", { p: money(s.idle) }))}</span>` : ""}${s.credit ? `<span class="when-sub" style="color:var(--good)">${esc(T("plusCredit", { p: money(s.credit) }))}</span>` : ""}</td>
          <td class="n">${s.kwh == null ? `<span class="muted">${T("open")}</span>` : num(s.kwh, 1)}</td>
          <td class="n" data-tone="${tone(s.price, avgPrice(d))}">${s.price == null ? "–" : money(s.price)}</td>
          <td class="n">${s.avg_kw == null ? "–" : s.slow ? `<span class="kw-slow">${num(s.avg_kw, 0)}</span><span class="when-sub kw-slow">${esc(T("slowSub", { typical: num(s.typical_kw, 0) }))}</span>` : num(s.avg_kw, 0)}</td>
          <td class="n">${money(s.cost)}</td>
          ${d.setup?.ha_configured ? `<td>${pushChipShort(s.push_state)}</td>` : ""}
          <td>${s.has_invoice ? (!offline() ? `<a href="api/invoice/${encodeURIComponent(s.id)}" data-view="api/invoice/${encodeURIComponent(s.id)}" data-title="${esc(s.site + " · " + dShort(s.start))}" target="_blank" rel="noopener">PDF</a>` : `<span class="muted" title="${T("notInPreview")}">PDF</span>`) : '<span class="muted">–</span>'}</td>
        </tr>`).join("")}</tbody>
      </table></div>` : `<p class="sub">${T("noneYet")}</p>`}
      ${fold ? `<button class="btn more-btn" id="more-sessions" type="button" aria-expanded="${dyn.allSessions}">${dyn.allSessions ? T("showFewer") : esc(T("showAll", { n: list.length }))}</button>` : ""}
    </section>`;
  }

  function reconcilePanel(d) {
    const r = d.reconcile || {};
    const line = (lbl, val) => `<div class="line"><span class="lbl">${lbl}</span><span class="dots"></span><span class="val">${val}</span></div>`;
    let verdict = "";
    if (r.diff != null) {
      const abs = Math.abs(r.diff);
      verdict = abs < 0.5 ? `<span class="chip good">${T("matches")}</span>`
        : `<span class="chip warn">${esc(T(r.diff > 0 ? "haAbove" : "haBelow", { p: money(abs) }))}</span>`;
    }
    return `<section class="panel" aria-labelledby="h-rec">
      <div><span class="eyebrow">${T("reconcile")}</span><h2 id="h-rec">${T("reconcileTitle")}</h2></div>
      <div class="compare">
        ${line(T("haCost"), money(r.ha_cost))}
        ${line(esc(T("perNInvoices", { n: r.inv_sessions || 0 })), money(r.inv_cost))}
        ${line(T("haKwh"), r.ha_kwh == null ? "–" : num(r.ha_kwh, 1) + " kWh")}
        ${line(T("billedKwh"), r.inv_kwh == null ? "–" : num(r.inv_kwh, 1) + " kWh")}
      </div>
      <div>${verdict}</div>
      <p class="sub">${T("reconcileText")}</p>
    </section>`;
  }

  function opsPanel(d) {
    const a = d.api || {};
    const st = d.setup || {};
    const s = d.sync || {};
    const mb = d.mailbox || {};
    const usedPct = a.budget ? Math.min(100, (a.calls / a.budget) * 100) : 0;
    const connected = st.tesla_connected && !st.tesla_auth_error;
    const ents = (st.entities || []).join(", ");
    const haChip = st.ha_ok ? `<span class="chip good">${T("connected")}</span>`
      : st.ha_configured ? `<span class="chip bad">${T("unreachable")}</span>` : `<span class="chip warn">${T("notSetUp")}</span>`;
    return `<section class="panel" aria-labelledby="h-ops">
      <div><span class="eyebrow">${T("ops")}</span><h2 id="h-ops">${T("opsTitle")}</h2></div>
      <div class="status-list">
        <div><span>${T("tesla")}</span>${connected ? `<span class="chip good">${T("connected")}</span>` : `<span class="chip bad">${T("notConnected")}</span>`}</div>
        <div><span>${st.ha_configured ? T("ha") : T("haOptional")}</span>${st.ha_configured ? haChip : `<span class="chip plain">${T("optional")}</span>`}</div>
        ${ents ? `<div><span>${T("entities")}</span><span class="mono">${esc(ents)}</span></div>` : ""}
        <div><span>${T("lastSync")}</span><span>${esc(relTime(s.last))}</span></div>
        <div><span>${T("nextSync")}</span><span>${s.next ? esc(relTime(s.next)) : "–"}</span></div>
        ${mb.configured ? `<div><span>${T("mailbox")}</span>${mb.error ? `<span class="chip bad" tabindex="0" data-tip="${esc(T("mailboxFailed", { e: mb.error }))}">${T("unreachable")}</span>` : `<span>${esc(mb.last_check ? T("mailboxChecked", { when: relTime(mb.last_check), n: mb.imported || 0 }) : "–")}</span>`}</div>` : ""}
        ${mb.configured ? `<div><span>${T("mailbox")}</span><span>${esc(mb.last_check ? T("mailboxChecked", { when: relTime(mb.last_check), n: mb.imported || 0 }) : "–")}</span></div>` : ""}
      </div>
      <div style="display:grid;gap:6px">
        <div style="display:flex;justify-content:space-between;gap:8px;font-size:.88rem"><span>${T("requests")}</span><span>${a.calls ?? 0} / ${a.budget ?? "–"}</span></div>
        <div class="meter" role="img" aria-label="${a.calls ?? 0} / ${a.budget}"><i style="width:${usedPct}%"></i></div>
        <span class="sub">${esc(T("apiCost", { usd: num(a.cost_usd, 2), credit: num(a.credit_usd, 0) }))}</span>
      </div>
      ${connected && !offline() ? `<div><button class="link-btn" id="btn-logout" type="button">${T("disconnect")}</button></div>` : ""}
    </section>`;
  }

