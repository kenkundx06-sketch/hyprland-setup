#!/usr/bin/env node
/**
 * ferdium-force-notify.mjs
 *
 * Ferdium chạy các dịch vụ web trong webview. Khi cửa sổ đang mở (và đang
 * được focus), các web app tự động im lặng: chúng cho rằng người dùng đang
 * xem nội dung nên không bắn desktop notification nữa.
 *
 * Script này bám vào cổng DevTools của Ferdium (--remote-debugging-port=9224,
 * chỉ mở trên localhost) rồi vá đúng chỗ mà từng web app dùng để quyết định
 * "có báo hay không":
 *
 *   - Messenger (facebook.com/messages)
 *       VisibilityAPI.isVisibilityHidden() -> true
 *       Env.isMessengerDotComOnComet       -> true  (giả lập Messenger PWA)
 *
 *   - Zalo (chat.zalo.me)
 *       ifvisible.now() trả false khi được gọi từ createNotifyForMessages
 *       (chỉ ảnh hưởng nhánh báo tin, không ảnh hưởng trạng thái "đã xem")
 *
 *   - Outlook (outlook.cloud.microsoft)
 *       Theo dõi số thư chưa đọc của Hộp thư; tăng lên thì tự bắn
 *       Notification (Outlook web trong Electron không có Web Push).
 *
 *   - Gmail (mail.google.com)
 *       Theo dõi số thư chưa đọc trên title; chỉ bắn khi webview đang được
 *       focus (lúc đó Gmail tự chặn thông báo của nó).
 *
 * Chung cho tất cả:
 *   - Gộp các Notification trùng nhau (cùng tag, hoặc cùng tiêu đề + nội
 *     dung trong vài giây) để mỗi tin chỉ hiện đúng 1 popup.
 *   - Nối sự kiện bấm popup: Ferdium chỉ gọi được _onclick của
 *     WrapNotification, còn web app có thể dùng onclick hoặc
 *     addEventListener('click'). Bấm "View" sẽ chạy handler của app để mở
 *     đúng hội thoại / thư. Outlook và Gmail do script tự tạo notification
 *     nên được gắn handler mở thư tương ứng.
 */

const PORT = Number(process.env.FERDIUM_DEBUG_PORT || 9224);
const POLL_MS = 1500;

const DEDUPE = `
  // ---- Gộp notification trùng + nối sự kiện click ----
  // (Notification có thể chưa tồn tại ngay lúc document-start -> thử lại)
  function __fpnDedupe() {
    try {
      if (typeof window.Notification !== 'function') return false;
      // Nếu trang tự thay Notification sau khi ta vá thì bọc lại lớp mới.
      if (window.Notification.__fpn) return true;
      var NativeNotif = window.Notification;
      var seenTag = Object.create(null);
      var seenText = Object.create(null);

      // Ferdium chỉ chạy được _onclick của WrapNotification khi bấm popup.
      // Web app có thể đăng ký bằng onclick hoặc addEventListener('click'),
      // nên gom cả hai vào _onclick.
      function instrument(inst) {
        if (!inst || inst.__fpnInst) return inst;
        var direct = null;
        var clickFns = [];

        try {
          Object.defineProperty(inst, 'onclick', {
            configurable: true,
            enumerable: true,
            get: function () { return direct; },
            set: function (v) { direct = (typeof v === 'function') ? v : null; }
          });
        } catch (e) {}

        try {
          var origAdd = inst.addEventListener;
          if (typeof origAdd === 'function') {
            inst.addEventListener = function (type, fn, opts) {
              if (type === 'click' && typeof fn === 'function') {
                clickFns.push(fn);
                return;
              }
              return origAdd.call(inst, type, fn, opts);
            };
          }
          var origRemove = inst.removeEventListener;
          if (typeof origRemove === 'function') {
            inst.removeEventListener = function (type, fn, opts) {
              if (type === 'click') {
                var i = clickFns.indexOf(fn);
                if (i !== -1) clickFns.splice(i, 1);
                return;
              }
              return origRemove.call(inst, type, fn, opts);
            };
          }
        } catch (e) {}

        inst._onclick = function () {
          if (direct) { try { direct.call(inst); } catch (e) {} }
          for (var i = 0; i < clickFns.length; i++) {
            try { clickFns[i].call(inst, { type: 'click', target: inst }); } catch (e) {}
          }
        };

        // Nhiều web app tự close() sau vài giây; close() của WrapNotification
        // xoá _onclick nên popup sẽ mất tác dụng. Giữ lại dispatcher.
        try {
          var origClose = inst.close;
          inst.close = function () {
            var keep = inst._onclick;
            try { if (typeof origClose === 'function') origClose.call(inst); } catch (e) {}
            if (keep) inst._onclick = keep;
          };
        } catch (e) {}

        inst.__fpnInst = true;
        return inst;
      }

      var Wrapped = function (title, opts) {
        var text = String(title) + '|' + String((opts && opts.body) || '');
        var tag = (opts && opts.tag != null) ? ('tag:' + opts.tag) : null;
        var now = Date.now();
        var k;
        for (k in seenTag) { if (now - seenTag[k] > 10000) delete seenTag[k]; }
        for (k in seenText) { if (now - seenText[k] > 4000) delete seenText[k]; }

        var dup = (tag != null && seenTag[tag] != null && now - seenTag[tag] < 10000)
               || (seenText[text] != null && now - seenText[text] < 2500);
        if (dup) {
          return {
            close: function () {},
            addEventListener: function () {},
            removeEventListener: function () {},
            onclick: null,
            onclose: null,
            __deduped: true
          };
        }
        if (tag != null) seenTag[tag] = now;
        seenText[text] = now;
        return instrument(new NativeNotif(title, opts));
      };

      Wrapped.prototype = NativeNotif.prototype;
      Wrapped.__fpn = true;
      try {
        Object.defineProperty(Wrapped, 'permission', {
          configurable: true,
          get: function () { return NativeNotif.permission; }
        });
      } catch (e) {}
      Wrapped.requestPermission = function () {
        return NativeNotif.requestPermission.apply(NativeNotif, arguments);
      };
      try {
        window.__fpnNativeNotif = NativeNotif;
        window.Notification = Wrapped;
        window.__fpnNotif = true;
      } catch (e) {}
      return true;
    } catch (e) { return false; }
  }

  __fpnDedupe();
  setInterval(__fpnDedupe, 2000);
`;

