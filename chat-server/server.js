'use strict';

/**
 * سرور چت لحظه‌ای (WebSocket + REST) برای شجره‌نامه (shajere-nameh)
 * -------------------------------------------------------------------
 * - انتقال پیام‌های رمزنگاری‌شدهٔ سرتاسری (BGB1:...) — سرور هرگز متن خام را نمی‌بیند!
 * - تأخیر ارسال زیر ۵۰ میلی‌ثانیه روی WebSocket (معادل تجربهٔ تلگرام)
 * - دو حالت ذخیره‌سازی:
 *     1) PostgreSQL (در صورت تنظیم DATABASE_URL — مخصوص تولید)
 *     2) حافظه + فایل JSONL محلی (بدون نیاز به هیچ دیتابیسی — برای تست فوری)
 * - قابلیت‌ها: پیام لحظه‌ای، تایپ زنده، رسید خوانده‌شدن، حضور، آپلود/دانلود رسانه،
 *              همگام‌سازی delta با `since` و `since_seq`، محدودیت نرخ ساده (Rate Limit)
 */

const fs = require('fs');
const path = require('path');
const http = require('http');
const crypto = require('crypto');
const { URL } = require('url');
const { WebSocketServer, WebSocket } = require('ws');

const PORT = Number(process.env.PORT || 8080);
const HOST = process.env.HOST || '0.0.0.0';
const PUBLIC_BASE_URL = (process.env.PUBLIC_BASE_URL || `http://localhost:${PORT}`).replace(/\/+$/, '');
const MEDIA_DIR = process.env.MEDIA_DIR || path.join(__dirname, 'data', 'media');
const DATA_FILE = process.env.DATA_FILE || path.join(__dirname, 'data', 'messages.jsonl');
const MAX_MEDIA_BYTES = Number(process.env.MAX_MEDIA_MB || 25) * 1024 * 1024;
const DATABASE_URL = (process.env.DATABASE_URL || '').trim();
const API_KEY = (process.env.CHAT_API_KEY || '').trim(); // اختیاری

fs.mkdirSync(MEDIA_DIR, { recursive: true });
fs.mkdirSync(path.dirname(DATA_FILE), { recursive: true });

// ===== لایهٔ ذخیره‌سازی (PostgreSQL یا JSONL محلی) =====
let pool = null;
let localSeq = 0;
const localMessages = new Map(); // channel -> array of rows

async function initStore() {
  if (DATABASE_URL) {
    const { Pool } = require('pg');
    pool = new Pool({ connectionString: DATABASE_URL, max: 20 });
    const schema = fs.readFileSync(path.join(__dirname, 'schema.sql'), 'utf8');
    await pool.query(schema);
    // کش درخت خانوادگی (Family Echo) — فقط سرور از سایت می‌گیرد، هر ۱۵ دقیقه
    await pool.query(`CREATE TABLE IF NOT EXISTS tree_cache (
      id         BOOLEAN PRIMARY KEY DEFAULT TRUE,
      cfg_json   TEXT NOT NULL DEFAULT '{}',
      v          BIGINT NOT NULL DEFAULT 0,
      t          TEXT NOT NULL DEFAULT '',
      fetched_at BIGINT NOT NULL DEFAULT 0
    )`);
    console.log('[store] PostgreSQL connected & schema verified.');
    await loadTreeCache();
    return;
  }
  if (fs.existsSync(DATA_FILE)) {
    const lines = fs.readFileSync(DATA_FILE, 'utf8').split('\n');
    for (const line of lines) {
      if (!line.trim()) continue;
      try {
        const row = JSON.parse(line);
        if (row.seq > localSeq) localSeq = row.seq;
        const arr = localMessages.get(row.channel_id) || [];
        arr.push(row);
        localMessages.set(row.channel_id, arr);
      } catch (_) {}
    }
  }
  console.log(`[store] Local JSONL mode active (${localSeq} messages loaded).`);
  await loadTreeCache();
}

