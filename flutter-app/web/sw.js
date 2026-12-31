/* Service Worker v2 — کش نسخه‌دار، مانیفست هش‌دار، خودترمیمی کامل.
   اصول طراحی:
   ۱) نام کش‌ها نسخه‌دار است (bgb-v<VER>) و در activate همهٔ کش‌های قدیمی bgb-* و flutter-*
      پاک می‌شوند؛ دادهٔ مسموم یا باگ کش نسخهٔ قبلی هرگز به نسخهٔ جدید سرایت نمی‌کند.
   ۲) تنها مرجع کش، مانیفست دارایی‌ها با SHA-256 است که دیپلو تولید می‌کند. بایت‌های
      مهاجرت‌کرده از کش قبلی با هش واقعی‌شان راستی‌آزمایی می‌شوند؛ بایت HTML به‌جای
      دارایی هرگز کش نمی‌شود. فایل‌های بی‌تغییر بین نسخه‌ها بدون دانلود از کش قبلی
      کپی می‌شوند (صرفه‌جویی ترافیک) و فقط تغییرکرده‌ها از شبکه می‌آیند.
   ۳) مسیرهای کنترلی (/api/ و /ws و /call و /appmeta/ و /version.json) و همهٔ متدهای
      غیر GET دست‌نخورده از SW رد می‌شوند؛ چت و چک آپدیت هیچ‌وقت گیر کش نمی‌شوند.
   ۴) پوسته: هم‌نسخه → فوری از کش + رفرش پس‌زمینه؛ ناهم‌نسخه → اول شبکه، کش فقط آفلاین.
   ۵) هر خطای SW به شبکهٔ مستقیم برمی‌گردد؛ SW نباید هیچ درخواستی را بشکند.
   موتور دانلود تکه‌ای/جریانی مقاوم (fetchAssetSmart و…) همان موتور قبلی است. */
var SW_VERSION = '__BGB_SW_VERSION__';
if (!SW_VERSION || SW_VERSION.indexOf('__BGB') === 0) SW_VERSION = 'dev';
var VER = SW_VERSION;
var META_CACHE = 'bgb-meta';
var CACHE = 'bgb-v-' + VER;
var META_MANIFEST_KEY = '/asset-manifest.json';
var MANIFEST_FRESH_MS = 600000;
var stickyOrigin = null;

function canon(path) { return self.location.origin + path; }

function guessCT(path) {
  if (path.slice(-5) === '.wasm') return 'application/wasm';
  if (path.slice(-3) === '.js' || path.slice(-4) === '.mjs') return 'text/javascript; charset=utf-8';
  if (path.slice(-5) === '.html') return 'text/html; charset=utf-8';
  if (path.slice(-5) === '.json') return 'application/json';
  if (path.slice(-4) === '.png') return 'image/png';
  if (path.slice(-4) === '.otf') return 'font/otf';
  if (path.slice(-4) === '.ttf') return 'font/ttf';
  if (path.slice(-4) === '.svg') return 'image/svg+xml';
  if (path.slice(-4) === '.css') return 'text/css; charset=utf-8';
  if (path.slice(-4) === '.txt') return 'text/plain; charset=utf-8';
  return 'application/octet-stream';
}

async function sha256Hex(buf) {
  try {
    if (!self.crypto || !self.crypto.subtle) return null;
    var d = await crypto.subtle.digest('SHA-256', buf);
    var u = new Uint8Array(d), out = '';
    for (var i = 0; i < u.length; i++) out += ('0' + u[i].toString(16)).slice(-2);
    return out;
  } catch (_) { return null; }
}

function fetchTimeout(input, ms, init) {
  var ctrl = (typeof AbortController !== 'undefined') ? new AbortController() : null;
  var t = ctrl ? setTimeout(function () { try { ctrl.abort(); } catch (_) {} }, ms) : null;
  var opts = {};
  if (init) { for (var k in init) opts[k] = init[k]; }
  if (ctrl) opts.signal = ctrl.signal;
  return fetch(input, opts).then(function (r) { if (t) clearTimeout(t); return r; },
    function (e) { if (t) clearTimeout(t); throw e; });
}

function manifestUrls() {
  var out = [], seen = {};
  function push(o) { var u = o + META_MANIFEST_KEY; if (!seen[u]) { seen[u] = 1; out.push(u); } }
  push(self.location.origin);
  HOSTS.forEach(push);
  return out;
}

var manifest = null, manifestP = null, lastManifestFetch = 0;

async function readMetaManifest() {
  try {
    var mc = await caches.open(META_CACHE);
    var hit = await mc.match(canon(META_MANIFEST_KEY));
    if (!hit) return null;
    var j = await hit.json();
    return (j && j.files && typeof j.files === 'object') ? j : null;
  } catch (_) { return null; }
}

