import { describe, expect, it } from 'vitest';
import { buildApnsPayload, MAX_APNS_PAYLOAD_BYTES, type ApnsPayloadInput } from '../src/services/payload';
import { collapseIdFor } from '../src/services/incident';
import { parseWebhook, type ParseInput } from '../src/services/parser';
import { utf8Length } from '../src/services/text';
import type { Card } from '../src/services/card';

const HOOK = `wh_${'a'.repeat(64)}`;
const OTHER_HOOK = `wh_${'b'.repeat(64)}`;

function base(partial: Partial<ApnsPayloadInput> = {}): ApnsPayloadInput {
  return {
    title: 'Prod',
    body: 'ok',
    channelName: 'Prod',
    level: 'green',
    url: null,
    hookToken: HOOK,
    eventId: '6f1c2b7e-0000-4000-8000-000000000000',
    sentAt: 1_766_900_123,
    ...partial,
  };
}

const CARD: Card = {
  template: 'metric',
  source: 'NodeStats',
  badge: 'CRITICAL',
  label: 'CPU USAGE',
  value: '96.4%',
  bar: { value: 96.4, min: 0, max: 100, limit: 90, unit: '%' },
  fields: [
    { k: 'NODE', v: 'home-server' },
    { k: 'LIMIT', v: '90%' },
  ],
};

describe('buildApnsPayload: rich fields', () => {
  it('adds subtitle to alert, thread-id as the hook token, open_path and card to noti', () => {
    const payload = JSON.parse(
      buildApnsPayload(base({ subtitle: 'NodeStats · Critical', openPath: '/requests', card: CARD })),
    );
    expect(payload.aps.alert).toEqual({ title: 'Prod', subtitle: 'NodeStats · Critical', body: 'ok' });
    expect(payload.aps['thread-id']).toBe(HOOK);
    expect(payload.aps.category).toBe('NOTI_ALERT');
    expect(payload.noti.open_path).toBe('/requests');
    expect(payload.noti.card).toEqual(CARD);
  });

  it('leaves subtitle, open_path and card out when they are empty', () => {
    const payload = JSON.parse(buildApnsPayload(base({ subtitle: null, openPath: null, card: null })));
    expect(payload.aps.alert).toEqual({ title: 'Prod', body: 'ok' });
    expect(payload.noti).not.toHaveProperty('open_path');
    expect(payload.noti).not.toHaveProperty('card');
  });

  it('interruption-level is unchanged: time-sensitive for red only', () => {
    expect(JSON.parse(buildApnsPayload(base({ level: 'red', card: CARD }))).aps['interruption-level']).toBe('time-sensitive');
    expect(JSON.parse(buildApnsPayload(base({ level: 'yellow', card: CARD }))).aps['interruption-level']).toBe('active');
  });
});

