  // --- Icons ------------------------------------------------------------------------------
  const ico = {
    clock: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>',
    pin: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 21s-7-6.2-7-11.5A7 7 0 0 1 19 9.5C19 14.8 12 21 12 21z"/><circle cx="12" cy="9.5" r="2.5"/></svg>',
    plug: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M9 2v6M15 2v6M6 8h12v3a6 6 0 0 1-12 0V8zM12 17v5"/></svg>',
    tag: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M20.6 13.4 13.4 20.6a2 2 0 0 1-2.8 0L3 13V3h10l7.6 7.6a2 2 0 0 1 0 2.8z"/><circle cx="7.5" cy="7.5" r="1.5"/></svg>',
    bolt: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M13 2 4 14h7l-1 8 9-12h-7l1-8z"/></svg>',
  };
  const insightIcon = { slot: ico.clock, site: ico.pin, idle: ico.plug, reference: ico.tag, price: ico.tag, network: ico.bolt, speed: ico.bolt, unplug: ico.plug, unplug_live: ico.plug, preheat: ico.bolt, tomorrow: ico.clock, calendar: ico.pin, year: ico.tag, budget: ico.tag, nearby: ico.pin };
  const isMp = (x) => x && x.network === "multipass";
  const isDirect = (x) => x && x.network === "direct";
  const mpChip = (x) => (isMp(x) ? ` <span class="chip info" tabindex="0" data-tip="${esc(T("mpChipTip"))}">${T("mpChip")}</span>`
    : isDirect(x) && x.operator ? ` <span class="chip info" tabindex="0" data-tip="${esc(T("directChipTip", { provider: x.operator }))}">${esc(x.operator)}</span>` : "");
  // Eine MultiPass-Station unter ihrem Betreiber (aus dem Register oder dem Standortnamen), mit der Adresse
  // darunter; Supercharger behalten ihren Standortnamen.
  const siteName = (x) => (isMp(x) && x.operator ? x.operator : x.site);
  function siteWhere(x) {
    if (!isMp(x)) return "";
    const where = x.address || (x.operator ? x.site : "");
    return where && where !== siteName(x) ? where : "";
  }
  const whereSub = (x) => (siteWhere(x) ? `<span class="when-sub">${esc(siteWhere(x))}</span>` : "");
  const siteHead = (d) => ((d.sites || []).some((x) => isMp(x) || isDirect(x)) ? T("thSiteAny") : T("thSite"));

