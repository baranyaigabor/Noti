import type { Context } from 'hono';
import { Hono } from 'hono';
import { normalizePairCode, formatPairCode, generatePairCode, PAIR_CODE_TTL_SECONDS } from '../services/pairing';
import { groupPushTargets, silentPushLater } from '../services/push';
import { newGroupId, nowSeconds, randomHex } from '../services/util';
import type { AppContext } from '../types';
import { channelsOf } from './channels';
import { readJsonBody } from './json';

/**
 * Device groups and pairing (CONTRACT-PHASE3). Authorization stays where it was: a device reads or
 * changes a channel only through its channel_devices link. The group only decides which links exist.
 */
export const syncRoutes = new Hono<AppContext>();

/** A group holds at most this many devices. It also bounds the silent fan-out (at most 9 pushes). */
export const MAX_DEVICES_PER_GROUP = 10;

const INVALID_CODE = { error: 'invalid_or_expired_code' } as const;

// Shared SQL fragments for the claim batch. Each `?` is listed in the bind order of the statement using it.
// The group of the device that issued the code (valid while the code row exists).
const SOURCE_GROUP =
  '(SELECT d.group_id FROM devices d JOIN pair_codes p ON p.source_device_secret = d.device_secret WHERE p.code = ?)';
const CALLER_GROUP = '(SELECT group_id FROM devices WHERE device_secret = ?)';
// True only inside the batch that took the code: the consume step stored its nonce in claimed_by.
const CLAIMED = 'EXISTS (SELECT 1 FROM pair_codes WHERE code = ? AND claimed_by = ?)';
// The caller changes group: it joins the source's group.
const CHANGE = `${CLAIMED} AND ${CALLER_GROUP} IS NOT ${SOURCE_GROUP}`;
// The caller leaves a different group with other members, as if it had been unlinked. A device that is alone in its
// group (it only showed a code once) leaves nobody behind, so its channels move with it.
const LEAVE = `${CLAIMED} AND ${CALLER_GROUP} IS NOT NULL AND ${CALLER_GROUP} IS NOT ${SOURCE_GROUP}
  AND EXISTS (SELECT 1 FROM devices o WHERE o.group_id = ${CALLER_GROUP} AND o.device_secret <> ?)`;
// The unlinked device has another member in its group. Checked inside the batch: two members may unlink each other at once.
const HAS_OTHER_MEMBER = 'EXISTS (SELECT 1 FROM devices o WHERE o.group_id = ? AND o.device_secret <> ?)';

async function isRegistered(c: Context<AppContext>): Promise<boolean> {
  const row = await c.env.DB.prepare('SELECT device_secret FROM devices WHERE device_secret = ?')
    .bind(c.var.deviceSecret)
    .first();
  return row !== null;
}

// POST /v1/sync/pair-code: a new 8-symbol code (XXXX-XXXX) valid for 5 minutes. It replaces the previous one.
syncRoutes.post('/sync/pair-code', async (c) => {
  const secret = c.var.deviceSecret;
  if (!(await isRegistered(c))) {
    return c.json({ error: 'device_not_registered', message: 'Call PUT /v1/device first.' }, 409);
  }

  const now = nowSeconds();
  const expiresAt = now + PAIR_CODE_TTL_SECONDS;
  // A device that is in no group gets a group of its own, so every pending code has a group to join.
  const groupId = newGroupId();
  for (let attempt = 1; attempt <= 3; attempt++) {
    const code = generatePairCode();
    try {
      await c.env.DB.batch([
        // Expired codes are removed here (no cron job), and so is this device's previous code.
        c.env.DB.prepare('DELETE FROM pair_codes WHERE expires_at <= ? OR source_device_secret = ?').bind(now, secret),
        c.env.DB.prepare(
          'INSERT INTO device_groups (group_id, created_at) SELECT ?, ? WHERE (SELECT group_id FROM devices WHERE device_secret = ?) IS NULL',
        ).bind(groupId, now, secret),
        c.env.DB.prepare(
          'UPDATE devices SET group_id = ?, group_joined_at = ?, updated_at = ? WHERE device_secret = ? AND group_id IS NULL',
        ).bind(groupId, now, now, secret),
        c.env.DB.prepare(
          'INSERT INTO pair_codes (code, source_device_secret, expires_at, claimed_by) VALUES (?, ?, ?, NULL)',
        ).bind(code, secret, expiresAt),
      ]);
      return c.json({ code: formatPairCode(code), expires_at: expiresAt });
    } catch (error) {
      // A code collision is astronomically rare; retry with a fresh code, then give up.
      if (attempt === 3) throw error;
    }
  }
  throw new Error('unreachable');
});

