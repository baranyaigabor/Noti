import { truncateChars } from './text';

/** Parsed JSON object. Arrays are not objects here. */
export type Obj = Record<string, unknown>;

export function isObj(value: unknown): value is Obj {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

/** Own property only: inherited names such as `constructor` or `toString` never match. */
export function own(obj: Obj, key: string): unknown {
  return Object.prototype.hasOwnProperty.call(obj, key) ? obj[key] : undefined;
}

export function nested(obj: Obj, key: string): Obj | null {
  const value = own(obj, key);
  return isObj(value) ? value : null;
}

/** Bounded array of the given key. Non-arrays give an empty list. */
export function arr(obj: Obj, key: string, max: number): unknown[] {
  const value = own(obj, key);
  return Array.isArray(value) ? value.slice(0, max) : [];
}

/** Drops control characters except tab and newline, which can break notification text. */
export function stripControls(value: string): string {
  return value.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g, '');
}

/** Trimmed non-empty string, cut to max characters. Anything else is null. */
export function text(value: unknown, max = 500): string | null {
  if (typeof value !== 'string') return null;
  const trimmed = stripControls(value).trim();
  if (trimmed === '') return null;
  return truncateChars(trimmed, max);
}

export function firstText(obj: Obj, keys: readonly string[], max = 500): string | null {
  for (const key of keys) {
    const value = text(own(obj, key), max);
    if (value !== null) return value;
  }
  return null;
}

/** A finite number. Numeric strings are not accepted here; callers parse them explicitly. */
export function numberOf(value: unknown): number | null {
  return typeof value === 'number' && Number.isFinite(value) ? value : null;
}

/** A safe positive integer, such as an id. Digits in a string count too: template based senders (Seerr) quote every value. */
export function positiveInt(raw: unknown): number | null {
  const value = typeof raw === 'string' && /^\d{1,15}$/.test(raw.trim()) ? Number(raw.trim()) : raw;
  return typeof value === 'number' && Number.isSafeInteger(value) && value > 0 ? value : null;
}

const MAX_URL_CHARS = 2000;

/** Only http(s) URLs survive. Anything else (javascript:, file:, garbage) is dropped. */
export function validHttpUrl(raw: unknown): string | null {
  const trimmed = text(raw, MAX_URL_CHARS + 1);
  if (trimmed === null || trimmed.length > MAX_URL_CHARS) return null;
  try {
    const url = new URL(trimmed);
    return url.protocol === 'http:' || url.protocol === 'https:' ? trimmed : null;
  } catch {
    return null;
  }
}

/** Images from a webhook are only taken over https. */
export function validHttpsUrl(raw: unknown): string | null {
  const url = validHttpUrl(raw);
  return url !== null && url.startsWith('https://') ? url : null;
}

/**
 * The contract's open_path: exactly one leading slash, printable ASCII, no backslash, bounded length.
 * It is joined to the channel's own web address on the device.
 */
export function validOpenPath(raw: unknown): string | null {
  const path = text(raw, 201);
  if (path === null || path.length > 200 || !path.startsWith('/') || path.startsWith('//')) return null;
  for (const char of path) {
    const code = char.codePointAt(0) ?? 0;
    if (code < 0x21 || code > 0x7e || char === '\\') return null;
  }
  return path;
}