// ===== درخت خانوادگی از Family Echo (کش سمت سرور) =====
// فقط سرور به سایت وصل می‌شود (هر ۱۵ دقیقه)؛ برنامه‌های وب و اندروید فقط
// از سرور خودمان می‌خوانند — هم فشار روی API سایت کم می‌شود، هم اتصال وب
// (CORS) دیگر لازم نیست و اطلاعات همیشه تازه است.
const TREE_REFRESH_MS = 15 * 60 * 1000;
const TREE_MIN_GAP_MS = 60 * 1000; // حداقل فاصلهٔ هر بار دریافت از سایت
const TREE_SECRET = (process.env.TREE_SECRET || '').trim();
const TREE_FILE = process.env.TREE_FILE || path.join(__dirname, 'data', 'tree.json');
let treeCfg = {
  f: (process.env.FE_F || '').trim(),
  p: (process.env.FE_P || '').trim(),
  c: (process.env.FE_C || '').trim(),
};
let treeCache = { v: 0, t: '', fetchedAt: 0, lastError: '' };
let treeFetching = false;

async function loadTreeCache() {
  try {
    if (pool) {
      const res = await pool.query('SELECT cfg_json, v, t, fetched_at FROM tree_cache WHERE id = TRUE');
      const r = res.rows[0];
      if (r) {
        treeCache = { v: Number(r.v) || 0, t: r.t || '', fetchedAt: Number(r.fetched_at) || 0, lastError: '' };
        try {
          const cfg = JSON.parse(r.cfg_json || '{}');
          treeCfg = { f: String(cfg.f || ''), p: String(cfg.p || ''), c: String(cfg.c || '') };
        } catch (_) {}
      }
    } else if (fs.existsSync(TREE_FILE)) {
      const j = JSON.parse(fs.readFileSync(TREE_FILE, 'utf8'));
      treeCache = { v: j.v || 0, t: j.t || '', fetchedAt: j.fetchedAt || 0, lastError: '' };
      if (j.cfg) treeCfg = { f: String(j.cfg.f || ''), p: String(j.cfg.p || ''), c: String(j.cfg.c || '') };
    }
    console.log(`[tree] cache loaded (v=${treeCache.v} len=${treeCache.t.length} cfg=${treeCfg.f ? 'yes' : 'no'})`);
  } catch (e) {
    console.error('[tree] load failed:', e && e.message);
  }
}

async function saveTreeCache() {
  try {
    if (pool) {
      await pool.query(
        `INSERT INTO tree_cache (id, cfg_json, v, t, fetched_at)
         VALUES (TRUE, $1, $2, $3, $4)
         ON CONFLICT (id) DO UPDATE SET
           cfg_json = EXCLUDED.cfg_json, v = EXCLUDED.v,
           t = EXCLUDED.t, fetched_at = EXCLUDED.fetched_at`,
        [JSON.stringify(treeCfg), treeCache.v, treeCache.t, treeCache.fetchedAt]
      );
    } else {
      fs.writeFileSync(TREE_FILE, JSON.stringify({ cfg: treeCfg, ...treeCache }));
    }
  } catch (e) {
    console.error('[tree] save failed:', e && e.message);
  }
}

async function refreshTree(reason = 'interval') {
  if (treeFetching) return;
  if (!treeCfg.f || !treeCfg.c) {
    treeCache.lastError = 'no_config';
    return;
  }
  if (reason !== 'boot' && Date.now() - treeCache.fetchedAt < TREE_MIN_GAP_MS) return;
  treeFetching = true;
  try {
    const ts = Date.now();
    const uri = `https://www.familyecho.com/ap/ap_family_read.php?f=${encodeURIComponent(treeCfg.f)}&i=&p=${encodeURIComponent(treeCfg.p)}&c=${encodeURIComponent(treeCfg.c)}&s=&_=${ts}`;
    const resp = await fetch(uri, {
      method: 'POST',
      headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' },
      signal: AbortSignal.timeout(45000),
    });
    if (!resp.ok) throw new Error(`http_${resp.status}`);
    const j = await resp.json();
    if (!(j && j.ok === true && typeof j.t === 'string')) throw new Error('bad_payload');
    const nv = Number(j.v) || 0;
    const changed = nv !== treeCache.v || j.t !== treeCache.t;
    treeCache = { v: nv, t: j.t, fetchedAt: Date.now(), lastError: '' };
    await saveTreeCache();
    console.log(`[tree] refreshed (${reason}) v=${nv} len=${j.t.length} changed=${changed}`);
  } catch (e) {
    treeCache.lastError = String((e && e.message) || e);
    console.error('[tree] refresh failed:', treeCache.lastError);
  } finally {
    treeFetching = false;
  }
}

