'use strict';

/**
 * سرور چت لحظه‌ای، حضور، تماس صوتی/تصویری و ذخیره‌سازی ماندگار شجره‌نامه (نسخه ۲)
 * -------------------------------------------------------------------------------
 * - پیام‌های رمزنگاری‌شدهٔ سرتاسری (BGB1:... و BGB1Z:... فشرده بدون اتلاف)
 * - سازگار کامل با تمام کلاینت‌های قبلی و جدید Android + Web PWA
 * - امنیت حریم خصوصی چت‌های شخصی (dm_A_B فقط برای A و B)
 * - همگام‌سازی دلتا (GET /api/sync) + del_events برای حذف واقعی در کلاینت آفلاین
 * - ساعت مرجع سرور (GET /api/time — Asia/Tehran +03:30)
 * - حضور زنده و آمار بازدید در PostgreSQL + پخش آنی روی WebSocket
 * - کنترل سهمیه رسانه توسط مدیر + ثبت در media_files + پخش HTTP Range (206)
 * - پایش خودکار دیسک + فشرده‌سازی بدون اتلاف پیام‌ها بدون حذف حتی یک پیام + هشدار مدیر
 * - سیگنالینگ کامل تماس صوتی/تصویری یک‌به‌یک و کنفرانس گروهی WebRTC + صفحه /call
 */

const fs = require('fs');
const path = require('path');
const http = require('http');
const https = require('https');
const tls = require('tls');
const zlib = require('zlib');
const crypto = require('crypto');
const { URL } = require('url');
const { WebSocketServer, WebSocket } = require('ws');
let webPush = null;
try { webPush = require('web-push'); } catch (_) {}

// ===== کلیدهای VAPID رایگان برای Web Push (ذخیره‌سازی ماندگار در دیسک/دیتا) =====
const VAPID_FILE = path.join(process.env.MEDIA_DIR || '/data/media', '.vapid_keys.json');
let vapidKeys = null;
function initVapid() {
  if (!webPush) {
    console.warn('[push] web-push package not installed; Web Push disabled.');
    return;
  }
  const subj = String(process.env.VAPID_SUBJECT || 'mailto:admin@payeshschool.ir').trim();
  const envPub = String(process.env.VAPID_PUBLIC_KEY || '').trim();
  const envPriv = String(process.env.VAPID_PRIVATE_KEY || '').trim();
  if (envPub && envPriv) {
    vapidKeys = { publicKey: envPub, privateKey: envPriv };
  } else {
    try {
      if (fs.existsSync(VAPID_FILE)) {
        const j = JSON.parse(fs.readFileSync(VAPID_FILE, 'utf8'));
        if (j && j.publicKey && j.privateKey) vapidKeys = j;
      }
    } catch (_) {}
    if (!vapidKeys) {
      vapidKeys = webPush.generateVAPIDKeys();
      try {
        fs.mkdirSync(path.dirname(VAPID_FILE), { recursive: true });
        fs.writeFileSync(VAPID_FILE, JSON.stringify(vapidKeys, null, 2), { mode: 0o600 });
      } catch (e) {
        console.error('[push] failed to persist VAPID keys:', e && e.message);
      }
    }
  }
  webPush.setVapidDetails(subj, vapidKeys.publicKey, vapidKeys.privateKey);
  console.log(`[push] VAPID Web Push ready (pub=${vapidKeys.publicKey.slice(0, 12)}...)`);
}
initVapid();

// ===== Firebase Cloud Messaging (FCM HTTP v1) — بدون نیاز به پکیج خارجی =====
const FCM_KEY_FILE = String(process.env.FCM_SERVICE_ACCOUNT_PATH || '/data/secrets/firebase-adminsdk.json').trim();
let fcmCreds = null;
let fcmTokenCache = { token: '', expMs: 0 };

function initFcm() {
  try {
    if (!FCM_KEY_FILE || !fs.existsSync(FCM_KEY_FILE)) {
      console.warn(`[fcm] service account file not found at ${FCM_KEY_FILE}; FCM disabled.`);
      return;
    }
    const raw = JSON.parse(fs.readFileSync(FCM_KEY_FILE, 'utf8'));
    if (!raw || !raw.project_id || !raw.client_email || !raw.private_key) {
      console.warn('[fcm] invalid service account json; FCM disabled.');
      return;
    }
    fcmCreds = {
      project_id: String(raw.project_id),
      client_email: String(raw.client_email),
      private_key: String(raw.private_key),
      token_uri: String(raw.token_uri || 'https://oauth2.googleapis.com/token'),
    };
    console.log(`[fcm] HTTP v1 ready (project=${fcmCreds.project_id})`);
  } catch (e) {
    console.error('[fcm] init error:', e && e.message);
  }
}
initFcm();

function b64url(input) {
  return Buffer.from(input).toString('base64').replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
}

// POST بدون-pool (agent:false = اتصال تازه) + یک retry؛ از خرابی اتصال‌های خوابیدهٔ undici دور می‌ماند
function httpsPostOnce(urlStr, bodyStr, headers) {
  return new Promise((resolve, reject) => {
    let u;
    try { u = new URL(urlStr); } catch (e) { reject(e); return; }
    const req = https.request({
      hostname: u.hostname, port: u.port || 443, path: u.pathname + u.search,
      method: 'POST', agent: false, timeout: 20000, family: 4, // IPv4 اجباری: IPv6 این VPS خراب است (ENETUNREACH)
      headers: { ...(headers || {}), 'Content-Length': Buffer.byteLength(bodyStr) },
    }, (res) => {
      let d = '';
      res.on('data', (c) => { d += c; });
      res.on('end', () => resolve({ status: res.statusCode || 0, body: d }));
    });
    req.on('timeout', () => req.destroy(new Error('timeout')));
    req.on('error', reject);
    req.end(bodyStr);
  });
}
async function httpsPostRetry(urlStr, bodyStr, headers) {
  let lastErr = null;
  for (let attempt = 0; attempt < 2; attempt++) {
    try { return await httpsPostOnce(urlStr, bodyStr, headers); }
    catch (e) { lastErr = e; await new Promise((r) => setTimeout(r, 400)); }
  }
  throw lastErr;
}

async function getFcmAccessToken() {
  if (!fcmCreds) return null;
  const now = Date.now();
  if (fcmTokenCache.token && now < fcmTokenCache.expMs - 60 * 1000) return fcmTokenCache.token;
  const iat = Math.floor(now / 1000);
  const exp = iat + 3600;
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claim = b64url(JSON.stringify({
    iss: fcmCreds.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: fcmCreds.token_uri,
    iat,
    exp,
  }));
  const signingInput = `${header}.${claim}`;
  const signer = crypto.createSign('RSA-SHA256');
  signer.update(signingInput);
  signer.end();
  const sig = signer.sign(fcmCreds.private_key).toString('base64').replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
  const assertion = `${signingInput}.${sig}`;
  const tokResp = await httpsPostRetry(fcmCreds.token_uri, new URLSearchParams({
    grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
    assertion,
  }).toString(), { 'Content-Type': 'application/x-www-form-urlencoded' });
  if (tokResp.status < 200 || tokResp.status >= 300) {
    throw new Error(`oauth2 ${tokResp.status}: ${String(tokResp.body || '').slice(0, 200)}`);
  }
  const j = JSON.parse(tokResp.body || '{}');
  fcmTokenCache = {
    token: String(j.access_token || ''),
    expMs: now + (Number(j.expires_in) || 3500) * 1000,
  };
  return fcmTokenCache.token;
}

const lastFcmByUserChan = new Map();

// ===== دوزبانگی اعلان‌ها: زبانِ ذخیره‌شدهٔ هر دستگاه (push_tokens.lang) =====
let _pushLangEnsured = false;
async function ensurePushLangColumn() {
  if (_pushLangEnsured || !pool) return;
  try { await pool.query('ALTER TABLE push_tokens ADD COLUMN IF NOT EXISTS lang text'); } catch (_) {}
  _pushLangEnsured = true;
}
function locPushTexts(lang, title, body, titleCkb, bodyCkb, isCall) {
  const ckb = lang === 'ckb';
  return {
    title: ckb && titleCkb ? String(titleCkb) : String(title || 'بگ‌زاده‌های بانه'),
    body: ckb
      ? String(bodyCkb || (isCall ? 'پەیوەندی هاتووە' : 'نامەی نوێت هەیە'))
      : String(body || (isCall ? 'تماس ورودی' : 'پیام جدید دارید')),
  };
}

async function dispatchFcmPush({ ch = '', senderUid = '', targetUids = null, title = 'بگ‌زاده‌های بانه', body = 'پیام جدید دارید', tag = '', url = '/', msgMs = 0, msgId = '', callData = null, titleCkb = null, bodyCkb = null, senderName = '' }) {
  if (!fcmCreds || !pool) return;
  const isCall = ch === 'call';
  if (!isCall && !isPushChatChannel(ch)) return;
  try {
    const now = Date.now();
    const effectiveMsgMs = Number(msgMs) > 0 ? Number(msgMs) : now;
    let filterUsers = null;
    if (Array.isArray(targetUids) && targetUids.length) {
      filterUsers = new Set(targetUids.map(String).filter(Boolean));
    } else if (ch && ch.startsWith('dm_')) {
      const peers = parseDmPeers(ch);
      if (peers) filterUsers = new Set(peers.filter((p) => p !== senderUid));
    }
    await ensurePushLangColumn();
    let rows = [];
    if (filterUsers && filterUsers.size > 0) {
      const res = await pool.query(
        'SELECT user_id, device_id, fcm_token, lang FROM push_tokens WHERE user_id = ANY($1::text[])',
        [Array.from(filterUsers)]
      );
      rows = res.rows;
    } else if (!filterUsers) {
      const res = await pool.query(
        'SELECT user_id, device_id, fcm_token, lang FROM push_tokens WHERE user_id <> $1',
        [String(senderUid || '')]
      );
      rows = res.rows;
    }
    if (!rows.length) return;

    const readMap = new Map();
    if (!isCall && ch) {
      try {
        const uids = Array.from(new Set(rows.map((r) => String(r.user_id))));
        const rres = await pool.query(
          'SELECT user_id, last_ms FROM read_cursors WHERE channel_id = $1 AND user_id = ANY($2::text[])',
          [String(ch), uids]
        );
        for (const rr of rres.rows) readMap.set(String(rr.user_id), Number(rr.last_ms) || 0);
      } catch (_) {}
    }

    const eligibleUsers = new Set();
    for (const r of rows) {
      const uid = String(r.user_id);
      if (senderUid && uid === String(senderUid)) continue;
      if (!isCall) {
        if ((readMap.get(uid) || 0) >= effectiveMsgMs) continue;
        const ck = `${uid}\0${ch}`;
        if (now - (lastFcmByUserChan.get(ck) || 0) < PUSH_COOLDOWN_MS) continue;
      }
      eligibleUsers.add(uid);
    }
    if (!eligibleUsers.size) return;
    if (!isCall) {
      for (const uid of eligibleUsers) lastFcmByUserChan.set(`${uid}\0${ch}`, now);
      if (lastFcmByUserChan.size > 5000) {
        for (const [k, t] of lastFcmByUserChan) {
          if (now - t > PUSH_COOLDOWN_MS * 4) lastFcmByUserChan.delete(k);
        }
      }
    }

    const targetRows = rows.filter((r) => eligibleUsers.has(String(r.user_id)) && r.fcm_token);
    if (!targetRows.length) return;

    const accessToken = await getFcmAccessToken();
    if (!accessToken) return;
    const fcmUrl = `https://fcm.googleapis.com/v1/projects/${fcmCreds.project_id}/messages:send`;
    const stableTag = String(tag || (isCall ? `bgb-call-${now}` : `bgb-${ch || 'msg'}`));
    const channelId = isCall ? 'calls_v2' : 'chat';
    await Promise.allSettled(targetRows.map(async (r) => {
      try {
        const lt = locPushTexts(r.lang, title, body, titleCkb, bodyCkb, isCall);
        const dataPayload = {
          type: isCall ? 'call' : 'msg',
          ch: String(ch || ''),
          senderName: String(senderName || ''),
          senderUid: String(senderUid || ''),
          tag: stableTag,
          url: String(url || '/'),
          msgId: String(msgId || ''),
          msgMs: String(effectiveMsgMs),
          title: lt.title,
          body: lt.body,
          ...(isCall && callData ? {
            room: String(callData.room || ''),
            peer: String(callData.peer || ''),
            peerName: String(callData.peerName || ''),
            video: String(callData.video || '0'),
          } : {}),
        };
        const msgBody = {
          message: {
            token: String(r.fcm_token),
            data: dataPayload,
            android: {
              priority: 'HIGH',
              ttl: isCall ? '45s' : '3600s',
              // پیام عادی: data-only خالص تا خود اپ اعلان استایل‌دار (نام فرستنده + استک) بسازد؛
              // تماس: سیستم اعلان تماس را با عنوان/متن نشان می‌دهد.
              ...(isCall ? {
                notification: {
                  channel_id: channelId,
                  tag: stableTag,
                  icon: 'ic_stat_notify',
                  color: '#145DA0',
                  default_vibrate_timings: true,
                  notification_priority: 'PRIORITY_MAX',
                  default_sound: true,
                  title: lt.title,
                  body: lt.body,
                },
              } : {}),
            },
          },
        };
        const resp = await httpsPostRetry(fcmUrl, JSON.stringify(msgBody), {
          Authorization: `Bearer ${accessToken}`,
          'Content-Type': 'application/json',
        });
        if (resp.status < 200 || resp.status >= 300) {
          const errTxt = String(resp.body || '');
          if (resp.status === 404 || errTxt.includes('UNREGISTERED') || errTxt.includes('INVALID_ARGUMENT')) {
            await pool.query('DELETE FROM push_tokens WHERE fcm_token = $1', [String(r.fcm_token)]).catch(() => {});
          } else {
            console.warn('[fcm] send failed:', resp.status, errTxt.slice(0, 180));
          }
        }
      } catch (e) {
        console.warn('[fcm] send err:', e && e.message, e && e.code);
      }
    }));
  } catch (e) {
    console.warn('[fcm] dispatch err:', e && e.message);
  }
}

const localWebPushSubs = new Map(); // fallback when pool is null

async function saveWebPushSub(userId, sub, ua = '') {
  const endpoint = String((sub && sub.endpoint) || '').trim();
  const p256dh = String((sub && sub.keys && sub.keys.p256dh) || '').trim();
  const auth = String((sub && sub.keys && sub.keys.auth) || '').trim();
  if (!endpoint || !p256dh || !auth || !userId) return false;
  const now = Date.now();
  if (pool) {
    await pool.query(
      `INSERT INTO web_push_subs (endpoint, user_id, p256dh, auth, ua, updated_ms)
       VALUES ($1, $2, $3, $4, $5, $6)
       ON CONFLICT (endpoint) DO UPDATE
         SET user_id = EXCLUDED.user_id, p256dh = EXCLUDED.p256dh, auth = EXCLUDED.auth,
             ua = EXCLUDED.ua, updated_ms = EXCLUDED.updated_ms`,
      [endpoint, String(userId).slice(0, 80), p256dh, auth, String(ua || '').slice(0, 200), now]
    );
  } else {
    localWebPushSubs.set(endpoint, { endpoint, user_id: String(userId), p256dh, auth, ua, updated_ms: now });
  }
  return true;
}

async function deleteWebPushSub(endpoint) {
  if (!endpoint) return;
  if (pool) {
    await pool.query('DELETE FROM web_push_subs WHERE endpoint = $1', [String(endpoint)]).catch(() => {});
  } else {
    localWebPushSubs.delete(String(endpoint));
  }
}

const NON_PUSH_CHANNELS = new Set([
  'presence', 'channels', 'channel_requests', 'contacts', 'funds', 'payments',
  'blocklist', 'profiles', 'family_reports', 'tree_reports', 'events',
  'famnotify', 'security', 'sessions', 'votes', 'call', 'meta', 'sync',
  'adminbox', 'local', 'join_requests', 'reports', 'settings',
]);
const lastPushByUserChan = new Map();
const PUSH_COOLDOWN_MS = 30 * 1000;

function isPushChatChannel(ch) {
  const c = String(ch || '').trim();
  if (!c) return false;
  if (NON_PUSH_CHANNELS.has(c)) return false;
  if (c.endsWith('_cache') || c.endsWith('_req') || c.endsWith('_requests')) return false;
  return true;
}

async function dispatchWebPush({ ch = '', senderUid = '', targetUids = null, title = 'بگ‌زاده‌های بانه', body = 'پیام جدید دارید', tag = '', url = '/', msgMs = 0, msgId = '', actions = null, callData = null, titleCkb = null, bodyCkb = null, senderName = '' }) {
  dispatchFcmPush({ ch, senderUid, targetUids, title, body, tag, url, msgMs, msgId, callData, titleCkb, bodyCkb, senderName });
  if (!webPush || !vapidKeys) return;
  const isCall = ch === 'call';
  if (!isCall && !isPushChatChannel(ch)) return;
  try {
    const now = Date.now();
    const effectiveMsgMs = Number(msgMs) > 0 ? Number(msgMs) : now;
    let rows = [];
    let filterUsers = null;
    if (Array.isArray(targetUids) && targetUids.length) {
      filterUsers = new Set(targetUids.map(String).filter(Boolean));
    } else if (ch && ch.startsWith('dm_')) {
      const peers = parseDmPeers(ch);
      if (peers) {
        filterUsers = new Set(peers.filter((p) => p !== senderUid));
      }
    }
    if (pool) {
      if (filterUsers && filterUsers.size > 0) {
        const res = await pool.query(
          'SELECT endpoint, user_id, p256dh, auth FROM web_push_subs WHERE user_id = ANY($1::text[])',
          [Array.from(filterUsers)]
        );
        rows = res.rows;
      } else if (!filterUsers) {
        const res = await pool.query(
          'SELECT endpoint, user_id, p256dh, auth FROM web_push_subs WHERE user_id <> $1',
          [String(senderUid || '')]
        );
        rows = res.rows;
      }
    } else {
      for (const r of localWebPushSubs.values()) {
        if (filterUsers) {
          if (filterUsers.has(r.user_id)) rows.push(r);
        } else if (r.user_id !== senderUid) {
          rows.push(r);
        }
      }
    }
    if (!rows.length) return;

    // فیلتر: کاربرانی که این کانال را قبلاً خوانده‌اند یا به‌تازگی اعلان گرفته‌اند (جلوگیری از نوتیف رگباری)
    const eligibleUsers = new Set();
    let readMap = new Map();
    if (!isCall && pool && ch) {
      try {
        const uids = Array.from(new Set(rows.map((r) => r.user_id)));
        const rres = await pool.query(
          'SELECT user_id, last_ms FROM read_cursors WHERE channel_id = $1 AND user_id = ANY($2::text[])',
          [String(ch), uids]
        );
        for (const rr of rres.rows) readMap.set(String(rr.user_id), Number(rr.last_ms) || 0);
      } catch (_) {}
    } else if (!isCall && !pool && ch) {
      for (const r of rows) {
        const cur = localReadCursors.get(`${r.user_id}\0${ch}`);
        if (cur) readMap.set(String(r.user_id), Number(cur.last_ms) || 0);
      }
    }
    for (const r of rows) {
      const uid = String(r.user_id);
      if (senderUid && uid === String(senderUid)) continue;
      if (!isCall) {
        const readMs = readMap.get(uid) || 0;
        if (readMs >= effectiveMsgMs) continue;
        const ck = `${uid}\0${ch}`;
        const prevPush = lastPushByUserChan.get(ck) || 0;
        if (now - prevPush < PUSH_COOLDOWN_MS) continue;
      }
      eligibleUsers.add(uid);
    }
    if (!eligibleUsers.size) return;
    if (!isCall) {
      for (const uid of eligibleUsers) lastPushByUserChan.set(`${uid}\0${ch}`, now);
      if (lastPushByUserChan.size > 5000) {
        for (const [k, t] of lastPushByUserChan) {
          if (now - t > PUSH_COOLDOWN_MS * 4) lastPushByUserChan.delete(k);
        }
      }
    }
    const targetRows = rows.filter((r) => eligibleUsers.has(String(r.user_id)));
    if (!targetRows.length) return;

    const stableTag = tag || (isCall ? `bgb-call-${now}` : `bgb-${ch || 'msg'}`);
    const langMap = new Map();
    if (pool) {
      try {
        await ensurePushLangColumn();
        const uids = Array.from(eligibleUsers);
        if (uids.length) {
          const lr = await pool.query('SELECT user_id, lang FROM push_tokens WHERE user_id = ANY($1::text[])', [uids]);
          for (const rr of lr.rows) {
            if (String(rr.lang || '') === 'ckb') langMap.set(String(rr.user_id), 'ckb');
          }
        }
      } catch (_) {}
    }
    const ACTION_CKB = { 'پاسخ': 'وەڵامدانەوە', 'رد تماس': 'ڕەتکردنەوەی پەیوەندی' };
    const mkPayload = (lang) => {
      const lt = locPushTexts(lang, title, body, titleCkb, bodyCkb, isCall);
      const acts = lang === 'ckb' && Array.isArray(actions)
        ? actions.map((a) => ({ ...a, title: ACTION_CKB[a.title] || a.title }))
        : actions;
      return JSON.stringify({
        title: lt.title,
        body: lt.body,
        icon: '/icons/Icon-192.png',
        badge: '/icons/badge-96.png',
        tag: String(stableTag),
        renotify: isCall,
        url: String(url || '/'),
        ch: String(ch || ''),
        senderName: String(senderName || ''),
        id: String(msgId || ''),
        ...(Array.isArray(acts) ? { actions: acts } : {}),
        t: now,
      });
    };
    const opts = { TTL: isCall ? 60 : 3600, urgency: isCall ? 'high' : 'normal' };
    await Promise.allSettled(targetRows.map(async (r) => {
      try {
        await webPush.sendNotification(
          { endpoint: r.endpoint, keys: { p256dh: r.p256dh, auth: r.auth } },
          mkPayload(langMap.get(String(r.user_id))),
          opts
        );
      } catch (e) {
        const code = Number(e && e.statusCode);
        if (code === 404 || code === 410) {
          await deleteWebPushSub(r.endpoint);
        }
      }
    }));
  } catch (e) {
    console.error('[push] dispatch failed:', e && e.message);
  }
}

// نام نمایشی فرستنده که کلاینت کنار پیام می‌فرستد — فقط برای عنوان اعلان پس‌زمینه
function pnClean(v) {
  const s = String(v || '').replace(/\s+/g, ' ').trim();
  return s.slice(0, 60);
}

function pushMetaForChannel(ch) {
  if (ch === 'announcements') return { title: 'اطلاعیه جدید', body: 'یک اطلاعیه جدید در برنامه منتشر شد', titleCkb: 'ڕاگەیاندنێکی نوێ', bodyCkb: 'ڕاگەیاندنێکی نوێ لە بەرنامەکەدا بڵاوکرایەوە' };
  if (ch === 'public') return { title: 'پیام جدید — عمومی طایفه', body: 'یک پیام جدید در گفتگوی عمومی ارسال شد', titleCkb: 'نامەی نوێ — گشتیی تیرە', bodyCkb: 'نامەیەکی نوێ لە گفتوگۆی گشتی نێردرا' };
  if (ch === 'darineh') return { title: 'پیام جدید — دارینه', body: 'یک پیام جدید در کانال دارینه ارسال شد', titleCkb: 'نامەی نوێ — دارینە', bodyCkb: 'نامەیەکی نوێ لە کەناڵی دارینە نێردرا' };
  if (ch === 'council') return { title: 'پیام جدید — شورای طایفه', body: 'یک پیام جدید در گفتگوی شورا ارسال شد', titleCkb: 'نامەی نوێ — شوراکانی تیرە', bodyCkb: 'نامەیەکی نوێ لە گفتوگۆی شورا نێردرا' };
  if (ch && ch.startsWith('dm_')) return { title: 'پیام خصوصی جدید', body: 'یک پیام جدید در گفتگوی شخصی دریافت کردید', titleCkb: 'نامەی تایبەتی نوێ', bodyCkb: 'نامەیەکی نوێ لە گفتوگۆی تایبەتت وەرگرت' };
  return { title: 'پیام جدید در گفتگو', body: 'یک پیام جدید در یکی از کانال‌ها یا گروه‌ها ارسال شد', titleCkb: 'نامەی نوێ لە گفتوگۆدا', bodyCkb: 'نامەیەکی نوێ لە یەکێک لە کەناڵەکان یان گرووپەکان نێردرا' };
}

// ===== تنظیمات ورود امن مدیر با کد تأیید ایمیل =====
const ADMIN_ALLOWED_EMAIL = String(process.env.ADMIN_ALLOWED_EMAIL || 'reza.ahmadi.baneh@gmail.com').trim().toLowerCase();
const SMTP_HOST = String(process.env.SMTP_HOST || '').trim();
const SMTP_PORT = Number(process.env.SMTP_PORT || 465);
const SMTP_USER = String(process.env.SMTP_USER || '').trim();
const SMTP_PASS = String(process.env.SMTP_PASS || '');
const SMTP_FROM = String(process.env.SMTP_FROM || SMTP_USER || 'no-reply@payeshschool.ir').trim();
const adminOtpState = { salt: '', hash: '', expiresAt: 0, attempts: 0, reqTimes: [] };

function hashOtp(otp, salt) {
  return crypto.createHash('sha256').update(`${salt}:${otp}`).digest('hex');
}

function sendSmtpEmail(to, subject, text) {
  return new Promise((resolve, reject) => {
    if (!SMTP_HOST || !SMTP_USER || !SMTP_PASS) {
      return reject(new Error('smtp_not_configured'));
    }
    const socket = tls.connect({ host: SMTP_HOST, port: SMTP_PORT, servername: SMTP_HOST, timeout: 15000 });
    socket.setEncoding('utf8');
    let step = 0;
    let buf = '';
    const send = (line) => socket.write(`${line}\r\n`);
    const finish = (err) => {
      try { socket.end(); socket.destroy(); } catch {}
      if (err) reject(err); else resolve(true);
    };
    socket.on('error', finish);
    socket.on('timeout', () => finish(new Error('smtp_timeout')));
    socket.on('data', (chunk) => {
      buf += chunk;
      const lines = buf.split(/\r?\n/);
      buf = lines.pop() || '';
      for (const ln of lines) {
        if (!/^\d{3} /.test(ln)) continue;
        const code = Number(ln.slice(0, 3));
        if (code >= 400) return finish(new Error(`smtp_${code}`));
        if (step === 0 && code === 220) { step = 1; send('EHLO shajare.payeshschool.ir'); }
        else if (step === 1 && code === 250) { step = 2; send('AUTH LOGIN'); }
        else if (step === 2 && code === 334) { step = 3; send(Buffer.from(SMTP_USER).toString('base64')); }
        else if (step === 3 && code === 334) { step = 4; send(Buffer.from(SMTP_PASS).toString('base64')); }
        else if (step === 4 && code === 235) { step = 5; send(`MAIL FROM:<${SMTP_FROM}>`); }
        else if (step === 5 && code === 250) { step = 6; send(`RCPT TO:<${to}>`); }
        else if (step === 6 && code === 250) { step = 7; send('DATA'); }
        else if (step === 7 && code === 354) {
          step = 8;
          const b64Subj = `=?UTF-8?B?${Buffer.from(subject, 'utf8').toString('base64')}?=`;
          const body = Buffer.from(text, 'utf8').toString('base64').replace(/(.{76})/g, '$1\r\n');
          send(`From: <${SMTP_FROM}>\r\nTo: <${to}>\r\nSubject: ${b64Subj}\r\nMIME-Version: 1.0\r\nContent-Type: text/plain; charset=UTF-8\r\nContent-Transfer-Encoding: base64\r\n\r\n${body}\r\n.`);
        } else if (step === 8 && code === 250) { step = 9; send('QUIT'); return finish(); }
      }
    });
  });
}

