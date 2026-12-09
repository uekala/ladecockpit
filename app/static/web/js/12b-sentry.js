  // --- Wächter-Modus je Ort: an sicheren Zonen von Home Assistant aus, sonst an ----------------------------
  const sentryLine = (d) => {
    const s = d.sentry_auto;
    if (!s || state.preview) return "";
    const label = s.on ? T("sentryOn", { zones: s.zones.join(", ") }) : T("sentryOff");
    return `<p class="sub"><button class="link-btn window-edit" type="button" data-sentry-edit title="${esc(T("sentryEdit"))}">${esc(label)} <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z"/></svg></button></p>`;
  };

  async function openSentryDialog() {
    let info;
    try {
      const r = await fetch("api/sentry-auto");
      if (!r.ok) throw new Error("HTTP " + r.status);
      info = await r.json();
    } catch (err) {
      toast(T("winFailed", { e: err.message }), true);
      return;
    }
    let dlg = document.getElementById("sentry-dialog");
    if (!dlg) {
      dlg = document.createElement("dialog");
      dlg.id = "sentry-dialog";
      dlg.className = "op-dialog win-dialog";
      document.body.appendChild(dlg);
    }
    const chosen = new Set((info.zones || []).map((z) => z.toLowerCase()));
    const zones = (info.known_zones || []).map((z) => z.name);
    for (const z of info.zones || []) if (!zones.some((n) => n.toLowerCase() === z.toLowerCase())) zones.push(z);
    const boxes = zones.map((z, i) => `<label class="win-check"><input type="checkbox" data-zone="${i}"${chosen.has(z.toLowerCase()) ? " checked" : ""}> ${esc(z)}</label>`).join("");
    const where = info.place ? T("sentryNow", { place: info.place === "not_home" ? T("sentryAway") : info.place }) : "";
    dlg.innerHTML = `<form method="dialog">
      <h3>${T("sentryTitle")}</h3>
      <label class="win-check"><input id="sentry-on" type="checkbox"${info.on ? " checked" : ""}> ${T("sentryAuto")}</label>
      <fieldset id="sentry-zones" style="grid-template-columns:1fr"><legend>${T("sentryZones")}</legend>${boxes || `<p class="sub">${T("sentryNoZones")}</p>`}</fieldset>
      <p class="sub win-note">${esc(T("sentryHint"))}${where ? " " + esc(where) : ""}</p>
      <div class="op-actions">
        <span style="flex:1"></span>
        <button class="btn" value="cancel" formnovalidate>${T("opCancel")}</button>
        <button class="btn primary" value="save">${T("opSave")}</button>
      </div></form>`;
    dlg.onclose = async () => {
      if (dlg.returnValue !== "save") return;
      const picked = [...dlg.querySelectorAll("[data-zone]")].filter((b) => b.checked).map((b) => zones[Number(b.dataset.zone)]);
      const on = dlg.querySelector("#sentry-on").checked;
      if (on && !picked.length) { toast(T("sentryPick"), true); return; }
      try {
        const r = await fetch("api/sentry-auto", { method: "PUT", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ on, zones: picked }) });
        if (!r.ok) throw new Error("HTTP " + r.status);
        const saved = await r.json();
        toast(T({ on: "sentrySetOn", off: "sentrySetOff", failed: "sentryFailed" }[saved.result] || "sentrySaved"), saved.result === "failed");
        await load();
        render();
      } catch (err) {
        toast(T("winFailed", { e: err.message }), true);
      }
    };
    dlg.returnValue = "";
    dlg.showModal();
  }