async function saveMessage({ channel_id, msg_id, body_enc, media_url = null, created_ms }) {
  if (pool) {
    const res = await pool.query(
      `INSERT INTO messages (msg_id, channel_id, body_enc, media_url, created_ms)
       VALUES ($1, $2, $3, $4, $5)
       ON CONFLICT (channel_id, msg_id) DO UPDATE
         SET body_enc = EXCLUDED.body_enc,
             media_url = COALESCE(EXCLUDED.media_url, messages.media_url),
             created_ms = GREATEST(messages.created_ms, EXCLUDED.created_ms)
       RETURNING seq, msg_id, channel_id, body_enc, media_url, created_ms`,
      [msg_id, channel_id, body_enc, media_url, created_ms]
    );
    return res.rows[0];
  }
  const row = { seq: ++localSeq, msg_id, channel_id, body_enc, media_url, created_ms };
  const arr = localMessages.get(channel_id) || [];
  const idx = arr.findIndex((x) => x.msg_id === msg_id);
  if (idx >= 0) arr[idx] = { ...arr[idx], ...row };
  else arr.push(row);
  localMessages.set(channel_id, arr.slice(-2000));
  fs.appendFile(DATA_FILE, JSON.stringify(row) + '\n', () => {});
  return row;
}

async function getMessages(channel_id, { sinceMs = 0, sinceSeq = 0, limit = 200 }) {
  const cap = Math.min(500, Math.max(1, Number(limit) || 200));
  if (pool) {
    const res = await pool.query(
      `SELECT seq, msg_id, channel_id, body_enc AS body, media_url AS aurl, created_ms AS t
       FROM messages
       WHERE channel_id = $1 AND created_ms >= $2 AND seq > $3
       ORDER BY seq DESC
       LIMIT $4`,
      [channel_id, Number(sinceMs) || 0, Number(sinceSeq) || 0, cap]
    );
    return res.rows;
  }
  const arr = localMessages.get(channel_id) || [];
  return arr
    .filter((r) => r.created_ms >= (Number(sinceMs) || 0) && r.seq > (Number(sinceSeq) || 0))
    .sort((a, b) => b.seq - a.seq)
    .slice(0, cap)
    .map((r) => ({ seq: r.seq, msg_id: r.msg_id, body: r.body_enc, aurl: r.media_url, t: r.created_ms }));
}

async function saveReadCursor(channel_id, user_id, last_ms) {
  if (!pool) return;
  await pool.query(
    `INSERT INTO read_cursors (channel_id, user_id, last_ms)
     VALUES ($1, $2, $3)
     ON CONFLICT (channel_id, user_id) DO UPDATE
       SET last_ms = GREATEST(read_cursors.last_ms, EXCLUDED.last_ms)`,
    [channel_id, user_id, last_ms]
  ).catch(() => {});
}

// حذف کامل و واقعی یک پیام — هیچ اثر و ردی باقی نمی‌ماند (نه tombstone، نه «پیام حذف شد»)
async function deleteMessage(channel_id, msg_id) {
  if (pool) {
    const res = await pool.query(
      `DELETE FROM messages WHERE channel_id = $1 AND msg_id = $2 RETURNING media_url`,
      [channel_id, msg_id]
    );
    for (const row of res.rows) {
      if (row.media_url) {
        try {
          const name = path.basename(new URL(row.media_url, PUBLIC_BASE_URL).pathname);
          fs.unlink(path.join(MEDIA_DIR, decodeURIComponent(name)), () => {});
        } catch (_) {}
      }
    }
    return res.rowCount > 0;
  }
  const arr = localMessages.get(channel_id) || [];
  const idx = arr.findIndex((x) => x.msg_id === msg_id);
  if (idx < 0) return false;
  const [row] = arr.splice(idx, 1);
  if (row.media_url) {
    try {
      const name = path.basename(new URL(row.media_url, PUBLIC_BASE_URL).pathname);
      fs.unlink(path.join(MEDIA_DIR, decodeURIComponent(name)), () => {});
    } catch (_) {}
  }
  try {
    const all = [];
    for (const list of localMessages.values()) for (const r of list) all.push(r);
    fs.writeFileSync(DATA_FILE, all.map((r) => JSON.stringify(r)).join('\n') + '\n');
  } catch (_) {}
  return true;
}

