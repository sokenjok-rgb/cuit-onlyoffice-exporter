// Runs in MAIN world inside every frame (v6.1).
// 1) Pumps requestAnimationFrame + temporarily spoofs document.hidden=false while pumpActive=true
//    so ONLYOFFICE renders full-speed even when the tab is in the background or behind other apps!
// 2) Exposes safe ONLYOFFICE internal Asc/DE/PE helpers & diagnostics via window.postMessage.
(function () {
  'use strict';
  if (window.__SLIDE_BRIDGE_V61__) return;
  window.__SLIDE_BRIDGE_V61__ = true;

  const nativeRAF = window.requestAnimationFrame.bind(window);
  const nativeCAF = window.cancelAnimationFrame.bind(window);
  const hiddenDesc = Object.getOwnPropertyDescriptor(Document.prototype, 'hidden');
  const visDesc = Object.getOwnPropertyDescriptor(Document.prototype, 'visibilityState');

  let pumpActive = false;
  let nextFakeId = 2000000;
  const pendingRAF = new Map();

  function isReallyHidden() {
    try {
      if (hiddenDesc && typeof hiddenDesc.get === 'function') {
        return !!hiddenDesc.get.call(document);
      }
    } catch (_) {}
    return false;
  }

  // Temporarily keep ONLYOFFICE believing tab is visible ONLY while active background scan runs
  try {
    if (hiddenDesc && hiddenDesc.configurable) {
      Object.defineProperty(document, 'hidden', {
        configurable: true,
        get() { return pumpActive ? false : isReallyHidden(); }
      });
    }
    if (visDesc && visDesc.configurable) {
      Object.defineProperty(document, 'visibilityState', {
        configurable: true,
        get() {
          if (pumpActive) return 'visible';
          return (visDesc && typeof visDesc.get === 'function') ? visDesc.get.call(document) : 'visible';
        }
      });
    }
  } catch (_) {}

  window.requestAnimationFrame = function (cb) {
    if (!pumpActive || !isReallyHidden()) {
      return nativeRAF(cb);
    }
    const id = nextFakeId++;
    pendingRAF.set(id, cb);
    return id;
  };

  window.cancelAnimationFrame = function (id) {
    if (pendingRAF.has(id)) {
      pendingRAF.delete(id);
      return;
    }
    return nativeCAF(id);
  };

  function flushBackgroundRAF() {
    if (pendingRAF.size === 0) return;
    const batch = Array.from(pendingRAF.entries());
    pendingRAF.clear();
    const now = performance.now();
    for (const [, cb] of batch) {
      try { cb(now); } catch (_) {}
    }
  }

  function getEditorApi() {
    if (window.Asc && window.Asc.editor) return window.Asc.editor;
    if (window.DE && window.DE.editor) return window.DE.editor;
    if (window.PE && window.PE.editor) return window.PE.editor;
    return null;
  }

  function listAscNavMethods() {
    const api = getEditorApi();
    if (!api) return [];
    const found = [];
    try {
      const seen = new Set();
      let obj = api;
      for (let depth = 0; obj && depth < 3; depth++) {
        for (const k of Object.getOwnPropertyNames(obj)) {
          if (seen.has(k)) continue;
          seen.add(k);
          if (/(page|slide|next|goto)/i.test(k) && typeof api[k] === 'function') {
            found.push(k);
          }
        }
        obj = Object.getPrototypeOf(obj);
      }
    } catch (_) {}
    return found.slice(0, 24);
  }

  function tryAscJump(targetPage, zeroBased) {
    try {
      const api = getEditorApi();
      if (!api) return null;
      // Presentations: asc_goToSlide is 0-based
      if (typeof api.asc_goToSlide === 'function') {
        api.asc_goToSlide(Math.max(0, targetPage - 1));
        return 'asc_goToSlide';
      }
      // Documents / PDF: try GoToPage (0-based or 1-based depending on caller flag)
      const arg = zeroBased ? Math.max(0, targetPage - 1) : targetPage;
      if (typeof api.asc_GoToPage === 'function') {
        api.asc_GoToPage(arg);
        return zeroBased ? 'asc_GoToPage(0b)' : 'asc_GoToPage(1b)';
      }
      if (typeof api.asc_goToPage === 'function') {
        api.asc_goToPage(arg);
        return zeroBased ? 'asc_goToPage(0b)' : 'asc_goToPage(1b)';
      }
    } catch (_) {}
    return null;
  }

  function tryAscNext() {
    try {
      const api = getEditorApi();
      if (!api) return null;
      if (typeof api.asc_moveToNextSlide === 'function') {
        api.asc_moveToNextSlide();
        return 'asc_moveToNextSlide';
      }
      if (typeof api.asc_GoToNextPage === 'function') {
        api.asc_GoToNextPage();
        return 'asc_GoToNextPage';
      }
      if (typeof api.asc_goToNextPage === 'function') {
        api.asc_goToNextPage();
        return 'asc_goToNextPage';
      }
    } catch (_) {}
    return null;
  }

  function readAscInfo() {
    try {
      const api = getEditorApi();
      if (!api) return null;
      let cur = null, total = null;
      if (typeof api.asc_getSlidesCount === 'function') total = api.asc_getSlidesCount();
      if (typeof api.asc_getCurrentSlideIndex === 'function') {
        const idx = api.asc_getCurrentSlideIndex();
        if (typeof idx === 'number' && idx >= 0) cur = idx + 1;
      }
      if (total == null && typeof api.asc_getPagesCount === 'function') total = api.asc_getPagesCount();
      if (total == null && typeof api.asc_GetPagesCount === 'function') total = api.asc_GetPagesCount();
      if (cur != null || total != null) return { current: cur, total: total };
    } catch (_) {}
    return null;
  }

  window.addEventListener('message', (ev) => {
    if (ev.source !== window || !ev.data || ev.data.__slideBridge !== 'v61_req') return;
    const { id, action, targetPage, zeroBased } = ev.data;
    let result = null;
    if (action === 'set_pump') {
      pumpActive = !!ev.data.enabled;
      if (!pumpActive) flushBackgroundRAF();
      result = { pumpActive, reallyHidden: isReallyHidden() };
    } else if (action === 'pump_tick') {
      if (pumpActive && isReallyHidden()) flushBackgroundRAF();
      return;
    } else if (action === 'asc_jump') {
      result = { method: tryAscJump(targetPage, !!zeroBased) };
    } else if (action === 'asc_next') {
      result = { method: tryAscNext() };
    } else if (action === 'asc_info') {
      result = readAscInfo();
    } else if (action === 'asc_diag') {
      result = {
        hasApi: !!getEditorApi(),
        methods: listAscNavMethods(),
        info: readAscInfo(),
        reallyHidden: isReallyHidden()
      };
    }
    window.postMessage({ __slideBridge: 'v61_res', id, result }, '*');
  });
})();