describe('buildApnsPayload: shrink order', () => {
  const fat: Card = {
    template: 'error',
    badge: 'ERROR',
    text: 'e'.repeat(500),
    code: { lines: [{ n: 1, t: 'c'.repeat(160) }, { n: 2, t: 'd'.repeat(160) }] },
    fields: Array.from({ length: 6 }, (_, i) => ({ k: `K${i}`, v: 'v'.repeat(80) })),
    image: `https://img.example/${'i'.repeat(400)}`,
  };

  it('drops card.code first when only a little is too big', () => {
    const body = 'b'.repeat(1900);
    const json = buildApnsPayload(base({ body, card: fat, url: 'https://example.com/u' }));
    const payload = JSON.parse(json);
    expect(utf8Length(json)).toBeLessThanOrEqual(MAX_APNS_PAYLOAD_BYTES);
    expect(payload.noti.card.code).toBeUndefined();
    expect(payload.noti.card.text).toBeDefined();
    expect(payload.noti.url).toBe('https://example.com/u');
  });

  it('over the limit, the card text goes before the url and the body', () => {
    // Body 2000 bytes plus a 2000-byte card text: together over 4096, so the shrink must run.
    const json = buildApnsPayload(
      base({ body: 'b'.repeat(2000), card: { template: 'text', text: '😀'.repeat(500) }, url: 'https://example.com/u' }),
    );
    const payload = JSON.parse(json);
    expect(utf8Length(json)).toBeLessThanOrEqual(MAX_APNS_PAYLOAD_BYTES);
    expect(payload.noti.card).toBeUndefined();
    expect(payload.noti.url).toBe('https://example.com/u');
    expect(payload.aps.alert.body).toBe('b'.repeat(2000));
  });

  it('a card left with nothing to show is dropped, not sent as a bare template', () => {
    const onlyText: Card = { template: 'message', text: 'x'.repeat(4500) };
    const json = buildApnsPayload(base({ body: 'small', card: onlyText }));
    const payload = JSON.parse(json);
    expect(utf8Length(json)).toBeLessThanOrEqual(MAX_APNS_PAYLOAD_BYTES);
    expect(payload.noti.card).toBeUndefined();
  });

  it('a card that keeps fields after the text went is data', () => {
    const card: Card = { template: 'message', text: 'x'.repeat(4500), fields: [{ k: 'HOST', v: 'nas' }] };
    const payload = JSON.parse(buildApnsPayload(base({ body: 'small', card })));
    expect(payload.noti.card).toEqual({ template: 'data', fields: [{ k: 'HOST', v: 'nas' }] });
  });

  it('the whole payload stays within 4096 bytes and valid JSON for huge multibyte values', () => {
    const json = buildApnsPayload(
      base({
        title: '😀'.repeat(300),
        subtitle: 'ő'.repeat(300),
        body: '😀'.repeat(2000),
        channelName: '中'.repeat(300),
        url: `https://example.com/${'ő'.repeat(1500)}`,
        openPath: `/${'a'.repeat(190)}`,
        card: fat,
      }),
    );
    expect(utf8Length(json)).toBeLessThanOrEqual(MAX_APNS_PAYLOAD_BYTES);
    expect(() => JSON.parse(json)).not.toThrow();
    expect(json).not.toContain('\uFFFD');
  });

  it('holds the limit for many pseudo-random cards, subtitles and paths', () => {
    const alphabet = ['a', 'ő', '😀', '\u0001', '"', '\\', ' ', '中', '\n'];
    let seed = 7;
    const rnd = (n: number): number => {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed % n;
    };
    const pick = (len: number): string => Array.from({ length: len }, () => alphabet[rnd(alphabet.length)]).join('');
    for (let i = 0; i < 200; i++) {
      const card: Card = {
        template: 'data',
        text: pick(rnd(900)),
        fields: Array.from({ length: rnd(7) }, () => ({ k: pick(rnd(30)), v: pick(rnd(120)) })),
        image: rnd(2) === 0 ? `https://img.test/${pick(rnd(800))}` : undefined,
        code: rnd(2) === 0 ? { lines: [{ n: 1, t: pick(rnd(300)) }] } : undefined,
      };
      const json = buildApnsPayload(
        base({
          title: pick(rnd(300)),
          subtitle: pick(rnd(300)),
          body: pick(rnd(3000)),
          channelName: pick(rnd(300)),
          url: rnd(2) === 0 ? `https://x.test/${pick(rnd(2500))}` : null,
          openPath: rnd(2) === 0 ? `/${pick(rnd(200))}` : null,
          card,
        }),
      );
      expect(utf8Length(json)).toBeLessThanOrEqual(MAX_APNS_PAYLOAD_BYTES);
      expect(() => JSON.parse(json)).not.toThrow();
    }
  });
});

describe('incident key and apns-collapse-id', () => {
  const nodeEvent = (transition: 'triggered' | 'recovered', value: number): ParseInput => ({
    method: 'POST',
    contentType: 'application/json',
    bodyText: JSON.stringify({
      source: 'NodeStats',
      node: { id: 'n1', name: 'home-server' },
      metric: { key: 'cpu.usage', label: 'CPU', unit: '%' },
      rule: { id: 'rule-42', kind: 'high', metricKey: 'cpu.usage', threshold: 90, durationSeconds: 300 },
      transition,
      value,
    }),
    query: new URLSearchParams(),
    channelName: 'Home server',
  });

  it('triggered and recovered of one rule share the incident key, and so the collapse id', async () => {
    const triggered = parseWebhook(nodeEvent('triggered', 96));
    const recovered = parseWebhook(nodeEvent('recovered', 41));
    expect(triggered.incidentKey).toBe('rule-42');
    expect(recovered.incidentKey).toBe('rule-42');
    const a = await collapseIdFor(HOOK, triggered.incidentKey ?? '');
    const b = await collapseIdFor(HOOK, recovered.incidentKey ?? '');
    expect(a).toBe(b);
    expect(a).toMatch(/^[0-9a-f]{64}$/);
    expect(utf8Length(a)).toBeLessThanOrEqual(64);
  });

  it('two channels never share a collapse id for the same rule', async () => {
    const one = await collapseIdFor(HOOK, 'rule-42');
    const two = await collapseIdFor(OTHER_HOOK, 'rule-42');
    expect(one).not.toBe(two);
  });

  it('a different rule on the same channel gets a different id', async () => {
    expect(await collapseIdFor(HOOK, 'rule-42')).not.toBe(await collapseIdFor(HOOK, 'rule-43'));
  });

  it('a plain text event has no incident key: it keeps its own event id', () => {
    const event = parseWebhook({
      method: 'POST',
      contentType: 'text/plain',
      bodyText: 'deploy done',
      query: new URLSearchParams(),
      channelName: 'Prod',
    });
    expect(event.incidentKey).toBeNull();
  });
});
