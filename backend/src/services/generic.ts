import { fieldLabel, formatBytes, formatDateTime, formatDuration, formatNumber, formatPercent, formatUnixUtc } from './format';
import { firstText, isObj, own, stripControls, text, validHttpUrl, type Obj } from './guards';
import { classify, levelWord, type Level } from './levels';
import { unixField, type Card, type Field } from './card';
import type { Ctx, Draft } from './draft';

/** Name-like keys, in priority order: the first one with text names the event. */
const NAME_KEYS = ['job', 'name', 'service', 'task', 'project', 'monitor', 'title', 'event'] as const;
const STATUS_KEYS = ['status', 'state', 'result', 'outcome', 'conclusion'] as const;
const TITLE_KEYS = ['title', 'subject', 'event'] as const;
const BODY_KEYS = ['body', 'message', 'text', 'content', 'description', 'msg'] as const;
const URL_KEYS = ['url', 'link', 'click_url'] as const;
const LEVEL_KEYS = ['level', 'severity', 'status', 'state'] as const;

const MAX_FIELDS = 6;
const MAX_ENTRIES = 40;
const MAX_NESTED = 8;
const MAX_SUMMARY_CHARS = 240;

/** Unit suffixes at the end of a key (`size_gb`, `duration_s`) and their display form. */
const UNITS = new Map<string, string>([
  ['gb', 'GB'], ['mb', 'MB'], ['kb', 'KB'], ['tb', 'TB'], ['bytes', 'bytes'], ['ms', 'ms'], ['s', 's'], ['sec', 's'],
  ['pct', '%'], ['percent', '%'], ['c', '°C'],
]);

/** Words that mark a key as secret or as an identifier. Matched per word, so `paid` or `valid` pass. */
const SECRET_WORDS = new Set([
  'id', 'uid', 'uuid', 'hash', 'token', 'tokens', 'secret', 'secrets', 'password', 'passwd', 'key', 'keys',
  'authorization', 'signature', 'cookie', 'session', 'credential', 'credentials', 'auth',
]);
const TIME_WORDS = new Set(['at', 'time', 'timestamp', 'date', 'ts', 'created', 'updated', 'started', 'finished', 'ended']);

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const HEX_HASH = /^[0-9a-f]{32,}$/i;
const TOKEN_LIKE = /^[A-Za-z0-9_\-+/=.]{24,}$/;

/** Words of a key: `requestId` -> [request, id], `size_gb` -> [size, gb]. Bounded to 12 words. */
export function keyWords(key: string): string[] {
  return key
    .replace(/([a-z0-9])([A-Z])/g, '$1_$2')
    .toLowerCase()
    .split(/[_\-.\s]+/)
    .filter((word) => word !== '')
    .slice(0, 12);
}

function secretKey(key: string): boolean {
  return keyWords(key).some((word) => SECRET_WORDS.has(word));
}

/** UUIDs, hex hashes, JWT-like and long token-like strings. Plain words and dates never match. */
export function secretValue(value: string): boolean {
  return UUID.test(value) || HEX_HASH.test(value) || (value.startsWith('eyJ') && value.length >= 20) || (TOKEN_LIKE.test(value) && /\d/.test(value));
}

function formatValue(raw: unknown, unit: string | null, words: string[]): string | null {
  if (typeof raw === 'boolean') return raw ? 'yes' : 'no';
  if (typeof raw === 'number') {
    if (!Number.isFinite(raw)) return null;
    if (unit === 'bytes') return formatBytes(raw);
    if (unit === 's') return formatDuration(raw) ?? `${formatNumber(raw)} s`;
    if (unit === '%') return formatPercent(raw);
    if (unit !== null) return `${formatNumber(raw)} ${unit}`;
    if (words.some((word) => TIME_WORDS.has(word)) && Number.isInteger(raw) && raw > 1_000_000_000) {
      return formatUnixUtc(raw);
    }
    return formatNumber(raw);
  }
  if (typeof raw === 'string') {
    const value = text(raw, 80);
    if (value === null || secretValue(value)) return null;
    return formatDateTime(value) ?? value;
  }
  return null;
}

/** One key path (`host_name`) and its value -> a field. Units are read from the last word of the key. */
function fieldFrom(path: string, raw: unknown): Field | null {
  if (secretKey(path)) return null;
  const words = keyWords(path);
  if (words.length === 0) return null;
  const last = words[words.length - 1] ?? '';
  const unit = words.length > 1 ? (UNITS.get(last) ?? null) : null;
  const labelWords = unit === null ? words : words.slice(0, -1);
  const value = formatValue(raw, unit, words);
  if (value === null) return null;
  const label = fieldLabel(labelWords.join(' '));
  if (label === '') return null;
  const iso = typeof raw === 'string' && formatDateTime(raw) !== null ? raw : null;
  const unix = typeof raw === 'number' && formatUnixUtc(raw) === value ? new Date(raw < 1e11 ? raw * 1000 : raw).toISOString() : null;
  return { k: label, v: value, ...unixField(iso ?? unix) };
}