const PORT = Number(process.env.PORT || 8080);
const HOST = process.env.HOST || '0.0.0.0';
const PUBLIC_BASE_URL = (process.env.PUBLIC_BASE_URL || `http://localhost:${PORT}`).replace(/\/+$/, '');
const GOOGLE_CLIENT_ID = String(process.env.GOOGLE_CLIENT_ID || '').trim();
const GOOGLE_CLIENT_SECRET = String(process.env.GOOGLE_CLIENT_SECRET || '').trim();
const GOOGLE_REDIRECT_URI = String(process.env.GOOGLE_REDIRECT_URI || `${PUBLIC_BASE_URL}/api/admin/auth/google/callback`).trim();
const adminOAuthStates = new Map();
// بلیت‌های یک‌بارمصرف و کوتاه‌عمر اتصال WebSocket: کلاینت به‌جای توکن
// نشست در URL (که در لاگ‌های Caddy می‌ماند) بلیت ۶۰ ثانیه‌ای می‌گیرد.
// شمارندهٔ پذیرش بدون اعتبارنامه (حالت legacy): قبل از سخت‌گیری کامل
// (SESSION_ENFORCE_STRICT) باید صفرشدن آن از کلاینت‌های جدید دیده شود.
let legacyAuthAccepts = 0;
let legacySessionIssues = 0;
const SESSION_ISSUE_REQUIRE_PROOF = String(process.env.SESSION_ISSUE_REQUIRE_PROOF || '').toLowerCase() === 'true';
let legacyAuthLastLogMs = 0;
function noteLegacyAuth(kind) {
  legacyAuthAccepts++;
  const now = Date.now();
  if (now - legacyAuthLastLogMs > 60000) {
    legacyAuthLastLogMs = now;
    console.log(`[legacy-auth] accept kind=${kind} total=${legacyAuthAccepts} strict=${SESSION_ENFORCE_STRICT}`);
  }
}
const wsTickets = new Map(); // ticket -> {uid, exp}
const WS_TICKET_TTL_MS = 60000;
function consumeWsTicket(ticket) {
  const t = String(ticket || '').trim();
  if (!t) return null;
  const rec = wsTickets.get(t);
  if (!rec) return null;
  wsTickets.delete(t); // یک‌بارمصرف: حتی در صورت انقضا هم پاک می‌شود
  if (!rec.exp || rec.exp < Date.now()) return null;
  return rec.uid;
}
const adminSessionTokens = new Map(); // token -> expiresAt (backed by PostgreSQL admin_sessions)
const adminLoginFails = new Map(); // ip -> { count, lockUntil }
const ADMIN_AUTH_FILE = process.env.ADMIN_AUTH_FILE || path.join(process.env.DATA_DIR || '/data', 'admin_auth.json');
let adminPasswordHash = String(process.env.ADMIN_PASSWORD_HASH || '').trim(); // scrypt$<salt>$<hex>
let securityPolicy = {
  mode: 'women',
  degree: 4,
  womenMinGen: 12,
  hideProtectedWomen: true,
  contactLimitOn: true,
  contactDegree: 4,
  chatWomanRule: 'mahram', // 'mahram' | 'cousins' | 'open'
  chatFemaleSameSexOpen: true,
  inviteLimitOn: true,
  inviteDegree: 4,
  updatedMs: 0,
};

function hashAdminPassword(password) {
  const salt = crypto.randomBytes(16).toString('hex');
  const key = crypto.scryptSync(String(password), salt, 32).toString('hex');
  return `scrypt$${salt}$${key}`;
}

function verifyAdminPassword(password, stored) {
  if (!stored || !stored.startsWith('scrypt$')) return false;
  const parts = stored.split('$');
  if (parts.length !== 3) return false;
  const salt = parts[1];
  const expected = Buffer.from(parts[2], 'hex');
  const actual = crypto.scryptSync(String(password), salt, expected.length);
  return expected.length === actual.length && crypto.timingSafeEqual(expected, actual);
}

async function ensureAdminTables() {
  if (pool) {
    await pool.query(`
      CREATE TABLE IF NOT EXISTS admin_kv (
        k TEXT PRIMARY KEY,
        v TEXT NOT NULL,
        updated_ms BIGINT NOT NULL DEFAULT 0
      );
      CREATE TABLE IF NOT EXISTS admin_sessions (
        token TEXT PRIMARY KEY,
        email TEXT NOT NULL,
        expires_ms BIGINT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS verify_alerts (
        id TEXT PRIMARY KEY,
        person_id TEXT NOT NULL,
        person_name TEXT NOT NULL DEFAULT '',
        device_id TEXT NOT NULL DEFAULT '',
        fail_count INT NOT NULL DEFAULT 1,
        wrong_count INT NOT NULL DEFAULT 0,
        asked_count INT NOT NULL DEFAULT 0,
        phase TEXT NOT NULL DEFAULT 'questions',
        escalated BOOLEAN NOT NULL DEFAULT FALSE,
        resolved BOOLEAN NOT NULL DEFAULT FALSE,
        first_ms BIGINT NOT NULL DEFAULT 0,
        last_ms BIGINT NOT NULL DEFAULT 0
      );
    `);
  }
}

async function loadAdminState() {
  try {
    if (pool) {
      await ensureAdminTables();
      const kv = await pool.query('SELECT k, v, updated_ms FROM admin_kv');
      for (const r of kv.rows) {
        if (r.k === 'password_hash' && r.v) adminPasswordHash = String(r.v);
        if (r.k === 'security_policy' && r.v) {
          try {
            securityPolicy = { ...securityPolicy, ...JSON.parse(r.v), updatedMs: Number(r.updated_ms || 0) };
          } catch (_) {}
        }
      }
      await pool.query('DELETE FROM admin_sessions WHERE expires_ms <= $1', [Date.now()]);
      const sess = await pool.query('SELECT token, expires_ms FROM admin_sessions');
      for (const r of sess.rows) adminSessionTokens.set(String(r.token), Number(r.expires_ms));
    } else if (fs.existsSync(ADMIN_AUTH_FILE)) {
      const j = JSON.parse(fs.readFileSync(ADMIN_AUTH_FILE, 'utf8'));
      if (j.passwordHash) adminPasswordHash = String(j.passwordHash);
      if (j.securityPolicy && typeof j.securityPolicy === 'object') {
        securityPolicy = { ...securityPolicy, ...j.securityPolicy };
      }
      if (j.sessions && typeof j.sessions === 'object') {
        const now = Date.now();
        for (const [t, exp] of Object.entries(j.sessions)) {
          if (Number(exp) > now) adminSessionTokens.set(t, Number(exp));
        }
      }
    }
    await ensureAuthTables();
    console.log(`[admin-auth] loaded hash=${adminPasswordHash ? 'set' : 'unset'} sessions=${adminSessionTokens.size} chatRule=${securityPolicy.chatWomanRule}`);
  } catch (e) {
    console.error('[admin-auth] load failed:', e && e.message);
  }
}

async function saveAdminKv(k, v, ts = Date.now()) {
  if (pool) {
    await ensureAdminTables();
    await pool.query(
      `INSERT INTO admin_kv (k, v, updated_ms) VALUES ($1, $2, $3)
       ON CONFLICT (k) DO UPDATE SET v = EXCLUDED.v, updated_ms = EXCLUDED.updated_ms`,
      [k, String(v), ts]
    );
  } else {
    saveAdminFile();
  }
}

function saveAdminFile() {
  try {
    fs.mkdirSync(path.dirname(ADMIN_AUTH_FILE), { recursive: true });
    const sessions = {};
    const now = Date.now();
    for (const [t, exp] of adminSessionTokens.entries()) {
      if (exp > now) sessions[t] = exp;
    }
    fs.writeFileSync(ADMIN_AUTH_FILE, JSON.stringify({
      passwordHash: adminPasswordHash,
      securityPolicy,
      sessions,
    }));
  } catch (_) {}
}

async function issueAdminSession(email = ADMIN_ALLOWED_EMAIL) {
  const token = crypto.randomBytes(24).toString('hex');
  const expiresAt = Date.now() + 30 * 24 * 60 * 60 * 1000;
  adminSessionTokens.set(token, expiresAt);
  if (pool) {
    try {
      await ensureAdminTables();
      await pool.query(
        'INSERT INTO admin_sessions (token, email, expires_ms) VALUES ($1, $2, $3)',
        [token, email, expiresAt]
      );
    } catch (_) {}
  } else {
    saveAdminFile();
  }
  return { token, expiresAt };
}

function isValidAdminSession(token) {
  if (!token) return false;
  const exp = adminSessionTokens.get(String(token).trim()) || 0;
  return exp > Date.now();
}

function extractAdminToken(req, bodyToken = '') {
  const hdr = String(req.headers['x-admin-token'] || '').trim();
  if (hdr) return hdr;
  if (bodyToken) return String(bodyToken).trim();
  const auth = String(req.headers['authorization'] || '').trim();
  if (auth.startsWith('Admin ')) return auth.slice(6).trim();
  return '';
}

function isAdminAuthorized(req, bodyToken = '') {
  const tok = extractAdminToken(req, bodyToken);
  if (isValidAdminSession(tok)) return true;
  return Boolean(API_KEY) && authorized(req);
}

const SESSION_ENFORCE_STRICT = String(process.env.SESSION_ENFORCE_STRICT || '').toLowerCase() === 'true';

function getClientIp(req) {
  const xff = String(req.headers['x-forwarded-for'] || '').trim();
  if (xff) {
    const parts = xff.split(',').map((x) => x.trim()).filter(Boolean);
    if (parts.length > 0) return parts[parts.length - 1];
  }
  return String(req.headers['x-real-ip'] || (req.socket && req.socket.remoteAddress) || 'unknown').trim();
}

const ipRateBuckets = new Map();
function checkIpRate(scope, req, maxPerMin = 20) {
  const ip = getClientIp(req);
  const key = `${scope}:${ip}`;
  const now = Date.now();
  if (ipRateBuckets.size > 8000) {
    for (const [k, v] of ipRateBuckets) {
      if (now - v.winStart > 120000) ipRateBuckets.delete(k);
    }
    if (ipRateBuckets.size > 12000) {
      const drop = ipRateBuckets.size - 8000;
      let i = 0;
      for (const k of ipRateBuckets.keys()) {
        ipRateBuckets.delete(k);
        if (++i >= drop) break;
      }
    }
  }
  const rec = ipRateBuckets.get(key);
  if (!rec || now - rec.winStart > 60000) {
    ipRateBuckets.set(key, { count: 1, winStart: now });
    return true;
  }
  rec.count += 1;
  return rec.count <= maxPerMin;
}

function checkVerifyFailRate(req) {
  return checkIpRate('verify_fail', req, 20);
}

function hashToken(raw) {
  return crypto.createHash('sha256').update(String(raw || '')).digest('hex');
}

function extractSessionToken(req, url = null) {
  const hdr = String(req.headers['x-session-token'] || '').trim();
  if (hdr) return hdr;
  const auth = String(req.headers['authorization'] || '').trim();
  if (auth.startsWith('Session ')) return auth.slice(8).trim();
  if (url) {
    const qp = String(url.searchParams.get('st') || '').trim();
    if (qp) return qp;
  }
  // لایهٔ آخر: توکن از کوکی ماندگاری (مثلاً وقتی storage در iOS پاک شده)
  return sessionTokenFromCookie(req);
}

// ===== کوکی ماندگاری نشست (لایهٔ سوم ورود ماندگار روی وب/آیفون) =====
// کوکی‌ها برخلاف localStorage/IndexedDB در پاک‌سازی دوره‌ای iOS/Safari لمس
// نمی‌شوند و هنگام «افزودن به صفحه اصلی» در iOS 17.2+ از سافاری به PWA
// کپی می‌شوند؛ برای همین نشست علاوه بر حافظهٔ برنامه و IndexedDB در کوکی
// هم آینه می‌شود تا آیفون کاربر را بی‌خودی بیرون نکند.
const SESSION_COOKIE_NAME = 'bzb_session';
const SESSION_COOKIE_MAX_AGE = 90 * 24 * 60 * 60; // ۹۰ روز؛ هم‌مدت نشست سرور

function sessionCookieHeader(req, uid, token, maxAgeSec) {
  const host = String((req && req.headers && req.headers.host) || '').split(':')[0].toLowerCase();
  const parts = [
    `${SESSION_COOKIE_NAME}=${uid}:${token}`,
    'Path=/',
    `Max-Age=${maxAgeSec}`,
    'SameSite=Lax',
    'Secure',
  ];
  if (host === 'payeshschool.ir' || host.endsWith('.payeshschool.ir')) {
    parts.push('Domain=.payeshschool.ir');
  }
  return parts.join('; ');
}

function setSessionCookie(res, req, uid, token) {
  try {
    res.setHeader('Set-Cookie', sessionCookieHeader(req, uid, token, SESSION_COOKIE_MAX_AGE));
  } catch (_) {}
}

function clearSessionCookie(res, req) {
  try {
    res.setHeader('Set-Cookie', sessionCookieHeader(req, '', '', 0));
  } catch (_) {}
}

function sessionTokenFromCookie(req) {
  const raw = String((req && req.headers && req.headers.cookie) || '');
  if (!raw) return '';
  for (const part of raw.split(';')) {
    const p = part.trim();
    if (p.startsWith(SESSION_COOKIE_NAME + '=')) {
      const v = p.slice(SESSION_COOKIE_NAME.length + 1).trim();
      const i = v.indexOf(':');
      return (i >= 0 ? v.slice(i + 1) : v).trim();
    }
  }
  return '';
}


const userSessionCache = new Map(); // tokenHash -> { user_id, expires_ms, revoked, cached_at }
const localUserSessions = new Map();
const localDeviceCredentials = new Map();
const localInviteCodes = new Map();
const localBlockedDevices = new Map(); // device_key -> row
const localTrustedDevices = new Map(); // uid|device_key -> row

let _authTablesPromise = null;
function ensureAuthTables() {
  if (!pool) return Promise.resolve();
  if (!_authTablesPromise) {
    _authTablesPromise = _ensureAuthTablesOnce().catch((e) => {
      console.error('[auth] ensureAuthTables failed (will retry next call):', e && e.message);
      _authTablesPromise = null;
    });
  }
  return _authTablesPromise;
}
async function _ensureAuthTablesOnce() {
  if (!pool) return;
  await pool.query(`
    CREATE TABLE IF NOT EXISTS user_sessions (
      token_hash TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      device_id TEXT NOT NULL DEFAULT '',
      device_label TEXT NOT NULL DEFAULT '',
      entry_method TEXT NOT NULL DEFAULT '',
      ip TEXT NOT NULL DEFAULT '',
      created_ms BIGINT NOT NULL DEFAULT 0,
      last_seen_ms BIGINT NOT NULL DEFAULT 0,
      expires_ms BIGINT NOT NULL DEFAULT 0,
      revoked BOOLEAN NOT NULL DEFAULT FALSE,
      revoked_ms BIGINT NOT NULL DEFAULT 0,
      revoked_reason TEXT NOT NULL DEFAULT ''
    );
    CREATE INDEX IF NOT EXISTS idx_user_sessions_uid ON user_sessions(user_id, revoked);
    CREATE TABLE IF NOT EXISTS invite_codes (
      code_hash TEXT PRIMARY KEY,
      code_prefix TEXT NOT NULL DEFAULT '',
      person_id TEXT NOT NULL,
      creator_id TEXT NOT NULL DEFAULT '',
      created_ms BIGINT NOT NULL DEFAULT 0,
      expires_ms BIGINT NOT NULL DEFAULT 0,
      used_by TEXT NOT NULL DEFAULT '',
      used_device TEXT NOT NULL DEFAULT '',
      used_ms BIGINT NOT NULL DEFAULT 0,
      revoked BOOLEAN NOT NULL DEFAULT FALSE,
      revoked_ms BIGINT NOT NULL DEFAULT 0
    );
    CREATE INDEX IF NOT EXISTS idx_invite_codes_person ON invite_codes(person_id, revoked);
    CREATE TABLE IF NOT EXISTS device_credentials (
      cred_hash TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      device_id TEXT NOT NULL DEFAULT '',
      created_ms BIGINT NOT NULL DEFAULT 0,
      expires_ms BIGINT NOT NULL DEFAULT 0,
      revoked BOOLEAN NOT NULL DEFAULT FALSE,
      revoked_ms BIGINT NOT NULL DEFAULT 0
    );
    CREATE INDEX IF NOT EXISTS idx_device_credentials_uid ON device_credentials(user_id, revoked);
    CREATE TABLE IF NOT EXISTS blocked_devices (
      device_key TEXT PRIMARY KEY,
      device_du TEXT NOT NULL DEFAULT '',
      model TEXT NOT NULL DEFAULT '',
      serial TEXT NOT NULL DEFAULT '',
      user_id TEXT NOT NULL DEFAULT '',
      reason TEXT NOT NULL DEFAULT '',
      blocked_by TEXT NOT NULL DEFAULT '',
      created_ms BIGINT NOT NULL DEFAULT 0
    );
    CREATE TABLE IF NOT EXISTS word_corrections (
      word TEXT PRIMARY KEY,
      correction TEXT NOT NULL,
      updated_by TEXT NOT NULL DEFAULT '',
      updated_ms BIGINT NOT NULL DEFAULT 0
    );
    CREATE TABLE IF NOT EXISTS trusted_devices (
      user_id TEXT NOT NULL,
      device_key TEXT NOT NULL,
      model TEXT NOT NULL DEFAULT '',
      serial TEXT NOT NULL DEFAULT '',
      created_ms BIGINT NOT NULL DEFAULT 0,
      PRIMARY KEY (user_id, device_key)
    );
    ALTER TABLE user_sessions ADD COLUMN IF NOT EXISTS device_key TEXT NOT NULL DEFAULT '';
    ALTER TABLE user_sessions ADD COLUMN IF NOT EXISTS device_model TEXT NOT NULL DEFAULT '';
    ALTER TABLE user_sessions ADD COLUMN IF NOT EXISTS device_serial TEXT NOT NULL DEFAULT '';
  `);
}

async function issueUserSession({ userId, deviceId = '', deviceLabel = '', entryMethod = '', ip = '', ttlDays = 90, deviceKey = '', deviceModel = '', deviceSerial = '' }) {
  const token = `bgbs_${crypto.randomBytes(24).toString('base64url')}`;
  const tokenHash = hashToken(token);
  const now = Date.now();
  const expiresMs = now + ttlDays * 86400000;
  const row = {
    token_hash: tokenHash,
    user_id: String(userId).slice(0, 64),
    device_id: String(deviceId || '').slice(0, 96),
    device_label: String(deviceLabel || '').slice(0, 120),
    device_key: String(deviceKey || '').slice(0, 128),
    device_model: String(deviceModel || '').slice(0, 120),
    device_serial: String(deviceSerial || '').slice(0, 96),
    entry_method: String(entryMethod || '').slice(0, 64),
    ip: String(ip || '').slice(0, 64),
    created_ms: now,
    last_seen_ms: now,
    expires_ms: expiresMs,
    revoked: false,
    revoked_ms: 0,
    revoked_reason: '',
  };
  if (pool) {
    await ensureAuthTables();
    await pool.query(
      `INSERT INTO user_sessions (token_hash, user_id, device_id, device_label, entry_method, ip, created_ms, last_seen_ms, expires_ms, revoked, device_key, device_model, device_serial)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,FALSE,$10,$11,$12)`,
      [row.token_hash, row.user_id, row.device_id, row.device_label, row.entry_method, row.ip, row.created_ms, row.last_seen_ms, row.expires_ms, row.device_key, row.device_model, row.device_serial]
    );
  } else {
    localUserSessions.set(tokenHash, row);
  }
  userSessionCache.set(tokenHash, { user_id: row.user_id, expires_ms: row.expires_ms, revoked: false, cached_at: now });
  return { token, token_hash: tokenHash, expires_ms: expiresMs, user_id: row.user_id };
}

function deriveDeviceKey({ deviceId = '', deviceLabel = '', deviceModel = '', deviceSerial = '', deviceKey = '' } = {}) {
  const explicit = String(deviceKey || '').trim();
  if (explicit) return explicit.slice(0, 128);
  const serial = String(deviceSerial || '').trim();
  if (serial && serial !== 'unknown') return ('sn:' + serial).slice(0, 128);
  let model = String(deviceModel || deviceLabel || '').trim().toLowerCase().replace(/\s+/g, ' ');
  // برچسب‌های عمومی قدیمی (بدون مدل واقعی) نباید کلید دستگاه شوند
  if (model.includes('اندروید') || model.includes('مرورگر وب') || model === 'android' || model === 'ios') model = '';
  if (model) return ('model:' + model).slice(0, 128);
  const du = String(deviceId || '').trim();
  if (du) return ('du:' + du).slice(0, 128);
  return '';
}

async function findBlockedDevice({ key = '', du = '', serial = '', model = '' } = {}) {
  const k = String(key || '').trim();
  const d = String(du || '').trim();
  const ser = String(serial || '').trim();
  const m = String(model || '').trim();
  if (!k && !d && !ser && !m) return null;
  if (pool) {
    try {
      await ensureAuthTables();
      const r = await pool.query(
        `SELECT * FROM blocked_devices
          WHERE ($1 <> '' AND device_key = $1)
             OR ($2 <> '' AND device_du = $2)
             OR ($3 <> '' AND serial = $3)
             OR ($4 <> '' AND lower(model) = lower($4))
          LIMIT 1`,
        [k, d, ser, m]
      );
      return r.rows.length ? r.rows[0] : null;
    } catch (_) { return null; }
  }
  for (const rec of localBlockedDevices.values()) {
    if ((k && rec.device_key === k) || (d && rec.device_du === d) ||
        (ser && rec.serial && rec.serial === ser) ||
        (m && rec.model && rec.model.toLowerCase() === m.toLowerCase())) return rec;
  }
  return null;
}

async function upsertBlockedDevice({ key, du = '', model = '', serial = '', userId = '', reason = '', blockedBy = '' }) {
  const now = Date.now();
  const row = {
    device_key: String(key || '').slice(0, 128),
    device_du: String(du || '').slice(0, 96),
    model: String(model || '').slice(0, 120),
    serial: String(serial || '').slice(0, 96),
    user_id: String(userId || '').slice(0, 64),
    reason: String(reason || '').slice(0, 120),
    blocked_by: String(blockedBy || '').slice(0, 64),
    created_ms: now,
  };
  if (!row.device_key) return null;
  if (pool) {
    await ensureAuthTables();
    await pool.query(
      `INSERT INTO blocked_devices (device_key, device_du, model, serial, user_id, reason, blocked_by, created_ms)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
       ON CONFLICT (device_key) DO UPDATE SET
         device_du = EXCLUDED.device_du, model = EXCLUDED.model, serial = EXCLUDED.serial,
         user_id = EXCLUDED.user_id, reason = EXCLUDED.reason, blocked_by = EXCLUDED.blocked_by`,
      [row.device_key, row.device_du, row.model, row.serial, row.user_id, row.reason, row.blocked_by, row.created_ms]
    );
  } else {
    localBlockedDevices.set(row.device_key, row);
  }
  return row;
}

async function revokeSessionsForDevice({ key = '', du = '' }) {
  const k = String(key || '').trim();
  const d = String(du || '').trim();
  if (!k && !d) return 0;
  let n = 0;
  if (pool) {
    try {
      await ensureAuthTables();
      const r = await pool.query(
        `UPDATE user_sessions SET revoked = TRUE, revoked_ms = $3, revoked_reason = 'device_blocked'
          WHERE revoked = FALSE AND (($1 <> '' AND device_key = $1) OR ($2 <> '' AND device_id = $2))
          RETURNING token_hash`,
        [k, d, Date.now()]
      );
      n = r.rows.length;
      for (const row of r.rows) userSessionCache.delete(row.token_hash);
      if (d) {
        await pool.query(
          `UPDATE device_credentials SET revoked = TRUE, revoked_ms = $2 WHERE revoked = FALSE AND device_id = $1`,
          [d, Date.now()]
        );
      }
    } catch (_) {}
    return n;
  }
  for (const row of localUserSessions.values()) {
    if (!row.revoked && ((k && row.device_key === k) || (d && row.device_id === d))) {
      row.revoked = true; row.revoked_ms = Date.now(); row.revoked_reason = 'device_blocked';
      userSessionCache.delete(row.token_hash);
      n++;
    }
  }
  if (d) {
    for (const c of localDeviceCredentials.values()) {
      if (!c.revoked && c.device_id === d) { c.revoked = true; c.revoked_ms = Date.now(); }
    }
  }
  return n;
}

async function sessionUidFromReq(req, url) {
  try {
    const tok = extractSessionToken(req, url);
    if (!tok) return '';
    const sv = await validateUserSession(tok, '');
    return sv.ok ? String(sv.user_id || '') : '';
  } catch (_) { return ''; }
}

async function validateUserSession(token, expectedUid = '') {
  const raw = String(token || '').trim();
  if (!raw) {
    if (SESSION_ENFORCE_STRICT) return { ok: false, error: 'session_required' };
    noteLegacyAuth('session');
    return { ok: true, legacy: true };
  }
  const h = hashToken(raw);
  const now = Date.now();
  let rec = userSessionCache.get(h);
  if (!rec || now - rec.cached_at > 15000) {
    if (pool) {
      await ensureAuthTables();
      const r = await pool.query(
        'SELECT user_id, expires_ms, revoked, device_key FROM user_sessions WHERE token_hash = $1 LIMIT 1',
        [h]
      );
      if (!r.rows.length) {
        return { ok: false, error: 'invalid_session' };
      }
      rec = {
        user_id: String(r.rows[0].user_id),
        expires_ms: Number(r.rows[0].expires_ms),
        revoked: Boolean(r.rows[0].revoked),
        device_key: String(r.rows[0].device_key || ''),
        cached_at: now,
      };
    } else {
      const lr = localUserSessions.get(h);
      if (!lr) return { ok: false, error: 'invalid_session' };
      rec = { user_id: lr.user_id, expires_ms: lr.expires_ms, revoked: lr.revoked, device_key: lr.device_key || '', cached_at: now };
    }
    userSessionCache.set(h, rec);
  }
  if (rec.revoked) return { ok: false, error: 'session_revoked' };
  if (rec.device_key) {
    const blkRow = await findBlockedDevice({ key: rec.device_key });
    if (blkRow) {
      userSessionCache.delete(h);
      return { ok: false, error: 'device_blocked' };
    }
  }
  if (rec.expires_ms > 0 && now > rec.expires_ms) return { ok: false, error: 'session_expired' };
  if (personDeceasedServer(rec.user_id)) return { ok: false, error: 'person_deceased' };
  if (expectedUid && rec.user_id !== expectedUid) return { ok: false, error: 'session_uid_mismatch' };
  return { ok: true, user_id: rec.user_id, token_hash: h };
}