// ===== مدیریت اتاق‌ها و اتصالات WebSocket =====
const rooms = new Map(); // channelId -> Set<ws>
const clients = new Set(); // Set<ws>
const onlineUsers = new Map(); // userId -> count of sockets

function subscribe(ws, channelId) {
  if (!channelId || typeof channelId !== 'string') return;
  let set = rooms.get(channelId);
  if (!set) {
    set = new Set();
    rooms.set(channelId, set);
  }
  set.add(ws);
  ws._rooms.add(channelId);
}

function unsubscribe(ws, channelId) {
  const set = rooms.get(channelId);
  if (set) {
    set.delete(ws);
    if (set.size === 0) rooms.delete(channelId);
  }
  ws._rooms.delete(channelId);
}

function broadcast(channelId, payload, exceptWs = null) {
  const set = rooms.get(channelId);
  if (!set || set.size === 0) return;
  const raw = JSON.stringify(payload);
  for (const peer of set) {
    if (peer !== exceptWs && peer.readyState === WebSocket.OPEN) {
      peer.send(raw);
    }
  }
}

// لیست چت‌های شخصی کاربر (dm_A_B) — برای کشف گیرندهٔ تازه هنگام اتصال
async function listDmChannels(uid) {
  if (!uid) return [];
  const out = [];
  try {
    if (pool) {
      const res = await pool.query(
        `SELECT DISTINCT channel_id FROM messages WHERE channel_id LIKE 'dm\\_%'`);
      for (const r of res.rows) {
        const p = String(r.channel_id).split('_'); // ['dm', A, B]
        if (p.length === 3 && (p[1] === uid || p[2] === uid)) out.push(r.channel_id);
      }
    } else {
      for (const ch of localMessages.keys()) {
        if (!ch.startsWith('dm_')) continue;
        const p = ch.split('_');
        if (p.length === 3 && (p[1] === uid || p[2] === uid)) out.push(ch);
      }
    }
  } catch (e) {
    console.error('[dms]', e && e.message);
  }
  return out;
}

// تحویل مستقیم پیام چت شخصی به سوکت‌های دو طرف (حتی اگر هنوز subscribe نکرده‌اند)
function deliverDmPeers(channelId, payload) {
  if (!channelId.startsWith('dm_')) return;
  const p = channelId.split('_');
  if (p.length !== 3) return;
  const peers = new Set([p[1], p[2]]);
  const room = rooms.get(channelId);
  const raw = JSON.stringify(payload);
  for (const c of wss.clients) {
    if (!c._uid || !peers.has(c._uid)) continue;
    if (c.readyState !== WebSocket.OPEN) continue;
    if (room && room.has(c)) continue; // عضو اتاق قبلاً broadcast شده — بدون تکرار
    try { c.send(raw); } catch (_) {}
  }
}

function checkRate(ws) {
  const now = Date.now();
  if (now - ws._rlWin > 5000) {
    ws._rlWin = now;
    ws._rlCount = 0;
  }
  ws._rlCount++;
  return ws._rlCount <= 40; // حداکثر ۴۰ فریم در ۵ ثانیه
}

// ===== سرور HTTP (REST + رسانه + سلامت) =====
function sendJson(res, status, obj) {
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization',
    'Access-Control-Allow-Methods': 'GET, POST, DELETE, OPTIONS',
  });
  res.end(JSON.stringify(obj));
}

function authorized(req) {
  if (!API_KEY) return true;
  const auth = req.headers['authorization'] || '';
  return auth === `Bearer ${API_KEY}`;
}