const MESSENGER = `
  // ---- Messenger: giả lập PWA + trang đang ẩn ----
  try {
    if (!window.__fpnMediaPatched) {
      var origMM = window.matchMedia ? window.matchMedia.bind(window) : null;
      if (origMM) {
        window.matchMedia = function (q) {
          if (typeof q === 'string' && /\\(display-mode:\\s*standalone\\)/.test(q)) {
            return {
              matches: true, media: q, onchange: null,
              addListener: function () {}, removeListener: function () {},
              addEventListener: function () {}, removeEventListener: function () {},
              dispatchEvent: function () { return false; }
            };
          }
          return origMM(q);
        };
        window.__fpnMediaPatched = true;
      }
    }
  } catch (e) {}

  try {
    window.__fpnMark = window.__fpnMark || Date.now();

    var patchFb = function () {
      try {
        var req = window.require;
        if (typeof req !== 'function') return;
        var V = null, E = null;
        try { V = req('VisibilityAPI'); } catch (e) {}
        try { E = req('Env'); } catch (e) {}
        if (V && typeof V.isVisibilityHidden === 'function') {
          V.isVisibilityHidden = function () { return true; };
        }
        if (E && typeof E === 'object' && !window.__fpnEnvPatched) {
          try {
            Object.defineProperty(E, 'isMessengerDotComOnComet', {
              configurable: true,
              enumerable: true,
              // Trì hoãn ~8 giây để layout facebook.com khởi tạo bình thường
              // (header 56px), sau đó mới giả lập messenger.com cho cổng PWA.
              get: function () { return Date.now() - window.__fpnMark > 8000; },
              set: function () {}
            });
            window.__fpnEnvPatched = true;
          } catch (e) {}
        }
        try {
          var C = req('CometAppNavigationConstants');
          if (C) C.HEADER_HEIGHT = 56;
        } catch (e) {}
      } catch (e) {}
    };

    var beginFb = function () {
      var tries = 0;
      var timer = setInterval(function () {
        patchFb();
        if (++tries > 60) clearInterval(timer);
      }, 1000);
      patchFb();
    };

    if (document.readyState === 'complete') {
      setTimeout(beginFb, 1500);
    } else {
      window.addEventListener('load', function () { setTimeout(beginFb, 1500); });
    }
  } catch (e) {}
`;

