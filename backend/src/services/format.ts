/** Human formatting for values shown on cards. Pure and deterministic: no clock, no locale lookups beyond en-US. */

const ZERO_DECIMAL = new Set([
  'BIF', 'CLP', 'DJF', 'GNF', 'JPY', 'KMF', 'KRW', 'MGA', 'PYG', 'RWF', 'VND', 'VUV', 'XAF', 'XOF', 'XPF',
]);
/** Stripe sends these in hundredths, although people write them without decimals: 499000 -> HUF 4,990. */
const SHOWN_WITHOUT_DECIMALS = new Set(['HUF', 'ISK', 'UGX', 'TWD']);
const THREE_DECIMAL = new Set(['BHD', 'IQD', 'JOD', 'KWD', 'LYD', 'OMR', 'TND']);

/** Seconds -> `5 min`, `5 min 18 s`, `2 h 5 min`, `3 d 4 h`. Null for missing or absurd values. */
export function formatDuration(seconds: number): string | null {
  if (!Number.isFinite(seconds) || seconds < 0 || seconds > 10 * 365 * 86400) return null;
  const total = Math.round(seconds);
  if (total < 60) return `${total} s`;
  if (total < 3600) {
    const minutes = Math.floor(total / 60);
    const rest = total % 60;
    return rest > 0 ? `${minutes} min ${rest} s` : `${minutes} min`;
  }
  if (total < 86400) {
    const hours = Math.floor(total / 3600);
    const minutes = Math.floor((total % 3600) / 60);
    return minutes > 0 ? `${hours} h ${minutes} min` : `${hours} h`;
  }
  const days = Math.floor(total / 86400);
  const hours = Math.floor((total % 86400) / 3600);
  return hours > 0 ? `${days} d ${hours} h` : `${days} d`;
}

/** Plain number with at most one decimal: 96 -> "96", 96.42 -> "96.4". */
export function formatNumber(value: number): string {
  return String(Math.round(value * 10) / 10);
}

/** Percent with at most one decimal: 96.4 -> "96.4%". */
export function formatPercent(value: number): string {
  return `${formatNumber(value)}%`;
}

/** Bytes -> B, KB, MB, GB, TB with one decimal below 10. Null for negative or non-finite input. */
export function formatBytes(bytes: number): string | null {
  if (!Number.isFinite(bytes) || bytes < 0) return null;
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  let value = bytes;
  let index = 0;
  while (value >= 1024 && index < units.length - 1) {
    value /= 1024;
    index++;
  }
  const digits = value < 100 && index > 0 ? 1 : 0;
  return `${value.toFixed(digits)} ${units[index]}`;
}

/** Minor units (cents, fils, yen) plus an ISO currency code -> "€49.00". Null when the input is not valid. */
export function formatMoney(amount: unknown, currency: unknown): string | null {
  if (typeof amount !== 'number' || !Number.isSafeInteger(amount) || amount < 0) return null;
  if (typeof currency !== 'string' || !/^[A-Za-z]{3}$/.test(currency)) return null;
  const code = currency.toUpperCase();
  const digits = ZERO_DECIMAL.has(code) ? 0 : THREE_DECIMAL.has(code) ? 3 : 2;
  const value = amount / 10 ** digits;
  const shown = SHOWN_WITHOUT_DECIMALS.has(code) && Number.isInteger(value) ? 0 : digits;
  try {
    return new Intl.NumberFormat('en-US', {
      style: 'currency',
      currency: code,
      minimumFractionDigits: shown,
      maximumFractionDigits: shown,
    }).format(value);
  } catch {
    return `${value.toFixed(shown)} ${code}`;
  }
}

interface IsoParts {
  date: string;
  time: string;
  /** `Z` or no offset is UTC. Otherwise the offset as the sender wrote it, for example `+02:00`. */
  offset: string | null;
}

const ISO_PATTERN = /^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2})(?::\d{2}(?:\.\d{1,9})?)?(Z|[+-]\d{2}:?\d{2})?$/i;

function isoParts(raw: string): IsoParts | null {
  if (raw.length > 40) return null;
  const match = ISO_PATTERN.exec(raw.trim());
  if (match === null) return null;
  const zone = match[3] ?? null;
  const offset = zone === null || zone.toUpperCase() === 'Z' ? null : zone.length === 5 ? `${zone.slice(0, 3)}:${zone.slice(3)}` : zone;
  return { date: match[1] ?? '', time: match[2] ?? '', offset };
}

/** Time only, in the sender's own offset. UTC when the value has no offset or is `Z`. */
export function formatClock(raw: string): string | null {
  const parts = isoParts(raw);
  if (parts === null) return null;
  return parts.offset === null ? `${parts.time} UTC` : parts.time;
}

/** Date and time, in the sender's own offset. `2026-12-28 18:15 UTC` when there is no offset. */
export function formatDateTime(raw: string): string | null {
  const parts = isoParts(raw);
  if (parts === null) return null;
  return parts.offset === null ? `${parts.date} ${parts.time} UTC` : `${parts.date} ${parts.time} ${parts.offset}`;
}

/** Unix seconds (or milliseconds) -> UTC date and time. Null when out of range. */
export function formatUnixUtc(value: number): string | null {
  if (!Number.isFinite(value) || value <= 0) return null;
  const millis = value < 1e11 ? value * 1000 : value;
  const date = new Date(millis);
  if (Number.isNaN(date.getTime())) return null;
  const iso = date.toISOString();
  return `${iso.slice(0, 10)} ${iso.slice(11, 16)} UTC`;
}

/** `Chakra_Petch` style names -> words. Keeps the case of the rest. */
export function humaniseWords(raw: string): string {
  return raw
    .replace(/([a-z0-9])([A-Z])/g, '$1 $2')
    .split(/[._\-\s]+/)
    .filter((word) => word !== '')
    .join(' ');
}

/** Strips Markdown to plain text. Bounded patterns only: no nested quantifiers. */
export function stripMarkdown(raw: string): string {
  return raw
    .replace(/```/g, '')
    .replace(/!\[([^\]\n]{0,200})\]\([^)\n]{0,500}\)/g, '$1')
    .replace(/\[([^\]\n]{0,200})\]\([^)\n]{0,500}\)/g, '$1')
    .replace(/\*\*|__|~~|`/g, '')
    .replace(/^[ \t]{0,3}(?:#{1,6}|>|[-*+])[ \t]{1,4}/gm, '')
    .replace(/[ \t]+\n/g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

/** Slack mrkdwn -> plain text: `<url|label>`, `<url>`, mentions and emphasis markers. */
export function stripSlack(raw: string): string {
  return raw
    .replace(/<(https?:\/\/[^|>\n]{1,500})\|([^>\n]{1,200})>/g, '$2')
    .replace(/<(https?:\/\/[^>\n]{1,500})>/g, '$1')
    .replace(/<[@#!][^>\n]{0,100}>/g, '')
    .replace(/[*~`]/g, '')
    .trim();
}

/** First line and the rest of a plain text message. */
export function splitFirstLine(raw: string): { first: string; rest: string } {
  const newline = raw.indexOf('\n');
  if (newline === -1) return { first: raw.trim(), rest: '' };
  return { first: raw.slice(0, newline).trim(), rest: raw.slice(newline + 1).trim() };
}

/** Uppercase, short label for a card field key. */
export function fieldLabel(raw: string, max = 24): string {
  return humaniseWords(raw).toUpperCase().slice(0, max);
}
