import { describe, expect, it } from 'vitest';
import { formatBytes, formatClock, formatDateTime, formatDuration, formatMoney, formatPercent, stripMarkdown, stripSlack } from '../src/services/format';
import { sanitizeCard } from '../src/services/card';
import { discordColorToLevel, rgbToLevel, slackColorToLevel } from '../src/services/levels';
import { validHttpsUrl, validOpenPath } from '../src/services/guards';

describe('formatDuration', () => {
  it.each([
    [0, '0 s'],
    [45, '45 s'],
    [300, '5 min'],
    [318, '5 min 18 s'],
    [3720, '1 h 2 min'],
    [7200, '2 h'],
    [90_000, '1 d 1 h'],
  ])('%i seconds is %s', (seconds, expected) => {
    expect(formatDuration(seconds)).toBe(expected);
  });

  it('rejects negative, non-finite and absurd values', () => {
    expect(formatDuration(-1)).toBeNull();
    expect(formatDuration(Number.NaN)).toBeNull();
    expect(formatDuration(Number.POSITIVE_INFINITY)).toBeNull();
    expect(formatDuration(1e12)).toBeNull();
  });
});

describe('formatBytes and formatPercent', () => {
  it('bytes to the largest unit with one decimal below 10', () => {
    expect(formatBytes(12.4 * 1024 ** 3)).toBe('12.4 GB');
    expect(formatBytes(512)).toBe('512 B');
    expect(formatBytes(120 * 1024 ** 2)).toBe('120 MB');
    expect(formatBytes(-5)).toBeNull();
  });

  it('percent keeps at most one decimal', () => {
    expect(formatPercent(96)).toBe('96%');
    expect(formatPercent(96.42)).toBe('96.4%');
  });
});

describe('formatMoney', () => {
  it('forint is sent in hundredths by Stripe and shown without decimals', () => {
    expect(formatMoney(499000, 'huf')).toMatch(/^HUF\s4,990$/);
  });

  it.each([
    [4900, 'eur', '€49.00'],
    [4900, 'usd', '$49.00'],
    [4900, 'gbp', '£49.00'],
    [4900, 'jpy', '¥4,900'],
  ])('%i %s formats as %s', (amount, currency, expected) => {
    expect(formatMoney(amount, currency)).toBe(expected);
  });

  it('three-decimal currencies keep three decimals (Intl puts a no-break space after the code)', () => {
    expect(formatMoney(12345, 'bhd')).toMatch(/^BHD\s12\.345$/);
  });

  it('refuses a fractional amount, a negative one, a bad currency code', () => {
    expect(formatMoney(49.5, 'eur')).toBeNull();
    expect(formatMoney(-1, 'eur')).toBeNull();
    expect(formatMoney(100, 'euro')).toBeNull();
    expect(formatMoney(100, 12)).toBeNull();
  });
});

describe('times', () => {
  it('UTC when there is no offset or Z, the sender offset otherwise', () => {
    expect(formatClock('2026-12-28T17:15:00.000Z')).toBe('17:15 UTC');
    expect(formatClock('2026-12-28T17:15:00')).toBe('17:15 UTC');
    expect(formatClock('2026-12-28T17:15:00+02:00')).toBe('17:15');
    expect(formatDateTime('2026-12-28T18:20:00+01:00')).toBe('2026-12-28 18:20 +01:00');
    expect(formatDateTime('2026-12-28 17:20:00')).toBe('2026-12-28 17:20 UTC');
  });

  it('nonsense is not a time', () => {
    expect(formatClock('yesterday')).toBeNull();
    expect(formatDateTime('2026-13-45T99:99')).toBe('2026-13-45 99:99 UTC');
  });
});

describe('markdown and mrkdwn', () => {
  it('strips emphasis, code, links and list markers', () => {
    expect(stripMarkdown('## Title\n- **bold** and `code` and [a link](https://x.example)')).toBe('Title\nbold and code and a link');
  });

  it('strips Slack links, mentions and emphasis', () => {
    expect(stripSlack('*go* <https://x.example|here> <https://y.example> <@U123>')).toBe('go here https://y.example');
  });
});