const ZALO = `
  // ---- Zalo: chỉ đánh lừa nhánh quyết định báo tin ----
  try {
    if (!window.__fpnZalo) {
      window.__fpnZalo = true;
      var patchZalo = function () {
        var iv = window.ifvisible;
        if (!iv || typeof iv.now !== 'function') return false;
        if (iv.__fpnNow) return true;
        var origNow = iv.now;
        iv.now = function () {
          try {
            var stack = (new Error()).stack || '';
            // createNotifyForMessages gọi _isActive() -> focusDetector.isActive()
            // -> ifvisible.now(). Chỉ nhánh này cần coi như "không active".
            if (stack.indexOf('createNotifyForMessages') !== -1) return false;
          } catch (e) {}
          return origNow.apply(this, arguments);
        };
        iv.__fpnNow = true;
        return true;
      };
      var ztries = 0;
      var ztimer = setInterval(function () {
        if (patchZalo() || ++ztries > 240) clearInterval(ztimer);
      }, 500);
      patchZalo();
    }
  } catch (e) {}
`;

const OUTLOOK = `
  // ---- Outlook: theo dõi số thư chưa đọc của Hộp thư ----
  try {
    if (!window.__fpnOwa) {
      window.__fpnOwa = true;

      var owaNorm = function (s) {
        return String(s || '').replace(/\\s+/g, ' ').trim();
      };

      var owaInboxItem = function () {
        var items = document.querySelectorAll('[role="treeitem"]');
        for (var i = 0; i < items.length; i++) {
          var t = owaNorm(items[i].getAttribute('title'));
          if (!t) continue;
          if (/^(Hộp thư|Inbox)(\\s|$)/i.test(t)) return items[i];
        }
        return null;
      };

      var owaUnread = function () {
        var el = owaInboxItem();
        if (!el) return null;
        var m = owaNorm(el.getAttribute('title')).match(/\\((\\d[\\d.,]*)\\s*(?:chưa đọc|unread)\\)/i);
        return m ? parseInt(m[1].replace(/[.,]/g, ''), 10) : 0;
      };

      var owaInboxSelected = function () {
        var el = owaInboxItem();
        return !!el && el.getAttribute('aria-selected') === 'true';
      };

      var owaTopUnread = function () {
        var opts = document.querySelectorAll('[role="option"]');
        for (var i = 0; i < opts.length && i < 15; i++) {
          var l = owaNorm(opts[i].getAttribute('aria-label'));
          if (/^(Chưa đọc|Unread)(\\s|$)/i.test(l)) {
            return { label: l, convId: opts[i].getAttribute('data-convid') || null };
          }
        }
        return null;
      };

      var owaBody = function (label) {
        var b = String(label).replace(/^(Chưa đọc|Unread)\\s*/i, '');
        // Cắt phần preview sau giờ nhận thư: "8:50 SA ...", "1:15 CH ..."
        var parts = b.split(/\\s\\d{1,2}:\\d{2}\\s*(?:SA|CH|AM|PM)\\s/);
        b = (parts[0] || b).slice(0, 180);
        return owaNorm(b);
      };

      var owaOpen = function (convId) {
        var openTop = function () {
          var opts = document.querySelectorAll('[role="option"]');
          var firstUnread = null;
          for (var i = 0; i < opts.length && i < 40; i++) {
            var l = owaNorm(opts[i].getAttribute('aria-label'));
            if (convId && opts[i].getAttribute('data-convid') === convId) {
              opts[i].click();
              return;
            }
            if (!firstUnread && /^(Chưa đọc|Unread)(\\s|$)/i.test(l)) firstUnread = opts[i];
          }
          if (firstUnread) { firstUnread.click(); return; }
          var inbox = owaInboxItem();
          if (inbox && inbox.getAttribute('aria-selected') !== 'true') inbox.click();
        };

        var inbox = owaInboxItem();
        if (inbox && inbox.getAttribute('aria-selected') !== 'true') {
          inbox.click();
          setTimeout(openTop, 900);
        } else {
          openTop();
        }
      };

      var owaNotify = function (body, convId) {
        body = owaNorm(body);
        if (!body) return;
        var n;
        try {
          n = new Notification('Outlook', {
            body: body,
            tag: 'owa-' + Date.now(),
            renotify: false
          });
        } catch (e) { return; }
        try {
          n.onclick = function () {
            window.focus();
            owaOpen(convId);
          };
        } catch (e) {}
      };

      var owaLast = null;
      var owaTick = function () {
        var c = owaUnread();
        if (c == null) return;
        if (owaLast == null) { owaLast = c; return; }
        if (c > owaLast) {
          var top = owaInboxSelected() ? owaTopUnread() : null;
          owaNotify(top ? owaBody(top.label)
                        : 'Bạn có thư mới trong Hộp thư (' + c + ' chưa đọc)',
                    top ? top.convId : null);
        }
        owaLast = c;
      };

      // Chờ hộp thư đồng bộ xong rồi mới lấy mốc, tránh báo oan lúc khởi động.
      var owaStart = function () {
        owaTick();
        setInterval(owaTick, 2500);
      };
      if (document.readyState === 'complete') {
        setTimeout(owaStart, 8000);
      } else {
        window.addEventListener('load', function () { setTimeout(owaStart, 8000); });
      }
      window.__fpnOwaTest = function (body) {
        owaNotify(body || 'Thử thông báo Outlook');
      };
    }
  } catch (e) {}
`;

