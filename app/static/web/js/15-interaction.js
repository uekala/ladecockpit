  // --- Interaction ---------------------------------------------------------------------------------
  function bindTooltips() {
    const tt = $("#tt");
    const show = (el, x, y) => {
      tt.textContent = el.dataset.tip;
      tt.hidden = false;
      const w = tt.offsetWidth, h = tt.offsetHeight;
      tt.style.left = Math.min(window.innerWidth - w - 8, Math.max(8, x + 12)) + "px";
      tt.style.top = (y - h - 12 < 8 ? y + 16 : y - h - 12) + "px";
    };
    document.querySelectorAll("[data-tip]").forEach((el) => {
      el.addEventListener("pointermove", (e) => show(el, e.clientX, e.clientY));
      el.addEventListener("pointerleave", () => (tt.hidden = true));
      el.addEventListener("focus", () => {
        const r = el.getBoundingClientRect();
        show(el, r.left + r.width / 2, r.top);
      });
      el.addEventListener("blur", () => (tt.hidden = true));
    });
  }

  function bindActions() {
    const syncBtn = $("#btn-sync");
    if (syncBtn) syncBtn.onclick = async () => {
      if (state.busy) return;
      state.busy = true;
      syncBtn.disabled = true;
      syncBtn.textContent = T("syncing");
      try {
        const res = await post("api/sync/now");
        toast(res.new ? T("toastSynced", { n: res.new }) : T("toastNothing"));
        await load();
      } catch (e) {
        toast(T("toastFailed", { e: e.message }), true);
        syncBtn.disabled = false;
        syncBtn.textContent = T("syncNow");
      } finally {
        state.busy = false;
      }
    };
    const form = $("#code-form");
    if (form) form.onsubmit = async (e) => {
      e.preventDefault();
      const value = $("#code-input").value.trim();
      if (!value) return;
      try {
        await post("auth/code", { value });
        toast(T("toastConnected"));
        setTimeout(load, 4000);
      } catch (err) {
        toast(err.message, true);
      }
    };
    const recheck = $("#btn-recheck");
    if (recheck) recheck.onclick = async () => {
      recheck.disabled = true;
      try { await load(); toast(T("rechecked")); } catch (e) { toast(e.message, true); recheck.disabled = false; }
    };
    const stepSync = $("#btn-sync-step");
    if (stepSync) stepSync.onclick = () => $("#btn-sync")?.click();
    document.querySelectorAll("[data-radar-site]").forEach((b) => {
      b.onclick = () => { state.radarSite = b.dataset.radarSite || null; render(); $("#radar-panel")?.querySelector("[aria-pressed=true]")?.focus(); };
    });
    document.querySelectorAll("[data-hist]").forEach((b) => {
      b.onclick = () => { state.histMode = b.dataset.hist; render(); document.querySelector(`[data-hist="${b.dataset.hist}"]`)?.focus(); };
    });
    document.querySelectorAll("[data-stat-range]").forEach((b) => {
      b.onclick = () => { state.statRange = b.dataset.statRange || "all"; render(); document.querySelector(`[data-stat-range="${state.statRange}"]`)?.focus(); };
    });
    document.querySelectorAll("[data-go]").forEach((b) => {
      b.onclick = () => goTo(b.dataset.go, b.dataset.go === "radar" ? b.dataset.site || null : undefined);
    });
    const setupDetails = $("#setup-details");
    if (setupDetails) setupDetails.ontoggle = () => { state.setupOpen = setupDetails.open; };
    const copyBtn = $("#btn-copy-uri");
    if (copyBtn) copyBtn.onclick = async () => {
      const text = $("#redirect-uri").textContent;
      try {
        await navigator.clipboard.writeText(text);
        copyBtn.textContent = T("copied");
        setTimeout(() => { copyBtn.textContent = T("copy"); }, 2500);
      } catch {
        // Kein Zugriff auf die Zwischenablage (z. B. in der Home-Assistant-App): stattdessen die Adresse markieren.
        const range = document.createRange();
        range.selectNodeContents($("#redirect-uri"));
        const sel = window.getSelection();
        sel.removeAllRanges();
        sel.addRange(range);
        toast(T("copyFailed"), true);
      }
    };
    const restoreBtn = $("#btn-restore");
    const restoreFile = $("#restore-file");
    if (restoreBtn && restoreFile) {
      let chosen = null;
      let disarm;
      const reset = () => { chosen = null; restoreFile.value = ""; restoreBtn.disabled = false; restoreBtn.textContent = T("backupRestore"); };
      restoreFile.onchange = () => {
        chosen = restoreFile.files[0] || null;
        if (!chosen) return;
        restoreBtn.textContent = T("backupConfirm", { name: chosen.name });
        clearTimeout(disarm);
        disarm = setTimeout(reset, 10000);
      };
      restoreBtn.onclick = async () => {
        if (!chosen) { restoreFile.click(); return; }
        clearTimeout(disarm);
        const file = chosen;
        restoreBtn.disabled = true;
        restoreBtn.textContent = T("backupRunning");
        try {
          const r = await fetch("api/restore", { method: "POST", headers: { "Content-Type": "application/zip" }, body: file });
          if (!r.ok) throw new Error(await errorText(r));
          const res = await r.json();
          toast(T("backupDone", { n: res.sessions, inv: res.invoices }));
          await load();
        } catch (e) {
          toast(T("backupFailed", { e: e.message }), true);
          reset();
        }
      };
    }
    const importBtn = $("#btn-import");
    const importFile = $("#import-file");
    if (importBtn && importFile) {
      importBtn.onclick = () => importFile.click();
      importFile.onchange = async () => {
        const file = importFile.files[0];
        if (!file) return;
        importBtn.disabled = true;
        importBtn.textContent = T("importRunning");
        try {
          const r = await fetch("api/import/invoice", { method: "POST", headers: { "Content-Type": "application/pdf" }, body: file });
          if (!r.ok) throw new Error(await errorText(r));
          const res = await r.json();
          toast(T(res.new ? "importDone" : "importAgain", { provider: res.provider, site: res.site, kwh: num(res.kwh, 1), cost: money(res.total) }));
          await load();
        } catch (e) {
          toast(T("importFailed", { e: e.message }), true);
        } finally {
          importFile.value = "";
          importBtn.disabled = false;
          importBtn.textContent = T("importInvoice");
        }
      };
    }
    const logout = $("#btn-logout");
    if (logout) logout.onclick = async () => {
      if (logout.dataset.armed !== "1") {
        logout.dataset.armed = "1";
        logout.textContent = T("confirmDisconnect");
        setTimeout(() => { logout.dataset.armed = ""; logout.textContent = T("disconnect"); }, 4000);
        return;
      }
      try { await post("auth/logout"); toast(T("toastDisconnected")); load(); } catch (e) { toast(e.message, true); }
    };
  }

  load().then(() => {
    if (new URLSearchParams(location.search).get("connected")) {
      toast(T("toastConnected"));
      history.replaceState(null, "", location.pathname);
    }
  }).finally(() => {
    // Erst nach dem ersten Stand planen: Er sagt, ob das Auto gerade lädt.
    lastLoad = Date.now();
    refreshTimer = setTimeout(refresh, refreshMs());
  });
  // Neu laden im Takt, den der Server vorgibt (status.refresh: 10 s, während das Auto lädt, sonst 30 s).
  // Kommt der Tab wieder nach vorn oder das Netz zurück, sofort, wenn der letzte Stand älter als ein Takt ist.
  let lastLoad = Date.now(), refreshTimer = null, refreshing = false;
  const refreshMs = () => (state.data?.status?.refresh || (state.data?.status?.charging ? 10 : 30)) * 1000;
  async function refresh() {
    clearTimeout(refreshTimer);
    if (!refreshing && !state.preview && !document.hidden && !state.car && !pdfView) {
      refreshing = true;
      try { await load(); lastLoad = Date.now(); } catch { /* shown on the next try */ } finally { refreshing = false; }
    }
    refreshTimer = setTimeout(refresh, refreshMs());
  }
  const catchUp = () => { if (!document.hidden && Date.now() - lastLoad >= refreshMs()) refresh(); };
  document.addEventListener("visibilitychange", catchUp);
  window.addEventListener("online", catchUp);
