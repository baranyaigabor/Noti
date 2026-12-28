import type { AppEnv, ApnsEnvironment } from '../types';
import { log, maskHookToken } from './log';
import type { ParsedEvent } from './parser';
import { collapseIdFor } from './incident';
import { buildApnsPayload } from './payload';
import { sendToDevices, type PushTarget } from './push';

export interface DispatchInput {
  hookToken: string;
  channelName: string;
  snoozedUntil: number | null;
  event: ParsedEvent;
}

interface DeviceRow {
  device_secret: string;
  apns_token: string;
  apns_env: ApnsEnvironment;
  bundle_id: string;
}

/**
 * Runs inside ctx.waitUntil(). The caller has already answered 200.
 * Devices are isolated: one failure never stops the others. Every device of one event gets the same
 * event id, which is also the apns-collapse-id.
 */
export async function dispatchEvent(env: AppEnv, input: DispatchInput, nowSec: number): Promise<void> {
  const masked = maskHookToken(input.hookToken);
  if (input.snoozedUntil !== null && input.snoozedUntil > nowSec) {
    log.info('push_skipped', { reason: 'channel_snoozed', hook: masked });
    return;
  }

  const rows = await env.DB.prepare(
    `SELECT d.device_secret, d.apns_token, d.apns_env, d.bundle_id
       FROM channel_devices cd
       JOIN devices d ON d.device_secret = cd.device_secret
      WHERE cd.hook_token = ?
        AND d.apns_token != ''
        AND (d.global_snooze_until IS NULL OR d.global_snooze_until <= ?)`,
  )
    .bind(input.hookToken, nowSec)
    .all<DeviceRow>();
  if (rows.results.length === 0) {
    log.info('push_skipped', { reason: 'no_active_devices', hook: masked });
    return;
  }

  const eventId = crypto.randomUUID();
  const payload = buildApnsPayload({
    title: input.event.title,
    subtitle: input.event.subtitle,
    body: input.event.body,
    channelName: input.channelName,
    level: input.event.level,
    url: input.event.url,
    openPath: input.event.openPath,
    card: input.event.card,
    hookToken: input.hookToken,
    eventId,
    sentAt: nowSec,
  });
  // Same incident (rule, monitor, request, workflow): one collapse id, so "recovered" replaces "triggered".
  // Other events collapse on their own event id, as before.
  const collapseId =
    input.event.incidentKey === null ? eventId : await collapseIdFor(input.hookToken, input.event.incidentKey);
  const targets: PushTarget[] = rows.results.map((r) => ({
    deviceSecret: r.device_secret,
    apnsToken: r.apns_token,
    apnsEnv: r.apns_env,
    bundleId: r.bundle_id,
  }));
  const addressed = await sendToDevices(env, targets, { payload, pushType: 'alert', priority: 10, collapseId }, nowSec);
  if (addressed > 0) log.info('push_dispatched', { devices: addressed, hook: masked });
}