// POST /v1/sync/claim: join the group of the code's device. Single use, and atomic in one D1 batch.
syncRoutes.post('/sync/claim', async (c) => {
  const caller = c.var.deviceSecret;
  const parsed = await readJsonBody(c.req.raw);
  if (!parsed.ok) return c.json({ error: parsed.error }, parsed.status);
  const body = parsed.value as unknown;
  if (typeof body !== 'object' || body === null || Array.isArray(body) || typeof (body as { code?: unknown }).code !== 'string') {
    return c.json({ error: 'validation_failed', field: 'code', message: 'code must be a string' }, 400);
  }
  if (!(await isRegistered(c))) {
    return c.json({ error: 'device_not_registered', message: 'Call PUT /v1/device first.' }, 409);
  }

  const now = nowSeconds();
  const code = normalizePairCode((body as { code: string }).code);
  const pending =
    code === null
      ? null
      : await c.env.DB.prepare('SELECT source_device_secret AS source, expires_at FROM pair_codes WHERE code = ?')
          .bind(code)
          .first<{ source: string; expires_at: number }>();
  // Wrong, expired and used codes all take this one answer, byte for byte.
  if (code === null || pending === null || pending.expires_at <= now) return c.json(INVALID_CODE, 404);
  if (pending.source === caller) return c.json({ error: 'own_code' }, 400);

  // Read before the batch: the devices of the old and the new group both have to hear about the change.
  const targets = await groupPushTargets(c.env, [pending.source, caller], caller);
  const nonce = randomHex(16);
  // D1 runs the statements in order inside one transaction: any failure undoes all of them.
  const results = await c.env.DB.batch([
    // 0. Take the code, only if it is still open and the group has room (or the caller is already in it).
    c.env.DB.prepare(
      `UPDATE pair_codes SET claimed_by = ?
        WHERE code = ? AND claimed_by IS NULL AND expires_at > ? AND source_device_secret <> ?
          AND (SELECT group_id FROM devices WHERE device_secret = pair_codes.source_device_secret) IS NOT NULL
          AND (${CALLER_GROUP} IS (SELECT group_id FROM devices WHERE device_secret = pair_codes.source_device_secret)
               OR (SELECT COUNT(*) FROM devices WHERE group_id = (SELECT group_id FROM devices WHERE device_secret = pair_codes.source_device_secret)) < ?)`,
    ).bind(nonce, code, now, caller, caller, MAX_DEVICES_PER_GROUP),
    // 1. Remove the caller's old group, as an unlink would: its channels go, the others keep theirs.
    c.env.DB.prepare(
      `DELETE FROM channels WHERE ${LEAVE}
          AND hook_token IN (SELECT hook_token FROM channel_devices WHERE device_secret = ?)
          AND NOT EXISTS (SELECT 1 FROM channel_devices o WHERE o.hook_token = channels.hook_token AND o.device_secret <> ?)`,
    ).bind(code, nonce, caller, caller, code, caller, caller, caller, caller),
    c.env.DB.prepare(`DELETE FROM channel_devices WHERE device_secret = ? AND ${LEAVE}`).bind(
      caller,
      code,
      nonce,
      caller,
      caller,
      code,
      caller,
      caller,
    ),
    // 2. A membership change ends every pending code of the caller.
    c.env.DB.prepare(`DELETE FROM pair_codes WHERE source_device_secret = ? AND ${CHANGE}`).bind(caller, code, nonce, caller, code),
    // 3. Join the source's group.
    c.env.DB.prepare(
      `UPDATE devices SET group_id = ${SOURCE_GROUP}, group_joined_at = ?, updated_at = ?
        WHERE device_secret = ? AND ${CHANGE}`,
    ).bind(code, now, now, caller, code, nonce, caller, code),
    // 4. Drop groups that have just become empty.
    c.env.DB.prepare(
      `DELETE FROM device_groups WHERE ${CLAIMED} AND NOT EXISTS (SELECT 1 FROM devices WHERE devices.group_id = device_groups.group_id)`,
    ).bind(code, nonce),
    // 5. Share the group's channels with the caller, and the caller's channels with every member.
    c.env.DB.prepare(
      `INSERT OR IGNORE INTO channel_devices (hook_token, device_secret, added_at)
       SELECT cd.hook_token, ?, ? FROM channel_devices cd JOIN devices m ON m.device_secret = cd.device_secret
        WHERE m.group_id = ${SOURCE_GROUP} AND ${CLAIMED}`,
    ).bind(caller, now, code, code, nonce),
    c.env.DB.prepare(
      `INSERT OR IGNORE INTO channel_devices (hook_token, device_secret, added_at)
       SELECT cd.hook_token, m.device_secret, ? FROM channel_devices cd JOIN devices m ON m.group_id = ${SOURCE_GROUP}
        WHERE cd.device_secret = ? AND ${CLAIMED}`,
    ).bind(now, code, caller, code, nonce),
    // 6. The code is spent. Last, so every step above saw it.
    c.env.DB.prepare('DELETE FROM pair_codes WHERE code = ? AND claimed_by = ?').bind(code, nonce),
  ]);

  if ((results[0]?.meta.changes ?? 0) !== 1) {
    // Not taken. A still-open code from another grouped device means the group is full; anything else is invalid.
    const open = await c.env.DB.prepare(
      `SELECT 1 AS ok FROM pair_codes p JOIN devices d ON d.device_secret = p.source_device_secret
        WHERE p.code = ? AND p.expires_at > ? AND p.source_device_secret <> ? AND d.group_id IS NOT NULL`,
    )
      .bind(code, now, caller)
      .first();
    return open ? c.json({ error: 'group_full', limit: MAX_DEVICES_PER_GROUP }, 409) : c.json(INVALID_CODE, 404);
  }

  silentPushLater(c.executionCtx, c.env, () => Promise.resolve(targets));
  return c.json({ channels: await channelsOf(c, caller) });
});

