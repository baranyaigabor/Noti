import type { ApnsEnvironment, AppEnv } from '../types';
import { buildApnsJwt, isDeadToken, loadApnsConfig, resetJwtCache, sendApnsPush, SILENT_PUSH_PAYLOAD } from './apns';
import { log } from './log';
import { nowSeconds } from './util';

/** One device that should receive a push. The token is never logged. */
export interface PushTarget {
  deviceSecret: string;
  apnsToken: string;
  apnsEnv: ApnsEnvironment;
  bundleId: string;
}

export interface PushMessage {
  payload: string;
  pushType: 'alert' | 'background';
  priority: 10 | 5;
  collapseId?: string;
}

/** Phase 3 sync: the other devices of a group refresh from the server. Best effort. */
export const SILENT_MESSAGE: PushMessage = { payload: SILENT_PUSH_PAYLOAD, pushType: 'background', priority: 5 };

/**
 * Sends one message to every target in parallel. Each device is isolated: a failure is logged by
 * name only and never stops the others. A dead token (410, or 400 BadDeviceToken) is cleared, as in
 * Phase 1. Returns how many devices were addressed (0 when APNs is not configured).
 */
export async function sendToDevices(
  env: AppEnv,
  targets: readonly PushTarget[],
  message: PushMessage,
  nowSec: number,
): Promise<number> {
  if (targets.length === 0) return 0;
  const configResult = loadApnsConfig(env);
  if (!configResult.ok) {
    log.warn('apns_not_configured', { missing: configResult.missing.join(','), devices: targets.length });
    return 0;
  }
  const jwt = await buildApnsJwt(configResult.config, nowSec);
  await Promise.allSettled(targets.map((target) => deliver(env, target, message, jwt, nowSec)));
  return targets.length;
}

async function deliver(
  env: AppEnv,
  target: PushTarget,
  message: PushMessage,
  jwt: string,
  nowSec: number,
): Promise<void> {
  try {
    const result = await sendApnsPush({
      jwt,
      token: target.apnsToken,
      environment: target.apnsEnv,
      bundleId: target.bundleId,
      payload: message.payload,
      pushType: message.pushType,
      priority: message.priority,
      collapseId: message.collapseId,
    });
    log.info('apns_response', { status: result.status, reason: result.reason ?? null, kind: message.pushType });
    if (result.status === 403 && result.reason === 'ExpiredProviderToken') resetJwtCache();
    if (isDeadToken(result.status, result.reason)) {
      // Clear only if the stored token is still the one we sent (a re-registration may have replaced it).
      await env.DB.prepare("UPDATE devices SET apns_token = '', updated_at = ? WHERE device_secret = ? AND apns_token = ?")
        .bind(nowSec, target.deviceSecret, target.apnsToken)
        .run();
      log.info('apns_token_cleared', { status: result.status });
    }
  } catch (error) {
    // Name only: never the message, which can echo the token URL.
    log.error('apns_send_failed', { error: error instanceof Error ? error.name : 'unknown' });
  }
}

interface TargetRow {
  device_secret: string;
  apns_token: string;
  apns_env: ApnsEnvironment;
  bundle_id: string;
}

function toTargets(rows: TargetRow[]): PushTarget[] {
  return rows.map((r) => ({
    deviceSecret: r.device_secret,
    apnsToken: r.apns_token,
    apnsEnv: r.apns_env,
    bundleId: r.bundle_id,
  }));
}

/** Devices linked to one channel, without the caller. Only devices that have a token. */
export async function channelPushTargets(env: AppEnv, hookToken: string, exceptSecret: string): Promise<PushTarget[]> {
  const rows = await env.DB.prepare(
    `SELECT d.device_secret, d.apns_token, d.apns_env, d.bundle_id
       FROM channel_devices cd
       JOIN devices d ON d.device_secret = cd.device_secret
      WHERE cd.hook_token = ? AND cd.device_secret <> ? AND d.apns_token <> ''`,
  )
    .bind(hookToken, exceptSecret)
    .all<TargetRow>();
  return toTargets(rows.results);
}

/**
 * Devices in the groups of the given devices, without the caller. Used before a join or leave,
 * so both the old and the new group hear about the change. An ungrouped device has no group members.
 */
export async function groupPushTargets(env: AppEnv, secrets: readonly string[], exceptSecret: string): Promise<PushTarget[]> {
  if (secrets.length === 0) return [];
  const marks = secrets.map(() => '?').join(', ');
  const rows = await env.DB.prepare(
    `SELECT d.device_secret, d.apns_token, d.apns_env, d.bundle_id
       FROM devices d
      WHERE d.device_secret <> ?
        AND d.apns_token <> ''
        AND d.group_id IS NOT NULL
        AND d.group_id IN (SELECT group_id FROM devices WHERE device_secret IN (${marks}) AND group_id IS NOT NULL)`,
  )
    .bind(exceptSecret, ...secrets)
    .all<TargetRow>();
  return toTargets(rows.results);
}

/**
 * Runs after the response (ctx.waitUntil). Loading the targets and sending both sit inside one
 * catch, so a failure here can never reach the API answer.
 */
export function silentPushLater(
  ctx: { waitUntil(promise: Promise<unknown>): void },
  env: AppEnv,
  load: () => Promise<PushTarget[]>,
): void {
  ctx.waitUntil(
    load()
      .then((targets) => sendToDevices(env, targets, SILENT_MESSAGE, nowSeconds()))
      .catch((error: unknown) => {
        log.error('silent_push_failed', { error: error instanceof Error ? error.name : 'unknown' });
      }),
  );
}
