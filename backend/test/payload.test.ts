import { describe, expect, it } from 'vitest';
import { buildApnsPayload, MAX_APNS_PAYLOAD_BYTES, type ApnsPayloadInput } from '../src/services/payload';
import { cutUtf8Bytes, truncateUtf8, utf8Length } from '../src/services/text';

const enc = new TextEncoder();

function base(partial: Partial<ApnsPayloadInput> = {}): ApnsPayloadInput {
  return {
    title: 'Prod',
    body: 'ok',
    channelName: 'Prod',
    level: 'green',
    url: null,
    hookToken: `wh_${'a'.repeat(64)}`,
    eventId: '6f1c2b7e-0000-4000-8000-000000000000',
    sentAt: 1_766_900_123,
    ...partial,
  };
}

describe('UTF-8 helpers', () => {
  it('returns text unchanged when it fits', () => {
    expect(truncateUtf8('héllo', 100)).toBe('héllo');
  });

  it('never splits a multibyte character, for every byte limit', () => {
    const text = 'ő'.repeat(10) + '😀'.repeat(5);
    const total = utf8Length(text);
    for (let limit = 0; limit <= total; limit++) {
      const out = truncateUtf8(text, limit);
      expect(utf8Length(out)).toBeLessThanOrEqual(limit);
      expect(out).not.toContain('\uFFFD');
      expect(text.startsWith(out)).toBe(true);
    }
  });

  it('cutUtf8Bytes keeps whole characters only', () => {
    const bytes = enc.encode('a😀b');
    expect(new TextDecoder().decode(cutUtf8Bytes(bytes, 2))).toBe('a');
    expect(new TextDecoder().decode(cutUtf8Bytes(bytes, 5))).toBe('a😀');
  });
});

describe('buildApnsPayload', () => {
  it('builds the SPEC 4.5 shape', () => {
    const payload = JSON.parse(buildApnsPayload(base()));
    expect(payload.aps).toEqual({
      alert: { title: 'Prod', body: 'ok' },
      sound: 'default',
      'mutable-content': 1,
      category: 'NOTI_ALERT',
      'interruption-level': 'active',
      // Contract change: thread-id is the hook token (one stack per channel).
      'thread-id': `wh_${'a'.repeat(64)}`,
    });
    expect(payload.noti).toEqual({
      event_id: '6f1c2b7e-0000-4000-8000-000000000000',
      hook_token: `wh_${'a'.repeat(64)}`,
      channel_name: 'Prod',
      level: 'green',
      sent_at: 1_766_900_123,
    });
  });

  it('uses time-sensitive only for red', () => {
    expect(JSON.parse(buildApnsPayload(base({ level: 'red' }))).aps['interruption-level']).toBe(
      'time-sensitive',
    );
    expect(JSON.parse(buildApnsPayload(base({ level: 'yellow' }))).aps['interruption-level']).toBe(
      'active',
    );
  });

  it('includes noti.url only when present', () => {
    expect(JSON.parse(buildApnsPayload(base({ url: 'https://example.com/logs' }))).noti.url).toBe(
      'https://example.com/logs',
    );
    expect(JSON.parse(buildApnsPayload(base())).noti.url).toBeUndefined();
  });

  it('never exceeds 4096 bytes with huge multibyte body', () => {
    const json = buildApnsPayload(base({ body: '😀'.repeat(10_000) }));
    expect(utf8Length(json)).toBeLessThanOrEqual(MAX_APNS_PAYLOAD_BYTES);
    expect(() => JSON.parse(json)).not.toThrow();
  });

  it('never exceeds 4096 bytes with max title, channel name and url', () => {
    const json = buildApnsPayload(
      base({
        title: '😀'.repeat(200),
        channelName: '😀'.repeat(64),
        url: `https://example.com/${'ő'.repeat(2000)}`,
        body: '😀'.repeat(600),
      }),
    );
    expect(utf8Length(json)).toBeLessThanOrEqual(MAX_APNS_PAYLOAD_BYTES);
    expect(() => JSON.parse(json)).not.toThrow();
  });

  it('stays within the limit when control characters expand under JSON escaping', () => {
    const json = buildApnsPayload(base({ body: '\u0001'.repeat(5000), title: '\u0002'.repeat(200) }));
    expect(utf8Length(json)).toBeLessThanOrEqual(MAX_APNS_PAYLOAD_BYTES);
    expect(() => JSON.parse(json)).not.toThrow();
  });

  it('holds the limit for 300 pseudo-random mixed inputs', () => {
    const alphabet = ['a', 'ő', '😀', '\u0001', '"', '\\', ' ', '中'];
    let seed = 42;
    const rnd = (n: number): number => {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed % n;
    };
    const pick = (len: number): string =>
      Array.from({ length: len }, () => alphabet[rnd(alphabet.length)]).join('');
    for (let i = 0; i < 300; i++) {
      const json = buildApnsPayload(
        base({
          title: pick(rnd(400)),
          body: pick(rnd(4000)),
          channelName: pick(rnd(200)),
          url: rnd(2) === 0 ? `https://x.test/${pick(rnd(3000))}` : null,
          level: rnd(2) === 0 ? 'red' : 'green',
        }),
      );
      expect(utf8Length(json)).toBeLessThanOrEqual(MAX_APNS_PAYLOAD_BYTES);
      expect(() => JSON.parse(json)).not.toThrow();
    }
  });
});
