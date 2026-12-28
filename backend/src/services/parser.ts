import { sanitizeCard, type Card } from './card';
import { genericDraft, levelFromCandidates, standardDraft } from './generic';
import { splitFirstLine } from './format';
import { isObj, text, validHttpUrl, validOpenPath, type Obj } from './guards';
import { classify, normalizeLevel, type Level } from './levels';
import { RECOGNISERS } from './recognise';
import type { Ctx, Draft } from './draft';
import { truncateChars, truncateUtf8 } from './text';

export { normalizeLevel };
export type { Level };

export const DEFAULT_BODY = 'Webhook event received.';
export const MAX_TITLE_CHARS = 120;
export const MAX_TEXT_CHARS = 500;
export const MAX_SUMMARY_CHARS = 240;
export const MAX_JSON_BODY_BYTES = 2048;
/** A first line up to this length is taken as the title of a plain text message. */
export const MAX_TEXT_TITLE_CHARS = 80;

export interface ParseInput {
  method: string;
  contentType: string | null;
  bodyText: string;
  query: URLSearchParams;
  channelName: string;
}

export interface ParsedEvent {
  title: string;
  subtitle: string | null;
  body: string;
  level: Level;
  url: string | null;
  openPath: string | null;
  card: Card | null;
  incidentKey: string | null;
}