function safeFileName(name) {
  const base = path.basename(String(name || 'file.bin')).replace(/[^A-Za-z0-9._\-]/g, '_');
  return `${Date.now()}_${crypto.randomBytes(4).toString('hex')}_${base}`;
}

const server = http.createServer(async (req, res) => {
  if (req.method === 'OPTIONS') return sendJson(res, 204, {});
  const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);

  if (url.pathname === '/health') {
    return sendJson(res, 200, {
      ok: true,
      now: Date.now(),
      mode: pool ? 'postgres' : 'local-jsonl',
      clients: clients.size,
      rooms: rooms.size,
      online_users: onlineUsers.size,
      uptime_s: Math.round(process.uptime()),
    });
  }

  // دریافت تاریخچه و همگام‌سازی delta
  const mHist = url.pathname.match(/^\/api\/channels\/([^/]+)\/messages$/);
  if (mHist && req.method === 'GET') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const ch = decodeURIComponent(mHist[1]);
    const rows = await getMessages(ch, {
      sinceMs: url.searchParams.get('since') || 0,
      sinceSeq: url.searchParams.get('since_seq') || 0,
      limit: url.searchParams.get('limit') || 200,
    });
    return sendJson(res, 200, { channel: ch, messages: rows });
  }

  // ارسال پیام از مسیر REST — برای کلاینت‌های بدون WebSocket (صفحهٔ ورود و…)
  if (mHist && req.method === 'POST') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const ch = decodeURIComponent(mHist[1]);
    let raw = '';
    req.on('data', (c) => { raw += c; });
    req.on('end', async () => {
      try {
        const b = JSON.parse(raw || '{}');
        const body_enc = String(b.body || '');
        if (!body_enc.startsWith('BGB1:')) {
          return sendJson(res, 400, { error: 'bad_body' });
        }
        const saved = await saveMessage({
          channel_id: ch,
          msg_id: String(b.id || `${Date.now()}_${crypto.randomBytes(3).toString('hex')}`),
          body_enc,
          created_ms: Number(b.t || Date.now()),
        });
        const frame = {
          op: 'msg', ch, seq: saved.seq, id: saved.msg_id,
          body: saved.body_enc, aurl: saved.media_url,
          t: Number(saved.created_ms),
        };
        broadcast(ch, frame, null);
        deliverDmPeers(ch, frame); // تحویل مستقیم به دو طرفِ چت شخصی (گیرندهٔ تازه بدون subscribe)
        return sendJson(res, 201, { ok: true, seq: saved.seq });
      } catch (e) {
        return sendJson(res, 500, { error: 'save_failed' });
      }
    });
    return;
  }

  // حذف واقعی پیام (مسیر REST برای کلاینت آفلاین/ntfy)
  const mDel = url.pathname.match(/^\/api\/channels\/([^/]+)\/messages\/([^/]+)$/);
  if (mDel && req.method === 'DELETE') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const ch = decodeURIComponent(mDel[1]);
    const id = decodeURIComponent(mDel[2]);
    try {
      await deleteMessage(ch, id);
    } catch (e) {
      console.error('[del]', e && e.message);
    }
    broadcast(ch, { op: 'del', ch, id, t: Date.now() }, null);
    return sendJson(res, 200, { ok: true });
  }

  // آپلود فایل/تصویر/صوت
  if (url.pathname === '/api/media' && req.method === 'POST') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const fname = safeFileName(url.searchParams.get('name'));
    const dest = path.join(MEDIA_DIR, fname);
    let size = 0;
    const stream = fs.createWriteStream(dest);
    let aborted = false;

    req.on('data', (chunk) => {
      size += chunk.length;
      if (size > MAX_MEDIA_BYTES) {
        aborted = true;
        stream.destroy();
        fs.unlink(dest, () => {});
        sendJson(res, 413, { error: 'file_too_large' });
        req.destroy();
      } else {
        stream.write(chunk);
      }
    });
    req.on('end', () => {
      if (aborted) return;
      stream.end(() => {
        sendJson(res, 201, {
          ok: true,
          name: fname,
          size,
          url: `${PUBLIC_BASE_URL}/api/media/${encodeURIComponent(fname)}`,
        });
      });
    });
    req.on('error', () => {
      aborted = true;
      stream.destroy();
      fs.unlink(dest, () => {});
    });
    return;
  }

  // لیست چت‌های شخصی کاربر — برای کشف گیرندهٔ تازه از مسیر REST (بدون WebSocket)
  if (url.pathname === '/api/dms' && req.method === 'GET') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const uid = (url.searchParams.get('uid') || '').trim();
    if (!uid) return sendJson(res, 400, { error: 'no_uid' });
    const channels = await listDmChannels(uid);
    return sendJson(res, 200, { uid, channels });
  }

  // دانلود فایل/تصویر/صوت
  const mFile = url.pathname.match(/^\/api\/media\/([^/]+)$/);
  if (mFile && req.method === 'GET') {
    const safe = path.basename(decodeURIComponent(mFile[1]));
    const full = path.join(MEDIA_DIR, safe);
    if (!fs.existsSync(full)) return sendJson(res, 404, { error: 'not_found' });
    res.writeHead(200, { 'Cache-Control': 'public, max-age=604800' });
    fs.createReadStream(full).pipe(res);
    return;
  }

  // درخت خانوادگی کش‌شده — تنها مسیر برنامه‌ها (وب و اندروید) برای خواندن شجره
  if (url.pathname === '/api/tree' && req.method === 'GET') {
    if (!treeCache.t && !treeFetching) refreshTree('on-demand').catch(() => {});
    return sendJson(res, 200, {
      ok: !!treeCache.t,
      v: treeCache.v,
      t: treeCache.t,
      fetched_at: treeCache.fetchedAt,
      age_ms: treeCache.fetchedAt ? Date.now() - treeCache.fetchedAt : -1,
      error: treeCache.lastError || undefined,
    });
  }

  // دریافت پیکربندی (f/p/c) از برنامه — سرور خودش هر ۱۵ دقیقه از سایت می‌گیرد
  if (url.pathname === '/api/tree/config' && req.method === 'POST') {
    let raw = '';
    req.on('data', (c) => { raw += c; });
    req.on('end', async () => {
      try {
        const b = JSON.parse(raw || '{}');
        if (!TREE_SECRET || String(b.token || '') !== TREE_SECRET) {
          return sendJson(res, 403, { error: 'bad_token' });
        }
        const f = String(b.f || ''), p = String(b.p || ''), c = String(b.c || '');
        if (!f || !c) return sendJson(res, 400, { error: 'bad_config' });
        treeCfg = { f, p, c };
        await saveTreeCache();
        refreshTree('config').catch(() => {});
        return sendJson(res, 200, { ok: true });
      } catch (_) {
        return sendJson(res, 500, { error: 'bad_request' });
      }
    });
    return;
  }

  // دریافت دستی و فوری از سایت (با رعایت حداقل فاصلهٔ ۶۰ ثانیه)
  if (url.pathname === '/api/tree/refresh' && req.method === 'POST') {
    refreshTree('manual').catch(() => {});
    return sendJson(res, 202, { ok: true });
  }

  sendJson(res, 404, { error: 'not_found' });
});

