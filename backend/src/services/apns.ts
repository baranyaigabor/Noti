import type { ApnsEnvironment, AppEnv } from '../types';

export interface ApnsConfig {
  keyId: string;
  teamId: string;
  privateKeyPem: string;
}

export type ApnsConfigResult = { ok: true; config: ApnsConfig } | { ok: false; missing: string[] };

const encoder = new TextEncoder();
/** Apple: reuse a provider token for 20 to 60 minutes. We rotate after 45. */
const JWT_TTL_SECONDS = 45 * 60;

/** Accepts a real multiline PEM, \n escapes (one-line secrets), CRLF, and optional surrounding quotes. */
export function normalizePrivateKey(raw: string): string {
  let value = raw.trim();
  if ((value.startsWith('"') && value.endsWith('"')) || (value.startsWith("'") && value.endsWith("'"))) {
    value = value.slice(1, -1);
  }
  value = value.replace(/\\n/g, '\n').replace(/\r\n?/g, '\n').trim();
  return `${value}\n`;
}

export function loadApnsConfig(env: AppEnv): ApnsConfigResult {
  const missing: string[] = [];
  const keyP8 = env.APNS_KEY_P8?.trim() ?? '';
  const keyId = env.APNS_KEY_ID?.trim() ?? '';
  const teamId = env.APNS_TEAM_ID?.trim() ?? '';
  if (keyP8 === '') missing.push('APNS_KEY_P8');
  if (keyId === '') missing.push('APNS_KEY_ID');
  if (teamId === '') missing.push('APNS_TEAM_ID');
  if (missing.length > 0) return { ok: false, missing };
  return { ok: true, config: { keyId, teamId, privateKeyPem: normalizePrivateKey(keyP8) } };
}

export function apnsHost(environment: ApnsEnvironment): string {
  return environment === 'production' ? 'api.push.apple.com' : 'api.sandbox.push.apple.com';
}

function base64url(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function base64urlJson(value: unknown): string {
  return base64url(encoder.encode(JSON.stringify(value)));
}

const keyCache = new Map<string, Promise<CryptoKey>>();

function importSigningKey(pem: string): Promise<CryptoKey> {
  const cached = keyCache.get(pem);
  if (cached) return cached;
  const body = pem.replace(/-----(BEGIN|END) PRIVATE KEY-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(body), (char) => char.charCodeAt(0));
  const key = crypto.subtle.importKey('pkcs8', der, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  keyCache.set(pem, key);
  key.catch(() => keyCache.delete(pem));
  return key;
}

let jwtCache: { cacheKey: string; token: string; issuedAt: number } | null = null;

export function resetJwtCache(): void {
  jwtCache = null;
}

/** ES256 provider token. The signature is the raw 64-byte P1363 form that WebCrypto returns. */
export async function buildApnsJwt(config: ApnsConfig, nowSeconds: number): Promise<string> {
  const cacheKey = `${config.keyId}|${config.teamId}|${config.privateKeyPem}`;
  if (
    jwtCache !== null &&
    jwtCache.cacheKey === cacheKey &&
    nowSeconds >= jwtCache.issuedAt &&
    nowSeconds - jwtCache.issuedAt < JWT_TTL_SECONDS
  ) {
    return jwtCache.token;
  }
  const key = await importSigningKey(config.privateKeyPem);
  const header = base64urlJson({ alg: 'ES256', kid: config.keyId });
  const claims = base64urlJson({ iss: config.teamId, iat: nowSeconds });
  const signature = await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' },
    key,
    encoder.encode(`${header}.${claims}`),
  );
  const token = `${header}.${claims}.${base64url(new Uint8Array(signature))}`;
  jwtCache = { cacheKey, token, issuedAt: nowSeconds };
  return token;
}

export interface ApnsSendResult {
  status: number;
  reason: string | undefined;
}

async function readReason(response: Response): Promise<string | undefined> {
  try {
    const body = (await response.json()) as { reason?: unknown };
    return typeof body.reason === 'string' ? body.reason : undefined;
  } catch {
    return undefined;
  }
}

/** Phase 3 sync push: no alert, the client refreshes from the server when it wakes. */
export const SILENT_PUSH_PAYLOAD = JSON.stringify({ aps: { 'content-available': 1 }, noti_sync: 1 });

export interface ApnsPushArgs {
  jwt: string;
  token: string;
  environment: ApnsEnvironment;
  bundleId: string;
  payload: string;
  /** Default alert. Silent sync pushes use background with priority 5. */
  pushType?: 'alert' | 'background';
  priority?: 10 | 5;
  /** Same value for every device of one event, so one event shows up once per device (see the README). */
  collapseId?: string;
}

/** One HTTP/2 request to APNs for one device. Headers follow SPEC 4.5 and the Phase 3 push rules. */
export async function sendApnsPush(args: ApnsPushArgs): Promise<ApnsSendResult> {
  const headers: Record<string, string> = {
    authorization: `bearer ${args.jwt}`,
    'apns-topic': args.bundleId,
    'apns-push-type': args.pushType ?? 'alert',
    'apns-priority': String(args.priority ?? 10),
    'content-type': 'application/json',
  };
  if (args.collapseId !== undefined) headers['apns-collapse-id'] = args.collapseId;
  const response = await fetch(`https://${apnsHost(args.environment)}/3/device/${args.token}`, {
    method: 'POST',
    headers,
    body: args.payload,
  });
  if (response.ok) return { status: response.status, reason: undefined };
  return { status: response.status, reason: await readReason(response) };
}

/** 410 Unregistered, or 400 BadDeviceToken: the token is dead. */
export function isDeadToken(status: number, reason: string | undefined): boolean {
  return status === 410 || (status === 400 && reason === 'BadDeviceToken');
}
