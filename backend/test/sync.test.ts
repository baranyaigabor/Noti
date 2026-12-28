import { env as workerEnv } from 'cloudflare:test';
import { afterEach, beforeAll, beforeEach, describe, expect, it, vi, type MockInstance } from 'vitest';
import { clientKey, createApp } from '../src/index';
import type { RateLimiter } from '../src/services/ratelimit';
import type { AppEnv, Platform } from '../src/types';
import { call, makeEnv, newSecret, randomHex, type CallOptions, type CallResult } from './helpers';

const nowS = () => Math.floor(Date.now() / 1000);
const BUNDLE: Record<Platform, string> = {
  ios: 'com.baranyaigabor.noti',
  macos: 'com.baranyaigabor.noti.mac',
  watchos: 'com.baranyaigabor.noti.watchkitapp',
};
const SILENT_BODY = '{"aps":{"content-available":1},"noti_sync":1}';
const CODE_SHAPE = /^[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}$/;

let apnsEnv: AppEnv;
let fetchSpy: MockInstance<typeof fetch>;

interface Device {
  secret: string;
  token: string;
  platform: Platform;
  bundle: string;
}

async function makeP8Pem(): Promise<string> {
  const pair = (await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify'])) as CryptoKeyPair;
  const pkcs8 = new Uint8Array((await crypto.subtle.exportKey('pkcs8', pair.privateKey)) as ArrayBuffer);
  let binary = '';
  for (const byte of pkcs8) binary += String.fromCharCode(byte);
  const b64 = btoa(binary).match(/.{1,64}/g)?.join('\n') ?? '';
  return `-----BEGIN PRIVATE KEY-----\n${b64}\n-----END PRIVATE KEY-----\n`;
}

beforeAll(async () => {
  apnsEnv = makeEnv({
    APNS_KEY_P8: (await makeP8Pem()).replace(/\n/g, '\\n'),
    APNS_KEY_ID: 'KEYID1234',
    APNS_TEAM_ID: 'TEAM123456',
  });
});

beforeEach(() => {
  // Every outbound call is stubbed: no test may reach Apple or any other host.
  fetchSpy = vi.spyOn(globalThis, 'fetch').mockImplementation(async () => new Response('{}', { status: 200 }));
});

afterEach(() => {
  vi.restoreAllMocks();
});

/** A fresh client IP per call site, so the per-IP limiter never couples tests. */
function freshIp(): string {
  const b = crypto.getRandomValues(new Uint8Array(3));
  return `10.${b[0]}.${b[1]}.${b[2]}`;
}

/** Every call runs with APNs configured, so pushes happen and are visible to the stubbed fetch. */
function api(dev: Device | string, path: string, options: CallOptions = {}): Promise<CallResult> {
  const secret = typeof dev === 'string' ? dev : dev.secret;
  return call(path, { secret, env: apnsEnv, ...options });
}

async function newDevice(platform: Platform): Promise<Device> {
  const dev: Device = { secret: newSecret(), token: randomHex(32), platform, bundle: BUNDLE[platform] };
  const res = await api(dev, '/v1/device', {
    method: 'PUT',
    json: { platform, apns_token: dev.token, apns_env: 'sandbox', bundle_id: dev.bundle },
  });
  expect(res.status).toBe(200);
  return dev;
}

async function pairCodeOf(dev: Device): Promise<string> {
  const res = await api(dev, '/v1/sync/pair-code', { method: 'POST' });
  expect(res.status).toBe(200);
  return res.json.code as string;
}

function claim(dev: Device | string, code: string, headers: Record<string, string> = { 'cf-connecting-ip': freshIp() }) {
  return api(dev, '/v1/sync/claim', { method: 'POST', json: { code }, headers });
}

async function listChannels(dev: Device): Promise<any[]> {
  const res = await api(dev, '/v1/channels');
  expect(res.status).toBe(200);
  return res.json.channels;
}

async function createChannel(dev: Device, name: string) {
  const res = await api(dev, '/v1/channels', { method: 'POST', json: { name } });
  expect(res.status).toBe(201);
  return res.json;
}

async function listDevices(dev: Device | string): Promise<CallResult> {
  return api(dev, '/v1/sync/devices');
}

function unlink(dev: Device | string, id: string): Promise<CallResult> {
  return api(dev, `/v1/sync/devices/${id}`, { method: 'DELETE' });
}

async function groupIdOf(dev: Device): Promise<string | null> {
  const row = await workerEnv.DB.prepare('SELECT group_id FROM devices WHERE device_secret = ?')
    .bind(dev.secret)
    .first<{ group_id: string | null }>();
  return row?.group_id ?? null;
}

async function publicIdOf(dev: Device): Promise<string> {
  const row = await workerEnv.DB.prepare('SELECT public_id FROM devices WHERE device_secret = ?')
    .bind(dev.secret)
    .first<{ public_id: string }>();
  return row!.public_id;
}

interface Push {
  token: string;
  headers: Headers;
  body: any;
  raw: string;
}

/** Every APNs request the stubbed fetch has seen since the last clear. */
function pushes(): Push[] {
  return fetchSpy.mock.calls
    .filter(([url]) => String(url).includes('push.apple.com') || String(url).includes('push.sandbox.apple.com'))
    .map(([url, init]) => {
      const raw = String((init as RequestInit).body ?? '');
      return {
        token: String(url).split('/').pop()!,
        headers: new Headers((init as RequestInit).headers),
        body: JSON.parse(raw),
        raw,
      };
    });
}

function pushesTo(dev: Device): Push[] {
  return pushes().filter((p) => p.token === dev.token);
}

// ---------------------------------------------------------------------------
// POST /v1/sync/pair-code
// ---------------------------------------------------------------------------

describe('POST /v1/sync/pair-code', () => {
  it('409 device_not_registered for an unknown device', async () => {
    const res = await call('/v1/sync/pair-code', { method: 'POST', secret: newSecret(), env: apnsEnv });
    expect(res.status).toBe(409);
    expect(res.json.error).toBe('device_not_registered');
  });

  it('200 with an XXXX-XXXX code that is valid for 5 minutes', async () => {
    const dev = await newDevice('ios');
    const res = await api(dev, '/v1/sync/pair-code', { method: 'POST' });
    expect(res.status).toBe(200);
    expect(res.json.code).toMatch(CODE_SHAPE);
    expect(res.json.expires_at).toBeGreaterThanOrEqual(nowS() + 299);
    expect(res.json.expires_at).toBeLessThanOrEqual(nowS() + 301);
  });

  it('a new code replaces the previous code of the same device', async () => {
    const dev = await newDevice('ios');
    const old = await pairCodeOf(dev);
    const fresh = await pairCodeOf(dev);
    const mac = await newDevice('macos');
    expect((await claim(mac, old)).status).toBe(404);
    expect((await claim(mac, fresh)).status).toBe(200);
  });

  it('removes expired codes on the next creation, without a cron job', async () => {
    const dev = await newDevice('ios');
    const other = await newDevice('macos');
    await workerEnv.DB.prepare('INSERT INTO pair_codes (code, source_device_secret, expires_at) VALUES (?, ?, ?)')
      .bind('ZZZZZZZZ', other.secret, nowS() - 1)
      .run();
    await pairCodeOf(dev);
    const row = await workerEnv.DB.prepare("SELECT code FROM pair_codes WHERE code = 'ZZZZZZZZ'").first();
    expect(row).toBeNull();
  });
});

// ---------------------------------------------------------------------------
// POST /v1/sync/claim
// ---------------------------------------------------------------------------

describe('POST /v1/sync/claim', () => {
  it('409 device_not_registered for an unregistered claimer', async () => {
    const source = await newDevice('ios');
    const code = await pairCodeOf(source);
    const res = await call('/v1/sync/claim', {
      method: 'POST',
      secret: newSecret(),
      env: apnsEnv,
      json: { code },
      headers: { 'cf-connecting-ip': freshIp() },
    });
    expect(res.status).toBe(409);
    expect(res.json.error).toBe('device_not_registered');
  });

  it('joins the group: the claim returns the channel list and both devices see the shared channel', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const channel = await createChannel(iphone, 'Prod');
    const res = await claim(mac, await pairCodeOf(iphone));
    expect(res.status).toBe(200);
    expect(res.json.channels.map((c: { hook_token: string }) => c.hook_token)).toEqual([channel.hook_token]);
    expect((await listChannels(iphone)).map((c) => c.name)).toEqual(['Prod']);
    expect((await listChannels(mac)).map((c) => c.name)).toEqual(['Prod']);
  });

  it('merges the claimer own channels into the group', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    await createChannel(iphone, 'Prod');
    await createChannel(mac, 'Mac local');
    expect((await claim(mac, await pairCodeOf(iphone))).status).toBe(200);
    expect((await listChannels(iphone)).map((c) => c.name).sort()).toEqual(['Mac local', 'Prod']);
    expect((await listChannels(mac)).map((c) => c.name).sort()).toEqual(['Mac local', 'Prod']);
  });

  it('single use: the second claim of the same code is 404', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const watch = await newDevice('watchos');
    const code = await pairCodeOf(iphone);
    expect((await claim(mac, code)).status).toBe(200);
    expect((await claim(watch, code)).status).toBe(404);
  });

  it('accepts a lower-case code without the dash', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const code = await pairCodeOf(iphone);
    expect((await claim(mac, code.replace('-', '').toLowerCase())).status).toBe(200);
  });

  it('wrong, expired and used codes give the same answer, byte for byte', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const other = await newDevice('watchos');

    const used = await pairCodeOf(iphone);
    expect((await claim(other, used)).status).toBe(200);

    await workerEnv.DB.prepare('INSERT INTO pair_codes (code, source_device_secret, expires_at) VALUES (?, ?, ?)')
      .bind('EXPIREDX', iphone.secret, nowS() - 1)
      .run();

    const wrong = await claim(mac, 'AAAA-BBBB');
    const expired = await claim(mac, 'EXPI-REDX');
    const spent = await claim(mac, used);
    for (const res of [wrong, expired, spent]) {
      expect(res.status).toBe(404);
      expect(res.text).toBe('{"error":"invalid_or_expired_code"}');
    }
  });

  it('own code: 400 own_code, and the code is not consumed', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const code = await pairCodeOf(iphone);
    const own = await claim(iphone, code);
    expect(own.status).toBe(400);
    expect(own.json.error).toBe('own_code');
    expect((await claim(mac, code)).status).toBe(200);
  });

  it('two devices claiming one code at the same time: exactly one wins', async () => {
    const source = await newDevice('ios');
    const first = await newDevice('macos');
    const second = await newDevice('watchos');
    const code = await pairCodeOf(source);
    const [a, b] = await Promise.all([claim(first, code), claim(second, code)]);
    expect([a.status, b.status].sort()).toEqual([200, 404]);
    const loser = a.status === 404 ? first : second;
    expect(await groupIdOf(loser)).toBeNull();
    expect(await listChannels(loser)).toEqual([]);
  });

  it('409 group_full at 10 devices: the code is kept and the claimer stays out', async () => {
    const source = await newDevice('ios');
    for (let i = 0; i < 9; i++) {
      const member = await newDevice('macos');
      expect((await claim(member, await pairCodeOf(source))).status).toBe(200);
    }
    const late = await newDevice('watchos');
    const code = await pairCodeOf(source);
    const res = await claim(late, code);
    expect(res.status).toBe(409);
    expect(res.json.error).toBe('group_full');
    expect(await groupIdOf(late)).toBeNull();
    const row = await workerEnv.DB.prepare('SELECT claimed_by FROM pair_codes WHERE code = ?')
      .bind(code.replace('-', ''))
      .first<{ claimed_by: string | null }>();
    expect(row).not.toBeNull();
    expect(row!.claimed_by).toBeNull();
  });

  it('a claimer already in another group leaves it first, losing only the channels that group alone had', async () => {
    const x = await newDevice('ios');
    const m = await newDevice('macos');
    await createChannel(x, 'Old');
    expect((await claim(m, await pairCodeOf(x))).status).toBe(200);

    const s = await newDevice('ios');
    await createChannel(s, 'Prod');
    expect((await claim(m, await pairCodeOf(s))).status).toBe(200);

    expect((await listChannels(m)).map((c) => c.name)).toEqual(['Prod']);
    expect((await listChannels(s)).map((c) => c.name)).toEqual(['Prod']);
    expect((await listChannels(x)).map((c) => c.name)).toEqual(['Old']);
    expect(await groupIdOf(m)).toBe(await groupIdOf(s));
    expect(await groupIdOf(m)).not.toBe(await groupIdOf(x));
  });

  it('a code cannot be claimed after its source device was unlinked', async () => {
    const source = await newDevice('ios');
    const member = await newDevice('macos');
    expect((await claim(member, await pairCodeOf(source))).status).toBe(200);
    const pending = await pairCodeOf(source);
    expect((await unlink(member, await publicIdOf(source))).status).toBe(200);
    const outsider = await newDevice('watchos');
    const res = await claim(outsider, pending);
    expect(res.status).toBe(404);
    expect(res.json.error).toBe('invalid_or_expired_code');
    expect(await groupIdOf(outsider)).toBeNull();
  });

  it('a failure half way through the join changes nothing: no half group, the code is kept', async () => {
    const source = await newDevice('ios');
    const mac = await newDevice('macos');
    const code = await pairCodeOf(source);
    await workerEnv.DB.prepare(
      "CREATE TRIGGER fail_join BEFORE UPDATE OF group_id ON devices BEGIN SELECT RAISE(ABORT, 'boom'); END",
    ).run();
    try {
      const res = await claim(mac, code);
      expect(res.status).toBe(500);
    } finally {
      await workerEnv.DB.prepare('DROP TRIGGER fail_join').run();
    }
    expect(await groupIdOf(mac)).toBeNull();
    expect(await listChannels(mac)).toEqual([]);
    const row = await workerEnv.DB.prepare('SELECT claimed_by FROM pair_codes WHERE code = ?')
      .bind(code.replace('-', ''))
      .first<{ claimed_by: string | null }>();
    expect(row!.claimed_by).toBeNull();
    expect((await claim(mac, code)).status).toBe(200);
  });

  it('429 from the claim limiter, and a 429 never consumes the code', async () => {
    const source = await newDevice('ios');
    const mac = await newDevice('macos');
    const code = await pairCodeOf(source);
    const denied: RateLimiter = { limit: async () => ({ allowed: false, retryAfter: 60 }) };
    const res = await call('/v1/sync/claim', {
      method: 'POST',
      secret: mac.secret,
      env: apnsEnv,
      json: { code },
      app: createApp({ claimRateLimiter: () => denied }),
    });
    expect(res.status).toBe(429);
    expect(res.headers.get('Retry-After')).toBe('60');
    expect((await claim(mac, code)).status).toBe(200);
  });

  it('three mistyped codes do not lock out the right one, and the limit is 10 claims per minute per IP', async () => {
    const source = await newDevice('ios');
    const mac = await newDevice('macos');
    const code = await pairCodeOf(source);
    const ip = { 'cf-connecting-ip': freshIp() };
    for (let i = 0; i < 3; i++) expect((await claim(mac, 'AAAA-BBBB', ip)).status).toBe(404);
    expect((await claim(mac, code, ip)).status).toBe(200);
    for (let i = 0; i < 6; i++) expect((await claim(mac, 'AAAA-BBBB', ip)).status).toBe(404);
    const limited = await claim(mac, 'AAAA-BBBB', ip);
    expect(limited.status).toBe(429);
    expect(limited.headers.get('Retry-After')).toBe('60');
  });
});

