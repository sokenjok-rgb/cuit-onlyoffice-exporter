'use strict';

const BRIDGE_BASE = 'http://127.0.0.1:19527';
const $ = (id) => document.getElementById(id);
const params = new URLSearchParams(location.search);
const isPinned = params.get('pinned') === '1';

if (isPinned) {
  document.body.classList.add('pinned');
  const pinBtn = $('pinWin');
  if (pinBtn) pinBtn.style.display = 'none';
}

function showFatalError(label, err) {
  const list = $('list');
  if (list) {
    list.replaceChildren();
    const d = document.createElement('div');
    d.className = 'empty';
    d.style.color = '#ffb4b4';
    d.textContent = `${label}: ${String((err && (err.stack || err.message)) || err)}`;
    list.append(d);
  }
}

window.addEventListener('error', (e) => showFatalError('脚本异常', e.error || e.message));
window.addEventListener('unhandledrejection', (e) => showFatalError('异步异常', e.reason));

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

function setLoadingNote(text) {
  const list = $('list');
  if (!list || tabMap.size > 0) return;
  list.replaceChildren();
  const d = document.createElement('div');
  d.className = 'empty';
  d.textContent = text;
  list.append(d);
}

// Local popup task map (works even if Edge MV3 Service Worker is unresponsive!)
const tabMap = new Map(); // tabId -> task object
let bridgeInfo = { connected: false, version: '' };
let swAlive = false;
let localHeartbeat = null;
let scanningTabs = false;

function dataUrlToUint8Array(dataUrl) {
  const b64 = dataUrl.split(',')[1];
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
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

async function pingDesktopDirect() {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), 850);
  try {
    const resp = await fetch(BRIDGE_BASE + '/api/ping', { cache: 'no-store', signal: ctrl.signal });
    if (!resp.ok) return { connected: false, version: '' };
    const json = await resp.json();
    return { connected: !!json.ok, version: json.version || '6.0' };
  } catch (_) {
    return { connected: false, version: '' };
  } finally {
    clearTimeout(timer);
  }
}

