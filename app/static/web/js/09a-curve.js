  // --- Ladekurve der letzten Ladung -----------------------------------------------------------------
  // Leistung in kW über die Minuten der Ladung, darunter der Akkustand. Kommt nach dem Rendern vom Server
  // (/api/session/<id>/curve) und bleibt für diese Ladung im Speicher, damit das Neuladen alle 10–30 s nicht flackert.
  const curves = {};
  function curveBox(c) {
    return c?.id ? `<div class="curve" data-curve="${esc(c.id)}">${curves[c.id] ? curveSvg(curves[c.id]) : ""}</div>` : "";
  }
  function curveSvg(cv) {
    const pts = cv?.points || [];
    if (pts.length < 3) return "";
    const w = 300, h = 92, top = 6, last = pts[pts.length - 1].min || 1, first = Math.min(0, pts[0].min);
    const maxKw = Math.max(...pts.map((p) => p.kw), 1) * 1.08;
    const x = (m) => (((m - first) / (last - first || 1)) * w).toFixed(1);
    const y = (v, max) => (h - (v / max) * (h - top)).toFixed(1);
    const kw = pts.map((p) => `${x(p.min)},${y(p.kw, maxKw)}`).join(" ");
    const soc = pts.filter((p) => p.soc != null).map((p) => `${x(p.min)},${y(p.soc, 100)}`).join(" ");
    const range = cv.start_soc != null && cv.end_soc != null ? ` · ${cv.start_soc}–${cv.end_soc} %` : "";
    const cap = T("curveCap", { peak: num(cv.peak_kw, 0), avg: num(cv.avg_kw, 0) }) + range;
    return `<figure class="curve-fig">
      <figcaption><span>${T("curveTitle")}</span><span>${esc(cap)}</span></figcaption>
      <svg viewBox="0 0 ${w} ${h}" width="100%" height="${h}" preserveAspectRatio="none" role="img" aria-label="${esc(T("curveTitle") + ": " + cap)}">
        <polygon class="curve-area" points="0,${h} ${kw} ${x(last)},${h}"/>
        ${soc ? `<polyline class="curve-soc" points="${soc}" fill="none" vector-effect="non-scaling-stroke"/>` : ""}
        <polyline class="curve-kw" points="${kw}" fill="none" vector-effect="non-scaling-stroke"/>
      </svg>
      <div class="curve-axis"><span>0 min</span>${soc ? `<span class="curve-key">${T("curveSoc")}</span>` : ""}<span>${num(last, 0)} min</span></div>
    </figure>`;
  }
  async function loadCurves() {
    if (state.preview) return;
    for (const box of document.querySelectorAll("[data-curve]")) {
      const id = box.dataset.curve;
      if (id in curves) continue;
      curves[id] = null;                                   // nur einmal fragen
      try {
        const r = await fetch(`api/session/${encodeURIComponent(id)}/curve`, { headers: { Accept: "application/json" } });
        if (r.ok) curves[id] = await r.json();
      } catch { /* ohne Kurve bleibt die Rechnung, wie sie war */ }
      document.querySelectorAll(`[data-curve="${CSS.escape(id)}"]`).forEach((el) => { el.innerHTML = curveSvg(curves[id]); });
    }
  }

