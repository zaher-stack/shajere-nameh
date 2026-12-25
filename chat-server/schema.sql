-- اسکیمای PostgreSQL 16 برای سرور چت بلادرنگ شجره‌نامه (نسخه ۲)
-- شامل: کانال‌ها، پیام‌های ماندگار (با فشرده‌سازی بدون اتلاف)، حذف واقعی + tombstone،
--       چت‌های شخصی ایندکس‌شده، حضور زنده، تنظیمات/سقف رسانه، آمار دیسک، کش درخت خانوادگی، و هشدارهای مدیر

CREATE TABLE IF NOT EXISTS channels (
  id          TEXT PRIMARY KEY,
  kind        TEXT NOT NULL DEFAULT 'group', -- 'channel' | 'group' | 'dm' | 'public' | 'council' | 'announcements'
  mode        TEXT NOT NULL DEFAULT 'private', -- 'private' | 'open'
  updated_at  BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS messages (
  seq         BIGSERIAL PRIMARY KEY,
  msg_id      TEXT NOT NULL,
  channel_id  TEXT NOT NULL,
  body_enc    TEXT NOT NULL, -- BGB1:... یا BGB1Z:... (فشرده‌شده بدون اتلاف؛ سرور متن خام را نمی‌بیند)
  media_url   TEXT,
  compressed  BOOLEAN NOT NULL DEFAULT FALSE,
  created_ms  BIGINT NOT NULL,
  UNIQUE (channel_id, msg_id)
);

-- سازگاری با دیتابیس قدیمی بدون از دست دادن هیچ پیامی
ALTER TABLE messages ADD COLUMN IF NOT EXISTS compressed BOOLEAN NOT NULL DEFAULT FALSE;

CREATE INDEX IF NOT EXISTS idx_messages_ch_seq
  ON messages (channel_id, seq DESC);

CREATE INDEX IF NOT EXISTS idx_messages_ch_time
  ON messages (channel_id, created_ms DESC);

CREATE INDEX IF NOT EXISTS idx_messages_uncompressed
  ON messages (created_ms ASC) WHERE compressed = FALSE;

-- رویدادهای حذف (فقط شناسه و زمان؛ هیچ متنی از پیام حذف‌شده باقی نمی‌ماند)
-- برای اینکه کلاینت‌های آفلاین هنگام sync پیام‌های حذف‌شده را فوراً از کش پاک کنند
CREATE TABLE IF NOT EXISTS del_events (
  seq         BIGSERIAL PRIMARY KEY,
  channel_id  TEXT NOT NULL,
  msg_id      TEXT NOT NULL,
  deleted_ms  BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_del_events_ch_seq
  ON del_events (channel_id, seq DESC);

-- ایندکس سریع چت‌های شخصی هر کاربر (به‌جای اسکن کل جدول messages)
CREATE TABLE IF NOT EXISTS dm_index (
  channel_id  TEXT NOT NULL,
  user_id     TEXT NOT NULL,
  peer_id     TEXT NOT NULL,
  last_ms     BIGINT NOT NULL,
  PRIMARY KEY (channel_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_dm_index_user
  ON dm_index (user_id, last_ms DESC);

CREATE TABLE IF NOT EXISTS read_cursors (
  channel_id  TEXT NOT NULL,
  user_id     TEXT NOT NULL,
  last_ms     BIGINT NOT NULL,
  last_seq    BIGINT NOT NULL DEFAULT 0,
  PRIMARY KEY (channel_id, user_id)
);

ALTER TABLE read_cursors ADD COLUMN IF NOT EXISTS last_seq BIGINT NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS presence (
  user_id       TEXT PRIMARY KEY,
  last_seen     BIGINT NOT NULL,
  first_seen    BIGINT NOT NULL DEFAULT 0,
  online        BOOLEAN NOT NULL DEFAULT FALSE,
  total_opens   INTEGER NOT NULL DEFAULT 0,
  device        TEXT NOT NULL DEFAULT '',
  inviter_id    TEXT NOT NULL DEFAULT '',
  entry_method  TEXT NOT NULL DEFAULT '',
  active_days   TEXT NOT NULL DEFAULT '[]'
);

ALTER TABLE presence ADD COLUMN IF NOT EXISTS first_seen BIGINT NOT NULL DEFAULT 0;
ALTER TABLE presence ADD COLUMN IF NOT EXISTS total_opens INTEGER NOT NULL DEFAULT 0;
ALTER TABLE presence ADD COLUMN IF NOT EXISTS device TEXT NOT NULL DEFAULT '';
ALTER TABLE presence ADD COLUMN IF NOT EXISTS inviter_id TEXT NOT NULL DEFAULT '';
ALTER TABLE presence ADD COLUMN IF NOT EXISTS entry_method TEXT NOT NULL DEFAULT '';
ALTER TABLE presence ADD COLUMN IF NOT EXISTS active_days TEXT NOT NULL DEFAULT '[]';

CREATE TABLE IF NOT EXISTS media_files (
  name        TEXT PRIMARY KEY,
  channel_id  TEXT NOT NULL DEFAULT '',
  uploader_id TEXT NOT NULL DEFAULT '',
  size_bytes  BIGINT NOT NULL,
  mime        TEXT,
  created_ms  BIGINT NOT NULL
);

ALTER TABLE media_files ADD COLUMN IF NOT EXISTS channel_id TEXT NOT NULL DEFAULT '';
ALTER TABLE media_files ADD COLUMN IF NOT EXISTS uploader_id TEXT NOT NULL DEFAULT '';

CREATE INDEX IF NOT EXISTS idx_media_created
  ON media_files (created_ms DESC);

CREATE TABLE IF NOT EXISTS server_settings (
  key         TEXT PRIMARY KEY,
  value_json  TEXT NOT NULL,
  updated_ms  BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS storage_alerts (
  id          TEXT PRIMARY KEY,
  level       TEXT NOT NULL, -- 'warn' | 'critical' | 'info'
  message     TEXT NOT NULL,
  used_pct    REAL NOT NULL DEFAULT 0,
  compressed_count INTEGER NOT NULL DEFAULT 0,
  saved_bytes BIGINT NOT NULL DEFAULT 0,
  created_ms  BIGINT NOT NULL,
  acked       BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE IF NOT EXISTS push_tokens (
  user_id     TEXT NOT NULL,
  device_id   TEXT NOT NULL,
  fcm_token   TEXT NOT NULL,
  updated_ms  BIGINT NOT NULL,
  PRIMARY KEY (user_id, device_id)
);

CREATE TABLE IF NOT EXISTS web_push_subs (
  endpoint    TEXT PRIMARY KEY,
  user_id     TEXT NOT NULL,
  p256dh      TEXT NOT NULL,
  auth        TEXT NOT NULL,
  ua          TEXT NOT NULL DEFAULT '',
  updated_ms  BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_web_push_user
  ON web_push_subs (user_id);

CREATE TABLE IF NOT EXISTS tree_cache (
  id         BOOLEAN PRIMARY KEY DEFAULT TRUE,
  cfg_json   TEXT NOT NULL DEFAULT '{}',
  v          BIGINT NOT NULL DEFAULT 0,
  t          TEXT NOT NULL DEFAULT '',
  fetched_at BIGINT NOT NULL DEFAULT 0
);
