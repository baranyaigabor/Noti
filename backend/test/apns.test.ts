import { describe, expect, it } from 'vitest';
import {
  apnsHost,
  buildApnsJwt,
  loadApnsConfig,
  normalizePrivateKey,
  type ApnsConfig,
} from '../src/services/apns';

async function makeKey(): Promise<{ pem: string; publicKey: CryptoKey }> {
  const pair = (await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify'])) as CryptoKeyPair;
  const pkcs8 = new Uint8Array((await crypto.subtle.exportKey('pkcs8', pair.privateKey)) as ArrayBuffer);
  let binary = '';
  for (const byte of pkcs8) binary += String.fromCharCode(byte);
  const b64 = btoa(binary).match(/.{1,64}/g)?.join('\n') ?? '';
  return {
    pem: `-----BEGIN PRIVATE KEY-----\n${b64}\n-----END PRIVATE KEY-----\n`,
    publicKey: pair.publicKey,
  };
}

function b64urlDecode(segment: string): Uint8Array {
  const b64 = segment.replace(/-/g, '+').replace(/_/g, '/').padEnd(Math.ceil(segment.length / 4) * 4, '=');
  return Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
}

describe('normalizePrivateKey', () => {
  it('turns \\n escapes into real newlines and strips quotes and CRLF', () => {
    const escaped = '"-----BEGIN PRIVATE KEY-----\\nABC\\n-----END PRIVATE KEY-----"';
    expect(normalizePrivateKey(escaped)).toBe('-----BEGIN PRIVATE KEY-----\nABC\n-----END PRIVATE KEY-----\n');
    expect(normalizePrivateKey('-----BEGIN PRIVATE KEY-----\r\nABC\r\n-----END PRIVATE KEY-----')).toBe(
      '-----BEGIN PRIVATE KEY-----\nABC\n-----END PRIVATE KEY-----\n',
    );
  });

  it('keeps an already multiline PEM intact', () => {
    const pem = '-----BEGIN PRIVATE KEY-----\nABC\n-----END PRIVATE KEY-----\n';
    expect(normalizePrivateKey(pem)).toBe(pem);
  });
});

describe('loadApnsConfig', () => {
  it('reports every missing secret by name and never the values', () => {
    const result = loadApnsConfig({ APNS_KEY_ID: 'KEYID1234' } as never);
    expect(result).toEqual({ ok: false, missing: ['APNS_KEY_P8', 'APNS_TEAM_ID'] });
  });

  it('accepts a complete configuration with escaped newlines', async () => {
    const { pem } = await makeKey();
    const result = loadApnsConfig({
      APNS_KEY_P8: pem.replace(/\n/g, '\\n'),
      APNS_KEY_ID: 'KEYID1234',
      APNS_TEAM_ID: 'TEAM123456',
    } as never);
    expect(result.ok).toBe(true);
    if (result.ok) {
      expect(result.config.keyId).toBe('KEYID1234');
      expect(result.config.teamId).toBe('TEAM123456');
      expect(result.config.privateKeyPem).toContain('\n');
    }
  });
});

describe('apnsHost', () => {
  it('maps environments to the Apple hosts', () => {
    expect(apnsHost('production')).toBe('api.push.apple.com');
    expect(apnsHost('sandbox')).toBe('api.sandbox.push.apple.com');
  });
});

describe('buildApnsJwt', () => {
  it('produces a verifiable ES256 JWT with kid and iss', async () => {
    const { pem, publicKey } = await makeKey();
    const config: ApnsConfig = { keyId: 'KEYID1234', teamId: 'TEAM123456', privateKeyPem: pem };
    const now = 1_766_900_000;
    const token = await buildApnsJwt(config, now);
    const [h, p, s] = token.split('.');
    expect(JSON.parse(new TextDecoder().decode(b64urlDecode(h!)))).toEqual({ alg: 'ES256', kid: 'KEYID1234' });
    expect(JSON.parse(new TextDecoder().decode(b64urlDecode(p!)))).toEqual({ iss: 'TEAM123456', iat: now });
    const valid = await crypto.subtle.verify(
      { name: 'ECDSA', hash: 'SHA-256' },
      publicKey,
      b64urlDecode(s!),
      new TextEncoder().encode(`${h}.${p}`),
    );
    expect(valid).toBe(true);
    expect(b64urlDecode(s!).length).toBe(64);
  });

  it('reuses the token within 45 minutes and rotates after', async () => {
    const { pem } = await makeKey();
    const config: ApnsConfig = { keyId: 'KEYID5678', teamId: 'TEAM123456', privateKeyPem: pem };
    const first = await buildApnsJwt(config, 1_000_000);
    expect(await buildApnsJwt(config, 1_000_000 + 60 * 20)).toBe(first);
    expect(await buildApnsJwt(config, 1_000_000 + 60 * 46)).not.toBe(first);
  });
});
