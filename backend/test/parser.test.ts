import { describe, expect, it } from 'vitest';
import { normalizeLevel, parseWebhook, type ParseInput } from '../src/services/parser';

const NO_QUERY = new URLSearchParams();

function input(partial: Partial<ParseInput> & Pick<ParseInput, 'bodyText'>): ParseInput {
  return {
    method: 'POST',
    contentType: 'text/plain',
    query: NO_QUERY,
    channelName: 'Prod',
    ...partial,
  };
}

function json(value: unknown, query: URLSearchParams = NO_QUERY): ParseInput {
  return input({
    contentType: 'application/json',
    bodyText: JSON.stringify(value),
    query,
  });
}

describe('normalizeLevel', () => {
  it.each([
    ['red', 'red'],
    ['error', 'red'],
    ['err', 'red'],
    ['critical', 'red'],
    ['crit', 'red'],
    ['fatal', 'red'],
    ['alert', 'red'],
    ['firing', 'red'],
    ['alerting', 'red'],
    ['down', 'red'],
    ['fail', 'red'],
    ['failed', 'red'],
    ['yellow', 'yellow'],
    ['warn', 'yellow'],
    ['warning', 'yellow'],
    ['degraded', 'yellow'],
    ['pending', 'yellow'],
    ['green', 'green'],
    ['ok', 'green'],
    ['info', 'green'],
    ['success', 'green'],
    ['resolved', 'green'],
    ['up', 'green'],
    ['something-else', 'green'],
  ])('maps "%s" to %s', (raw, expected) => {
    expect(normalizeLevel(raw)).toBe(expected);
  });

  it('is case-insensitive and trims whitespace', () => {
    expect(normalizeLevel('  ERROR ')).toBe('red');
    expect(normalizeLevel('Warning')).toBe('yellow');
  });

  it.each([[undefined], [null], [200], [0], [{}], [[]], [true]])(
    'treats non-string or missing value %j as green without throwing',
    (raw) => {
      expect(normalizeLevel(raw)).toBe('green');
    },
  );
});

describe('parseWebhook: plain text', () => {
  // Contract change (rich notifications): a single short line is the title; the body stays empty.
  it('uses a single short line as the title, with no body', () => {
    const result = parseWebhook(input({ bodyText: '  disk full  ' }));
    expect(result).toMatchObject({ title: 'disk full', body: '', level: 'green', url: null, card: { template: 'text' } });
  });

  it('takes the first line as title and the rest as body', () => {
    const result = parseWebhook(input({ bodyText: 'Backup done\nsize 12 GB\nall files' }));
    expect(result).toMatchObject({ title: 'Backup done', body: 'size 12 GB\nall files', card: { template: 'text', text: 'size 12 GB\nall files' } });
  });

  it('uses the channel name as title when the first line is longer than 80 characters', () => {
    const long = 'x'.repeat(81);
    const result = parseWebhook(input({ bodyText: `${long}\nrest` }));
    expect(result).toMatchObject({ title: 'Prod', body: `${long}\nrest` });
  });

  it('reads ?title and ?level from the query', () => {
    const query = new URLSearchParams('title=Backup&level=yellow');
    const result = parseWebhook(input({ bodyText: 'slow', query }));
    expect(result).toMatchObject({ title: 'Backup', body: 'slow', level: 'yellow' });
  });

  it('truncates text bodies to 500 characters', () => {
    const result = parseWebhook(input({ bodyText: 'a'.repeat(600) }));
    expect(result.body.length).toBe(500);
  });

  it('counts characters, not bytes, when truncating multibyte text', () => {
    const result = parseWebhook(input({ bodyText: '😀'.repeat(600) }));
    expect(Array.from(result.body).length).toBe(500);
    expect(result.body).not.toContain('\uFFFD');
  });

  it('uses the default body for an empty POST', () => {
    const result = parseWebhook(input({ bodyText: '   ' }));
    expect(result.body).toBe('Webhook event received.');
    expect(result.title).toBe('Prod');
  });

  it('treats unknown content types as text', () => {
    const result = parseWebhook(input({ contentType: 'text/html', bodyText: '<b>hi</b>' }));
    expect(result).toMatchObject({ title: '<b>hi</b>', body: '' });
  });

  it('treats a missing content type as text', () => {
    const result = parseWebhook(input({ contentType: null, bodyText: 'no type' }));
    expect(result).toMatchObject({ title: 'no type', body: '' });
  });
});

