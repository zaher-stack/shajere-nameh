/* Service Worker: Push notifications + E2EE preview + immutable engine/asset cache */
var ENGINE_CACHE = 'bgb-engine-v1';
var JS_CACHE = 'bgb-bundle-v1';

function isImmutableEngineAsset(pathname) {
  return pathname.indexOf('/canvaskit/') === 0 ||
    pathname.indexOf('/assets/assets/fonts/') === 0 ||
    pathname.indexOf('/icons/') === 0 ||
    pathname === '/favicon.png';
}

function isVersionedMainJs(url) {
  return url.pathname === '/main.dart.js' && url.searchParams.has('v');
}

self.addEventListener('install', function () { self.skipWaiting(); });
self.addEventListener('activate', function (e) {
  e.waitUntil(
    caches.keys().then(function (ks) {
      return Promise.all(
        ks.filter(function (k) {
          return k.indexOf('bgb-static-') === 0 || k.indexOf('flutter-') === 0;
        }).map(function (k) { return caches.delete(k); })
      );
    }).then(function () { return self.clients.claim(); })
  );
});

self.addEventListener('fetch', function (e) {
  var req = e.request;
  if (req.method !== 'GET') return;
  var url;
  try { url = new URL(req.url); } catch (_) { return; }
  if (url.origin !== self.location.origin) return;

  // هرگز HTML، کنترل نسخه، API یا WebSocket را کش نکن
  if (isImmutableEngineAsset(url.pathname)) {
    e.respondWith(
      caches.open(ENGINE_CACHE).then(function (cache) {
        return cache.match(req).then(function (hit) {
          if (hit) return hit;
          return fetch(req).then(function (resp) {
            if (resp && resp.ok && resp.status === 200) {
              try { cache.put(req, resp.clone()); } catch (_) {}
            }
            return resp;
          });
        });
      })
    );
    return;
  }

  // کش هوشمند برای باندل نسخه‌دار main.dart.js?v=... (فقط آخرین نسخه نگه داشته می‌شود)
  if (isVersionedMainJs(url)) {
    e.respondWith(
      caches.open(JS_CACHE).then(function (cache) {
        return cache.match(req).then(function (hit) {
          if (hit) return hit;
          return fetch(req).then(function (resp) {
            if (resp && resp.ok && resp.status === 200) {
              var clone = resp.clone();
              cache.keys().then(function (keys) {
                keys.forEach(function (k) {
                  if (k.url !== req.url) cache.delete(k);
                });
                cache.put(req, clone);
              }).catch(function () {});
            }
            return resp;
          });
        });
      })
    );
  }
});
function readSwCfg() {
  return new Promise(function (res) {
    try {
      var req = indexedDB.open('bgb_sw_cfg', 1);
      req.onupgradeneeded = function (e) { try { e.target.result.createObjectStore('kv'); } catch (_) {} };
      req.onerror = function () { res({}); };
      req.onsuccess = function (e) {
        try {
          var tx = e.target.result.transaction('kv', 'readonly'), st = tx.objectStore('kv');
          var r1 = st.get('uid'), r2 = st.get('secret');
          tx.oncomplete = function () { res({ uid: r1.result || '', secret: r2.result || '' }); };
          tx.onerror = function () { res({}); };
        } catch (_) { res({}); }
      };
    } catch (_) { res({}); }
  });
}
function b64ToBytes(b) { var s = atob(b), u = new Uint8Array(s.length); for (var i = 0; i < s.length; i++) u[i] = s.charCodeAt(i); return u; }
async function decryptBgb1(enc, pass) {
  try {
    if (!enc || !enc.startsWith('BGB1:') || !pass || !self.crypto || !self.crypto.subtle) return null;
    var bl = b64ToBytes(enc.slice(5)); if (bl.length < 45) return null;
    var k0 = await crypto.subtle.importKey('raw', new TextEncoder().encode(pass), 'PBKDF2', false, ['deriveKey']);
    var k = await crypto.subtle.deriveKey({ name: 'PBKDF2', salt: bl.slice(0, 16), iterations: 100000, hash: 'SHA-256' }, k0, { name: 'AES-GCM', length: 256 }, false, ['decrypt']);
    return JSON.parse(new TextDecoder().decode(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: bl.slice(16, 28), tagLength: 128 }, k, bl.slice(28))));
  } catch (_) { return null; }
}
async function fetchRealPreview(ch, msgId, ft, fb) {
  try {
    var cfg = await readSwCfg(); if (!cfg.secret || !ch || ch === 'call') return { title: ft, body: fb };
    var hdrs = {}; if (cfg.uid) hdrs['X-User-Id'] = cfg.uid;
    var resp = await fetch('/api/channels/' + encodeURIComponent(ch) + '/messages?limit=5', { headers: hdrs });
    if (!resp.ok) return { title: ft, body: fb };
    var rows = (await resp.json()).messages || [];
    for (var i = rows.length - 1; i >= 0; i--) {
      var r = rows[i]; if (msgId && r.msg_id && r.msg_id !== msgId) continue;
      var m = await decryptBgb1(r.body || '', cfg.secret); if (!m || m.dl == '1') continue;
      var ty = m.ty || ''; if (ty && ty !== 'msg') continue;
      if (cfg.uid && m.i && m.i === cfg.uid) return null;
      if (m.to && cfg.uid && m.to !== cfg.uid) return null;
      var tx = (m.x || '').toString().trim();
      return { title: m.n || ft, body: tx || (m.img ? 'تصویر فرستاد' : (m.aud ? 'پیام صوتی فرستاد' : (m.fil ? 'فایل فرستاد' : fb))) };
    }
    return { title: ft, body: fb };
  } catch (_) { return { title: ft, body: fb }; }
}
self.addEventListener('notificationclick', function (e) {
  var a = e.action || '', d = e.notification.data || {}; e.notification.close(); if (a === 'reject') return;
  var t = d.url || '/';
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (list) {
    if (d.ch === 'call' && t.indexOf('/call') >= 0 && self.clients.openWindow) return self.clients.openWindow(t);
    for (var i = 0; i < list.length; i++) if ('focus' in list[i]) return list[i].focus();
    if (self.clients.openWindow) return self.clients.openWindow(t);
  }));
});
self.addEventListener('push', function (e) {
  var d = {}; try { d = e.data ? e.data.json() : {}; } catch (_) { d = { title: 'بگ‌زاده‌های بانه', body: e.data ? e.data.text() : '' }; }
  var isCall = d.ch === 'call', ft = d.title || 'بگ‌زاده‌های بانه', fb = d.body || '';
  e.waitUntil((async function () {
    var cs = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    if (!isCall) for (var i = 0; i < cs.length; i++) if (cs[i].focused) return;
    var title = ft, body = fb;
    if (!isCall && d.ch) { var real = await fetchRealPreview(d.ch, d.id || '', ft, fb); if (real === null) return; title = real.title; body = real.body; }
    var o = { body: body, icon: d.icon || '/icons/Icon-192.png', badge: d.badge || '/icons/badge-96.png', tag: d.tag || ('bgb-' + (d.ch || 'msg')), renotify: isCall, requireInteraction: isCall, vibrate: isCall ? [300,150,300,150,300] : [120,60,120], data: { url: d.url || '/', ch: d.ch || '' } };
    if (isCall) o.actions = d.actions || [{ action: 'accept', title: 'پاسخ' }, { action: 'reject', title: 'رد تماس' }];
    return self.registration.showNotification(title, o);
  })());
});
