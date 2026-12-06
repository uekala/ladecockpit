  "use strict";

  const $ = (sel) => document.querySelector(sel);
  // car: der offene Editor des Autobilds – { catalog, choice, view }, solange er offen ist
  const state = { data: null, preview: false, busy: false, car: null, radarSite: null, histMode: "cost", statRange: "all" };

