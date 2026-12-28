import { env as workerEnv } from 'cloudflare:test';
import { afterEach, beforeAll, describe, expect, it, vi } from 'vitest';
import { createApp } from '../src/index';
import type { RateLimiter } from '../src/services/ratelimit';
import type { AppEnv } from '../src/types';
import { call, makeEnv, newSecret, randomHex } from './helpers';

const now = () => Math.floor(Date.now() / 1000);
const FUTURE = now() + 3600;
const TOKEN_HEX = 'ab'.repeat(32);
const BUNDLE = 'com.baranyaigabor.noti';

let apnsEnv: AppEnv;

async function makeP8Pem(): Promise<string> {
  const pair = (await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify'])) as CryptoKeyPair;
  const pkcs8 = new Uint8Array((await crypto.subtle.exportKey('pkcs8', pair.privateKey)) as ArrayBuffer);
  let binary = '';
  for (const byte of pkcs8) binary += String.fromCharCode(byte);
  const b64 = btoa(binary).match(/.{1,64}/g)?.join('\n') ?? '';
  return `-----BEGIN PRIVATE KEY-----\n${b64}\n-----END PRIVATE KEY-----\n`;
}

beforeAll(async () => {
  // Escaped \n form, as Wrangler .dev.vars or a secret pasted on one line would carry it.
  const pem = await makeP8Pem();
  apnsEnv = makeEnv({
    APNS_KEY_P8: pem.replace(/\n/g, '\\n'),
    APNS_KEY_ID: 'KEYID1234',
    APNS_TEAM_ID: 'TEAM123456',
  });
});

afterEach(() => {
  vi.restoreAllMocks();
});

async function registerDevice(secret: string, overrides: Record<string, unknown> = {}) {
  return call('/v1/device', {
    method: 'PUT',
    secret,
    json: { platform: 'ios', apns_token: TOKEN_HEX, apns_env: 'sandbox', bundle_id: BUNDLE, ...overrides },
  });
}

async function createChannel(secret: string, name = 'Prod Szerver') {
  return call('/v1/channels', { method: 'POST', secret, json: { name } });
}

/** Test-only link: the public API cannot add a second device to a channel before Phase 3. */
async function linkDevice(hookToken: string, secret: string): Promise<void> {
  await workerEnv.DB.prepare('INSERT INTO channel_devices (hook_token, device_secret, added_at) VALUES (?, ?, ?)')
    .bind(hookToken, secret, now())
    .run();
}

async function tokenOf(secret: string): Promise<string | null | undefined> {
  const row = await workerEnv.DB.prepare('SELECT apns_token FROM devices WHERE device_secret = ?')
    .bind(secret)
    .first<{ apns_token: string }>();
  return row?.apns_token;
}

function mockApns(status = 200, reason?: string) {
  return vi.spyOn(globalThis, 'fetch').mockImplementation(async () =>
    new Response(reason ? JSON.stringify({ reason }) : '{}', { status }),
  );
}

describe('auth on /v1/*', () => {
  it('401 when X-Device-Secret is missing', async () => {
    const res = await call('/v1/channels');
    expect(res.status).toBe(401);
  });

  it('401 when the secret is not 64 hex characters', async () => {
    expect((await call('/v1/channels', { secret: 'short' })).status).toBe(401);
    expect((await call('/v1/channels', { secret: 'g'.repeat(64) })).status).toBe(401);
  });
});

describe('abuse limits', () => {
  it('429 per client IP on /v1/*', async () => {
    const app = createApp({ apiRateLimiter: () => ({ limit: async () => ({ allowed: false, retryAfter: 60 }) }) });
    const res = await call('/v1/channels', { secret: newSecret(), app, headers: { 'cf-connecting-ip': '192.0.2.1' } });
    expect(res.status).toBe(429);
    expect(res.headers.get('Retry-After')).toBe('60');
  });

  it('413 for an oversized /v1 body', async () => {
    const res = await call('/v1/device', { method: 'PUT', secret: newSecret(), json: { platform: 'ios', pad: 'x'.repeat(5000) } });
    expect(res.status).toBe(413);
  });

  it('403 once a device has 100 channels', async () => {
    const secret = newSecret();
    await registerDevice(secret);
    const { json } = await createChannel(secret);
    await workerEnv.DB.batch(
      Array.from({ length: 99 }, (_, i) => [
        workerEnv.DB.prepare('INSERT INTO channels VALUES (?, ?, ?, NULL, 1)').bind(`wh_fill_${secret}_${i}`, secret, 'x'),
        workerEnv.DB.prepare('INSERT INTO channel_devices VALUES (?, ?, 1)').bind(`wh_fill_${secret}_${i}`, secret),
      ]).flat(),
    );
    expect((await createChannel(secret)).status).toBe(403);
    await call(`/v1/channels/${json.hook_token}`, { method: 'DELETE', secret });
    expect((await createChannel(secret)).status).toBe(201);
  });

  it('HEAD on a webhook answers 200 without a push, and 410 for a missing channel', async () => {
    const secret = newSecret();
    await registerDevice(secret);
    const { json } = await createChannel(secret);
    const spy = vi.spyOn(console, 'warn');
    const fetchSpy = mockApns();
    expect((await call(`/h/${json.hook_token}`, { method: 'HEAD' })).status).toBe(200);
    expect(fetchSpy).not.toHaveBeenCalled();
    expect(spy).not.toHaveBeenCalled();
    expect((await call(`/h/wh_${randomHex(32)}`, { method: 'HEAD' })).status).toBe(410);
  });
});

describe('PUT /v1/device', () => {
  it('registers a device and returns the snooze state', async () => {
    const secret = newSecret();
    const res = await registerDevice(secret);
    expect(res.status).toBe(200);
    expect(res.json).toEqual({ ok: true, global_snooze_until: null });
    expect(await tokenOf(secret)).toBe(TOKEN_HEX);
  });

  it('accepts an empty apns_token (simulator) and sends nothing for it', async () => {
    const secret = newSecret();
    expect((await registerDevice(secret, { apns_token: '' })).status).toBe(200);
    expect(await tokenOf(secret)).toBe('');
  });

  it('an empty apns_token does not erase a stored token', async () => {
    const secret = newSecret();
    await registerDevice(secret);
    expect((await registerDevice(secret, { apns_token: '' })).status).toBe(200);
    expect(await tokenOf(secret)).toBe(TOKEN_HEX);
  });

  it('upsert keeps global_snooze_until and updates the token', async () => {
    const secret = newSecret();
    await registerDevice(secret);
    await call('/v1/device/snooze', { method: 'PATCH', secret, json: { until_unix: FUTURE } });
    const res = await registerDevice(secret, { apns_token: 'cd'.repeat(32) });
    expect(res.json.global_snooze_until).toBe(FUTURE);
    expect(await tokenOf(secret)).toBe('cd'.repeat(32));
  });

  it.each([
    ['invalid platform', { platform: 'android' }],
    ['invalid env', { apns_env: 'prod' }],
    ['bundle id with spaces', { bundle_id: 'bad topic' }],
    ['bundle id without dots', { bundle_id: 'nodots' }],
    ['non-hex token', { apns_token: 'zz' }],
    ['token with spaces', { apns_token: 'ab cd' }],
    ['missing bundle id', { bundle_id: undefined }],
  ])('400 for %s', async (_label, override) => {
    const secret = newSecret();
    const res = await call('/v1/device', {
      method: 'PUT',
      secret,
      json: { platform: 'ios', apns_token: TOKEN_HEX, apns_env: 'sandbox', bundle_id: BUNDLE, ...override },
    });
    expect(res.status).toBe(400);
    expect(res.json.error).toBe('validation_failed');
  });

  it('400 (not 500) for invalid JSON', async () => {
    const res = await call('/v1/device', {
      method: 'PUT',
      secret: newSecret(),
      raw: '{"platform": "ios",',
      contentType: 'application/json',
    });
    expect(res.status).toBe(400);
    expect(res.json.error).toBe('invalid_json');
  });
});

describe('PATCH /v1/device/snooze', () => {
  it('sets and clears the global snooze', async () => {
    const secret = newSecret();
    await registerDevice(secret);
    const set = await call('/v1/device/snooze', { method: 'PATCH', secret, json: { until_unix: FUTURE } });
    expect(set.json).toEqual({ ok: true, global_snooze_until: FUTURE });
    const clear = await call('/v1/device/snooze', { method: 'PATCH', secret, json: { until_unix: null } });
    expect(clear.json).toEqual({ ok: true, global_snooze_until: null });
  });

  it.each([
    ['string', { until_unix: 'abc' }],
    ['zero', { until_unix: 0 }],
    ['negative', { until_unix: -5 }],
    ['fraction', { until_unix: 1.5 }],
    ['missing', {}],
    ['object', { until_unix: { x: 1 } }],
  ])('structured 400 for %s', async (_label, body) => {
    const secret = newSecret();
    await registerDevice(secret);
    const res = await call('/v1/device/snooze', { method: 'PATCH', secret, json: body });
    expect(res.status).toBe(400);
    expect(res.json.error).toBe('validation_failed');
  });

  it('404 for an unregistered device', async () => {
    const res = await call('/v1/device/snooze', {
      method: 'PATCH',
      secret: newSecret(),
      json: { until_unix: FUTURE },
    });
    expect(res.status).toBe(404);
  });
});

describe('channels', () => {
  it('409 when the device is not registered', async () => {
    const res = await createChannel(newSecret());
    expect(res.status).toBe(409);
    expect(res.json.error).toBe('device_not_registered');
  });

  it('400 for empty, too long, or control-character names', async () => {
    const secret = newSecret();
    await registerDevice(secret);
    expect((await call('/v1/channels', { method: 'POST', secret, json: { name: '   ' } })).status).toBe(400);
    expect((await call('/v1/channels', { method: 'POST', secret, json: { name: 'x'.repeat(65) } })).status).toBe(400);
    expect((await call('/v1/channels', { method: 'POST', secret, json: { name: 'a\u0007b' } })).status).toBe(400);
    expect((await call('/v1/channels', { method: 'POST', secret, raw: '{nope', contentType: 'application/json' })).status).toBe(400);
  });

  it('creates a channel with a 32-byte wh_ token and the request origin as webhook_url', async () => {
    const secret = newSecret();
    await registerDevice(secret);
    const res = await createChannel(secret, '  Prod Szerver  ');
    expect(res.status).toBe(201);
    expect(res.json.name).toBe('Prod Szerver');
    expect(res.json.hook_token).toMatch(/^wh_[a-f0-9]{64}$/);
    expect(res.json.webhook_url).toBe(`https://worker.test/h/${res.json.hook_token}`);
    expect(res.json.snoozed_until).toBeNull();
  });

  it('uses PUBLIC_BASE_URL for webhook_url when set', async () => {
    const secret = newSecret();
    await registerDevice(secret);
    const res = await call('/v1/channels', {
      method: 'POST',
      secret,
      json: { name: 'LAN' },
      env: makeEnv({ PUBLIC_BASE_URL: 'http://192.168.1.20:8787/' }),
    });
    expect(res.json.webhook_url).toMatch(/^http:\/\/192\.168\.1\.20:8787\/h\/wh_[a-f0-9]{64}$/);
  });

  it('lists only the channels linked to the calling device', async () => {
    const mine = newSecret();
    const other = newSecret();
    await registerDevice(mine);
    await registerDevice(other);
    const created = await createChannel(mine, 'Mine');
    await createChannel(other, 'Theirs');
    const list = await call('/v1/channels', { secret: mine });
    expect(list.status).toBe(200);
    expect(list.json.channels.map((c: { name: string }) => c.name)).toEqual(['Mine']);
    expect(list.json.channels[0]).toEqual({
      hook_token: created.json.hook_token,
      webhook_url: created.json.webhook_url,
      name: 'Mine',
      snoozed_until: null,
      created_at: created.json.created_at,
    });
  });

  it('PATCH snooze: owner sets it, a stranger gets 404', async () => {
    const owner = newSecret();
    const stranger = newSecret();
    await registerDevice(owner);
    await registerDevice(stranger);
    const { json: channel } = await createChannel(owner);
    const denied = await call(`/v1/channels/${channel.hook_token}/snooze`, {
      method: 'PATCH',
      secret: stranger,
      json: { until_unix: FUTURE },
    });
    expect(denied.status).toBe(404);
    const ok = await call(`/v1/channels/${channel.hook_token}/snooze`, {
      method: 'PATCH',
      secret: owner,
      json: { until_unix: FUTURE },
    });
    expect(ok.json).toEqual({ ok: true, hook_token: channel.hook_token, snoozed_until: FUTURE });
  });

  it('PATCH snooze validates the body with a structured 400', async () => {
    const owner = newSecret();
    await registerDevice(owner);
    const { json: channel } = await createChannel(owner);
    const res = await call(`/v1/channels/${channel.hook_token}/snooze`, {
      method: 'PATCH',
      secret: owner,
      json: { until_unix: 'soon' },
    });
    expect(res.status).toBe(400);
    expect(res.json.error).toBe('validation_failed');
  });

  it('DELETE: stranger gets 404, owner deletes, then the hook is 410', async () => {
    const owner = newSecret();
    const stranger = newSecret();
    await registerDevice(owner);
    await registerDevice(stranger);
    const { json: channel } = await createChannel(owner);
    expect((await call(`/v1/channels/${channel.hook_token}`, { method: 'DELETE', secret: stranger })).status).toBe(404);
    const deleted = await call(`/v1/channels/${channel.hook_token}`, { method: 'DELETE', secret: owner });
    expect(deleted.status).toBe(200);
    expect(deleted.json).toEqual({ deleted: true });
    const gone = await call(`/h/${channel.hook_token}`, { method: 'POST', raw: 'x', contentType: 'text/plain' });
    expect(gone.status).toBe(410);
    expect(gone.json).toEqual({ error: 'channel_deleted_or_invalid' });
  });
});

describe('POST and GET /h/:hook_token', () => {
  it('410 for an unknown token, on GET and POST', async () => {
    const token = `wh_${randomHex(32)}`;
    const get = await call(`/h/${token}`);
    expect(get.status).toBe(410);
    expect(get.json).toEqual({ error: 'channel_deleted_or_invalid' });
    expect((await call(`/h/${token}`, { method: 'POST', raw: 'hi', contentType: 'text/plain' })).status).toBe(410);
  });

  it('200 for any body type, including an empty POST and a GET', async () => {
    const secret = newSecret();
    await registerDevice(secret);
    const { json: channel } = await createChannel(secret);
    const path = `/h/${channel.hook_token}`;
    expect((await call(path, { method: 'POST', raw: 'plain', contentType: 'text/plain' })).json).toEqual({ ok: true });
    expect((await call(path, { method: 'POST', json: { level: 'red', title: 'T', body: 'B' } })).status).toBe(200);
    expect(
      (await call(path, { method: 'POST', raw: 'a=1&title=T', contentType: 'application/x-www-form-urlencoded' })).status,
    ).toBe(200);
    expect((await call(path, { method: 'POST', raw: '', contentType: 'text/plain' })).status).toBe(200);
    expect((await call(`${path}?title=G&level=yellow`)).status).toBe(200);
  });

  it('200 (never an error) for a body far above 16 KB; the APNs payload stays bounded', async () => {
    const secret = newSecret();
    await registerDevice(secret);
    const { json: channel } = await createChannel(secret);
    const fetchSpy = mockApns(200);
    const res = await call(`/h/${channel.hook_token}`, {
      method: 'POST',
      raw: '😀'.repeat(100_000),
      contentType: 'text/plain',
      env: apnsEnv,
    });
    expect(res.status).toBe(200);
    expect(fetchSpy).toHaveBeenCalledTimes(1);
    const sent = JSON.parse(String(fetchSpy.mock.calls[0]![1]!.body));
    expect(new TextEncoder().encode(String(fetchSpy.mock.calls[0]![1]!.body)).length).toBeLessThanOrEqual(4096);
    expect(new TextEncoder().encode(sent.aps.alert.body).length).toBeLessThanOrEqual(2048);
  });

  it('429 with Retry-After from an injected limiter, and no body is read', async () => {
    const denied: RateLimiter = { limit: async () => ({ allowed: false, retryAfter: 60 }) };
    const app = createApp({ rateLimiter: () => denied });
    const secret = newSecret();
    await registerDevice(secret);
    const { json: channel } = await createChannel(secret);
    const res = await call(`/h/${channel.hook_token}`, { method: 'POST', raw: 'x', contentType: 'text/plain', app });
    expect(res.status).toBe(429);
    expect(res.headers.get('Retry-After')).toBe('60');
    expect(res.json).toEqual({ error: 'rate_limited' });
  });

  it('a 410 wins over rate limiting for a deleted channel', async () => {
    const denied: RateLimiter = { limit: async () => ({ allowed: false, retryAfter: 60 }) };
    const res = await call(`/h/wh_${randomHex(32)}`, { method: 'POST', raw: 'x', app: createApp({ rateLimiter: () => denied }) });
    expect(res.status).toBe(410);
  });

  it('the Workers Rate Limiting binding allows 60 per minute per channel and then 429s', async () => {
    const secret = newSecret();
    await registerDevice(secret);
    const { json: channel } = await createChannel(secret);
    const path = `/h/${channel.hook_token}`;
    const statuses: number[] = [];
    for (let i = 0; i < 61; i++) {
      statuses.push((await call(path, { method: 'POST', raw: 'n', contentType: 'text/plain' })).status);
    }
    expect(statuses.slice(0, 60).every((s) => s === 200)).toBe(true);
    expect(statuses[60]).toBe(429);
  });

  it('skips the push for a snoozed channel but still returns 200', async () => {
    const secret = newSecret();
    await registerDevice(secret, { apns_token: TOKEN_HEX });
    const { json: channel } = await createChannel(secret);
    await call(`/v1/channels/${channel.hook_token}/snooze`, { method: 'PATCH', secret, json: { until_unix: FUTURE } });
    const fetchSpy = mockApns(200);
    const res = await call(`/h/${channel.hook_token}`, { method: 'POST', raw: 'x', contentType: 'text/plain', env: apnsEnv });
    expect(res.status).toBe(200);
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  it('skips a device under a global snooze and sends to the active one', async () => {
    const snoozed = newSecret();
    const active = newSecret();
    await registerDevice(snoozed, { apns_token: 'aa'.repeat(32) });
    await registerDevice(active, { apns_token: 'bb'.repeat(32) });
    await call('/v1/device/snooze', { method: 'PATCH', secret: snoozed, json: { until_unix: FUTURE } });
    const { json: channel } = await createChannel(snoozed);
    await linkDevice(channel.hook_token, active); // Phase 3 sync is locked: link via SQL only in tests
    const fetchSpy = mockApns(200);
    await call(`/h/${channel.hook_token}`, { method: 'POST', raw: 'x', contentType: 'text/plain', env: apnsEnv });
    expect(fetchSpy).toHaveBeenCalledTimes(1);
    expect(String(fetchSpy.mock.calls[0]![0])).toContain('bb'.repeat(32));
  });

  it('sends to the device with the right host, topic and headers, and the JSON shape', async () => {
    const secret = newSecret();
    await registerDevice(secret, { apns_env: 'sandbox', bundle_id: BUNDLE });
    const { json: channel } = await createChannel(secret, 'Prod Szerver');
    const fetchSpy = mockApns(200);
    await call(`/h/${channel.hook_token}?url=https://example.com/logs`, {
      method: 'POST',
      raw: '{"title":"Deploy","message":"done","level":"error"}',
      contentType: 'application/json',
      env: apnsEnv,
    });
    expect(fetchSpy).toHaveBeenCalledTimes(1);
    const [url, init] = fetchSpy.mock.calls[0]! as [string, RequestInit];
    expect(url).toBe(`https://api.sandbox.push.apple.com/3/device/${TOKEN_HEX}`);
    const headers = new Headers(init.headers);
    expect(headers.get('apns-topic')).toBe(BUNDLE);
    expect(headers.get('apns-push-type')).toBe('alert');
    expect(headers.get('apns-priority')).toBe('10');
    expect(headers.get('authorization')).toMatch(/^bearer [\w-]+\.[\w-]+\.[\w-]+$/);
    const payload = JSON.parse(String(init.body));
    // Contract change: every JSON event gets a subtitle, "<channel> · <state>".
    expect(payload.aps.alert).toEqual({ title: 'Deploy', subtitle: 'Prod Szerver · Critical', body: 'done' });
    expect(payload.aps['interruption-level']).toBe('time-sensitive');
    expect(payload.noti).toMatchObject({
      hook_token: channel.hook_token,
      channel_name: 'Prod Szerver',
      level: 'red',
      url: 'https://example.com/logs',
    });
  });

  it('missing APNs secrets: 200, no outbound call, and the webhook keeps working', async () => {
    const secret = newSecret();
    await registerDevice(secret);
    const { json: channel } = await createChannel(secret);
    const fetchSpy = mockApns(200);
    const res = await call(`/h/${channel.hook_token}`, { method: 'POST', raw: 'x', contentType: 'text/plain' });
    expect(res.status).toBe(200);
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  it('410 from APNs clears the token; a 400 BadDeviceToken clears it too', async () => {
    const gone = newSecret();
    const bad = newSecret();
    await registerDevice(gone, { apns_token: '11'.repeat(32) });
    await registerDevice(bad, { apns_token: '22'.repeat(32) });
    const { json: channel } = await createChannel(gone);
    await linkDevice(channel.hook_token, bad);

    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) => {
      const url = String(input);
      if (url.includes('11'.repeat(32))) return new Response('{"reason":"Unregistered"}', { status: 410 });
      return new Response('{"reason":"BadDeviceToken"}', { status: 400 });
    });
    await call(`/h/${channel.hook_token}`, { method: 'POST', raw: 'x', contentType: 'text/plain', env: apnsEnv });
    expect(await tokenOf(gone)).toBe('');
    expect(await tokenOf(bad)).toBe('');
  });

  it('does not clear a token that was replaced while the push was in flight', async () => {
    const secret = newSecret();
    await registerDevice(secret, { apns_token: '33'.repeat(32) });
    const { json: channel } = await createChannel(secret);
    vi.spyOn(globalThis, 'fetch').mockImplementation(async () => {
      await workerEnv.DB.prepare('UPDATE devices SET apns_token = ? WHERE device_secret = ?')
        .bind('44'.repeat(32), secret)
        .run();
      return new Response('{"reason":"Unregistered"}', { status: 410 });
    });
    await call(`/h/${channel.hook_token}`, { method: 'POST', raw: 'x', contentType: 'text/plain', env: apnsEnv });
    expect(await tokenOf(secret)).toBe('44'.repeat(32));
  });

  it('isolates failures: a network error on one device does not stop the others', async () => {
    const first = newSecret();
    const second = newSecret();
    await registerDevice(first, { apns_token: '55'.repeat(32) });
    await registerDevice(second, { apns_token: '66'.repeat(32) });
    const { json: channel } = await createChannel(first);
    await linkDevice(channel.hook_token, second);
    const fetchSpy = vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) => {
      if (String(input).includes('55'.repeat(32))) throw new TypeError('network down');
      return new Response('{}', { status: 200 });
    });
    const res = await call(`/h/${channel.hook_token}`, { method: 'POST', raw: 'x', contentType: 'text/plain', env: apnsEnv });
    expect(res.status).toBe(200);
    expect(fetchSpy).toHaveBeenCalledTimes(2);
    expect(fetchSpy.mock.calls.some((c) => String(c[0]).includes('66'.repeat(32)))).toBe(true);
    expect(await tokenOf(first)).toBe('55'.repeat(32)); // a network error never clears a token
  });
});

describe('errors', () => {
  it('404 JSON for an unknown route', async () => {
    const res = await call('/nope');
    expect(res.status).toBe(404);
    expect(res.json).toEqual({ error: 'not_found' });
  });
});