const DEVICE_CREDENTIAL_TTL_MS = 365 * 86400000;
async function issueDeviceCredential({ userId, deviceId = '' }) {
  const credential = `bgdc_${crypto.randomBytes(32).toString('base64url')}`;
  const credHash = hashToken(credential);
  const now = Date.now();
  const expiresMs = now + DEVICE_CREDENTIAL_TTL_MS;
  const uid = String(userId).slice(0, 64);
  if (pool) {
    await ensureAuthTables();
    await pool.query(
      `INSERT INTO device_credentials (cred_hash, user_id, device_id, created_ms, expires_ms, revoked)
       VALUES ($1,$2,$3,$4,$5,FALSE)`,
      [credHash, uid, String(deviceId || '').slice(0, 96), now, expiresMs]
    );
  } else {
    localDeviceCredentials.set(credHash, { user_id: uid, device_id: String(deviceId || ''), created_ms: now, expires_ms: expiresMs, revoked: false, revoked_ms: 0 });
  }
  return { credential, cred_hash: credHash, expires_ms: expiresMs };
}

async function revokeDeviceCredential(credHash) {
  if (!credHash) return;
  const lr = localDeviceCredentials.get(credHash);
  if (lr) { lr.revoked = true; lr.revoked_ms = Date.now(); }
  if (pool) {
    try {
      await ensureAuthTables();
      await pool.query('UPDATE device_credentials SET revoked = TRUE, revoked_ms = $2 WHERE cred_hash = $1', [credHash, Date.now()]);
    } catch (_) {}
  }
}

async function validateDeviceCredential(raw, expectedUid = '') {
  const cred = String(raw || '').trim();
  if (!cred) return { ok: false, error: 'missing_credential' };
  const h = hashToken(cred);
  let rec = null;
  if (pool) {
    await ensureAuthTables();
    const r = await pool.query('SELECT user_id, expires_ms, revoked FROM device_credentials WHERE cred_hash = $1 LIMIT 1', [h]);
    if (!r.rows.length) return { ok: false, error: 'invalid_credential' };
    rec = r.rows[0];
  } else {
    rec = localDeviceCredentials.get(h);
    if (!rec) return { ok: false, error: 'invalid_credential' };
  }
  if (rec.revoked) return { ok: false, error: 'credential_revoked' };
  if (rec.expires_ms > 0 && Date.now() > rec.expires_ms) return { ok: false, error: 'credential_expired' };
  if (expectedUid && rec.user_id !== expectedUid) return { ok: false, error: 'credential_uid_mismatch' };
  return { ok: true, user_id: String(rec.user_id), cred_hash: h };
}

// ===== بررسی محرمیت و محدودیت گفتگوی مستقیم روی سرور =====
function getTreeAncestors(pid, maxDepth = 12) {
  const anc = new Set();
  const q = [[pid, 0]];
  while (q.length > 0) {
    const [cur, d] = q.shift();
    if (!cur || d >= maxDepth) continue;
    const rec = treeParsed.get(cur);
    if (!rec) continue;
    for (const par of [rec.f, rec.m]) {
      if (par && !anc.has(par)) {
        anc.add(par);
        q.push([par, d + 1]);
      }
    }
  }
  return anc;
}

function areSiblingsServer(aId, bId) {
  const a = treeParsed.get(aId);
  const b = treeParsed.get(bId);
  if (!a || !b) return false;
  if (a.f && b.f && a.f === b.f) return true;
  if (a.m && b.m && a.m === b.m) return true;
  return false;
}

function isUncleOrAuntOfServer(uId, nId) {
  const n = treeParsed.get(nId);
  if (!n) return false;
  for (const par of [n.f, n.m]) {
    if (par && areSiblingsServer(uId, par)) return true;
  }
  const nAnc = getTreeAncestors(nId, 10);
  for (const a of nAnc) {
    if (areSiblingsServer(uId, a)) return true;
  }
  return false;
}

function isMahramServer(aId, bId) {
  if (!aId || !bId) return false;
  if (aId === bId) return true;
  const a = treeParsed.get(aId);
  const b = treeParsed.get(bId);
  if (!a || !b) return false;
  if (a.s === bId || b.s === aId) return true;
  if (getTreeAncestors(aId).has(bId) || getTreeAncestors(bId).has(aId)) return true;
  if (areSiblingsServer(aId, bId)) return true;
  if (isUncleOrAuntOfServer(aId, bId) || isUncleOrAuntOfServer(bId, aId)) return true;
  return false;
}

function treeGraphDistance(aId, bId, maxHops = 8) {
  if (aId === bId) return 0;
  const dist = new Map([[aId, 0]]);
  const q = [aId];
  while (q.length > 0) {
    const cur = q.shift();
    const d = dist.get(cur);
    if (d >= maxHops) continue;
    const rec = treeParsed.get(cur);
    if (!rec) continue;
    const nbrs = [rec.f, rec.m, rec.s];
    const kids = treeChildrenMap.get(cur);
    if (kids) for (const k of kids) nbrs.push(k);
    for (const n of nbrs) {
      if (!n || dist.has(n)) continue;
      if (n === bId) return d + 1;
      dist.set(n, d + 1);
      q.push(n);
    }
  }
  return 99;
}

function isChatAllowedServer(peerA, peerB) {
  if (!peerA || !peerB) return { ok: true };
  if (ADMIN_IDS.has(peerA) || ADMIN_IDS.has(peerB)) return { ok: true };
  if (securityPolicy.chatWomanRule === 'open') return { ok: true };
  if (treeParsed.size === 0) return { ok: true };
  const a = treeParsed.get(peerA);
  const b = treeParsed.get(peerB);
  if (!a || !b) return { ok: true };
  const aFemale = a.g === 'f';
  const bFemale = b.g === 'f';
  if (!aFemale && !bFemale) return { ok: true };
  if (aFemale && bFemale && securityPolicy.chatFemaleSameSexOpen !== false) return { ok: true };
  if (securityPolicy.chatWomanRule === 'cousins') {
    const d = treeGraphDistance(peerA, peerB, 5);
    return d <= 4 ? { ok: true } : { ok: false, error: 'chat_restricted_degree' };
  }
  return isMahramServer(peerA, peerB)
    ? { ok: true }
    : { ok: false, error: 'chat_restricted_mahram' };
}
// ===== پیکربندی TURN امن (coturn با HMAC موقت ۲ ساعته) =====
const TURN_HOST = String(process.env.TURN_HOST || '').trim();
const TURN_PORT = Number(process.env.TURN_PORT || 3478);
const TURN_SECRET = String(process.env.TURN_SECRET || '').trim();
const MEDIA_DIR = process.env.MEDIA_DIR || path.join(__dirname, 'data', 'media');
const DATA_FILE = process.env.DATA_FILE || path.join(__dirname, 'data', 'messages.jsonl');
const DATABASE_URL = (process.env.DATABASE_URL || '').trim();
const API_KEY = (process.env.CHAT_API_KEY || '').trim();
const DEFAULT_MAX_MEDIA_MB = Number(process.env.MAX_MEDIA_MB || 25);
const TREE_REFRESH_MS = 10 * 60 * 1000;
const TREE_MIN_GAP_MS = 30 * 1000;
const TREE_DELTA_FILE = process.env.TREE_DELTA_FILE || path.join(path.dirname(DATA_FILE), 'tree_deltas.json');
const MAX_TREE_DELTAS = 2000;
const MAX_TREE_DELTA_BYTES = 64 * 1024 * 1024;
const TREE_SECRET = (process.env.TREE_SECRET || '').trim();
const TREE_FILE = process.env.TREE_FILE || path.join(__dirname, 'data', 'tree.json');
const ADMIN_IDS = new Set(
  String(process.env.ADMIN_PERSON_IDS || '').split(',').map((s) => s.trim()).filter(Boolean)
);
const CALL_HTML_PATH = path.join(__dirname, 'call.html');

fs.mkdirSync(MEDIA_DIR, { recursive: true });
fs.mkdirSync(path.dirname(DATA_FILE), { recursive: true });

// ===== تنظیمات قابل مدیریت از پنل مدیر =====
const DEFAULT_SETTINGS = {
  max_media_mb: DEFAULT_MAX_MEDIA_MB,
  max_total_media_mb: 8192, // سقف کل رسانه (مگابایت) — قابل تغییر در پنل مدیر
  allow_video: true,
  allow_voice: true,
  allow_files: true,
  compress_threshold_pct: 70, // بالای این درصد، فشرده‌سازی خودکار بدون اتلاف شروع می‌شود
  alert_threshold_pct: 80, // بالای این درصد، هشدار ارتقای حافظه برای مدیر ثبت می‌شود
  auto_compress: true,
  // مجوز رسانه/تماس به‌تفکیک گروه — normal: کاربر عادی؛ council: 'all' همه اعضای شوراها،
  // 'selected' فقط افراد منتخب شورا (council_ids)، 'none' هیچ‌کدام. مدیر همیشه مجاز است.
  media_policy: {
    img: { normal: true, council: 'all', council_ids: [] },
    vid: { normal: true, council: 'all', council_ids: [] },
    aud: { normal: true, council: 'all', council_ids: [] },
    fil: { normal: true, council: 'all', council_ids: [] },
    call_aud: { normal: true, council: 'all', council_ids: [] },
    call_vid: { normal: true, council: 'all', council_ids: [] },
  },
  council_member_ids: [], // اسنپ‌شات اعضای شوراها (از پنل مدیریت به‌روز می‌شود)
};
let serverSettings = { ...DEFAULT_SETTINGS };

// ===== مجوز گروهی رسانه/تماس — مدیر همیشه مجاز؛ وگرنه اول کاربران عادی، بعد شوراها =====
function policyAllows(cat, uid) {
  if (!uid) return false;
  if (ADMIN_IDS.has(uid)) return true; // مدیر: همیشه و در همه شرایط (ارسال و تماس با هرکس)
  const pol = (serverSettings.media_policy || {})[cat];
  if (!pol) return true; // پیش‌فرض تنظیم ثبت‌نشده: مجاز
  if (pol.normal) return true;
  const councilIds = serverSettings.council_member_ids || [];
  if (!councilIds.includes(uid)) return false;
  if (pol.council === 'all') return true;
  if (pol.council === 'selected') return (pol.council_ids || []).includes(uid);
  return false; // 'none'
}

// ===== توابع فشرده‌سازی بدون اتلاف (Lossless Gzip) =====
function compressBodyEnc(bodyEnc) {
  if (!bodyEnc || !bodyEnc.startsWith('BGB1:')) return bodyEnc;
  try {
    const raw = Buffer.from(bodyEnc, 'utf8');
    const gz = zlib.gzipSync(raw, { level: 9 });
    const cand = 'BGB1Z:' + gz.toString('base64');
    return cand.length < bodyEnc.length ? cand : bodyEnc;
  } catch (_) {
    return bodyEnc;
  }
}

function decompressBodyEnc(bodyEnc) {
  if (!bodyEnc || !bodyEnc.startsWith('BGB1Z:')) return bodyEnc;
  try {
    const gz = Buffer.from(bodyEnc.slice(6), 'base64');
    return zlib.gunzipSync(gz).toString('utf8');
  } catch (_) {
    return bodyEnc;
  }
}

// ===== زمان مرجع سرور (تهران +03:30) =====
function tehranTimeInfo() {
  const utcMs = Date.now();
  const offsetMin = 210; // Asia/Tehran UTC+3:30
  const tehranMs = utcMs + offsetMin * 60 * 1000;
  const d = new Date(tehranMs);
  const pad = (n) => String(n).padStart(2, '0');
  const tehranIso =
    `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}` +
    `T${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}:${pad(d.getUTCSeconds())}+03:30`;
  return { utc_ms: utcMs, tz: 'Asia/Tehran', offset_min: offsetMin, tehran_iso: tehranIso };
}

// ===== کنترل حریم خصوصی چت‌های شخصی =====
function parseDmPeers(channelId) {
  if (!channelId || !channelId.startsWith('dm_')) return null;
  const parts = channelId.split('_');
  if (parts.length !== 3 || !parts[1] || !parts[2]) return null;
  return [parts[1], parts[2]];
}

function canAccessChannel(uid, channelId) {
  const peers = parseDmPeers(channelId);
  if (!peers) return true; // کانال‌های عمومی/گروهی/شورا با کلید E2EE محافظت می‌شوند
  if (!uid) return false; // مسدودسازی کامل دسترسی ناشناس به پیام‌های خصوصی DM
  if (ADMIN_IDS.has(uid)) return true;
  return peers[0] === uid || peers[1] === uid;
}

// ===== لایهٔ ذخیره‌سازی (PostgreSQL یا JSONL محلی) =====
let pool = null;
let localSeq = 0;
let localDelSeq = 0;
const localMessages = new Map();
const localDelEvents = [];
const localPresence = new Map();
const localAlerts = [];

async function initStore() {
  if (DATABASE_URL) {
    const { Pool } = require('pg');
    pool = new Pool({ connectionString: DATABASE_URL, max: 20 });
    // بدون این هندلر، خطای اتصال idle (مثلاً قطع هنگام ری‌استارت Postgres
    // یا shutdown) رویداد 'error' حل‌نشده پرتاب می‌کرد و پروسس Node کرش می‌کرد.
    pool.on('error', (err) => {
      console.error('[pg-pool] idle client error:', err && err.message ? err.message : err);
    });
    const schema = fs.readFileSync(path.join(__dirname, 'schema.sql'), 'utf8');
    await pool.query(schema);
    // بازسازی ایندکس سریع dm_index برای پیام‌های قدیمی موجود
    await backfillDmIndex();
    await backfillMediaFiles();
    await loadSettings();
    await loadTreeCache();
    await loadAdminState();
    console.log('[store] PostgreSQL connected & schema v2 verified.');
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

async function backfillDmIndex() {
  if (!pool) return;
  try {
    const res = await pool.query(`
      SELECT channel_id, MAX(created_ms) AS last_ms
      FROM messages
      WHERE channel_id LIKE 'dm\\_%'
      GROUP BY channel_id
    `);
    for (const r of res.rows) {
      const peers = parseDmPeers(r.channel_id);
      if (!peers) continue;
      const t = Number(r.last_ms) || Date.now();
      await upsertDmIndex(r.channel_id, peers[0], peers[1], t);
    }
  } catch (e) {
    console.error('[dm_index] backfill failed:', e && e.message);
  }
}

async function backfillMediaFiles() {
  if (!pool) return;
  try {
    for (const fname of fs.readdirSync(MEDIA_DIR)) {
      const full = path.join(MEDIA_DIR, fname);
      const st = fs.statSync(full);
      if (!st.isFile()) continue;
      await pool.query(
        `INSERT INTO media_files (name, channel_id, uploader_id, size_bytes, mime, created_ms)
         VALUES ($1, '', '', $2, $3, $4)
         ON CONFLICT (name) DO NOTHING`,
        [fname, st.size, mimeFromName(fname), Math.round(st.mtimeMs) || Date.now()]
      ).catch(() => {});
    }
  } catch (e) {
    console.error('[media_files] backfill failed:', e && e.message);
  }
}

async function upsertDmIndex(channelId, p1, p2, ms) {
  if (!pool) return;
  await pool.query(
    `INSERT INTO dm_index (channel_id, user_id, peer_id, last_ms)
     VALUES ($1, $2, $3, $4), ($1, $3, $2, $4)
     ON CONFLICT (channel_id, user_id) DO UPDATE
       SET last_ms = GREATEST(dm_index.last_ms, EXCLUDED.last_ms)`,
    [channelId, p1, p2, ms]
  ).catch(() => {});
}

async function loadSettings() {
  if (!pool) return;
  try {
    const res = await pool.query(`SELECT value_json FROM server_settings WHERE key = 'main'`);
    if (res.rows[0]) {
      serverSettings = { ...DEFAULT_SETTINGS, ...JSON.parse(res.rows[0].value_json || '{}') };
    }
  } catch (e) {
    console.error('[settings] load failed:', e && e.message);
  }
}

async function saveSettings(patch) {
  const clean = { ...serverSettings };
  if (patch.max_media_mb !== undefined) clean.max_media_mb = Math.min(200, Math.max(1, Number(patch.max_media_mb) || DEFAULT_MAX_MEDIA_MB));
  if (patch.max_total_media_mb !== undefined) clean.max_total_media_mb = Math.min(500000, Math.max(100, Number(patch.max_total_media_mb) || 8192));
  if (patch.allow_video !== undefined) clean.allow_video = !!patch.allow_video;
  if (patch.allow_voice !== undefined) clean.allow_voice = !!patch.allow_voice;
  if (patch.allow_files !== undefined) clean.allow_files = !!patch.allow_files;
  if (patch.auto_compress !== undefined) clean.auto_compress = !!patch.auto_compress;
  if (patch.compress_threshold_pct !== undefined) clean.compress_threshold_pct = Math.min(95, Math.max(30, Number(patch.compress_threshold_pct) || 70));
  if (patch.alert_threshold_pct !== undefined) clean.alert_threshold_pct = Math.min(98, Math.max(40, Number(patch.alert_threshold_pct) || 80));
  if (patch.media_policy !== undefined) {
    const cats = ['img', 'vid', 'aud', 'fil', 'call_aud', 'call_vid'];
    const cleanPol = { ...(clean.media_policy || {}) };
    if (patch.media_policy && typeof patch.media_policy === 'object') {
      for (const c of cats) {
        const p = patch.media_policy[c];
        if (p && typeof p === 'object') {
          cleanPol[c] = {
            normal: p.normal !== false,
            council: ['all', 'selected', 'none'].includes(p.council) ? p.council : 'all',
            council_ids: Array.isArray(p.council_ids)
              ? p.council_ids.map((s) => String(s).slice(0, 64)).filter(Boolean).slice(0, 500)
              : [],
          };
        }
      }
    }
    clean.media_policy = cleanPol;
  }
  if (patch.council_member_ids !== undefined) {
    clean.council_member_ids = Array.isArray(patch.council_member_ids)
      ? patch.council_member_ids.map((s) => String(s).slice(0, 64)).filter(Boolean).slice(0, 2000)
      : [];
  }
  serverSettings = clean;
  if (pool) {
    await pool.query(
      `INSERT INTO server_settings (key, value_json, updated_ms)
       VALUES ('main', $1, $2)
       ON CONFLICT (key) DO UPDATE SET value_json = EXCLUDED.value_json, updated_ms = EXCLUDED.updated_ms`,
      [JSON.stringify(clean), Date.now()]
    );
  }
  return clean;
}

// ===== درخت خانوادگی از Family Echo (کش سمت سرور) =====
let treeCfg = {
  f: (process.env.FE_F || '').trim(),
  p: (process.env.FE_P || '').trim(),
  c: (process.env.FE_C || '').trim(),
};
let treeCache = { v: 0, t: '', fetchedAt: 0, lastError: '' };
let treeFetching = false;
let treeParsed = new Map();
let treeChildrenMap = new Map();

// ===== ورود با تلگرام: پل «بازگشت خودکار به مبدأ» =====
// ربات پس از دریافت شمارهٔ کاربر، آن را با کلید نشست (cb) اینجا ثبت می‌کند؛
// اپِ در حالت انتظار با نظرسنجی متوجه می‌شود و ورود را خودکار کامل می‌کند
// (بدون نیاز به دکمهٔ «تأیید و ادامه» در ربات). مقدار واقعی راز هنگام
// استقرار روی سرور جایگزین می‌شود و در ریپو placeholder می‌ماند.
const TG_LINK_SECRET = '__TG_LINK_SECRET__';
const tgLinkByCb = new Map(); // cb -> { phone, ts }
function purgeTgLinks() {
  const now = Date.now();
  for (const [k, v] of tgLinkByCb) {
    if (now - v.ts > 10 * 60 * 1000) tgLinkByCb.delete(k);
  }
}

// ===== قاعدهٔ فوت‌شده: هیچ‌کس با پروفایل شخص فوت‌شده وارد نمی‌شود =====
// رکورد شجره روی سرور: توکن z1 در دادهٔ خام یعنی فوت‌شده (همان قرارداد data.dart در کلاینت).
function personDeceasedServer(pid) {
  const rec = treeParsed.get(String(pid || ''));
  return !!rec && rec.z === '1';
}
function personKnownServer(pid) {
  return !!pid && treeParsed.has(String(pid));
}
// دلیل مسدودیت صدور/مصرف دعوت و صدور نشست؛ '' یعنی مجاز.
// وقتی درخت لود شده باشد، شخص ناشناس در شجره هم مسدود است (Fail-Closed).
function loginBlockedReasonServer(pid) {
  if (personDeceasedServer(pid)) return 'person_deceased';
  if (treeParsed.size > 0 && !personKnownServer(pid)) return 'person_not_found';
  return '';
}

// ===== عضویت در طایفهٔ میر محمد خان (آینهٔ rdMapPure در data.dart) =====
// ورود فقط برای فرزندان پدری طایفه مجاز است: از ریشه (START = میر محمد خان)
// با یال‌های پدر→فرزند تا عمق ۴۵ پیموده می‌شود؛ کسی در مجموعه است که
// زنجیرهٔ پدری‌اش به ریشه برسد. CLAN_ROOT_ID در env قابل تغییر است.
// آینهٔ fixSwappedParentsPure اپ هم اعمال می‌شود: در دادهٔ خام چند رکورد
// پدر/مادر وارونه ثبت شده‌اند (پدر «زن»، مادر «مرد») و اپ پیش از
// rdMapPure آن‌ها را جابه‌جا می‌کند؛ بدون این اصلاح، گیت ورود تلگرام با
// گیت ورود اپ ناهماهنگ می‌شود (مثلاً شاخهٔ ظاهر بگ احمدی).
const CLAN_ROOT_ID = String(process.env.CLAN_ROOT_ID || 'START').trim() || 'START';
const CLAN_MAX_DEPTH = 45;
let clanMemberSet = null;
function rebuildClanMembers() {
  const set = new Set();
  if (treeParsed.size > 0 && CLAN_ROOT_ID && treeParsed.has(CLAN_ROOT_ID)) {
    const childrenOf = new Map();
    for (const [pid, rec] of treeParsed.entries()) {
      let f = rec.f;
      const m = rec.m;
      if (f && m) {
        const fr = treeParsed.get(f);
        const mr = treeParsed.get(m);
        if (fr && mr && fr.g === 'f' && mr.g === 'm') f = m;
      }
      if (!f) continue;
      let arr = childrenOf.get(f);
      if (!arr) { arr = []; childrenOf.set(f, arr); }
      arr.push(pid);
    }
    const q = [[CLAN_ROOT_ID, 0]];
    set.add(CLAN_ROOT_ID);
    let head = 0;
    while (head < q.length) {
      const [id, d] = q[head++];
      if (d >= CLAN_MAX_DEPTH) continue;
      for (const ch of childrenOf.get(id) || []) {
        if (!set.has(ch)) { set.add(ch); q.push([ch, d + 1]); }
      }
    }
  }
  clanMemberSet = set;
}
function isMirMohammadClanServer(pid) {
  if (!pid) return false;
  if (!clanMemberSet) rebuildClanMembers();
  return clanMemberSet.has(String(pid));
}

// ===== نرمال‌سازی شماره موبایل برای مقایسه (هر دو سمت) =====
// خروجی: فرم بین‌المللی بدون + — ایران 98… و عراق 964…
// شکل‌های +98/0098/98/09/9… و +964/00964/964/07/7… همه فهمیده می‌شوند؛
// ارقام فارسی و عربی هم به لاتین تبدیل می‌شوند.
function normalizePhoneDigitsServer(raw) {
  let d = String(raw || '')
    .replace(/[۰-۹]/g, (c) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(c)))
    .replace(/[٠-٩]/g, (c) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(c)))
    .replace(/[^\d]/g, '')
    .slice(0, 32);
  if (d.startsWith('00964')) return '964' + d.slice(5);
  if (d.startsWith('0098')) return '98' + d.slice(4);
  if (d.startsWith('964') && d.length === 13) return d;
  if (d.startsWith('98') && d.length === 12) return d;
  if (d.length === 11 && d[0] === '0') {
    if (d[1] === '9') return '98' + d.slice(1);
    if (d[1] === '7') return '964' + d.slice(1);
  }
  if (d.length === 10 && d[0] === '9') return '98' + d;
  if (d.length === 10 && d[0] === '7') return '964' + d;
  return d;
}
function rebuildTreeChildrenMap(map) {
  const cm = new Map();
  for (const [pid, rec] of map.entries()) {
    for (const pk of [rec.f, rec.m]) {
      if (!pk) continue;
      let arr = cm.get(pk);
      if (!arr) { arr = []; cm.set(pk, arr); }
      arr.push(pid);
    }
  }
  treeChildrenMap = cm;
  // مجموعهٔ اعضای طایفه هم‌زمان با هر بازسازی درخت تازه می‌شود.
  try { rebuildClanMembers(); } catch (_) { clanMemberSet = new Set(); }
}
let treeDeltas = []; // [{ fromV, toV, ts, upserts: {pid: rec}, deletes: [pid] }]

function parseTreeRecords(text) {
  const map = new Map();
  if (!text || typeof text !== 'string') return map;
  const lines = text.split('\n');
  for (let li = 0; li < lines.length; li++) {
    const line = lines[li];
    if (!line || line.charCodeAt(0) !== 0x69) continue; // 'i'
    const parts = line.split('\t');
    const pid = parts[0].slice(1);
    if (!pid) continue;
    let rec = map.get(pid);
    if (!rec) { rec = {}; map.set(pid, rec); }
    for (let i = 1; i < parts.length; i++) {
      const tok = parts[i];
      if (!tok) continue;
      if (tok === 'gm' || tok === 'gf' || tok === 'go') rec.g = tok.slice(1);
      else if (tok === 'z0' || tok === 'z1') rec.z = tok.slice(1);
      else if (tok === 'x') rec.x = '';
      else if (tok[0] === '^' || tok[0] === 'G' || tok[0] === 'O') continue;
      else rec[tok[0]] = tok.slice(1);
    }
  }
  for (const [pid, rec] of map.entries()) {
    if (Object.prototype.hasOwnProperty.call(rec, 'x')) map.delete(pid);
  }
  return map;
}

const TREE_FIELDS = ['p', 'l', 'q', 'N', 'g', 'z', 'f', 'm', 's', 'b', 'v', 'o', 'u', 'a', 'j'];

function compactTreeRec(rec) {
  const out = {};
  for (let i = 0; i < TREE_FIELDS.length; i++) {
    const k = TREE_FIELDS[i];
    const v = rec[k];
    if (v !== undefined && v !== null && v !== '') out[k] = String(v);
  }
  return out;
}

function treeRecEqual(a, b) {
  for (let i = 0; i < TREE_FIELDS.length; i++) {
    const k = TREE_FIELDS[i];
    if ((a[k] || '') !== (b[k] || '')) return false;
  }
  return true;
}

