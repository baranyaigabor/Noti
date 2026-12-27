import type { AppEnv, ApnsEnvironment } from '../types';
import { buildApnsJwt, isDeadToken, loadApnsConfig, resetJwtCache, sendApnsPush, type ApnsConfig } from './apns';
import { log, maskHookToken } from './log';
import type { ParsedEvent } from './parser';
import { buildApnsPayload } from './payload';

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
 * Devices are isolated: one failure never stops the others.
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

  const configResult = loadApnsConfig(env);
  if (!configResult.ok) {
    log.warn('apns_not_configured', { missing: configResult.missing.join(','), hook: masked });
    return;
  }
  const config: ApnsConfig = configResult.config;

  const payload = buildApnsPayload({
    title: input.event.title,
    body: input.event.body,
    channelName: input.channelName,
    level: input.event.level,
    url: input.event.url,
    hookToken: input.hookToken,
    eventId: crypto.randomUUID(),
    sentAt: nowSec,
  });
  const jwt = await buildApnsJwt(config, nowSec);

  const results = await Promise.allSettled(
    rows.results.map((device) => deliver(env, device, payload, jwt, nowSec)),
  );
  const failed = results.filter((r) => r.status === 'rejected').length;
  log.info('push_dispatched', { devices: rows.results.length, failed, hook: masked });
}

async function deliver(
  env: AppEnv,
  device: DeviceRow,
  payload: string,
  jwt: string,
  nowSec: number,
): Promise<void> {
  try {
    const result = await sendApnsPush({
      jwt,
      token: device.apns_token,
      environment: device.apns_env,
      bundleId: device.bundle_id,
      payload,
    });
    log.info('apns_response', { status: result.status, reason: result.reason ?? null });
    if (result.status === 403 && result.reason === 'ExpiredProviderToken') resetJwtCache();
    if (isDeadToken(result.status, result.reason)) {
      // Clear only if the stored token is still the one we sent (a re-registration may have replaced it).
      await env.DB.prepare(
        "UPDATE devices SET apns_token = '', updated_at = ? WHERE device_secret = ? AND apns_token = ?",
      )
        .bind(nowSec, device.device_secret, device.apns_token)
        .run();
      log.info('apns_token_cleared', { status: result.status });
    }
  } catch (error) {
    // Name only: never the message, which can echo the token URL.
    log.error('apns_send_failed', { error: error instanceof Error ? error.name : 'unknown' });
  }
}