// ---------------------------------------------------------------------------
// GET /v1/sync/devices and DELETE /v1/sync/devices/:id
// ---------------------------------------------------------------------------

describe('no channel is lost by accident', () => {
  it('a device that only showed a code keeps its channels when it claims another code', async () => {
    const mac = await newDevice('macos');
    const iphone = await newDevice('ios');
    const own = await createChannel(mac, 'Mac own');
    await pairCodeOf(mac);
    expect((await claim(mac, await pairCodeOf(iphone))).status).toBe(200);
    expect((await listChannels(mac)).map((c) => c.hook_token)).toEqual([own.hook_token]);
    expect((await listChannels(iphone)).map((c) => c.hook_token)).toEqual([own.hook_token]);
  });

  it('two members unlinking each other at once: one leaves, the other keeps the channels', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    await claim(mac, await pairCodeOf(iphone));
    await createChannel(iphone, 'Shared');
    const [phoneId, macId] = [await publicIdOf(iphone), await publicIdOf(mac)];
    const statuses = (await Promise.all([unlink(iphone, macId), unlink(mac, phoneId)])).map((r) => r.status);
    expect(statuses.filter((status) => status === 200)).toHaveLength(1);
    const lists = [await listChannels(iphone), await listChannels(mac)].map((list) => list.length).sort();
    expect(lists).toEqual([0, 1]);
  });
});

