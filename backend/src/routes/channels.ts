import { Hono, type Context } from 'hono';
import { newHookToken, nowSeconds } from '../services/util';
import { validateChannelBody, validateSnoozeBody } from '../services/validation';
import type { AppContext } from '../types';
import { readJsonBody } from './json';

export const channelRoutes = new Hono<AppContext>();

/** Far above real use. It bounds how many rows one device secret can create. */
export const MAX_CHANNELS_PER_DEVICE = 100;

interface ChannelRow {
  hook_token: string;
  name: string;
  snoozed_until: number | null;
  created_at: number;
}

/** PUBLIC_BASE_URL when set (the phone reaches the dev server over the LAN), else the request origin. */
function webhookUrl(c: Context<AppContext>, hookToken: string): string {
  const configured = c.env.PUBLIC_BASE_URL?.trim().replace(/\/+$/, '') ?? '';
  const base = configured !== '' ? configured : new URL(c.req.url).origin;
  return `${base}/h/${hookToken}`;
}

function toChannelJson(c: Context<AppContext>, row: ChannelRow) {
  return {
    hook_token: row.hook_token,
    webhook_url: webhookUrl(c, row.hook_token),
    name: row.name,
    snoozed_until: row.snoozed_until,
    created_at: row.created_at,
  };
}

// GET /v1/channels: the channels linked to the calling device.
channelRoutes.get('/channels', async (c) => {
  const result = await c.env.DB.prepare(
    `SELECT c.hook_token, c.name, c.snoozed_until, c.created_at
       FROM channels c
       JOIN channel_devices cd ON cd.hook_token = c.hook_token
      WHERE cd.device_secret = ?
      ORDER BY c.created_at DESC, c.hook_token`,
  )
    .bind(c.var.deviceSecret)
    .all<ChannelRow>();
  return c.json({ channels: result.results.map((row) => toChannelJson(c, row)) });
});

// POST /v1/channels: create a channel owned by the calling device.
channelRoutes.post('/channels', async (c) => {
  const parsed = await readJsonBody(c.req.raw);
  if (!parsed.ok) return c.json({ error: parsed.error }, parsed.status);
  const input = validateChannelBody(parsed.value);
  if (!input.ok) return c.json({ error: 'validation_failed', field: input.field, message: input.message }, 400);

  const secret = c.var.deviceSecret;
  const device = await c.env.DB.prepare('SELECT device_secret FROM devices WHERE device_secret = ?')
    .bind(secret)
    .first();
  if (!device) {
    return c.json({ error: 'device_not_registered', message: 'Call PUT /v1/device first.' }, 409);
  }

  const owned = await c.env.DB.prepare('SELECT COUNT(*) AS count FROM channel_devices WHERE device_secret = ?')
    .bind(secret)
    .first<{ count: number }>();
  if ((owned?.count ?? 0) >= MAX_CHANNELS_PER_DEVICE) {
    return c.json({ error: 'channel_limit_reached', limit: MAX_CHANNELS_PER_DEVICE }, 403);
  }

  const hookToken = newHookToken();
  const now = nowSeconds();
  await c.env.DB.batch([
    c.env.DB.prepare(
      'INSERT INTO channels (hook_token, owner_device_secret, name, snoozed_until, created_at) VALUES (?, ?, ?, NULL, ?)',
    ).bind(hookToken, secret, input.value, now),
    c.env.DB.prepare('INSERT INTO channel_devices (hook_token, device_secret, added_at) VALUES (?, ?, ?)').bind(
      hookToken,
      secret,
      now,
    ),
  ]);

  return c.json(
    toChannelJson(c, { hook_token: hookToken, name: input.value, snoozed_until: null, created_at: now }),
    201,
  );
});

// PATCH /v1/channels/:hook_token/snooze: only a linked device may do this (otherwise 404).
channelRoutes.patch('/channels/:hook_token/snooze', async (c) => {
  const parsed = await readJsonBody(c.req.raw);
  if (!parsed.ok) return c.json({ error: parsed.error }, parsed.status);
  const input = validateSnoozeBody(parsed.value);
  if (!input.ok) return c.json({ error: 'validation_failed', field: input.field, message: input.message }, 400);

  const hookToken = c.req.param('hook_token');
  const result = await c.env.DB.prepare(
    `UPDATE channels SET snoozed_until = ?
      WHERE hook_token = ?
        AND EXISTS (SELECT 1 FROM channel_devices cd WHERE cd.hook_token = channels.hook_token AND cd.device_secret = ?)`,
  )
    .bind(input.value, hookToken, c.var.deviceSecret)
    .run();
  if (result.meta.changes === 0) return c.json({ error: 'not_found' }, 404);
  return c.json({ ok: true, hook_token: hookToken, snoozed_until: input.value });
});

// DELETE /v1/channels/:hook_token: removes the channel and its device links (CASCADE).
channelRoutes.delete('/channels/:hook_token', async (c) => {
  const hookToken = c.req.param('hook_token');
  const result = await c.env.DB.prepare(
    `DELETE FROM channels
      WHERE hook_token = ?
        AND EXISTS (SELECT 1 FROM channel_devices cd WHERE cd.hook_token = channels.hook_token AND cd.device_secret = ?)`,
  )
    .bind(hookToken, c.var.deviceSecret)
    .run();
  if (result.meta.changes === 0) return c.json({ error: 'not_found' }, 404);
  return c.json({ deleted: true });
});
