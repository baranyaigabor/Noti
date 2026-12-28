import { truncateChars, truncateUtf8 } from './text';

export type Level = 'red' | 'yellow' | 'green';

export const DEFAULT_BODY = 'Webhook esemény érkezett.';
export const MAX_TITLE_CHARS = 120;
export const MAX_TEXT_CHARS = 500;
export const MAX_SUMMARY_CHARS = 240;
export const MAX_JSON_BODY_BYTES = 2048;

export interface ParseInput {
  method: string;
  contentType: string | null;
  bodyText: string;
  query: URLSearchParams;
  channelName: string;
}

export interface ParsedEvent {
  title: string;
  body: string;
  level: Level;
  url: string | null;
}

interface Draft {
  title: string | null;
  body: string | null;
  level: Level | null;
  url: string | null;
}

type Obj = Record<string, unknown>;

const RED_WORDS = new Set([
  'red', 'error', 'err', 'critical', 'crit', 'fatal', 'alert', 'firing', 'alerting', 'down', 'fail', 'failed',
]);
const YELLOW_WORDS = new Set(['yellow', 'warn', 'warning', 'degraded', 'pending']);
const GITHUB_FAILED_CONCLUSIONS = new Set(['failure', 'timed_out', 'startup_failure']);
const GREEN_WORDS = new Set(['green', 'ok', 'info', 'success', 'resolved', 'up']);

/** Known keyword -> level, or null when the word is not recognised. Never throws. */
function classify(raw: unknown): Level | null {
  if (typeof raw !== 'string') return null;
  const word = raw.trim().toLowerCase();
  if (RED_WORDS.has(word)) return 'red';
  if (YELLOW_WORDS.has(word)) return 'yellow';
  if (GREEN_WORDS.has(word)) return 'green';
  return null;
}

/** Anything unrecognised, missing or non-string is green. */
export function normalizeLevel(raw: unknown): Level {
  return classify(raw) ?? 'green';
}

