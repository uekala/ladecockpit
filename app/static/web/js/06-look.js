  // --- Design: klassisch oder dynamisch -----------------------------------------------------------
  // Zwei Stylesheets auf demselben Markup; das nicht genutzte wird abgeschaltet. Das dynamische Design fügt
  // ein paar eigene Teile hinzu (den Akkuring, Anzeigen, Bewegung – siehe „Dynamisches Design“ unten).
  // Gewählt in der Fußzeile und in Ladecockpit gespeichert, damit jedes Gerät dasselbe zeigt. Der Browser
  // merkt es sich zusätzlich, nur damit beim Laden der Seite nicht kurz das andere Design aufblitzt.
  let look = document.documentElement.dataset.look === "dynamic" ? "dynamic" : "classic";
  const dynamic = () => look === "dynamic";
  const themeMetas = [...document.querySelectorAll('meta[name="theme-color"]')].map((m) => [m, m.content]);

  function applyLook(next) {
    const was = look;
    look = next === "dynamic" || next === "modern" ? "dynamic" : "classic";
    $("#look-dynamic").media = dynamic() ? "all" : "not all";
    $("#look-classic").media = dynamic() ? "not all" : "all";
    document.documentElement.dataset.look = look;
    themeMetas.forEach(([m, c]) => (m.content = dynamic() ? "#04060b" : c));  // always dark
    if (look !== was) dyn.intro = true;
    try { localStorage.setItem("ladecockpit-look", look); } catch { /* private mode */ }
  }

  document.addEventListener("click", async (e) => {
    const btn = e.target.closest(".look-pick [data-look]");
    if (!btn || btn.dataset.look === look) return;
    const before = look;
    applyLook(btn.dataset.look);
    if (state.data) { state.data.look = look; render(); }
    if (state.preview) return;
    try {
      const r = await fetch("api/look", { method: "PUT", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ look }) });
      if (!r.ok) throw new Error("HTTP " + r.status);
    } catch (err) {
      toast(T("lookFailed", { e: err.message }), true);
      applyLook(before);
      if (state.data) { state.data.look = look; render(); }
    }
  });

