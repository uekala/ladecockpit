  // --- Zuklappen ----------------------------------------------------------------------------------
  // Die Seite ist lang. Bereiche, die man selten braucht, sind zu, bis man sie öffnet; jeder Bereich hier lässt
  // sich auf- und zuklappen, und der Browser merkt sich die Wahl. Die Sprungleiste und die Tipps öffnen ihr Ziel.
  const FOLDABLE = ["h-list", "h-unplug", "h-preheat", "h-standby", "h-health", "h-climate", "h-season", "h-records", "h-year", "h-driving", "h-yoy", "h-mp", "h-ex", "h-rec", "h-ops"];
  const FOLDED_FIRST = ["h-health", "h-climate", "h-season", "h-records", "h-driving", "h-yoy", "h-rec"];
  const FOLD_KEY = "ladecockpit-fold";
  function foldChoices() {
    try { return JSON.parse(localStorage.getItem(FOLD_KEY)) || {}; } catch { return {}; }
  }
  function foldOpen(id) {
    const choice = foldChoices()[id];
    return typeof choice === "boolean" ? choice : !FOLDED_FIRST.includes(id);
  }
  function setFold(id, open) {
    const choices = foldChoices();
    choices[id] = open;
    try { localStorage.setItem(FOLD_KEY, JSON.stringify(choices)); } catch { /* ohne Speicher gilt die Wahl bis zum nächsten Neuladen */ }
    const h = document.getElementById(id);
    const section = h?.closest("section");
    if (!section) return;
    section.classList.toggle("folded", !open);
    h.querySelector(".fold-btn")?.setAttribute("aria-expanded", String(open));
  }
  function applyFolds() {
    FOLDABLE.forEach((id) => {
      const h = document.getElementById(id);
      const section = h?.closest("section");
      if (!section || h.querySelector(".fold-btn")) return;
      [...section.children].find((c) => c.contains(h))?.classList.add("fold-head");
      const open = foldOpen(id);
      h.innerHTML = `<button type="button" class="fold-btn" data-fold="${id}" aria-expanded="${open}">`
        + `<span>${h.innerHTML}</span><svg class="fold-chev" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 9l6 6 6-6"/></svg></button>`;
      section.classList.add("foldable");
      section.classList.toggle("folded", !open);
    });
  }
  // Ziel der Sprungleiste oder eines Tipps: zugeklappt? Dann öffnen, bevor gescrollt wird.
  function unfold(el) {
    const id = el?.closest("section")?.querySelector(".fold-btn")?.dataset.fold;
    if (id && !foldOpen(id)) setFold(id, true);
  }
  document.addEventListener("click", (event) => {
    const btn = event.target.closest?.(".fold-btn");
    if (btn) setFold(btn.dataset.fold, btn.getAttribute("aria-expanded") !== "true");
  });

