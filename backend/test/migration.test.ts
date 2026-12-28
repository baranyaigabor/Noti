import { env as workerEnv } from 'cloudflare:test';
import { describe, expect, it } from 'vitest';
import legacySchema from '../migrations/0001_init.sql?raw';
import syncSchema from '../migrations/0002_sync.sql?raw';
import { call, newSecret } from './helpers';

const FUTURE = Math.floor(Date.now() / 1000) + 3600;

/** Splits a migration file into single statements (the files contain no triggers or string semicolons). */
function statementsOf(sql: string): string[] {
  return sql
    .replace(/--[^\n]*/g, '')
    .split(';')
    .map((s) => s.trim())
    .filter((s) => s.length > 0);
}

async function run(sql: string): Promise<void> {
  for (const statement of statementsOf(sql)) await workerEnv.DB.prepare(statement).run();
}

/** The state of a live database before Phase 3: 0001 applied, rows from real use. */
async function createLegacyDatabase(secrets: { ios: string; macos: string }): Promise<void> {
  for (const table of ['channel_devices', 'pair_codes', 'channels', 'devices', 'device_groups']) {
    await workerEnv.DB.prepare(`DROP TABLE IF EXISTS ${table}`).run();
  }
  await run(legacySchema);
  const token = 'aa'.repeat(32);
  await workerEnv.DB.batch([
    workerEnv.DB.prepare(
      `INSERT INTO devices (device_secret, platform, apns_token, apns_env, bundle_id, global_snooze_until, created_at, updated_at)
       VALUES (?, 'ios', ?, 'sandbox', 'com.baranyaigabor.noti', ?, 1000, 1000)`,
    ).bind(secrets.ios, token, FUTURE),
    workerEnv.DB.prepare(
      `INSERT INTO devices (device_secret, platform, apns_token, apns_env, bundle_id, global_snooze_until, created_at, updated_at)
       VALUES (?, 'macos', '', 'production', 'com.baranyaigabor.noti.mac', NULL, 2000, 2000)`,
    ).bind(secrets.macos),
    workerEnv.DB.prepare(
      'INSERT INTO channels (hook_token, owner_device_secret, name, snoozed_until, created_at) VALUES (?, ?, ?, NULL, 1000)',
    ).bind(`wh_${'1'.repeat(64)}`, secrets.ios, 'Prod Szerver'),
    workerEnv.DB.prepare(
      'INSERT INTO channels (hook_token, owner_device_secret, name, snoozed_until, created_at) VALUES (?, ?, ?, ?, 2000)',
    ).bind(`wh_${'2'.repeat(64)}`, secrets.macos, 'Mac build', FUTURE),
    workerEnv.DB.prepare('INSERT INTO channel_devices (hook_token, device_secret, added_at) VALUES (?, ?, 1000)').bind(
      `wh_${'1'.repeat(64)}`,
      secrets.ios,
    ),
    workerEnv.DB.prepare('INSERT INTO channel_devices (hook_token, device_secret, added_at) VALUES (?, ?, 2000)').bind(
      `wh_${'2'.repeat(64)}`,
      secrets.macos,
    ),
    workerEnv.DB.prepare('INSERT INTO pair_codes (code, source_device_secret, expires_at) VALUES (?, ?, ?)').bind(
      'K7PX4M2Q',
      secrets.ios,
      FUTURE,
    ),
  ]);
}

