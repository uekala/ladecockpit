  // --- PDFs in der Home-Assistant-App -------------------------------------------------------------
  // Die Companion-Apps zeigen diese Seite in einer Web-Ansicht ohne PDF-Betrachter, und ein Link, der ein
  // neues Fenster öffnet, landet außerhalb der Anmeldung von Home Assistant. In der App öffnen PDF-Links
  // deshalb eine Ansicht mit den Seiten als Bilder, und Downloads werden hier geholt und der App als Datei
  // übergeben. In einem normalen Browser ändert sich nichts.
  const inHaApp = /\bHome Assistant\//.test(navigator.userAgent);
  let pdfView = null;  // { el, file }, solange die Ansicht offen ist

  function filenameOf(r, url) {
    const cd = r.headers.get("Content-Disposition") || "";
    const m = /filename\*=UTF-8''([^;]+)|filename="?([^";]+)"?/i.exec(cd);
    return m ? decodeURIComponent(m[1] || m[2]) : url.split("/").pop();
  }

  async function errorText(r) {
    try { return (await r.json()).detail || "HTTP " + r.status; } catch { return "HTTP " + r.status; }
  }

  async function downloadInApp(url) {
    try {
      const r = await fetch(url, { cache: "no-store" });
      if (!r.ok) throw new Error(await errorText(r));
      const href = URL.createObjectURL(await r.blob());
      const a = document.createElement("a");
      a.href = href;
      a.download = filenameOf(r, url);
      document.body.appendChild(a);
      a.click();
      a.remove();
      // Die App liest die Datei nach dem Klick von dieser Adresse, also eine Weile behalten.
      setTimeout(() => URL.revokeObjectURL(href), 120000);
      toast(T("dlStarted"));
    } catch (e) {
      toast(T("dlFailed", { e: e.message }), true);
    }
  }

  async function openPdfView(base, file, title) {
    if (pdfView) return;
    const el = document.createElement("div");
    el.className = "pdf-view";
    el.setAttribute("role", "dialog");
    el.setAttribute("aria-modal", "true");
    el.setAttribute("aria-label", title);
    el.innerHTML = `<div class="pdf-bar">
        <span class="pdf-title">${esc(title)}</span>
        <button class="btn" type="button" data-pdf="download">${T("pdfDownload")}</button>
        <button class="btn pdf-x" type="button" data-pdf="close" aria-label="${T("pdfClose")}" title="${T("pdfClose")}">×</button>
      </div>
      <div class="pdf-pages"><p class="pdf-msg">${T("pdfLoading")}</p></div>`;
    document.body.appendChild(el);
    document.body.style.overflow = "hidden";
    pdfView = { el, file };
    // Die Zurück-Geste der App schließt die Ansicht, statt Ladecockpit zu verlassen.
    history.pushState({ pdfView: true }, "");
    el.querySelector('[data-pdf="close"]').focus();
    const pages = el.querySelector(".pdf-pages");
    try {
      const r = await fetch(base + "/pages", { cache: "no-store" });
      if (!r.ok) throw new Error(await errorText(r));
      const n = (await r.json()).pages;
      if (pdfView?.el !== el) return;
      const label = (i) => esc(T("pdfPage", { n: i, m: n }));
      pages.innerHTML = `<p class="pdf-hint">${T("pdfZoom")}</p>` + Array.from({ length: n }, (_, i) => `<figure>
          <img src="${base}/page/${i + 1}.png" alt="${label(i + 1)}" loading="${i ? "lazy" : "eager"}" decoding="async">
          ${n > 1 ? `<figcaption>${label(i + 1)}</figcaption>` : ""}</figure>`).join("");
    } catch (e) {
      if (pdfView?.el === el) pages.innerHTML = `<p class="pdf-msg">${esc(T("pdfFailed", { e: e.message }))}</p>`;
    }
  }

  function closePdfView(fromHistory = false) {
    if (!pdfView) return;
    pdfView.el.remove();
    pdfView = null;
    document.body.style.overflow = "";
    if (!fromHistory && history.state?.pdfView) history.back();
  }

  document.addEventListener("click", (e) => {
    const opBtn = e.target.closest("[data-op-site]");
    if (opBtn) { openOperatorDialog(opBtn); return; }
    if (e.target.closest("[data-window-edit]")) { openWindowDialog(); return; }
    if (e.target.closest("[data-budget-edit]")) { openBudgetDialog(); return; }
    const nearBtn = e.target.closest("[data-nearby-refresh]");
    if (nearBtn) { refreshNearby(nearBtn); return; }
    const tripBtn = e.target.closest("[data-trip]");
    if (tripBtn) { tripAction(tripBtn.dataset.trip); return; }
    if (e.target.closest("[data-sentry-edit]")) { openSentryDialog(); return; }
    if (pdfView) {
      const act = e.target.closest("[data-pdf]")?.dataset.pdf;
      if (act === "close") closePdfView();
      else if (act === "download") downloadInApp(pdfView.file);
      else e.target.closest(".pdf-pages figure")?.classList.toggle("zoomed");
      return;
    }
    if (!inHaApp) return;
    const a = e.target.closest("a[data-view], a[data-download]");
    if (!a) return;
    e.preventDefault();
    if (a.hasAttribute("data-view")) openPdfView(a.dataset.view, a.getAttribute("href"), a.dataset.title || a.textContent.trim());
    else downloadInApp(a.getAttribute("href"));
  });
  document.addEventListener("keydown", (e) => { if (e.key === "Escape") closePdfView(); });
  window.addEventListener("popstate", () => closePdfView(true));

  function renderChips(d) {
    const chips = [];
    if (state.preview) chips.push(`<span class="chip warn">${T("preview")}</span>`);
    else if (d.mode === "demo") chips.push(`<span class="chip warn">${T("demoMode")}</span>`);
    else chips.push(`<span class="chip good">${T("live")}</span>`);
    const s = d.sync || {};
    if (s.burst) chips.push(`<span class="chip info pulse">${T("searching")}</span>`);
    else if (s.error) chips.push(`<span class="chip bad">${T("syncBroken")}</span>`);
    else if (s.last) chips.push(`<span class="chip plain">${esc(T("synced", { when: relTime(s.last) }))}</span>`);
    const dis = offline() || !d.setup?.tesla_connected ? "disabled" : "";
    $("#chips").innerHTML = chips.join("");
    $("#top-actions").innerHTML = `<button class="btn" id="btn-sync" ${dis} title="${dis ? T("connectFirst") : T("syncTitle")}">${T("syncNow")}</button>`;
  }

  function renderBanners(d) {
    const out = [];
    if (state.preview) out.push(`<div class="banner"><div>${T("previewBanner")}</div></div>`);
    const st = d.setup || {};
    if (st.tesla_auth_error) out.push(`<div class="banner bad"><div><strong>${T("authExpired")}</strong> ${esc(st.tesla_auth_error)}</div></div>`);
    if (d.sync?.error && !st.tesla_auth_error) out.push(`<div class="banner bad"><div><strong>${T("lastSyncFailed")}</strong> ${esc(d.sync.error)}</div></div>`);
    if (st.ha_configured && (st.entities || []).length && !st.ha_ok) out.push(`<div class="banner bad"><div><strong>${T("haDown")}</strong> ${esc(st.ha_error || T("haHint"))}</div></div>`);
    if ((st.missing_entities || []).length) out.push(`<div class="banner"><div><strong>${T("missingEntities")}</strong> <span class="mono">${esc(st.missing_entities.join(", "))}</span>. ${T("missingHint")}</div></div>`);
    $("#banners").innerHTML = out.join("");
    $("#banners").hidden = out.length === 0;
  }

  // Wie man die Tesla-App anlegt und sich anmeldet: genutzt von den Schritten und vom Demo-Bereich.
  function teslaGuide(st) {
    const kind = st.addon ? "Addon" : "Docker";
    return `<p class="sub">${T("setupGuideText")}</p>
        <ol class="steps">
          <li>${T("setupStep1")}</li>
          <li>${T("setupStep2")}
            <div style="display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin-top:6px">
              <span class="mono" id="redirect-uri" style="user-select:all;overflow-wrap:anywhere">${esc(st.redirect_uri || "")}</span>
              <button class="btn" id="btn-copy-uri" type="button">${T("copy")}</button>
            </div></li>
          <li>${T("setupStep3")}</li>
          <li>${T("setupStep4" + kind)}</li>
          <li>${T("setupStep5" + kind)}</li>
        </ol>
        <p class="sub">${T("setupCost")}</p>`;
  }
  function teslaConnect(st) {
    return `<p class="sub">${T("connectText")}</p>
      ${st.addon ? `<ol class="steps">
        <li>${T("addonStep1")}</li>
        <li>${T("addonStep2", { uri: esc(st.redirect_uri || "") })}</li>
        <li>${T("addonStep3")}</li>
      </ol>` : ""}
      <div><a class="btn primary" href="auth/login" target="${st.addon ? "_blank" : "_self"}" rel="noopener">${T("signIn")}</a></div>
      ${st.addon ? codeForm() : `<details>
        <summary>${T("redirectHelp")}</summary>
        <p class="sub" style="margin-bottom:10px">${T("redirectText")} <span class="mono">${esc(st.redirect_uri || "")}</span></p>
        ${codeForm()}
      </details>`}`;
  }

