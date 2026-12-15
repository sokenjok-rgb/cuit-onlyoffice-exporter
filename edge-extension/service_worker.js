// MV3 Background Service Worker (v6.2)
// 1) Parallel non-blocking tab discovery with 900ms per-tab timeout & Sleeping-Tab (discarded) skip!
// 2) Concurrent background scanning across MULTIPLE Edge tabs simultaneously!
// 3) Auto-injects v6.1 page_bridge.js + content.js into already-open viewer iframes (no refresh needed).
// 4) 45ms PUMP_HEARTBEAT to all running viewer iframes + streams pages to local Desktop Console (127.0.0.1:19527).

const BRIDGE_BASE = 'http://127.0.0.1:19527';

// tabId -> { tabId, frameId, title, state, currentPage, captured, totalPages, sessionId, desktopLinked, message, error, localPages: [] }
const tabTasks = new Map();
let heartbeatTimer = null;

function withTimeout(promise, ms, fallbackValue) {
  return new Promise((resolve) => {
    let settled = false;
    const t = setTimeout(() => {
      if (!settled) { settled = true; resolve(fallbackValue); }
    }, ms);
    Promise.resolve(promise).then(
      (v) => { if (!settled) { settled = true; clearTimeout(t); resolve(v); } },
      ()  => { if (!settled) { settled = true; clearTimeout(t); resolve(fallbackValue); } }
    );
  });
}

async function checkDesktopBridge() {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), 900);
  try {
    const resp = await fetch(BRIDGE_BASE + '/api/ping', { cache: 'no-store', signal: ctrl.signal });
    if (!resp.ok) return { connected: false };
    const json = await resp.json();
    return { connected: !!json.ok, version: json.version || '6.0' };
  } catch (_) {
    return { connected: false };
  } finally {
    clearTimeout(timer);
  }
}

