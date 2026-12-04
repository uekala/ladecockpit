  // --- Einrichtungsprüfung: was fehlt und was jede Entität liefert ------------------------------
  function stepList(steps) {
    return steps && steps.length ? `<ol class="setup-list compact">${steps.map((s) => `<li class="st-${esc(s.status)}">
        <span class="st-mark" aria-hidden="true">${stepMark[s.status] || "·"}</span>
        <div><strong>${esc(s.title)}</strong> <span class="sub st-text">${esc(s.text)}</span></div></li>`).join("")}</ol>` : "";
  }
  function checkPanel(d) {
    const c = d.setup?.checks;
    if (!c || offline() && d.mode !== "demo") return "";
    if (stepsPanel(d)) return "";
    const ents = c.entities || [];
    const bad = ents.filter((e) => e.ok === false);
    const down = ents.length && ents.every((e) => e.ok == null);
    const hints = c.hints || [];
    // Ein Auto offline ist kein Problem der Einrichtung: Seine Entitäten behalten den letzten Wert, bis es zurück ist.
    const fine = c.offline ? T("checkOffline", { when: c.offline }) : T("checkAllOk", { n: ents.length });
    const live = d.mode === "live" && !state.preview;
    const showHidden = c.hidden && live
      ? `<button class="hints-show" type="button" data-hints-show>${esc(T("hintsShow", { n: c.hidden }))}</button>` : "";
    if (!hints.length && !bad.length && !down) {
      // All fine: one quiet line in a folded panel.
      return ents.length || (c.steps || []).length ? `<section class="panel"><details id="check-details">
        <summary>${T("checkTitle")}${ents.length ? " · " + esc(fine) : ""}</summary>
        <div style="display:grid;gap:14px">${stepList(c.steps)}${ents.length ? entityList(ents) : ""}${showHidden}</div>
      </details></section>` : "";
    }
    const hintItem = (h) => `<li class="hint-${esc(h.level)}"><div class="hint-row"><span>${esc(h.text)}</span>${h.dismissable && live
      ? `<button class="hint-hide" type="button" data-hint-hide="${esc(h.id)}" aria-label="${esc(T("hintHide"))}" title="${esc(T("hintHide"))}">×</button>` : ""}</div></li>`;
    return `<section class="panel" aria-labelledby="h-check">
      <details id="check-details" ${bad.length || hints.some((h) => h.level === "missing") ? "open" : ""}>
        <summary><strong id="h-check">${T("checkTitle")}</strong>
          · ${esc(down ? T("checkHaDown") : bad.length ? T("checkSome", { n: bad.length, m: ents.length }) : fine)}</summary>
        <div style="display:grid;gap:14px">
          ${stepList(c.steps)}
          ${hints.length ? `<div><h3 class="sub" style="margin:0 0 6px">${T("checkHints")}</h3>
            <ul class="check-hints">${hints.map(hintItem).join("")}</ul>
            ${c.hidden_note ? `<p class="sub" style="margin:8px 0 0">${esc(c.hidden_note)}</p>` : ""}</div>` : ""}
          ${showHidden}
          ${ents.length ? `<div><h3 class="sub" style="margin:0 0 6px">${T("checkEntities")}</h3>${entityList(ents)}</div>` : ""}
        </div>
      </details>
    </section>`;
  }

  // Einen Tipp der Einrichtungsprüfung ausblenden oder die ausgeblendeten wieder zeigen
  document.addEventListener("click", async (e) => {
    const hide = e.target.closest("[data-hint-hide]");
    const show = e.target.closest("[data-hints-show]");
    if (!hide && !show) return;
    try {
      const r = hide
        ? await fetch("api/hint", { method: "PUT", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ id: hide.dataset.hintHide, hidden: true }) })
        : await fetch("api/hints/hidden", { method: "DELETE" });
      if (!r.ok) throw new Error("HTTP " + r.status);
      if (hide) toast(T("hintHidden"));
      await load();
      $("#check-details")?.setAttribute("open", "");  // stay where the user was
    } catch (err) {
      toast(T("hintFailed", { e: err.message }), true);
    }
  });
  function entityList(ents) {
    return `<div class="check-list">${ents.map((e) => {
      const mark = e.ok == null ? '<span class="na" aria-hidden="true">–</span>' : e.ok ? '<span class="ok" aria-hidden="true">✓</span>' : '<span class="bad" aria-hidden="true">!</span>';
      const value = e.note ? e.note : e.state == null || e.state === "" ? "–" : e.state + (e.unit ? " " + e.unit : "");
      return `<div>${mark}<span>${esc(e.label || e.role)}<small class="mono">${esc(e.entity)}</small>${e.problem ? `<small style="color:var(--warn)">${esc(e.problem)}</small>` : ""}</span><span class="mono">${esc(value)}</span></div>`;
    }).join("")}</div>`;
  }

