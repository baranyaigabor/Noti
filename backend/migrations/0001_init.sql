CREATE TABLE IF NOT EXISTS devices (
  device_secret TEXT PRIMARY KEY,              -- 32 byte hex (64 char, kliens generálja)
  platform TEXT NOT NULL CHECK (platform IN ('ios', 'macos', 'watchos')),
  apns_token TEXT NOT NULL,
  apns_env TEXT NOT NULL DEFAULT 'production' CHECK (apns_env IN ('production', 'sandbox')),
  bundle_id TEXT NOT NULL,
  global_snooze_until INTEGER,                 -- Unix timestamp (seconds), NULL = aktív
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS channels (
  hook_token TEXT PRIMARY KEY,                 -- 'wh_' + 32 byte random hex
  owner_device_secret TEXT NOT NULL,           -- Eredeti létrehozó
  name TEXT NOT NULL,
  snoozed_until INTEGER,                       -- Unix timestamp (seconds), NULL = aktív
  created_at INTEGER NOT NULL,
  FOREIGN KEY (owner_device_secret) REFERENCES devices(device_secret) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS channel_devices (
  hook_token TEXT NOT NULL,
  device_secret TEXT NOT NULL,
  added_at INTEGER NOT NULL,
  PRIMARY KEY (hook_token, device_secret),
  FOREIGN KEY (hook_token) REFERENCES channels(hook_token) ON DELETE CASCADE,
  FOREIGN KEY (device_secret) REFERENCES devices(device_secret) ON DELETE CASCADE
);

-- Phase 3 login-free párosításhoz (rövid életű, 5 perces kódok)
CREATE TABLE IF NOT EXISTS pair_codes (
  code TEXT PRIMARY KEY,                       -- 8 karakteres egyszer használatos kód
  source_device_secret TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  FOREIGN KEY (source_device_secret) REFERENCES devices(device_secret) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_channel_devices_device ON channel_devices(device_secret);
CREATE INDEX IF NOT EXISTS idx_channel_devices_hook ON channel_devices(hook_token);
