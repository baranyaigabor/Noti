import type { ApnsEnvironment, Platform } from '../types';

export const PLATFORMS: readonly Platform[] = ['ios', 'macos', 'watchos'];
export const APNS_ENVIRONMENTS: readonly ApnsEnvironment[] = ['production', 'sandbox'];
export const MAX_CHANNEL_NAME_CHARS = 64;
const MAX_APNS_TOKEN_CHARS = 200;
const MAX_BUNDLE_ID_CHARS = 155;

export type Validated<T> = { ok: true; value: T } | { ok: false; field: string; message: string };

export function isDeviceSecret(value: string): boolean {
  return /^[a-f0-9]{64}$/i.test(value);
}

/** Reverse-DNS shape. It becomes the apns-topic header, so no spaces or slashes. */
export function isBundleId(value: string): boolean {
  return value.length <= MAX_BUNDLE_ID_CHARS && /^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$/.test(value);
}

function invalid<T>(field: string, message: string): Validated<T> {
  return { ok: false, field, message };
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

export interface DeviceInput {
  platform: Platform;
  apnsToken: string;
  apnsEnv: ApnsEnvironment;
  bundleId: string;
}

/** PUT /v1/device. An empty apns_token is allowed (simulator). Otherwise it must be hex. */
export function validateDeviceBody(body: unknown): Validated<DeviceInput> {
  if (!isRecord(body)) return invalid('body', 'JSON object expected');
  const platform = body.platform;
  if (typeof platform !== 'string' || !(PLATFORMS as readonly string[]).includes(platform)) {
    return invalid('platform', 'platform must be ios, macos or watchos');
  }
  const apnsEnvRaw = body.apns_env ?? 'production';
  if (typeof apnsEnvRaw !== 'string' || !(APNS_ENVIRONMENTS as readonly string[]).includes(apnsEnvRaw)) {
    return invalid('apns_env', 'apns_env must be production or sandbox');
  }
  const bundleId = body.bundle_id;
  if (typeof bundleId !== 'string' || !isBundleId(bundleId)) {
    return invalid('bundle_id', 'bundle_id must be a reverse-DNS identifier');
  }
  const token = body.apns_token ?? '';
  if (typeof token !== 'string') return invalid('apns_token', 'apns_token must be a string');
  if (token !== '') {
    if (token.length > MAX_APNS_TOKEN_CHARS || !/^[0-9a-fA-F]+$/.test(token)) {
      return invalid('apns_token', 'apns_token must be hex');
    }
  }
  return {
    ok: true,
    value: {
      platform: platform as Platform,
      apnsToken: token,
      apnsEnv: apnsEnvRaw as ApnsEnvironment,
      bundleId,
    },
  };
}

/** PATCH snooze body: until_unix is null (clear) or a positive safe integer (Unix seconds). */
export function validateSnoozeBody(body: unknown): Validated<number | null> {
  if (!isRecord(body) || !('until_unix' in body)) {
    return invalid('until_unix', 'until_unix is required (null or a positive integer)');
  }
  const until = body.until_unix;
  if (until === null) return { ok: true, value: null };
  if (typeof until === 'number' && Number.isSafeInteger(until) && until > 0) {
    return { ok: true, value: until };
  }
  return invalid('until_unix', 'until_unix must be null or a positive integer');
}

/** Channel name: trimmed, 1 to 64 characters, no control characters. */
export function validateChannelBody(body: unknown): Validated<string> {
  if (!isRecord(body) || typeof body.name !== 'string') return invalid('name', 'name must be a string');
  const name = body.name.trim();
  if (name === '') return invalid('name', 'name must not be empty');
  if (Array.from(name).length > MAX_CHANNEL_NAME_CHARS) {
    return invalid('name', `name must be at most ${MAX_CHANNEL_NAME_CHARS} characters`);
  }
  if (/\p{Cc}/u.test(name)) return invalid('name', 'name must not contain control characters');
  return { ok: true, value: name };
}
