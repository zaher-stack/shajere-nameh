/* Service Worker: Push notifications + E2EE preview + instant shell (SWR) + versioned bundle/engine cache */
var ENGINE_CACHE_PREFIX = 'bgb-engine-';
var ENGINE_CACHE = ENGINE_CACHE_PREFIX + 'v1';
var JS_CACHE = 'bgb-bundle-v1';
var SHELL_CACHE = 'bgb-shell-v1';
var VERSIONED_JS_PATHS = { '/main.dart.js': 1, '/flutter_bootstrap.js': 1, '/flutter.js': 1 };
// failover بین‌میزبان، دقیقاً مثل اندروید (دامنه ← آینه ← IP): اگر مسیر اولیه روی
// تونل کند گیر کرد، تکه‌ها از میزبانِ در دسترسِ دیگر ادامه پیدا می‌کنند و برنده
// «چسبنده» می‌شود تا نوسان نکند. استاتیک‌ها در Caddy هدر CORS دارند.
var HOSTS = [
  'https://shajare.payeshschool.ir',
  'https://bagzadeh.payeshschool.ir',
  'https://85.133.145.228'
];
var stickyOrigin = null;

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


function isImmutableEngineAsset(pathname) {
  return pathname.indexOf('/canvaskit/') === 0 ||
    pathname.indexOf('/assets/assets/fonts/') === 0 ||
    pathname.indexOf('/icons/') === 0 ||
    pathname === '/favicon.png';
}

function isVersionedJs(url) {
  return !!VERSIONED_JS_PATHS[url.pathname] && url.searchParams.has('v');
}

function verTuple(v) {
  var m = /^(\d+)\.(\d+)\.(\d+)-(\d+)$/.exec(v || '');
  return m ? [+m[1], +m[2], +m[3], +m[4]] : [0, 0, 0, 0];
}

// نگه‌داشتن فقط ۳ نسخهٔ اخیر از هر باندل نسخه‌دار (پوستهٔ SWR برای نسخهٔ قبلی هم باندل لازم دارد)
function pruneJsCache(cache) {
  return cache.keys().then(function (keys) {
    var byPath = {};
    keys.forEach(function (k) {
      var u;
      try { u = new URL(k.url); } catch (_) { return; }
      if (!byPath[u.pathname]) byPath[u.pathname] = [];
      byPath[u.pathname].push({ k: k, t: verTuple(u.searchParams.get('v')) });
    });
    var dels = [];
    Object.keys(byPath).forEach(function (p) {
      var arr = byPath[p].slice().sort(function (a, b) {
        for (var i = 0; i < 4; i++) { if (b.t[i] !== a.t[i]) return b.t[i] - a.t[i]; }
        return 0;
      });
      arr.slice(3).forEach(function (x) { dels.push(cache.delete(x.k)); });
    });
    return Promise.all(dels);
  }).catch(function () {});
}

function putIfOk(cache, key, resp) {
  if (resp && resp.ok && resp.status === 200) {
    try { cache.put(key, resp.clone()); } catch (_) {}
  }
  return resp;
}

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


// install عمداً precache نمی‌کند: بوت وب (index.html) تا controlling شدن SW صبر می‌کند،
// پس لود اول هم از مسیر تکه‌ای fetch handler می‌گذرد و هر دارایی دقیقاً یک بار دانلود و
// در کش runtime ذخیره می‌شود. precache قدیمی باندل/موتور را دوباره می‌گرفت (حجم تکراری
// روی تونل بد) و با بوت اول رقابت می‌کرد.
self.addEventListener('install', function (e) {
  e.waitUntil((async function () {
    // نام کش موتور از روی engineRevision داخل bootstrap (جلوگیری از ناهماهنگی موتور و باندل)
    try {
      var bResp = await Promise.race([
        fetch('/flutter_bootstrap.js', { cache: 'no-store' }),
        swSleep(3000).then(function () { return null; })
      ]);
      if (bResp && bResp.ok) {
        var bText = await bResp.text();
        var m2 = /"engineRevision"\s*:\s*"([0-9a-f]{8,})/.exec(bText);
        if (m2) ENGINE_CACHE = ENGINE_CACHE_PREFIX + m2[1].slice(0, 12);
      }
    } catch (_) {}
    try { await self.skipWaiting(); } catch (_) {}
  })());
});

self.addEventListener('activate', function (e) {
  e.waitUntil(
    caches.keys().then(function (ks) {
      return Promise.all(
        ks.filter(function (k) {
          return k.indexOf('bgb-static-') === 0 || k.indexOf('flutter-') === 0 ||
            (k.indexOf(ENGINE_CACHE_PREFIX) === 0 && k !== ENGINE_CACHE) ||
            (k.indexOf('bgb-shell-') === 0 && k !== SHELL_CACHE);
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
  var isKnownHost = HOSTS.indexOf(url.origin) >= 0;
  if (url.origin !== self.location.origin && !isKnownHost) return;

  // پوستهٔ برنامه: پاسخ فوری از کش + به‌روزرسانی پس‌زمینه (SWR)
  // فقط پوستهٔ اصلی برنامه — مسیر /call صفحهٔ تماس است و نباید پوستهٔ چت بگیرد
  // (قبلاً هر navigate ـی پوسته می‌گرفت و دکمه تماس به‌جای صفحه تماس، برنامه را باز می‌کرد)
  if (url.origin === self.location.origin && (url.pathname === '/' || url.pathname === '/index.html')) {
    e.respondWith(
      caches.open(SHELL_CACHE).then(function (cache) {
        return cache.match('/index.html').then(function (cached) {
          var network = fetch('/index.html', { cache: 'no-store' }).then(function (resp) {
            if (resp && resp.ok && resp.status === 200) {
              try { cache.put('/index.html', resp.clone()); } catch (_) {}
            }
            return resp;
          }).catch(function () { return cached; });
          return cached || network;
        });
      })
    );
    return;
  }

  if (isImmutableEngineAsset(url.pathname)) {
    e.respondWith(
      caches.open(ENGINE_CACHE).then(function (cache) {
        return cache.match(req).then(function (hit) {
          if (hit) return hit;
          return fetchAssetSmart(req).then(function (resp) { return putIfOk(cache, req, resp); });
        });
      })
    );
    return;
  }

  // باندل‌های نسخه‌دار (main/bootstrap/flutter.js با ?v=...) — ۳ نسخهٔ اخیر نگه داشته می‌شود
  if (isVersionedJs(url)) {
    e.respondWith(
      caches.open(JS_CACHE).then(function (cache) {
        return cache.match(req).then(function (hit) {
          if (hit) return hit;
          return fetchAssetSmart(req).then(function (resp) {
            if (resp && resp.ok && resp.status === 200) {
              var clone = resp.clone();
              cache.put(req, clone).then(function () { return pruneJsCache(cache); }).catch(function () {});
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