function firstParam(params: URLSearchParams, keys: readonly string[]): string | null {
  for (const key of keys) {
    const value = text(params.get(key), 2000);
    if (value !== null) return value;
  }
  return null;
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

/** A top-level JSON value that is not an object. A list is read by its first object. Raw JSON is never shown. */
function fromJsonValue(value: unknown, ctx: Ctx): Draft {
  if (Array.isArray(value)) {
    const first: unknown = value.find(isObj);
    if (isObj(first)) {
      const draft = fromJsonObject(first, ctx);
      const more = value.length > 1 ? `${value.length} items` : null;
      return more === null ? draft : { ...draft, body: [draft.body, more].filter(Boolean).join(' · ') };
    }
    const plain = value.filter((item) => typeof item === 'string' || typeof item === 'number').slice(0, 10);
    const body = plain.length > 0 ? truncateChars(plain.join(', '), MAX_SUMMARY_CHARS) : null;
    return { title: null, body, level: null, card: null };
  }
  return { title: null, body: value === null ? null : truncateChars(String(value), MAX_SUMMARY_CHARS), level: null, card: null };
}

function textCard(body: string | null): Card {
  return body === null ? { template: 'text' } : { template: 'text', text: body };
}

/**
 * Plain text: the first line is the title when it is at most 80 characters and the rest the body.
 * A single short line is only a title. `?title=` takes the title, so the whole text becomes the body.
 */
function textDraft(input: ParseInput): Draft {
  const trimmed = input.bodyText.trim();
  if (trimmed === '') {
    return { title: null, body: firstParam(input.query, ['body', 'message', 'msg']) ?? DEFAULT_BODY, level: null, card: textCard(null) };
  }
  if (firstParam(input.query, ['title']) !== null) {
    const body = truncateChars(trimmed, MAX_TEXT_CHARS);
    return { title: null, body, level: null, card: textCard(body) };
  }
  const { first, rest } = splitFirstLine(trimmed);
  if (first !== '' && first.length <= MAX_TEXT_TITLE_CHARS) {
    const body = rest === '' ? null : truncateChars(rest, MAX_TEXT_CHARS);
    return { title: first, body: body ?? '', level: null, card: textCard(body) };
  }
  const body = truncateChars(trimmed, MAX_TEXT_CHARS);
  return { title: null, body, level: null, card: textCard(body) };
}

const FORM_KEYS = ['title', 'subject', 'body', 'message', 'text', 'msg', 'level', 'url'] as const;

/**
 * `curl -d "..."` labels any body as form data. Without a known field it is not a real form:
 * read it as JSON when it is a JSON object, otherwise as plain text, so the message is never lost.
 */
function fromForm(input: ParseInput, ctx: Ctx): Draft {
  const params = new URLSearchParams(input.bodyText);
  if (!FORM_KEYS.some((key) => params.has(key))) {
    const parsed = parseJson(input.bodyText);
    return parsed.ok && isObj(parsed.value) ? fromJsonObject(parsed.value, ctx) : textDraft(input);
  }
  const body = firstParam(params, ['body', 'message', 'text', 'msg']);
  const bodyText = body === null ? DEFAULT_BODY : truncateChars(body, MAX_TEXT_CHARS);
  return {
    title: firstParam(params, ['title', 'subject']),
    body: bodyText,
    level: classify(params.get('level')),
    url: validHttpUrl(params.get('url')),
    card: textCard(bodyText),
  };
}

/** The sender recognisers first, then the generic reader. Every recogniser is isolated: a throw means "not mine". */
function fromJsonObject(obj: Obj, ctx: Ctx): Draft {
  for (const recognise of RECOGNISERS) {
    let draft: Draft | null = null;
    try {
      draft = recognise(obj, ctx);
    } catch {
      draft = null;
    }
    if (draft !== null) {
      return {
        ...draft,
        level: draft.level ?? levelFromCandidates(obj),
        url: draft.url ?? standardDraft(obj).url,
      };
    }
  }
  return genericDraft(obj, ctx);
}

function parseUnchecked(input: ParseInput): ParsedEvent {
  const ctx: Ctx = { channelName: input.channelName };
  const queryLevel = firstParam(input.query, ['level']);
  const media = mediaType(input.contentType);
  const hasBody = input.bodyText.trim() !== '';

  let draft: Draft;
  if ((media === 'application/json' || media.endsWith('+json')) && hasBody) {
    const parsed = parseJson(input.bodyText);
    if (parsed.ok && isObj(parsed.value)) {
      draft = fromJsonObject(parsed.value, ctx);
    } else if (parsed.ok) {
      draft = fromJsonValue(parsed.value, ctx);
    } else {
      draft = textDraft(input);
    }
  } else if (media === 'application/x-www-form-urlencoded' && hasBody) {
    draft = fromForm(input, ctx);
  } else {
    draft = textDraft(input);
  }

  // `?title=` and `?level=` keep their existing precedence: the title is a fallback for the payload's
  // own title, the level always wins when given. The link stays the payload's own when it has one.
  const title = draft.title ?? firstParam(input.query, ['title']) ?? input.channelName;
  const body = draft.body ?? (draft.title === null ? DEFAULT_BODY : '');
  const card = draft.card === undefined || draft.card === null ? null : sanitizeCard(draft.card);
  return {
    title: truncateChars(title, MAX_TITLE_CHARS),
    subtitle: draft.subtitle === undefined || draft.subtitle === null ? null : (text(draft.subtitle, 120) ?? null),
    body: truncateUtf8(body, MAX_JSON_BODY_BYTES),
    level: queryLevel !== null ? normalizeLevel(queryLevel) : (draft.level ?? 'green'),
    url: draft.url ?? validHttpUrl(input.query.get('url')),
    openPath: draft.openPath === undefined || draft.openPath === null ? null : validOpenPath(draft.openPath),
    card,
    incidentKey: draft.incidentKey === undefined || draft.incidentKey === null ? null : (text(draft.incidentKey, 200) ?? null),
  };
}

/**
 * Turns any inbound webhook into a title, subtitle, body, level and optional link, plus a card when
 * the sender is known. Never throws: any failure falls back to the channel name and a default body.
 */
export function parseWebhook(input: ParseInput): ParsedEvent {
  try {
    return parseUnchecked(input);
  } catch {
    return {
      title: truncateChars(input.channelName, MAX_TITLE_CHARS),
      subtitle: null,
      body: DEFAULT_BODY,
      level: 'green',
      url: null,
      openPath: null,
      card: null,
      incidentKey: null,
    };
  }
}