// ===== WebSocket Gateway =====
const wss = new WebSocketServer({ server, path: '/ws', maxPayload: 512 * 1024 });

wss.on('connection', (ws, req) => {
  const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  ws._uid = String(url.searchParams.get('uid') || '').slice(0, 64);

  // کشف چت‌های شخصی: لیست کانال‌های dm کاربر را همان ابتدا بفرست تا کلاینت subscribe کند
  if (ws._uid) {
    listDmChannels(ws._uid).then((chs) => {
      if (chs.length && ws.readyState === WebSocket.OPEN) {
        try { ws.send(JSON.stringify({ op: 'dms', channels: chs })); } catch (_) {}
      }
    }).catch(() => {});
  }
  ws._rooms = new Set();
  ws._alive = true;
  ws._rlWin = Date.now();
  ws._rlCount = 0;

  clients.add(ws);
  if (ws._uid) {
    onlineUsers.set(ws._uid, (onlineUsers.get(ws._uid) || 0) + 1);
  }

  ws.on('pong', () => { ws._alive = true; });

  ws.on('message', async (buf) => {
    if (!checkRate(ws)) return;
    let j;
    try {
      j = JSON.parse(buf.toString('utf8'));
    } catch (_) {
      return;
    }
    const op = String(j.op || '');

    if (op === 'ping') {
      return ws.send(JSON.stringify({ op: 'pong', t: Date.now() }));
    }
    if (op === 'sub' && Array.isArray(j.channels)) {
      for (const ch of j.channels.slice(0, 100)) subscribe(ws, String(ch));
      return;
    }
    if (op === 'unsub' && Array.isArray(j.channels)) {
      for (const ch of j.channels) unsubscribe(ws, String(ch));
      return;
    }
    if (op === 'typing') {
      const ch = String(j.ch || '');
      if (!ch) return;
      broadcast(ch, { op: 'typing', ch, uid: ws._uid, name: String(j.name || ''), rec: !!j.rec, t: Date.now() }, ws);
      return;
    }
    if (op === 'read') {
      const ch = String(j.ch || '');
      const t = Number(j.t || Date.now());
      if (!ch) return;
      broadcast(ch, { op: 'read', ch, uid: ws._uid, t }, ws);
      if (ws._uid) saveReadCursor(ch, ws._uid, t);
      return;
    }
    if (op === 'del') {
      const ch = String(j.ch || '');
      const id = String(j.id || '');
      if (!ch || !id) return;
      try {
        await deleteMessage(ch, id);
      } catch (e) {
        console.error('[del]', e && e.message);
      }
      broadcast(ch, { op: 'del', ch, id, t: Date.now() }, null);
      return;
    }
    if (op === 'msg') {
      const ch = String(j.ch || '');
      const msg_id = String(j.id || `${Date.now()}_${crypto.randomBytes(3).toString('hex')}`);
      const body_enc = String(j.body || '');
      const created_ms = Number(j.t || Date.now());
      if (!ch || !body_enc.startsWith('BGB1:')) return;
      const saved = await saveMessage({ channel_id: ch, msg_id, body_enc, created_ms });
      const frame = {
        op: 'msg',
        ch,
        seq: saved.seq,
        id: saved.msg_id,
        body: saved.body_enc,
        aurl: saved.media_url,
        t: Number(saved.created_ms),
      };
      broadcast(ch, frame, null); // ارسال به همه اعضای اتاق از جمله فرستنده برای تایید seq
      deliverDmPeers(ch, frame); // تحویل مستقیم به دو طرفِ چت شخصی (گیرندهٔ تازه بدون subscribe)
      // تأیید صریح دریافت برای فرستنده — کلاینت بدون ack پیام را «ارسال‌شده» حساب نمی‌کند و در صف آفلاین می‌گذارد
      try {
        if (ws.readyState === WebSocket.OPEN) {
          ws.send(JSON.stringify({ op: 'ack', id: saved.msg_id, seq: saved.seq, ch }));
        }
      } catch (_) {}
    }
  });

  ws.on('close', () => {
    for (const ch of ws._rooms) unsubscribe(ws, ch);
    clients.delete(ws);
    if (ws._uid) {
      const c = (onlineUsers.get(ws._uid) || 1) - 1;
      if (c <= 0) onlineUsers.delete(ws._uid);
      else onlineUsers.set(ws._uid, c);
    }
  });
});

// پینگ دوره‌ای برای پاکسازی اتصالات مرده
setInterval(() => {
  for (const ws of wss.clients) {
    if (!ws._alive) {
      ws.terminate();
      continue;
    }
    ws._alive = false;
    ws.ping();
  }
}, 30000);

initStore().then(() => {
  server.listen(PORT, HOST, () => {
    console.log(`[chat-server] Listening on http://${HOST}:${PORT} (WS: /ws)`);
  });
  // همگام‌سازی درخت خانوادگی: بار اول هنگام روشن شدن + هر ۱۵ دقیقه
  refreshTree('boot').catch(() => {});
  setInterval(() => refreshTree('interval').catch(() => {}), TREE_REFRESH_MS);
});