function dataUrlToUint8Array(dataUrl) {
  const b64 = dataUrl.split(',')[1];
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

function ensureHeartbeat() {
  let anyRunning = false;
  for (const t of tabTasks.values()) {
    if (t.state === 'running') { anyRunning = true; break; }
  }
  if (anyRunning && !heartbeatTimer) {
    heartbeatTimer = setInterval(() => {
      for (const [tabId, task] of tabTasks.entries()) {
        if (task.state === 'running') {
          const opts = (typeof task.frameId === 'number') ? { frameId: task.frameId } : undefined;
          chrome.tabs.sendMessage(tabId, { type: 'PUMP_HEARTBEAT_V65' }, opts).catch(() => {});
        }
      }
    }, 45);
  } else if (!anyRunning && heartbeatTimer) {
    clearInterval(heartbeatTimer);
    heartbeatTimer = null;
  }
}

async function ensureInjected(tabId, frameId) {
  try {
    const pong = await withTimeout(
      chrome.tabs.sendMessage(tabId, { type: 'PING_CONTENT_V65' }, { frameId }),
      450,
      null
    );
    if (pong && pong.ok && pong.v === '6.5') return true;
  } catch (_) {}
  await chrome.scripting.executeScript({
    target: { tabId, frameIds: [frameId] },
    world: 'MAIN',
    files: ['page_bridge.js']
  });
  await chrome.scripting.executeScript({
    target: { tabId, frameIds: [frameId] },
    world: 'ISOLATED',
    files: ['content.js']
  });
  return true;
}

async function readLiveTopTitle(tabId) {
  try {
    const res = await withTimeout(
      chrome.scripting.executeScript({
        target: { tabId, frameIds: [0] },
        func: () => {
          const cleanName = (s) => String(s || '')
            .replace(/^.*?>\s*/, '')
            .replace(/\.(pdf|pptx?|docx?)$/i, '')
            .trim();
          const els = Array.from(document.querySelectorAll('span, div, p, h1, h2, h3, a, li'));
          let bestTop = null;
          let anyExt = null;
          for (const el of els) {
            if (el.children.length > 2) continue;
            const txt = (el.textContent || '').trim();
            if (txt.length < 3 || txt.length > 150) continue;
            if (/\.(pdf|pptx?|docx?)$/i.test(txt)) {
              const name = cleanName(txt);
              if (name.length < 2) continue;
              const r = el.getBoundingClientRect();
              if (r.width > 10 && r.height > 8 && r.top >= 40 && r.top <= 340) {
                bestTop = name;
                break;
              }
              if (!anyExt) anyExt = name;
            }
          }
          if (bestTop) return bestTop;
          if (anyExt) return anyExt;

          const btns = Array.from(document.querySelectorAll('button, a, span, div'));
          for (const b of btns) {
            if (b.children.length > 1) continue;
            if ((b.textContent || '').trim() === '标记完成') {
              const prev = b.previousElementSibling;
              if (prev) {
                const name = cleanName(prev.textContent || '');
                if (name.length >= 2 && name.length <= 120) return name;
              }
              const rowTxt = (b.parentElement && b.parentElement.textContent) || '';
              const m = rowTxt.match(/>\s*([^>]{2,120}?)\s*标记完成/);
              if (m) return cleanName(m[1]);
            }
          }
          return '';
        }
      }),
      600,
      null
    );
    if (res && res[0] && res[0].result) return res[0].result;
  } catch (_) {}
  return '';
}

async function probeTab(tab) {
  try {
    const results = await withTimeout(
      chrome.scripting.executeScript({
        target: { tabId: tab.id, allFrames: true },
        func: () => {
          const isTop = (window === window.top);
          if (isTop) {
            let title = '';
            const els = document.querySelectorAll('span, div, p, h1, h2, h3, a, li');
            for (const el of els) {
              if (el.children.length > 2) continue;
              const txt = (el.textContent || '').trim();
              if (txt.length >= 3 && txt.length <= 120 && /\.(pdf|pptx?|docx?)$/i.test(txt)) {
                title = txt.replace(/^.*?>\s*/, '').replace(/\.(pdf|pptx?|docx?)$/i, '').trim();
                break;
              }
            }
            if (!title) title = (document.title || '').split(/\s*[-—|]\s*/)[0].trim();
            return { role: 'top', title };
          }
          const canvases = Array.from(document.querySelectorAll('canvas'));
          const hasBig = canvases.some((c) => c.width >= 320 && c.height >= 220);
          if (!hasBig) return { role: 'other' };

          let cur = null, tot = null;
          for (const inp of document.querySelectorAll('input')) {
            const v = (inp.value || '').trim();
            const mBoth = v.match(/^(\d{1,4})\s*\/\s*(\d{1,4})$/);
            if (mBoth) {
              cur = parseInt(mBoth[1], 10);
              tot = parseInt(mBoth[2], 10);
              break;
            }
            if (!/^\d{1,4}$/.test(v)) continue;
            const pt = ((inp.parentElement && inp.parentElement.textContent) || '') + ' ' +
                       ((inp.parentElement && inp.parentElement.parentElement && inp.parentElement.parentElement.textContent) || '');
            const m = pt.match(/\/\s*(\d{1,4})\b/);
            if (m) { cur = parseInt(v, 10); tot = parseInt(m[1], 10); break; }
          }
          if (!tot) {
            for (const el of document.querySelectorAll('span, div, label, button')) {
              if (el.children.length > 3) continue;
              const t = (el.textContent || '').trim();
              if (!t || t.length > 42) continue;
              const m = t.match(/^(\d{1,4})\s*\/\s*(\d{1,4})$/) ||
                        t.match(/第\s*(\d+)\s*页\s*(?:共|\/)\s*(\d+)/) ||
                        t.match(/幻灯片\s*(\d+)\s*(?:共|\/|of)\s*(\d+)/i);
              if (m) { cur = parseInt(m[1], 10); tot = parseInt(m[2], 10); break; }
            }
          }
          return { role: 'viewer', currentPage: cur, totalPages: tot };
        }
      }),
      950,
      null
    );

    if (!results) return null;

    let topTitle = tab.title || '课件';
    let viewerFrameId = null;
    let viewerInfo = null;
    for (const r of results) {
      if (!r || !r.result) continue;
      if (r.result.role === 'top' && r.result.title) topTitle = r.result.title;
      if (r.result.role === 'viewer') {
        viewerFrameId = r.frameId;
        viewerInfo = r.result;
      }
    }
    if (viewerFrameId === null) return null;

    const existing = tabTasks.get(tab.id) || {};
    const switchedCourse = !!(existing.tabId && existing.state !== 'running' && (
      (existing.title && topTitle && existing.title !== topTitle) ||
      (existing.url && tab.url && existing.url !== tab.url)
    ));
    const base = switchedCourse ? {} : existing;
    const info = Object.assign({
      tabId: tab.id,
      url: tab.url || '',
      frameId: viewerFrameId,
      title: topTitle,
      state: 'idle',
      currentPage: viewerInfo.currentPage || 1,
      captured: 0,
      totalPages: viewerInfo.totalPages || base.totalPages || 66,
      sessionId: null,
      desktopLinked: false,
      message: '就绪（支持真后台与多标签并发）',
      error: null,
      localPages: base.localPages || []
    }, base, {
      url: tab.url || '',
      title: topTitle,
      frameId: viewerFrameId,
      totalPages: (base.state === 'running' || base.state === 'paused')
        ? base.totalPages
        : (viewerInfo.totalPages || base.totalPages || 66)
    });
    tabTasks.set(tab.id, info);
    return info;
  } catch (_) {
    return null;
  }
}

async function discoverCourseTabs() {
  const allTabs = await chrome.tabs.query({});
  const aliveIds = new Set(allTabs.map((t) => t.id));
  for (const id of Array.from(tabTasks.keys())) {
    if (!aliveIds.has(id)) tabTasks.delete(id);
  }

  // Skip Edge Sleeping/Discarded tabs and non-web URLs so executeScript NEVER hangs!
  const candidates = allTabs.filter((tab) => {
    if (!tab.id || !tab.url) return false;
    if (!/^https?:\/\//i.test(tab.url)) return false;
    if (tab.discarded || tab.status === 'unloaded') return false;
    return true;
  });

  // Probe ALL eligible tabs in parallel (capped by 950ms per-tab timeout)
  const probed = await Promise.all(candidates.map((tab) => probeTab(tab)));
  const foundMap = new Map();
  for (const info of probed) {
    if (info) foundMap.set(info.tabId, sanitizeTask(info));
  }
  // Keep any active/paused task even if its tab briefly timed out during probe
  for (const [tid, task] of tabTasks.entries()) {
    if (!foundMap.has(tid) && (task.state === 'running' || task.state === 'paused' || task.state === 'completed')) {
      foundMap.set(tid, sanitizeTask(task));
    }
  }
  return Array.from(foundMap.values());
}

function getCachedCourseTabs() {
  return Array.from(tabTasks.values()).map(sanitizeTask);
}

function sanitizeTask(t) {
  return {
    tabId: t.tabId,
    frameId: t.frameId,
    title: t.title,
    state: t.state,
    currentPage: t.currentPage,
    captured: t.captured,
    totalPages: t.totalPages,
    sessionId: t.sessionId,
    desktopLinked: t.desktopLinked,
    message: t.message,
    error: t.error,
    hasLocalPages: (t.localPages && t.localPages.length > 0)
  };
}

function buildStandalonePdfDataUrl(localPages) {
  const parts = [];
  const offset = [0];
  let total = 0;
  function addStr(s) {
    const b = new Uint8Array(s.length);
    for (let i = 0; i < s.length; i++) b[i] = s.charCodeAt(i);
    parts.push(b); total += b.length;
  }
  function addBytes(b) { parts.push(b); total += b.length; }
  function obj(n, s) { offset[n] = total; addStr(n + ' 0 obj\n' + s + '\nendobj\n'); }

  addStr('%PDF-1.4\n');
  obj(1, '<< /Type /Catalog /Pages 2 0 R >>');
  obj(2, '<< /Type /Pages /Count ' + localPages.length + ' /Kids [' + localPages.map((_, i) => (3 + 3 * i) + ' 0 R').join(' ') + '] >>');

  localPages.forEach(({ bytes, w, h }, i) => {
    const id = 3 + i * 3;
    const H = (960 * h / Math.max(1, w)).toFixed(3);
    const cmd = 'q\n960 0 0 ' + H + ' 0 0 cm\n/I Do\nQ\n';
    obj(id, '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 960 ' + H + '] /Resources << /XObject << /I ' + (id + 2) + ' 0 R >> >> /Contents ' + (id + 1) + ' 0 R >>');
    obj(id + 1, '<< /Length ' + cmd.length + ' >>\nstream\n' + cmd + 'endstream');
    offset[id + 2] = total;
    addStr((id + 2) + ' 0 obj\n<< /Type /XObject /Subtype /Image /Width ' + w + ' /Height ' + h + ' /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ' + bytes.length + ' >>\nstream\n');
    addBytes(bytes);
    addStr('\nendstream\nendobj\n');
  });

  const start = total;
  addStr('xref\n0 ' + offset.length + '\n0000000000 65535 f \n');
  offset.slice(1).forEach((x) => addStr(String(x).padStart(10, '0') + ' 00000 n \n'));
  addStr('trailer\n<< /Size ' + offset.length + ' /Root 1 0 R >>\nstartxref\n' + start + '\n%%EOF\n');

  const merged = new Uint8Array(total);
  let pos = 0;
  for (const p of parts) { merged.set(p, pos); pos += p.length; }
  let bin = '';
  const chunk = 0x8000;
  for (let i = 0; i < merged.length; i += chunk) {
    bin += String.fromCharCode.apply(null, merged.subarray(i, i + chunk));
  }
  return 'data:application/pdf;base64,' + btoa(bin);
}

chrome.tabs.onRemoved.addListener((tabId) => {
  tabTasks.delete(tabId);
  ensureHeartbeat();
});

chrome.tabs.onUpdated.addListener((tabId, changeInfo) => {
  if (changeInfo.url) {
    const t = tabTasks.get(tabId);
    if (t && t.state !== 'running' && t.url !== changeInfo.url) {
      tabTasks.delete(tabId);
    }
  }
});

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (!msg || !msg.type) return;

  if (msg.type === 'SW_PING_V65') {
    sendResponse({ ok: true, v: '6.5', tasks: getCachedCourseTabs() });
    return;
  }

  if (msg.type === 'POPUP_STATUS') {
    (async () => {
      const bridge = await checkDesktopBridge();
      const tabs = msg.rescan ? (await discoverCourseTabs()) : getCachedCourseTabs();
      sendResponse({ bridge, tabs });
    })();
    return true;
  }

  if (msg.type === 'POPUP_PIN_WINDOW') {
    (async () => {
      await chrome.windows.create({
        url: chrome.runtime.getURL('popup.html?pinned=1'),
        type: 'popup',
        width: 486,
        height: 540
      });
      sendResponse({ ok: true });
    })();
    return true;
  }

  if (msg.type === 'POPUP_DIAG_TAB') {
    (async () => {
      const task = tabTasks.get(msg.tabId);
      if (!task) { sendResponse({ ok: false, summary: '未找到标签页' }); return; }
      try {
        await ensureInjected(task.tabId, task.frameId);
        const res = await chrome.tabs.sendMessage(task.tabId, { type: 'DIAG_FRAME_V65' }, { frameId: task.frameId });
        if (res && res.summary) task.message = '诊断: ' + res.summary;
        sendResponse(res || { ok: false, summary: '无响应' });
      } catch (e) {
        sendResponse({ ok: false, summary: String((e && e.message) || e) });
      }
    })();
    return true;
  }

  if (msg.type === 'POPUP_START_TAB_V65') {
    (async () => {
      const liveTitle = await readLiveTopTitle(msg.tabId);
      const bestTitle = liveTitle || (msg.tabMeta && msg.tabMeta.title) || '课件';
      let task = tabTasks.get(msg.tabId);
      if (!task && msg.tabMeta) {
        task = Object.assign({
          tabId: msg.tabId,
          frameId: msg.tabMeta.frameId,
          title: bestTitle,
          state: 'idle',
          currentPage: msg.tabMeta.currentPage || 1,
          captured: 0,
          totalPages: msg.tabMeta.totalPages || 66,
          sessionId: null,
          desktopLinked: false,
          message: '正在启动...',
          error: null,
          localPages: []
        });
        tabTasks.set(msg.tabId, task);
      } else if (task) {
        // ALWAYS refresh title & frameId when starting (handles switching chapters inside the same tab!)
        if (bestTitle && bestTitle !== '课件') task.title = bestTitle;
        if (msg.tabMeta && typeof msg.tabMeta.frameId === 'number') task.frameId = msg.tabMeta.frameId;
      }
      if (!task) { sendResponse({ ok: false, error: '未找到标签页' }); return; }
      try {
        await ensureInjected(task.tabId, task.frameId);
        const resuming = (task.state === 'paused');
        if (!resuming) {
          task.totalPages = msg.config.totalPages || task.totalPages;
          task.localPages = [];
          task.captured = 0;
        }
        task.error = null;
        const cfg = Object.assign({}, msg.config, { controller: 'sw', title: task.title });
        await chrome.tabs.sendMessage(task.tabId, { type: 'CMD_START_V65', config: cfg }, { frameId: task.frameId });
        sendResponse({ ok: true });
      } catch (e) {
        task.error = String((e && e.message) || e);
        sendResponse({ ok: false, error: task.error });
      }
    })();
    return true;
  }

  if (msg.type === 'POPUP_PAUSE_TAB') {
    (async () => {
      const task = tabTasks.get(msg.tabId);
      if (task) {
        await chrome.tabs.sendMessage(task.tabId, { type: 'CMD_PAUSE_V65' }, { frameId: task.frameId }).catch(() => {});
      }
      sendResponse({ ok: true });
    })();
    return true;
  }

  if (msg.type === 'POPUP_STOP_TAB') {
    (async () => {
      const task = tabTasks.get(msg.tabId);
      if (task) {
        await chrome.tabs.sendMessage(task.tabId, { type: 'CMD_STOP_V65' }, { frameId: task.frameId }).catch(() => {});
        task.state = 'idle';
        task.message = '已停止扫描';
        ensureHeartbeat();
      }
      sendResponse({ ok: true });
    })();
    return true;
  }

  if (msg.type === 'POPUP_DOWNLOAD_LOCAL') {
    (async () => {
      const task = tabTasks.get(msg.tabId);
      if (!task || !task.localPages || !task.localPages.length) {
        sendResponse({ ok: false, error: '无本地缓存页面' });
        return;
      }
      const url = buildStandalonePdfDataUrl(task.localPages);
      const safeName = (task.title || '课件').replace(/[\\/:*?"<>|]/g, '_').replace(/\.pdf$/i, '') + '.pdf';
      await chrome.downloads.download({ url, filename: safeName, saveAs: true });
      sendResponse({ ok: true });
    })();
    return true;
  }

  if (msg.type === 'S65_START' && sender.tab && msg.controller !== 'popup') {
    (async () => {
      const tabId = sender.tab.id;
      const liveTitle = await readLiveTopTitle(tabId);
      const task = tabTasks.get(tabId) || { tabId, frameId: sender.frameId, title: '', localPages: [] };
      const finalTitle = liveTitle || msg.titleHint || task.title || (sender.tab.title || '课件').split(/\s*[-—|]\s*/)[0].trim();
      task.title = finalTitle;
      const qLabel = msg.quality === 'standard' ? '标准' : (msg.quality === 'high' ? '高清' : (msg.quality === 'lossless' ? '无损' : '超清'));
      let sessionId = 'local_' + tabId + '_' + Date.now();
      let desktopLinked = false;
      try {
        const qs = new URLSearchParams({
          title: finalTitle || '课件',
          total: String(msg.totalPages || 66),
          quality: qLabel
        });
        const resp = await fetch(BRIDGE_BASE + '/api/session/start?' + qs.toString(), { method: 'POST' });
        if (resp.ok) {
          const j = await resp.json();
          if (j.ok && j.sessionId) {
            sessionId = j.sessionId;
            desktopLinked = true;
          }
        }
      } catch (_) {}

      const effectiveQuality = (!desktopLinked && msg.quality === 'lossless') ? 'ultra' : msg.quality;
      task.sessionId = sessionId;
      task.desktopLinked = desktopLinked;
      task.localPages = [];
      task.state = 'running';
      tabTasks.set(tabId, task);
      ensureHeartbeat();
      sendResponse({ ok: true, sessionId, desktopLinked, effectiveQuality });
    })();
    return true;
  }

  if (msg.type === 'S65_PAGE' && sender.tab && msg.controller !== 'popup') {
    (async () => {
      const tabId = sender.tab.id;
      const task = tabTasks.get(tabId);
      const bytes = dataUrlToUint8Array(msg.dataUrl);
      let desktopFallback = false;

      if (task && task.desktopLinked) {
        try {
          const qs = new URLSearchParams({
            sessionId: msg.sessionId,
            page: String(msg.pageNum),
            total: String(msg.totalPages),
            ext: msg.ext || 'jpg'
          });
          const resp = await fetch(BRIDGE_BASE + '/api/session/page?' + qs.toString(), {
            method: 'POST',
            headers: { 'Content-Type': 'application/octet-stream' },
            body: bytes
          });
          if (!resp.ok) throw new Error('HTTP ' + resp.status);
        } catch (_) {
          desktopFallback = true;
          task.desktopLinked = false;
          task.localPages.push({ bytes, w: msg.width, h: msg.height });
        }
      } else if (task) {
        task.localPages.push({ bytes, w: msg.width, h: msg.height });
      }
      sendResponse({ ok: true, desktopFallback });
    })();
    return true;
  }

  if (msg.type === 'S65_FINISH' && sender.tab && msg.controller !== 'popup') {
    (async () => {
      const tabId = sender.tab.id;
      const task = tabTasks.get(tabId);
      if (task && task.desktopLinked) {
        const qs = new URLSearchParams({ sessionId: msg.sessionId });
        await fetch(BRIDGE_BASE + '/api/session/finish?' + qs.toString(), { method: 'POST' }).catch(() => {});
      }
      if (task) task.state = 'completed';
      ensureHeartbeat();
      sendResponse({ ok: true });
    })();
    return true;
  }

  if (msg.type === 'S65_PROGRESS' && sender.tab && msg.controller !== 'popup') {
    const tabId = sender.tab.id;
    const task = tabTasks.get(tabId);
    if (task) {
      task.state = msg.state;
      task.currentPage = msg.currentPage;
      task.captured = msg.captured;
      task.totalPages = msg.totalPages;
      if (msg.message) task.message = msg.message;
      if (msg.error) task.error = msg.error;
    }
    ensureHeartbeat();
  }
});
