  // --- Bereiche ein- und ausblenden (app/areas.py) -------------------------------------------------
  // Kosten & Rechnungen, Auto & Automatik und Statistiken lassen sich ausblenden; der Server speichert die Wahl
  // für alle Geräte und lässt die Daten und Tipps ausgeblendeter Bereiche schon im Dashboard-JSON weg.
  const AREAS = ["costs", "auto", "stats"];
  const areaOn = (key) => state.data?.areas?.[key] !== false;

  const areasButton = () => state.preview ? ""
    : `<button class="link-btn areas-btn" type="button" data-areas-edit>${esc(T("areasButton"))}</button>`;

  function openAreasDialog() {
    let dlg = document.getElementById("areas-dialog");
    if (!dlg) {
      dlg = document.createElement("dialog");
      dlg.id = "areas-dialog";
      dlg.className = "op-dialog win-dialog";
      document.body.appendChild(dlg);
    }
    const boxes = AREAS.map((a) => `<label class="win-check area-check"><input type="checkbox" data-area="${a}"${areaOn(a) ? " checked" : ""}>
        <span><b>${esc(T("area_" + a))}</b><span class="sub">${esc(T("areaText_" + a))}</span></span></label>`).join("");
    dlg.innerHTML = `<form method="dialog">
      <h3>${T("areasTitle")}</h3>
      <p class="sub win-note">${esc(T("areasIntro"))}</p>
      <div class="area-list">${boxes}</div>
      <p class="sub win-note">${esc(T("areasNote"))}</p>
      <div class="op-actions">
        <span style="flex:1"></span>
        <button class="btn" value="cancel" formnovalidate>${T("opCancel")}</button>
        <button class="btn primary" value="save">${T("opSave")}</button>
      </div></form>`;
    dlg.onclose = async () => {
      if (dlg.returnValue !== "save") return;
      const body = Object.fromEntries(AREAS.map((a) => [a, dlg.querySelector(`[data-area="${a}"]`).checked]));
      try {
        const r = await fetch("api/areas", { method: "PUT", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
        if (!r.ok) throw new Error("HTTP " + r.status);
        toast(T("areasSaved"));
        await load();
        render();
      } catch (err) {
        toast(T("areasFailed", { e: err.message }), true);
      }
    };
    dlg.returnValue = "";
    dlg.showModal();
  }
  document.addEventListener("click", (e) => {
    if (e.target.closest?.("[data-areas-edit]")) openAreasDialog();
  });