describe('clientKey', () => {
  it('counts one IPv6 /64 as one client and leaves IPv4 alone', () => {
    expect(clientKey('192.0.2.1')).toBe('192.0.2.1');
    expect(clientKey('2001:db8:1:2:aaaa::1')).toBe('2001:db8:1:2::/64');
    expect(clientKey('2001:0db8:1:2::ffff')).toBe('2001:db8:1:2::/64');
    expect(clientKey('2001:db8::1')).toBe('2001:db8:0:0::/64');
    expect(clientKey('::1')).toBe('0:0:0:0::/64');
  });
});

describe('GET /v1/sync/devices', () => {
  it('lists only the device itself when it is not grouped', async () => {
    const dev = await newDevice('ios');
    const res = await listDevices(dev);
    expect(res.status).toBe(200);
    expect(res.json.devices).toHaveLength(1);
    expect(res.json.devices[0]).toMatchObject({ id: await publicIdOf(dev), platform: 'ios', is_current: true });
    expect(typeof res.json.devices[0].linked_at).toBe('number');
  });

  it('lists the group members with is_current set only for the caller, and no other group', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const stranger = await newDevice('watchos');
    await claim(mac, await pairCodeOf(iphone));
    await claim(stranger, await pairCodeOf(await newDevice('ios')));

    const res = await listDevices(mac);
    const platforms = res.json.devices.map((d: { platform: string }) => d.platform).sort();
    expect(platforms).toEqual(['ios', 'macos']);
    expect(res.json.devices.find((d: { is_current: boolean }) => d.is_current).platform).toBe('macos');
    expect(res.json.devices.map((d: { id: string }) => d.id)).not.toContain(await publicIdOf(stranger));
  });

  it('exposes public ids only: no secret, no APNs token, no internal group id', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    await claim(mac, await pairCodeOf(iphone));
    const group = await groupIdOf(iphone);
    const res = await listDevices(mac);
    expect(res.text).not.toContain(iphone.secret);
    expect(res.text).not.toContain(mac.secret);
    expect(res.text).not.toContain(iphone.token);
    expect(res.text).not.toContain(mac.token);
    expect(res.text).not.toContain(group!);
    expect(res.json.devices.map((d: { id: string }) => d.id)).not.toContain(iphone.secret);
  });
});

