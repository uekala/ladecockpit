  // --- Formatting ----------------------------------------------------------------------
  const locale = () => state.data?.locale || (lang() === "de" ? "de-DE" : "en-US");
  const nfCache = {};
  const nf = (d) => (nfCache[locale() + d] ||= new Intl.NumberFormat(locale(), { minimumFractionDigits: d, maximumFractionDigits: d }));
  // Ladefenster unter der Akkuanzeige, mit Jahreszeit, wenn ein Winterfenster eingestellt ist.
  const windowLabel = (s, a, b) => {
    const base = T(s.target_source === "car" ? "windowTextCar" : "windowText", { a, b });
    return s.season ? `${T(s.season === "winter" ? "quarterWinter" : "quarterSummer")}: ${base}` : base;
  };
  const num = (v, d = 1) => (v == null || Number.isNaN(v) ? "–" : nf(d).format(v));
  const cfCache = {};
  const money = (v, d = 2) => {
    if (v == null || Number.isNaN(v)) return "–";
    const key = locale() + (state.data?.currency || "EUR") + d;
    cfCache[key] ||= new Intl.NumberFormat(locale(), { style: "currency", currency: state.data?.currency || "EUR", minimumFractionDigits: d, maximumFractionDigits: d });
    return cfCache[key].format(v);
  };
  const ppk = (v) => (v == null ? "–" : money(v) + "/kWh");
  const unit = () => state.data?.distance_unit || "km";
  const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const sessionsText = (n) => (n === 1 ? T("oneSession") : T("nSessions", { n }));
  const stationsText = (n) => (n === 1 ? T("oneStation") : T("nStations", { n }));

  function fmtDate(iso, opts) {
    if (!iso) return "–";
    return new Intl.DateTimeFormat(locale(), { timeZone: state.data?.tz || undefined, ...opts }).format(new Date(iso));
  }
  const dShort = (iso) => fmtDate(iso, { weekday: "short", day: "2-digit", month: "2-digit" });
  const tShort = (iso) => fmtDate(iso, { hour: "2-digit", minute: "2-digit" });

  function relTime(iso) {
    if (!iso) return T("unknown");
    const diff = (Date.now() - new Date(iso).getTime()) / 60000;
    if (diff < 0) {
      const m = -diff;
      if (m < 60) return T("inMin", { n: Math.round(m) });
      if (m < 60 * 36) return T("inH", { n: Math.round(m / 60) });
      return T("onDate", { d: dShort(iso) });
    }
    if (diff < 2) return T("justNow");
    if (diff < 60) return T("minAgo", { n: Math.round(diff) });
    if (diff < 60 * 24) return T("hAgo", { n: Math.round(diff / 60) });
    if (diff < 60 * 48) return T("yesterday", { t: tShort(iso) });
    return `${dShort(iso)} ${tShort(iso)}`;
  }