describe('colours to levels', () => {
  it('Discord colours by hue', () => {
    expect(discordColorToLevel(0xed4245)).toBe('red');
    expect(discordColorToLevel(0xfee75c)).toBe('yellow');
    expect(discordColorToLevel(0xe67e22)).toBe('yellow');
    expect(discordColorToLevel(0x57f287)).toBe('green');
    expect(discordColorToLevel(0)).toBe('green');
    expect(discordColorToLevel(-1)).toBeNull();
    expect(discordColorToLevel('red')).toBeNull();
  });

  it('Slack keywords and hex', () => {
    expect(slackColorToLevel('good')).toBe('green');
    expect(slackColorToLevel('warning')).toBe('yellow');
    expect(slackColorToLevel('danger')).toBe('red');
    expect(slackColorToLevel('#ff0000')).toBe('red');
    expect(slackColorToLevel('#zzzzzz')).toBeNull();
    expect(rgbToLevel(128, 128, 128)).toBe('green');
  });
});

describe('guards', () => {
  it('images are https only', () => {
    expect(validHttpsUrl('https://img.example/a.jpg')).toBe('https://img.example/a.jpg');
    expect(validHttpsUrl('http://img.example/a.jpg')).toBeNull();
    expect(validHttpsUrl('javascript:alert(1)')).toBeNull();
  });

  it('open paths: one leading slash, printable ASCII', () => {
    expect(validOpenPath('/issues/4')).toBe('/issues/4');
    expect(validOpenPath('/a b')).toBeNull();
    expect(validOpenPath('/ü')).toBeNull();
    expect(validOpenPath(`/${'a'.repeat(300)}`)).toBeNull();
  });
});

describe('sanitizeCard', () => {
  it('a non-object is no card', () => {
    expect(sanitizeCard('metric')).toBeNull();
    expect(sanitizeCard([])).toBeNull();
  });

  it('an unknown template is data', () => {
    expect(sanitizeCard({ template: 'hologram', fields: [{ k: 'a', v: 'b' }] })?.template).toBe('data');
  });

  it('clamps every string and drops the bad keys', () => {
    const card = sanitizeCard({
      template: 'metric',
      badge: 'critical-and-very-long',
      value: 'x'.repeat(200),
      label: 'l'.repeat(100),
      image: 'javascript:alert(1)',
      open: 'o'.repeat(50),
      unknownKey: 'ignored',
    });
    expect(card?.badge).toBe('CRITICAL-AND-VE'.slice(0, 14));
    expect(card?.value?.length).toBe(40);
    expect(card?.label?.length).toBe(40);
    expect(card?.image).toBeUndefined();
    expect(card?.open?.length).toBe(24);
    expect(card).not.toHaveProperty('unknownKey');
  });

  it('steps must be consistent, otherwise dropped', () => {
    expect(sanitizeCard({ template: 'progress', steps: { total: 4, current: 9, state: 'running' } })?.steps).toBeUndefined();
    expect(sanitizeCard({ template: 'progress', steps: { total: 4, current: 2, state: 'exploded' } })?.steps).toBeUndefined();
    expect(sanitizeCard({ template: 'progress', steps: { total: 4, current: 2, state: 'done' } })?.steps).toEqual({
      total: 4,
      current: 2,
      state: 'done',
    });
  });

  it('bar: values clamped into range, bad limit dropped', () => {
    expect(sanitizeCard({ template: 'metric', bar: { value: -20, min: 0, max: 100, limit: 500 } })?.bar).toEqual({
      value: 0,
      min: 0,
      max: 100,
    });
  });

  it('code: at most five lines, mark only when it names a line', () => {
    const lines = Array.from({ length: 8 }, (_, i) => ({ n: i + 1, t: `line ${i + 1}` }));
    const card = sanitizeCard({ template: 'error', text: 'x', code: { lines, mark: 4 } });
    expect(card?.code?.lines).toHaveLength(5);
    expect(card?.code?.mark).toBe(4);
    const bad = sanitizeCard({ template: 'error', text: 'x', code: { lines: [{ n: 1, t: 'a' }], mark: 9 } });
    expect(bad?.code?.mark).toBeUndefined();
  });

  it('fields: at most six, labels upper-cased, empty values dropped', () => {
    const many = Array.from({ length: 10 }, (_, i) => ({ k: `key${i}`, v: `v${i}` }));
    const card = sanitizeCard({ template: 'data', fields: [...many, { k: '', v: 'x' }] });
    expect(card?.fields).toHaveLength(6);
    expect(card?.fields?.[0]).toEqual({ k: 'KEY0', v: 'v0' });
  });

  it('a metric without a value or bar loses its focal content and becomes data or text', () => {
    expect(sanitizeCard({ template: 'metric', label: 'X' })?.template).toBe('text');
    expect(sanitizeCard({ template: 'metric', fields: [{ k: 'a', v: 'b' }] })?.template).toBe('data');
  });
});