describe('DELETE /v1/sync/devices/:id', () => {
  it('404 for an unknown id and for a device of another group', async () => {
    const mine = await newDevice('ios');
    const other = await newDevice('macos');
    expect((await unlink(mine, 'ffffffffffffffffffffffffffffffff')).status).toBe(404);
    expect((await unlink(mine, await publicIdOf(other))).status).toBe(404);
    expect(await groupIdOf(other)).toBeNull();
  });

  it('a member unlinks another: 200, the removed device loses its channels and gets no more alerts', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const watch = await newDevice('watchos');
    await claim(mac, await pairCodeOf(iphone));
    await claim(watch, await pairCodeOf(iphone));
    const channel = await createChannel(iphone, 'Prod');

    const res = await unlink(iphone, await publicIdOf(watch));
    expect(res.status).toBe(200);
    expect(res.json).toEqual({ removed: true });
    expect(await listChannels(watch)).toEqual([]);
    expect(await groupIdOf(watch)).toBeNull();

    fetchSpy.mockClear();
    await call(`/h/${channel.hook_token}`, { method: 'POST', raw: 'x', contentType: 'text/plain', env: apnsEnv });
    expect(pushesTo(watch)).toEqual([]);
    expect(pushesTo(mac)).toHaveLength(1);
  });

  it('the unlinked device gets no silent pushes either', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    await claim(mac, await pairCodeOf(iphone));
    await unlink(iphone, await publicIdOf(mac));
    fetchSpy.mockClear();
    await createChannel(iphone, 'After');
    expect(pushesTo(mac)).toEqual([]);
  });

  it('a device can unlink itself and starts empty; the others keep the shared channels', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    await claim(mac, await pairCodeOf(iphone));
    await createChannel(iphone, 'Shared');
    const res = await unlink(mac, await publicIdOf(mac));
    expect(res.status).toBe(200);
    expect(await listChannels(mac)).toEqual([]);
    expect((await listDevices(mac)).json.devices.map((d: { is_current: boolean }) => d.is_current)).toEqual([true]);
    expect((await listChannels(iphone)).map((c) => c.name)).toEqual(['Shared']);
  });

  it('the last device cannot be unlinked, so its channels and hook URLs survive', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    await claim(mac, await pairCodeOf(iphone));
    const shared = await createChannel(mac, 'Still reached');
    const exists = () =>
      workerEnv.DB.prepare('SELECT hook_token FROM channels WHERE hook_token = ?').bind(shared.hook_token).first();

    await unlink(iphone, await publicIdOf(iphone));
    expect(await exists()).not.toBeNull();
    expect((await listChannels(mac)).map((c) => c.name)).toEqual(['Still reached']);

    expect((await unlink(mac, await publicIdOf(mac))).status).toBe(409);
    expect(await exists()).not.toBeNull();

    const solo = await newDevice('ios');
    await createChannel(solo, 'Mine');
    expect((await unlink(solo, await publicIdOf(solo))).status).toBe(409);
    expect((await listChannels(solo)).map((c) => c.name)).toEqual(['Mine']);
  });

  it('sends a silent push to the other devices, not to the caller', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const watch = await newDevice('watchos');
    await claim(mac, await pairCodeOf(iphone));
    await claim(watch, await pairCodeOf(iphone));
    fetchSpy.mockClear();
    await unlink(iphone, await publicIdOf(watch));
    expect(pushesTo(iphone)).toEqual([]);
    expect(pushesTo(mac)).toHaveLength(1);
    expect(pushesTo(watch)).toHaveLength(1);
  });
});