// GET /v1/sync/devices: the caller's group (only itself when it is not grouped). Public ids only.
syncRoutes.get('/sync/devices', async (c) => {
  const caller = c.var.deviceSecret;
  const result = await c.env.DB.prepare(
    `SELECT d.public_id AS id, d.platform AS platform, d.device_secret = ? AS is_current,
            COALESCE(d.group_joined_at, d.created_at) AS linked_at
       FROM devices d
      WHERE d.device_secret = ?
         OR (d.group_id IS NOT NULL AND d.group_id = (SELECT group_id FROM devices WHERE device_secret = ?))
      ORDER BY linked_at, id`,
  )
    .bind(caller, caller, caller)
    .all<{ id: string; platform: string; is_current: number; linked_at: number }>();
  return c.json({
    devices: result.results.map((row) => ({
      id: row.id,
      platform: row.platform,
      is_current: row.is_current === 1,
      linked_at: row.linked_at,
    })),
  });
});

// DELETE /v1/sync/devices/:id: unlink a device of the caller's group (or the caller itself).
syncRoutes.delete('/sync/devices/:id', async (c) => {
  const caller = c.var.deviceSecret;
  const target = await c.env.DB.prepare(
    `SELECT device_secret, group_id FROM devices
      WHERE public_id = ?
        AND (device_secret = ? OR (group_id IS NOT NULL AND group_id = (SELECT group_id FROM devices WHERE device_secret = ?)))`,
  )
    .bind(c.req.param('id'), caller, caller)
    .first<{ device_secret: string; group_id: string | null }>();
  // Unknown ids and devices of other groups get the same answer.
  if (!target) return c.json({ error: 'not_found' }, 404);

  const removed = target.device_secret;
  // Read before the batch: the removed device is still a member here, so it hears about its own unlink.
  const targets = await groupPushTargets(c.env, [removed], caller);
  const now = nowSeconds();
  const results = await c.env.DB.batch([
    c.env.DB.prepare('DELETE FROM pair_codes WHERE source_device_secret = ?').bind(removed),
    // Channels that only the removed device still reached go away: no device is linked to them any more.
    c.env.DB.prepare(
      `DELETE FROM channels
        WHERE EXISTS (SELECT 1 FROM channel_devices cd WHERE cd.hook_token = channels.hook_token AND cd.device_secret = ?)
          AND NOT EXISTS (SELECT 1 FROM channel_devices o WHERE o.hook_token = channels.hook_token AND o.device_secret <> ?)
          AND ${HAS_OTHER_MEMBER}`,
    ).bind(removed, removed, target.group_id, removed),
    c.env.DB.prepare(`DELETE FROM channel_devices WHERE device_secret = ? AND ${HAS_OTHER_MEMBER}`).bind(
      removed,
      target.group_id,
      removed,
    ),
    c.env.DB.prepare(
      `UPDATE devices SET group_id = NULL, group_joined_at = NULL, updated_at = ?
        WHERE device_secret = ? AND group_id = ? AND ${HAS_OTHER_MEMBER}`,
    ).bind(now, removed, target.group_id, target.group_id, removed),
    c.env.DB.prepare(
      'DELETE FROM device_groups WHERE group_id = ? AND NOT EXISTS (SELECT 1 FROM devices WHERE devices.group_id = device_groups.group_id)',
    ).bind(target.group_id),
  ]);

  // A device on its own has nothing to leave. Its channels and hook URLs stay.
  if ((results[3]?.meta.changes ?? 0) !== 1) {
    return c.json({ error: 'not_linked', message: 'The device is not linked to another one.' }, 409);
  }

  silentPushLater(c.executionCtx, c.env, () => Promise.resolve(targets));
  return c.json({ removed: true });
});