function computeTreeDelta(prevMap, nextMap) {
  const upserts = {};
  const deletes = [];
  for (const [pid, nrec] of nextMap.entries()) {
    const prec = prevMap.get(pid);
    if (!prec || !treeRecEqual(prec, nrec)) {
      upserts[pid] = compactTreeRec(nrec);
    }
  }
  for (const pid of prevMap.keys()) {
    if (!nextMap.has(pid)) deletes.push(pid);
  }
  return { upserts, deletes };
}

function loadTreeDeltas() {
  try {
    if (fs.existsSync(TREE_DELTA_FILE)) {
      const arr = JSON.parse(fs.readFileSync(TREE_DELTA_FILE, 'utf8'));
      if (Array.isArray(arr)) treeDeltas = arr.slice(-MAX_TREE_DELTAS);
    }
  } catch (_) {
    treeDeltas = [];
  }
}

function saveTreeDeltas() {
  try {
    fs.mkdirSync(path.dirname(TREE_DELTA_FILE), { recursive: true });
    while (treeDeltas.length > MAX_TREE_DELTAS) treeDeltas.shift();
    let raw = JSON.stringify(treeDeltas);
    while (raw.length > MAX_TREE_DELTA_BYTES && treeDeltas.length > 1) {
      treeDeltas.shift();
      raw = JSON.stringify(treeDeltas);
    }
    fs.writeFileSync(TREE_DELTA_FILE, raw);
  } catch (e) {
    console.error('[tree-delta] save failed:', e && e.message);
  }
}

function getTreeBytes() {
  if (treeCache._bytes && treeCache._bytesV === treeCache.v) return treeCache._bytes;
  const buf = Buffer.from(treeCache.t || '', 'utf8');
  treeCache._bytes = buf;
  treeCache._bytesV = treeCache.v;
  return buf;
}

function buildDeltaSince(clientV) {
  const curV = Number(treeCache.v) || 0;
  if (!treeCache.t || !curV) return { ok: false, error: 'server_cache_empty' };
  if (clientV > 0 && clientV === curV) {
    return { ok: true, mode: 'unchanged', v: curV, fetched_at: treeCache.fetchedAt || 0 };
  }
  if (!(clientV > 0) || treeDeltas.length === 0) {
    return { ok: true, mode: 'full_needed', v: curV, fetched_at: treeCache.fetchedAt || 0 };
  }
  // Find contiguous delta chain from clientV -> curV
  const startIdx = treeDeltas.findIndex((d) => Number(d.fromV) === clientV);
  if (startIdx < 0) {
    return { ok: true, mode: 'full_needed', v: curV, fetched_at: treeCache.fetchedAt || 0 };
  }
  const upserts = {};
  const delSet = new Set();
  let expectedFrom = clientV;
  for (let i = startIdx; i < treeDeltas.length; i++) {
    const d = treeDeltas[i];
    if (Number(d.fromV) !== expectedFrom) {
      return { ok: true, mode: 'full_needed', v: curV, fetched_at: treeCache.fetchedAt || 0 };
    }
    if (d.upserts && typeof d.upserts === 'object') {
      for (const [pid, rec] of Object.entries(d.upserts)) {
        delSet.delete(pid);
        upserts[pid] = rec;
      }
    }
    if (Array.isArray(d.deletes)) {
      for (const pid of d.deletes) {
        delete upserts[pid];
        delSet.add(pid);
      }
    }
    expectedFrom = Number(d.toV);
    if (expectedFrom === curV) break;
  }
  if (expectedFrom !== curV) {
    return { ok: true, mode: 'full_needed', v: curV, fetched_at: treeCache.fetchedAt || 0 };
  }
  const deletes = Array.from(delSet);
  const changes = Object.keys(upserts).length + deletes.length;
  if (changes === 0) {
    return { ok: true, mode: 'unchanged', v: curV, fetched_at: treeCache.fetchedAt || 0 };
  }
  return {
    ok: true,
    mode: 'delta',
    fromV: clientV,
    v: curV,
    changes,
    upserts,
    deletes,
    fetched_at: treeCache.fetchedAt || 0,
  };
}

function broadcastGlobal(payload) {
  if (typeof wss === 'undefined' || !wss || !wss.clients) return;
  const raw = JSON.stringify(payload);
  for (const client of wss.clients) {
    if (client.readyState === WebSocket.OPEN) {
      try { client.send(raw); } catch (_) {}
    }
  }
}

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
    loadTreeDeltas();
    if (treeCache.t) { treeParsed = parseTreeRecords(treeCache.t); rebuildTreeChildrenMap(treeParsed); }
    console.log(`[tree] cache loaded (v=${treeCache.v} len=${treeCache.t.length} persons=${treeParsed.size} deltas=${treeDeltas.length} cfg=${treeCfg.f ? 'yes' : 'no'})`);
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

let appMetaCache = { body: '', fetchedAt: 0 };
let appMetaFetching = false;
const APPMETA_URL = String(process.env.APPMETA_URL || 'https://raw.githubusercontent.com/zaher-stack/bagzadeh-apk/master/data/version.json').trim();
const APPMETA_DISK = path.join(MEDIA_DIR, '.appmeta_version.json');

async function refreshAppMeta() {
  if (appMetaFetching) return;
  appMetaFetching = true;
  try {
    const resp = await fetch(APPMETA_URL, { signal: AbortSignal.timeout(10000) });
    if (resp.ok) {
      const txt = await resp.text();
      const parsed = JSON.parse(txt);
      if (parsed && typeof parsed === 'object' && 'apkVersion' in parsed) {
        appMetaCache = { body: txt, fetchedAt: Date.now() };
        try { fs.writeFileSync(APPMETA_DISK, txt, 'utf8'); } catch (_) {}
      }
    }
  } catch (_) {
    // حفظ آخرین کش معتبر روی حافظه/دیسک
  } finally {
    appMetaFetching = false;
  }
}

async function getAppMetaVersionJson() {
  if (!appMetaCache.body) {
    try {
      if (fs.existsSync(APPMETA_DISK)) {
        const txt = fs.readFileSync(APPMETA_DISK, 'utf8');
        const parsed = JSON.parse(txt);
        if (parsed && typeof parsed === 'object' && 'apkVersion' in parsed) {
          appMetaCache = { body: txt, fetchedAt: 0 };
        }
      }
    } catch (_) {}
  }
  const age = Date.now() - (appMetaCache.fetchedAt || 0);
  if (!appMetaCache.body) {
    await refreshAppMeta();
  } else if (age > 15 * 60 * 1000) {
    refreshAppMeta().catch(() => {});
  }
  return appMetaCache.body || '';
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
    const oldV = Number(treeCache.v) || 0;
    const changed = nv !== oldV || j.t !== treeCache.t;
    let deltaChanges = 0;
    if (changed) {
      const nextParsed = parseTreeRecords(j.t);
      if (oldV > 0 && treeParsed.size > 0 && nv !== oldV && nextParsed.size >= 1000) {
        const diff = computeTreeDelta(treeParsed, nextParsed);
        deltaChanges = Object.keys(diff.upserts).length + diff.deletes.length;
        treeDeltas.push({ fromV: oldV, toV: nv, ts: Date.now(), upserts: diff.upserts, deletes: diff.deletes });
        saveTreeDeltas();
      }
      if (nextParsed.size > 0) { treeParsed = nextParsed; rebuildTreeChildrenMap(nextParsed); }
    }
    treeCache = { v: nv, t: j.t, fetchedAt: Date.now(), lastError: '' };
    if (changed) {
      await saveTreeCache();
      broadcastGlobal({ op: 'tree_updated', v: nv, changes: deltaChanges, ts: Date.now() });
    }
    console.log(`[tree] refreshed (${reason}) v=${nv} len=${j.t.length} changed=${changed} deltaChanges=${deltaChanges}`);
  } catch (e) {
    treeCache.lastError = String((e && e.message) || e);
    console.error('[tree] refresh failed:', treeCache.lastError);
  } finally {
    treeFetching = false;
  }
}

// ===== پیام‌ها (ماندگار + بدون تکرار + فشرده‌سازی بدون اتلاف) =====
async function saveMessage({ channel_id, msg_id, body_enc, media_url = null, created_ms }) {
  const peers = parseDmPeers(channel_id);
  const ts = Number(created_ms || Date.now());
  if (pool) {
    const res = await pool.query(
      `INSERT INTO messages (msg_id, channel_id, body_enc, media_url, compressed, created_ms)
       VALUES ($1, $2, $3, $4, FALSE, $5)
       ON CONFLICT (channel_id, msg_id) DO UPDATE
         SET body_enc = EXCLUDED.body_enc,
             compressed = FALSE,
             media_url = COALESCE(EXCLUDED.media_url, messages.media_url),
             created_ms = GREATEST(messages.created_ms, EXCLUDED.created_ms)
       RETURNING seq, msg_id, channel_id, body_enc, media_url, created_ms`,
      [msg_id, channel_id, body_enc, media_url, ts]
    );
    if (peers) await upsertDmIndex(channel_id, peers[0], peers[1], ts);
    return res.rows[0];
  }
  const row = { seq: ++localSeq, msg_id, channel_id, body_enc, media_url, created_ms: ts, compressed: false };
  const arr = localMessages.get(channel_id) || [];
  const idx = arr.findIndex((x) => x.msg_id === msg_id);
  if (idx >= 0) arr[idx] = { ...arr[idx], ...row };
  else arr.push(row);
  localMessages.set(channel_id, arr);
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
    return res.rows.map((r) => ({ ...r, seq: Number(r.seq), t: Number(r.t), body: decompressBodyEnc(r.body) }));
  }
  const arr = localMessages.get(channel_id) || [];
  return arr
    .filter((r) => r.created_ms >= (Number(sinceMs) || 0) && r.seq > (Number(sinceSeq) || 0))
    .sort((a, b) => b.seq - a.seq)
    .slice(0, cap)
    .map((r) => ({ seq: r.seq, msg_id: r.msg_id, body: decompressBodyEnc(r.body_enc), aurl: r.media_url, t: r.created_ms }));
}

async function getDelEvents(channel_id, sinceSeq = 0) {
  if (pool) {
    const res = await pool.query(
      `SELECT seq, msg_id, deleted_ms FROM del_events WHERE channel_id = $1 AND seq > $2 ORDER BY seq ASC LIMIT 500`,
      [channel_id, Number(sinceSeq) || 0]
    );
    return res.rows.map((r) => ({ seq: Number(r.seq), id: r.msg_id, t: Number(r.deleted_ms) }));
  }
  return localDelEvents.filter((d) => d.ch === channel_id && d.seq > (Number(sinceSeq) || 0));
}

const localReadCursors = new Map();

async function saveReadCursor(channel_id, user_id, last_ms, last_seq = 0) {
  const ch = String(channel_id || '').trim();
  const uid = String(user_id || '').trim();
  const ms = Number(last_ms) || 0;
  const seq = Number(last_seq) || 0;
  if (!ch || !uid || ms <= 0) return ms;
  if (!pool) {
    const k = `${uid}\0${ch}`;
    const prev = localReadCursors.get(k);
    const nextMs = Math.max(prev ? prev.last_ms : 0, ms);
    const nextSeq = Math.max(prev ? prev.last_seq : 0, seq);
    localReadCursors.set(k, { last_ms: nextMs, last_seq: nextSeq });
    return nextMs;
  }
  await pool.query(
    `INSERT INTO read_cursors (channel_id, user_id, last_ms, last_seq)
     VALUES ($1, $2, $3, $4)
     ON CONFLICT (channel_id, user_id) DO UPDATE
       SET last_ms = GREATEST(read_cursors.last_ms, EXCLUDED.last_ms),
           last_seq = GREATEST(read_cursors.last_seq, EXCLUDED.last_seq)`,
    [ch, uid, ms, seq]
  ).catch(() => {});
  return ms;
}

async function getReadCursors(user_id) {
  const uid = String(user_id || '').trim();
  const out = {};
  if (!uid) return out;
  if (!pool) {
    const prefix = `${uid}\0`;
    for (const [k, v] of localReadCursors) {
      if (k.startsWith(prefix)) {
        out[k.slice(prefix.length)] = { t: Number(v.last_ms) || 0, seq: Number(v.last_seq) || 0 };
      }
    }
    return out;
  }
  try {
    const res = await pool.query(
      'SELECT channel_id, last_ms, last_seq FROM read_cursors WHERE user_id = $1',
      [uid]
    );
    for (const r of res.rows) {
      out[String(r.channel_id)] = { t: Number(r.last_ms) || 0, seq: Number(r.last_seq) || 0 };
    }
  } catch (_) {}
  return out;
}

// حذف کامل و واقعی پیام از messages + ثبت tombstone سبک (بدون محتوا) در del_events
async function deleteMessage(channel_id, msg_id) {
  const now = Date.now();
  if (pool) {
    const res = await pool.query(
      `DELETE FROM messages WHERE channel_id = $1 AND msg_id = $2 RETURNING media_url`,
      [channel_id, msg_id]
    );
    await pool.query(
      `INSERT INTO del_events (channel_id, msg_id, deleted_ms) VALUES ($1, $2, $3)`,
      [channel_id, msg_id, now]
    ).catch(() => {});
    // حذف فایل رسانه روی دیسک اگر media_url ثبت شده باشد
    for (const row of res.rows) {
      if (row.media_url) {
        try {
          const name = path.basename(new URL(row.media_url, PUBLIC_BASE_URL).pathname);
          const safe = decodeURIComponent(name);
          fs.unlink(path.join(MEDIA_DIR, safe), () => {});
          await pool.query(`DELETE FROM media_files WHERE name = $1`, [safe]).catch(() => {});
        } catch (_) {}
      }
    }
    return res.rowCount > 0;
  }
  const arr = localMessages.get(channel_id) || [];
  const idx = arr.findIndex((x) => x.msg_id === msg_id);
  if (idx >= 0) arr.splice(idx, 1);
  localDelEvents.push({ seq: ++localDelSeq, ch: channel_id, id: msg_id, t: now });
  return idx >= 0;
}

// ===== حضور زنده و آمار بازدید در PostgreSQL =====
async function upsertPresence({ uid, online = false, seen = 0, first = 0, opens = 0, incOpen = false, device = '', inv = '', em = '', days = null }) {
  if (!uid) return;
  const now = Date.now();
  const seenMs = Number(seen) > 0 ? Number(seen) : now;
  const daysJson = Array.isArray(days) ? JSON.stringify(days.slice(-120)) : null;
  const opensVal = Math.max(Number(opens) || 0, incOpen ? 1 : 0);
  if (pool) {
    await pool.query(
      `INSERT INTO presence (user_id, last_seen, first_seen, online, total_opens, device, inviter_id, entry_method, active_days)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, COALESCE($9, '[]'))
       ON CONFLICT (user_id) DO UPDATE SET
         last_seen = GREATEST(presence.last_seen, EXCLUDED.last_seen),
         first_seen = CASE WHEN presence.first_seen = 0 THEN EXCLUDED.first_seen ELSE LEAST(presence.first_seen, NULLIF(EXCLUDED.first_seen, 0)) END,
         online = EXCLUDED.online,
         total_opens = CASE
           WHEN $10::boolean THEN GREATEST(presence.total_opens + 1, EXCLUDED.total_opens)
           ELSE GREATEST(presence.total_opens, EXCLUDED.total_opens)
         END,
         device = CASE WHEN EXCLUDED.device <> '' THEN EXCLUDED.device ELSE presence.device END,
         inviter_id = CASE WHEN EXCLUDED.inviter_id <> '' THEN EXCLUDED.inviter_id ELSE presence.inviter_id END,
         entry_method = CASE WHEN EXCLUDED.entry_method <> '' THEN EXCLUDED.entry_method ELSE presence.entry_method END,
         active_days = CASE WHEN $9 IS NOT NULL THEN $9 ELSE presence.active_days END`,
      [uid, seenMs, Number(first) || seenMs, !!online, opensVal, String(device || ''), String(inv || ''), String(em || ''), daysJson, !!incOpen]
    ).catch((e) => console.error('[presence]', e && e.message));
    return;
  }
  const cur = localPresence.get(uid) || { uid, last_seen: 0, first_seen: seenMs, online: false, total_opens: 0, device: '', inv: '', em: '', days: [] };
  cur.last_seen = Math.max(cur.last_seen, seenMs);
  cur.online = !!online;
  cur.total_opens = incOpen
    ? Math.max(cur.total_opens + 1, opensVal)
    : Math.max(cur.total_opens, opensVal);
  if (device) cur.device = String(device);
  if (inv) cur.inv = String(inv);
  if (em) cur.em = String(em);
  if (Array.isArray(days)) cur.days = days.slice(-120);
  localPresence.set(uid, cur);
}

async function listPresence() {
  const now = Date.now();
  if (pool) {
    const res = await pool.query(`SELECT * FROM presence ORDER BY last_seen DESC LIMIT 10000`);
    const byUid = new Map();
    for (const r of res.rows) {
      const uid = String(r.user_id || '').trim();
      if (!uid) continue;
      const last = Number(r.last_seen) || 0;
      const isFg = hasForegroundSocket(uid);
      const anySock = hasAnySocket(uid);
      const isOn = isFg || (r.online && !anySock && now - last < 75 * 1000);
      let days = [];
      try { days = JSON.parse(r.active_days || '[]'); } catch (_) {}
      byUid.set(uid, {
        uid,
        on: isOn ? 1 : 0,
        seen: last,
        first: Number(r.first_seen) || 0,
        opens: Number(r.total_opens) || 0,
        dev: r.device || '',
        inv: r.inviter_id || '',
        em: r.entry_method || '',
        days,
      });
    }
    // ادغام کاربرانی که سشن ثبت‌شده دارند اما در جدول presence ردیف ندارند
    // تا آمار «نصب‌کرده‌ها» در پنل مدیریت و گروه‌ها/کانال‌ها ۱۰۰٪ دقیق باشد.
    try {
      const sres = await pool.query(
        `SELECT user_id, MIN(created_ms) AS first_ms, MAX(last_seen_ms) AS last_ms, COUNT(*) AS cnt, MAX(device_label) AS dev, MAX(entry_method) AS em
         FROM user_sessions WHERE user_id <> '' GROUP BY user_id`
      );
      for (const s of sres.rows) {
        const uid = String(s.user_id || '').trim();
        if (!uid) continue;
        const firstMs = Number(s.first_ms) || 0;
        const lastMs = Number(s.last_ms) || firstMs;
        const existing = byUid.get(uid);
        if (!existing) {
          byUid.set(uid, {
            uid,
            on: hasForegroundSocket(uid) ? 1 : 0,
            seen: lastMs,
            first: firstMs,
            opens: Math.max(1, Number(s.cnt) || 1),
            dev: s.dev || '',
            inv: '',
            em: s.em || '',
            days: [],
          });
        } else {
          if (lastMs > existing.seen) existing.seen = lastMs;
          if (firstMs > 0 && (existing.first === 0 || firstMs < existing.first)) existing.first = firstMs;
          if (!existing.dev && s.dev) existing.dev = s.dev;
          if (!existing.em && s.em) existing.em = s.em;
        }
      }
    } catch (_) {}
    return Array.from(byUid.values()).sort((a, b) => b.seen - a.seen);
  }
  return Array.from(localPresence.values()).map((r) => {
    const isFg = hasForegroundSocket(r.uid);
    const anySock = hasAnySocket(r.uid);
    return {
      uid: r.uid,
      on: isFg || (r.online && !anySock && now - r.last_seen < 75 * 1000) ? 1 : 0,
      seen: r.last_seen,
      first: r.first_seen,
      opens: r.total_opens,
      dev: r.device,
      inv: r.inv,
      em: r.em,
      days: r.days,
    };
  });
}

// ===== پایش حافظه سرور + فشرده‌سازی خودکار بدون اتلاف پیام‌ها =====
function getDiskStats(targetDir) {
  try {
    if (typeof fs.statfsSync === 'function') {
      const st = fs.statfsSync(targetDir);
      const total = st.blocks * st.bsize;
      const free = st.bavail * st.bsize;
      const used = total - free;
      const usedPct = total > 0 ? Math.round((used / total) * 1000) / 10 : 0;
      return { total_bytes: total, used_bytes: used, free_bytes: free, used_pct: usedPct };
    }
  } catch (_) {}
  return { total_bytes: 0, used_bytes: 0, free_bytes: 0, used_pct: 0 };
}

async function getMediaStats() {
  if (pool) {
    const res = await pool.query(`SELECT COUNT(*)::int AS cnt, COALESCE(SUM(size_bytes),0)::bigint AS bytes FROM media_files`);
    return { count: res.rows[0].cnt, total_bytes: Number(res.rows[0].bytes) };
  }
  let count = 0; let total = 0;
  try {
    for (const f of fs.readdirSync(MEDIA_DIR)) {
      const st = fs.statSync(path.join(MEDIA_DIR, f));
      if (st.isFile()) { count++; total += st.size; }
    }
  } catch (_) {}
  return { count, total_bytes: total };
}

async function getDbStats() {
  if (!pool) {
    let msgs = 0;
    for (const arr of localMessages.values()) msgs += arr.length;
    return { message_count: msgs, compressed_count: 0, db_bytes: 0 };
  }
  const m = await pool.query(`SELECT COUNT(*)::int AS total, COUNT(*) FILTER (WHERE compressed)::int AS comp FROM messages`);
  const sz = await pool.query(`SELECT pg_database_size(current_database())::bigint AS bytes`);
  return {
    message_count: m.rows[0].total,
    compressed_count: m.rows[0].comp,
    db_bytes: Number(sz.rows[0].bytes),
  };
}

async function compressOldMessages(batchSize = 500) {
  if (!pool) return { compressed: 0, saved_bytes: 0 };
  const res = await pool.query(
    `SELECT seq, body_enc FROM messages WHERE compressed = FALSE AND body_enc LIKE 'BGB1:%' ORDER BY created_ms ASC LIMIT $1`,
    [Math.min(2000, Math.max(50, Number(batchSize) || 500))]
  );
  let compressed = 0;
  let savedBytes = 0;
  for (const r of res.rows) {
    const comp = compressBodyEnc(r.body_enc);
    if (comp !== r.body_enc) {
      savedBytes += r.body_enc.length - comp.length;
      await pool.query(`UPDATE messages SET body_enc = $1, compressed = TRUE WHERE seq = $2`, [comp, r.seq]);
      compressed++;
    } else {
      await pool.query(`UPDATE messages SET compressed = TRUE WHERE seq = $1`, [r.seq]);
    }
  }
  return { compressed, saved_bytes: savedBytes };
}

async function recordStorageAlert({ level, message, usedPct, compressedCount = 0, savedBytes = 0 }) {
  const id = `sa_${Date.now()}_${crypto.randomBytes(2).toString('hex')}`;
  const now = Date.now();
  if (pool) {
    await pool.query(
      `INSERT INTO storage_alerts (id, level, message, used_pct, compressed_count, saved_bytes, created_ms)
       VALUES ($1, $2, $3, $4, $5, $6, $7)`,
      [id, level, message, usedPct, compressedCount, savedBytes, now]
    ).catch(() => {});
  } else {
    localAlerts.unshift({ id, level, message, used_pct: usedPct, compressed_count: compressedCount, saved_bytes: savedBytes, created_ms: now, acked: false });
  }
  // ارسال مستقیم اعلان به کانال مدیران (بدون نیاز به سرویس خارجی)
  console.log(`[storage-alert:${level}] ${message}`);
  const alertFrame = {
    op: 'storage_alert',
    id,
    level,
    message,
    used_pct: usedPct,
    compressed_count: compressedCount,
    saved_bytes: savedBytes,
    t: now,
  };
  broadcast('adminbox', alertFrame, null);
  for (const adminId of ADMIN_IDS) sendToUser(adminId, alertFrame);
}

async function checkStorageAndAutoCompress() {
  try {
    const disk = getDiskStats(MEDIA_DIR);
    let compRes = { compressed: 0, saved_bytes: 0 };
    if (serverSettings.auto_compress && disk.used_pct >= serverSettings.compress_threshold_pct) {
      compRes = await compressOldMessages(1000);
      if (compRes.compressed > 0) {
        await recordStorageAlert({
          level: 'info',
          message: `فشرده‌سازی خودکار بدون اتلاف انجام شد: ${compRes.compressed} پیام فشرده شد و ${(compRes.saved_bytes / 1024).toFixed(1)} KB آزاد گردید. هیچ پیامی حذف نشد.`,
          usedPct: disk.used_pct,
          compressedCount: compRes.compressed,
          savedBytes: compRes.saved_bytes,
        });
      }
    }
    if (disk.used_pct >= serverSettings.alert_threshold_pct) {
      await recordStorageAlert({
        level: disk.used_pct >= 90 ? 'critical' : 'warn',
        message: `هشدار حافظه سرور: ${disk.used_pct}% از فضای دیسک پر شده است (${(disk.free_bytes / (1024 * 1024 * 1024)).toFixed(2)} GB آزاد). لطفاً برای ارتقای حافظه اقدام کنید. تمام پیام‌ها و رسانه‌ها بدون حذف محفوظ هستند.`,
        usedPct: disk.used_pct,
        compressedCount: compRes.compressed,
        savedBytes: compRes.saved_bytes,
      });
    }
  } catch (e) {
    console.error('[storage-monitor]', e && e.message);
  }
}

async function listStorageAlerts() {
  if (pool) {
    const res = await pool.query(`SELECT * FROM storage_alerts ORDER BY created_ms DESC LIMIT 30`);
    return res.rows;
  }
  return localAlerts.slice(0, 30);
}

// ===== مدیریت اتاق‌ها، اتصالات WebSocket، و اتاق‌های کنفرانس WebRTC =====
const rooms = new Map(); // channelId -> Set<ws>
const clients = new Set(); // Set<ws>
const onlineUsers = new Map(); // userId -> count of sockets
const confRooms = new Map(); // roomId -> Map<uid, { ws, name, video, joinedAt }>