const GMAIL = `
  // ---- Gmail: theo dõi số thư chưa đọc, chỉ báo khi webview đang focus ----
  try {
    if (!window.__fpnGmail) {
      window.__fpnGmail = true;

      var gmNorm = function (s) {
        return String(s || '').replace(/\\s+/g, ' ').trim();
      };

      var gmUnread = function () {
        var m = String(document.title || '').match(/\\((\\d[\\d.,]*)\\)/);
        return m ? parseInt(m[1].replace(/[.,]/g, ''), 10) : 0;
      };

      var gmTopUnread = function () {
        var tr = document.querySelector('tr.zA.zE');
        if (!tr) return null;
        var pick = function (sel) {
          var e = tr.querySelector(sel);
          return e ? gmNorm(e.innerText || e.textContent) : '';
        };
        var sender = pick('.yW') || pick('.yX');
        var subject = pick('.y6') || pick('.bog');
        if (!sender && !subject) return null;
        var threadEl = tr.querySelector('span.bqe[data-legacy-thread-id]');
        return {
          body: (sender ? sender + ': ' : '') + (subject || ''),
          threadId: threadEl ? threadEl.getAttribute('data-legacy-thread-id') : null
        };
      };

      var gmOpen = function (threadId) {
        try {
          var el = null;
          if (threadId) {
            el = document.querySelector('span.bqe[data-legacy-thread-id="' + threadId + '"]');
            if (el) { el.click(); return; }
          }
          var row = document.querySelector('tr.zA.zE');
          if (row) {
            el = row.querySelector('span.bqe[data-legacy-thread-id]') || row.querySelector('.y6');
            if (el) { el.click(); return; }
            row.click();
            return;
          }
          if (String(location.hash).indexOf('#inbox') !== 0) location.hash = '#inbox';
        } catch (e) {}
      };

      var gmNotify = function (body, threadId) {
        body = gmNorm(body);
        if (!body) return;
        var n;
        try {
          n = new Notification('Gmail', {
            body: body,
            tag: 'gmail-' + Date.now(),
            renotify: false
          });
        } catch (e) { return; }
        try {
          n.onclick = function () {
            window.focus();
            gmOpen(threadId);
          };
        } catch (e) {}
      };

      var gmLast = null;
      var gmTick = function () {
        var c = gmUnread();
        if (gmLast == null) { gmLast = c; return; }
        if (c > gmLast) {
          // Khi unfocused, Gmail tự bắn thông báo -> tránh báo 2 lần.
          if (document.hasFocus()) {
            var top = gmTopUnread();
            gmNotify(top ? top.body : ('Bạn có ' + c + ' thư chưa đọc'),
                     top ? top.threadId : null);
          }
        }
        gmLast = c;
      };

      var gmStart = function () {
        gmTick();
        setInterval(gmTick, 2500);
      };
      if (document.readyState === 'complete') {
        setTimeout(gmStart, 6000);
      } else {
        window.addEventListener('load', function () { setTimeout(gmStart, 6000); });
      }
    }
  } catch (e) {}
`;

