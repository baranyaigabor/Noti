import { Hono } from 'hono';
import { newPublicId, nowSeconds } from '../services/util';
import { validateDeviceBody, validateSnoozeBody } from '../services/validation';
import type { AppContext } from '../types';
import { readJsonBody } from './json';

export const deviceRoutes = new Hono<AppContext>();

// PUT /v1/device: register or refresh the device and its APNs token (upsert, keeps global snooze).
// An empty token means "not known yet" (launch before APNs answered), so it never replaces a stored one.
deviceRoutes.put('/device', async (c) => {
  const parsed = await readJsonBody(c.req.raw);
  if (!parsed.ok) return c.json({ error: parsed.error }, parsed.status);
  const input = validateDeviceBody(parsed.value);
  if (!input.ok) return c.json({ error: 'validation_failed', field: input.field, message: input.message }, 400);

  const now = nowSeconds();
  const secret = c.var.deviceSecret;
  // public_id is set once, on the first registration. A re-registration keeps it.
  await c.env.DB.prepare(
    `INSERT INTO devices (device_secret, public_id, platform, apns_token, apns_env, bundle_id, global_snooze_until, created_at, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, NULL, ?, ?)
     ON CONFLICT(device_secret) DO UPDATE SET
       public_id = COALESCE(devices.public_id, excluded.public_id),
       apns_token = CASE WHEN excluded.apns_token = '' THEN devices.apns_token ELSE excluded.apns_token END,
       apns_env = excluded.apns_env,
       bundle_id = excluded.bundle_id,
       updated_at = excluded.updated_at`,
  )
    .bind(
      secret,
      newPublicId(),
      input.value.platform,
      input.value.apnsToken,
      input.value.apnsEnv,
      input.value.bundleId,
      now,
      now,
    )
    .run();

  const row = await c.env.DB.prepare('SELECT global_snooze_until FROM devices WHERE device_secret = ?')
    .bind(secret)
    .first<{ global_snooze_until: number | null }>();
  return c.json({ ok: true, global_snooze_until: row?.global_snooze_until ?? null });
});

// PATCH /v1/device/snooze: global snooze for this device (null clears it).
deviceRoutes.patch('/device/snooze', async (c) => {
  const parsed = await readJsonBody(c.req.raw);
  if (!parsed.ok) return c.json({ error: parsed.error }, parsed.status);
  const input = validateSnoozeBody(parsed.value);
  if (!input.ok) return c.json({ error: 'validation_failed', field: input.field, message: input.message }, 400);

  const result = await c.env.DB.prepare('UPDATE devices SET global_snooze_until = ?, updated_at = ? WHERE device_secret = ?')
    .bind(input.value, nowSeconds(), c.var.deviceSecret)
    .run();
  if (result.meta.changes === 0) return c.json({ error: 'not_found' }, 404);
  return c.json({ ok: true, global_snooze_until: input.value });
});
