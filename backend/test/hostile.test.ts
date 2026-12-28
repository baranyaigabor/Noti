import { describe, expect, it } from 'vitest';
import { parseWebhook, type ParseInput } from '../src/services/parser';
import { buildApnsPayload, MAX_APNS_PAYLOAD_BYTES } from '../src/services/payload';
import { utf8Length } from '../src/services/text';

function run(bodyText: string, contentType: string | null = 'application/json', search = ''): ReturnType<typeof parseWebhook> {
  const input: ParseInput = {
    method: 'POST',
    contentType,
    bodyText,
    query: new URLSearchParams(search),
    channelName: 'Prod',
  };
  return parseWebhook(input);
}

describe('parseWebhook never throws', () => {
  const hostile = [
    '',
    'null',
    'true',
    '[]',
    '[null, 1, "x", {"labels": null}]',
    '"just a string"',
    '{',
    '{"title": oops',
    '{"__proto__": {"polluted": true}}',
    '{"constructor": {"prototype": {"polluted": true}}}',
    '{"card": {"template": "__proto__", "fields": [{"k": "__proto__", "v": "x"}]}}',
    '{"alerts": [null, 1, {"labels": null}, {"labels": {"alertname": 7}}]}',
    '{"data": {"image": "javascript:alert(1)", "url": "file:///etc/passwd"}, "title": "t"}',
    '{"repository": {"full_name": 42}, "workflow_run": "x"}',
    '{"type": "payment_intent.succeeded", "data": {"object": {"amount": "1", "currency": 5}}}',
    '{"heartbeat": {"status": "NaN"}, "monitor": []}',
    '{"embeds": [{"color": 1e308, "fields": [null, {"name": {}, "value": []}]}]}',
    '{"text": "x", "attachments": [{"color": "#zzz", "fields": "nope"}]}',
    '{"notification_type": "MEDIA_PENDING", "media": {"tmdbId": -1}, "request": 3, "extra": [{}]}',
    '{"source": "WideAwake", "details": [null, {"label": 1}], "severity": ["x"]}',
    '{"source": "NodeStats", "rule": {"threshold": "90"}, "transition": "triggered", "value": "96"}',
    '{"job": {"nested": {"deep": {"deeper": 1}}}, "status": ["ok"]}',
    `{"title": "${'t'.repeat(10_000)}", "message": "${'m'.repeat(10_000)}"}`,
  ];

  it.each(hostile)('handles %j without throwing', (body) => {
    const event = run(body);
    expect(typeof event.title).toBe('string');
    expect(typeof event.body).toBe('string');
    expect(['red', 'yellow', 'green']).toContain(event.level);
    expect(() => JSON.parse(buildApnsPayload({ ...event, channelName: 'Prod', hookToken: `wh_${'a'.repeat(64)}`, eventId: 'e', sentAt: 1 }))).not.toThrow();
  });

  it('every non-JSON body type is handled too', () => {
    for (const contentType of ['text/plain', 'text/html', null, 'application/x-www-form-urlencoded', 'application/vnd.x+json']) {
      expect(() => run('{"title": "x"', contentType)).not.toThrow();
      expect(() => run('\u0000\u0001 garbage \ud800', contentType)).not.toThrow();
    }
  });

  it('a fuzz loop over random JSON-ish text never throws and always gives a valid payload', () => {
    const pieces = ['{', '}', '[', ']', '"', ':', ',', 'null', 'true', '1e400', '-0', '"title"', '"card"', '"source"', '"NodeStats"', '"type"', '"data"', '"alerts"', '\\u0000', '\\ud800'];
    let seed = 99;
    const rnd = (n: number): number => {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed % n;
    };
    for (let i = 0; i < 300; i++) {
      const body = Array.from({ length: 1 + rnd(40) }, () => pieces[rnd(pieces.length)]).join('');
      const event = run(body);
      const json = buildApnsPayload({ ...event, channelName: 'Prod', hookToken: `wh_${'a'.repeat(64)}`, eventId: 'e', sentAt: 1 });
      expect(utf8Length(json)).toBeLessThanOrEqual(MAX_APNS_PAYLOAD_BYTES);
      expect(() => JSON.parse(json)).not.toThrow();
    }
  });

  it('inherited names are never looked up as labels', () => {
    const wide = run(JSON.stringify({ source: 'WideAwake', event: 'lowBattery', severity: 'constructor', host: 'Mac' }));
    expect(wide.subtitle).toBe('WideAwake · Info');
    const node = run(JSON.stringify({ source: 'NodeStats', metric: { key: 'constructor' }, rule: { id: 'r', kind: 'high', threshold: 90 }, transition: 'triggered', value: 96 }));
    expect(node.title).toBe('Constructor 96');
    expect(typeof node.title).toBe('string');
  });

  it('prototype keys do not pollute anything', () => {
    run('{"__proto__": {"polluted": true}, "constructor": {"prototype": {"polluted2": true}}, "title": "x"}');
    expect(Object.prototype).not.toHaveProperty('polluted');
    expect(Object.prototype).not.toHaveProperty('polluted2');
    expect(({} as Record<string, unknown>).polluted).toBeUndefined();
  });

  it('deep nesting and very large arrays are bounded', () => {
    const deep = `${'['.repeat(3000)}${']'.repeat(3000)}`;
    expect(() => run(deep)).not.toThrow();
    const many = JSON.stringify({ job: 'x', status: 'ok', items: Array.from({ length: 5000 }, (_, i) => i) });
    const event = run(many);
    expect(event.card?.fields?.length ?? 0).toBeLessThanOrEqual(6);
  });

  it('an https-only image, a http(s)-only link, and a mention of a secret key never reach the output', () => {
    const event = run(JSON.stringify({ title: 'Door', message: 'x', data: { image: 'javascript:alert(1)', url: 'javascript:alert(2)' } }));
    expect(event.url).toBeNull();
    expect(event.card?.image).toBeUndefined();
    const secret = run(JSON.stringify({ job: 'sync', status: 'ok', password: 'hunter2', access_token: 'abc' }));
    expect(JSON.stringify(secret)).not.toContain('hunter2');
    expect(JSON.stringify(secret)).not.toContain('abc');
  });

  it('a query level still overrides the payload level, and an invalid query url is dropped', () => {
    const event = run(JSON.stringify({ title: 'x', level: 'green' }), 'application/json', 'level=red&url=javascript:alert(1)');
    expect(event.level).toBe('red');
    expect(event.url).toBeNull();
  });
});
