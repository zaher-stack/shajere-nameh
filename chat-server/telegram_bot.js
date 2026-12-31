/**
 * ربات تلگرام برای احراز هویت شجره‌نامه (Shajereh Nameh)
 * ---
 * روند کار:
 *   1. کاربر /start می‌زند
 *   2. ربات شماره موبایل را از کاربر دریافت می‌کند (request contact)
 *   3. ربات手机号 را به سرور می‌فرستد (/api/auth/telegram/verify)
 *   4. سرور در شجره‌نامه جستجو می‌کند:
 *      - اگر match کرد: token یک‌بار‌مصرف + deep link برمی‌گرداند
 *      - اگر match نکرد: پیام «شماره در شجره‌نامه ثبت نشده»
 *   5. ربات deep link را به کاربر می‌فرستد
 *
 * این اسکریپت از长轮询 (long polling) Telegram Bot API استفاده می‌کند
 * و نیازی به webhook ندارد.
 *
 * نصب: node telegram_bot.js
 * قبل از اجرا: TELEGRAM_BOT_TOKEN و CHAT_SERVER_URL را در env تعریف کنید.
 */

const https = require('https');
const http = require('http');

// ===== پیکربندی =====
const BOT_TOKEN = String(process.env.TELEGRAM_BOT_TOKEN || '').trim();
const SERVER_URL = String(process.env.CHAT_SERVER_URL || 'http://localhost:8080').replace(/\/+$/, '');
const POLL_TIMEOUT_MS = 35000;

if (!BOT_TOKEN) {
  console.error('❌ TELEGRAM_BOT_TOKEN تعریف نشده. با BotFather یک ربات بسازید و token را اینجا بگذارید.');
  process.exit(1);
}

// ===== کمکی: send HTTP request =====
function httpRequest(urlStr, options = {}) {
  return new Promise((resolve, reject) => {
    const url = new URL(urlStr);
    const lib = url.protocol === 'https:' ? https : http;
    const req = lib.request(
      {
        hostname: url.hostname,
        port: url.port || (url.protocol === 'https:' ? 443 : 80),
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

// ===== کمکی:发送消息 به کاربر =====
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

// ===== کمکی: request contact keyboard =====
function requestContactKeyboard() {
  return {
    keyboard: [
      {
        text: '📞 اشتراک‌گذاری شماره موبایل',
        request_contact: true,
      },
    ],
    resize_keyboard: true,
    one_time_keyboard: true,
  };
}

// ===== کمکی: gọi سرور برای verify手机号 =====
async function verifyPhone(phone, telegramUserId) {
  const url = `${SERVER_URL}/api/auth/telegram/verify`;
  const r = await httpRequest(url, {
    method: 'POST',
    body: {
      phone: phone,
      telegram_user_id: telegramUserId,
      device_id: `telegram_${telegramUserId}`,
      device_label: 'Telegram Bot',
    },
  });
  return r;
}

// ===== کمکی: handle message =====
async function handleMessage(msg) {
  const chatId = msg.chat.id;
  const text = (msg.text || msg.caption || '').trim();

  // /start command
  if (text === '/start') {
    const username = msg.from.username ? `@${msg.from.username}` : '';
    await sendMessage(
      chatId,
      `👋 سلام${username ? ' ' + username : ''}!\n\nبرای ورود به برنامه‌ی شجره‌نامه از طریق ربات تلگرام، شماره موبایل خود را به من اشتراک‌گذاری کنید.\n\n👉 روی دکمه‌ی زیر بزنید و شماره موبایل را تأیید کنید.`,
      requestContactKeyboard()
    );
    return;
  }

  // contact message (phone number)
  if (msg.contact) {
    const phone = msg.contact.phone_number;
    const userId = msg.from.id;

    // أرسل قبل من التحقق - وفي انتظار الرد
    await sendMessage(chatId, '⏳ در حال بررسی شماره در شجره‌نامه…');

    try {
      const result = await verifyPhone(phone, userId);
      if (result.status === 200 && result.body.ok && result.body.matched) {
        const link = result.body.deep_link;
        await sendMessage(
          chatId,
          `✅ <b>احراز هویت موفق!</b>\n\nشما در شجره‌نامه ثبت شده‌اید. برای ورود به برنامه روی لینک زیر بزنید:\n\n<code>${link}</code>\n\n📲 با زدن لینک، برنامه باز می‌شود و خودکار وارد حسابتان می‌شوید.`
        );
      } else {
        // tidak ditemukan
        const errorMsg = result.body.message || 'شماره‌ی شما در شجره‌نامه ثبت نشده است.';
        await sendMessage(
          chatId,
          `❌ <b>احراز هویت ناموفق</b>\n\n${errorMsg}\n\n💡 برای دسترسی به برنامه، شماره موبایل خود را به مدیر شجره‌نامه بدهید تا در سیستم ثبت شود. پس از ثبت، دوباره از اینجا ورود کنید.`
        );
      }
    } catch (e) {
      await sendMessage(chatId, `❌ خطای سرور: ${e.message}. لطفاً بعداً دوباره تلاش کنید.`);
    }
    return;
  }

  // Jika teks lain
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
      // خاموش کردن backoff: 5 ثانیه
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
console.log(`   Server: ${SERVER_URL}`);
console.log(`   Polling loop started...`);

pollLoop();