function isObj(value: unknown): value is Obj {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function nested(obj: Obj, key: string): Obj | null {
  const value = obj[key];
  return isObj(value) ? value : null;
}

function text(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  const trimmed = value.trim();
  return trimmed === '' ? null : trimmed;
}

function firstText(obj: Obj, keys: readonly string[]): string | null {
  for (const key of keys) {
    const value = text(obj[key]);
    if (value !== null) return value;
  }
  return null;
}

function firstParam(params: URLSearchParams, keys: readonly string[]): string | null {
  for (const key of keys) {
    const value = text(params.get(key));
    if (value !== null) return value;
  }
  return null;
}

/** Only http(s) URLs survive. Anything else (javascript:, file:, garbage) is dropped. */
function validUrl(raw: string | null): string | null {
  const trimmed = raw?.trim() ?? '';
  if (trimmed === '' || trimmed.length > 2000) return null;
  try {
    const url = new URL(trimmed);
    return url.protocol === 'http:' || url.protocol === 'https:' ? trimmed : null;
  } catch {
    return null;
  }
}

/** Uptime Kuma heartbeat.status: 0 = down (red), 1 = up (green), 2 = pending (yellow), other numbers = green. */
function uptimeLevel(status: unknown): Level | null {
  let numeric: number | null = null;
  if (typeof status === 'number') numeric = status;
  else if (typeof status === 'string' && /^\d+$/.test(status.trim())) numeric = Number(status.trim());
  if (numeric === null || !Number.isFinite(numeric)) return null;
  if (numeric === 0) return 'red';
  if (numeric === 2) return 'yellow';
  return 'green';
}

function scalar(value: unknown): string {
  if (typeof value === 'string') return truncateChars(value, 80);
  if (value === null || typeof value !== 'object') return String(value);
  return truncateChars(JSON.stringify(value) ?? '', 80);
}

/** Readable "key: value" summary for unknown JSON. */
function summarize(value: unknown): string {
  if (isObj(value)) {
    const parts = Object.entries(value).map(([key, item]) => `${key}: ${scalar(item)}`);
    return truncateChars(parts.join(', '), MAX_SUMMARY_CHARS);
  }
  const plain = typeof value === 'string' ? value : (JSON.stringify(value) ?? String(value));
  return truncateChars(plain, MAX_SUMMARY_CHARS);
}

function levelFromCandidates(obj: Obj): Level {
  for (const key of ['level', 'severity', 'status', 'state'] as const) {
    const level = classify(obj[key]);
    if (level !== null) return level;
  }
  return 'green';
}

function fromJsonObject(obj: Obj): Draft {
  let level: Level | null = null;
  let title: string | null = null;
  let body: string | null = null;

  const heartbeat = nested(obj, 'heartbeat');
  const uptime = heartbeat ? uptimeLevel(heartbeat.status) : null;
  const repository = nested(obj, 'repository');
  const fullName = repository ? text(repository.full_name) : null;

  if (uptime !== null) {
    level = uptime;
    title = text(nested(obj, 'monitor')?.name);
    body = text(obj.msg);
  } else if (fullName !== null) {
    title = fullName;
    const run = nested(obj, 'workflow_run');
    if (run !== null) {
      level = GITHUB_FAILED_CONCLUSIONS.has(text(run.conclusion) ?? '') ? 'red' : 'green';
      body = [text(run.name), text(run.conclusion) ?? text(run.status)].filter((part) => part !== null).join(': ') || null;
    }
    body ??=
      text(nested(obj, 'head_commit')?.message) ??
      text(nested(obj, 'pull_request')?.title) ??
      text(nested(obj, 'issue')?.title);
  }

  title ??= firstText(obj, ['title', 'subject', 'event']);
  body ??= firstText(obj, ['body', 'message', 'text', 'content', 'description', 'msg']);
  if (body === null) body = summarize(obj);

  return {
    title,
    body,
    level: level ?? levelFromCandidates(obj),
    url: validUrl(firstText(obj, ['url', 'link', 'click_url'])),
  };
}

function fromTextBody(input: ParseInput): Draft {
  const trimmed = input.bodyText.trim();
  const body =
    trimmed !== ''
      ? truncateChars(trimmed, MAX_TEXT_CHARS)
      : (firstParam(input.query, ['body', 'message', 'msg']) ?? DEFAULT_BODY);
  return { title: firstParam(input.query, ['title']), body, level: null, url: null };
}

const FORM_KEYS = ['title', 'subject', 'body', 'message', 'text', 'msg', 'level', 'url'] as const;

/**
 * `curl -d "..."` labels any body as form data. Without a known field it is not a real form:
 * read it as JSON when it is a JSON object, otherwise as plain text, so the message is never lost.
 */
function fromForm(input: ParseInput): Draft {
  const params = new URLSearchParams(input.bodyText);
  if (!FORM_KEYS.some((key) => params.has(key))) {
    const parsed = parseJson(input.bodyText);
    return parsed.ok && isObj(parsed.value) ? fromJsonObject(parsed.value) : fromTextBody(input);
  }
  const body = firstParam(params, ['body', 'message', 'text', 'msg']);
  return {
    title: firstParam(params, ['title', 'subject']),
    body: body === null ? DEFAULT_BODY : truncateChars(body, MAX_TEXT_CHARS),
    level: classify(params.get('level')),
    url: validUrl(params.get('url')),
  };
}

function mediaType(contentType: string | null): string {
  return (contentType ?? '').split(';')[0]?.trim().toLowerCase() ?? '';
}

function parseJson(bodyText: string): { ok: true; value: unknown } | { ok: false } {
  try {
    return { ok: true, value: JSON.parse(bodyText) as unknown };
  } catch {
    return { ok: false };
  }
}

/**
 * Turns any inbound webhook into a title, body, level and optional url.
 * Never throws: unknown shapes fall back to a summary, invalid JSON to text.
 */
export function parseWebhook(input: ParseInput): ParsedEvent {
  const queryLevel = firstParam(input.query, ['level']);
  const queryUrl = validUrl(input.query.get('url'));
  const media = mediaType(input.contentType);
  const hasBody = input.bodyText.trim() !== '';

  let draft: Draft;
  if ((media === 'application/json' || media.endsWith('+json')) && hasBody) {
    const parsed = parseJson(input.bodyText);
    if (parsed.ok && isObj(parsed.value)) {
      draft = fromJsonObject(parsed.value);
    } else if (parsed.ok) {
      draft = { title: null, body: summarize(parsed.value), level: null, url: null };
    } else {
      draft = fromTextBody(input);
    }
  } else if (media === 'application/x-www-form-urlencoded' && hasBody) {
    draft = fromForm(input);
  } else {
    draft = fromTextBody(input);
  }

  return {
    title: truncateChars(draft.title ?? firstParam(input.query, ['title']) ?? input.channelName, MAX_TITLE_CHARS),
    body: truncateUtf8(draft.body ?? DEFAULT_BODY, MAX_JSON_BODY_BYTES) || DEFAULT_BODY,
    level: queryLevel !== null ? normalizeLevel(queryLevel) : (draft.level ?? 'green'),
    url: draft.url ?? queryUrl,
  };
}
