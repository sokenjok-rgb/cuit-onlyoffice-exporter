// Runs in ISOLATED world inside all frames (v6.1).
// Top frame: reports exact human-readable courseware title.
// ONLYOFFICE viewer iframe:
//  - Locates main rendered <canvas>, auto-crops gray margins.
//  - Reads real DOM page number (supports "<input value='1 / 120'>", "<input value='1'> / 120", status bars & Asc API).
//  - Self-verifying adaptive flipper: next_button (below 1/120 box or attribute/icon match, unwrapping .btn-slot!)
//    -> page_input -> asc_next/asc_jump -> overlay_key -> overlay_wheel, locking onto the proven method!
//  - Unthrottled background timing driven by Service Worker 45ms PUMP_HEARTBEAT (zero 1000ms timer throttle!).
//  - Clean in-loop pause/resume (never leaves a zombie "继续后台扫描中..." state!).
(function () {
  'use strict';
  const MY_GEN = (window.__SLIDE_CONTENT_V65_GEN__ || 0) + 1;
  window.__SLIDE_CONTENT_V65_GEN__ = MY_GEN;

  const isTop = (window === window.top);
  let bridgeReqId = 1;
  const bridgePending = new Map();
  let heartbeatWaiters = [];

  window.addEventListener('message', (ev) => {
    if (ev.source !== window || !ev.data || ev.data.__slideBridge !== 'v61_res') return;
    const fn = bridgePending.get(ev.data.id);
    if (fn) {
      bridgePending.delete(ev.data.id);
      fn(ev.data.result);
    }
  });

  function callMainBridge(action, payload = {}) {
    return new Promise((resolve) => {
      const id = bridgeReqId++;
      const timer = setTimeout(() => {
        bridgePending.delete(id);
        resolve(null);
      }, 320);
      bridgePending.set(id, (res) => {
        clearTimeout(timer);
        resolve(res);
      });
      window.postMessage(Object.assign({ __slideBridge: 'v61_req', id, action }, payload), '*');
    });
  }

  function pumpTick() {
    window.postMessage({ __slideBridge: 'v61_req', action: 'pump_tick' }, '*');
  }

  // Resolves on WHICHEVER comes first: timer OR next Service Worker heartbeat (avoids 1000ms background tab throttling!)
  function waitTick(ms = 50) {
    return new Promise((resolve) => {
      let done = false;
      const finish = () => {
        if (done) return;
        done = true;
        clearTimeout(t);
        resolve();
      };
      const t = setTimeout(finish, ms);
      heartbeatWaiters.push(finish);
    });
  }

  function wakeHeartbeatWaiters() {
    if (!heartbeatWaiters.length) return;
    const list = heartbeatWaiters;
    heartbeatWaiters = [];
    for (const fn of list) {
      try { fn(); } catch (_) {}
    }
  }

  function extractTopTitle() {
    try {
      const candidates = document.querySelectorAll('span, div, p, h1, h2, h3, a, li');
      for (const el of candidates) {
        if (el.children.length > 2) continue;
        const txt = (el.textContent || '').trim();
        if (txt.length >= 3 && txt.length <= 120 && /\.(pdf|pptx?|docx?)$/i.test(txt)) {
          const clean = txt.replace(/^.*?>\s*/, '').replace(/\.(pdf|pptx?|docx?)$/i, '').trim();
          if (clean.length >= 2) return clean;
        }
      }
      const docT = (document.title || '').split(/\s*[-—|]\s*/)[0].trim();
      return docT || '未命名课件';
    } catch (_) {
      return '未命名课件';
    }
  }

  function findMainCanvas() {
    const canvases = Array.from(document.querySelectorAll('canvas'));
    let best = null;
    let bestScore = 0;

    const probe = document.createElement('canvas');
    probe.width = 16;
    probe.height = 16;
    const pctx = probe.getContext('2d', { willReadFrequently: true });

    for (const c of canvases) {
      if (c.width < 320 || c.height < 220) continue;
      const st = getComputedStyle(c);
      if (st.display === 'none' || st.visibility === 'hidden' || parseFloat(st.opacity || '1') < 0.1) continue;
      const rect = c.getBoundingClientRect();
      if (rect.width < 260 || rect.height < 180) continue;

      try {
        pctx.clearRect(0, 0, 16, 16);
        pctx.drawImage(c, 0, 0, 16, 16);
        const data = pctx.getImageData(0, 0, 16, 16).data;
        let opaque = 0;
        let lumSum = 0;
        for (let i = 0; i < data.length; i += 4) {
          if (data[i + 3] > 200) {
            opaque++;
            lumSum += data[i] + data[i + 1] + data[i + 2];
          }
        }
        if (opaque < 120 || lumSum < 500) continue;
      } catch (_) {
        continue;
      }

      let score = c.width * c.height;
      const cid = (c.id || '').toLowerCase();
      if (cid.includes('viewer') || cid.includes('ws-canvas')) score *= 1.5;
      if (cid.includes('overlay') || cid.includes('cursor')) score *= 0.2;
      if (score > bestScore) {
        bestScore = score;
        best = c;
      }
    }
    return best;
  }

  function findOverlayTarget(mainCanvas) {
    const ids = ['#id_viewer_overlay', '#editor_sdk', '#ws-canvas-overlay'];
    for (const sel of ids) {
      const el = document.querySelector(sel);
      if (el) {
        const r = el.getBoundingClientRect();
        if (r.width >= 200 && r.height >= 150) return el;
      }
    }
    if (mainCanvas) {
      const mr = mainCanvas.getBoundingClientRect();
      for (const c of document.querySelectorAll('canvas')) {
        if (c === mainCanvas) continue;
        const r = c.getBoundingClientRect();
        if (Math.abs(r.left - mr.left) < 20 && Math.abs(r.top - mr.top) < 20 &&
            Math.abs(r.width - mr.width) < 40 && Math.abs(r.height - mr.height) < 40) {
          return c;
        }
      }
      return mainCanvas.parentElement || mainCanvas;
    }
    return document.body;
  }

  // Read ONLYOFFICE current page, total pages, pageInput, AND pageBoxEl (toolbar box above |< < > >|)
  function readDomPageInfo() {
    let current = null;
    let total = null;
    let pageInput = null;
    let pageBoxEl = null;

    // 1) Scan visible <input> elements: handles BOTH "1 / 120" inside input AND "1" + sibling "/ 120"
    const inputs = Array.from(document.querySelectorAll('input'));
    for (const inp of inputs) {
      const st = getComputedStyle(inp);
      if (st.display === 'none' || st.visibility === 'hidden') continue;
      const rect = inp.getBoundingClientRect();
      if (rect.width < 12 || rect.height < 10) continue;
      const val = (inp.value || '').trim();

      // Pattern A: single input holding "1 / 120" (ONLYOFFICE 8.3.3 PDF viewer!)
      const mBoth = val.match(/^(\d{1,4})\s*\/\s*(\d{1,4})$/);
      if (mBoth) {
        const curN = parseInt(mBoth[1], 10);
        const totN = parseInt(mBoth[2], 10);
        if (totN >= 2 && curN >= 1 && curN <= totN) {
          current = curN;
          total = totN;
          pageInput = inp;
          pageBoxEl = inp;
          break;
        }
      }

      // Pattern B: numeric input "1" next to "/ 120" in parent/grandparent
      if (/^\d{1,4}$/.test(val)) {
        const p1 = (inp.parentElement && inp.parentElement.textContent) || '';
        const p2 = (inp.parentElement && inp.parentElement.parentElement && inp.parentElement.parentElement.textContent) || '';
        const m = (p1 + ' ' + p2).match(/\/\s*(\d{1,4})\b/);
        if (m) {
          const curN = parseInt(val, 10);
          const totN = parseInt(m[1], 10);
          if (totN >= 2 && curN >= 1 && curN <= totN) {
            current = curN;
            total = totN;
            pageInput = inp;
            pageBoxEl = inp.parentElement || inp;
            break;
          }
        }
      }
    }

    // 2) Scan visible text nodes (prefer top toolbar over bottom status bar!)
    if (total === null) {
      const nodes = document.querySelectorAll('span, div, label, button, p');
      let bestTop = Infinity;
      for (const el of nodes) {
        if (el.children.length > 3) continue;
        const t = (el.textContent || '').trim();
        if (!t || t.length > 42) continue;
        const m = t.match(/^(\d{1,4})\s*\/\s*(\d{1,4})$/) ||
                  t.match(/第\s*(\d+)\s*页\s*(?:共|\/)\s*(\d+)/) ||
                  t.match(/幻灯片\s*(\d+)\s*(?:共|\/|of)\s*(\d+)/i) ||
                  t.match(/Page\s*(\d+)\s*(?:of|\/)\s*(\d+)/i) ||
                  t.match(/Slide\s*(\d+)\s*(?:of|\/)\s*(\d+)/i);
        if (m) {
          const curN = parseInt(m[1], 10);
          const totN = parseInt(m[2], 10);
          if (totN >= 2 && curN >= 1 && curN <= totN) {
            const r = el.getBoundingClientRect();
            if (r.width >= 10 && r.height >= 8 && r.top < bestTop) {
              bestTop = r.top;
              current = curN;
              total = totN;
              pageBoxEl = el;
              const innerInp = el.querySelector('input') || (el.parentElement && el.parentElement.querySelector('input'));
              if (innerInp) pageInput = innerInp;
            }
          }
        }
      }
    }

    return { current, total, pageInput, pageBoxEl };
  }

  async function readFullPageInfo() {
    const dom = readDomPageInfo();
    if (dom.current !== null && dom.total !== null) return dom;
    const asc = await callMainBridge('asc_info');
    if (asc && (asc.total || asc.current)) {
      return {
        current: dom.current != null ? dom.current : asc.current,
        total: dom.total != null ? dom.total : asc.total,
        pageInput: dom.pageInput,
        pageBoxEl: dom.pageBoxEl
      };
    }
    return dom;
  }

  // Collect clickable leaf buttons without double-counting outer .btn-slot wrappers!
  function collectClickableButtons() {
    const raw = Array.from(document.querySelectorAll('button, [role="button"], a.btn, div.btn, span.btn, .btn-toolbar, [class*="btn-"]'));
    const out = [];
    for (const el of raw) {
      if (el.tagName !== 'BUTTON' && el.querySelector('button')) continue; // NEVER pick outer wrapper over inner <button>!
      const st = getComputedStyle(el);
      if (st.display === 'none' || st.visibility === 'hidden' || parseFloat(st.opacity || '1') < 0.05) continue;
      const r = el.getBoundingClientRect();
      if (r.width < 8 || r.height < 8) continue;
      const cx = r.left + r.width / 2;
      const cy = r.top + r.height / 2;
      const dupIdx = out.findIndex((o) => {
        const or = o.getBoundingClientRect();
        return Math.abs((or.left + or.width / 2) - cx) < 6 && Math.abs((or.top + or.height / 2) - cy) < 6;
      });
      if (dupIdx >= 0) {
        if (el.tagName === 'BUTTON' && out[dupIdx].tagName !== 'BUTTON') out[dupIdx] = el;
      } else {
        out.push(el);
      }
    }
    return out;
  }

  function unwrapButton(el) {
    if (!el) return null;
    if (el.tagName === 'BUTTON') return el;
    const inner = el.querySelector('button');
    if (inner) return inner;
    const parentBtn = el.closest && el.closest('button');
    if (parentBtn) return parentBtn;
    return el;
  }

  function findNextPageButton(pageInfo) {
    const buttons = collectClickableButtons();
    const boxEl = pageInfo && (pageInfo.pageBoxEl || pageInfo.pageInput);

    // 1) Geometry directly below the "1 / 120" toolbar box where ONLYOFFICE places |<  <  >  >|
    if (boxEl) {
      const pr = boxEl.getBoundingClientRect();
      if (pr.width >= 20 && pr.height >= 10) {
        const pickRow = (padL, padR) => {
          let near = buttons.filter((b) => {
            const r = b.getBoundingClientRect();
            const cx = r.left + r.width / 2;
            return r.width >= 10 && r.width <= 48 && r.height >= 10 && r.height <= 44 &&
                   r.top >= pr.bottom - 8 && r.top <= pr.bottom + 56 &&
                   cx >= pr.left - padL && cx <= pr.right + padR;
          });
          if (near.length < 2) {
            const rawIcons = Array.from(document.querySelectorAll('span, i, div, a, button, svg'));
            const iconHits = [];
            for (const el of rawIcons) {
              if (el.children.length > 2) continue;
              const r = el.getBoundingClientRect();
              const cx = r.left + r.width / 2;
              if (r.width < 10 || r.width > 42 || r.height < 10 || r.height > 40) continue;
              if (r.top < pr.bottom - 6 || r.top > pr.bottom + 52) continue;
              if (cx < pr.left - padL || cx > pr.right + padR) continue;
              const dup = iconHits.some((o) => {
                const or = o.getBoundingClientRect();
                return Math.abs((or.left + or.width / 2) - cx) < 8 && Math.abs((or.top + or.height / 2) - (r.top + r.height / 2)) < 8;
              });
              if (!dup) iconHits.push(unwrapButton(el));
            }
            if (iconHits.length >= 2) near = iconHits;
          }
          if (near.length < 2) return null;
          near.sort((a, b) => a.getBoundingClientRect().top - b.getBoundingClientRect().top);
          const rowTop = near[0].getBoundingClientRect().top;
          const row = near.filter((b) => Math.abs(b.getBoundingClientRect().top - rowTop) <= 12)
                          .sort((a, b) => a.getBoundingClientRect().left - b.getBoundingClientRect().left);
          if (row.length === 4) return { el: unwrapButton(row[2]), source: 'geo4', rowCount: 4 };
          if (row.length === 2) return { el: unwrapButton(row[1]), source: 'geo2', rowCount: 2 };
          return null;
        };
        const hit = pickRow(12, 12) || pickRow(36, 44);
        if (hit) return hit;
      }
    }

    // 2) Deep attribute + parent ID + child icon class matching (always returning inner <button>!)
    for (const b of buttons) {
      const childMeta = Array.from(b.querySelectorAll('span, i, svg')).map((c) => (c.id || '') + ' ' + (c.className && typeof c.className === 'string' ? c.className : '')).join(' ');
      const parentMeta = b.parentElement ? ((b.parentElement.id || '') + ' ' + (typeof b.parentElement.className === 'string' ? b.parentElement.className : '')) : '';
      const meta = [
        b.id, b.title, b.getAttribute('aria-label'), b.getAttribute('data-hint'),
        b.getAttribute('data-title'), b.getAttribute('data-original-title'),
        typeof b.className === 'string' ? b.className : '',
        parentMeta, childMeta
      ].join(' ').toLowerCase();

      if (/(last|first|prev|previous|末页|首页|上一|第一|最后)/.test(meta)) continue;
      if (/(next[-_]?page|page[-_]?next|btn[-_]?next|icon[-_]?next|go[-_]?next|下一页|下一张|next\s*page|next\s*slide)/.test(meta)) {
        return { el: unwrapButton(b), source: 'attr', rowCount: 0 };
      }
    }

    return null;
  }

  function clickElementReliably(el) {
    if (!el) return false;
    if (el.disabled || el.classList.contains('disabled')) return false;
    const r = el.getBoundingClientRect();
    const cx = r.left + r.width / 2;
    const cy = r.top + r.height / 2;
    const downOpts = { bubbles: true, cancelable: true, view: window, clientX: cx, clientY: cy, button: 0, buttons: 1 };
    const upOpts = { bubbles: true, cancelable: true, view: window, clientX: cx, clientY: cy, button: 0, buttons: 0 };
    try { el.dispatchEvent(new PointerEvent('pointerdown', downOpts)); } catch (_) {}
    el.dispatchEvent(new MouseEvent('mousedown', downOpts));
    try { el.dispatchEvent(new PointerEvent('pointerup', upOpts)); } catch (_) {}
    el.dispatchEvent(new MouseEvent('mouseup', upOpts));
    if (typeof el.click === 'function') {
      el.click(); // Fires exactly ONE native click event (triggers jQuery/Backbone/React listeners!)
    } else {
      el.dispatchEvent(new MouseEvent('click', upOpts));
    }
    return true;
  }

  async function jumpViaInput(pageInput, targetPage) {
    if (!pageInput) return false;
    try {
      const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set;
      pageInput.focus();
      await waitTick(30); // allow ONLYOFFICE focus handler to reformat "1 / 120" -> "1" before setting value
      setter.call(pageInput, String(targetPage));
      pageInput.dispatchEvent(new Event('input', { bubbles: true }));
      pageInput.dispatchEvent(new Event('change', { bubbles: true }));
      for (const evType of ['keydown', 'keypress', 'keyup']) {
        pageInput.dispatchEvent(new KeyboardEvent(evType, {
          key: 'Enter', code: 'Enter', keyCode: 13, which: 13, charCode: 13,
          bubbles: true, cancelable: true
        }));
      }
      await waitTick(20);
      try { pageInput.blur(); } catch (_) {}
      return true;
    } catch (_) {
      return false;
    }
  }

  function dispatchOverlayKey(canvas, keyName, keyCode) {
    const target = document.querySelector('#area_id') ||
                   document.querySelector('textarea') ||
                   findOverlayTarget(canvas) ||
                   document.body;
    if (target && typeof target.focus === 'function') {
      try { target.focus({ preventScroll: true }); } catch (_) {}
    }
    const opts = { key: keyName, code: keyName, keyCode, which: keyCode, bubbles: true, cancelable: true };
    (target || document).dispatchEvent(new KeyboardEvent('keydown', opts));
    (target || document).dispatchEvent(new KeyboardEvent('keyup', opts));
    return true;
  }

  function dispatchOverlayWheel(canvas) {
    const target = findOverlayTarget(canvas) || canvas;
    if (!target) return false;
    const r = target.getBoundingClientRect();
    target.dispatchEvent(new WheelEvent('wheel', {
      deltaY: 120,
      deltaMode: 0,
      bubbles: true,
      cancelable: true,
      clientX: r.left + r.width / 2,
      clientY: r.top + r.height / 2
    }));
    return true;
  }

  // Auto-crop ONLYOFFICE's uniform gray background (#e2e2e2) around the slide/PDF sheet
  function detectSlideCropBox(canvas) {
    const w = canvas.width;
    const h = canvas.height;
    const sw = Math.min(320, w);
    const sh = Math.max(1, Math.round(h * (sw / w)));
    const tmp = document.createElement('canvas');
    tmp.width = sw;
    tmp.height = sh;
    const ctx = tmp.getContext('2d', { willReadFrequently: true });
    ctx.drawImage(canvas, 0, 0, sw, sh);
    const d = ctx.getImageData(0, 0, sw, sh).data;

    const samplesR = [], samplesG = [], samplesB = [];
    const xs = [2, 4, sw - 5, sw - 3];
    const ys = [Math.floor(sh * 0.2), Math.floor(sh * 0.4), Math.floor(sh * 0.6), Math.floor(sh * 0.8)];
    for (const x of xs) {
      for (const y of ys) {
        const i = (y * sw + x) * 4;
        samplesR.push(d[i]); samplesG.push(d[i + 1]); samplesB.push(d[i + 2]);
      }
    }
    samplesR.sort((a, b) => a - b);
    samplesG.sort((a, b) => a - b);
    samplesB.sort((a, b) => a - b);
    const mid = samplesR.length >> 1;
    const bgR = samplesR[mid], bgG = samplesG[mid], bgB = samplesB[mid];

    const isFg = (x, y) => {
      const i = (y * sw + x) * 4;
      return (Math.abs(d[i] - bgR) + Math.abs(d[i + 1] - bgG) + Math.abs(d[i + 2] - bgB)) > 26;
    };

    let left = 0, right = sw - 1, top = 0, bottom = sh - 1;
    const colThresh = Math.max(8, Math.floor(sh * 0.22));
    const rowThresh = Math.max(8, Math.floor(sw * 0.22));

    for (let x = 0; x < sw; x++) {
      let cnt = 0;
      for (let y = 0; y < sh; y++) if (isFg(x, y)) cnt++;
      if (cnt >= colThresh) { left = x; break; }
    }
    for (let x = sw - 1; x >= left; x--) {
      let cnt = 0;
      for (let y = 0; y < sh; y++) if (isFg(x, y)) cnt++;
      if (cnt >= colThresh) { right = x; break; }
    }
    for (let y = 0; y < sh; y++) {
      let cnt = 0;
      for (let x = left; x <= right; x++) if (isFg(x, y)) cnt++;
      if (cnt >= rowThresh) { top = y; break; }
    }
    for (let y = sh - 1; y >= top; y--) {
      let cnt = 0;
      for (let x = left; x <= right; x++) if (isFg(x, y)) cnt++;
      if (cnt >= rowThresh) { bottom = y; break; }
    }

    const bw = right - left + 1;
    const bh = bottom - top + 1;
    if (bw < sw * 0.28 || bh < sh * 0.28) {
      return { x: 0, y: 0, w, h };
    }
    const sx = w / sw, sy = h / sh;
    const pad = 3;
    const rx = Math.min(w - 4, Math.max(0, Math.round(left * sx) + pad));
    const ry = Math.min(h - 4, Math.max(0, Math.round(top * sy) + pad));
    const rx2 = Math.max(rx + 4, Math.min(w, Math.round((right + 1) * sx) - pad));
    const ry2 = Math.max(ry + 4, Math.min(h, Math.round((bottom + 1) * sy) - pad));
    return { x: rx, y: ry, w: rx2 - rx, h: ry2 - ry };
  }

  const sigCanvas = document.createElement('canvas');
  sigCanvas.width = 48; sigCanvas.height = 36;
  const sigCtx = sigCanvas.getContext('2d', { willReadFrequently: true });

  function getCanvasSig(canvas, crop) {
    sigCtx.drawImage(canvas, crop.x, crop.y, crop.w, crop.h, 0, 0, 48, 36);
    const rgba = sigCtx.getImageData(0, 0, 48, 36).data;
    const out = new Uint8Array(48 * 36 * 3);
    for (let i = 0, j = 0; i < rgba.length; i += 4, j += 3) {
      out[j] = rgba[i]; out[j + 1] = rgba[i + 1]; out[j + 2] = rgba[i + 2];
    }
    return out;
  }

  function sigMad(a, b) {
    if (!a || !b || a.length !== b.length) return 255;
    let s = 0;
    for (let i = 0; i < a.length; i++) s += Math.abs(a[i] - b[i]);
    return s / a.length;
  }

  function renderCroppedDataUrl(canvas, crop, qualityMode) {
    const out = document.createElement('canvas');
    out.width = crop.w;
    out.height = crop.h;
    out.getContext('2d').drawImage(canvas, crop.x, crop.y, crop.w, crop.h, 0, 0, crop.w, crop.h);
    if (qualityMode === 'lossless') {
      return { dataUrl: out.toDataURL('image/png'), ext: 'png', w: crop.w, h: crop.h };
    }
    const q = qualityMode === 'standard' ? 0.88 : (qualityMode === 'high' ? 0.94 : 0.98);
    return { dataUrl: out.toDataURL('image/jpeg', q), ext: 'jpg', w: crop.w, h: crop.h };
  }

  async function buildDiagSummary() {
    const canvas = findMainCanvas();
    const info = await readFullPageInfo();
    const nb = findNextPageButton(info);
    const asc = await callMainBridge('asc_diag');
    const nbTag = nb ? `${nb.source}:${nb.el.tagName}#${nb.el.id || ''}` : 'none';
    const ascTag = asc && asc.hasApi ? (asc.methods.slice(0, 5).join(',') || 'api_no_nav') : 'no_asc';
    return `画布=${canvas ? (canvas.width + 'x' + canvas.height) : '无'} 页码=${info.current}/${info.total} 输入框=${info.pageInput ? '有' : '无'} 下一页按钮=${nbTag} Asc=[${ascTag}]`;
  }

  // --- Background Scan State Machine ---
  let scanState = 'idle'; // idle | running | paused | completed | error
  let loopAlive = false;
  let scanCfg = { quality: 'ultra', autoCrop: true, totalPages: 0, startPage: 1, controller: 'sw' };
  let lockedCrop = null;
  let lockedStrategy = null;
  let capturedCount = 0;
  let currentPageNum = 0;
  let totalPageCount = 0;
  let sessionId = null;
  let cancelToken = 0;

  async function waitWhilePaused(token) {
    while (scanState === 'paused' && token === cancelToken) {
      await waitTick(150);
    }
    return token === cancelToken && scanState === 'running';
  }

  function sendStatus(extra = {}) {
    chrome.runtime.sendMessage(Object.assign({
      type: 'S65_PROGRESS',
      controller: scanCfg.controller || 'sw',
      state: scanState,
      currentPage: currentPageNum,
      captured: capturedCount,
      totalPages: totalPageCount,
      sessionId
    }, extra)).catch(() => {});
  }

  // Wait for canvas to settle after page has reached expectedPage (or visually changed)
  async function waitForStableFrame(canvas, prevSig, expectedPage, maxMs, token) {
    const start = performance.now();
    let lastSig = null;
    let stableAt = -1;
    let sawMove = false;

    while (performance.now() - start < maxMs) {
      if (token !== cancelToken) return null;
      if (scanState === 'paused') {
        if (!(await waitWhilePaused(token))) return null;
      }
      pumpTick();

      const info = await readFullPageInfo();
      const domKnown = (expectedPage != null && info.current != null);
      const domExact = (domKnown && info.current === expectedPage);

      const crop = scanCfg.autoCrop ? (lockedCrop || detectSlideCropBox(canvas)) : { x: 0, y: 0, w: canvas.width, h: canvas.height };
      const curSig = getCanvasSig(canvas, crop);
      const diffPrev = sigMad(curSig, prevSig);

      // Page considered arrived if:
      //  - first page (prevSig === null) AND (no DOM page or DOM matches expectedPage)
      //  - OR DOM confirms exact targetPage AND (canvas changed OR 480ms elapsed -> handles identical consecutive slides!)
      //  - OR DOM page unavailable AND canvas visibly changed (diffPrev > 0.6)
      const arrived = (prevSig === null && (!domKnown || domExact)) ||
                      (domExact && (diffPrev > 0.55 || (performance.now() - start) >= 480)) ||
                      (!domKnown && prevSig !== null && diffPrev > 0.6);

      if (arrived) {
        sawMove = true;
        const motion = sigMad(curSig, lastSig);
        if (lastSig === null || motion > 0.45) {
          stableAt = performance.now();
        }
        lastSig = curSig;
        if (stableAt >= 0 && (performance.now() - stableAt) >= 180) {
          return { sig: curSig, crop, info };
        }
      } else {
        lastSig = curSig;
        stableAt = -1;
      }

      await waitTick(45);
    }

    if (sawMove) {
      const crop = scanCfg.autoCrop ? (lockedCrop || detectSlideCropBox(canvas)) : { x: 0, y: 0, w: canvas.width, h: canvas.height };
      return { sig: getCanvasSig(canvas, crop), crop, info: await readFullPageInfo() };
    }
    return null;
  }

  async function executeFlipStrategy(strategy, canvas, targetPage, info) {
    if (strategy === 'next_button') {
      const nb = findNextPageButton(info);
      return !!(nb && clickElementReliably(nb.el));
    }
    if (strategy === 'page_input') {
      return !!(info.pageInput && await jumpViaInput(info.pageInput, targetPage));
    }
    if (strategy === 'asc_next') {
      const r = await callMainBridge('asc_next');
      return !!(r && r.method);
    }
    if (strategy === 'asc_jump_0b') {
      const r = await callMainBridge('asc_jump', { targetPage, zeroBased: true });
      return !!(r && r.method);
    }
    if (strategy === 'asc_jump_1b') {
      const r = await callMainBridge('asc_jump', { targetPage, zeroBased: false });
      return !!(r && r.method);
    }
    if (strategy === 'key_pagedown') {
      return dispatchOverlayKey(canvas, 'PageDown', 34);
    }
    if (strategy === 'key_arrowdown') {
      return dispatchOverlayKey(canvas, 'ArrowDown', 40);
    }
    if (strategy === 'overlay_wheel') {
      return dispatchOverlayWheel(canvas);
    }
    return false;
  }

  // Self-verifying adaptive page turn: tries lockedStrategy first, else escalates cleanly until page actually advances!
  async function advanceAndWait(canvas, prevSig, targetPage, token) {
    const info0 = await readFullPageInfo();
    const cur0 = info0.current;

    // Already on exact targetPage (e.g. page 1 at start, or user manually flipped while paused)
    if (cur0 !== null && cur0 === targetPage) {
      return await waitForStableFrame(canvas, prevSig, targetPage, 2600, token);
    }

    const isSequential = (cur0 === null || targetPage === cur0 + 1);
    const defaultOrder = isSequential
      ? ['next_button', 'page_input', 'asc_next', 'asc_jump_0b', 'asc_jump_1b', 'key_pagedown', 'key_arrowdown', 'overlay_wheel']
      : ['page_input', 'asc_jump_0b', 'asc_jump_1b', 'next_button'];

    const strategies = [];
    if (lockedStrategy && defaultOrder.includes(lockedStrategy)) {
      strategies.push(lockedStrategy);
    }
    for (const s of defaultOrder) {
      if (!strategies.includes(s)) strategies.push(s);
    }

    const tried = [];
    for (let i = 0; i < strategies.length; i++) {
      if (token !== cancelToken) return null;
      if (scanState === 'paused') {
        if (!(await waitWhilePaused(token))) return null;
      }

      const strat = strategies[i];
      const liveInfo = await readFullPageInfo();
      if (liveInfo.current !== null && liveInfo.current === targetPage) {
        return await waitForStableFrame(canvas, prevSig, targetPage, 2400, token);
      }

      const dispatched = await executeFlipStrategy(strat, canvas, targetPage, liveInfo);
      if (!dispatched) continue;
      tried.push(strat);

      // Give lockedStrategy longer (2600ms) for heavy PDF pages; probe untried strategies quickly (950ms)!
      const waitBudget = (strat === lockedStrategy) ? 2600 : 950;
      const res = await waitForStableFrame(canvas, prevSig, liveInfo.current !== null ? targetPage : null, waitBudget, token);
      if (res) {
        if (lockedStrategy !== strat) lockedStrategy = strat;
        return res;
      }

      // Check if page moved right at the end of budget (avoid firing a second strategy if DOM already reached targetPage!)
      const postInfo = await readFullPageInfo();
      if (postInfo.current !== null && postInfo.current === targetPage) {
        lockedStrategy = strat;
        return await waitForStableFrame(canvas, prevSig, targetPage, 2200, token);
      }
    }

    return { failed: true, tried };
  }

  async function runBackgroundScan(cfg) {
    const token = ++cancelToken;
    scanCfg = Object.assign({ quality: 'ultra', autoCrop: true, totalPages: 0, startPage: 1, controller: 'sw' }, cfg);
    const canvas = findMainCanvas();
    if (!canvas) {
      scanState = 'error';
      sendStatus({ error: '当前页面未找到 ONLYOFFICE 课件画布' });
      return;
    }

    const initInfo = await readFullPageInfo();
    totalPageCount = scanCfg.totalPages || initInfo.total || 66;
    const startPage = Math.max(1, scanCfg.startPage || 1);
    capturedCount = 0;
    currentPageNum = startPage;
    lockedCrop = null;
    lockedStrategy = null;
    scanState = 'running';
    loopAlive = true;

    await callMainBridge('set_pump', { enabled: true });

    const startResp = await chrome.runtime.sendMessage({
      type: 'S65_START',
      controller: scanCfg.controller || 'sw',
      titleHint: scanCfg.title || '',
      totalPages: totalPageCount,
      quality: scanCfg.quality
    });
    sessionId = startResp && startResp.sessionId ? startResp.sessionId : ('local_' + Date.now());
    if (startResp && startResp.effectiveQuality) scanCfg.quality = startResp.effectiveQuality;
    sendStatus({ message: '已启动后台极速扫描，可放心切换标签页或使用其他软件！' });

    try {
      let prevSig = null;

      for (let p = startPage; p <= totalPageCount; p++) {
        if (token !== cancelToken) return;
        if (scanState === 'paused') {
          if (!(await waitWhilePaused(token))) return;
        }

        let rendered;
        if (p === startPage) {
          const liveInfo = await readFullPageInfo();
          if (liveInfo.current !== null && liveInfo.current !== startPage) {
            rendered = await advanceAndWait(canvas, null, startPage, token);
          } else {
            rendered = await waitForStableFrame(canvas, null, liveInfo.current !== null ? startPage : null, 2400, token);
          }
        } else {
          rendered = await advanceAndWait(canvas, prevSig, p, token);
        }

        if (token !== cancelToken) return;

        if (!rendered || rendered.failed) {
          const diag = await buildDiagSummary();
          const triedTxt = rendered && rendered.tried ? rendered.tried.join(',') : 'none';
          scanState = 'paused';
          sendStatus({
            message: `第 ${p} 页翻页未响应已暂停（已试:${triedTxt || '无'}；${diag}），可手动翻到第${p}页后点继续`
          });
          // Stay INSIDE loop while paused so clicking "继续" actually retries page p!
          if (!(await waitWhilePaused(token))) return;
          p--;
          continue;
        }

        const crop = scanCfg.autoCrop ? detectSlideCropBox(canvas) : { x: 0, y: 0, w: canvas.width, h: canvas.height };
        if (!lockedCrop) lockedCrop = crop;
        prevSig = rendered.sig;

        const img = renderCroppedDataUrl(canvas, crop, scanCfg.quality);
        currentPageNum = p;
        capturedCount++;

        const pageResp = await chrome.runtime.sendMessage({
          type: 'S65_PAGE',
          controller: scanCfg.controller || 'sw',
          sessionId,
          pageNum: p,
          totalPages: totalPageCount,
          ext: img.ext,
          width: img.w,
          height: img.h,
          dataUrl: img.dataUrl
        });

        const stratTag = lockedStrategy ? `·${lockedStrategy}` : '';
        const linkWarn = (pageResp && pageResp.desktopFallback) ? ' [桌面通道断开,已转扩展缓存]' : '';
        sendStatus({
          message: `后台扫描中：第 ${p}/${totalPageCount} 页 (${img.w}×${img.h}${stratTag})${linkWarn}`
        });
      }

      scanState = 'completed';
      await chrome.runtime.sendMessage({ type: 'S65_FINISH', controller: scanCfg.controller || 'sw', sessionId, totalPages: capturedCount });
      sendStatus({ message: `全部 ${capturedCount} / ${totalPageCount} 页扫描完成！` });
    } catch (err) {
      scanState = 'error';
      sendStatus({ error: String((err && err.message) || err) });
    } finally {
      loopAlive = false;
      await callMainBridge('set_pump', { enabled: false });
    }
  }

  chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
    if (!msg || !msg.type) return;
    if (window.__SLIDE_CONTENT_V65_GEN__ !== MY_GEN) return;

    if (msg.type === 'PING_CONTENT_V65') {
      sendResponse({ ok: true, v: '6.5', isTop });
      return;
    }

    if (msg.type === 'DIAG_FRAME_V65' && !isTop) {
      buildDiagSummary().then((summary) => sendResponse({ ok: true, summary }));
      return true;
    }

    if (msg.type === 'CMD_START_V65' && !isTop) {
      const canvas = findMainCanvas();
      if (!canvas) {
        sendResponse({ ok: false, error: '未找到课件画布' });
        return;
      }
      if (scanState === 'paused' && loopAlive) {
        scanState = 'running';
        wakeHeartbeatWaiters();
        sendStatus({ message: '继续后台扫描中...' });
        sendResponse({ ok: true, resumed: true });
        return;
      }
      runBackgroundScan(msg.config || {});
      sendResponse({ ok: true, started: true });
      return;
    }

    if (msg.type === 'CMD_PAUSE_V65' && !isTop) {
      if (scanState === 'running') {
        scanState = 'paused';
        sendStatus({ message: '已暂停，点击「继续」恢复' });
      }
      sendResponse({ ok: true });
      return;
    }

    if (msg.type === 'CMD_STOP_V65' && !isTop) {
      cancelToken++;
      scanState = 'idle';
      wakeHeartbeatWaiters();
      callMainBridge('set_pump', { enabled: false });
      sendStatus({ message: '已停止扫描' });
      sendResponse({ ok: true });
      return;
    }

    if (msg.type === 'PUMP_HEARTBEAT_V65' && !isTop) {
      if (scanState === 'running') {
        pumpTick();
        wakeHeartbeatWaiters();
      }
    }
  });
})();
