  // --- Die Einrichtung Schritt für Schritt, jeder Schritt geprüft ---------------------------------
  const stepMark = { done: "✓", todo: "→", problem: "!", optional: "○", waiting: "·" };
  function stepsPanel(d) {
    const steps = d.setup?.checks?.steps;
    if (!steps || offline()) return "";
    if (!steps.some((s) => s.required && s.status !== "done")) return "";
    const st = d.setup || {};
    const req = steps.filter((s) => s.required);
    const cur = steps.find((s) => s.status === "todo" || (s.required && s.status === "problem"));
    const n = req.indexOf(cur) + 1;
    const body = (s) => {
      if (s !== cur) return "";
      if (s.id === "tesla_app") return `<div class="step-body">${teslaGuide(st)}</div>`;
      if (s.id === "tesla_login") return `<div class="step-body">${teslaConnect(st)}</div>`;
      if (s.id === "sync") return `<div class="step-body"><button class="btn primary" id="btn-sync-step" type="button" ${st.tesla_connected ? "" : "disabled"}>${T("syncNow")}</button></div>`;
      return "";
    };
    return `<section class="panel" aria-labelledby="h-steps" id="steps-panel">
      <div style="display:flex;justify-content:space-between;gap:12px;flex-wrap:wrap;align-items:baseline">
        <div><span class="eyebrow">${T("setup")}${n > 0 ? " · " + esc(T("stepOf", { n, m: req.length })) : ""}</span><h2 id="h-steps">${T("stepsTitle")}</h2></div>
        <button class="btn" id="btn-recheck" type="button">${T("recheck")}</button>
      </div>
      <ol class="setup-list">${steps.map((s) => `<li class="st-${esc(s.status)}${s === cur ? " cur" : ""}" ${s === cur ? 'aria-current="step"' : ""}>
        <span class="st-mark" aria-hidden="true">${stepMark[s.status] || "·"}</span>
        <div><strong>${esc(s.title)}</strong>${s.required ? "" : ` <span class="muted">· ${T("optionalLower")}</span>`}
          <span class="sub st-text">${esc(s.text)}</span>${body(s)}</div>
      </li>`).join("")}</ol>
    </section>`;
  }

  function setupPanel(d) {
    const st = d.setup || {};
    const guide = () => teslaGuide(st);
    // Die Demo zeigt Beispieldaten: den Weg zum Echtbetrieb anbieten, eingeklappt.
    if (d.mode === "demo" && !state.preview) {
      return `<section class="panel"><details id="setup-details" ${state.setupOpen ? "open" : ""}>
        <summary><strong>${T("demoToLive")}</strong></summary>
        <div style="display:grid;gap:10px;margin-top:10px">${guide()}</div>
      </details></section>`;
    }
    if (offline() || (st.tesla_connected && !st.tesla_auth_error)) return "";
    if (!st.tesla_configured) {
      return `<section class="panel">
        <span class="eyebrow">${T("setup")} · ${T("setupProgress1")}</span>
        <h2>${T("setupGuideTitle")}</h2>
        ${guide()}
      </section>`;
    }
    return `<section class="panel">
      <span class="eyebrow">${T("setup")} · ${T("setupProgress2")}</span>
      <h2>${T("connectTitle")}</h2>
      ${teslaConnect(st)}
    </section>`;
  }

  function codeForm() {
    return `<form class="code" id="code-form">
      <label for="code-input" hidden>${T("addrOrCode")}</label>
      <input id="code-input" name="code" placeholder="http://localhost:8077/auth/callback?code=…" autocomplete="off" required>
      <button class="btn" type="submit">${T("connect")}</button>
    </form>`;
  }

  function batteryPanel(d) {
    if (dynamic()) return ringPanel(d);
    const s = d.status || {};
    const soc = s.soc;
    const floor = s.floor ?? 10, target = s.target ?? 80;
    const fillCls = soc == null ? "" : soc <= floor ? "bad" : soc <= floor + 8 ? "warn" : "";
    const stamp = soc == null
      ? `<span class="chip bad">${T("noBattery")}</span>`
      : s.charging
        ? `<span class="chip good pulse">${T("chargingNow")}${s.power ? " · " + num(s.power, 0) + " kW" : ""}</span>${s.finish ? `<span>${esc(T("chargeAt", { t: target, time: tShort(s.finish) }))}</span>` : ""}`
      : s.soc_source === "live"
        ? `<span class="chip good">${T("carOnline")}</span><span>${T("liveFromHa")}</span>`
        : `<span class="chip">${T("carOffline")}</span><span>${esc(T("lastValue", { when: relTime(s.as_of) }))}${s.soc_estimate != null && s.soc_estimate < Math.round(s.soc) ? esc(T("estNow", { est: s.soc_estimate })) : ""}</span>`;
    const socTxt = soc == null ? T("unknown") : num(soc, 0) + " %";
    return `<div class="battery">
      <div class="battery-head">
        <div class="big" id="h-batt" aria-label="${esc(T("battery") + " " + socTxt)}">${soc == null ? "–" : num(soc, 0)}<small>%</small></div>
        <div class="range">${s.range == null ? "–" : "≈ " + num(s.range, 0) + " " + unit()}<small>${T("rangeLabel")}</small></div>
      </div>
      <div class="gauge" role="img" aria-label="${esc(T("gaugeAria", { soc: socTxt, a: floor, b: target }))}">
        <div class="gauge-body">
          <div class="gauge-track">
            <div class="gauge-fill ${fillCls}" style="width:${Math.max(0, Math.min(100, soc ?? 0))}%"></div>
            <div class="gauge-floor" style="left:${floor}%"></div>
            <div class="gauge-limit" style="left:${target}%"></div>
          </div>
        </div>
        <div class="gauge-scale">
          <span style="left:0">0</span><span style="left:${floor}%">${floor}</span><span style="left:${target}%">${target}</span><span style="left:100%">100 %</span>
        </div>
      </div>
      <div class="stamp">${stamp}${windowButton(d, s, floor, target)}${tripButton(s)}</div>
      ${carExtras(d)}
    </div>`;
  }