const TIKTOK = `
  try {
    if (typeof window.__fpnTiktokAllow === 'undefined') window.__fpnTiktokAllow = false;

    if (!window.__fpnTiktokGesture) {
      window.__fpnTiktokGesture = true;
      ['pointerdown','mousedown','touchstart','keydown','wheel'].forEach(function (ev) {
        window.addEventListener(ev, function (e) {
          // Chỉ tính thao tác thật của người dùng; bỏ qua event giả do trang tự bắn.
          if (e.isTrusted) window.__fpnTiktokAllow = true;
        }, true);
      });
    }

    var ttPause = function () {
      if (window.__fpnTiktokAllow) return;
      var vids = document.querySelectorAll('video');
      for (var i = 0; i < vids.length; i++) {
        try { vids[i].autoplay = false; } catch (e) {}
        try { if (!vids[i].paused) vids[i].pause(); } catch (e) {}
      }
    };

    if (!window.__fpnTiktok) {
      window.__fpnTiktok = true;
      var ttOrigPlay = HTMLMediaElement.prototype.play;
      HTMLMediaElement.prototype.play = function () {
        if (!window.__fpnTiktokAllow) {
          try { this.pause(); } catch (e) {}
          return Promise.resolve();
        }
        return ttOrigPlay.apply(this, arguments);
      };
      document.addEventListener('visibilitychange', function () {
        if (document.hidden) {
          window.__fpnTiktokAllow = false;
          var vids = document.querySelectorAll('video');
          for (var i = 0; i < vids.length; i++) { try { vids[i].pause(); } catch (e) {} }
        }
      });
      // Khi chuyển sang service khác / thu cửa sổ xuống tray, webview mất focus.
      // Kiểm tra mỗi giây để video không tiếp tục chạy ngầm.
      window.__fpnTiktokWatch = setInterval(function () {
        if (window.__fpnTiktokAllow && !document.hasFocus()) {
          window.__fpnTiktokAllow = false;
          var vids = document.querySelectorAll('video');
          for (var i = 0; i < vids.length; i++) { try { vids[i].pause(); } catch (e) {} }
        }
      }, 1000);
    }

    var ttScheduled = false;
    var ttSchedule = function () {
      if (ttScheduled) return;
      ttScheduled = true;
      setTimeout(function () { ttScheduled = false; ttPause(); }, 400);
    };
    if (!window.__fpnTiktokObs) {
      window.__fpnTiktokObs = new MutationObserver(ttSchedule);
      window.__fpnTiktokObs.observe(document.documentElement, { childList: true, subtree: true });
    }

    ttPause();
    setTimeout(ttPause, 500);
    setTimeout(ttPause, 1500);
    setTimeout(ttPause, 3000);
  } catch (e) {}
`;

const APPS = [
  { name: 'messenger', match: 'facebook.com/messages', body: MESSENGER },
  { name: 'zalo', match: 'chat.zalo.me', body: ZALO },
  { name: 'outlook', match: 'outlook.cloud.microsoft', body: OUTLOOK },
  { name: 'gmail', match: 'mail.google.com', body: GMAIL },
  { name: 'tiktok', match: 'tiktok.com', body: TIKTOK },
];

const makeInject = body => `(() => {\n${DEDUPE}\n${body}\n})();`;

const attached = new Set();
const log = (...a) => console.log(new Date().toISOString(), ...a);

function appFor(url) {
  return APPS.find(app => url.includes(app.match)) || null;
}

function attach(target, app) {
  if (attached.has(target.id)) return;
  attached.add(target.id);

  let ws;
  try {
    ws = new WebSocket(target.webSocketDebuggerUrl);
  } catch {
    attached.delete(target.id);
    return;
  }

  let nextId = 1;
  const pending = new Map();
  const send = (method, params = {}) =>
    new Promise(resolve => {
      const id = nextId++;
      pending.set(id, resolve);
      try { ws.send(JSON.stringify({ id, method, params })); }
      catch { resolve({}); }
    });

  const INJECT = makeInject(app.body);

  ws.onopen = async () => {
    try {
      await send('Page.enable');
      await send('Page.addScriptToEvaluateOnNewDocument', { source: INJECT });
      await send('Runtime.enable');
      await send('Runtime.evaluate', { expression: INJECT });
      log(`patched ${app.name}`, (target.url || '').slice(0, 90));
    } catch (e) {
      log('patch error', app.name, e && e.message);
    }
  };

  ws.onmessage = ev => {
    try {
      const msg = JSON.parse(ev.data);
      if (msg.id && pending.has(msg.id)) {
        pending.get(msg.id)(msg);
        pending.delete(msg.id);
      }
    } catch {}
  };

  ws.onclose = () => { attached.delete(target.id); };
  ws.onerror = () => { try { ws.close(); } catch {} };
}

async function tick() {
  let list;
  try {
    const res = await fetch(`http://127.0.0.1:${PORT}/json/list`, {
      signal: AbortSignal.timeout(3000),
    });
    list = await res.json();
  } catch {
    return; // Ferdium chưa chạy / chưa bật debug port
  }
  for (const t of list) {
    const url = t.url || '';
    if (!url) continue;
    if (url.endsWith('sw.js') || url.includes('serviceworker')) continue;
    if (t.type && t.type !== 'page' && t.type !== 'webview') continue;
    const app = appFor(url);
    if (!app) continue;
    attach(t, app);
  }
}

log(`watching Ferdium on 127.0.0.1:${PORT} for ${APPS.map(a => a.name).join(', ')}`);
tick();
setInterval(tick, POLL_MS);