// ---------------------------------------------------------------------------
// Channels inside a group
// ---------------------------------------------------------------------------

describe('channels in a device group', () => {
  it('a channel created on one device appears on all, and only the others get a silent push', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const watch = await newDevice('watchos');
    await claim(mac, await pairCodeOf(iphone));
    await claim(watch, await pairCodeOf(iphone));
    fetchSpy.mockClear();

    const channel = await createChannel(mac, 'Deploy');
    for (const dev of [iphone, mac, watch]) {
      expect((await listChannels(dev)).map((c) => c.hook_token)).toContain(channel.hook_token);
    }
    expect(pushesTo(mac)).toEqual([]);
    expect(pushesTo(iphone)).toHaveLength(1);
    expect(pushesTo(watch)).toHaveLength(1);
  });

  it('a snooze by one device applies to all, with a silent push to the others', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    await claim(mac, await pairCodeOf(iphone));
    const channel = await createChannel(iphone, 'Prod');
    fetchSpy.mockClear();

    const until = nowS() + 3600;
    const res = await api(mac, `/v1/channels/${channel.hook_token}/snooze`, { method: 'PATCH', json: { until_unix: until } });
    expect(res.status).toBe(200);
    expect((await listChannels(iphone))[0].snoozed_until).toBe(until);
    expect(pushesTo(iphone)).toHaveLength(1);
    expect(pushesTo(mac)).toEqual([]);
  });

  it('a delete by one device removes it for all; the hook then answers 410 and the others get a silent push', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    await claim(mac, await pairCodeOf(iphone));
    const channel = await createChannel(iphone, 'Prod');
    fetchSpy.mockClear();

    const res = await api(mac, `/v1/channels/${channel.hook_token}`, { method: 'DELETE' });
    expect(res.status).toBe(200);
    expect(await listChannels(iphone)).toEqual([]);
    expect(await listChannels(mac)).toEqual([]);
    expect(pushesTo(iphone)).toHaveLength(1);
    const hook = await call(`/h/${channel.hook_token}`, { method: 'POST', raw: 'x', contentType: 'text/plain' });
    expect(hook.status).toBe(410);
  });

  it('a stranger cannot list, snooze or delete a group channel', async () => {
    const iphone = await newDevice('ios');
    const stranger = await newDevice('macos');
    const channel = await createChannel(iphone, 'Private');
    expect(await listChannels(stranger)).toEqual([]);
    const snooze = await api(stranger, `/v1/channels/${channel.hook_token}/snooze`, {
      method: 'PATCH',
      json: { until_unix: nowS() + 60 },
    });
    expect(snooze.status).toBe(404);
    const del = await api(stranger, `/v1/channels/${channel.hook_token}`, { method: 'DELETE' });
    expect(del.status).toBe(404);
    expect((await listChannels(iphone)).map((c) => c.name)).toEqual(['Private']);
  });
});

