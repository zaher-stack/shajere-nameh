-- اسکیمای PostgreSQL 16 برای سرور چت بلادرنگ شجره‌نامه
-- سرعت خواندن تاریخچه و همگام‌سازی delta با ایندکس ترکیبی (channel_id, seq DESC)

CREATE TABLE IF NOT EXISTS channels (
  id          TEXT PRIMARY KEY,
  kind        TEXT NOT NULL DEFAULT 'group', -- 'channel' | 'group' | 'dm' | 'public' | 'council'
  mode        TEXT NOT NULL DEFAULT 'private', -- 'private' | 'open'
  updated_at  BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS messages (
  seq         BIGSERIAL PRIMARY KEY,
  msg_id      TEXT NOT NULL,
  channel_id  TEXT NOT NULL,
  body_enc    TEXT NOT NULL, -- BGB1:... (رمزنگاری سرتاسری؛ سرور متن را نمی‌بیند)
  media_url   TEXT,
  created_ms  BIGINT NOT NULL,
  UNIQUE (channel_id, msg_id)
);

CREATE INDEX IF NOT EXISTS idx_messages_ch_seq
  ON messages (channel_id, seq DESC);

CREATE INDEX IF NOT EXISTS idx_messages_ch_time
  ON messages (channel_id, created_ms DESC);

CREATE TABLE IF NOT EXISTS read_cursors (
  channel_id  TEXT NOT NULL,
  user_id     TEXT NOT NULL,
  last_ms     BIGINT NOT NULL,
  PRIMARY KEY (channel_id, user_id)
);

CREATE TABLE IF NOT EXISTS presence (
  user_id     TEXT PRIMARY KEY,
  last_seen   BIGINT NOT NULL,
  online      BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE IF NOT EXISTS media_files (
  name        TEXT PRIMARY KEY,
  channel_id  TEXT NOT NULL,
  size_bytes  BIGINT NOT NULL,
  mime        TEXT,
  created_ms  BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS push_tokens (
  user_id     TEXT NOT NULL,
  device_id   TEXT NOT NULL,
  fcm_token   TEXT NOT NULL,
  updated_ms  BIGINT NOT NULL,
  PRIMARY KEY (user_id, device_id)
);
