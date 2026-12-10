  // --- Akkuring (dynamisches Design) ----------------------------------------------------------------
  // 270° von unten links nach unten rechts, wie eine Anzeige im Auto: Striche alle 5 %, Untergrenze und
  // Ladelimit außen markiert, der Stand als beleuchteter Bogen. Beim Laden läuft Energie daran entlang.
  const RING = { cx: 120, cy: 120, r: 92, from: 135, sweep: 270 };
  const ringPt = (p, r = RING.r) => {
    const a = ((RING.from + (RING.sweep * Math.max(0, Math.min(100, p))) / 100) * Math.PI) / 180;
    return [+(RING.cx + r * Math.cos(a)).toFixed(2), +(RING.cy + r * Math.sin(a)).toFixed(2)];
  };
  const ringArc = (p0, p1, r = RING.r) => {
    const [x0, y0] = ringPt(p0, r), [x1, y1] = ringPt(p1, r);
    return `M${x0} ${y0}A${r} ${r} 0 ${(RING.sweep * (p1 - p0)) / 100 > 180 ? 1 : 0} 1 ${x1} ${y1}`;
  };

  function ringPanel(d) {
    const s = d.status || {};
    const soc = s.soc;
    const floor = s.floor ?? 10, target = s.target ?? 80;
    const socTxt = soc == null ? T("unknown") : num(soc, 0) + " %";
    const p = Math.max(0, Math.min(100, soc ?? 0));
    const ticks = [];
    for (let t = 0; t <= 100; t += 5) {
      const major = t % 25 === 0;
      const [x0, y0] = ringPt(t, 104), [x1, y1] = ringPt(t, major ? 113 : 109);
      ticks.push(`<line class="tick${major ? " major" : ""}${soc != null && t <= soc ? " lit" : ""}" style="--t:${t / 5}" x1="${x0}" y1="${y0}" x2="${x1}" y2="${y1}"/>`);
    }
    const mark = (v) => {
      const [x0, y0] = ringPt(v, 83), [x1, y1] = ringPt(v, 101), [lx, ly] = ringPt(v, 124);
      return `<line class="mark" x1="${x0}" y1="${y0}" x2="${x1}" y2="${y1}"/><text class="mark-label" x="${lx}" y="${ly}">${v}</text>`;
    };
    const state = soc == null ? `<span class="ring-state">${T("noBattery")}</span>`
      : s.charging ? `<span class="ring-state">${ico.bolt}${T("chargingNow")}</span>`
      : `<span class="ring-state">${T(s.soc_source === "live" ? "carOnline" : "carOffline")}</span>`;
    const facts = [];
    if (s.charging) {
      if (s.power) facts.push(`<span><small>${T("chargePower")}</small>${num(s.power, 0)} kW</span>`);
      if (s.finish) {
        facts.push(`<span><small>${esc(T("chargeLimit", { t: target }))}</small>${esc(tShort(s.finish))}</span>`);
        facts.push(`<span><small>${T("chargeLeft")}</small><b data-until="${esc(s.finish)}">${untilText(s.finish)}</b></span>`);
      }
      if (s.rate && facts.length < 3) facts.push(`<span>${esc(T("chargeRate", { r: num(s.rate, 0) }))}</span>`);
    }
    const stamp = s.charging ? "" : soc == null ? ""
      : s.soc_source === "live" ? `<span>${T("liveFromHa")}</span>` : `<span>${esc(T("lastValue", { when: relTime(s.as_of) }))}${s.soc_estimate != null && s.soc_estimate < Math.round(s.soc) ? esc(T("estNow", { est: s.soc_estimate })) : ""}</span>`;
    return `<div class="battery dyn-battery">
      <div class="ring" role="img" aria-label="${esc(T("gaugeAria", { soc: socTxt, a: floor, b: target }))}">
        <svg viewBox="-16 -16 272 272" aria-hidden="true">
          <defs><linearGradient id="ring-grad" gradientUnits="userSpaceOnUse" x1="40" y1="220" x2="220" y2="40">
            <stop offset="0" class="ring-stop from"/><stop offset="1" class="ring-stop"/>
          </linearGradient></defs>
          ${ticks.join("")}
          <path class="ring-track" d="${ringArc(0, 100)}"/>
          ${soc != null && p > 0 ? `<path class="ring-fill" d="${ringArc(0, Math.max(p, 0.5))}" pathLength="1"/>` : ""}
          ${s.charging && p > 2 ? `<path class="ring-flow" d="${ringArc(0, p)}" pathLength="1"/>` : ""}
          ${mark(floor)}${mark(target)}
        </svg>
        <div class="ring-center">
          <div class="big" id="h-batt">${soc == null ? "–" : num(soc, 0)}<small>%</small></div>
          ${s.range == null ? "" : `<div class="ring-range">≈ ${num(s.range, 0)} ${unit()}</div>`}
          ${state}
        </div>
      </div>
      ${facts.length ? `<div class="charge-facts">${facts.join("")}</div>` : ""}
      <div class="stamps">
        <div class="stamp">${stamp}${windowButton(d, s, floor, target)}${tripButton(s)}</div>
        ${carExtras(d)}
      </div>
    </div>`;
  }

  // Navigation, Vorkonditionierung und Ladestrom aus der Tesla-Integration in HA (nur solange der Stand frisch ist)
  function carExtras(d) {
    const v = d.vehicle || {}, s = d.status || {};
    const out = [];
    const r = v.route;
    if (r && r.destination) {
      const bits = [esc(T("routeTo", { d: r.destination }))];
      if (r.arrival_soc != null) bits.push(`<b>${esc(T("routeArrive", { p: num(r.arrival_soc, 0) }))}</b>`);
      if (r.minutes != null) bits.push(esc(T("routeMin", { m: num(r.minutes, 0) })));
      out.push(`<div class="stamp car-route"><span>${bits.join(" · ")}</span></div>`);
    }
    const k = v.conditioning;
    if (k && (k.battery || k.cabin)) {
      const head = k.battery && k.cabin ? T("condBoth") : k.battery ? T("condBattery") : T("condCabin");
      const bits = [`<b>${esc(head)}</b>`];
      if (k.inside_temp != null) bits.push(esc(k.target_temp != null
        ? T("condTempTo", { t: num(k.inside_temp, 0), g: num(k.target_temp, 0) }) : T("condTemp", { t: num(k.inside_temp, 0) })));
      out.push(`<div class="stamp car-cond"><span>${bits.join(" · ")}</span></div>`);
    }
    const c = v.charging;
    if (s.charging && c && (c.current != null || c.phases != null)) {
      const bits = [];
      if (c.current != null) bits.push(c.current_request != null && c.current_request > c.current
        ? T("chargeAmpsReq", { a: num(c.current, 0), r: num(c.current_request, 0) }) : T("chargeAmps", { a: num(c.current, 0) }));
      if (c.phases != null) bits.push(T(c.phases > 1 ? "phases3" : "phases1"));
      out.push(`<div class="stamp car-amps"><span>${esc(bits.join(" · "))}</span></div>`);
    }
    const u = d.unplug?.live;
    if (s.charging && u) {
      const hm = (iso) => tShort(iso);
      const line = u.need != null
        ? (u.enough ? T("unplugEnough", { d: u.destination }) : T("unplugNeed", { d: u.destination, p: u.need }) + (u.need_at ? " · " + hm(u.need_at) : ""))
        : u.knee == null ? ""
        : u.knee_at ? T("unplugKneeAt", { k: u.knee, t: hm(u.knee_at) })
        : T("unplugKneePast", { k: u.knee, m: u.per_10_after ?? "?" });
      if (line) out.push(`<div class="stamp car-unplug"><span><b>${esc(T("unplugHead"))}</b> · ${esc(line)}</span></div>`);
    }
    return out.join("");
  }

  // Restzeit bis zu einem Zeitpunkt, als 18:42 oder 1:05:30, tickt jede Sekunde, solange es auf der Seite steht
  function untilText(iso) {
    const sec = Math.round(Math.max(0, new Date(iso).getTime() - Date.now()) / 1000);
    const h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60), x = String(sec % 60).padStart(2, "0");
    return h ? `${h}:${String(m).padStart(2, "0")}:${x}` : `${m}:${x}`;
  }
  setInterval(() => document.querySelectorAll("[data-until]").forEach((el) => (el.textContent = untilText(el.dataset.until))), 1000);

  function nextStopPanel(d) {
    const f = d.forecast || {};
    const slotTip = (d.insights || []).find((i) => i.kind === "slot");
    const floor = d.status?.floor ?? 10;
    const days = f.calendar_days;
    const subline = days == null ? (f.text || "")
      : days <= 0 ? T("reachesToday", { floor })
      : days === 1 ? T("reachesTomorrow", { floor })
      : T("reachesIn", { days: num(days, 0), floor });
    return `<section class="panel" aria-labelledby="h-next">
      <span class="eyebrow" id="h-next">${T("nextStop")}</span>
      <div>
        <div class="next-date">${f.date_label ? esc(f.date_label) : "–"}</div>
        <p class="sub" style="margin-top:6px">${esc(subline)}</p>
      </div>
      ${days != null && days < 2 ? `<span class="chip warn" style="justify-self:start">${T("soon")}</span>` : ""}
      <div class="facts">
        <div class="fact"><b>${f.rate_pct_day == null ? "–" : num(f.rate_pct_day, 1) + " %"}</b><span>${T("perDay")}</span></div>
        <div class="fact"><b>${f.dist_day == null ? "–" : num(f.dist_day, 0) + " " + unit()}</b><span>${T("distPerDay")}</span></div>
        <div class="fact"><b>${f.basis_days ? T("days", { n: num(f.basis_days, 0) }) : "–"}</b><span>${T("basis")}</span></div>
      </div>
      ${f.plan && areaOn("costs") ? `<div class="tip">${ico.bolt}<span>${esc(f.plan.text)}</span></div>`
        : slotTip ? `<div class="tip">${ico.clock}<span>${esc(slotTip.text)}</span></div>` : ""}
      ${calendarTrips(d.calendar)}
      ${nearbyBlock(d.nearby)}
    </section>`;
  }

  // Freie Plätze an den Superchargern rund ums Auto (nearby.py): unterwegs automatisch, sonst auf Knopfdruck
  function nearbyBlock(n) {
    if (!n) return "";
    const head = `<span class="eyebrow" id="h-nearby">${T("nearbyTitle")}</span>`;
    if (n.error === "scope") return `<div class="nearby">${head}<p class="sub">${esc(T("nearbyScope"))}</p></div>`;
    const btn = offline() ? "" : `<button type="button" class="link-btn" data-nearby-refresh>${T(n.sites?.length ? "nearbyRefresh" : "nearbyAsk")}</button>`;
    if (!n.sites?.length && offline()) return "";
    if (!n.sites?.length) return `<div class="nearby">${head}<p class="sub">${esc(T("nearbyNone"))} ${btn}</p></div>`;
    const rows = n.sites.slice(0, 5).map((x) => {
      const cls = x.closed || x.free === 0 ? "warn" : x.free != null && x.free < 3 ? "info" : "good";
      const chip = x.closed ? T("nearbyClosed") : x.free == null ? "–" : T("nearbyFree", { f: x.free, t: x.total ?? "?" });
      return `<li><b>${esc(x.name)}</b><span class="sub">${x.km == null ? "" : num(x.km, 0) + " km"}</span><span class="chip ${cls}">${esc(chip)}</span></li>`;
    }).join("");
    return `<div class="nearby">${head}<ul>${rows}</ul><p class="sub">${esc(T("nearbyAsOf", { t: tShort(n.as_of) }))} ${btn}</p></div>`;
  }

  async function refreshNearby(btn) {
    btn.disabled = true;
    try {
      const r = await fetch("api/nearby/refresh", { method: "POST" });
      if (!r.ok) throw new Error("HTTP " + r.status);
      const j = await r.json();
      if (j.result !== "ok") toast(T("nearby_" + j.result) || j.result, j.result !== "wait");
      await load();
      render();
    } catch (err) {
      toast(T("nearbyFailed", { e: err.message }), true);
      btn.disabled = false;
    }
  }

  // Ladeplan aus dem Kalender: die nächsten Termine mit Strecke und Akku (calendarplan.py)
  function calendarTrips(c) {
    const trips = (c?.trips || []).slice(0, 3);
    if (!trips.length) return "";
    const u = c.unit || unit();
    const rows = trips.map((t) => `<li>
        <b>${esc(dShort(t.start))}${t.all_day ? "" : " " + esc(t.time)} · ${esc(t.place || t.title)}</b>
        <span class="sub">${esc(T("calLine", { km: num(2 * t.km, 0), unit: u, pct: num(t.pct, 0), soc: t.soc_before, end: Math.max(0, t.end_soc) }))}${t.approx ? " (" + esc(T("calApprox")) + ")" : ""}</span>
        ${t.stop ? `<span class="chip warn">${T("calStop")}</span>` : t.low ? `<span class="chip warn">${esc(T("calLow", { need: t.need }))}</span>` : ""}
      </li>`).join("");
    return `<div class="cal-trips"><span class="eyebrow">${T("calTitle")}</span><ul>${rows}</ul></div>`;
  }

  const pushChip = (st) => ({
    pushed: `<span class="chip good">${T("pushed")}</span>`,
    backfill: `<span class="chip plain">${T("backfill")}</span>`,
    new: `<span class="chip info">${T("pending")}</span>`,
    stale: `<span class="chip warn">${T("stale")}</span>`,
  }[st] || "");
  const pushChipShort = (st) => ({
    pushed: `<span class="chip good">${T("pushedShort")}</span>`,
    backfill: `<span class="chip plain">${T("backfillShort")}</span>`,
    new: `<span class="chip info">${T("pendingShort")}</span>`,
    stale: `<span class="chip warn">${T("staleShort")}</span>`,
  }[st] || "");

  function receiptPanel(d) {
    const c = d.last_charge;
    if (!c) return `<section class="panel"><span class="eyebrow">${T("lastCharge")}</span><p class="sub">${T("noCharge")}</p></section>`;
    const canPdf = c.has_invoice && !offline();
    const dur = c.duration_min != null ? ` (${c.duration_min} min)` : "";
    const line = (lbl, val, cls = "") => `<div class="line ${cls}"><span class="lbl">${lbl}</span><span class="dots"></span><span class="val">${val}</span></div>`;
    return `<section class="panel" aria-labelledby="h-last">
      <span class="eyebrow" id="h-last">${T("lastCharge")}</span>
      <div class="receipt">
        <div class="site">${esc(isDirect(c) && c.operator ? T("direct", { provider: c.operator, site: c.site }) : isDirect(c) && c.operator ? T("direct", { provider: c.operator, site: c.site }) : T(isMp(c) ? "multipass" : "supercharger", { site: siteName(c) }))}</div>
        ${siteWhere(c) ? `<div class="when">${esc(siteWhere(c))}</div>` : ""}
        <div class="when">${esc(dShort(c.start))} · ${esc(tShort(c.start))}–${esc(tShort(c.end))}${dur}</div>
        ${line(T("energy"), num(c.kwh, 1) + " kWh")}
        ${line(T("price"), ppk(c.price))}
        ${c.credit ? line(T("listPrice"), ppk(c.list_price)) : ""}
        ${c.avg_kw ? line(T("power"), num(c.avg_kw, 0) + " kW", c.slow ? "slow" : "") : ""}
        ${c.avg_kw && c.slow ? `<div class="line-note">${esc(T("slowNote", { typical: num(c.typical_kw, 0) }))}</div>` : ""}
        ${line(T("charging"), money(c.charge_cost))}
        ${c.credit ? line(T("credit"), "−" + money(c.credit)) : ""}
        ${line(T("idleFee"), money(c.idle), c.idle ? "" : "zero")}
        ${line(T("total"), money(c.cost), "total")}
      </div>
      ${curveBox(c)}
      <div class="receipt-actions">
        ${canPdf ? `<a class="btn" href="api/invoice/${encodeURIComponent(c.id)}" data-view="api/invoice/${encodeURIComponent(c.id)}" data-title="${esc(c.site + " · " + dShort(c.start))}" target="_blank" rel="noopener">${T("invoicePdf")}</a>` : `<span class="btn is-disabled" aria-disabled="true" title="${T("notInPreview")}">${T("invoicePdf")}</span>`}
        ${d.setup?.ha_configured ? pushChip(c.push_state) : ""}
      </div>
    </section>`;
  }

  function monthPanel(d) {
    const m = d.month || {};
    const c = d.compare || {};
    const prev = m.prev || {};
    let delta = "";
    const cur = m.list_price ?? m.avg_price, before = prev.list_price ?? prev.avg_price;
    if (before && cur) {
      const diff = cur - before;
      delta = T("avgDelta", { sign: diff <= 0 ? "−" : "+", d: money(Math.abs(diff)), month: prev.label });
    } else if (prev.sessions) {
      delta = `${prev.label}: ${money(prev.cost)}`;
    }
    const line = (lbl, val) => `<div class="line"><span class="lbl">${lbl}</span><span class="dots"></span><span class="val">${val}</span></div>`;
    // Gruppen, das Nützlichste zuerst: woraus sich die Summe zusammensetzt (nur bei mehr als einem Teil),
    // die Ersparnis gegenüber einem Verbrenner, der Abgleich mit dem Preis, mit dem HA geschätzt hat,
    // und der Sprit eines anderen Autos. Eine Linie trennt die Gruppen.
    const groups = [];
    const parts = [];
    if (m.home) {
      parts.push(line(esc(T("invoicesLine")), money(m.cost)));
      parts.push(line(esc(m.home.cost != null ? T("homeLine", { kwh: num(m.home.kwh, 1), p: money(m.home.avg_price) }) : T("homeLineNoPrice", { kwh: num(m.home.kwh, 1) })), money(m.home.cost)));
    }
    const mp = (m.by_network || {}).multipass;
    if (mp && mp.sessions && (m.by_network || {}).supercharger) parts.push(line(esc(T("ofWhichMp", { n: mp.sessions })), `${money(mp.cost)} · ${ppk(mp.avg_price)}`));
    if (m.credit) parts.push(line(T("creditsUsed"), money(m.credit)));
    if (m.idle) parts.push(line(T("idleFee"), money(m.idle)));
    groups.push(parts);
    const fuel = c.fuel;
    if (fuel && typeof m.distance === "number" && m.distance >= (m.fuel_comparison_min_distance ?? 100) && m.fuel_equivalent != null && m.savings != null) {
      // Die Strecke kann nach dem Monatsersten beginnen (Kilometerstände beginnen später).
      const since = m.distance_since && m.key && m.distance_since.slice(0, 10) > m.key + "-01"
        ? T("fuelSince", { d: fmtDate(m.distance_since, { day: "2-digit", month: "2-digit" }) }) : "";
      groups.push([
        `<div class="cmp-head">${esc(T("fuelHead", { dist: num(m.distance, 0), unit: unit() }) + since)}</div>`,
        line(m.fuel_price != null
          ? `<span tabindex="0" data-tip="${esc(T("fuelDailyTip"))}">${esc(T("fuelCompareDaily", { c: num(fuel.consumption, 2), p: money(m.fuel_price, 3) }))}</span>`
          : fuel.source === "paid"
          ? `<span tabindex="0" data-tip="${esc(T("fuelPaidTip", { litres: num(fuel.paid_litres, 0), span: fuel.paid_days ? T("fuelPaidDays", { n: fuel.paid_days }) : T("fuelPaidAll") }))}">${esc(T("fuelComparePaid", { c: num(fuel.consumption, 2), p: money(fuel.price, 3) }))}</span>`
          : esc(T("fuelCompare", { c: num(fuel.consumption, 2), p: money(fuel.price, 3) })), money(m.fuel_equivalent)),
        // Als Differenz gezeigt, damit die drei Zeilen genau aufgehen.
        line(esc(T("teslaSame", { p: money(m.per_100), unit: unit() })), money(m.fuel_equivalent - m.savings)),
        `<div class="line"><span class="lbl">${T(m.savings >= 0 ? "saved" : "extraCost")}</span><span class="dots"></span><span class="val" style="color:var(${m.savings >= 0 ? "--good" : "--bad"})">${money(Math.abs(m.savings))}</span></div>`,
      ]);
    } else if (fuel && m.distance != null && m.distance < (m.fuel_comparison_min_distance ?? 100)) {
      const minimum = m.fuel_comparison_min_distance ?? 100;
      const hint = lang() === "de"
        ? `Der Vergleich mit einem Verbrenner wird ab ${num(minimum, 0)} km Fahrstrecke angezeigt. Aktuell erfasst: ${num(m.distance, 0)} km.`
        : `The comparison with a combustion car is shown once at least ${num(minimum, 0)} km have been recorded. Currently recorded: ${num(m.distance, 0)} km.`;
      groups.push([`<div class="line-note">${esc(hint)}</div>`]);
    }
    if (c.reference_source === "invoices") {
      // Der Tagespreis der Standorte aus den Rechnungen: nur gezeigt, wenn Laden in der Nebenzeit etwas gespart hat.
      if (c.reference_cost != null && c.reference_saving >= 0.5) {
        groups.push([
          line(`<span tabindex="0" data-tip="${esc(T("atDayPriceTip"))}">${esc(T("atDayPrice", { p: ppk(c.reference_price) }))}</span>`, money(c.reference_cost)),
          line(T("perInvoicesListed"), money(c.actual_cost)),
          `<div class="line"><span class="lbl">${esc(T("offPeakSaved", { kwh: num(c.reference_off_kwh, 0) }))}</span><span class="dots"></span><span class="val" style="color:var(--good)">${money(c.reference_saving)}</span></div>`,
        ]);
      }
    } else if (c.reference_cost != null) {
      const ref = [line(esc(T("atReference", { p: ppk(c.reference_price) })), money(c.reference_cost))];
      if (c.actual_cost != null) ref.push(line(T("perInvoices"), money(c.actual_cost)));
      groups.push(ref);
    }
    if (c.fuel_month != null) groups.push([line(esc(c.fuel_label), money(c.fuel_month))]);
    const cmp = groups.filter((g) => g.length).map((g, i) => (i ? `<div class="cmp-group">${g.join("")}</div>` : g.join("")));
    return `<section class="panel month" aria-labelledby="h-month">
      <div class="month-main">
      <span class="eyebrow" id="h-month">${esc(m.label || T("thisMonth"))} · ${esc(sessionsText(m.sessions || 0))}</span>
      <div class="month-total"><div class="big">${money(m.home ? m.total_cost : m.cost)}</div><span class="delta">${esc(delta)}</span></div>
      <div class="kpis">
        <div class="kpi"><b>${num(m.kwh, 1)}</b><span>${T("kwhCharged")}</span></div>
        <div class="kpi"><b>${m.avg_price == null ? "–" : money(m.avg_price)}</b><span>${T("avgPerKwh")}</span></div>
        <div class="kpi"><b>${m.per_100 == null ? "–" : money(m.per_100)}</b><span>${T("per100", { unit: unit() })}</span></div>
        <div class="kpi"><b>${m.kwh_per_100 == null ? "–" : num(m.kwh_per_100, 1)}</b><span>${T("kwh100", { unit: unit() })}</span></div>
      </div>
      ${budgetBlock(d)}
      </div>
      ${cmp.length ? `<div class="compare">${cmp.join("")}</div>` : ""}
    </section>`;
  }

  // Monatsbudget (budget.py): Balken mit Stand und Hochrechnung, Knopf zum Festlegen
  const pencil = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z"/></svg>`;
  function budgetBlock(d) {
    const b = d.budget;
    if (!b) {
      return state.preview ? "" : `<button class="link-btn budget-set" type="button" data-budget-edit>${T("budgetSet")}</button>`;
    }
    const width = Math.min(100, b.pct), proj = Math.min(100, b.projected_pct);
    const cls = b.state === "over" ? "bad" : b.state === "warn" ? "warn" : "good";
    const sub = b.state === "over" ? T("budgetOverBy", { m: money(b.spent - b.amount) })
      : b.per_day_left != null ? T("budgetLeft", { m: money(b.left), d: money(b.per_day_left) })
      : T("budgetLeftPlain", { m: money(b.left) });
    return `<div class="budget ${cls}">
      <div class="budget-head"><span>${esc(T("budgetOf", { s: money(b.spent), a: money(b.amount) }))}</span>
        <button class="link-btn" type="button" data-budget-edit title="${esc(T("budgetEdit"))}">${pencil}</button></div>
      <div class="budget-bar" role="img" aria-label="${esc(T("budgetAria", { p: b.pct, q: b.projected_pct }))}">
        <span class="budget-fill" style="width:${width}%"></span>
        ${b.projected_pct > b.pct ? `<span class="budget-proj" style="left:${proj}%" title="${esc(T("budgetProjected", { m: money(b.projected) }))}"></span>` : ""}
      </div>
      <div class="sub">${esc(sub)} · ${esc(T("budgetProjected", { m: money(b.projected) }))}</div>
    </div>`;
  }

  function openBudgetDialog() {
    const b = state.data?.budget;
    let dlg = document.getElementById("budget-dialog");
    if (!dlg) {
      dlg = document.createElement("dialog");
      dlg.id = "budget-dialog";
      dlg.className = "op-dialog win-dialog";
      document.body.appendChild(dlg);
    }
    dlg.innerHTML = `<form method="dialog">
      <h3>${T("budgetTitle")}</h3>
      <p class="sub">${T("budgetHint")}</p>
      <label><span>${T("budgetAmount")}</span><span class="win-in"><input id="budget-amount" type="number" inputmode="decimal" min="0" max="100000" step="1" value="${b ? b.amount : ""}"> ${esc(state.data?.currency || "EUR")}</span></label>
      <div class="op-actions">
        ${b ? `<button class="btn" value="off" formnovalidate>${T("budgetOff")}</button>` : ""}
        <span style="flex:1"></span>
        <button class="btn" value="cancel" formnovalidate>${T("opCancel")}</button>
        <button class="btn primary" value="save">${T("opSave")}</button>
      </div></form>`;
    dlg.onclose = async () => {
      if (dlg.returnValue !== "save" && dlg.returnValue !== "off") return;
      const v = Number(dlg.querySelector("#budget-amount").value);
      const amount = dlg.returnValue === "off" || !v ? null : v;
      try {
        const r = await fetch("api/budget", { method: "PUT", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ amount }) });
        if (!r.ok) throw new Error("HTTP " + r.status);
        toast(T(amount ? "budgetSaved" : "budgetRemoved"));
        await load();
        render();
      } catch (err) {
        toast(T("budgetFailed", { e: err.message }), true);
      }
    };
    dlg.returnValue = "";
    dlg.showModal();
  }

  // Preis in Neben- und Hauptzeit je Standort aus den eigenen Rechnungen (siehe _tariff auf dem Server).
  function tariffBlock(d) {
    const t = d.tariffs;
    if (!t) return "";
    const sites = t.sites || [];
    const rows = sites.map((x) => `<li>
        <div class="tariff-site"><b>${esc(x.site)}</b><span class="sub">${esc(T("tariffSeen", { times: (x.off_times || []).join(", ") }))}</span></div>
        <div class="tariff-price off"><small>${T("offPeak")}</small>${money(x.offpeak)}</div>
        <div class="tariff-price"><small>${T("peak")}</small>${money(x.peak)}</div>
      </li>`).join("");
    return `<div class="tariffs">
      <h3>${T("tariffTitle")}</h3>
      <p class="sub">${T("tariffSub")}</p>
      ${sites.length ? `<ul>${rows}</ul>` : `<p class="sub">${T("tariffNone")}</p>`}
      ${t.saving > 0 ? `<p class="tariff-sum">${esc(T("tariffSaving", { kwh: num(t.peak_kwh, 0), s: money(t.saving) }))}</p>` : ""}
    </div>`;
  }

  // Der Standort, den das Radar zeigt (null: alle Standorte), wenn der Server noch ein Radar dafür hat.
  const radarSel = (d) => (d.site_radar || []).find((r) => r.site_name === state.radarSite) || null;

  function radarPanel(d) {
    const sel = radarSel(d);
    const slots = sel ? sel.slots : d.slots || [];
    const avg = sel ? sel.avg_price : d.totals?.list_price ?? d.totals?.avg_price;
    const siteRadar = d.site_radar || [];
    const priced = slots.filter((s) => s.avg_price != null);
    const maxP = Math.max(0.6, ...priced.map((s) => s.avg_price));
    const step = maxP > 1.2 ? 0.5 : 0.2;
    const top = Math.ceil(maxP / step) * step;
    const pct = (v) => (v / top) * 100;
    // Der niedrigste Preis gewinnt; ein Zeitfenster mit nur ein oder zwei Ladungen sagt das neben der Beschriftung.
    const best = priced.length >= 2 ? priced.reduce((a, b) => (b.avg_price < a.avg_price ? b : a)) : null;
    const bestText = (s) => (s.solid === false ? T("cheapestFew", { n: sessionsText(s.sessions) }) : T("cheapest"));
    const ticks = [];
    for (let t = 0; t <= top + 1e-9; t += step) ticks.push(t);
    const rows = slots.map((s) => {
      const has = s.avg_price != null;
      const isBest = best && s.id === best.id;
      const tip = has
        ? T("tipSlot", { label: s.label, range: s.range, p: money(s.avg_price), n: sessionsText(s.sessions), kwh: num(s.kwh, 1) })
        : T("tipEmpty", { label: s.label });
      if (dynamic()) {
        // Antippen für die Details statt eines Tooltips; das Zeitfenster von jetzt ist markiert.
        const now = isNowSlot(s.id, d.tz);
        const diff = has && avg ? s.avg_price - avg : null;
        const vs = diff == null ? "" : Math.abs(diff) < 0.005 ? T("atAvg") : T(diff > 0 ? "aboveAvg" : "belowAvg", { d: money(Math.abs(diff)) });
        const more = has ? [sessionsText(s.sessions), num(s.kwh, 1) + " kWh", vs].filter(Boolean).join(" · ") : T("tipEmpty", { label: s.label });
        return `<div class="radar-row ${isBest ? "best" : ""} ${now ? "now" : ""} ${dyn.openSlots.has(s.id) ? "open" : ""}" data-slot="${esc(s.id)}" data-tone="${has ? tone(s.avg_price, avg) : ""}" tabindex="0" role="button" aria-expanded="${dyn.openSlots.has(s.id)}">
        <div class="who"><b>${esc(s.label)}${now ? `<span class="now-pill">${T("nowSlot")}</span>` : ""}</b><span>${esc(s.range)}</span></div>
        <div class="radar-track">
          ${has ? `<div class="radar-bar" style="width:${pct(s.avg_price)}%"></div>` : '<div class="radar-empty"></div>'}
          ${avg ? `<div class="radar-avg" style="left:${pct(avg)}%"></div>` : ""}
        </div>
        <div class="radar-val">${has ? money(s.avg_price) : '<span class="muted">–</span>'}<small>${has ? (isBest ? bestText(s) : sessionsText(s.sessions)) : T("noSession")}</small></div>
        <div class="radar-more">${esc(more)}</div>
      </div>`;
      }
      return `<div class="radar-row ${isBest ? "best" : ""}" data-tone="${has ? tone(s.avg_price, avg) : ""}" data-tip="${esc(tip)}" tabindex="0">
        <div class="who"><b>${esc(s.label)}</b><span>${esc(s.range)}</span></div>
        <div class="radar-track">
          ${has ? `<div class="radar-bar" style="width:${pct(s.avg_price)}%"></div>` : '<div class="radar-empty"></div>'}
          ${avg ? `<div class="radar-avg" style="left:${pct(avg)}%"></div>` : ""}
        </div>
        <div class="radar-val">${has ? money(s.avg_price) : '<span class="muted">–</span>'}<small>${has ? (isBest ? bestText(s) : sessionsText(s.sessions)) : T("noSession")}</small></div>
      </div>`;
    }).join("");
    const avgText = sel ? T("radarSiteAvg", { site: sel.site, p: money(avg) }) : avg ? T("yourAvg", { p: money(avg) }) : "";
    return `<section class="panel" aria-labelledby="h-radar" id="radar-panel">
      <div style="display:flex;justify-content:space-between;gap:12px;flex-wrap:wrap;align-items:baseline">
        <div><span class="eyebrow">${T("radar")}</span><h2 id="h-radar">${T("radarTitle")}</h2></div>
        <span class="sub">${T("radarSub")}${avgText ? " · " + esc(avgText) : ""}</span>
      </div>
      ${siteRadar.length ? `<div class="pick" role="group" aria-label="${T("radarFor")}">
        <button type="button" data-radar-site="" aria-pressed="${!sel}">${T("radarAll")}</button>
        ${siteRadar.map((r) => `<button type="button" data-radar-site="${esc(r.site_name || "")}" aria-pressed="${sel === r}">${esc(r.site)} <span class="muted">· ${r.sessions}</span></button>`).join("")}
      </div>` : ""}
      <div class="radar">
        ${rows}
        <div class="radar-axis" aria-hidden="true"><span></span><div class="ticks">${ticks.map((t) => `<span style="left:${pct(t)}%">${num(t, 1)}</span>`).join("")}</div><span class="sub" style="font-size:.72rem;text-align:right">/kWh</span></div>
      </div>
      ${avg ? `<div class="tone-legend"><span>${T("toneCheap")}</span><span class="scale" aria-hidden="true"></span><span>${T("toneDear")}</span></div>` : ""}
      ${sel ? "" : tariffBlock(d)}
    </section>`;
  }