function subscribe(ws, channelId) {
  if (!channelId || typeof channelId !== 'string') return;
  if (!canAccessChannel(ws._uid, channelId)) return; // مسدودسازی دسترسی غیرمجاز به چت خصوصی دیگران
  let set = rooms.get(channelId);
  if (!set) { set = new Set(); rooms.set(channelId, set); }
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

function hasAnySocket(uid) {
  if (!uid) return false;
  for (const c of wss.clients) {
    if (c._uid === uid && c.readyState === WebSocket.OPEN) return true;
  }
  return false;
}

function hasForegroundSocket(uid, excludeWs = null) {
  if (!uid) return false;
  for (const c of wss.clients) {
    if (c !== excludeWs && c._uid === uid && c.readyState === WebSocket.OPEN && c._fg !== false) {
      return true;
    }
  }
  return false;
}

function countForegroundUsers() {
  const s = new Set();
  for (const c of wss.clients) {
    if (c._uid && c.readyState === WebSocket.OPEN && c._fg !== false) s.add(c._uid);
  }
  return s.size;
}

function broadcastPresence(uid, online, lastSeen) {
  const raw = JSON.stringify({ op: 'presence', uid, on: online ? 1 : 0, seen: lastSeen, t: Date.now() });
  for (const c of wss.clients) {
    if (c.readyState === WebSocket.OPEN) {
      try { c.send(raw); } catch (_) {}
    }
  }
}

function sendToUser(uid, payload, excludeWs = null) {
  const raw = JSON.stringify(payload);
  let sent = 0;
  for (const c of wss.clients) {
    if (c !== excludeWs && c._uid === uid && c.readyState === WebSocket.OPEN) {
      try { c.send(raw); sent++; } catch (_) {}
    }
  }
  return sent;
}

// لیست چت‌های شخصی کاربر (سریع و ایندکس‌شده با dm_index)
async function listDmChannels(uid) {
  if (!uid) return [];
  try {
    if (pool) {
      const res = await pool.query(
        `SELECT channel_id FROM dm_index WHERE user_id = $1 ORDER BY last_ms DESC LIMIT 200`,
        [uid]
      );
      return res.rows.map((r) => r.channel_id);
    }
    const out = [];
    for (const ch of localMessages.keys()) {
      const p = parseDmPeers(ch);
      if (p && (p[0] === uid || p[1] === uid)) out.push(ch);
    }
    return out;
  } catch (e) {
    console.error('[dms]', e && e.message);
    return [];
  }
}

function deliverDmPeers(channelId, payload) {
  const p = parseDmPeers(channelId);
  if (!p) return;
  const peers = new Set(p);
  const room = rooms.get(channelId);
  const raw = JSON.stringify(payload);
  for (const c of wss.clients) {
    if (!c._uid || !peers.has(c._uid)) continue;
    if (c.readyState !== WebSocket.OPEN) continue;
    if (room && room.has(c)) continue;
    try { c.send(raw); } catch (_) {}
  }
}

function broadcastCallEnded({ room = '', from = '', to = '', name = '', video = false, dur = 0, state = '' } = {}) {
  const rId = String(room || '').trim();
  const t = Date.now();
  const endRoomFrame = JSON.stringify({
    op: 'call_ended',
    room: rId,
    from: String(from || ''),
    name: String(name || ''),
    video: !!video,
    dur: Number(dur || 0),
    state: String(state || ''),
    t,
  });
  if (rId) {
    const rm = confRooms.get(rId);
    if (rm) {
      for (const [, peer] of rm) {
        if (peer.ws && peer.ws.readyState === WebSocket.OPEN) {
          try { peer.ws.send(endRoomFrame); } catch (_) {}
        }
      }
      if (rId.startsWith('dmcall_')) confRooms.delete(rId);
    }
  }
  if (to) {
    sendToUser(String(to), {
      op: 'call_end',
      from: String(from || ''),
      name: String(name || ''),
      room: rId,
      video: !!video,
      mode: 'dm',
      dur: Number(dur || 0),
      state: String(state || ''),
      t,
    });
  }
}

function leaveConfRoom(ws) {
  if (!ws._confRoom) return;
  const rId = ws._confRoom;
  const pId = ws._confPeerId || ws._uid;
  const rm = confRooms.get(rId);
  if (rm) {
    const info = rm.get(pId);
    rm.delete(pId);
    const leftFrame = JSON.stringify({ op: 'conf_left', room: rId, uid: pId, name: info ? info.name : '' });
    const endDmFrame = rId.startsWith('dmcall_')
      ? JSON.stringify({ op: 'call_ended', room: rId, uid: pId, from: pId, name: info ? info.name : '', t: Date.now() })
      : null;
    for (const [, peer] of rm) {
      if (peer.ws.readyState === WebSocket.OPEN) {
        try { peer.ws.send(endDmFrame || leftFrame); } catch (_) {}
      }
    }
    if (rm.size === 0 || rId.startsWith('dmcall_')) confRooms.delete(rId);
  }
  ws._confRoom = null;
  ws._confPeerId = null;
}

function checkRate(ws) {
  const now = Date.now();
  if (now - ws._rlWin > 5000) { ws._rlWin = now; ws._rlCount = 0; }
  ws._rlCount++;
  return ws._rlCount <= 80; // سقف بهینه برای تماس/تایپ/چت بلادرنگ
}

// ===== سرور HTTP (REST + رسانه + Range Streaming + ساعت مرجع + پنل مدیر + /call) =====
function sendJson(res, status, obj) {
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-User-Id, X-Admin-Token, X-Session-Token, Cache-Control',
    'Access-Control-Allow-Methods': 'GET, POST, DELETE, OPTIONS',
    // کش preflight مرورگر: بدون این هدر مرورگر فقط ۵ ثانیه نگه می‌دارد و هر
    // درخواست روی وب cross-origin یک OPTIONS اضافه می‌سازد (۱۵۶۳ تا از ۱۹۸۶ خط لاگ!)
    'Access-Control-Max-Age': '86400',
  });
  res.end(JSON.stringify(obj));
}

function authorized(req) {
  if (!API_KEY) return true;
  const auth = req.headers['authorization'] || '';
  return auth === `Bearer ${API_KEY}`;
}

function reqUserId(req, url) {
  return String(req.headers['x-user-id'] || url.searchParams.get('uid') || '').trim();
}

function safeFileName(name) {
  const base = path.basename(String(name || 'file.bin')).replace(/[^A-Za-z0-9._\-]/g, '_');
  return `${Date.now()}_${crypto.randomBytes(4).toString('hex')}_${base}`;
}

function mimeFromName(name) {
  const ext = path.extname(name).toLowerCase();
  if (ext === '.jpg' || ext === '.jpeg') return 'image/jpeg';
  if (ext === '.png') return 'image/png';
  if (ext === '.webp') return 'image/webp';
  if (ext === '.gif') return 'image/gif';
  if (ext === '.mp4') return 'video/mp4';
  if (ext === '.webm') {
    return path.basename(name).toLowerCase().startsWith('aud_') ? 'audio/webm' : 'video/webm';
  }
  if (ext === '.m4a' || ext === '.aac') return 'audio/mp4';
  if (ext === '.ogg' || ext === '.opus') return 'audio/ogg';
  if (ext === '.mp3') return 'audio/mpeg';
  if (ext === '.wav') return 'audio/wav';
  if (ext === '.pdf') return 'application/pdf';
  return 'application/octet-stream';
}

function sniffMime(fullPath, fallback) {
  try {
    const fd = fs.openSync(fullPath, 'r');
    const buf = Buffer.alloc(12);
    const n = fs.readSync(fd, buf, 0, 12, 0);
    fs.closeSync(fd);
    if (n >= 8 && buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4E && buf[3] === 0x47) return 'image/png';
    if (n >= 3 && buf[0] === 0xFF && buf[1] === 0xD8 && buf[2] === 0xFF) return 'image/jpeg';
    if (n >= 12 && buf.toString('ascii', 0, 4) === 'RIFF' && buf.toString('ascii', 8, 12) === 'WEBP') return 'image/webp';
    if (n >= 6 && buf.toString('ascii', 0, 4) === 'GIF8') return 'image/gif';
  } catch (_) {}
  return fallback;
}

function readJsonBody(req, maxBytes = 1024 * 1024) {
  return new Promise((resolve, reject) => {
    let raw = '';
    req.on('data', (c) => {
      raw += c;
      if (raw.length > maxBytes) { reject(new Error('too_large')); req.destroy(); }
    });
    req.on('end', () => {
      try { resolve(JSON.parse(raw || '{}')); } catch (e) { reject(e); }
    });
    req.on('error', reject);
  });
}