describe('migration 0002 on a live database', () => {
  it('keeps every device, channel, link, snooze and pending code, and backfills public ids', async () => {
    const ios = newSecret();
    const macos = newSecret();
    await createLegacyDatabase({ ios, macos });
    await run(syncSchema);

    const counts = await workerEnv.DB.batch([
      workerEnv.DB.prepare('SELECT COUNT(*) AS n FROM devices'),
      workerEnv.DB.prepare('SELECT COUNT(*) AS n FROM channels'),
      workerEnv.DB.prepare('SELECT COUNT(*) AS n FROM channel_devices'),
      workerEnv.DB.prepare('SELECT COUNT(*) AS n FROM pair_codes'),
    ]);
    expect(counts.map((r) => (r.results[0] as { n: number }).n)).toEqual([2, 2, 2, 1]);

    const iosRow = await workerEnv.DB.prepare('SELECT * FROM devices WHERE device_secret = ?')
      .bind(ios)
      .first<Record<string, unknown>>();
    expect(iosRow).toMatchObject({
      platform: 'ios',
      apns_token: 'aa'.repeat(32),
      apns_env: 'sandbox',
      bundle_id: 'com.baranyaigabor.noti',
      global_snooze_until: FUTURE,
      created_at: 1000,
    });

    const channel = await workerEnv.DB.prepare('SELECT name, snoozed_until FROM channels WHERE hook_token = ?')
      .bind(`wh_${'2'.repeat(64)}`)
      .first<{ name: string; snoozed_until: number }>();
    expect(channel).toEqual({ name: 'Mac build', snoozed_until: FUTURE });

    const pending = await workerEnv.DB.prepare('SELECT source_device_secret, claimed_by FROM pair_codes').first<{
      source_device_secret: string;
      claimed_by: string | null;
    }>();
    expect(pending).toEqual({ source_device_secret: ios, claimed_by: null });
  });

  it('backfills unique public ids that are random and never contain the secret, and leaves devices ungrouped', async () => {
    const ios = newSecret();
    const macos = newSecret();
    await createLegacyDatabase({ ios, macos });
    await run(syncSchema);

    const rows = await workerEnv.DB.prepare('SELECT device_secret, public_id, group_id, group_joined_at FROM devices').all<{
      device_secret: string;
      public_id: string;
      group_id: string | null;
      group_joined_at: number | null;
    }>();
    const ids = rows.results.map((r) => r.public_id);
    for (const id of ids) {
      expect(id).toMatch(/^[0-9a-f]{32}$/);
      expect(id).not.toContain(ios);
      expect(id).not.toContain(macos);
    }
    expect(new Set(ids).size).toBe(2);
    for (const row of rows.results) {
      expect(row.group_id).toBeNull();
      expect(row.group_joined_at).toBeNull();
    }
  });

  it('survives a rollback: the Phase 1 Worker can still register devices, and they get an id later', async () => {
    await createLegacyDatabase({ ios: newSecret(), macos: newSecret() });
    await run(syncSchema);
    const added = [newSecret(), newSecret()];
    for (const secret of added) {
      // The insert of the Phase 1 Worker, which knows no public_id.
      await workerEnv.DB.prepare(
        `INSERT INTO devices (device_secret, platform, apns_token, apns_env, bundle_id, global_snooze_until, created_at, updated_at)
         VALUES (?, 'ios', '', 'sandbox', 'com.example.app', NULL, 1, 1)`,
      )
        .bind(secret)
        .run();
    }
    for (const secret of added) {
      const json = { platform: 'ios', apns_token: '', apns_env: 'sandbox', bundle_id: 'com.example.app' };
      expect((await call('/v1/device', { method: 'PUT', secret, json })).status).toBe(200);
      const { devices } = (await call('/v1/sync/devices', { secret })).json;
      expect(devices).toHaveLength(1);
      expect(devices[0].id).toMatch(/^[0-9a-f]{32}$/);
    }
  });

  it('enforces foreign keys on the new group column, and the app keeps working on the migrated data', async () => {
    const ios = newSecret();
    const macos = newSecret();
    await createLegacyDatabase({ ios, macos });
    await run(syncSchema);

    await expect(
      workerEnv.DB.prepare("UPDATE devices SET group_id = 'no-such-group' WHERE device_secret = ?").bind(ios).run(),
    ).rejects.toThrow();

    const list = await call('/v1/channels', { secret: ios });
    expect(list.status).toBe(200);
    expect(list.json.channels.map((c: { name: string }) => c.name)).toEqual(['Prod Szerver']);

    const hook = await call(`/h/wh_${'1'.repeat(64)}`, { method: 'POST', raw: 'after migration', contentType: 'text/plain' });
    expect(hook.status).toBe(200);

    const re = await call('/v1/device', {
      method: 'PUT',
      secret: ios,
      json: { platform: 'ios', apns_token: 'bb'.repeat(32), apns_env: 'sandbox', bundle_id: 'com.baranyaigabor.noti' },
    });
    expect(re.status).toBe(200);
    const after = await workerEnv.DB.prepare('SELECT public_id FROM devices WHERE device_secret = ?')
      .bind(ios)
      .first<{ public_id: string }>();
    expect(after!.public_id).toMatch(/^[0-9a-f]{32}$/);
  });
});