describe('parseWebhook: GET and empty requests', () => {
  it('reads title, body and level from the query', () => {
    const query = new URLSearchParams('title=Cron&body=finished&level=red&url=https://a.test/x');
    const result = parseWebhook(input({ method: 'GET', contentType: null, bodyText: '', query }));
    expect(result).toMatchObject({ title: 'Cron', body: 'finished', level: 'red', url: 'https://a.test/x' });
  });

  it('falls back to ?message and ?msg for the body', () => {
    const withMessage = parseWebhook(
      input({ method: 'GET', contentType: null, bodyText: '', query: new URLSearchParams('message=m1') }),
    );
    const withMsg = parseWebhook(
      input({ method: 'GET', contentType: null, bodyText: '', query: new URLSearchParams('msg=m2') }),
    );
    expect(withMessage.body).toBe('m1');
    expect(withMsg.body).toBe('m2');
  });

  it('uses the default body for a bare GET', () => {
    const result = parseWebhook(input({ method: 'GET', contentType: null, bodyText: '' }));
    expect(result.title).toBe('Prod');
    expect(result.body).toBe('Webhook event received.');
  });

  it('lets the query level override a JSON level', () => {
    const result = parseWebhook(
      json({ level: 'green', title: 'x', message: 'y' }, new URLSearchParams('level=red')),
    );
    expect(result.level).toBe('red');
  });
});

describe('parseWebhook: form-urlencoded', () => {
  const FORM = 'application/x-www-form-urlencoded';

  it('keeps plain text sent by a bare `curl -d`', () => {
    const event = parseWebhook(input({ contentType: FORM, bodyText: 'Backup kész: 100% & rendben' }));
    expect(event).toMatchObject({ title: 'Backup kész: 100% & rendben', body: '', level: 'green' });
  });

  it('reads JSON sent by `curl -d` without a content type header', () => {
    const event = parseWebhook(input({ contentType: FORM, bodyText: '{"level":"red","title":"DB","body":"le&állt"}' }));
    expect(event).toMatchObject({ title: 'DB', body: 'le&állt', level: 'red' });
  });

  it('uses ?title when the body has none', () => {
    const event = parseWebhook(json({ message: 'x' }, new URLSearchParams('title=Deploy')));
    expect(event.title).toBe('Deploy');
  });

  it('reads title and message fields', () => {
    const result = parseWebhook(
      input({
        contentType: 'application/x-www-form-urlencoded',
        bodyText: 'title=Deploy&message=done+ok',
      }),
    );
    expect(result).toMatchObject({ title: 'Deploy', body: 'done ok', level: 'green' });
  });
});

describe('parseWebhook: JSON standard fields', () => {
  it('reads title/message and a yellow level from "warn"', () => {
    expect(parseWebhook(json({ title: 'Deploy', message: 'slow', level: 'warn' }))).toMatchObject({
      title: 'Deploy',
      body: 'slow',
      level: 'yellow',
    });
  });

  it('reads subject/text', () => {
    expect(parseWebhook(json({ subject: 'S', text: 'T' }))).toMatchObject({ title: 'S', body: 'T' });
  });

  it('reads event/description', () => {
    expect(parseWebhook(json({ event: 'ev', description: 'd' }))).toMatchObject({
      title: 'ev',
      body: 'd',
    });
  });

  it('falls back to text when the JSON is invalid', () => {
    const result = parseWebhook(
      input({ contentType: 'application/json', bodyText: '{"title": oops' }),
    );
    expect(result).toMatchObject({ title: '{"title": oops', body: '' });
  });

  it('keeps a valid http(s) url from the JSON', () => {
    expect(parseWebhook(json({ message: 'm', url: 'https://example.com/logs' })).url).toBe(
      'https://example.com/logs',
    );
    expect(parseWebhook(json({ message: 'm', link: 'http://a.test/x' })).url).toBe('http://a.test/x');
  });

  it('drops non-http(s) urls', () => {
    expect(parseWebhook(json({ message: 'm', url: 'javascript:alert(1)' })).url).toBeNull();
    expect(parseWebhook(json({ message: 'm', url: 'file:///etc/passwd' })).url).toBeNull();
  });

  it('uses ?url= when the JSON has none', () => {
    const result = parseWebhook(json({ message: 'm' }, new URLSearchParams('url=https://q.test')));
    expect(result.url).toBe('https://q.test');
  });

  it('truncates titles to 120 characters', () => {
    const result = parseWebhook(json({ title: 't'.repeat(500), message: 'm' }));
    expect(result.title.length).toBeLessThanOrEqual(120);
  });
});