const server = http.createServer(async (req, res) => {
  if (req.method === 'OPTIONS') return sendJson(res, 204, {});
  const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);

  // ===== سلامت + ساعت مرجع سرور =====
  if (url.pathname === '/health') {
    const ti = tehranTimeInfo();
    return sendJson(res, 200, {
      ok: true,
      now: ti.utc_ms,
      tz: ti.tz,
      offset_min: ti.offset_min,
      tehran_iso: ti.tehran_iso,
      mode: pool ? 'postgres' : 'local-jsonl',
      clients: clients.size,
      rooms: rooms.size,
      online_users: countForegroundUsers(),
      connected_sockets: clients.size,
      legacy_auth_accepts: legacyAuthAccepts,
      legacy_session_issues: legacySessionIssues,
      active_conferences: confRooms.size,
      fcm_enabled: !!fcmCreds,
      fcm_project: fcmCreds ? fcmCreds.project_id : null,
      uptime_s: Math.round(process.uptime()),
      version: '2.0.2',
    });
  }

  if (url.pathname === '/api/time' && req.method === 'GET') {
    return sendJson(res, 200, tehranTimeInfo());
  }

  // ===== صفحه تماس صوتی/تصویری و کنفرانس گروهی (WebRTC) =====
  if (url.pathname === '/call' && (req.method === 'GET' || req.method === 'HEAD')) {
    if (fs.existsSync(CALL_HTML_PATH)) {
      res.writeHead(200, {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-cache, must-revalidate',
      });
      if (req.method === 'HEAD') return res.end();
      return fs.createReadStream(CALL_HTML_PATH).pipe(res);
    }
    return sendJson(res, 404, { error: 'call_ui_missing' });
  }

  // ===== همگام‌سازی چندکاناله Delta (معادل getDifference تلگرام) =====
  if (url.pathname === '/api/sync' && req.method === 'GET') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const uid = reqUserId(req, url);
    const sinceParam = (url.searchParams.get('since') || '').trim();
    const result = {};
    const deleted = {};
    if (sinceParam) {
      for (const pair of sinceParam.split(',').slice(0, 80)) {
        const idx = pair.lastIndexOf(':');
        if (idx <= 0) continue;
        const ch = decodeURIComponent(pair.slice(0, idx));
        if (!canAccessChannel(uid, ch)) continue;
        const lastSeq = Number(pair.slice(idx + 1)) || 0;
        const msgs = await getMessages(ch, { sinceSeq: lastSeq, limit: 150 });
        const dels = await getDelEvents(ch, lastSeq);
        if (msgs.length) result[ch] = msgs;
        if (dels.length) deleted[ch] = dels;
      }
    }
    return sendJson(res, 200, { ...tehranTimeInfo(), messages: result, deleted });
  }

  // ===== حضور زنده و آمار =====
  if (url.pathname === '/api/presence' && req.method === 'GET') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const users = await listPresence();
    return sendJson(res, 200, { ...tehranTimeInfo(), users });
  }

  if (url.pathname === '/api/presence' && req.method === 'POST') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    try {
      const b = await readJsonBody(req);
      const uid = String(b.uid || '').trim();
      if (!uid) return sendJson(res, 400, { error: 'no_uid' });
      const online = b.on === 1 || b.on === true;
      const now = Date.now();
      const rawSeen = Number(b.seen || now);
      const seenMs = online ? Math.min(rawSeen > 0 ? rawSeen : now, now + 2000) : now;
      const opensVal = Number(b.opens || b.oc || 0) || 0;
      const incOpen = b.incOpen === true || b.event === 'open';
      const effectiveOnline = online || hasForegroundSocket(uid);
      await upsertPresence({
        uid, online: effectiveOnline, seen: seenMs, first: b.first || 0,
        opens: opensVal, incOpen, device: b.dev || '', inv: b.inv || '', em: b.em || '', days: b.days || null,
      });
      broadcastPresence(uid, effectiveOnline, seenMs);
      return sendJson(res, 200, { ok: true, ...tehranTimeInfo() });
    } catch (_) {
      return sendJson(res, 400, { error: 'bad_request' });
    }
  }

  // ===== پایان قطعی تماس از طریق sendBeacon / خروج از تب =====
  if (url.pathname === '/api/call/end' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      const room = String(b.room || '').trim();
      if (!room) return sendJson(res, 400, { error: 'no_room' });
      broadcastCallEnded({
        room,
        from: String(b.from || ''),
        to: String(b.to || ''),
        name: String(b.name || ''),
        video: !!b.video,
        dur: Number(b.dur || 0),
        state: String(b.state || ''),
      });
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { error: 'bad_request' });
    }
  }

  // ===== تنظیمات عمومی و پنل مدیریت حافظه/رسانه =====
  if (url.pathname === '/api/settings' && req.method === 'GET') {
    return sendJson(res, 200, { ok: true, settings: serverSettings });
  }

  if (url.pathname === '/api/admin/settings' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      if (!isAdminAuthorized(req, b.token)) return sendJson(res, 401, { error: 'unauthorized' });
      const saved = await saveSettings(b);
      return sendJson(res, 200, { ok: true, settings: saved });
    } catch (_) {
      return sendJson(res, 400, { error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/admin/storage' && req.method === 'GET') {
    if (!isAdminAuthorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const [disk, media, db, alerts] = await Promise.all([
      getDiskStats(MEDIA_DIR),
      getMediaStats(),
      getDbStats(),
      listStorageAlerts(),
    ]);
    return sendJson(res, 200, {
      ok: true, ...tehranTimeInfo(), settings: serverSettings,
      disk, media, db, alerts,
    });
  }

  if (url.pathname === '/api/admin/compress' && req.method === 'POST') {
    if (!isAdminAuthorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const resComp = await compressOldMessages(2000);
    if (resComp.compressed > 0) {
      const disk = getDiskStats(MEDIA_DIR);
      await recordStorageAlert({
        level: 'info',
        message: `فشرده‌سازی دستی انجام شد: ${resComp.compressed} پیام فشرده شد و ${(resComp.saved_bytes / 1024).toFixed(1)} KB آزاد شد (بدون حذف هیچ پیامی).`,
        usedPct: disk.used_pct,
        compressedCount: resComp.compressed,
        savedBytes: resComp.saved_bytes,
      });
    }
    return sendJson(res, 200, { ok: true, ...resComp });
  }

  const mAckAlert = url.pathname.match(/^\/api\/admin\/alerts\/([^/]+)\/ack$/);
  if (mAckAlert && req.method === 'POST') {
    if (!isAdminAuthorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const id = decodeURIComponent(mAckAlert[1]);
    if (pool) {
      await pool.query(`UPDATE storage_alerts SET acked = TRUE WHERE id = $1`, [id]).catch(() => {});
    } else {
      const a = localAlerts.find((x) => x.id === id);
      if (a) a.acked = true;
    }
    return sendJson(res, 200, { ok: true });
  }

  // ===== کلید عمومی VAPID برای اشتراک Web Push مرورگر (صددرصد رایگان) =====
  if (url.pathname === '/api/push/vapid-public-key' && req.method === 'GET') {
    if (!vapidKeys) return sendJson(res, 503, { ok: false, error: 'vapid_not_configured' });
    return sendJson(res, 200, { ok: true, publicKey: vapidKeys.publicKey });
  }

  // ===== ذخیرهٔ اشتراک Web Push (دریافت اعلان حتی وقتی مرورگر کاملاً بسته است) =====
  if (url.pathname === '/api/push/subscribe' && req.method === 'POST') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    try {
      const b = await readJsonBody(req);
      const uid = String(b.uid || reqUserId(req, url) || '').trim();
      const sub = b.subscription || b;
      const ok = await saveWebPushSub(uid, sub, req.headers['user-agent'] || '');
      if (!ok) return sendJson(res, 400, { ok: false, error: 'bad_subscription' });
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/push/unsubscribe' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      await deleteWebPushSub(b.endpoint || '');
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  // ===== همگام‌سازی لحظه‌ای وضعیت خوانده‌شدن بین تمام دستگاه‌های یک اکانت =====
  if (url.pathname === '/api/read-state' && req.method === 'GET') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const uid = String(url.searchParams.get('uid') || reqUserId(req, url) || '').trim();
    if (!uid) return sendJson(res, 400, { ok: false, error: 'missing_uid' });
    const hdrUid = String(req.headers['x-user-id'] || '').trim();
    const sv = await validateUserSession(extractSessionToken(req, url), hdrUid);
    if (!isAdminAuthorized(req) && !sv.ok) return sendJson(res, 401, { ok: false, error: sv.error });
    if (!isAdminAuthorized(req) && hdrUid !== uid && !ADMIN_IDS.has(hdrUid)) {
      return sendJson(res, 403, { ok: false, error: 'forbidden' });
    }
    const cursors = await getReadCursors(uid);
    return sendJson(res, 200, { ok: true, cursors, server_ms: Date.now() });
  }

  if (url.pathname === '/api/read-state' && req.method === 'POST') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    try {
      const b = await readJsonBody(req);
      const uid = String(b.uid || reqUserId(req, url) || '').trim();
      const ch = String(b.ch || '').trim();
      const t = Number(b.t || Date.now());
      const seq = Number(b.seq || 0);
      if (!uid || !ch) return sendJson(res, 400, { ok: false, error: 'bad_request' });
      if (!canAccessChannel(uid, ch)) return sendJson(res, 403, { ok: false, error: 'forbidden' });
      await saveReadCursor(ch, uid, t, seq);
      sendToUser(uid, { op: 'read_sync', ch, uid, t, seq });
      return sendJson(res, 200, { ok: true, ch, t, seq });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  // ===== ذخیرهٔ push token برای اعلان مطمئن و بدون تکرار =====
  if (url.pathname === '/api/push/register' && req.method === 'POST') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    try {
      const b = await readJsonBody(req);
      const uid = String(b.uid || '').trim();
      const deviceId = String(b.device_id || 'default').trim().slice(0, 80);
      const token = String(b.token || '').trim();
      const langRaw = String(b.lang || '').trim().toLowerCase();
      const lang = langRaw === 'ckb' ? 'ckb' : (langRaw === 'fa' ? 'fa' : null);
      if (!uid || !token) return sendJson(res, 400, { error: 'bad_push_token' });
      if (pool) {
        await ensurePushLangColumn();
        await pool.query(
          `INSERT INTO push_tokens (user_id, device_id, fcm_token, updated_ms, lang)
           VALUES ($1, $2, $3, $4, $5)
           ON CONFLICT (user_id, device_id) DO UPDATE
             SET fcm_token = EXCLUDED.fcm_token, updated_ms = EXCLUDED.updated_ms,
                 lang = COALESCE(EXCLUDED.lang, push_tokens.lang)`,
          [uid, deviceId, token, Date.now(), lang]
        );
      }
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { error: 'bad_request' });
    }
  }

  // ===== حذف push token هنگام خروج کاربر =====
  if (url.pathname === '/api/push/unregister' && req.method === 'POST') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    try {
      const b = await readJsonBody(req);
      const token = String(b.token || '').trim();
      const uid = String(b.uid || '').trim();
      const deviceId = String(b.device_id || '').trim();
      if (pool) {
        if (token) {
          await pool.query('DELETE FROM push_tokens WHERE fcm_token = $1', [token]);
        } else if (uid && deviceId) {
          await pool.query('DELETE FROM push_tokens WHERE user_id = $1 AND device_id = $2', [uid, deviceId]);
        }
      }
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { error: 'bad_request' });
    }
  }

  // ===== لیست کنفرانس‌های فعال =====
  if (url.pathname === '/api/conferences' && req.method === 'GET') {
    const list = [];
    for (const [room, rm] of confRooms) {
      list.push({
        room,
        count: rm.size,
        peers: Array.from(rm.entries()).map(([uid, p]) => ({ uid, name: p.name, video: p.video })),
      });
    }
    return sendJson(res, 200, { ok: true, conferences: list });
  }

  // ===== دریافت تاریخچه و ارسال پیام کانال =====
  const mHist = url.pathname.match(/^\/api\/channels\/([^/]+)\/messages$/);
  if (mHist && req.method === 'GET') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const ch = decodeURIComponent(mHist[1]);
    const uid = reqUserId(req, url);
    const sv = await validateUserSession(extractSessionToken(req, url), uid);
    const isAdm = isAdminAuthorized(req);
    if (!isAdm && !sv.ok) return sendJson(res, 401, { error: sv.error });
    if (!isAdm && !canAccessChannel(uid, ch)) return sendJson(res, 403, { error: 'forbidden_private_dm' });
    const rows = await getMessages(ch, {
      sinceMs: url.searchParams.get('since') || 0,
      sinceSeq: url.searchParams.get('since_seq') || 0,
      limit: url.searchParams.get('limit') || 200,
    });
    const deleted = await getDelEvents(ch, url.searchParams.get('since_seq') || 0);
    return sendJson(res, 200, { channel: ch, messages: rows, deleted, ...tehranTimeInfo() });
  }

  if (mHist && req.method === 'POST') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const ch = decodeURIComponent(mHist[1]);
    const uid = reqUserId(req, url);
    const sv = await validateUserSession(extractSessionToken(req, url), uid);
    const isAdm = isAdminAuthorized(req);
    if (!isAdm && !sv.ok) return sendJson(res, 401, { error: sv.error });
    if (!isAdm && !canAccessChannel(uid, ch)) return sendJson(res, 403, { error: 'forbidden_private_dm' });
    const dmPeers = parseDmPeers(ch);
    if (dmPeers && !isAdm) {
      const pol = isChatAllowedServer(dmPeers[0], dmPeers[1]);
      if (!pol.ok) return sendJson(res, 403, { error: pol.error });
    }
    try {
      const b = await readJsonBody(req, 512 * 1024);
      const body_enc = String(b.body || '');
      if (!body_enc.startsWith('BGB1:')) return sendJson(res, 400, { error: 'bad_body' });
      const saved = await saveMessage({
        channel_id: ch,
        msg_id: String(b.id || `${Date.now()}_${crypto.randomBytes(3).toString('hex')}`),
        body_enc,
        media_url: b.aurl ? String(b.aurl) : null,
        created_ms: Number(b.t || Date.now()),
      });
      const frame = {
        op: 'msg', ch, seq: Number(saved.seq), id: saved.msg_id,
        body: decompressBodyEnc(saved.body_enc), aurl: saved.media_url,
        t: Number(saved.created_ms),
      };
      broadcast(ch, frame, null);
      deliverDmPeers(ch, frame);
      if (!b.no_push) {
        const pm = pushMetaForChannel(ch);
        dispatchWebPush({ ch, senderUid: uid, title: pm.title, body: pm.body, titleCkb: pm.titleCkb, bodyCkb: pm.bodyCkb, senderName: pnClean(b.pn), tag: `bgb-${ch}`, url: '/', msgMs: Number(saved.created_ms), msgId: String(saved.msg_id) });
      }
      return sendJson(res, 201, { ok: true, seq: Number(saved.seq), server_ms: Date.now() });
    } catch (_) {
      return sendJson(res, 500, { error: 'save_failed' });
    }
  }

  // ===== حذف واقعی پیام =====
  const mDel = url.pathname.match(/^\/api\/channels\/([^/]+)\/messages\/([^/]+)$/);
  if (mDel && req.method === 'DELETE') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const ch = decodeURIComponent(mDel[1]);
    const id = decodeURIComponent(mDel[2]);
    const uid = reqUserId(req, url);
    const sv = await validateUserSession(extractSessionToken(req, url), uid);
    const isAdm = isAdminAuthorized(req);
    if (!isAdm && !sv.ok) return sendJson(res, 401, { error: sv.error });
    if (!isAdm && !canAccessChannel(uid, ch)) return sendJson(res, 403, { error: 'forbidden_private_dm' });
    try { await deleteMessage(ch, id); } catch (e) { console.error('[del]', e && e.message); }
    broadcast(ch, { op: 'del', ch, id, t: Date.now() }, null);
    deliverDmPeers(ch, { op: 'del', ch, id, t: Date.now() });
    return sendJson(res, 200, { ok: true });
  }

  // ===== آپلود فایل با کنترل سهمیه قابل تنظیم توسط مدیر =====
  if (url.pathname === '/api/media' && req.method === 'POST') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const rawName = String(url.searchParams.get('name') || 'file.bin');
    const mime = mimeFromName(rawName);
    if (mime.startsWith('video/') && !serverSettings.allow_video) {
      return sendJson(res, 403, { error: 'video_disabled_by_admin' });
    }
    if (mime.startsWith('audio/') && !serverSettings.allow_voice) {
      return sendJson(res, 403, { error: 'voice_disabled_by_admin' });
    }
    if (!mime.startsWith('image/') && !mime.startsWith('video/') && !mime.startsWith('audio/') && !serverSettings.allow_files) {
      return sendJson(res, 403, { error: 'files_disabled_by_admin' });
    }
    const maxBytes = serverSettings.max_media_mb * 1024 * 1024;
    const mStats = await getMediaStats();
    if (mStats.total_bytes >= serverSettings.max_total_media_mb * 1024 * 1024) {
      await recordStorageAlert({
        level: 'warn',
        message: `سقف کل فضای رسانه‌ها (${serverSettings.max_total_media_mb} MB) پر شده است. می‌توانید آن را در پنل مدیریت افزایش دهید.`,
        usedPct: getDiskStats(MEDIA_DIR).used_pct,
      });
      return sendJson(res, 507, { error: 'total_media_quota_exceeded' });
    }
    const fname = safeFileName(rawName);
    const ch = String(url.searchParams.get('ch') || '');
    const uploader = reqUserId(req, url);
    // مجوز گروهی رسانه روی سرور اعمال می‌شود: عادی/شورا/منتخب — مدیر همیشه مجاز است
    const mediaCat = mime.startsWith('image/') ? 'img' : mime.startsWith('video/') ? 'vid' : mime.startsWith('audio/') ? 'aud' : 'fil';
    if (!policyAllows(mediaCat, uploader)) {
      return sendJson(res, 403, { error: 'media_not_allowed', cat: mediaCat });
    }
    const dest = path.join(MEDIA_DIR, fname);
    let size = 0;
    const stream = fs.createWriteStream(dest);
    let aborted = false;

    req.on('data', (chunk) => {
      size += chunk.length;
      if (size > maxBytes) {
        aborted = true;
        stream.destroy();
        fs.unlink(dest, () => {});
        sendJson(res, 413, { error: 'file_too_large', max_mb: serverSettings.max_media_mb });
        req.destroy();
      } else {
        stream.write(chunk);
      }
    });
    req.on('end', () => {
      if (aborted) return;
      stream.end(async () => {
        if (pool) {
          await pool.query(
            `INSERT INTO media_files (name, channel_id, uploader_id, size_bytes, mime, created_ms)
             VALUES ($1, $2, $3, $4, $5, $6)
             ON CONFLICT (name) DO NOTHING`,
            [fname, ch, uploader, size, mime, Date.now()]
          ).catch(() => {});
        }
        sendJson(res, 201, {
          ok: true,
          name: fname,
          size,
          mime,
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

  // ===== دانلود فایل با پشتیبانی HTTP Range (206) و HEAD برای پخش سریع صوت/ویدیو =====
  const mFile = url.pathname.match(/^\/api\/media\/([^/]+)$/);
  if (mFile && (req.method === 'GET' || req.method === 'HEAD')) {
    const safe = path.basename(decodeURIComponent(mFile[1]));
    const full = path.join(MEDIA_DIR, safe);
    if (!fs.existsSync(full)) return sendJson(res, 404, { error: 'not_found' });
    const stat = fs.statSync(full);
    const mime = sniffMime(full, mimeFromName(safe));
    const range = req.headers.range;
    if (range) {
      const m = /bytes=(\d*)-(\d*)/.exec(range);
      const start = m && m[1] ? Number(m[1]) : 0;
      const end = m && m[2] ? Math.min(stat.size - 1, Number(m[2])) : stat.size - 1;
      if (start >= stat.size || end < start) {
        res.writeHead(416, { 'Content-Range': `bytes */${stat.size}` });
        return res.end();
      }
      res.writeHead(206, {
        'Content-Range': `bytes ${start}-${end}/${stat.size}`,
        'Accept-Ranges': 'bytes',
        'Content-Length': end - start + 1,
        'Content-Type': mime,
        'Cache-Control': 'public, max-age=31536000, immutable',
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Max-Age': '86400',
      });
      if (req.method === 'HEAD') return res.end();
      return fs.createReadStream(full, { start, end }).pipe(res);
    }
    res.writeHead(200, {
      'Content-Length': stat.size,
      'Accept-Ranges': 'bytes',
      'Content-Type': mime,
      'Cache-Control': 'public, max-age=31536000, immutable',
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Max-Age': '86400',
    });
    if (req.method === 'HEAD') return res.end();
    return fs.createReadStream(full).pipe(res);
  }

  // ===== لیست چت‌های شخصی کاربر =====
  if (url.pathname === '/api/dms' && req.method === 'GET') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const uid = (url.searchParams.get('uid') || '').trim();
    if (!uid) return sendJson(res, 400, { error: 'no_uid' });
    const hdrUid = String(req.headers['x-user-id'] || '').trim();
    const sv = await validateUserSession(extractSessionToken(req, url), hdrUid);
    if (!isAdminAuthorized(req) && !sv.ok) return sendJson(res, 401, { ok: false, error: sv.error });
    if (!isAdminAuthorized(req) && hdrUid !== uid && !ADMIN_IDS.has(hdrUid)) {
      return sendJson(res, 403, { ok: false, error: 'forbidden' });
    }
    const channels = await listDmChannels(uid);
    return sendJson(res, 200, { uid, channels });
  }

  // ===== ورود ایمیل مدیر (فقط reza.ahmadi.baneh@gmail.com) =====
  if (url.pathname === '/api/admin/auth/request-otp' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      const email = String(b.email || '').trim().toLowerCase();
      if (email !== ADMIN_ALLOWED_EMAIL) {
        return sendJson(res, 403, { ok: false, error: 'email_not_allowed' });
      }
      const now = Date.now();
      adminOtpState.reqTimes = adminOtpState.reqTimes.filter((t) => now - t < 15 * 60 * 1000);
      if (adminOtpState.reqTimes.length >= 5) {
        return sendJson(res, 429, { ok: false, error: 'rate_limited' });
      }
      if (!SMTP_HOST || !SMTP_USER || !SMTP_PASS) {
        return sendJson(res, 503, { ok: false, error: 'smtp_not_configured' });
      }
      const otp = String(crypto.randomInt(100000, 999999));
      const salt = crypto.randomBytes(16).toString('hex');
      adminOtpState.salt = salt;
      adminOtpState.hash = hashOtp(otp, salt);
      adminOtpState.expiresAt = now + 5 * 60 * 1000;
      adminOtpState.attempts = 0;
      adminOtpState.reqTimes.push(now);
      await sendSmtpEmail(
        ADMIN_ALLOWED_EMAIL,
        'کد تأیید ورود به پنل مدیریت شجره‌نامه',
        `کد ۶ رقمی ورود به پنل مدیریت برنامه بگ‌زاده‌های بانه:\n\n${otp}\n\nاین کد تا ۵ دقیقه معتبر است. اگر شما این درخواست را نداده‌اید، این پیام را نادیده بگیرید.`,
      );
      return sendJson(res, 200, { ok: true, expires_in_s: 300 });
    } catch (e) {
      return sendJson(res, 500, { ok: false, error: e && e.message ? e.message : 'send_failed' });
    }
  }

  if (url.pathname === '/api/admin/auth/verify-otp' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      const email = String(b.email || '').trim().toLowerCase();
      const code = String(b.code || '').replace(/\D/g, '').trim();
      if (email !== ADMIN_ALLOWED_EMAIL) {
        return sendJson(res, 403, { ok: false, error: 'email_not_allowed' });
      }
      const now = Date.now();
      if (!adminOtpState.hash || now > adminOtpState.expiresAt) {
        return sendJson(res, 400, { ok: false, error: 'otp_expired' });
      }
      if (adminOtpState.attempts >= 5) {
        adminOtpState.hash = '';
        return sendJson(res, 429, { ok: false, error: 'too_many_attempts' });
      }
      adminOtpState.attempts++;
      const actual = Buffer.from(hashOtp(code, adminOtpState.salt), 'hex');
      const expected = Buffer.from(adminOtpState.hash, 'hex');
      const match = actual.length === expected.length && crypto.timingSafeEqual(actual, expected);
      if (!match) {
        return sendJson(res, 401, { ok: false, error: 'bad_code' });
      }
      // یک‌بارمصرف: پاک کردن هش بلافاصله پس از تأیید موفق
      adminOtpState.hash = '';
      adminOtpState.expiresAt = 0;
      const { token, expiresAt } = await issueAdminSession(ADMIN_ALLOWED_EMAIL);
      return sendJson(res, 200, { ok: true, email: ADMIN_ALLOWED_EMAIL, token, expires_at: expiresAt });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  // ===== مجوزهای مؤثر رسانه/تماس کاربر جاری (برای فعال/غیرفعال‌کردن دکمه‌ها در کلاینت) =====
  if (url.pathname === '/api/media-policy' && req.method === 'GET') {
    if (!authorized(req)) return sendJson(res, 401, { error: 'unauthorized' });
    const uid = reqUserId(req, url);
    const cats = ['img', 'vid', 'aud', 'fil', 'call_aud', 'call_vid'];
    const eff = {};
    for (const c of cats) eff[c] = policyAllows(c, uid);
    return sendJson(res, 200, {
      ok: true,
      uid,
      is_admin: ADMIN_IDS.has(uid),
      is_council: (serverSettings.council_member_ids || []).includes(uid),
      policy: eff,
    });
  }

  // ===== پیکربندی ICE (STUN + TURN موقت HMAC برای شبکه‌های موبایل 4G/5G) =====
  if (url.pathname === '/api/call/ice-servers' && req.method === 'GET') {
    const iceServers = [
      { urls: 'stun:stun.l.google.com:19302' },
      { urls: 'stun:stun1.l.google.com:19302' },
      { urls: 'stun:stun.cloudflare.com:3478' },
      { urls: 'stun:global.stun.twilio.com:3478' },
      { urls: 'stun:stun.nextcloud.com:3478' },
      // TURN رایگان خارجی (OpenRelay) — ترافیک تماس اول از سرویس‌های بیرونی رد می‌شود؛
      // TURN سرور خودمان پایین‌تر و فقط به‌عنوان آخرین گزینه (هنگام اجبار) اضافه می‌شود.
      {
        urls: [
          'turn:openrelay.metered.ca:3478?transport=udp',
          'turn:openrelay.metered.ca:80?transport=tcp',
          'turn:openrelay.metered.ca:443?transport=tcp',
        ],
        username: 'openrelay.metered.ca',
        credential: 'openrelay.metered.ca',
      },
    ];
    let turnEnabled = true; // TURN رایگان خارجی فعال است
    if (TURN_HOST && TURN_SECRET) {
      const ttl = 2 * 60 * 60;
      const username = `${Math.floor(Date.now() / 1000) + ttl}:bgb`;
      const credential = crypto.createHmac('sha1', TURN_SECRET).update(username).digest('base64');
      iceServers.push({
        urls: [
          `turn:${TURN_HOST}:${TURN_PORT}?transport=udp`,
          `turn:${TURN_HOST}:${TURN_PORT}?transport=tcp`,
        ],
        username,
        credential,
      });
      turnEnabled = true;
    }
    return sendJson(res, 200, { ok: true, turn_enabled: turnEnabled, iceServers });
  }

  // ===== پیکربندی ورود مدیر (Google OAuth 2.0 + SMTP OTP) =====
  if (url.pathname === '/api/admin/auth/config' && req.method === 'GET') {
    return sendJson(res, 200, {
      ok: true,
      allowed_email: ADMIN_ALLOWED_EMAIL,
      google_enabled: !!(GOOGLE_CLIENT_ID && GOOGLE_CLIENT_SECRET),
      otp_enabled: !!(SMTP_HOST && SMTP_USER && SMTP_PASS),
      password_enabled: !!adminPasswordHash,
      redirect_uri: GOOGLE_REDIRECT_URI,
    });
  }

  if (url.pathname === '/api/admin/auth/password-login' && req.method === 'POST') {
    try {
      const ip = getClientIp(req);
      const now = Date.now();
      if (adminLoginFails.size > 5000) adminLoginFails.clear();
      const rec = adminLoginFails.get(ip) || { count: 0, lockUntil: 0 };
      if (rec.lockUntil > now) {
        const waitSec = Math.ceil((rec.lockUntil - now) / 1000);
        return sendJson(res, 429, { ok: false, error: 'locked', wait_s: waitSec });
      }
      if (!adminPasswordHash) {
        return sendJson(res, 503, { ok: false, error: 'password_not_configured' });
      }
      const b = await readJsonBody(req);
      const pw = String(b.password || '');
      if (!pw || !verifyAdminPassword(pw, adminPasswordHash)) {
        rec.count += 1;
        if (rec.count >= 5) {
          rec.lockUntil = now + 10 * 60 * 1000;
          rec.count = 0;
        }
        adminLoginFails.set(ip, rec);
        return sendJson(res, 401, { ok: false, error: 'wrong_password' });
      }
      adminLoginFails.delete(ip);
      const { token, expiresAt } = await issueAdminSession(ADMIN_ALLOWED_EMAIL);
      return sendJson(res, 200, { ok: true, email: ADMIN_ALLOWED_EMAIL, token, expires_at: expiresAt });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/admin/auth/change-password' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      const tok = extractAdminToken(req, b.token);
      if (!isValidAdminSession(tok)) {
        return sendJson(res, 401, { ok: false, error: 'invalid_token' });
      }
      const newPw = String(b.new_password || '');
      if (newPw.length < 8) {
        return sendJson(res, 400, { ok: false, error: 'password_too_short' });
      }
      adminPasswordHash = hashAdminPassword(newPw);
      await saveAdminKv('password_hash', adminPasswordHash, Date.now());
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/security-policy' && req.method === 'GET') {
    return sendJson(res, 200, { ok: true, policy: securityPolicy });
  }

  // ===== هشدارهای تلاش ناموفق برای ورود به پروفایل افراد (بعد از ۳ بار خطا به مدیر اعلام می‌شود) =====
  if (url.pathname === '/api/security/verify-fail' && req.method === 'POST') {
    if (!checkVerifyFailRate(req)) {
      return sendJson(res, 429, { ok: false, error: 'rate_limited' });
    }
    try {
      const b = await readJsonBody(req);
      const personId = String(b.person_id || '').trim().slice(0, 64);
      if (!personId) return sendJson(res, 400, { ok: false, error: 'missing_person_id' });
      const personName = String(b.person_name || '').trim().slice(0, 120);
      const deviceId = String(b.device_id || '').trim().slice(0, 96);
      const wrongCount = Math.max(0, Number(b.wrong_count) || 0);
      const askedCount = Math.max(0, Number(b.asked_count) || 0);
      const phase = String(b.phase || 'questions').trim().slice(0, 32);
      const inc = Math.max(1, Math.min(5, Number(b.fail_delta) || 1));
      const now = Date.now();
      const alertId = `va:${personId}:${deviceId || 'anon'}`;

      let record = null;
      if (pool) {
        await ensureAdminTables();
        const r = await pool.query(
          `INSERT INTO verify_alerts (id, person_id, person_name, device_id, fail_count, wrong_count, asked_count, phase, escalated, resolved, first_ms, last_ms)
           VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,FALSE,$10,$10)
           ON CONFLICT (id) DO UPDATE SET
             person_name = CASE WHEN EXCLUDED.person_name <> '' THEN EXCLUDED.person_name ELSE verify_alerts.person_name END,
             fail_count = verify_alerts.fail_count + EXCLUDED.fail_count,
             wrong_count = EXCLUDED.wrong_count,
             asked_count = EXCLUDED.asked_count,
             phase = EXCLUDED.phase,
             escalated = (verify_alerts.fail_count + EXCLUDED.fail_count) >= 3,
             resolved = FALSE,
             last_ms = EXCLUDED.last_ms
           RETURNING *`,
          [alertId, personId, personName, deviceId, inc, wrongCount, askedCount, phase, inc >= 3, now]
        );
        record = r.rows[0];
      } else {
        global.__verifyAlerts = global.__verifyAlerts || new Map();
        const prev = global.__verifyAlerts.get(alertId);
        const fc = (prev ? prev.fail_count : 0) + inc;
        record = {
          id: alertId, person_id: personId, person_name: personName || (prev && prev.person_name) || '',
          device_id: deviceId, fail_count: fc, wrong_count: wrongCount, asked_count: askedCount,
          phase, escalated: fc >= 3, resolved: false, first_ms: prev ? prev.first_ms : now, last_ms: now,
        };
        global.__verifyAlerts.set(alertId, record);
      }

      if (record && record.escalated) {
        console.warn(`[SECURITY ALERT] ${record.fail_count} failed attempts on profile ${record.person_id} (${record.person_name}) from device ${record.device_id}`);
        if (typeof broadcastGlobal === 'function') {
          broadcastGlobal({ op: 'verify_alert', alert: record });
        }
        // Alerts are persisted in verify_alerts and broadcast live via verify_alert WS event
      }
      return sendJson(res, 200, { ok: true, alert: record });
    } catch (e) {
      return sendJson(res, 500, { ok: false, error: 'alert_error' });
    }
  }

  if (url.pathname === '/api/admin/verify-alerts' && req.method === 'GET') {
    const tok = extractAdminToken(req);
    if (!isValidAdminSession(tok)) {
      return sendJson(res, 401, { ok: false, error: 'unauthorized' });
    }
    try {
      let rows = [];
      if (pool) {
        await ensureAdminTables();
        const r = await pool.query(
          `SELECT * FROM verify_alerts ORDER BY resolved ASC, escalated DESC, last_ms DESC LIMIT 200`
        );
        rows = r.rows;
      } else {
        rows = Array.from((global.__verifyAlerts || new Map()).values())
          .sort((a, b) => (a.resolved - b.resolved) || (b.escalated - a.escalated) || (b.last_ms - a.last_ms))
          .slice(0, 200);
      }
      const escalatedOpen = rows.filter((x) => x.escalated && !x.resolved).length;
      return sendJson(res, 200, { ok: true, alerts: rows, escalated_open: escalatedOpen });
    } catch (e) {
      return sendJson(res, 500, { ok: false, error: 'load_alerts_failed' });
    }
  }

  if (url.pathname === '/api/admin/verify-alerts/resolve' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      const tok = extractAdminToken(req, b.token);
      if (!isValidAdminSession(tok)) {
        return sendJson(res, 401, { ok: false, error: 'unauthorized' });
      }
      const id = String(b.id || '').trim();
      const resolved = b.resolved !== false;
      if (!id) return sendJson(res, 400, { ok: false, error: 'missing_id' });
      if (pool) {
        await ensureAdminTables();
        await pool.query(`UPDATE verify_alerts SET resolved = $2 WHERE id = $1`, [id, resolved]);
      } else if (global.__verifyAlerts && global.__verifyAlerts.has(id)) {
        global.__verifyAlerts.get(id).resolved = resolved;
      }
      return sendJson(res, 200, { ok: true });
    } catch (e) {
      return sendJson(res, 500, { ok: false, error: 'resolve_failed' });
    }
  }

  if (url.pathname === '/api/admin/security-policy' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      const tok = extractAdminToken(req, b.token);
      const apiOk = Boolean(API_KEY) && authorized(req);
      if (!apiOk && !isValidAdminSession(tok)) {
        return sendJson(res, 401, { ok: false, error: 'unauthorized' });
      }
      const next = {
        mode: b.mode === 'all' ? 'all' : 'women',
        degree: Number.isFinite(Number(b.degree)) ? Number(b.degree) : securityPolicy.degree,
        womenMinGen: Number.isFinite(Number(b.womenMinGen)) ? Math.max(1, Number(b.womenMinGen)) : securityPolicy.womenMinGen,
        hideProtectedWomen: b.hideProtectedWomen !== false,
        contactLimitOn: b.contactLimitOn !== false,
        contactDegree: Number.isFinite(Number(b.contactDegree)) ? Number(b.contactDegree) : securityPolicy.contactDegree,
        chatWomanRule: ['mahram', 'cousins', 'open'].includes(String(b.chatWomanRule)) ? String(b.chatWomanRule) : securityPolicy.chatWomanRule,
        chatFemaleSameSexOpen: b.chatFemaleSameSexOpen !== false,
        inviteLimitOn: b.inviteLimitOn !== false,
        inviteDegree: Number.isFinite(Number(b.inviteDegree)) ? Number(b.inviteDegree) : securityPolicy.inviteDegree,
        updatedMs: Date.now(),
      };
      securityPolicy = next;
      await saveAdminKv('security_policy', JSON.stringify(securityPolicy), securityPolicy.updatedMs);
      broadcastGlobal({ op: 'security_policy', policy: securityPolicy });
      return sendJson(res, 200, { ok: true, policy: securityPolicy });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/admin/auth/verify-token' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      const token = String(b.token || '').trim();
      const exp = adminSessionTokens.get(token) || 0;
      if (!token || exp <= Date.now()) {
        return sendJson(res, 401, { ok: false, error: 'invalid_token' });
      }
      return sendJson(res, 200, { ok: true, email: ADMIN_ALLOWED_EMAIL, expires_at: exp });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/admin/auth/google/start' && req.method === 'GET') {
    if (!GOOGLE_CLIENT_ID || !GOOGLE_CLIENT_SECRET) {
      res.writeHead(503, { 'Content-Type': 'text/html; charset=utf-8' });
      return res.end('<!doctype html><html dir="rtl" lang="fa"><meta charset="utf-8"><body style="font-family:tahoma;padding:32px;text-align:center"><h2>ورود مستقیم Google هنوز فعال نشده است</h2><p>متغیرهای <code>GOOGLE_CLIENT_ID</code> و <code>GOOGLE_CLIENT_SECRET</code> را در فایل <code>.env</code> سرور قرار دهید.</p><p>Redirect URI:<br><code>' + GOOGLE_REDIRECT_URI + '</code></p></body></html>');
    }
    const platform = String(url.searchParams.get('platform') || 'web').toLowerCase() === 'app' ? 'app' : 'web';
    const state = crypto.randomBytes(16).toString('hex');
    const now = Date.now();
    for (const [k, v] of adminOAuthStates) {
      if (v.exp < now) adminOAuthStates.delete(k);
    }
    adminOAuthStates.set(state, { platform, exp: now + 10 * 60 * 1000 });
    const authUrl = new URL('https://accounts.google.com/o/oauth2/v2/auth');
    authUrl.searchParams.set('client_id', GOOGLE_CLIENT_ID);
    authUrl.searchParams.set('redirect_uri', GOOGLE_REDIRECT_URI);
    authUrl.searchParams.set('response_type', 'code');
    authUrl.searchParams.set('scope', 'openid email profile');
    authUrl.searchParams.set('login_hint', ADMIN_ALLOWED_EMAIL);
    authUrl.searchParams.set('prompt', 'select_account');
    authUrl.searchParams.set('state', state);
    res.writeHead(302, { Location: authUrl.toString() });
    return res.end();
  }

  if (url.pathname === '/api/admin/auth/google/callback' && req.method === 'GET') {
    const htmlPage = (status, title, bodyHtml) => {
      res.writeHead(status, { 'Content-Type': 'text/html; charset=utf-8' });
      return res.end(`<!doctype html><html dir="rtl" lang="fa"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title></head><body style="font-family:tahoma,sans-serif;background:#f4f7f6;color:#1d3557;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;padding:20px"><div style="background:#fff;border-radius:16px;padding:28px;max-width:440px;width:100%;box-shadow:0 8px 30px rgba(0,0,0,.08);text-align:center">${bodyHtml}</div></body></html>`);
    };
    try {
      const code = String(url.searchParams.get('code') || '').trim();
      const state = String(url.searchParams.get('state') || '').trim();
      const st = adminOAuthStates.get(state);
      adminOAuthStates.delete(state);
      if (!code || !st || st.exp < Date.now()) {
        return htmlPage(400, 'نشست نامعتبر', '<h2>درخواست منقضی یا نامعتبر است</h2><p>لطفاً دوباره از داخل برنامه روی «ورود با Google» بزنید.</p>');
      }
      const tokenResp = await fetch('https://oauth2.googleapis.com/token', {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: new URLSearchParams({
          code,
          client_id: GOOGLE_CLIENT_ID,
          client_secret: GOOGLE_CLIENT_SECRET,
          redirect_uri: GOOGLE_REDIRECT_URI,
          grant_type: 'authorization_code',
        }).toString(),
      });
      const tokJson = await tokenResp.json();
      if (!tokenResp.ok || !tokJson.id_token) {
        return htmlPage(401, 'خطای Google', '<h2>دریافت تأییدیه از Google ناموفق بود</h2><p>لطفاً مجدداً تلاش کنید.</p>');
      }
      const infoResp = await fetch(`https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(tokJson.id_token)}`);
      const info = await infoResp.json();
      const gEmail = String(info.email || '').trim().toLowerCase();
      const verified = String(info.email_verified || '') === 'true';
      if (!infoResp.ok || info.aud !== GOOGLE_CLIENT_ID || !verified || gEmail !== ADMIN_ALLOWED_EMAIL) {
        return htmlPage(403, 'دسترسی غیرمجاز', `<h2>حساب Google مجاز نیست</h2><p>ایمیل <b>${gEmail || 'نامشخص'}</b> اجازهٔ ورود به پنل مدیریت را ندارد.</p><p>فقط <b>${ADMIN_ALLOWED_EMAIL}</b> مجاز است.</p>`);
      }
      const { token, expiresAt } = await issueAdminSession(ADMIN_ALLOWED_EMAIL);
      if (st.platform === 'web') {
        res.writeHead(302, { Location: `${PUBLIC_BASE_URL}/?admin_token=${encodeURIComponent(token)}&admin_exp=${expiresAt}` });
        return res.end();
      }
      const deepLink = `bagzadeh://admin-auth?token=${encodeURIComponent(token)}&exp=${expiresAt}`;
      return htmlPage(200, 'ورود موفق مدیر', `
        <h2 style="color:#2a9d8f">ورود مدیر با Google تأیید شد ✓</h2>
        <p>ایمیل تأییدشده: <b>${ADMIN_ALLOWED_EMAIL}</b></p>
        <a href="${deepLink}" style="display:inline-block;margin:10px 0 14px;background:#0e7c7b;color:#fff;text-decoration:none;border-radius:10px;padding:11px 22px;font-size:14px;font-weight:bold">بازگشت خودکار به برنامه</a>
        <p style="font-size:12px;color:#666">در صورت بازنگشتن خودکار، این کد نشست را کپی کرده و در برنامه وارد کنید:</p>
        <input id="tok" value="${token}" readonly style="width:100%;box-sizing:border-box;padding:10px;border:1px solid #ccc;border-radius:8px;direction:ltr;text-align:center;font-family:monospace">
        <button onclick="navigator.clipboard.writeText(document.getElementById('tok').value);this.textContent='کپی شد ✓'" style="margin-top:12px;background:#1d3557;color:#fff;border:0;border-radius:10px;padding:10px 22px;font-size:14px;cursor:pointer">کپی کد ورود</button>
      `);
    } catch (_) {
      return htmlPage(500, 'خطای سرور', '<h2>خطا در تأیید ورود با Google</h2><p>لطفاً چند لحظه بعد دوباره تلاش کنید.</p>');
    }
  }

  // ===== متادیتای نسخهٔ اپ (آینهٔ رسمی و کش‌شده روی VPS برای کارکرد بدون VPN در ایران) =====
  if ((url.pathname === '/appmeta/version.json' || url.pathname === '/api/appmeta/version.json') &&
      (req.method === 'GET' || req.method === 'HEAD')) {
    const body = await getAppMetaVersionJson();
    if (!body) {
      return sendJson(res, 503, { error: 'meta_unavailable' });
    }
    const etag = `"meta-${crypto.createHash('sha1').update(body).digest('hex').slice(0, 12)}"`;
    if (req.headers['if-none-match'] === etag) {
      res.writeHead(304, { ETag: etag, 'Cache-Control': 'no-cache, must-revalidate' });
      return res.end();
    }
    res.writeHead(200, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-cache, must-revalidate',
      ETag: etag,
    });
    return req.method === 'HEAD' ? res.end() : res.end(body);
  }

  // ===== درخت خانوادگی کش‌شده (پشتیبانی از چک نسخه فوق‌سبک + 304 + HEAD) =====
  if (url.pathname === '/api/tree/version' && (req.method === 'GET' || req.method === 'HEAD')) {
    if (!treeCache.t && !treeFetching) refreshTree('on-demand').catch(() => {});
    const etag = treeCache.v ? `"tree-${treeCache.v}-${treeCache.t ? treeCache.t.length : 0}"` : '';
    const body = JSON.stringify({
      ok: !!treeCache.t,
      v: treeCache.v || 0,
      etag,
      size: treeCache.t ? treeCache.t.length : 0,
      fetched_at: treeCache.fetchedAt || 0,
    });
    res.writeHead(200, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'public, max-age=60',
      ...(etag ? { ETag: etag } : {}),
    });
    return req.method === 'HEAD' ? res.end() : res.end(body);
  }

  if (url.pathname === '/api/tree/delta' && (req.method === 'GET' || req.method === 'HEAD')) {
    if (!treeCache.t && !treeFetching) refreshTree('on-demand').catch(() => {});
    const clientV = Number(url.searchParams.get('since') || url.searchParams.get('v') || 0);
    const out = buildDeltaSince(clientV);
    const body = JSON.stringify(out);
    res.writeHead(200, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-cache, no-store, must-revalidate',
    });
    return req.method === 'HEAD' ? res.end() : res.end(body);
  }

  if (url.pathname === '/api/tree/chunk' && req.method === 'GET') {
    if (!treeCache.t) {
      if (!treeFetching) refreshTree('on-demand').catch(() => {});
      return sendJson(res, 503, { ok: false, error: 'server_cache_empty' });
    }
    const buf = getTreeBytes();
    let offset = Number(url.searchParams.get('offset') || 0);
    if (!Number.isFinite(offset) || offset < 0) offset = 0;
    offset = Math.min(Math.floor(offset), buf.length);
    let len = Number(url.searchParams.get('len') || 65536);
    if (!Number.isFinite(len) || len <= 0) len = 65536;
    len = Math.min(Math.floor(len), 262144);
    const slice = buf.subarray(offset, Math.min(buf.length, offset + len));
    const next = offset + slice.length;
    return sendJson(res, 200, {
      ok: true,
      v: treeCache.v,
      offset,
      next,
      total: buf.length,
      done: next >= buf.length,
      data: slice.toString('base64'),
    });
  }

  if (url.pathname === '/api/sorani/corrections' && req.method === 'GET') {
    try {
      const corrections = {};
      if (pool) {
        await ensureAuthTables();
        const r = await pool.query('SELECT word, correction FROM word_corrections LIMIT 10000');
        for (const row of r.rows) corrections[String(row.word)] = String(row.correction);
      }
      return sendJson(res, 200, { ok: true, corrections });
    } catch (_) {
      return sendJson(res, 200, { ok: true, corrections: {} });
    }
  }

  if (url.pathname === '/api/admin/sorani/correct' && req.method === 'POST') {
    if (!checkIpRate('sorani_correct', req, 60)) return sendJson(res, 429, { ok: false, error: 'rate_limited' });
    try {
      const b = await readJsonBody(req);
      if (!isAdminAuthorized(req, b.token)) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
      const uid = await sessionUidFromReq(req, url).catch(() => '');
      const word = String(b.word || '').trim().slice(0, 80);
      const correction = String(b.correction || '').trim().slice(0, 80);
      if (!word || !correction) return sendJson(res, 400, { ok: false, error: 'bad_request' });
      if (pool) {
        await ensureAuthTables();
        await pool.query(
          `INSERT INTO word_corrections(word, correction, updated_by, updated_ms)
           VALUES($1,$2,$3,$4)
           ON CONFLICT (word) DO UPDATE SET correction = EXCLUDED.correction,
             updated_by = EXCLUDED.updated_by, updated_ms = EXCLUDED.updated_ms`,
          [word, correction, uid || '', Date.now()]);
      }
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/admin/sorani/delete' && req.method === 'POST') {
    if (!checkIpRate('sorani_delete', req, 60)) return sendJson(res, 429, { ok: false, error: 'rate_limited' });
    try {
      const b = await readJsonBody(req);
      if (!isAdminAuthorized(req, b.token)) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
      const word = String(b.word || '').trim().slice(0, 80);
      if (!word) return sendJson(res, 400, { ok: false, error: 'bad_request' });
      if (pool) {
        await ensureAuthTables();
        await pool.query('DELETE FROM word_corrections WHERE word = $1', [word]);
      }
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/tree' && (req.method === 'GET' || req.method === 'HEAD')) {
    if (!treeCache.t && !treeFetching) refreshTree('on-demand').catch(() => {});
    const clientV = Number(url.searchParams.get('v') || 0);
    const etag = treeCache.v ? `"tree-${treeCache.v}-${treeCache.t ? treeCache.t.length : 0}"` : '';
    if (treeCache.t && etag && req.headers['if-none-match'] === etag) {
      res.writeHead(304, { ETag: etag, 'Cache-Control': 'public, max-age=120' });
      return res.end();
    }
    if (treeCache.t && clientV > 0 && clientV === Number(treeCache.v)) {
      const body = JSON.stringify({
        ok: true,
        unchanged: true,
        v: treeCache.v,
        etag,
        fetched_at: treeCache.fetchedAt,
      });
      res.writeHead(200, {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'public, max-age=120',
        ...(etag ? { ETag: etag } : {}),
      });
      return req.method === 'HEAD' ? res.end() : res.end(body);
    }
    if (etag) res.setHeader('ETag', etag);
    res.setHeader('Cache-Control', 'public, max-age=120');
    if (req.method === 'HEAD') {
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
      return res.end();
    }
    return sendJson(res, 200, {
      ok: !!treeCache.t,
      v: treeCache.v,
      etag,
      t: treeCache.t,
      fetched_at: treeCache.fetchedAt,
      age_ms: treeCache.fetchedAt ? Date.now() - treeCache.fetchedAt : -1,
      error: treeCache.lastError || undefined,
    });
  }

  // ===== دک‌لینک ربات تلگرام: /auth/telegram?token=... =====
  // کاربر از تلگرام روی لینک می‌زند → سرور توکن را validate می‌کند،
  // کوکی نشست برقرار می‌کند و به صفحه‌ی اصلی برنامه redirect می‌کند.
  if (url.pathname === '/auth/telegram' && (req.method === 'GET' || req.method === 'HEAD')) {
    const token = String(url.searchParams.get('token') || '').trim();
    if (!token) {
      res.writeHead(302, { Location: `${PUBLIC_BASE_URL}/?telegram=no_token` });
      return res.end();
    }
    const sv = await validateUserSession(token, '');
    if (!sv.ok) {
      res.writeHead(302, { Location: `${PUBLIC_BASE_URL}/?telegram=invalid` });
      return res.end();
    }
    setSessionCookie(res, req, sv.user_id, token);
    console.log(`[telegram-deeplink] session set for uid=${sv.user_id}`);
    res.writeHead(302, { Location: `${PUBLIC_BASE_URL}/` });
    return res.end();
  }

  if (url.pathname === '/api/tree/config' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      if (!TREE_SECRET || String(b.token || '') !== TREE_SECRET) {
        return sendJson(res, 403, { error: 'bad_token' });
      }
      const f = String(b.f || ''), p = String(b.p || ''), c = String(b.c || '');
      if (!f || !c) return sendJson(res, 400, { error: 'bad_config' });
      // config تکراری از کلاینت‌ها refresh کامل (fetch از Family Echo) نمی‌خواهد
      const sameCfg = treeCfg && treeCfg.f === f && treeCfg.p === p && treeCfg.c === c;
      treeCfg = { f, p, c };
      await saveTreeCache();
      if (!sameCfg) refreshTree('config').catch(() => {});
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 500, { error: 'bad_request' });
    }
  }

  // ===== مدیریت سرورمحور کدهای دعوت یک‌بارمصرف و قابل ابطال =====
  if (url.pathname === '/api/invites/issue' && req.method === 'POST') {
    if (!checkIpRate('inv_issue', req, 30)) return sendJson(res, 429, { ok: false, error: 'rate_limited' });
    try {
      const b = await readJsonBody(req);
      const personId = String(b.person_id || '').trim().slice(0, 64);
      const creatorId = String(b.creator_id || reqUserId(req, url) || 'ADMIN').trim().slice(0, 64);
      if (!personId) return sendJson(res, 400, { ok: false, error: 'missing_person_id' });
      const blockedIssue = loginBlockedReasonServer(personId);
      if (blockedIssue) return sendJson(res, 403, { ok: false, error: blockedIssue });
      const rawCode = String(b.code || '').trim().toUpperCase();
      const code = rawCode || `BGB-${personId}-${creatorId}-${crypto.randomBytes(4).toString('hex').toUpperCase()}`;
      const codeHash = hashToken(code);
      const now = Date.now();
      const ttlDays = Math.max(1, Math.min(7, Number(b.valid_days) || 2));
      const expiresMs = Number(b.expires_ms) > now ? Math.min(Number(b.expires_ms), now + 7 * 86400000) : now + ttlDays * 86400000;
      const prefix = code.split('-').slice(0, 2).join('-').slice(0, 24);
      // کد قبلاً صادرشده نباید دوباره به‌عنوان کد تازه برگردد:
      // اگر همان کد مصرف/ابطال/منقضی شده باشد خطای مشخص می‌دهیم تا
      // کلاینت با نانس تازه کد جدید بسازد. کد فعالِ قبلی (استفاده‌نشده)
      // برای جلوگیری از صدورهای تکراری همان قبلی برمی‌گردد.
      const terminalError = (rec) => {
        if (!rec) return '';
        if (String(rec.person_id) !== personId) return 'code_conflict';
        if (rec.revoked) return 'revoked';
        if (Number(rec.used_ms) > 0) return 'already_used';
        if (Number(rec.expires_ms) > 0 && now > Number(rec.expires_ms)) return 'expired';
        return '';
      };
      if (pool) {
        await ensureAuthTables();
        const existing = await pool.query('SELECT * FROM invite_codes WHERE code_hash = $1 LIMIT 1', [codeHash]);
        if (existing.rows.length) {
          const rec = existing.rows[0];
          const termErr = terminalError(rec);
          if (termErr) return sendJson(res, 409, { ok: false, error: termErr, reused: true });
          return sendJson(res, 201, { ok: true, code, person_id: personId, creator_id: creatorId, expires_ms: Number(rec.expires_ms) || expiresMs });
        }
        await pool.query(
          `INSERT INTO invite_codes (code_hash, code_prefix, person_id, creator_id, created_ms, expires_ms, revoked)
           VALUES ($1,$2,$3,$4,$5,$6,FALSE)
           ON CONFLICT (code_hash) DO NOTHING`,
          [codeHash, prefix, personId, creatorId, now, expiresMs]
        );
      } else {
        const rec = localInviteCodes.get(codeHash);
        if (rec) {
          const termErr = terminalError(rec);
          if (termErr) return sendJson(res, 409, { ok: false, error: termErr, reused: true });
          return sendJson(res, 201, { ok: true, code, person_id: personId, creator_id: creatorId, expires_ms: Number(rec.expires_ms) || expiresMs });
        }
        localInviteCodes.set(codeHash, { code_hash: codeHash, code_prefix: prefix, person_id: personId, creator_id: creatorId, created_ms: now, expires_ms: expiresMs, used_by: '', used_device: '', used_ms: 0, revoked: false, revoked_ms: 0 });
      }
      return sendJson(res, 201, { ok: true, code, person_id: personId, creator_id: creatorId, expires_ms: expiresMs });    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/invites/redeem' && req.method === 'POST') {
    if (!checkIpRate('inv_redeem', req, 10)) return sendJson(res, 429, { ok: false, error: 'rate_limited' });
    try {
      const b = await readJsonBody(req);
      const code = String(b.code || '').trim().toUpperCase();
      const deviceId = String(b.device_id || '').trim().slice(0, 96);
      const deviceLabel = String(b.device_label || '').trim().slice(0, 120);
      const deviceModelR = String(b.device_model || '').trim().slice(0, 120);
      const deviceSerialR = String(b.device_serial || '').trim().slice(0, 96);
      const deviceKeyR = deriveDeviceKey({ deviceId, deviceLabel, deviceModel: deviceModelR, deviceSerial: deviceSerialR, deviceKey: String(b.device_key || '') });
      if (!code) return sendJson(res, 400, { ok: false, error: 'missing_code' });
      const blkRedeem = await findBlockedDevice({ key: deviceKeyR, du: deviceId, serial: deviceSerialR, model: deviceModelR });
      if (blkRedeem) return sendJson(res, 403, { ok: false, error: 'device_blocked', message: 'این دستگاه توسط مدیر مسدود شده است و امکان ورود به هیچ حسابی از این دستگاه وجود ندارد.' });
      const codeHash = hashToken(code);
      const now = Date.now();
      let row = null;
      if (pool) {
        await ensureAuthTables();
        const cur = await pool.query('SELECT * FROM invite_codes WHERE code_hash = $1 LIMIT 1', [codeHash]);
        if (!cur.rows.length) return sendJson(res, 404, { ok: false, error: 'not_found' });
        const rec = cur.rows[0];
        if (rec.revoked) return sendJson(res, 403, { ok: false, error: 'revoked' });
        if (Number(rec.used_ms) > 0) return sendJson(res, 409, { ok: false, error: 'already_used' });
        if (Number(rec.expires_ms) > 0 && now > Number(rec.expires_ms)) return sendJson(res, 410, { ok: false, error: 'expired' });
        const blockedPool = loginBlockedReasonServer(rec.person_id);
        if (blockedPool) {
          await pool.query('UPDATE invite_codes SET revoked = TRUE, revoked_ms = $2 WHERE code_hash = $1', [codeHash, now]);
          return sendJson(res, 403, { ok: false, error: blockedPool });
        }
        const upd = await pool.query(
          `UPDATE invite_codes SET used_by = person_id, used_device = $2, used_ms = $3
           WHERE code_hash = $1 AND used_ms = 0 AND revoked = FALSE
           RETURNING *`,
          [codeHash, deviceId, now]
        );
        if (!upd.rows.length) return sendJson(res, 409, { ok: false, error: 'already_used' });
        row = upd.rows[0];
      } else {
        const rec = localInviteCodes.get(codeHash);
        if (!rec) return sendJson(res, 404, { ok: false, error: 'not_found' });
        if (rec.revoked) return sendJson(res, 403, { ok: false, error: 'revoked' });
        if (rec.used_ms > 0) return sendJson(res, 409, { ok: false, error: 'already_used' });
        if (rec.expires_ms > 0 && now > rec.expires_ms) return sendJson(res, 410, { ok: false, error: 'expired' });
        const blockedLocal = loginBlockedReasonServer(rec.person_id);
        if (blockedLocal) {
          rec.revoked = true; rec.revoked_ms = now;
          return sendJson(res, 403, { ok: false, error: blockedLocal });
        }
        rec.used_by = rec.person_id; rec.used_device = deviceId; rec.used_ms = now;
        row = rec;
      }
      const sess = await issueUserSession({
        userId: row.person_id,
        deviceId,
        deviceLabel,
        entryMethod: 'invite_code',
        ip: getClientIp(req),
        deviceKey: deviceKeyR,
        deviceModel: deviceModelR,
        deviceSerial: deviceSerialR,
      });
      setSessionCookie(res, req, row.person_id, sess.token);
      return sendJson(res, 200, {
        ok: true,
        person_id: row.person_id,
        creator_id: row.creator_id,
        token: sess.token,
        expires_ms: sess.expires_ms,
      });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  // ===== اعتماد/بلاک دستگاه: «خودم هستم» و «من نبودم» =====
  if (url.pathname === '/api/me/devices/trust' && req.method === 'POST') {
    if (!checkIpRate('dev_trust', req, 30)) return sendJson(res, 429, { ok: false, error: 'rate_limited' });
    try {
      const b = await readJsonBody(req);
      const uid = await sessionUidFromReq(req, url);
      if (!uid) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
      const model = String(b.model || b.device_model || '').trim().slice(0, 120);
      const serial = String(b.serial || b.device_serial || '').trim().slice(0, 96);
      const key = deriveDeviceKey({ deviceId: String(b.du || b.device_id || ''), deviceLabel: String(b.device_label || ''), deviceModel: model, deviceSerial: serial, deviceKey: String(b.device_key || '') });
      if (!key) return sendJson(res, 400, { ok: false, error: 'missing_device' });
      if (pool) {
        await ensureAuthTables();
        await pool.query(
          `INSERT INTO trusted_devices (user_id, device_key, model, serial, created_ms)
           VALUES ($1,$2,$3,$4,$5) ON CONFLICT (user_id, device_key) DO NOTHING`,
          [uid, key, model, serial, Date.now()]
        );
      } else {
        localTrustedDevices.set(uid + '|' + key, { user_id: uid, device_key: key, model, serial, created_ms: Date.now() });
      }
      return sendJson(res, 200, { ok: true, device_key: key });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/me/devices/report-suspect' && req.method === 'POST') {
    if (!checkIpRate('dev_report', req, 20)) return sendJson(res, 429, { ok: false, error: 'rate_limited' });
    try {
      const b = await readJsonBody(req);
      const uid = await sessionUidFromReq(req, url);
      if (!uid) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
      const model = String(b.model || b.device_model || '').trim().slice(0, 120);
      const serial = String(b.serial || b.device_serial || '').trim().slice(0, 96);
      const du = String(b.du || b.device_id || '').trim().slice(0, 96);
      const key = deriveDeviceKey({ deviceId: du, deviceLabel: String(b.device_label || ''), deviceModel: model, deviceSerial: serial, deviceKey: String(b.device_key || '') });
      if (!key) return sendJson(res, 400, { ok: false, error: 'missing_device' });
      await upsertBlockedDevice({ key, du, model, serial, userId: uid, reason: 'reported_by_owner', blockedBy: uid });
      const revokedCount = await revokeSessionsForDevice({ key, du });
      return sendJson(res, 200, { ok: true, device_key: key, revoked_sessions: revokedCount });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/admin/devices/blocked' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      if (!isAdminAuthorized(req, b.token)) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
      const q = String(b.q || '').trim().toLowerCase();
      let rows = [];
      if (pool) {
        await ensureAuthTables();
        const r = await pool.query('SELECT * FROM blocked_devices ORDER BY created_ms DESC LIMIT 500');
        rows = r.rows;
      } else {
        rows = Array.from(localBlockedDevices.values());
      }
      if (q) {
        rows = rows.filter((r) => [r.device_key, r.device_du, r.model, r.serial, r.user_id, r.reason, r.blocked_by]
          .some((x) => String(x || '').toLowerCase().includes(q)));
      }
      return sendJson(res, 200, { ok: true, devices: rows });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/admin/devices/block' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      if (!isAdminAuthorized(req, b.token)) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
      const model = String(b.model || b.device_model || '').trim().slice(0, 120);
      const serial = String(b.serial || b.device_serial || '').trim().slice(0, 96);
      const du = String(b.du || b.device_id || '').trim().slice(0, 96);
      const key = deriveDeviceKey({ deviceId: du, deviceLabel: String(b.device_label || ''), deviceModel: model, deviceSerial: serial, deviceKey: String(b.device_key || '') });
      if (!key) return sendJson(res, 400, { ok: false, error: 'missing_device' });
      await upsertBlockedDevice({ key, du, model, serial, userId: String(b.user_id || ''), reason: String(b.reason || 'admin_block'), blockedBy: 'admin' });
      const revokedCount = await revokeSessionsForDevice({ key, du });
      return sendJson(res, 200, { ok: true, device_key: key, revoked_sessions: revokedCount });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/admin/devices/unblock' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      if (!isAdminAuthorized(req, b.token)) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
      const key = String(b.device_key || '').trim();
      if (!key) return sendJson(res, 400, { ok: false, error: 'missing_device_key' });
      if (pool) {
        await ensureAuthTables();
        await pool.query('DELETE FROM blocked_devices WHERE device_key = $1', [key]);
      } else {
        localBlockedDevices.delete(key);
      }
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  // ===== ورود با تلگرام: بررسی شماره در شجره‌نامه + عضویت طایفه =====
  // ربات فقط شماره را به برنامه برمی‌گرداند و برنامه پس از مقایسهٔ دو
  // شماره، شماره را اینجا می‌فرستد. سرور دو بررسی انجام می‌دهد:
  // ۱) شماره در شجره‌نامه هست؟  ۲) شخص از فرزندان پدری طایفهٔ میر محمد خان است؟
  // صدور نشست فقط در صورت برقراربودن هر دو شرط انجام می‌شود.
  if (url.pathname === '/api/auth/telegram/link' && req.method === 'POST') {
    if (!checkIpRate('tg_link_set', req, 30)) return sendJson(res, 429, { ok: false, error: 'rate_limited' });
    try {
      if (!TG_LINK_SECRET || TG_LINK_SECRET.startsWith('__') || String(req.headers['x-tg-link-secret'] || '') !== TG_LINK_SECRET) {
        return sendJson(res, 403, { ok: false, error: 'forbidden' });
      }
      const b = await readJsonBody(req);
      const cb = String(b.cb || '').trim();
      const phone = normalizePhoneDigitsServer(b.phone || '');
      if (!/^tg_(cb|wb)_[0-9a-f]{24}$/.test(cb) || !phone) {
        return sendJson(res, 400, { ok: false, error: 'bad_link' });
      }
      purgeTgLinks();
      tgLinkByCb.set(cb, { phone, ts: Date.now() });
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/auth/telegram/link' && req.method === 'GET') {
    if (!checkIpRate('tg_link_get', req, 180)) return sendJson(res, 429, { ok: false, error: 'rate_limited' });
    try {
      const cb = String(url.searchParams.get('cb') || '').trim();
      if (!/^tg_(cb|wb)_[0-9a-f]{24}$/.test(cb)) {
        return sendJson(res, 404, { ok: false, error: 'not_found' });
      }
      purgeTgLinks();
      const entry = tgLinkByCb.get(cb);
      if (!entry) return sendJson(res, 404, { ok: false, error: 'not_found' });
      return sendJson(res, 200, { ok: true, phone: entry.phone });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/auth/telegram/verify' && req.method === 'POST') {
    if (!checkIpRate('tg_verify', req, 10)) return sendJson(res, 429, { ok: false, error: 'rate_limited' });
    try {
      const b = await readJsonBody(req);
      const phone = normalizePhoneDigitsServer(b.phone || '');
      const deviceId = String(b.device_id || '').trim().slice(0, 96);
      const deviceLabel = String(b.device_label || '').trim().slice(0, 120);
      const deviceModel = String(b.device_model || '').trim().slice(0, 120);
      const deviceSerial = String(b.device_serial || '').trim().slice(0, 96);
      const deviceKey = deriveDeviceKey({ deviceId, deviceLabel, deviceModel, deviceSerial, deviceKey: String(b.device_key || '') });
      if (!phone) return sendJson(res, 400, { ok: false, error: 'missing_phone' });

      // جستجوی شماره در شجره‌نامه: در داده‌های parsed، شماره با key 'u'
      // ذخیره می‌شود (همان‌نحوی که family_echo.dart parseScript استفاده می‌کند).
      // هر دو سمت قبل از مقایسه به فرم بین‌المللی (98…/964…) نرمال می‌شوند.
      let matchedPersonId = '';
      for (const [pid, rec] of treeParsed.entries()) {
        const mob = normalizePhoneDigitsServer(rec['u'] || '');
        if (mob && mob === phone) {
          matchedPersonId = pid;
          break;
        }
      }
      if (!matchedPersonId) {
        return sendJson(res, 200, {
          ok: false,
          matched: false,
          in_clan: false,
          error: 'phone_not_found',
          message: 'شما جزو طایفهٔ میرمحمد خان نیستید و حق ورود ندارید. اگر از اعضای این طایفه هستید و شماره‌تان در شجره‌نامه ثبت نشده است، شماره‌تان را به مدیر شجره‌نامه بدهید تا در سیستم ثبت شود.',
        });
      }

      if (!isMirMohammadClanServer(matchedPersonId)) {
        return sendJson(res, 200, {
          ok: false,
          matched: true,
          in_clan: false,
          error: 'not_in_clan',
          message: 'شما جزو طایفهٔ میرمحمد خان نیستید و حق ورود به این برنامه را ندارید. این برنامه خصوصی است و فقط برای اعضای این طایفه است.',
        });
      }

      const blocked = loginBlockedReasonServer(matchedPersonId);
      if (blocked) return sendJson(res, 403, { ok: false, matched: true, in_clan: true, error: blocked });

      const blkDev = await findBlockedDevice({ key: deviceKey, du: deviceId, serial: deviceSerial, model: deviceModel });
      if (blkDev) {
        return sendJson(res, 403, { ok: false, matched: true, in_clan: true, error: 'device_blocked', message: 'این دستگاه توسط مدیر مسدود شده است و امکان ورود به هیچ حسابی از این دستگاه وجود ندارد.' });
      }
      const sess = await issueUserSession({
        userId: matchedPersonId,
        deviceId,
        deviceLabel,
        entryMethod: 'telegram_bot',
        ip: getClientIp(req),
        deviceKey,
        deviceModel,
        deviceSerial,
      });
      const cred = await issueDeviceCredential({ userId: matchedPersonId, deviceId });
      return sendJson(res, 200, {
        ok: true,
        matched: true,
        in_clan: true,
        person_id: matchedPersonId,
        token: sess.token,
        expires_ms: sess.expires_ms,
        device_credential: cred.credential,
        device_credential_expires_ms: cred.expires_ms,
      });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/auth/session' && req.method === 'POST') {
    if (!checkIpRate('auth_sess', req, 15)) return sendJson(res, 429, { ok: false, error: 'rate_limited' });
    try {
      const b = await readJsonBody(req);
      const bodyUid = String(b.user_id || '').trim().slice(0, 64);
      const hdrUid = String(reqUserId(req, url) || '').trim().slice(0, 64);
      const presentedCred = String(b.device_credential || '').trim();
      const sessDeviceModel = String(b.device_model || '').trim().slice(0, 120);
      const sessDeviceSerial = String(b.device_serial || '').trim().slice(0, 96);
      const sessDeviceKey = deriveDeviceKey({ deviceId: String(b.device_id || ''), deviceLabel: String(b.device_label || ''), deviceModel: sessDeviceModel, deviceSerial: sessDeviceSerial, deviceKey: String(b.device_key || '') });
      const deviceBlockedNow = () => findBlockedDevice({ key: sessDeviceKey, du: String(b.device_id || ''), serial: sessDeviceSerial, model: sessDeviceModel });
      // مسیر اثبات‌محور ۱: اعتبارنامهٔ دستگاه — بازیابی نشست پس از انقضا/پاک‌شدن توکن.
      // اعتبارنامه پس از مصرف می‌چرخد (حملهٔ بازپخش بی‌اثر می‌شود).
      if (presentedCred) {
        const expectation = bodyUid || hdrUid;
        const cv = await validateDeviceCredential(presentedCred, expectation);
        if (!cv.ok) {
          if (SESSION_ISSUE_REQUIRE_PROOF) return sendJson(res, 401, { ok: false, error: cv.error });
          console.log(`[device-credential] invalid presented error=${cv.error} require_proof=false`);
        } else {
          const uid = cv.user_id;
          const blockedCred = loginBlockedReasonServer(uid);
          if (blockedCred) return sendJson(res, 403, { ok: false, error: blockedCred });
          if (await deviceBlockedNow()) return sendJson(res, 403, { ok: false, error: 'device_blocked', message: 'این دستگاه توسط مدیر مسدود شده است و امکان ورود ندارد.' });
          await revokeDeviceCredential(cv.cred_hash);
          const sess = await issueUserSession({
            userId: uid,
            deviceId: String(b.device_id || ''),
            deviceLabel: String(b.device_label || ''),
            deviceKey: sessDeviceKey,
            deviceModel: sessDeviceModel,
            deviceSerial: sessDeviceSerial,
            entryMethod: String(b.entry_method || 'device_credential'),
            ip: getClientIp(req),
          });
          const cred = await issueDeviceCredential({ userId: uid, deviceId: String(b.device_id || '') });
          setSessionCookie(res, req, sess.user_id, sess.token);
          console.log(`[device-credential] exchange ok uid=${uid}`);
          return sendJson(res, 201, { ok: true, user_id: sess.user_id, token: sess.token, expires_ms: sess.expires_ms, device_credential: cred.credential, device_credential_expires_ms: cred.expires_ms, proof: 'device_credential' });
        }
      }
      // مسیر اثبات‌محور ۲: نشست معتبر موجود — چرخش توکن و صدور اعتبارنامهٔ دستگاه (مهاجرت نصب‌های فعلی).
      const existingTok = extractSessionToken(req);
      const uidForToken = bodyUid || hdrUid;
      if (existingTok) {
        const sv = await validateUserSession(existingTok, uidForToken);
        if (sv.ok) {
          const uid = sv.user_id;
          const blockedTok = loginBlockedReasonServer(uid);
          if (blockedTok) return sendJson(res, 403, { ok: false, error: blockedTok });
          if (await deviceBlockedNow()) return sendJson(res, 403, { ok: false, error: 'device_blocked', message: 'این دستگاه توسط مدیر مسدود شده است و امکان ورود ندارد.' });
          const sess = await issueUserSession({
            userId: uid,
            deviceId: String(b.device_id || ''),
            deviceLabel: String(b.device_label || ''),
            deviceKey: sessDeviceKey,
            deviceModel: sessDeviceModel,
            deviceSerial: sessDeviceSerial,
            entryMethod: String(b.entry_method || 'session_rotation'),
            ip: getClientIp(req),
          });
          const cred = await issueDeviceCredential({ userId: uid, deviceId: String(b.device_id || '') });
          setSessionCookie(res, req, sess.user_id, sess.token);
          console.log(`[device-credential] bootstrap via session uid=${uid}`);
          return sendJson(res, 201, { ok: true, user_id: sess.user_id, token: sess.token, expires_ms: sess.expires_ms, device_credential: cred.credential, device_credential_expires_ms: cred.expires_ms, proof: 'session_token' });
        }
        if (SESSION_ISSUE_REQUIRE_PROOF) return sendJson(res, 401, { ok: false, error: sv.error });
        // در حالت گذار: توکن نامعتبر/منقضی به مسیر legacy می‌افتد تا کاربر قفل نشود.
      }
      // بدون اثبات: فقط در حالت گذار (مشاهده‌ای) پذیرفته و شمارش می‌شود.
      const uid = bodyUid || hdrUid;
      if (!uid) return sendJson(res, 400, { ok: false, error: 'missing_uid' });
      if (SESSION_ISSUE_REQUIRE_PROOF) return sendJson(res, 401, { ok: false, error: 'proof_required' });
      const blockedSess = loginBlockedReasonServer(uid);
      if (blockedSess) return sendJson(res, 403, { ok: false, error: blockedSess });
      if (await deviceBlockedNow()) return sendJson(res, 403, { ok: false, error: 'device_blocked', message: 'این دستگاه توسط مدیر مسدود شده است و امکان ورود ندارد.' });
      legacySessionIssues++;
      console.log(`[legacy-session-issue] uid=${uid} entry=${String(b.entry_method || 'verified_identity').slice(0, 32)} total=${legacySessionIssues} require_proof=false`);
      const sess = await issueUserSession({
        userId: uid,
        deviceId: String(b.device_id || ''),
        deviceLabel: String(b.device_label || ''),
        entryMethod: String(b.entry_method || 'verified_identity'),
        ip: getClientIp(req),
      });
      setSessionCookie(res, req, sess.user_id, sess.token);
      return sendJson(res, 201, { ok: true, user_id: sess.user_id, token: sess.token, expires_ms: sess.expires_ms, proof: 'none_legacy' });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/auth/session/check' && req.method === 'GET') {
    const uid = reqUserId(req, url);
    const tok = extractSessionToken(req, url);
    if (!tok) return sendJson(res, 401, { ok: false, error: 'missing_token' });
    const sv = await validateUserSession(tok, uid);
    if (!sv.ok) return sendJson(res, 401, { ok: false, error: sv.error });
    setSessionCookie(res, req, sv.user_id, tok);
    return sendJson(res, 200, { ok: true, user_id: sv.user_id });
  }

  if (url.pathname === '/api/ws-ticket' && req.method === 'POST') {
    if (!checkIpRate('ws_ticket', req, 30)) return sendJson(res, 429, { ok: false, error: 'rate_limited' });
    const uid = reqUserId(req, url);
    const tok = extractSessionToken(req); // فقط هدر/کوکی — هرگز از URL
    if (!tok || !uid) return sendJson(res, 401, { ok: false, error: 'missing_token' });
    const sv = await validateUserSession(tok, uid);
    if (!sv.ok) return sendJson(res, 401, { ok: false, error: sv.error });
    const ticket = crypto.randomBytes(24).toString('hex');
    wsTickets.set(ticket, { uid: sv.user_id, exp: Date.now() + WS_TICKET_TTL_MS });
    return sendJson(res, 200, { ok: true, ticket, expires_in: WS_TICKET_TTL_MS / 1000 });
  }

  if (url.pathname === '/api/auth/logout' && req.method === 'POST') {
    const tok = extractSessionToken(req, url);
    if (tok) {
      const h = hashToken(tok);
      const now = Date.now();
      if (pool) {
        await ensureAuthTables();
        await pool.query('UPDATE user_sessions SET revoked = TRUE, revoked_ms = $2, revoked_reason = $3 WHERE token_hash = $1', [h, now, 'user_logout']);
      } else if (localUserSessions.has(h)) {
        const lr = localUserSessions.get(h); lr.revoked = true; lr.revoked_ms = now;
      }
      userSessionCache.delete(h);
    }
    try {
      const lb = await readJsonBody(req).catch(() => null);
      const credRaw = lb ? String(lb.device_credential || '').trim() : '';
      if (credRaw) await revokeDeviceCredential(hashToken(credRaw));
    } catch (_) {}
    clearSessionCookie(res, req);
    return sendJson(res, 200, { ok: true });
  }

  if (url.pathname === '/api/admin/invites' && req.method === 'GET') {
    if (!isAdminAuthorized(req)) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
    if (pool) {
      await ensureAuthTables();
      const r = await pool.query('SELECT code_hash, code_prefix, person_id, creator_id, created_ms, expires_ms, used_by, used_device, used_ms, revoked, revoked_ms FROM invite_codes ORDER BY created_ms DESC LIMIT 200');
      return sendJson(res, 200, { ok: true, invites: r.rows });
    }
    return sendJson(res, 200, { ok: true, invites: Array.from(localInviteCodes.values()) });
  }

  if (url.pathname === '/api/admin/invites/revoke' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      if (!isAdminAuthorized(req, b.token)) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
      const codeHash = String(b.code_hash || (b.code ? hashToken(String(b.code).trim().toUpperCase()) : '')).trim();
      if (!codeHash) return sendJson(res, 400, { ok: false, error: 'missing_code_hash' });
      const now = Date.now();
      if (pool) {
        await ensureAuthTables();
        await pool.query('UPDATE invite_codes SET revoked = TRUE, revoked_ms = $2 WHERE code_hash = $1', [codeHash, now]);
      } else if (localInviteCodes.has(codeHash)) {
        localInviteCodes.get(codeHash).revoked = true; localInviteCodes.get(codeHash).revoked_ms = now;
      }
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/my/sessions' && req.method === 'GET') {
    if (!authorized(req)) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
    const reqTok = extractSessionToken(req, url);
    let uid = reqUserId(req, url);
    if (reqTok) {
      const sv = await validateUserSession(reqTok, uid);
      if (!sv.ok) return sendJson(res, 401, { ok: false, error: sv.error || 'invalid_session' });
      uid = sv.userId;
    } else if (SESSION_ENFORCE_STRICT) {
      return sendJson(res, 401, { ok: false, error: 'session_required' });
    }
    if (!uid) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
    const curHash = reqTok ? hashToken(reqTok) : '';
    if (pool) {
      await ensureAuthTables();
      const r = await pool.query(
        'SELECT token_hash, user_id, device_id, device_label, entry_method, ip, created_ms, last_seen_ms, expires_ms, revoked, revoked_ms, revoked_reason, device_key, device_model, device_serial FROM user_sessions WHERE user_id = $1 ORDER BY last_seen_ms DESC LIMIT 50',
        [uid]
      );
      return sendJson(res, 200, { ok: true, current_hash: curHash, sessions: r.rows });
    }
    const list = Array.from(localUserSessions.values()).filter((s) => s.user_id === uid);
    return sendJson(res, 200, { ok: true, current_hash: curHash, sessions: list });
  }

  if (url.pathname === '/api/my/sessions/revoke' && req.method === 'POST') {
    if (!authorized(req)) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
    const reqTok = extractSessionToken(req, url);
    let uid = reqUserId(req, url);
    if (reqTok) {
      const sv = await validateUserSession(reqTok, uid);
      if (!sv.ok) return sendJson(res, 401, { ok: false, error: sv.error || 'invalid_session' });
      uid = sv.userId;
    } else if (SESSION_ENFORCE_STRICT) {
      return sendJson(res, 401, { ok: false, error: 'session_required' });
    }
    if (!uid) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
    try {
      const b = await readJsonBody(req);
      const tokenHash = String(b.token_hash || '').trim();
      if (!tokenHash) return sendJson(res, 400, { ok: false, error: 'missing_token_hash' });
      const now = Date.now();
      if (pool) {
        await ensureAuthTables();
        const rs = await pool.query(
          'UPDATE user_sessions SET revoked = TRUE, revoked_ms = $3, revoked_reason = $4 WHERE token_hash = $1 AND user_id = $2 RETURNING token_hash',
          [tokenHash, uid, now, 'user_revoke_device']
        );
        if (!rs.rowCount) return sendJson(res, 404, { ok: false, error: 'not_found' });
      } else if (localUserSessions.has(tokenHash) && localUserSessions.get(tokenHash).user_id === uid) {
        const lr = localUserSessions.get(tokenHash); lr.revoked = true; lr.revoked_ms = now; lr.revoked_reason = 'user_revoke_device';
      } else {
        return sendJson(res, 404, { ok: false, error: 'not_found' });
      }
      userSessionCache.delete(tokenHash);
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/admin/sessions' && req.method === 'GET') {
    if (!isAdminAuthorized(req)) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
    if (pool) {
      await ensureAuthTables();
      const r = await pool.query('SELECT token_hash, user_id, device_id, device_label, entry_method, ip, created_ms, last_seen_ms, expires_ms, revoked, revoked_ms, revoked_reason, device_key, device_model, device_serial FROM user_sessions ORDER BY created_ms DESC LIMIT 200');
      return sendJson(res, 200, { ok: true, strict_mode: SESSION_ENFORCE_STRICT, sessions: r.rows });
    }
    return sendJson(res, 200, { ok: true, strict_mode: SESSION_ENFORCE_STRICT, sessions: Array.from(localUserSessions.values()) });
  }

  if (url.pathname === '/api/admin/sessions/revoke' && req.method === 'POST') {
    try {
      const b = await readJsonBody(req);
      if (!isAdminAuthorized(req, b.token)) return sendJson(res, 401, { ok: false, error: 'unauthorized' });
      const tokenHash = String(b.token_hash || '').trim();
      const uid = String(b.user_id || '').trim();
      const reason = String(b.reason || 'admin_revoked').slice(0, 80);
      const now = Date.now();
      if (!tokenHash && !uid) return sendJson(res, 400, { ok: false, error: 'missing_target' });
      if (pool) {
        await ensureAuthTables();
        if (tokenHash) {
          await pool.query('UPDATE user_sessions SET revoked = TRUE, revoked_ms = $2, revoked_reason = $3 WHERE token_hash = $1', [tokenHash, now, reason]);
          userSessionCache.delete(tokenHash);
        } else {
          const rs = await pool.query('UPDATE user_sessions SET revoked = TRUE, revoked_ms = $2, revoked_reason = $3 WHERE user_id = $1 RETURNING token_hash', [uid, now, reason]);
          for (const rr of rs.rows) userSessionCache.delete(rr.token_hash);
        }
      }
      if (uid) sendToUser(uid, { op: 'session_revoked', uid, reason, t: now });
      return sendJson(res, 200, { ok: true });
    } catch (_) {
      return sendJson(res, 400, { ok: false, error: 'bad_request' });
    }
  }

  if (url.pathname === '/api/tree/refresh' && req.method === 'POST') {
    const hdrSecret = String(req.headers['x-tree-secret'] || '').trim();
    if (!isAdminAuthorized(req) && !(TREE_SECRET && hdrSecret === TREE_SECRET)) {
      return sendJson(res, 401, { ok: false, error: 'unauthorized' });
    }
    refreshTree('manual').catch(() => {});
    return sendJson(res, 202, { ok: true });
  }

  sendJson(res, 404, { error: 'not_found' });
});

// ===== WebSocket Gateway =====
const wss = new WebSocketServer({ server, path: '/ws', maxPayload: 512 * 1024 });

wss.on('connection', async (ws, req) => {
  const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  ws._uid = String(url.searchParams.get('uid') || '').slice(0, 64);
  const ticketUid = consumeWsTicket(url.searchParams.get('st'));
  if (ticketUid) {
    if (ws._uid && ticketUid !== ws._uid) {
      try { ws.close(4401, 'ticket_uid_mismatch'); } catch (_) {}
      return;
    }
    ws._uid = ticketUid; // هویت از بلیت می‌آید، نه از پارامتر uid
    ws._viaTicket = true;
  } else {
    // مسیر سازگاری: کلاینت‌های قدیمی توکن نشست را در st می‌فرستند.
    const wsTok = extractSessionToken(req, url);
    if (wsTok || SESSION_ENFORCE_STRICT) {
      const sv = await validateUserSession(wsTok, ws._uid);
      if (!sv.ok) {
        try { ws.close(4401, sv.error || 'unauthorized'); } catch (_) {}
        return;
      }
    } else {
      noteLegacyAuth('ws');
    }
  }
  ws._rooms = new Set();
  ws._alive = true;
  ws._fg = true;
  ws._rlWin = Date.now();
  ws._rlCount = 0;
  ws._confRoom = null;

  clients.add(ws);
  if (ws._uid) {
    const prev = onlineUsers.get(ws._uid) || 0;
    const hadFg = hasForegroundSocket(ws._uid, ws);
    onlineUsers.set(ws._uid, prev + 1);
    const now = Date.now();
    upsertPresence({ uid: ws._uid, online: true, seen: now, incOpen: prev === 0 }).catch(() => {});
    if (!hadFg) broadcastPresence(ws._uid, true, now);
    // ارسال لیست چت‌های شخصی کاربر هنگام اتصال
    listDmChannels(ws._uid).then((chs) => {
      if (chs.length && ws.readyState === WebSocket.OPEN) {
        try { ws.send(JSON.stringify({ op: 'dms', channels: chs })); } catch (_) {}
      }
    }).catch(() => {});
  }

  ws.on('pong', () => { ws._alive = true; });

  ws.on('message', async (buf) => {
    try {
    if (!checkRate(ws)) return;
    let j;
    try { j = JSON.parse(buf.toString('utf8')); } catch (_) { return; }
    const op = String(j.op || '');

    if (op === 'ping') {
      const ti = tehranTimeInfo();
      return ws.send(JSON.stringify({ op: 'pong', t: ti.utc_ms, tz: ti.tz, offset_min: ti.offset_min }));
    }
    if (op === 'sub' && Array.isArray(j.channels)) {
      for (const rawCh of j.channels.slice(0, 120)) {
        const ch = String(rawCh || '');
        if (!ch || !canAccessChannel(ws._uid, ch)) continue;
        subscribe(ws, ch);
      }
      return;
    }
    if (op === 'unsub' && Array.isArray(j.channels)) {
      for (const ch of j.channels) unsubscribe(ws, String(ch));
      return;
    }
    if (op === 'presence') {
      const uid = ws._uid || String(j.uid || '');
      if (!uid) return;
      const now = Date.now();
      const online = j.on === 1 || j.on === true;
      ws._fg = online;
      const effectiveOnline = online || hasForegroundSocket(uid, ws);
      const seenMs = now;
      await upsertPresence({
        uid, online: effectiveOnline, seen: seenMs, first: Number(j.first || 0),
        opens: Number(j.opens || j.oc || 0), incOpen: j.ev === 'open' || j.incOpen === true,
        device: String(j.dev || j.dv || ''),
        inv: String(j.inv || ''), em: String(j.em || ''), days: Array.isArray(j.days) ? j.days : null,
      });
      broadcastPresence(uid, effectiveOnline, seenMs);
      return;
    }
    if (op === 'typing') {
      const ch = String(j.ch || '');
      if (!ch || !canAccessChannel(ws._uid, ch)) return;
      broadcast(ch, { op: 'typing', ch, uid: ws._uid, name: String(j.name || ''), rec: !!j.rec, t: Date.now() }, ws);
      return;
    }
    if (op === 'read') {
      const ch = String(j.ch || '');
      const t = Number(j.t || Date.now());
      const seq = Number(j.seq || 0);
      if (!ch || !canAccessChannel(ws._uid, ch)) return;
      broadcast(ch, { op: 'read', ch, uid: ws._uid, t, seq }, ws);
      if (ws._uid) {
        saveReadCursor(ch, ws._uid, t, seq);
        sendToUser(ws._uid, { op: 'read_sync', ch, uid: ws._uid, t, seq }, ws);
      }
      return;
    }
    if (op === 'del') {
      const ch = String(j.ch || '');
      const id = String(j.id || '');
      if (!ch || !id || !canAccessChannel(ws._uid, ch)) return;
      try { await deleteMessage(ch, id); } catch (e) { console.error('[del]', e && e.message); }
      const delFrame = { op: 'del', ch, id, t: Date.now() };
      broadcast(ch, delFrame, null);
      deliverDmPeers(ch, delFrame);
      return;
    }

    // ===== سیگنالینگ تماس صوتی/تصویری یک‌به‌یک و قطع قطعی دوطرفه =====
    if (op === 'conf_end') {
      const rId = String(j.room || ws._confRoom || '').trim();
      broadcastCallEnded({
        room: rId,
        from: String(j.from || ws._confPeerId || ws._uid || ''),
        to: String(j.to || ''),
        name: String(j.name || ''),
        video: !!j.video,
        dur: Number(j.dur || 0),
        state: String(j.state || ''),
      });
      return;
    }
    if (op === 'call_invite' || op === 'call_ring' || op === 'call_accept' || op === 'call_reject' || op === 'call_end') {
      const to = String(j.to || '');
      const room = String(j.room || '');
      if (op === 'call_end' || op === 'call_reject') {
        broadcastCallEnded({
          room,
          from: String(ws._uid || j.from || ''),
          to,
          name: String(j.name || ''),
          video: !!j.video,
          dur: Number(j.dur || 0),
          state: op === 'call_reject' ? 'rejected' : String(j.state || ''),
        });
        if (op === 'call_reject' && to) {
          sendToUser(to, {
            op: 'call_reject',
            from: ws._uid,
            name: String(j.name || ''),
            room,
            video: !!j.video,
            mode: String(j.mode || 'call'),
            t: Date.now(),
          });
        }
        return;
      }
      if (!to) return;
      if (op === 'call_invite') {
        // مجوز گروهی تماس روی سرور اعمال می‌شود — مدیر همیشه مجاز است و می‌تواند به هرکس زنگ بزند
        const callCat = j.video ? 'call_vid' : 'call_aud';
        if (!policyAllows(callCat, ws._uid)) {
          try { ws.send(JSON.stringify({ op: 'error', code: 'call_not_allowed', cat: callCat })); } catch (_) {}
          return;
        }
      }
      sendToUser(to, {
        op,
        from: ws._uid,
        name: String(j.name || ''),
        room,
        video: !!j.video,
        mode: String(j.mode || 'call'),
        dur: Number(j.dur || 0),
        state: String(j.state || ''),
        t: Date.now(),
      });
      if (op === 'call_invite') {
        const caller = String(j.name || 'یکی از اعضا');
        const room = String(j.room || '');
        const vid = j.video ? '1' : '0';
        const callUrl = `/call?mode=dm&room=${encodeURIComponent(room)}&uid=${encodeURIComponent(to)}&peer=${encodeURIComponent(ws._uid || '')}&peerName=${encodeURIComponent(caller)}&video=${vid}`;
        dispatchWebPush({
          ch: 'call',
          senderUid: ws._uid,
          targetUids: [to],
          title: j.video ? `تماس تصویری ورودی` : `تماس صوتی ورودی`,
          body: `${caller} در حال تماس با شماست`,
          titleCkb: j.video ? 'پەیوەندییەکی وێنەیی هاتووە' : 'پەیوەندییەکی دەنگی هاتووە',
          bodyCkb: `${caller} لەگەڵت پەیوەندی دەکات`,
          tag: `bgb-call-${room || to}`,
          url: callUrl,
          callData: { room, peer: ws._uid || '', peerName: caller, video: vid },
          actions: [
            { action: 'accept', title: 'پاسخ' },
            { action: 'reject', title: 'رد تماس' },
          ],
        });
      }
      return;
    }

    // ===== سیگنالینگ کنفرانس صوتی/تصویری گروهی (WebRTC Mesh) =====
    if (op === 'conf_join') {
      const rId = String(j.room || 'general').slice(0, 80);
      const uId = String(j.uid || ws._uid || '').slice(0, 64);
      if (!uId) return;
      if (ws._confRoom && ws._confRoom !== rId) leaveConfRoom(ws);
      ws._confPeerId = uId;
      ws._confRoom = rId;
      let rm = confRooms.get(rId);
      if (!rm) { rm = new Map(); confRooms.set(rId, rm); }
      const peers = Array.from(rm.entries())
        .filter(([pid]) => pid !== uId)
        .map(([pid, p]) => ({ uid: pid, name: p.name, video: p.video }));
      rm.set(uId, { ws, name: String(j.name || uId), video: !!j.video, joinedAt: Date.now() });
      ws.send(JSON.stringify({ op: 'conf_peers', room: rId, peers }));
      const joined = JSON.stringify({ op: 'conf_joined', room: rId, uid: uId, name: String(j.name || uId), video: !!j.video });
      for (const [pid, p] of rm) {
        if (pid !== uId && p.ws.readyState === WebSocket.OPEN) {
          try { p.ws.send(joined); } catch (_) {}
        }
      }
      return;
    }
    if (op === 'conf_leave') {
      leaveConfRoom(ws);
      return;
    }
    if (op === 'conf_signal') {
      const rId = String(j.room || '');
      const to = String(j.to || '');
      const fromId = ws._confPeerId || String(j.from || ws._uid || '');
      const rm = confRooms.get(rId);
      if (!rm || !to) return;
      const target = rm.get(to);
      if (target && target.ws.readyState === WebSocket.OPEN) {
        target.ws.send(JSON.stringify({
          op: 'conf_signal', room: rId, from: fromId, to, name: String(j.name || ''), data: j.data,
        }));
      }
      return;
    }

    // ===== پیام چت =====
    if (op === 'msg') {
      const ch = String(j.ch || '');
      const msg_id = String(j.id || `${Date.now()}_${crypto.randomBytes(3).toString('hex')}`);
      if (!ch || !canAccessChannel(ws._uid, ch)) {
        try { ws.send(JSON.stringify({ op: 'error', id: msg_id, code: 'forbidden_channel', ch })); } catch (_) {}
        return;
      }
      const wsDmPeers = parseDmPeers(ch);
      if (wsDmPeers) {
        const wsPol = isChatAllowedServer(wsDmPeers[0], wsDmPeers[1]);
        if (!wsPol.ok) {
          try { ws.send(JSON.stringify({ op: 'error', id: msg_id, code: wsPol.error, ch })); } catch (_) {}
          return;
        }
      }
      const body_enc = String(j.body || '');
      const created_ms = Number(j.t || Date.now());
      if (!body_enc.startsWith('BGB1:')) {
        try { ws.send(JSON.stringify({ op: 'error', id: msg_id, code: 'bad_body', ch })); } catch (_) {}
        return;
      }
      const saved = await saveMessage({
        channel_id: ch,
        msg_id,
        body_enc,
        media_url: j.aurl ? String(j.aurl) : null,
        created_ms,
      });
      const frame = {
        op: 'msg',
        ch,
        seq: Number(saved.seq),
        id: saved.msg_id,
        body: decompressBodyEnc(saved.body_enc),
        aurl: saved.media_url,
        t: Number(saved.created_ms),
      };
      broadcast(ch, frame, null);
      deliverDmPeers(ch, frame);
      if (!j.no_push) {
        const pm = pushMetaForChannel(ch);
        dispatchWebPush({ ch, senderUid: ws._uid, title: pm.title, body: pm.body, titleCkb: pm.titleCkb, bodyCkb: pm.bodyCkb, senderName: pnClean(j.pn), tag: `bgb-${ch}`, url: '/', msgMs: Number(saved.created_ms), msgId: String(saved.msg_id) });
      }
      try {
        if (ws.readyState === WebSocket.OPEN) {
          ws.send(JSON.stringify({ op: 'ack', id: saved.msg_id, seq: Number(saved.seq), ch, t: Date.now() }));
        }
      } catch (_) {}
    }
    } catch (e) {
      console.error('[ws-msg]', e && e.message);
    }
  });

  ws.on('close', () => {
    leaveConfRoom(ws);
    for (const ch of ws._rooms) unsubscribe(ws, ch);
    clients.delete(ws);
    if (ws._uid) {
      const c = (onlineUsers.get(ws._uid) || 1) - 1;
      if (c <= 0) {
        onlineUsers.delete(ws._uid);
      } else {
        onlineUsers.set(ws._uid, c);
      }
      if (!hasForegroundSocket(ws._uid)) {
        const now = Date.now();
        upsertPresence({ uid: ws._uid, online: false, seen: now }).catch(() => {});
        broadcastPresence(ws._uid, false, now);
      }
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

// پاک‌سازی دوره‌ای Mapهای درون‌حافظه برای جلوگیری از رشد تدریجی RAM
function pruneServerMaps() {
  const now = Date.now();
  for (const [k, v] of ipRateBuckets) {
    if (!v || now - v.winStart > 120000) ipRateBuckets.delete(k);
  }
  for (const [k, v] of adminOAuthStates) {
    if (!v || v.exp < now) adminOAuthStates.delete(k);
  }
  for (const [k, v] of wsTickets) {
    if (!v || v.exp < now) wsTickets.delete(k);
  }
  for (const [k, v] of adminLoginFails) {
    if (!v || (v.lockUntil < now && now - (v.lastAt || v.lockUntil || 0) > 15 * 60 * 1000)) {
      adminLoginFails.delete(k);
    }
  }
  for (const [k, exp] of adminSessionTokens) {
    if (Number(exp) <= now) adminSessionTokens.delete(k);
  }
  for (const [k, v] of userSessionCache) {
    if (!v || now - (v.cached_at || 0) > 5 * 60 * 1000 || (v.expires_ms && v.expires_ms <= now)) {
      userSessionCache.delete(k);
    }
  }
  if (userSessionCache.size > 10000) {
    const drop = userSessionCache.size - 8000;
    let i = 0;
    for (const k of userSessionCache.keys()) {
      userSessionCache.delete(k);
      if (++i >= drop) break;
    }
  }
  for (const [k, t] of lastFcmByUserChan) {
    if (now - t > PUSH_COOLDOWN_MS * 4) lastFcmByUserChan.delete(k);
  }
  for (const [k, t] of lastPushByUserChan) {
    if (now - t > PUSH_COOLDOWN_MS * 4) lastPushByUserChan.delete(k);
  }
}

// graceful shutdown: هنگام دیپلوی، اتصال‌های باز به‌آرامی بسته می‌شوند
// (WS با کد 1001 = Go Away) تا کلاینت فوراً reconnect بزند و کاربر قطعی نبیند.
let shuttingDown = false;
function shutdown(signal) {
  if (shuttingDown) return; shuttingDown = true;
  console.log(`[shutdown] ${signal} — draining`);
  try { server.close(() => process.exit(0)); } catch (_) { process.exit(0); }
  try {
    wss.clients.forEach((ws) => { try { ws.close(1001, 'server_restart'); } catch (_) {} });
  } catch (_) {}
  setTimeout(() => process.exit(0), 4000).unref();
}
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));

initStore().then(() => {
  server.listen(PORT, HOST, () => {
    console.log(`[chat-server v2] Listening on http://${HOST}:${PORT} (WS: /ws, Call UI: /call)`);
  });
  refreshTree('boot').catch(() => {});
  refreshAppMeta().catch(() => {});
  setInterval(() => refreshTree('interval').catch(() => {}), TREE_REFRESH_MS);
  setInterval(() => pruneServerMaps(), 10 * 60 * 1000);
  // پایش خودکار فضای دیسک و فشرده‌سازی بدون اتلاف هر ۱۵ دقیقه
  checkStorageAndAutoCompress().catch(() => {});
  setInterval(() => checkStorageAndAutoCompress().catch(() => {}), 15 * 60 * 1000);
});
