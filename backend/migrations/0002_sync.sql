-- Phase 3: device groups, pairing and public device ids.
-- Additive only: existing rows keep their meaning, and channel links stay as they are.
-- Devices that exist now stay ungrouped, so their channels and hook dispatch work unchanged.

CREATE TABLE IF NOT EXISTS device_groups (
  group_id TEXT PRIMARY KEY,                   -- internal: never sent to any client
  created_at INTEGER NOT NULL
);

-- SQLite cannot add a UNIQUE column with ALTER TABLE, so the id column is added, backfilled, and then covered by a
-- unique index. It is nullable on purpose: after a rollback the Phase 1 Worker inserts rows without it, and a unique
-- index allows many NULLs. The Phase 3 Worker fills a missing id on the next registration.
ALTER TABLE devices ADD COLUMN public_id TEXT;
ALTER TABLE devices ADD COLUMN group_id TEXT REFERENCES device_groups(group_id) ON DELETE SET NULL;
ALTER TABLE devices ADD COLUMN group_joined_at INTEGER;   -- Unix seconds, NULL = not in a group

-- Set when a code is taken by a claim in progress. It is always NULL once a batch commits.
ALTER TABLE pair_codes ADD COLUMN claimed_by TEXT;

UPDATE devices SET public_id = lower(hex(randomblob(16))) WHERE public_id IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_devices_public_id ON devices (public_id);
CREATE INDEX IF NOT EXISTS idx_devices_group ON devices (group_id);