// ---------------------------------------------------------------------------
// Push additions
// ---------------------------------------------------------------------------

describe('push additions', () => {
  it('silent push: background type, priority 5, the exact body, topic = the bundle id of each device', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    await claim(mac, await pairCodeOf(iphone));
    fetchSpy.mockClear();
    await createChannel(iphone, 'Silent');
    const sent = pushesTo(mac);
    expect(sent).toHaveLength(1);
    expect(sent[0]!.raw).toBe(SILENT_BODY);
    expect(sent[0]!.headers.get('apns-push-type')).toBe('background');
    expect(sent[0]!.headers.get('apns-priority')).toBe('5');
    expect(sent[0]!.headers.get('apns-topic')).toBe(BUNDLE.macos);
    expect(sent[0]!.headers.get('apns-collapse-id')).toBeNull();
  });

  it('a hook alert carries apns-collapse-id equal to noti.event_id, the same for every device', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const watch = await newDevice('watchos');
    await claim(mac, await pairCodeOf(iphone));
    await claim(watch, await pairCodeOf(iphone));
    const channel = await createChannel(iphone, 'Alerts');
    fetchSpy.mockClear();

    await call(`/h/${channel.hook_token}`, { method: 'POST', raw: 'deploy done', contentType: 'text/plain', env: apnsEnv });
    const alerts = pushes().filter((p) => p.headers.get('apns-push-type') === 'alert');
    expect(alerts).toHaveLength(3);
    const ids = new Set(alerts.map((p) => p.headers.get('apns-collapse-id')));
    expect(ids.size).toBe(1);
    expect([...ids][0]).toBe(alerts[0]!.body.noti.event_id);
    expect(alerts[0]!.headers.get('apns-priority')).toBe('10');
  });

  it('a silent push that finds a dead token clears it, like an alert does', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    await claim(mac, await pairCodeOf(iphone));
    fetchSpy.mockImplementation(async (input) =>
      String(input).includes(mac.token)
        ? new Response('{"reason":"Unregistered"}', { status: 410 })
        : new Response('{}', { status: 200 }),
    );
    await createChannel(iphone, 'Dead');
    const row = await workerEnv.DB.prepare('SELECT apns_token FROM devices WHERE device_secret = ?')
      .bind(mac.secret)
      .first<{ apns_token: string }>();
    expect(row!.apns_token).toBe('');
  });

  it('one failed silent push does not stop the others, and the API call still succeeds', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const watch = await newDevice('watchos');
    await claim(mac, await pairCodeOf(iphone));
    await claim(watch, await pairCodeOf(iphone));
    fetchSpy.mockImplementation(async (input) => {
      if (String(input).includes(mac.token)) throw new TypeError('network down');
      return new Response('{}', { status: 200 });
    });
    const res = await api(iphone, '/v1/channels', { method: 'POST', json: { name: 'Resilient' } });
    expect(res.status).toBe(201);
    expect(pushesTo(watch)).toHaveLength(1);
  });

  it('without APNs secrets the API works and nothing is sent', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    await claim(mac, await pairCodeOf(iphone));
    fetchSpy.mockClear();
    const res = await call('/v1/channels', { method: 'POST', secret: iphone.secret, json: { name: 'Quiet' } });
    expect(res.status).toBe(201);
    expect(pushes()).toEqual([]);
  });

  it('subrequest budget: 10 devices with dead tokens make at most 9 silent pushes and clear all 9 tokens', async () => {
    const source = await newDevice('ios');
    const members: Device[] = [];
    for (let i = 0; i < 9; i++) {
      const member = await newDevice('macos');
      members.push(member);
      expect((await claim(member, await pairCodeOf(source))).status).toBe(200);
    }
    fetchSpy.mockImplementation(async () => new Response('{"reason":"Unregistered"}', { status: 410 }));
    fetchSpy.mockClear();
    await createChannel(source, 'Budget');
    expect(pushes()).toHaveLength(9);
    for (const member of members) {
      const row = await workerEnv.DB.prepare('SELECT apns_token FROM devices WHERE device_secret = ?')
        .bind(member.secret)
        .first<{ apns_token: string }>();
      expect(row!.apns_token).toBe('');
    }
  });
});