function primitiveList(raw: unknown[]): string | null {
  const items = raw.slice(0, 3).filter((item): item is string | number | boolean => ['string', 'number', 'boolean'].includes(typeof item));
  if (items.length !== raw.length || items.length === 0) return raw.length === 0 ? null : `${raw.length} items`;
  return items.map((item) => (typeof item === 'string' ? stripControls(item) : String(item))).join(', ').slice(0, 80);
}

/** Every top-level key, one level of nested objects flattened: `host.name` -> HOST NAME. Keys in `skip` are left out. */
function collectFields(obj: Obj, skip: ReadonlySet<string>): Field[] {
  const out: Field[] = [];
  for (const key of Object.keys(obj).slice(0, MAX_ENTRIES)) {
    if (out.length >= MAX_FIELDS) break;
    if (skip.has(key)) continue;
    const raw = own(obj, key);
    if (raw === undefined || raw === null) continue;
    if (isObj(raw)) {
      for (const inner of Object.keys(raw).slice(0, MAX_NESTED)) {
        if (out.length >= MAX_FIELDS) break;
        const value = own(raw, inner);
        if (value === null || value === undefined || isObj(value)) continue;
        const field = fieldFrom(`${key}_${inner}`, Array.isArray(value) ? (primitiveList(value) ?? undefined) : value);
        if (field !== null) out.push(field);
      }
      continue;
    }
    const value = Array.isArray(raw) ? primitiveList(raw) : raw;
    if (value === null || value === undefined) continue;
    const field = fieldFrom(key, value);
    if (field !== null) out.push(field);
  }
  return out;
}

/** Level from the first status-like key that has a known word. Never a number. */
export function levelFromCandidates(obj: Obj): Level {
  for (const key of LEVEL_KEYS) {
    const level = classify(own(obj, key));
    if (level !== null) return level;
  }
  return 'green';
}

/** The sender's own title and body keys, when present. */
export function standardDraft(obj: Obj): { title: string | null; body: string | null; url: string | null } {
  return {
    title: firstText(obj, TITLE_KEYS, 120),
    body: firstText(obj, BODY_KEYS, 500),
    url: validHttpUrl(firstText(obj, URL_KEYS, 2000)),
  };
}

/** `12.4 GB` explains itself, `21.5` or `yes` does not: those keep their label, `temperature 21.5`. */
function inSentence(field: Field): string {
  return /^(?:-?\d+(?:\.\d+)?|yes|no)$/.test(field.v) ? `${field.k.toLowerCase()} ${field.v}` : field.v;
}

/**
 * Anything that no recogniser knows. The title is `<name> <status>` (for example `backup ok`) when both
 * keys exist. The fields are the remaining keys, humanised, at most six. Secrets and identifiers are dropped.
 */
export function genericDraft(obj: Obj, ctx: Ctx): Draft {
  const standard = standardDraft(obj);
  const nameKey = NAME_KEYS.find((key) => {
    const value = text(own(obj, key), 120);
    return value !== null && !secretValue(value);
  });
  const name = nameKey === undefined ? null : text(own(obj, nameKey), 120);
  const statusKey = STATUS_KEYS.find((key) => text(own(obj, key), 40) !== null);
  const statusRaw = statusKey === undefined ? null : text(own(obj, statusKey), 40);
  const skip = new Set<string>([...TITLE_KEYS, ...BODY_KEYS, ...URL_KEYS, ...LEVEL_KEYS]);
  if (nameKey !== undefined) skip.add(nameKey);
  if (statusKey !== undefined) skip.add(statusKey);
  const fields = collectFields(obj, skip);
  const level = levelFromCandidates(obj);

  const derivedTitle = name !== null && statusRaw !== null ? `${name} ${statusRaw}` : name;
  const title = standard.title ?? derivedTitle;
  const fieldBody = fields.slice(0, 3).map(inSentence).join(' · ');
  const statusBody = title === null ? statusRaw : null;
  const body = standard.body ?? (fieldBody === '' ? statusBody : fieldBody.slice(0, MAX_SUMMARY_CHARS));

  const badge = levelWord(level).toUpperCase().slice(0, 14);
  const card: Card =
    fields.length > 0
      ? { template: 'data', badge, fields, ...(standard.body !== null ? { text: standard.body } : {}) }
      : statusRaw !== null && standard.body === null
        ? { template: 'status', badge, value: statusRaw.toUpperCase().slice(0, 40), ...(name !== null ? { title: name } : {}) }
        : { template: 'text', badge, ...(body !== null ? { text: body } : {}) };
  return {
    title,
    subtitle: `${ctx.channelName} · ${levelWord(level)}`,
    body,
    level,
    url: standard.url,
    card,
  };
}