async function storeMetaManifest(m) {
  try {
    var mc = await caches.open(META_CACHE);
    await mc.put(canon(META_MANIFEST_KEY), new Response(JSON.stringify(m), { headers: { 'Content-Type': 'application/json' } }));
  } catch (_) {}
}

async function fetchManifest() {
  var urls = manifestUrls();
  for (var i = 0; i < urls.length; i++) {
    try {
      var r = await fetchTimeout(urls[i], 9000, { cache: 'no-store' });
      if (!r || !r.ok) continue;
      var j = await r.clone().json();
      if (j && j.files && typeof j.files === 'object') return j;
    } catch (_) {}
  }
  return null;
}

function ensureManifest() {
  if (manifest) return Promise.resolve(manifest);
  if (!manifestP) {
    manifestP = (async function () {
      var m = await readMetaManifest();
      if (m && m.version === VER) { manifest = m; lastManifestFetch = Date.now(); return m; }
      var fresh = await fetchManifest();
      if (fresh && fresh.version === VER) {
        manifest = fresh; lastManifestFetch = Date.now();
        await storeMetaManifest(fresh);
        return manifest;
      }
      // مانیفست ناهم‌نسخه (سرور جلوتر از SW است) برای روتینگ به کار نمی‌رود؛
      // صفحه با چک نسخه خودش را تازه می‌کند. آفلاین: آخرین مانیفست ذخیره‌شده.
      if (m) { manifest = m; lastManifestFetch = Date.now(); }
      return manifest;
    })();
    manifestP.then(function () { manifestP = null; }, function () { manifestP = null; });
  }
  return manifestP;
}

async function refreshManifestBg() {
  if (Date.now() - lastManifestFetch < MANIFEST_FRESH_MS) return;
  try {
    var fresh = await fetchManifest();
    if (fresh && fresh.version === VER) {
      manifest = fresh; lastManifestFetch = Date.now();
      await storeMetaManifest(fresh);
    }
  } catch (_) {}
}

// کپی فایل‌های بی‌تغییر از کش‌های نسخهٔ قبلی — فقط با هش واقعیِ بایت‌ها.
// کش مسموم نسخهٔ قبلی (HTML به‌جای wasm و…) این‌جا گیر می‌افتد و وارد کش جدید نمی‌شود.
async function migrateAssets(man) {
  try {
    var cache = await caches.open(CACHE);
    var names = await caches.keys();
    var sources = [];
    for (var i = 0; i < names.length; i++) {
      var n = names[i];
      if (n === CACHE || n === META_CACHE) continue;
      if (n.indexOf('bgb-') !== 0 && n.indexOf('flutter-') !== 0) continue;
      try { sources.push(await caches.open(n)); } catch (_) {}
    }
    if (!sources.length) return;
    var byPath = {};
    for (var s = 0; s < sources.length; s++) {
      var ks = [];
      try { ks = await sources[s].keys(); } catch (_) {}
      for (var k = 0; k < ks.length; k++) {
        try {
          var p = new URL(ks[k].url).pathname;
          if (!byPath[p]) byPath[p] = { c: sources[s], k: ks[k] };
        } catch (_) {}
      }
    }
    for (var path in man.files) {
      var entry = man.files[path];
      var src = byPath[path];
      if (!src || !entry || !entry.sha256) continue;
      try {
        if (await cache.match(canon(path))) continue;
        var resp = await src.c.match(src.k, { ignoreSearch: true });
        if (!resp) continue;
        var buf = await resp.clone().arrayBuffer();
        var h = await sha256Hex(buf);
        if (h === entry.sha256) {
          await cache.put(canon(path), new Response(buf, { status: 200, headers: { 'Content-Type': guessCT(path) } }));
        }
      } catch (_) {}
    }
  } catch (_) {}
}

