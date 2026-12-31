/**
 * ربات تلگرام برای احراز هویت شجره‌نامه (Shajereh Nameh)
 * ---
 * روند کار (ربات با سرور گفتگو ارتباطی ندارد):
 *   1. کاربر از داخل برنامه گزینهٔ «ورود با تلگرام» را می‌زند؛ برنامه
 *      یک token یک‌بارمصرف می‌سازد و کاربر را با /start?start=<token>
 *      به این ربات می‌فرستد.
 *   2. ربات token را در حافظه (به‌ازای chat_id) نگه می‌دارد و از کاربر
 *      شماره موبایل را با request_contact می‌گیرد.
 *   3. ربات شماره را با یک deep link به برنامه برمی‌گرداند:
 *        <APP_DEEPLINK>?cb=<token>&phone=<phone>
 *      (دکمهٔ «✅ تأیید و ادامه»)
 *   4. مقایسهٔ دو شماره و صدور نشست در برنامه و سرور انجام می‌شود؛
 *      ربات هیچ منطق مقایسه یا نشستی ندارد.
 *
 * این اسکریپت از long polling با Telegram Bot API استفاده می‌کند
 * و نیازی به webhook ندارد.
 *
 * نصب: node telegram_bot.js
 * قبل از اجرا: TELEGRAM_BOT_TOKEN را در env تعریف کنید.
 * APP_DEEPLINK (اختیاری): آدرس بازگشت به برنامه؛ پیش‌فرض لینک عمومی وب.
 */

const https = require('https');

// ===== پیکربندی =====
const BOT_TOKEN = String(process.env.TELEGRAM_BOT_TOKEN || '').trim();
const APP_DEEPLINK = String(process.env.APP_DEEPLINK || 'https://shajare.payeshschool.ir/tg-auth').replace(/\/+$/, '');
const POLL_TIMEOUT_MS = 35000;
// نشست ورود در ربات ده دقیقه معتبر است؛ بعد از مصرف یا انقضا حذف می‌شود.
const PENDING_TTL_MS = 10 * 60 * 1000;

if (!BOT_TOKEN) {
  console.error('❌ TELEGRAM_BOT_TOKEN تعریف نشده. با BotFather یک ربات بسازید و token را اینجا بگذارید.');
  process.exit(1);
}

// ===== حافظهٔ نشست‌های در انتظار: chatId -> { token, ts } =====
const pendingByChat = new Map();

function purgeExpiredPending() {
  const now = Date.now();
  for (const [chatId, entry] of pendingByChat.entries()) {
    if (now - entry.ts > PENDING_TTL_MS) pendingByChat.delete(chatId);
  }
}
setInterval(purgeExpiredPending, 60 * 1000).unref();

function freshPending(chatId) {
  const entry = pendingByChat.get(chatId);
  if (!entry) return null;
  if (Date.now() - entry.ts > PENDING_TTL_MS) {
    pendingByChat.delete(chatId);
    return null;
  }
  return entry;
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

// ===== کمکی: ارسال پیام به کاربر =====
async function sendMessage(chatId, text, replyMarkup = null) {
  const url = `https://api.telegram.org/bot${BOT_TOKEN}/sendMessage`;
  const body = { chat_id: chatId, text, parse_mode: 'HTML' };
  if (replyMarkup) body.reply_markup = replyMarkup;
  try {
    const r = await httpRequest(url, { method: 'POST', body });
    if (r.status !== 200) console.error(`[sendMessage] error: ${r.status} ${JSON.stringify(r.body)}`);
  } catch (e) {
    console.error(`[sendMessage] failed: ${e.message}`);
  }
}

// ===== کمکی: keyboard درخواست شماره =====
function requestContactKeyboard() {
  return {
    keyboard: [[
      {
        text: '📞 اشتراک‌گذاری شماره موبایل',
        request_contact: true,
      },
    ]],
    resize_keyboard: true,
    one_time_keyboard: true,
  };
}

// ===== کمکی: ساخت deep link بازگشت به برنامه =====
function buildAppLink(token, phone) {
  const sep = APP_DEEPLINK.includes('?') ? '&' : '?';
  return `${APP_DEEPLINK}${sep}cb=${encodeURIComponent(token)}&phone=${encodeURIComponent(phone)}`;
}

// ===== کمکی: handle message =====
async function handleMessage(msg) {
  const chatId = msg.chat.id;
  const text = (msg.text || msg.caption || '').trim();

  // /start [token]
  if (text.startsWith('/start')) {
    const username = msg.from.username ? `@${msg.from.username}` : '';
    const token = text.split(/\s+/)[1] || '';
    if (token) {
      pendingByChat.set(chatId, { token, ts: Date.now() });
    }
    await sendMessage(
      chatId,
      `👋 سلام${username ? ' ' + username : ''}!\n\n` +
        `برای ورود به برنامه‌ی شجره‌نامه با تلگرام، شماره موبایل خود را به من اشتراک‌گذاری کنید.\n\n` +
        `👉 روی دکمه‌ی زیر بزنید و شماره خود را تأیید کنید. پس از آن، دکمهٔ ادامه شما را به برنامه برمی‌گرداند.`,
      requestContactKeyboard()
    );
    return;
  }

  // contact message (phone number)
  if (msg.contact) {
    const phone = String(msg.contact.phone_number || '').trim();
    // token یک‌بارمصرف است: همین حالا از حافظه حذف می‌شود.
    const entry = freshPending(chatId);
    pendingByChat.delete(chatId);

    if (!entry || !phone) {
      await sendMessage(
        chatId,
        `❌ نشست ورود پیدا نشد یا منقضی شده است.\n\n` +
          `از داخل برنامه گزینهٔ «ورود با تلگرام» را بزنید و دوباره تلاش کنید.`
      );
      return;
    }

    const link = buildAppLink(entry.token, phone);
    await sendMessage(
      chatId,
      `✅ شماره دریافت شد.\n\nبرای ادامه و ورود به برنامه روی دکمهٔ زیر بزنید:`,
      {
        inline_keyboard: [
          [{ text: '✅ تأیید و ادامه', url: link }],
        ],
      }
    );
    return;
  }

  // متن دیگر
  if (text) {
    await sendMessage(
      chatId,
      `👆 برای ورود، روی دکمه‌ی «اشتراک‌گذاری شماره موبایل» بزنید و شماره خود را تأیید کنید.`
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
          // قابل توسعه در آینده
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
console.log(`   App deeplink: ${APP_DEEPLINK}`);
console.log(`   Polling loop started...`);

pollLoop();