async function pingServiceWorker() {
  const res = await withTimeout(
    chrome.runtime.sendMessage({ type: 'SW_PING_V65' }).catch(() => null),
    450,
    null
  );
  if (res && res.ok && res.v === '6.5') {
    swAlive = true;
    return res.tasks || [];
  }
  swAlive = false;
  return null;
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

async function ensureInjectedDirect(tabId, frameId) {
  const pong = await withTimeout(
    chrome.tabs.sendMessage(tabId, { type: 'PING_CONTENT_V65' }, { frameId }).catch(() => null),
    400,
    null
  );
  if (pong && pong.ok && pong.v === '6.5') return true;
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

async function probeTabDirect(tab) {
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

    const existing = tabMap.get(tab.id) || {};
    const switchedCourse = !!(existing.tabId && existing.state !== 'running' && (
      (existing.title && topTitle && existing.title !== topTitle) ||
      (existing.url && tab.url && existing.url !== tab.url)
    ));
    const base = switchedCourse ? {} : existing;
    const merged = Object.assign({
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
      message: switchedCourse ? '检测到新课件，就绪（支持真后台与多开）' : '就绪（支持真后台与多标签并发）',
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
    tabMap.set(tab.id, merged);
    return merged;
  } catch (_) {
    return null;
  }
}

function ensureLocalHeartbeat() {
  let anyLocalRunning = false;
  for (const t of tabMap.values()) {
    if (t.state === 'running' && t.controller === 'popup') { anyLocalRunning = true; break; }
  }
  if (anyLocalRunning && !localHeartbeat) {
    localHeartbeat = setInterval(() => {
      for (const [tabId, task] of tabMap.entries()) {
        if (task.state === 'running' && task.controller === 'popup') {
          chrome.tabs.sendMessage(tabId, { type: 'PUMP_HEARTBEAT_V65' }, { frameId: task.frameId }).catch(() => {});
        }
      }
    }, 45);
  } else if (!anyLocalRunning && localHeartbeat) {
    clearInterval(localHeartbeat);
    localHeartbeat = null;
  }
}

// Direct fallback message handler when running in popup/pinned-window controller mode (if SW is unresponsive!)
chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (!msg || msg.controller !== 'popup' || !sender.tab) return;
  const tabId = sender.tab.id;
  const task = tabMap.get(tabId);
  if (!task) return;

  if (msg.type === 'S65_START') {
    (async () => {
      const liveTitle = await readLiveTopTitle(tabId);
      const finalTitle = liveTitle || msg.titleHint || task.title || '课件';
      task.title = finalTitle;
      const qLabel = msg.quality === 'standard' ? '标准' : (msg.quality === 'high' ? '高清' : (msg.quality === 'lossless' ? '无损' : '超清'));
      let sessionId = 'local_' + tabId + '_' + Date.now();
      let desktopLinked = false;
      try {
        const qs = new URLSearchParams({
          title: finalTitle,
          total: String(msg.totalPages || 66),
          quality: qLabel
        });
        const resp = await fetch(BRIDGE_BASE + '/api/session/start?' + qs.toString(), { method: 'POST' });
        if (resp.ok) {
          const j = await resp.json();
          if (j.ok && j.sessionId) { sessionId = j.sessionId; desktopLinked = true; }
        }
      } catch (_) {}
      const effectiveQuality = (!desktopLinked && msg.quality === 'lossless') ? 'ultra' : msg.quality;
      task.sessionId = sessionId;
      task.desktopLinked = desktopLinked;
      task.localPages = [];
      task.state = 'running';
      ensureLocalHeartbeat();
      render();
      sendResponse({ ok: true, sessionId, desktopLinked, effectiveQuality });
    })();
    return true;
  }

  if (msg.type === 'S65_PAGE') {
    (async () => {
      const bytes = dataUrlToUint8Array(msg.dataUrl);
      let desktopFallback = false;
      if (task.desktopLinked) {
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
      } else {
        task.localPages.push({ bytes, w: msg.width, h: msg.height });
      }
      sendResponse({ ok: true, desktopFallback });
    })();
    return true;
  }

  if (msg.type === 'S65_FINISH') {
    (async () => {
      if (task.desktopLinked) {
        const qs = new URLSearchParams({ sessionId: msg.sessionId });
        await fetch(BRIDGE_BASE + '/api/session/finish?' + qs.toString(), { method: 'POST' }).catch(() => {});
      }
      task.state = 'completed';
      ensureLocalHeartbeat();
      render();
      sendResponse({ ok: true });
    })();
    return true;
  }

  if (msg.type === 'S65_PROGRESS') {
    task.state = msg.state;
    task.currentPage = msg.currentPage;
    task.captured = msg.captured;
    task.totalPages = msg.totalPages;
    if (msg.message) task.message = msg.message;
    if (msg.error) task.error = msg.error;
    ensureLocalHeartbeat();
    render();
  }
});

function stateLabel(st) {
  if (st === 'running') return '后台扫描中';
  if (st === 'paused') return '已暂停';
  if (st === 'completed') return '已完成 ✓';
  if (st === 'error') return '出错';
  return '就绪';
}

function getConfig(totalOverride) {
  return {
    quality: $('quality').value,
    autoCrop: $('autoCrop').checked,
    totalPages: totalOverride || 0,
    startPage: 1
  };
}

async function startTab(t, totalOverride) {
  const liveTitle = await readLiveTopTitle(t.tabId);
  if (liveTitle) t.title = liveTitle;
  const cfg = getConfig(totalOverride || t.totalPages);
  // Prefer Service Worker when alive; if SW is unresponsive & we are in transient popup, auto-pop out persistent mini-window!
  if (swAlive) {
    const res = await withTimeout(
      chrome.runtime.sendMessage({
        type: 'POPUP_START_TAB_V65',
        tabId: t.tabId,
        tabMeta: { frameId: t.frameId, title: t.title, currentPage: t.currentPage, totalPages: t.totalPages },
        config: cfg
      }).catch(() => null),
      1500,
      null
    );
    if (res && res.ok) {
      await pollSwTasks();
      render();
      return;
    }
    swAlive = false;
  }

  if (!isPinned) {
    await chrome.windows.create({
      url: chrome.runtime.getURL(`popup.html?pinned=1&autostart=${t.tabId}&total=${cfg.totalPages}&quality=${cfg.quality}&crop=${cfg.autoCrop ? 1 : 0}`),
      type: 'popup',
      width: 486,
      height: 540
    });
    window.close();
    return;
  }

  // Direct persistent mini-window controller mode!
  try {
    t.controller = 'popup';
    t.error = null;
    if (t.state !== 'paused') {
      t.totalPages = cfg.totalPages || t.totalPages;
      t.localPages = [];
      t.captured = 0;
    }
    await ensureInjectedDirect(t.tabId, t.frameId);
    await chrome.tabs.sendMessage(
      t.tabId,
      { type: 'CMD_START_V65', config: Object.assign({}, cfg, { controller: 'popup', title: t.title }) },
      { frameId: t.frameId }
    );
    t.state = 'running';
    ensureLocalHeartbeat();
  } catch (e) {
    t.error = String((e && e.message) || e);
  }
  render();
}

async function pauseTab(t) {
  if (t.controller === 'popup' || !swAlive) {
    await chrome.tabs.sendMessage(t.tabId, { type: 'CMD_PAUSE_V65' }, { frameId: t.frameId }).catch(() => {});
    t.state = 'paused';
    ensureLocalHeartbeat();
  } else {
    await withTimeout(chrome.runtime.sendMessage({ type: 'POPUP_PAUSE_TAB', tabId: t.tabId }).catch(() => null), 800, null);
    await pollSwTasks();
  }
  render();
}

async function stopTab(t) {
  if (t.controller === 'popup' || !swAlive) {
    await chrome.tabs.sendMessage(t.tabId, { type: 'CMD_STOP_V65' }, { frameId: t.frameId }).catch(() => {});
    t.state = 'idle';
    t.message = '已停止扫描';
    ensureLocalHeartbeat();
  } else {
    await withTimeout(chrome.runtime.sendMessage({ type: 'POPUP_STOP_TAB', tabId: t.tabId }).catch(() => null), 800, null);
    await pollSwTasks();
  }
  render();
}

async function diagTab(t) {
  try {
    await ensureInjectedDirect(t.tabId, t.frameId);
    const res = await withTimeout(
      chrome.tabs.sendMessage(t.tabId, { type: 'DIAG_FRAME_V65' }, { frameId: t.frameId }).catch(() => null),
      1500,
      null
    );
    t.message = (res && res.summary) ? ('诊断: ' + res.summary) : '诊断超时（请刷新该课件标签页再试）';
  } catch (e) {
    t.message = '诊断异常: ' + String((e && e.message) || e);
  }
  render();
}

async function downloadLocal(t) {
  if (t.controller === 'popup' && t.localPages && t.localPages.length) {
    const url = buildStandalonePdfDataUrl(t.localPages);
    const safeName = (t.title || '课件').replace(/[\\/:*?"<>|]/g, '_').replace(/\.pdf$/i, '') + '.pdf';
    await chrome.downloads.download({ url, filename: safeName, saveAs: true });
    return;
  }
  await withTimeout(chrome.runtime.sendMessage({ type: 'POPUP_DOWNLOAD_LOCAL', tabId: t.tabId }).catch(() => null), 1500, null);
}

function render() {
  const badge = $('bridgeBadge');
  if (bridgeInfo.connected) {
    if (bridgeInfo.version === '6.0') {
      badge.textContent = '桌面旧版6.0·请重启Start.cmd';
      badge.className = 'pill warn';
      badge.style.cursor = 'default';
      badge.title = '';
      badge.onclick = null;
    } else {
      badge.textContent = `已连桌面 ${bridgeInfo.version || '6.4'} 目录 ✓`;
      badge.className = 'pill ok';
      badge.style.cursor = 'pointer';
      badge.title = '点击立即唤出最小化的桌面目录窗口';
      badge.onclick = () => {
        fetch(BRIDGE_BASE + '/api/show', { method: 'POST' }).catch(() => {});
      };
    }
  } else {
    badge.textContent = '独立模式（可开Start.cmd联动）';
    badge.className = 'pill warn';
    badge.style.cursor = 'default';
    badge.title = '';
    badge.onclick = null;
  }

  const tabs = Array.from(tabMap.values());
  const list = $('list');
  list.replaceChildren();

  if (!tabs.length) {
    const empty = document.createElement('div');
    empty.className = 'empty';
    empty.textContent = scanningTabs
      ? '正在探测当前打开的课件标签页...'
      : '未检测到活动中的 ONLYOFFICE 课件标签页。\n请先切到在线 PDF/PPT 课件标签页等画面加载出来，再点「刷新」。';
    list.append(empty);
    $('scanAll').disabled = true;
    return;
  }

  $('scanAll').disabled = false;

  for (const t of tabs) {
    const card = document.createElement('div');
    card.className = 'card';

    const top = document.createElement('div');
    top.className = 'card-top';
    const title = document.createElement('div');
    title.className = 'title';
    title.title = t.title;
    title.textContent = t.title;
    const prog = document.createElement('div');
    prog.className = 'prog';
    prog.textContent = `${stateLabel(t.state)} · ${t.captured}/${t.totalPages} 页`;
    top.append(title, prog);

    const msg = document.createElement('div');
    msg.className = 'msg';
    msg.textContent = t.error ? ('错误：' + t.error) : (t.message || '不抢鼠标，支持真后台多开并发');

    const actions = document.createElement('div');
    actions.className = 'actions';

    const numLabel = document.createElement('span');
    numLabel.textContent = '总页数:';
    numLabel.style.fontSize = '12px';
    const numInput = document.createElement('input');
    numInput.type = 'number';
    numInput.min = '1';
    numInput.max = '999';
    numInput.value = String(t.totalPages || 66);
    numInput.style.width = '58px';
    numInput.disabled = (t.state === 'running');

    const btnMain = document.createElement('button');
    if (t.state === 'running') {
      btnMain.textContent = '⏸ 暂停';
      btnMain.className = 'amber';
      btnMain.onclick = () => pauseTab(t);
    } else if (t.state === 'paused') {
      btnMain.textContent = '▶ 继续';
      btnMain.className = 'primary';
      btnMain.onclick = () => startTab(t, parseInt(numInput.value, 10) || t.totalPages);
    } else {
      btnMain.textContent = t.state === 'completed' ? '↻ 重扫' : '▶ 后台扫描';
      btnMain.className = 'primary';
      btnMain.onclick = () => startTab(t, parseInt(numInput.value, 10) || t.totalPages);
    }

    actions.append(numLabel, numInput, btnMain);

    if (t.state === 'running' || t.state === 'paused') {
      const btnStop = document.createElement('button');
      btnStop.textContent = '停止';
      btnStop.className = 'danger';
      btnStop.onclick = () => stopTab(t);
      actions.append(btnStop);
    }

    const hasLocal = t.hasLocalPages || (t.localPages && t.localPages.length > 0);
    if (hasLocal && !t.desktopLinked && t.state !== 'running') {
      const btnDl = document.createElement('button');
      btnDl.textContent = '下载 PDF';
      btnDl.className = 'blue';
      btnDl.onclick = () => downloadLocal(t);
      actions.append(btnDl);
    }

    const btnDiag = document.createElement('button');
    btnDiag.textContent = '诊断';
    btnDiag.style.marginLeft = 'auto';
    btnDiag.onclick = async () => {
      btnDiag.disabled = true;
      await diagTab(t);
      btnDiag.disabled = false;
    };
    actions.append(btnDiag);

    card.append(top, msg, actions);
    list.append(card);
  }
}

async function pollSwTasks() {
  const swTasks = await pingServiceWorker();
  if (!swTasks) return;
  for (const st of swTasks) {
    const existing = tabMap.get(st.tabId);
    if (existing && existing.controller === 'popup') continue;
    tabMap.set(st.tabId, Object.assign({ localPages: [] }, existing || {}, st, { controller: 'sw' }));
  }
}

async function fullDiscover() {
  scanningTabs = true;
  setLoadingNote('1/2 正在连接桌面 6.1 通道与检测当前课件...');

  const [bridge, swTasks, allTabs] = await Promise.all([
    pingDesktopDirect(),
    pingServiceWorker(),
    chrome.tabs.query({}).catch(() => [])
  ]);
  bridgeInfo = bridge;
  if (swTasks) {
    for (const st of swTasks) {
      const ex = tabMap.get(st.tabId);
      if (ex && ex.controller === 'popup') continue;
      tabMap.set(st.tabId, Object.assign({ localPages: [] }, ex || {}, st, { controller: 'sw' }));
    }
  }

  // Clean out closed tabs
  const aliveIds = new Set(allTabs.map((t) => t.id));
  for (const id of Array.from(tabMap.keys())) {
    if (!aliveIds.has(id)) tabMap.delete(id);
  }

  const eligible = allTabs.filter((tab) => {
    if (!tab.id || !tab.url) return false;
    if (!/^https?:\/\//i.test(tab.url)) return false;
    if (tab.discarded || tab.status === 'unloaded') return false;
    return true;
  });

  // Sort active tab FIRST so the user's current courseware renders in < 80ms!
  eligible.sort((a, b) => (b.active ? 1 : 0) - (a.active ? 1 : 0));

  if (eligible.length > 0) {
    setLoadingNote(`2/2 正在检测 ${eligible.length} 个活动网页中的课件...`);
    // Probe active tab first and render immediately!
    const firstHit = await probeTabDirect(eligible[0]);
    if (firstHit) render();
    // Probe remaining tabs in parallel (capped by 950ms each)
    if (eligible.length > 1) {
      await Promise.all(eligible.slice(1).map((t) => probeTabDirect(t)));
    }
  }

  scanningTabs = false;
  render();
}

$('refresh').onclick = () => fullDiscover();

const pinBtn = $('pinWin');
if (pinBtn) {
  pinBtn.onclick = async () => {
    await chrome.windows.create({
      url: chrome.runtime.getURL('popup.html?pinned=1'),
      type: 'popup',
      width: 486,
      height: 540
    });
    window.close();
  };
}

$('scanAll').onclick = async () => {
  const tabs = Array.from(tabMap.values()).filter((t) => t.state !== 'running' && t.state !== 'completed');
  if (!tabs.length) return;
  if (!swAlive && !isPinned) {
    const cfg = getConfig(0);
    await chrome.windows.create({
      url: chrome.runtime.getURL(`popup.html?pinned=1&autostart=all&quality=${cfg.quality}&crop=${cfg.autoCrop ? 1 : 0}`),
      type: 'popup',
      width: 486,
      height: 540
    });
    window.close();
    return;
  }
  for (const t of tabs) {
    await startTab(t, t.totalPages);
  }
};

// Startup sequence
(async () => {
  const qParam = params.get('quality');
  if (qParam && $('quality')) $('quality').value = qParam;
  const cParam = params.get('crop');
  if (cParam !== null && $('autoCrop')) $('autoCrop').checked = (cParam !== '0');

  await fullDiscover();

  // Handle auto-start when popped out into persistent mini-window!
  const auto = params.get('autostart');
  if (isPinned && auto) {
    if (auto === 'all') {
      for (const t of tabMap.values()) {
        if (t.state !== 'running' && t.state !== 'completed') await startTab(t, t.totalPages);
      }
    } else {
      const tid = parseInt(auto, 10);
      const target = tabMap.get(tid);
      if (target) await startTab(target, parseInt(params.get('total') || '0', 10) || target.totalPages);
    }
  }
})();

// Lightweight 1-second poll: auto-discovers immediately if any tab URL changed or a new courseware tab opened!
let lastTabSignature = '';
setInterval(async () => {
  if (scanningTabs) return;
  try {
    const allTabs = await chrome.tabs.query({});
    const sig = allTabs
      .filter((t) => t.url && /^https?:\/\//i.test(t.url) && !t.discarded)
      .map((t) => `${t.id}:${t.url}`)
      .sort()
      .join('|');
    if (lastTabSignature && sig !== lastTabSignature) {
      lastTabSignature = sig;
      await fullDiscover();
      return;
    }
    lastTabSignature = sig;
  } catch (_) {}
  bridgeInfo = await pingDesktopDirect();
  await pollSwTasks();
  render();
}, 1000);