describe('parseWebhook: unknown JSON', () => {
  // Contract change: the generic reader names the event from `service` and humanises the other keys
  // as fields (upper-case labels) instead of a "key: value" summary.
  it('names the event from a name-like key and humanises the other keys', () => {
    const result = parseWebhook(json({ service: 'api', code: 500, ok: false, nested: { a: 1 } }));
    expect(result.title).toBe('api');
    expect(result.level).toBe('green');
    expect(result.card?.fields).toEqual(expect.arrayContaining([{ k: 'CODE', v: '500' }, { k: 'OK', v: 'no' }]));
    expect(result.body.length).toBeLessThanOrEqual(240);
  });

  it('caps the summary at 240 characters', () => {
    const big: Record<string, string> = {};
    for (let i = 0; i < 100; i++) big[`k${i}`] = 'v'.repeat(20);
    expect(Array.from(parseWebhook(json(big)).body).length).toBeLessThanOrEqual(240);
  });

  it('does not treat a numeric top-level status as a level', () => {
    const result = parseWebhook(json({ status: 500, msg: 'upstream' }));
    expect(result.level).toBe('green');
    expect(result.body).toBe('upstream');
  });

  it('reads a JSON array by its first object and never shows raw JSON', () => {
    expect(parseWebhook(json([1, 2])).body).toBe('1, 2');
    const list = parseWebhook(json([{ job: 'backup', status: 'failed', host: 'nas' }, { job: 'b' }]));
    expect(list).toMatchObject({ title: 'backup failed', body: 'nas · 2 items', level: 'red' });
    expect(parseWebhook(json('hello')).body).toBe('hello');
  });
});

describe('parseWebhook: provider detection', () => {
  it('GitHub push: repository as title, commit message as body', () => {
    const result = parseWebhook(
      json({ repository: { full_name: 'acme/api' }, head_commit: { message: 'fix: retry' } }),
    );
    expect(result).toMatchObject({ title: 'Someone pushed 1 commit', body: 'fix: retry', level: 'green' });
  });

  // Contract change: the title names the workflow and outcome; the body is the commit subject.
  it.each([
    ['failure', 'red', 'CI failed'],
    ['timed_out', 'red', 'CI timed out'],
    ['success', 'green', 'CI passed'],
  ])('GitHub workflow_run %s is %s', (conclusion, level, title) => {
    const event = parseWebhook(
      json({ action: 'completed', repository: { full_name: 'a/b' }, workflow_run: { name: 'CI', status: 'completed', conclusion } }),
    );
    expect(event).toMatchObject({ title, level, subtitle: expect.stringMatching(/^GitHub · /) });
  });

  it('GitHub pull request: number, action and the PR title as body', () => {
    const result = parseWebhook(
      json({ action: 'opened', repository: { full_name: 'acme/api' }, pull_request: { number: 7, title: 'Add X' } }),
    );
    expect(result).toMatchObject({ title: 'PR #7 opened', body: 'Add X' });
  });

  it('GitHub issue: number, action and the issue title as body', () => {
    const result = parseWebhook(
      json({ action: 'opened', repository: { full_name: 'acme/api' }, issue: { number: 5, title: 'Bug' } }),
    );
    expect(result).toMatchObject({ title: 'Issue #5 opened', body: 'Bug' });
  });

  it('Grafana alerting is red, ok is green', () => {
    expect(
      parseWebhook(json({ title: 'High CPU', state: 'alerting', message: 'CPU > 90%' })),
    ).toMatchObject({ title: 'High CPU', body: 'CPU > 90%', level: 'red' });
    expect(
      parseWebhook(json({ title: 'High CPU', state: 'ok', message: 'recovered' })),
    ).toMatchObject({ level: 'green', body: 'recovered' });
  });

  it('Grafana / Alertmanager status firing is red', () => {
    expect(parseWebhook(json({ title: 'x', status: 'firing', message: 'm' })).level).toBe('red');
  });

  it('Uptime Kuma: heartbeat.status 0 is red, 1 green, 2 yellow', () => {
    const base = { monitor: { name: 'API' }, msg: 'timeout' };
    expect(parseWebhook(json({ ...base, heartbeat: { status: 0 } }))).toMatchObject({
      title: 'API is down',
      body: 'timeout',
      level: 'red',
    });
    expect(parseWebhook(json({ ...base, heartbeat: { status: 1 } })).level).toBe('green');
    expect(parseWebhook(json({ ...base, heartbeat: { status: 2 } })).level).toBe('yellow');
  });

  it('Uptime Kuma: string statuses and unknown numbers do not crash', () => {
    const base = { monitor: { name: 'API' }, msg: 'm' };
    expect(parseWebhook(json({ ...base, heartbeat: { status: '0' } })).level).toBe('red');
    expect(parseWebhook(json({ ...base, heartbeat: { status: 99 } })).level).toBe('green');
    expect(parseWebhook(json({ ...base, heartbeat: { status: null } })).level).toBe('green');
  });
});