function shellVersionOf(text) {
  try {
    var m = /flutter_bootstrap\.js\?v=([0-9][^"'\s]*)/.exec(text);
    if (m) return m[1];
    var m2 = /class="sp-ver">v?([0-9][^<]*?)</.exec(text);
    if (m2) return m2[1].trim();
  } catch (_) {}
  return '';
}

async function shellVersionOfResp(resp) {
  try { return shellVersionOf(await resp.clone().text()); } catch (_) { return ''; }
}

function isHtmlResp(resp) {
  try { return (resp.headers.get('content-type') || '').toLowerCase().indexOf('html') >= 0; } catch (_) { return false; }
}

async function refreshShell(cache) {
  try {
    var resp = await fetchTimeout(canon('/index.html'), 15000, { cache: 'no-store' });
    if (resp && resp.ok && isHtmlResp(resp)) {
      await cache.put(canon('/index.html'), resp.clone());
    }
  } catch (_) {}
}

async function handleShell(req, bg) {
  var cache = await caches.open(CACHE);
  var cached = null;
  try { cached = await cache.match(canon('/index.html')); } catch (_) {}
  if (cached) {
    var ver = await shellVersionOfResp(cached);
    if (ver && ver === VER) {
      // هم‌نسخه: فوری از کش (بازشدن آنی) + رفرش پس‌زمینه (با waitUntil زنده می‌ماند)
      if (bg) bg.push(refreshShell(cache)); else refreshShell(cache);
      return cached;
    }
    // ناهم‌نسخه (پوستهٔ نسخهٔ قبلی، شاید باگ‌دار): اول شبکه؛ کش فقط آخرین سنگر آفلاین
    var urls = candidateUrls(req.url);
    for (var i = 0; i < urls.length; i++) {
      try {
        var r = await fetchTimeout(urls[i], 20000, { cache: 'no-store' });
        if (r && r.ok && isHtmlResp(r)) {
          try { await cache.put(canon('/index.html'), r.clone()); } catch (_) {}
          return r;
        }
      } catch (_) {}
    }
    return cached;
  }
  var urls2 = candidateUrls(req.url);
  var lastErr = null;
  for (var j = 0; j < urls2.length; j++) {
    try {
      var r2 = await fetchTimeout(urls2[j], 20000, { cache: 'no-store' });
      if (r2 && r2.ok) {
        try { await cache.put(canon('/index.html'), r2.clone()); } catch (_) {}
        return r2;
      }
    } catch (e) { lastErr = e; }
  }
  throw lastErr || new Error('shell unavailable');
}

var inflight = {};

async function handleStatic(req, url) {
  var path = url.pathname;
  var man = await ensureManifest();
  if (!man || !man.files || !man.files[path]) {
    // خارج از مانیفست این نسخه: شبکه + کش HTTP مرورگر (مثلاً data.enc با هدر خودش)
    return fetch(req);
  }
  var entry = man.files[path];
  var cache = await caches.open(CACHE);
  try {
    var hit = await cache.match(canon(path), { ignoreSearch: true });
    if (hit) return hit;
  } catch (_) {}
  if (!inflight[path]) {
    inflight[path] = (async function () {
      var resp = await fetchAssetSmart(req);
      var buf = await resp.clone().arrayBuffer();
      var ct = resp.headers.get('content-type') || guessCT(path);
      var expectHtml = path.slice(-5) === '.html';
      if (resp.ok && isHtmlResp(resp) && !expectHtml) {
        // سرور به‌جای دارایی HTML برگرداند (try_files) — هرگز کش نکن و HTML را هم تحویل نده
        return new Response('asset unavailable: ' + path, { status: 502, headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
      }
      var store = resp.ok;
      if (store && entry.sha256) {
        var h = await sha256Hex(buf);
        store = !h || h === entry.sha256;
      }
      if (store) {
        try { await cache.put(canon(path), new Response(buf, { status: 200, headers: { 'Content-Type': ct } })); } catch (_) {}
      }
      return new Response(buf, { status: resp.status, statusText: resp.statusText, headers: { 'Content-Type': ct } });
    })();
    var p = inflight[path];
    var clear = function () { if (inflight[path] === p) delete inflight[path]; };
    p.then(clear, clear);
  }
  var r = await inflight[path];
  try { return r.clone(); } catch (_) { return r; }
}

// پس از اولین رندر: بقیهٔ دارایی‌های مانیفست (فونت، آیکون، قطعه‌های تنبل) در پس‌زمینه
// کامل می‌شوند تا بازدید بعدی همه‌چیز فوری از کش بیاید. روی ذخیرهٔ داده/2G انجام نمی‌شود.
async function idleTopUp() {
  try {
    var conn = (typeof navigator !== 'undefined') ? navigator.connection : null;
    if (conn && (conn.saveData || /(^|-)2g$/.test(conn.effectiveType || ''))) return;
  } catch (_) {}
  var man = await ensureManifest();
  if (!man || !man.files) return;
  var cache = await caches.open(CACHE);
  for (var path in man.files) {
    if (path === '/index.html') continue;
    if (path.slice(-8) === '.symbols') continue; // فقط دیباگ؛ در کش نگه ندار
    try {
      var hit = await cache.match(canon(path), { ignoreSearch: true });
      if (hit) continue;
      await handleStatic(new Request(canon(path)), new URL(canon(path)));
    } catch (_) {}
  }
}

// دانلود کامل دارایی‌های نسخه هنگام نصب (مثل نصب اپ اندروید): یک بار کامل و با
// راستی‌آزمایی هش در کش محلی می‌نشیند؛ ورودهای بعدی از کش می‌آیند و فقط اگر
// فایلی از کش حذف شده باشد دوباره دانلود می‌شود. فایل‌های symbols (فقط دیباگ)
// در کش نگه داشته نمی‌شوند تا حجم کش و مصرف ترافیک کم بماند.
async function precacheAll(man) {
  try {
    var cache = await caches.open(CACHE);
    for (var path in man.files) {
      if (path === '/index.html') continue;
      if (path.slice(-8) === '.symbols') continue;
      try {
        var hit = await cache.match(canon(path), { ignoreSearch: true });
        if (hit) continue;
        await handleStatic(new Request(canon(path)), new URL(canon(path)));
      } catch (_) {}
    }
  } catch (_) {}
}

// install: مانیفست تازه + مهاجرت دیسکی فایل‌های بی‌تغییر + دانلود کامل بقیه.
// skipWaiting آخر کار است تا activate کش‌های قبلی را قبل از مهاجرت پاک نکند.
self.addEventListener('install', function (e) {
  e.waitUntil((async function () {
    try {
      var man = await fetchManifest();
      if (man && man.version === VER) {
        manifest = man; lastManifestFetch = Date.now();
        await storeMetaManifest(man);
        await migrateAssets(man);
        await precacheAll(man);
      }
    } catch (_) {}
    try { await self.skipWaiting(); } catch (_) {}
  })());
});

self.addEventListener('activate', function (e) {
  e.waitUntil((async function () {
    try {
      var ks = await caches.keys();
      await Promise.all(ks.filter(function (k) {
        if (k === CACHE || k === META_CACHE) return false;
        return k.indexOf('bgb-') === 0 || k.indexOf('flutter-') === 0;
      }).map(function (k) { return caches.delete(k).catch(function () {}); }));
    } catch (_) {}
    try {
      var mm = await readMetaManifest();
      if (mm && mm.version !== VER) {
        var mc = await caches.open(META_CACHE);
        await mc.delete(canon(META_MANIFEST_KEY));
      }
    } catch (_) {}
    try { await self.clients.claim(); } catch (_) {}
    try {
      var cs = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      cs.forEach(function (c) { try { c.postMessage({ type: 'bgb-sw-updated', version: VER }); } catch (_) {} });
    } catch (_) {}
  })());
});

function isPassthroughPath(path) {
  return path === '/api' || path.indexOf('/api/') === 0 ||
    path === '/ws' || path === '/call' || path.indexOf('/appmeta/') === 0 ||
    path === '/version.json' || path === '/health' ||
    path === META_MANIFEST_KEY || path === '/sw.js' || path === '/manifest.json';
}

self.addEventListener('fetch', function (e) {
  var req = e.request;
  if (!req || req.method !== 'GET') return;
  var url;
  try { url = new URL(req.url); } catch (_) { return; }
  if (url.protocol !== 'https:' && url.protocol !== 'http:') return;
  var sameOrigin = url.origin === self.location.origin;
  var knownHost = HOSTS.indexOf(url.origin) >= 0;
  if (!sameOrigin && !knownHost) return;
  try { if (req.headers && req.headers.has && req.headers.has('range')) return; } catch (_) {}
  var path = url.pathname;
  // مسیرهای کنترلی هرگز گیر کش نمی‌شوند: چت، تماس، آپدیت و متادیتا همیشه مستقیم از شبکه
  if (sameOrigin && isPassthroughPath(path)) return;
  if (sameOrigin && (req.mode === 'navigate' || path === '/')) {
    var bg = [];
    var handled = handleShell(req, bg);
    e.respondWith(handled.catch(function () { return fetch(req.url, { cache: 'no-store' }); }));
    e.waitUntil(handled.then(function () { return Promise.all(bg); }, function () {}).then(function () { return refreshManifestBg(); }));
    return;
  }
  e.respondWith(handleStatic(req, url).catch(function () { return fetch(req); }));
});

self.addEventListener('message', function (e) {
  var d = (e && e.data) || {};
  if (d.type === 'bgb-idle-precache') {
    e.waitUntil(idleTopUp());
  } else if (d.type === 'bgb-skip-waiting') {
    try { self.skipWaiting(); } catch (_) {}
  }
});

var HOSTS = [
  'https://shajare.payeshschool.ir',
  'https://bagzadeh.payeshschool.ir',
  'https://85.133.145.228'
];

function orderedOrigins(preferred) {
  var out = [];
  function push(o) { if (o && HOSTS.indexOf(o) >= 0 && out.indexOf(o) < 0) out.push(o); }
  push(stickyOrigin);
  push(preferred);
  push(self.location.origin);
  HOSTS.forEach(push);
  return out;
}

function candidateUrls(input) {
  var u = null;
  try { u = new URL(typeof input === 'string' ? input : input.url); } catch (_) { return [input]; }
  if (HOSTS.indexOf(u.origin) < 0) return [u.href];
  var pathQ = u.pathname + u.search;
  return orderedOrigins(u.origin).map(function (o) { return o + pathQ; });
}

function originOf(urlStr) {
  try { return new URL(urlStr).origin; } catch (_) { return null; }
}

// اولین «موفقیت» در race (نه اولین نتیجه): ردشدن سریعِ یک میزبان نباید race را ببرد
function firstSuccess(promises) {
  return new Promise(function (resolve) {
    var done = false, remaining = promises.length;
    if (!remaining) { resolve(null); return; }
    promises.forEach(function (p) {
      p.then(function (v) { if (!done) { done = true; resolve(v); } },
        function () { if (--remaining === 0 && !done) { done = true; resolve(null); } });
    });
  });
}

// پیشرفت واقعی دانلود به صفحه (اسپلش درصدِ بایتی نشان می‌دهد، نه فقط تایمر)
function notifyProgress(path, got, total) {
  try {
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (cs) {
      cs.forEach(function (c) { try { c.postMessage({ type: 'bgb-progress', path: path, got: got, total: total }); } catch (_) {} });
    }).catch(function () {});
  } catch (_) {}
}

// بودجهٔ زمانی مشترک هر دارایی بین فاز تکه‌ای و جریانی
function budgetLeft(ctx) { return ctx ? (ctx.deadline - Date.now()) : 1e12; }
function extendBudget(ctx) {
  if (ctx) ctx.deadline = Math.min(ctx.hardCap, Math.max(ctx.deadline, Date.now() + 30000));
}





// نگه‌داشتن فقط ۳ نسخهٔ اخیر از هر باندل نسخه‌دار (پوستهٔ SWR برای نسخهٔ قبلی هم باندل لازم دارد)


// دانلود هوشمند دارایی‌ها: روی تونل‌های VPN ناپایدار (مثل Lantern) دو خرابی دیده شده:
// ۱) وسط دانلود چند مگابایتی جریان کاملاً می‌ایستد (بدون خطا)؛
// ۲) جریان فقط «چکه» می‌کند (چند KB در ثانیه) و ساعت‌ها طول می‌کشد.
// راه‌حل اصلی: دانلود تکه‌ای با Range (هر تکه ۱۲۸KB، تا ۴ تلاش برای هر تکه) —
// درخواست‌های کوچک روی همان تونل سالم رد می‌شوند و تکهٔ گرفتار فقط خودش retry می‌شود.
// اگر سرور Range ندهد یا بایت‌ها فشرده (gzip/zstd/…) باشند، خروجی اسمبل و با
// DecompressionStream باز می‌شود؛ در نبود آن دانلود جریانی با پایش پیشرفت اجرا می‌شود:
// قطع پس از ۱۰ث بی‌بایتی یا چکهٔ کندتر از ۲۴KB/s، حداکثر ۳ تلاش (سقف تلاش ۹۰ث).
async function fetchAssetSmart(input, stallMs) {
  stallMs = stallMs || 10000;
  // یک بودجهٔ زمانی سراسری برای این دارایی: فاز تکه‌ای و جریانی از یک سقف مشترک
  // کم می‌کنند تا چرخهٔ تلاشِ ناموفق دقایق کش نیاید؛ پیشرفت واقعی (تکهٔ کامل)
  // سقف را تمدید می‌کند ولی سقف سخت هر تلاشی را بالاخره می‌بندد.
  // تفکیک «بارگذاری اولیه» از «بازیابی»: دارایی‌های حیاتی بوت سقف کوتاه‌تری دارند
  // (کاربر نباید دقیقه‌ها پشت اسپلش بماند؛ شکستِ زودهنگام یعنی دکمهٔ تلاش مجدد و
  // شانس سوییچ میزبان)، دارایی‌های زمان اجرا (فونت/آیکون و…) صبورانه‌ترند چون
  // برنامه آن‌وقت usable است و بازیابی در پس‌زمینه معنا دارد.
  var _u0 = null;
  try { _u0 = new URL(typeof input === 'string' ? input : input.url); } catch (_) {}
  var _p0 = _u0 ? _u0.pathname : '';
  var _boot = _p0 === '/main.dart.js' || _p0 === '/main.dart.wasm' || _p0 === '/flutter.js' || _p0 === '/flutter_bootstrap.js' || _p0.indexOf('/canvaskit/') === 0;
  var ctx = _boot ? { deadline: Date.now() + 90000, hardCap: Date.now() + 600000 }
                  : { deadline: Date.now() + 150000, hardCap: Date.now() + 900000 };
  try {
    var chunked = await fetchChunked(input, stallMs, ctx);
    if (chunked) return chunked;
  } catch (e) {}
  var urls = candidateUrls(input);
  var lastErr = null;
  for (var attempt = 0; attempt < 3; attempt++) {
    if (budgetLeft(ctx) < 2000) break;
    try {
      return await fetchStreamed(urls[attempt % urls.length], stallMs, ctx);
    } catch (e) {
      lastErr = e;
      if (attempt < 2) await new Promise(function (r) { setTimeout(r, 700 * (attempt + 1)); });
    }
  }
  throw lastErr || new Error('asset budget exhausted');
}

function swSleep(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }

function cleanChunkHeaders(resp, len) {
  var h = new Headers();
  try {
    resp.headers.forEach(function (v, k) {
      var lk = k.toLowerCase();
      if (lk === 'content-range' || lk === 'content-length' || lk === 'content-encoding') return;
      h.set(k, v);
    });
  } catch (_) {}
  h.set('Content-Length', String(len));
  return h;
}

// آیا این مرورگر می‌تواند این قالب فشرده‌سازی را با DecompressionStream باز کند؟
// (zstd در Firefox و Safariهای قدیمی نیست — در این صورت تکه‌ای را همان تکهٔ
// اول قطع می‌کنیم تا پهنای باند اسمبلِ بی‌سرانجام هدر نرود و سریع به مسیر
// جریانی (که مرورگر خودش دیکود می‌کند) برگردیم.)
function canDecodeFormat(ce) {
  var fmt = null;
  if (ce.indexOf('gzip') >= 0) fmt = 'gzip';
  else if (ce.indexOf('deflate') >= 0) fmt = 'deflate';
  else if (ce.indexOf('zstd') >= 0) fmt = 'zstd';
  else if (ce.indexOf('br') >= 0) fmt = 'br';
  if (!fmt || typeof DecompressionStream === 'undefined') return false;
  try { new DecompressionStream(fmt); return true; } catch (_) { return false; }
}

async function tryDecodeBytes(bytes, ce) {
  var fmt = null;
  if (ce.indexOf('gzip') >= 0) fmt = 'gzip';
  else if (ce.indexOf('deflate') >= 0) fmt = 'deflate';
  else if (ce.indexOf('zstd') >= 0) fmt = 'zstd';
  else if (ce.indexOf('br') >= 0) fmt = 'br';
  if (!fmt || typeof DecompressionStream === 'undefined') return null;
  try {
    var stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream(fmt));
    var buf = await new Response(stream).arrayBuffer();
    return new Uint8Array(buf);
  } catch (_) { return null; }
}

async function fetchRangeOnce(input, start, end, timeoutMs, ctx) {
  var left = budgetLeft(ctx);
  if (left < 300) throw new Error('asset budget exhausted');
  var effTimeout = Math.min(timeoutMs, left);
  var ctrl = (typeof AbortController !== 'undefined') ? new AbortController() : null;
  var timer = ctrl ? setTimeout(function () { try { ctrl.abort(); } catch (_) {} }, effTimeout) : null;
  try {
    var resp = await fetch(input, {
      signal: ctrl ? ctrl.signal : undefined,
      cache: 'no-store',
      // بایت خام را با Range واقعی بگیر تا نیازی به دیکود نباشد؛ اگر مرورگر
      // این هدر را نپذیرفت (fetch آن را forbidden می‌داند)، خروج زودهنگام پایین کار می‌کند
      headers: { 'Range': 'bytes=' + start + '-' + end, 'Accept-Encoding': 'identity' }
    });
    var buf = await resp.arrayBuffer();
    return { resp: resp, buf: new Uint8Array(buf) };
  } finally { if (timer) clearTimeout(timer); }
}

async function fetchChunked(input, stallMs, ctx) {
  var CHUNK = 131072;
  var MAX_TOTAL = 25165824; // 24MB
  var chunkTimeout = 10000; // تکهٔ ۱۲۸KB سالم زیر ۱ ثانیه می‌آید؛ روی رلهٔ بد سریع قرعهٔ تازه بکش
  var urls = candidateUrls(input);
  var firstUrl = new URL(urls[0]);
  var pathQ = firstUrl.pathname + firstUrl.search;
  var curUrl = urls[0];
  var first = null, lastErr = null;
  // روی لینک خیلی کند (چند KB/s) تکهٔ ۱۲۸KB در سقف ۱۰ث نمی‌رسد و دانلود
  // اولیه برای همیشه گیر می‌کرد؛ اندازهٔ تکهٔ اول کوچک‌تر هم امتحان می‌شود
  // تا روی هر لینکی دست‌کم یک تکهٔ کامل رد شود.
  var firstSize = CHUNK;
  var firstSizes = [CHUNK, 32768, 16384];
  for (var fi = 0; fi < firstSizes.length && !first; fi++) {
    var sz = firstSizes[fi];
    // تلاش روی میزبان ترجیحی (برندهٔ چسبنده یا مبدأ درخواست): حداکثر ۲ تلاش برای گیرهای گذرا
    for (var t = 0; t < 2 && !first && budgetLeft(ctx) > 300; t++) {
      try {
        first = await fetchRangeOnce(curUrl, 0, sz - 1, chunkTimeout, ctx);
        if (first) firstSize = sz;
      } catch (e) {
        lastErr = e;
        if (t < 1) await swSleep(300);
      }
    }
    // میزبان ترجیحی گیر کرد: race موازی تکهٔ اول روی بقیهٔ میزبان‌ها (سقف ۴ ثانیه،
    // مثل پروب اندروید)؛ اولین موفقیت می‌برد و همان میزبان چسبنده می‌شود.
    if (!first && urls.length > 1 && budgetLeft(ctx) > 4500) {
      var raced = await firstSuccess(urls.slice(1).map(function (u) {
        return fetchRangeOnce(u, 0, sz - 1, 4000, ctx).then(function (r) { return { url: u, r: r }; });
      }));
      if (raced) { first = raced.r; curUrl = raced.url; firstSize = sz; }
    }
    // دور دوم ترتیبی روی همهٔ میزبان‌ها (اگر پروب‌ها هم گذرا مرده بودند)
    for (var t3 = 0; !first && t3 < urls.length && budgetLeft(ctx) > 300; t3++) {
      try {
        var r3 = await fetchRangeOnce(urls[t3], 0, sz - 1, chunkTimeout, ctx);
        first = r3; curUrl = urls[t3]; firstSize = sz;
      } catch (e) { lastErr = e; }
    }
  }
  if (!first) throw lastErr;
  var resp0 = first.resp;
  if (resp0.status === 200) {
    stickyOrigin = originOf(curUrl) || stickyOrigin;
    // سرور Range را نادیده گرفت و کل فایل را در همین پاسخ داد
    return new Response(first.buf, { status: 200, statusText: 'OK', headers: cleanChunkHeaders(resp0, first.buf.byteLength) });
  }
  if (resp0.status !== 206) return null;
  var m = /\/(\d+)\s*$/.exec(resp0.headers.get('content-range') || '');
  if (!m) return null;
  var total = parseInt(m[1], 10);
  if (!total || total > MAX_TOTAL || first.buf.byteLength === 0) return null;
  if (first.buf.byteLength !== Math.min(firstSize, total)) return null;
  var firstCe = (resp0.headers.get('content-encoding') || '').toLowerCase();
  if (firstCe && firstCe !== 'identity' && !canDecodeFormat(firstCe)) return null;
  stickyOrigin = originOf(curUrl) || stickyOrigin;
  var out = new Uint8Array(total);
  out.set(first.buf, 0);
  var got = first.buf.byteLength;
  extendBudget(ctx);
  notifyProgress(firstUrl.pathname, got, total);
  var chunkSize = Math.max(16384, Math.min(firstSize, CHUNK));
  var streak = 0;
  while (got < total) {
    var end = Math.min(got + chunkSize - 1, total - 1);
    var part = null, mismatch = false;
    // از میزبان فعلی شروع کن؛ تکهٔ گیرکرده با همان بازهٔ بایتی از میزبان دیگر ادامه می‌یابد
    var order = orderedOrigins(originOf(curUrl));
    for (var ci = 0; ci < order.length && !part && budgetLeft(ctx) > 300; ci++) {
      var tryUrl = order[ci] + pathQ;
      var tries = (ci === 0) ? 2 : 1;
      for (var t2 = 0; t2 < tries && !part; t2++) {
        try {
          var r = await fetchRangeOnce(tryUrl, got, end, chunkTimeout, ctx);
          var tm = /\/(\d+)\s*$/.exec(r.resp.headers.get('content-range') || '');
          var tTot = tm ? parseInt(tm[1], 10) : 0;
          if (r.resp.status === 206 && r.buf.byteLength === end - got + 1 && (!tTot || tTot === total)) {
            part = r; curUrl = tryUrl;
          } else if (r.resp.status === 206) {
            mismatch = true; // بایت/سایز ناسازگار: این میزبان فایلِ هم‌نسخه نمی‌دهد
          }
        } catch (e) { lastErr = e; }
        if (!part && t2 < tries - 1) await swSleep(300 * (t2 + 1));
      }
    }
    if (!part) {
      if (mismatch) return null; // بایت ناسازگار: امن به دانلود جریانی برگرد
      // تکه در سقف زمانی نرسید: ریزترش کن و از همان بایت ادامه بده
      // (روی لینک ۵KB/s تکهٔ ۱۶KB در ~۳ ثانیه رد می‌شود)
      if (chunkSize > 16384) {
        chunkSize = Math.max(16384, chunkSize >> 1);
        streak = 0;
        continue;
      }
      throw lastErr || new Error('chunk failed');
    }
    stickyOrigin = originOf(curUrl) || stickyOrigin;
    out.set(part.buf, got);
    got += part.buf.byteLength;
    if (++streak >= 3 && chunkSize < CHUNK) {
      chunkSize = Math.min(CHUNK, chunkSize * 2);
      streak = 0;
    }
    extendBudget(ctx);
    notifyProgress(firstUrl.pathname, got, total);
  }
  var ce = (resp0.headers.get('content-encoding') || '').toLowerCase();
  if (ce && ce !== 'identity') {
    var decoded = await tryDecodeBytes(out, ce);
    if (!decoded) return null;
    out = decoded;
  }
  return new Response(out, { status: 200, statusText: 'OK', headers: cleanChunkHeaders(resp0, out.byteLength) });
}

async function fetchStreamed(input, stallMs, ctx) {
  var ctrl = (typeof AbortController !== 'undefined') ? new AbortController() : null;
  var resp = await fetch(input, ctrl ? { signal: ctrl.signal, cache: 'no-store' } : { cache: 'no-store' });
  if (!resp || !resp.body || !ctrl) return resp;
  var reader = resp.body.getReader();
  var chunks = [], lastAt = Date.now(), startedAt = Date.now(), bytesGot = 0, lastNotify = 0;
  var _u = null;
  try { _u = new URL(typeof input === 'string' ? input : input.url); } catch (_) {}
  var _path = _u ? _u.pathname : '';
  var _total = parseInt(resp.headers.get('content-length') || '0', 10) || 0;
  var timer = setInterval(function () {
    var now = Date.now();
    var elapsed = now - startedAt;
    var slowTrickle = elapsed > 20000 && bytesGot < 1048576 &&
      bytesGot > 0 && (bytesGot / (elapsed / 1000)) < 4096;
    var overHardCap = ctx ? (now > ctx.hardCap) : (elapsed > 90000);
    if (now - lastAt > stallMs || slowTrickle || overHardCap || (ctx && now > ctx.deadline)) {
      try { ctrl.abort(); } catch (_) {}
    }
  }, 1000);
  try {
    while (true) {
      var step = await reader.read();
      if (step.done) break;
      if (step.value) {
        chunks.push(step.value); lastAt = Date.now(); bytesGot += step.value.byteLength || 0;
        extendBudget(ctx);
        if (_path && _total && bytesGot - lastNotify >= 262144) { lastNotify = bytesGot; notifyProgress(_path, bytesGot, _total); }
      }
    }
  } finally { clearInterval(timer); }
  return new Response(chunks, { status: resp.status, statusText: resp.statusText, headers: new Headers(resp.headers) });
}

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
  e.waitUntil((async function () {
    if (d.ch === 'call' && t.indexOf('/call') >= 0 && self.clients.openWindow) return self.clients.openWindow(t);
    // دقیقاً همان گفتگو باز شود: اگر پنجره‌ای باز است فوکوس + پیام، وگرنه
    // با پارامتر open بازش کن تا برنامه از همان‌جا شروع کند.
    var ch = d.ch || '', u = d.u || '';
    if (ch.indexOf('dm_') === 0 && !u) {
      try {
        var cfg = await readSwCfg();
        var parts = ch.split('_');
        if (cfg.uid && parts.length === 3) u = parts[1] === cfg.uid ? parts[2] : (parts[2] === cfg.uid ? parts[1] : '');
      } catch (_) {}
    }
    var list = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (var i = 0; i < list.length; i++) {
      var c = list[i];
      if ('focus' in c) { try { await c.focus(); } catch (_) {} }
      if (ch) { try { c.postMessage({ type: 'bgb-open', ch: ch, u: u }); } catch (_) {} }
      return;
    }
    var url = t;
    if (ch && ch !== 'call') url = '/?open=' + encodeURIComponent(ch) + (u ? '&u=' + encodeURIComponent(u) : '');
    if (self.clients.openWindow) return self.clients.openWindow(url);
  })());
});
self.addEventListener('push', function (e) {
  var d = {}; try { d = e.data ? e.data.json() : {}; } catch (_) { d = { title: 'بگ‌زاده‌های بانه', body: e.data ? e.data.text() : '' }; }
  var isCall = d.ch === 'call', ft = d.title || 'بگ‌زاده‌های بانه', fb = d.body || '';
  e.waitUntil((async function () {
    var cs = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    if (!isCall) for (var i = 0; i < cs.length; i++) if (cs[i].focused) return;
    var title = ft, body = fb;
    if (!isCall && d.ch) { var real = await fetchRealPreview(d.ch, d.id || '', ft, fb); if (real === null) return; title = real.title; body = real.body; }
    // اگر پیش‌نمایش واقعی در دسترس نبود، دست‌کم نام فرستنده عنوان شود.
    if (!isCall && d.senderName && title === ft) title = d.senderName;
    var o = { body: body, icon: d.icon || '/icons/Icon-192.png', badge: d.badge || '/icons/badge-96.png', tag: d.tag || ('bgb-' + (d.ch || 'msg')), renotify: isCall, requireInteraction: isCall, vibrate: isCall ? [300,150,300,150,300] : [120,60,120], data: { url: d.url || '/', ch: d.ch || '', u: d.u || '' } };
    if (isCall) o.actions = d.actions || [{ action: 'accept', title: 'پاسخ' }, { action: 'reject', title: 'رد تماس' }];
    return self.registration.showNotification(title, o);
  })());
});
