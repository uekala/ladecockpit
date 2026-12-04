  // --- Bild des Autos -----------------------------------------------------------------------------
  const carPic = (car, extraCls = "") => `<div class="car-pic ${extraCls}">
      <img src="${esc(car.url)}" alt="${esc(car.name)}" decoding="async" referrerpolicy="no-referrer">
      <span class="car-miss"><svg viewBox="0 0 34 20" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"><path d="M3 14h28M5 14c0-3 1-5 4-6l4-3c2-1 4-1 6-1h2c3 0 5 1 7 3l3 3c2 0 3 1 3 4"/><circle cx="10" cy="15" r="2.5"/><circle cx="25" cy="15" r="2.5"/></svg><span>${T("carLoadFailed")}</span><button type="button" class="car-retry">${T("carRetry")}</button></span>
    </div>`;


  function carPanelBody() {
    const ed = state.car;
    if (ed) return carEditorBody(ed);
    const car = state.data.car;
    const l = car.labels || {};
    return `<div class="car-head">
        <div class="car-text">
          <h2 id="h-car">${esc(car.name)}</h2>
          <p class="sub">${esc([l.generation, l.paint, l.wheel].filter(Boolean).join(" · "))}</p>
        </div>
        ${state.preview ? "" : `<div class="car-actions"><button class="btn" id="btn-car-edit" type="button">${T("carEdit")}</button></div>`}
      </div>
      ${carPic(car)}`;
  }

  function carEditorBody(ed) {
    const gen = ed.catalog.find((g) => g.key === ed.choice.generation) || ed.catalog[0];
    const trim = gen.trims.find((t) => t.key === ed.choice.trim) || gen.trims[0];
    const wheel = trim.wheels.find((w) => w.code === ed.choice.wheel) || trim.wheels[0];
    const opt = (value, label, current) => `<option value="${esc(value)}"${value === current ? " selected" : ""}>${esc(label)}</option>`;
    const select = (name, label, items, current) => `<label>${label}
        <select name="${name}"${items.length < 2 ? " disabled" : ""}>${items.map(([v, l]) => opt(v, l, current)).join("")}</select>
      </label>`;
    return `<div class="car-head">
        <div class="car-text">
          <h2 id="h-car">${esc(ed.view.name)}</h2>
          <p class="sub">${esc([ed.view.labels.paint, ed.view.labels.wheel].join(" · "))}</p>
          ${ed.auto ? "" : `<div><button class="link-btn" id="btn-car-reset" type="button">${T("carReset")}</button></div>`}
        </div>
        <div class="car-actions">
          <button class="btn primary" id="btn-car-save" type="button">${T("save")}</button>
          <button class="btn" id="btn-car-cancel" type="button">${T("cancel")}</button>
        </div>
      </div>
      ${carPic(ed.view, "")}
      <form class="car-form" id="car-form">
        ${select("generation", T("carModel"), ed.catalog.map((g) => [g.key, g.label]), gen.key)}
        ${select("trim", T("carTrim"), gen.trims.map((t) => [t.key, t.label]), trim.key)}
        ${select("wheel", T("carWheels"), trim.wheels.map((w) => [w.code, w.label]), wheel.code)}
        ${select("paint", T("carPaint"), wheel.paints.map((p) => [p.code, p.label]), ed.choice.paint)}
        ${select("view", T("carView"), gen.views.map((v) => [v.key, v.label]), ed.choice.view)}
      </form>
      <div class="car-note">${ed.auto ? `<p class="sub">${T("carAuto")}</p>` : ""}<p class="sub">${T("carSource")}</p>${state.data.setup?.ha_configured ? `<p class="sub">${T("carHa")}</p>` : ""}</div>`;
  }

  function renderCar() {
    const panel = $("#car-panel");
    if (!panel) return;
    panel.innerHTML = carPanelBody();
    bindCar();
  }

  function bindCar() {
    document.querySelectorAll(".car-pic img").forEach((img) => {
      const pic = img.closest(".car-pic");
      img.onerror = () => { pic.classList.remove("loading"); pic.classList.add("broken"); };
      img.onload = () => pic.classList.remove("loading", "broken");
      const retry = pic.querySelector(".car-retry");
      if (retry) retry.onclick = () => {
        pic.classList.remove("broken"); pic.classList.add("loading");
        // Dieselbe Adresse neu anfordern; ein fehlgeschlagener Abruf liegt nicht im Cache.
        const src = img.getAttribute("src"); img.removeAttribute("src"); requestAnimationFrame(() => { img.src = src; });
      };
    });
    const edit = $("#btn-car-edit");
    if (edit) edit.onclick = async () => {
      try {
        const r = await fetch("api/car", { cache: "no-store" });
        if (!r.ok) throw new Error("HTTP " + r.status);
        const car = await r.json();
        state.car = { catalog: car.catalog, choice: car.choice, view: car, auto: car.auto };
        renderCar();
        $("#car-form select")?.focus();
      } catch (e) { toast(e.message, true); }
    };
    const form = $("#car-form");
    if (form) form.onchange = async (e) => {
      const ed = state.car;
      const choice = Object.fromEntries(new FormData(form).entries());
      // Ein neues Modell oder eine neue Ausstattung: den Server wieder passende Felgen und Lack wählen lassen.
      if (e.target.name === "generation") { delete choice.trim; delete choice.wheel; delete choice.view; }
      if (e.target.name === "trim") delete choice.wheel;
      $("#car-panel .car-pic")?.classList.add("loading");
      try {
        const res = await post("api/car/preview", choice);
        if (state.car !== ed) return;  // closed meanwhile
        ed.choice = res.choice;
        ed.view = res;
        renderCar();
      } catch (err) { toast(err.message, true); }
    };
    const save = $("#btn-car-save");
    if (save) save.onclick = async () => {
      try {
        const res = await fetch("api/car", { method: "PUT", headers: { "Content-Type": "application/json" }, body: JSON.stringify(state.car.choice) });
        if (!res.ok) throw new Error("HTTP " + res.status);
        state.car = null;
        toast(T("carSaved"));
        await load();
      } catch (e) { toast(e.message, true); }
    };
    const cancel = $("#btn-car-cancel");
    if (cancel) cancel.onclick = () => { state.car = null; renderCar(); };
    const reset = $("#btn-car-reset");
    if (reset) reset.onclick = async () => {
      try {
        const res = await fetch("api/car", { method: "DELETE" });
        if (!res.ok) throw new Error("HTTP " + res.status);
        state.car = null;
        await load();
      } catch (e) { toast(e.message, true); }
    };
  }

