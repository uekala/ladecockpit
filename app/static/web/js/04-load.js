  // --- Loading -------------------------------------------------------------------------------
  async function load() {
    try {
      const r = await fetch("api/dashboard", { cache: "no-store", headers: { Accept: "application/json" } });
      if (!r.ok) throw new Error("HTTP " + r.status);
      state.data = await r.json();
      state.preview = false;
      if (state.data.look && state.data.look !== look) applyLook(state.data.look);
    } catch (err) {
      const el = document.getElementById("preview-data");
      const raw = el && el.textContent.trim();
      if (raw) {
        state.data = JSON.parse(raw);
        state.preview = true;
      } else if (!state.data) {
        $("#content").innerHTML = `<div class="banner bad"><div><strong>${T("noService")}</strong> ${T("noServiceHint")} (${esc(err.message)})</div></div>`;
        return;
      }
    }
    render();
  }

  async function post(url, body) {
    const r = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: body ? JSON.stringify(body) : undefined,
    });
    let data = {};
    try { data = await r.json(); } catch { /* empty body */ }
    if (!r.ok) throw new Error(data.detail || "HTTP " + r.status);
    return data;
  }

  let toastTimer;
  // Meldungen bleiben so lange stehen, wie man zum Lesen braucht (3,6 bis 9 s). Fehler werden sofort vorgelesen.
  function toast(msg, bad) {
    const t = $("#toast");
    t.textContent = msg;
    t.classList.toggle("bad", !!bad);
    t.setAttribute("aria-live", bad ? "assertive" : "polite");
    t.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => (t.hidden = true), Math.min(9000, Math.max(3600, String(msg || "").length * 60)));
  }

