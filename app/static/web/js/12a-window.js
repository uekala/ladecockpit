  // --- Ladefenster einstellen: Untergrenze und Ladelimit, im Winter auf Wunsch anders ---------------------
  const windowButton = (d, s, floor, target) => {
    const label = esc(windowLabel(s, floor, target));
    return s.window && !state.preview
      ? `<button class="link-btn window-edit" type="button" data-window-edit title="${esc(T("winEdit"))}">${label} <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z"/></svg></button>`
      : `<span>${label}</span>`;
  };

  function openWindowDialog() {
    const w = state.data?.status?.window;
    if (!w) return;
    let dlg = document.getElementById("win-dialog");
    if (!dlg) {
      dlg = document.createElement("dialog");
      dlg.id = "win-dialog";
      dlg.className = "op-dialog win-dialog";
      document.body.appendChild(dlg);
    }
    const span = /^\s*(\d{1,2})\s*-\s*(\d{1,2})\s*$/.exec(w.winter_months || "");
    const from = span ? Number(span[1]) : 11, to = span ? Number(span[2]) : 3;
    const seasonal = w.floor_winter != null || w.target_winter != null;
    const monthName = new Intl.DateTimeFormat(locale(), { month: "long" });
    const months = (sel) => Array.from({ length: 12 }, (_, i) =>
      `<option value="${i + 1}"${i + 1 === sel ? " selected" : ""}>${esc(monthName.format(new Date(2024, i, 1)))}</option>`).join("");
    const pct = (id, value, min, max) => `<input id="${id}" type="number" inputmode="numeric" min="${min}" max="${max}" step="1" value="${value}" required>`;
    dlg.innerHTML = `<form method="dialog">
      <h3>${T("winTitle")}</h3>
      <p class="sub">${T("winHint")}</p>
      <fieldset><legend id="win-main-label"></legend>
        <label><span>${T("winFloor")}</span><span class="win-in">${pct("win-floor", w.floor, 0, 50)} %</span></label>
        <label><span>${T("winTarget")}</span><span class="win-in">${pct("win-target", w.target, 50, 100)} %</span></label>
      </fieldset>
      <label class="win-check"><input id="win-seasonal" type="checkbox"${seasonal ? " checked" : ""}> ${T("winSeasonal")}</label>
      <fieldset id="win-winter"><legend>${T("quarterWinter")}</legend>
        <label><span>${T("winFloor")}</span><span class="win-in">${pct("win-floor-w", w.floor_winter ?? Math.min(50, w.floor + 5), 0, 50)} %</span></label>
        <label><span>${T("winTarget")}</span><span class="win-in">${pct("win-target-w", w.target_winter ?? Math.min(100, w.target + 5), 50, 100)} %</span></label>
        <label><span>${T("winFrom")}</span><select id="win-from">${months(from)}</select></label>
        <label><span>${T("winTo")}</span><select id="win-to">${months(to)}</select></label>
      </fieldset>
      ${w.car_available ? `<label class="win-check"><input id="win-to-car" type="checkbox"${w.to_car ? " checked" : ""}> ${T("winToCar")}</label>
      <p class="sub win-note">${T("winToCarHint")}</p>` : ""}
      <div class="op-actions">
        <span style="flex:1"></span>
        <button class="btn" value="cancel" formnovalidate>${T("opCancel")}</button>
        <button class="btn primary" value="save">${T("opSave")}</button>
      </div></form>`;
    const box = dlg.querySelector("#win-seasonal"), winter = dlg.querySelector("#win-winter");
    const sync = () => {
      winter.hidden = !box.checked;
      winter.disabled = !box.checked;
      dlg.querySelector("#win-main-label").textContent = T(box.checked ? "quarterSummer" : "winAllYear");
    };
    box.onchange = sync;
    sync();
    const val = (id) => Number(dlg.querySelector(id).value);
    dlg.onclose = async () => {
      if (dlg.returnValue !== "save") return;
      const body = { floor: val("#win-floor"), target: val("#win-target"), floor_winter: null, target_winter: null,
        winter_months: w.winter_months, to_car: dlg.querySelector("#win-to-car")?.checked ?? !!w.to_car };
      if (box.checked) {
        body.floor_winter = val("#win-floor-w");
        body.target_winter = val("#win-target-w");
        // Eine Liste wie "12,1,2" aus den Server-Einstellungen bleibt, solange die Monate nicht angefasst werden.
        if (span || val("#win-from") !== 11 || val("#win-to") !== 3) body.winter_months = `${val("#win-from")}-${val("#win-to")}`;
      }
      try {
        const r = await fetch("api/charge-window", { method: "PUT", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
        if (!r.ok) throw new Error("HTTP " + r.status);
        const saved = await r.json();
        if (saved.car === "failed") toast(T("winCarFailed"), true);
        else toast(saved.car === "set" ? T("winCarSet", { t: saved.car_target }) : T("winSaved"));
        await load();
        render();
      } catch (err) {
        toast(T("winFailed", { e: err.message }), true);
      }
    };
    dlg.returnValue = "";
    dlg.showModal();
  }
