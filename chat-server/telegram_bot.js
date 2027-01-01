/**
 * ربات تلگرام برای احراز هویت و شجره‌نامه (Shajereh Nameh)
 * ---
 * روند ورود (ربات با سرور گفتگو ارتباطی ندارد):
 *   1. کاربر از داخل برنامه گزینهٔ «ورود با تلگرام» را می‌زند؛ برنامه
 *      یک token یک‌بارمصرف می‌سازد و کاربر را با ?start=<token> می‌فرستد.
 *      پیشوند token مبدأ را مشخص می‌کند: نیتیو tg_cb_ و وب/PWA ‏tg_wb_.
 *   2. ربات token را در حافظه (به‌ازای chat_id) نگه می‌دارد و از کاربر
 *      شماره موبایل را با request_contact می‌گیرد.
 *   3. ربات شماره را با deep link به همان مبدأ برمی‌گرداند:
 *        نیتیو: <APP_DEEPLINK>?cb=<token>&phone=<phone>
 *        وب:    <APP_WEB_DEEPLINK>?cb=<token>&phone=<phone>
 *      (دکمهٔ «✅ تأیید و ادامه») — از برنامه به برنامه، از وب به مرورگر.
 *   4. مقایسهٔ دو شماره و صدور نشست در برنامه و سرور انجام می‌شود؛
 *      ربات هیچ منطق مقایسه یا نشستی ندارد.
 *
 * روند «ثبت شماره» (وقتی شماره در شجره‌نامه نیست):
 *   برنامه کاربر را با ?start=tg_reg_<شماره بین‌المللی> می‌فرستد؛ ربات
 *   متن آمادهٔ درخواست را نشان می‌دهد و با دکمهٔ «ارسال درخواست به مدیر»
 *   درخواست در فایل reg_requests.json ذخیره و به مدیر(ها) اطلاع داده می‌شود.
 *   مدیر با /admin فهرست را می‌بیند و با «پیگیری» وارد چت کاربر می‌شود.
 *
 * این اسکریپت از long polling با Telegram Bot API استفاده می‌کند.
 * نصب: node telegram_bot.js
 * قبل از اجرا: TELEGRAM_BOT_TOKEN و (برای بخش مدیر) ADMIN_IDS در env.
 */

const https = require('https');
const fs = require('fs');
const path = require('path');

// ===== پیکربندی =====
const BOT_TOKEN = String(process.env.TELEGRAM_BOT_TOKEN || '').trim();
const LINK_HOSTS = ['https://85.133.145.228', 'https://shajare.payeshschool.ir', 'https://bagzadeh.payeshschool.ir'];
// راز مشترک ثبت خودکار لینک بازگشت روی سرور (مقدار واقعی با env ست می‌شود)
const TG_LINK_SECRET = String(process.env.TG_LINK_SECRET || '__TG_LINK_SECRET__').trim();
const APP_DEEPLINK = String(process.env.APP_DEEPLINK || '').replace(/\/+$/, '');
const APP_WEB_DEEPLINK = String(process.env.APP_WEB_DEEPLINK || '').replace(/\/+$/, '');
// شناسهٔ عددی مدیر(ها) برای بخش مدیریت ربات (چندتا با کاما جدا می‌شوند).
// برای گرفتن شناسهٔ خودتان در چت ربات /id را بفرستید.
const ADMIN_IDS = new Set(
  String(process.env.ADMIN_IDS || '')
    .split(',')
    .map((s) => Number(s.trim()))
    .filter((n) => Number.isInteger(n) && n > 0)
);
const REG_FILE = String(process.env.REG_REQUESTS_FILE || '').trim() || path.join(__dirname, 'reg_requests.json');
const POLL_TIMEOUT_MS = 35000;
// نشست ورود و درخواست ثبت شماره در ربات ده دقیقه معتبرند؛ بعد از مصرف یا انقضا حذف می‌شوند.
const PENDING_TTL_MS = 10 * 60 * 1000;

if (!BOT_TOKEN) {
  console.error('❌ TELEGRAM_BOT_TOKEN تعریف نشده. با BotFather یک ربات بسازید و token را اینجا بگذارید.');
  process.exit(1);
}