// ---------------------------------------------------------------------------
// Security
// ---------------------------------------------------------------------------

describe('security', () => {
  it('a stranger with a valid secret sees and changes nothing of another group', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    await claim(mac, await pairCodeOf(iphone));
    const channel = await createChannel(iphone, 'Group only');
    const stranger = await newDevice('watchos');

    expect(await listChannels(stranger)).toEqual([]);
    expect((await listDevices(stranger)).json.devices.map((d: { platform: string }) => d.platform)).toEqual(['watchos']);
    expect((await unlink(stranger, await publicIdOf(iphone))).status).toBe(404);
    expect((await unlink(stranger, await publicIdOf(mac))).status).toBe(404);
    expect(
      (await api(stranger, `/v1/channels/${channel.hook_token}/snooze`, { method: 'PATCH', json: { until_unix: nowS() + 60 } }))
        .status,
    ).toBe(404);
    expect((await api(stranger, `/v1/channels/${channel.hook_token}`, { method: 'DELETE' })).status).toBe(404);
    expect((await listChannels(iphone)).map((c) => c.name)).toEqual(['Group only']);
    expect((await listChannels(mac)).map((c) => c.name)).toEqual(['Group only']);
  });

  it('no response contains another device secret, APNs token or internal group id', async () => {
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const watch = await newDevice('watchos');
    const responses: CallResult[] = [];
    responses.push(await api(iphone, '/v1/sync/pair-code', { method: 'POST' }));
    const code = responses[0]!.json.code as string;
    responses.push(await claim(mac, code));
    responses.push(await claim(watch, code));
    responses.push(await createChannel(iphone, 'Leak check').then((json) => ({ status: 201, text: JSON.stringify(json), json, headers: new Headers() }) as CallResult));
    responses.push(await listDevices(iphone));
    responses.push(await listDevices(mac));
    responses.push(await api(mac, '/v1/channels'));
    const group = await groupIdOf(iphone);

    const secrets = [iphone, mac, watch];
    for (const res of responses) {
      for (const dev of secrets) {
        if (res.text.includes(dev.token)) throw new Error('an APNs token leaked');
      }
      expect(res.text).not.toContain(group!);
    }
    // A device may see its own secret only if an endpoint echoes it, which none does.
    for (const res of responses) {
      for (const dev of secrets) expect(res.text).not.toContain(dev.secret);
    }
  });

  it('logs never contain a pair code, a device secret, an APNs token or a full hook token', async () => {
    const logged: string[] = [];
    for (const level of ['log', 'info', 'warn', 'error'] as const) {
      vi.spyOn(console, level).mockImplementation((...args: any[]) => {
        logged.push(args.map(String).join(' '));
      });
    }
    const iphone = await newDevice('ios');
    const mac = await newDevice('macos');
    const code = await pairCodeOf(iphone);
    await claim(mac, code);
    const channel = await createChannel(iphone, 'Logged');
    await call(`/h/${channel.hook_token}`, { method: 'POST', raw: 'x', contentType: 'text/plain', env: apnsEnv });
    await unlink(iphone, await publicIdOf(mac));

    const all = logged.join('\n');
    expect(logged.length).toBeGreaterThan(0);
    expect(all).not.toContain(code);
    expect(all).not.toContain(code.replace('-', ''));
    for (const dev of [iphone, mac]) {
      expect(all).not.toContain(dev.secret);
      expect(all).not.toContain(dev.token);
    }
    expect(all).not.toContain(channel.hook_token);
  });
});