// ===== کمکی: تشخیص نوع token =====
function isNativeToken(t) {
  return /^tg_cb_[0-9a-f]{24}$/.test(t || '');
}
function isWebToken(t) {
  return /^tg_wb_[0-9a-f]{24}$/.test(t || '');
}
function isLoginToken(t) {
  return isNativeToken(t) || isWebToken(t);
}
function isAdmin(userId) {
  return ADMIN_IDS.has(Number(userId));
}

// escape برای متن‌های HTML (parse_mode)
function esc(s) {
  return String(s == null ? '' : s)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

// نمایش خوانای شمارهٔ بین‌المللی
function prettyPhone(digits) {
  const d = String(digits || '');
  if (d.startsWith('964') && d.length === 13) {
    return `+964 ${d.slice(3, 6)} ${d.slice(6, 9)} ${d.slice(9)}`;
  }
  if (d.startsWith('98') && d.length === 12) {
    return `+98 ${d.slice(2, 5)} ${d.slice(5, 8)} ${d.slice(8)}`;
  }
  return '+' + d;
}

// ===== حافظهٔ نشست‌های در انتظار: chatId -> { token, ts } =====
const pendingByChat = new Map();
// ===== حافظهٔ درخواست ثبت شمارهٔ در انتظار ارسال: chatId -> { phone, ts } =====
const regPendingByChat = new Map();

function purgeExpired(map) {
  const now = Date.now();
  for (const [chatId, entry] of map.entries()) {
    if (now - entry.ts > PENDING_TTL_MS) map.delete(chatId);
  }
}
setInterval(() => {
  purgeExpired(pendingByChat);
  purgeExpired(regPendingByChat);
}, 60 * 1000).unref();

function freshEntry(map, chatId) {
  const entry = map.get(chatId);
  if (!entry) return null;
  if (Date.now() - entry.ts > PENDING_TTL_MS) {
    map.delete(chatId);
    return null;
  }
  return entry;
}

// ===== ذخیره‌سازی درخواست‌های ثبت شماره (JSON کنار اسکریپت) =====
function loadRegRequests() {
  try {
    const t = fs.readFileSync(REG_FILE, 'utf8');
    const j = JSON.parse(t);
    return Array.isArray(j) ? j : [];
  } catch (_) {
    return [];
  }
}
function saveRegRequests(list) {
  try {
    const tmp = REG_FILE + '.tmp';
    fs.writeFileSync(tmp, JSON.stringify(list, null, 1), 'utf8');
    fs.renameSync(tmp, REG_FILE);
  } catch (e) {
    console.error(`[reg] save failed: ${e.message}`);
  }
}

// ===== کمکی: send HTTP request (HTTPS) =====
function httpRequest(urlStr, options = {}) {
  return new Promise((resolve, reject) => {
    const url = new URL(urlStr);
    const req = https.request(
      {
        hostname: url.hostname,
        port: url.port || 443,
        path: url.pathname + url.search,
        method: options.method || 'GET',
        headers: {
          'Content-Type': 'application/json',
          ...(options.headers || {}),
        },
      },
      (res) => {
        let body = '';
        res.on('data', (c) => { body += c; });
        res.on('end', () => {
          try { resolve({ status: res.statusCode, body: JSON.parse(body || '{}') }); }
          catch { resolve({ status: res.statusCode, body: body }); }
        });
      }
    );
    req.on('error', reject);
    if (options.body) req.write(JSON.stringify(options.body));
    req.end();
  });
}

function apiUrl(method) {
  return `https://api.telegram.org/bot${BOT_TOKEN}/${method}`;
}

// ===== کمکی: ارسال پیام به کاربر =====
async function sendMessage(chatId, text, replyMarkup = null) {
  const body = { chat_id: chatId, text, parse_mode: 'HTML' };
  if (replyMarkup) body.reply_markup = replyMarkup;
  try {
    const r = await httpRequest(apiUrl('sendMessage'), { method: 'POST', body });
    if (r.status !== 200) console.error(`[sendMessage] error: ${r.status} ${JSON.stringify(r.body)}`);
  } catch (e) {
    console.error(`[sendMessage] failed: ${e.message}`);
  }
}

async function answerCallback(callbackId, text, showAlert = false) {
  try {
    await httpRequest(apiUrl('answerCallbackQuery'), {
      method: 'POST',
      body: { callback_query_id: callbackId, text: text || '', show_alert: !!showAlert },
    });
  } catch (e) {
    console.error(`[answerCallback] failed: ${e.message}`);
  }
}

async function clearInlineKeyboard(chatId, messageId) {
  try {
    await httpRequest(apiUrl('editMessageReplyMarkup'), {
      method: 'POST',
      body: { chat_id: chatId, message_id: messageId, reply_markup: { inline_keyboard: [] } },
    });
  } catch (_) {}
}

// ===== کمکی: keyboard درخواست شماره =====
function requestContactKeyboard() {
  return {
    keyboard: [[
      {
        text: '📲 اشتراک‌گذاری شماره موبایل 👇',
        request_contact: true,
      },
    ]],
    resize_keyboard: true,
    one_time_keyboard: true,
  };
}

// ===== کمکی: ساخت deep link بازگشت (نیتیو یا وب بر اساس مبدأ token) =====
function buildAppLinkWithBase(base, token, phone) {
  const sep = base.includes('?') ? '&' : '?';
  return `${base}${sep}cb=${encodeURIComponent(token)}&phone=${encodeURIComponent(phone)}`;
}
function buildAppLinks(token, phone, isWeb) {
  const envBase = isWeb ? APP_WEB_DEEPLINK : APP_DEEPLINK;
  if (envBase) return [buildAppLinkWithBase(envBase, token, phone)];
  const path = isWeb ? '/tg-return' : '/tg-auth';
  return LINK_HOSTS.map((h) => buildAppLinkWithBase(h + path, token, phone));
}
function buildAppLink(token, phone, isWeb) {
  return buildAppLinks(token, phone, isWeb)[0];
}

// ثبت خودکار شماره روی سرور؛ اپِ مبدأ (در حالت انتظار) با نظرسنجی متوجه
// می‌شود و ورود را خودش کامل می‌کند — کاربر نیازی به دکمهٔ «تأیید و ادامه» ندارد.
async function registerTgLink(token, phone) {
  for (const host of LINK_HOSTS) {
    try {
      const r = await Promise.race([
        httpRequest(host + '/api/auth/telegram/link', {
          method: 'POST',
          headers: { 'x-tg-link-secret': TG_LINK_SECRET },
          body: { cb: token, phone },
        }),
        new Promise((_, reject) => setTimeout(() => reject(new Error('timeout')), 6000)),
      ]);
      if (r.status === 200) {
        console.log(`[tg-link] registered via ${host}`);
        return true;
      }
      console.error(`[tg-link] register via ${host} status=${r.status}`);
    } catch (e) {
      console.error(`[tg-link] register via ${host} failed: ${e.message}`);
    }
  }
  return false;
}

function userLabel(from) {
  const name = esc([from.first_name, from.last_name].filter(Boolean).join(' '));
  const uname = from.username ? `@${esc(from.username)}` : '';
  return { name, uname };
}

function regRequestText(req) {
  const { name, uname } = userLabel(req);
  let t = `📩 <b>درخواست ثبت شماره برای ورود به برنامه</b>\n\n`;
  t += `شماره: <code>${esc(prettyPhone(req.phone))}</code>\n`;
  if (uname || name) t += `کاربر: ${uname}${uname && name ? ' (' + name + ')' : name}\n`;
  t += `شناسهٔ عددی: <code>${req.user_id}</code>`;
  return t;
}

async function notifyAdmins(req) {
  const text = regRequestText(req) +
    `\n\nبرای گفتگو با کاربر روی «پیگیری» بزنید.`;
  const markup = {
    inline_keyboard: [[{ text: '🔔 پیگیری', callback_data: `reg_follow_${req.id}` }]],
  };
  for (const aid of ADMIN_IDS) {
    await sendMessage(aid, text, markup);
  }
  if (ADMIN_IDS.size === 0) {
    console.warn('[reg] ADMIN_IDS خالی است؛ اعلان مدیر ارسال نشد (درخواست ذخیره شده است).');
  }
}

// ===== روند «ثبت شماره»: شروع (/start tg_reg_...) =====
async function handleRegStart(msg, digitsRaw) {
  const chatId = msg.chat.id;
  const digits = String(digitsRaw || '').replace(/[^\d]/g, '');
  if (!/^\d{7,15}$/.test(digits)) {
    await sendMessage(
      chatId,
      `❌ پیام ورود نامعتبر است.\n\nاز داخل برنامه اقدام کنید تا درخواست ثبت شماره درست ساخته شود.`
    );
    return;
  }
  regPendingByChat.set(chatId, { phone: digits, ts: Date.now() });
  await sendMessage(
    chatId,
    `📝 <b>درخواست ثبت شماره برای ورود به برنامه</b>\n\n` +
      `شماره‌ای که وارد کردید: <code>${esc(prettyPhone(digits))}</code>\n\n` +
      `برای اینکه این شماره در شجره‌نامه ثبت شود و بتوانید با آن وارد برنامه شوید، روی دکمهٔ زیر بزنید تا درخواست شما برای مدیر ارسال شود.`,
    {
      inline_keyboard: [[{ text: '📩 ارسال درخواست به مدیر', callback_data: 'reg_send' }]],
    }
  );
}

// ===== بخش مدیر: /admin =====
async function handleAdminCommand(msg) {
  const chatId = msg.chat.id;
  const fromId = msg.from && msg.from.id;
  if (!isAdmin(fromId)) {
    if (ADMIN_IDS.size === 0) {
      await sendMessage(
        chatId,
        `⛔ بخش مدیریت هنوز تنظیم نشده است.\n\nبرای تنظیم، شناسهٔ عددی خودتان را بگیرید:\nدستور /id را همین‌جا بفرستید، بعد در env مقدار ADMIN_IDS را با همان شناسه تنظیم و ربات را دوباره اجرا کنید.`
      );
    } else {
      await sendMessage(chatId, `⛔ این بخش فقط برای مدیر است.`);
    }
    return;
  }
  const list = loadRegRequests().filter((r) => r.status === 'pending').slice(-15).reverse();
  if (list.length === 0) {
    await sendMessage(chatId, `📭 درخواست ثبت شمارهٔ در انتظاری نیست.`);
    return;
  }
  const lines = list.map((r) => {
    const { name, uname } = userLabel(r);
    return `• <code>${esc(prettyPhone(r.phone))}</code>${uname ? ' — ' + uname : ''}${name ? ' (' + name + ')' : ''}`;
  });
  await sendMessage(
    chatId,
    `📥 <b>درخواست‌های ثبت شماره (${list.length})</b>\n\n` + lines.join('\n'),
    {
      inline_keyboard: list.map((r) => [{
        text: `🔔 پیگیری ${prettyPhone(r.phone)}`.slice(0, 48),
        callback_data: `reg_follow_${r.id}`,
      }]),
    }
  );
}

// ===== کمکی: handle callback_query =====
async function handleCallback(cb) {
  const data = String(cb.data || '');
  const fromId = cb.from && cb.from.id;
  const chatId = cb.message && cb.message.chat && cb.message.chat.id;

  if (data === 'reg_send') {
    const entry = freshEntry(regPendingByChat, chatId);
    if (!entry) {
      await answerCallback(cb.id, 'این پیام منقضی شده است. از داخل برنامه دوباره اقدام کنید.', true);
      return;
    }
    regPendingByChat.delete(chatId);
    await answerCallback(cb.id, 'در حال ارسال…');

    const list = loadRegRequests();
    const exists = list.some(
      (r) => r.status === 'pending' && r.user_id === fromId && r.phone === entry.phone
    );
    if (exists) {
      await sendMessage(
        chatId,
        `✅ درخواست شما قبلاً ارسال شده است.\nمدیر پس از ثبت شماره با شما در ارتباط خواهد بود.`
      );
      return;
    }
    const req = {
      id: Date.now().toString(36) + Math.floor(Math.random() * 1296).toString(36),
      user_id: fromId,
      username: (cb.from && cb.from.username) || '',
      first_name: (cb.from && cb.from.first_name) || '',
      last_name: (cb.from && cb.from.last_name) || '',
      phone: entry.phone,
      ts: Date.now(),
      status: 'pending',
    };
    list.push(req);
    saveRegRequests(list);
    console.log(`[tg] reg request id=${req.id} user=${req.user_id} phone=${req.phone}`);
    await notifyAdmins(req);
    await sendMessage(
      chatId,
      `✅ درخواست شما ارسال شد.\n\nمدیر پس از ثبت شماره با شما در ارتباط خواهد بود. پس از ثبت، از داخل برنامه با همان شماره وارد شوید.`
    );
    if (cb.message) {
      await clearInlineKeyboard(cb.message.chat.id, cb.message.message_id);
    }
    return;
  }

  if (data.startsWith('reg_follow_')) {
    if (!isAdmin(fromId)) {
      await answerCallback(cb.id, 'دسترسی ندارید.', true);
      return;
    }
    const id = data.slice('reg_follow_'.length);
    const list = loadRegRequests();
    const req = list.find((r) => r.id === id);
    if (!req) {
      await answerCallback(cb.id, 'این درخواست پیدا نشد.', true);
      return;
    }
    if (req.status !== 'followed') {
      req.status = 'followed';
      req.followed_ts = Date.now();
      saveRegRequests(list);
    }
    console.log(`[tg] reg followed id=${req.id} by=${fromId}`);
    await answerCallback(cb.id, 'در حال باز کردن گفتگو…');
    const url = req.username ? `https://t.me/${req.username}` : `tg://user?id=${req.user_id}`;
    await sendMessage(
      chatId,
      regRequestText(req) +
        `\n\n👇 برای چت کردن با کاربر روی دکمهٔ زیر بزنید:`,
      {
        inline_keyboard: [[{ text: '💬 گفتگو با کاربر', url }]],
      }
    );
    if (cb.message) {
      await clearInlineKeyboard(cb.message.chat.id, cb.message.message_id);
    }
    return;
  }

  await answerCallback(cb.id, '');
}

// ===== کمکی: handle message =====
async function handleMessage(msg) {
  const chatId = msg.chat.id;
  const fromId = msg.from && msg.from.id;
  const text = (msg.text || msg.caption || '').trim();

  // شناسهٔ عددی خودتان (برای تنظیم ADMIN_IDS)
  if (text === '/id' || text.startsWith('/id ')) {
    console.log(`[tg] /id chat=${chatId} user=${fromId} username=${msg.from && msg.from.username}`);
    await sendMessage(
      chatId,
      `شناسهٔ عددی شما:\n<code>${fromId}</code>\n\nبرای بخش مدیریت ربات، همین عدد را در env با نام ADMIN_IDS تنظیم کنید.`
    );
    return;
  }

  // بخش مدیریت درخواست‌های ثبت شماره
  if (text === '/admin' || text.startsWith('/admin ')) {
    await handleAdminCommand(msg);
    return;
  }

  // /start [token]
  if (text.startsWith('/start')) {
    const username = msg.from.username ? `@${msg.from.username}` : '';
    const token = text.split(/\s+/)[1] || '';

    // درخواست ثبت شماره (از دکمهٔ «ارتباط با مدیر» در برنامه)
    if (token.startsWith('tg_reg_')) {
      await handleRegStart(msg, token.slice('tg_reg_'.length));
      return;
    }

    if (token && isLoginToken(token)) {
      pendingByChat.set(chatId, { token, ts: Date.now() });
    }
    await sendMessage(
      chatId,
      `👋 سلام${username ? ' ' + esc(username) : ''}!\n\n` +
        `برای ورود به برنامه‌ی شجره‌نامه با تلگرام:\n\n` +
        `<b>👇 همین دکمهٔ «📲 اشتراک‌گذاری شماره موبایل» را بزنید 👇</b>\n\n` +
        `به‌محض رسیدن شماره‌تان اینجا، ورودتان در برنامه <b>خودکار</b> کامل می‌شود؛ کافی است به برنامه برگردید.`,
      requestContactKeyboard()
    );
    return;
  }

  // contact message (phone number)
  if (msg.contact) {
    const phone = String(msg.contact.phone_number || '').trim();
    // token یک‌بارمصرف است: همین حالا از حافظه حذف می‌شود.
    const entry = freshEntry(pendingByChat, chatId);
    pendingByChat.delete(chatId);

    if (!entry || !phone) {
      await sendMessage(
        chatId,
        `❌ نشست ورود پیدا نشد یا منقضی شده است.\n\n` +
          `از داخل برنامه گزینهٔ «ورود با تلگرام» را بزنید و دوباره تلاش کنید.`
      );
      return;
    }

    const isWeb = isWebToken(entry.token);
    console.log(`[tg] login contact chat=${chatId} kind=${isWeb ? 'web' : 'native'}`);
    // بازگشت خودکار به مبدأ: ثبت شماره روی سرور تا اپ بدون دکمهٔ ادامه وارد شود.
    const registered = await registerTgLink(entry.token, phone);
    const links = buildAppLinks(entry.token, phone, isWeb);
    // دکمهٔ اصلی همیشه به مبدأ همان درخواست برمی‌گردد:
    // درخواست از برنامهٔ نصب‌شده → «بازگشت به برنامه»؛ از وب → «بازگشت به مرورگر».
    const backLabel = isWeb ? '🌐 بازگشت به مرورگر' : '📲 بازگشت به برنامه';
    const backTarget = isWeb ? 'مرورگر' : 'برنامه';
    const kb = [[{ text: backLabel, url: links[0] }]];
    if (links[1]) kb.push([{ text: '↩️ لینک جایگزین اول', url: links[1] }]);
    if (links[2]) kb.push([{ text: '↩️ لینک جایگزین دوم', url: links[2] }]);
    const head = registered
      ? `✅ شماره دریافت شد.\n\n<b>ورودتان خودکار کامل می‌شود.</b>`
      : `✅ شماره دریافت شد.`;
    const foot = registered
      ? `\n\n👇 <b>همین حالا به ${backTarget} برگردید</b> تا ورودتان کامل شود.\nاگر ${backTarget} باز نشد، روی دکمهٔ زیر بزنید:`
      : `\n\n👇 برای تکمیل ورود، روی دکمهٔ زیر بزنید و به ${backTarget} برگردید.`;
    await sendMessage(
      chatId,
      head + foot +
        (links.length > 1 ? `\n\nاگر دکمهٔ اول باز نشد، لینک‌های جایگزین را امتحان کنید.` : ``),
      { inline_keyboard: kb }
    );
    return;
  }

  // متن دیگر
  if (text) {
    await sendMessage(
      chatId,
      `👇 برای ورود، روی دکمهٔ «📲 اشتراک‌گذاری شماره موبایل» بزنید و شماره خود را تأیید کنید.`
    );
  }
}

// ===== Long polling loop =====
let offset = 0;

async function pollLoop() {
  const url = `https://api.telegram.org/bot${BOT_TOKEN}/getUpdates?timeout=${POLL_TIMEOUT_MS / 1000}`;

  try {
    const r = await httpRequest(url, {
      method: 'POST',
      headers: {},
      body: { offset: offset },
    });

    if (r.status !== 200) {
      console.error(`[poll] error: ${r.status}`);
      // backoff: ۵ ثانیه
      await new Promise((res) => setTimeout(res, 5000));
      return pollLoop();
    }

    const updates = r.body.result || [];
    for (const update of updates) {
      offset = update.update_id + 1;
      try {
        if (update.message) {
          await handleMessage(update.message);
        } else if (update.callback_query) {
          await handleCallback(update.callback_query);
        }
      } catch (e) {
        console.error(`[handle] error for update ${update.update_id}: ${e.message}`);
      }
    }
  } catch (e) {
    console.error(`[poll] network error: ${e.message}`);
    await new Promise((res) => setTimeout(res, 5000));
  }

  // ادامه polling
  setImmediate(pollLoop);
}

// ===== start =====
console.log(`🤖 ربات تلگرام شجره‌نامه شروع شد.`);
console.log(`   App deeplink (native): ${APP_DEEPLINK || LINK_HOSTS.map((h) => h + '/tg-auth').join(' , ')}`);
console.log(`   App deeplink (web): ${APP_WEB_DEEPLINK || LINK_HOSTS.map((h) => h + '/tg-return').join(' , ')}`);
console.log(`   Admins configured: ${ADMIN_IDS.size}`);
console.log(`   Reg requests file: ${REG_FILE}`);
console.log(`   Polling loop started...`);

pollLoop();
