import type { Card } from './card';
import { normalizeTemplate } from './card';
import type { Level } from './levels';
import { truncateUtf8, utf8Length } from './text';

/** Apple's hard limit for the JSON payload of a remote notification. */
export const MAX_APNS_PAYLOAD_BYTES = 4096;
/** SPEC 4.3: the notification body is capped at 2 KB. */
export const MAX_NOTIFICATION_BODY_BYTES = 2048;

const MAX_TITLE_BYTES = 400;
const MAX_SUBTITLE_BYTES = 200;
const MAX_CHANNEL_NAME_BYTES = 256;
const MAX_URL_BYTES = 2000;
const MAX_OPEN_PATH_BYTES = 200;

export interface ApnsPayloadInput {
  title: string;
  body: string;
  channelName: string;
  level: Level;
  url: string | null;
  hookToken: string;
  eventId: string;
  sentAt: number;
  subtitle?: string | null;
  openPath?: string | null;
  card?: Card | null;
}

/** The fields that can shrink. Level, ids and the time are never shrunk. */
interface Fields {
  title: string;
  subtitle: string;
  body: string;
  channelName: string;
  url: string | null;
  openPath: string | null;
  card: Card | null;
}

function serialize(input: ApnsPayloadInput, fields: Fields): string {
  const alert: Record<string, string> = { title: fields.title };
  if (fields.subtitle !== '') alert.subtitle = fields.subtitle;
  alert.body = fields.body;
  const noti: Record<string, unknown> = {
    event_id: input.eventId,
    hook_token: input.hookToken,
    channel_name: fields.channelName,
    level: input.level,
    sent_at: input.sentAt,
  };
  if (fields.url !== null) noti.url = fields.url;
  if (fields.openPath !== null) noti.open_path = fields.openPath;
  if (fields.card !== null) noti.card = fields.card;
  return JSON.stringify({
    aps: {
      alert,
      sound: 'default',
      'mutable-content': 1,
      category: 'NOTI_ALERT',
      'interruption-level': input.level === 'red' ? 'time-sensitive' : 'active',
      'thread-id': input.hookToken,
    },
    noti,
  });
}

/** Shrinks one string by the excess plus a margin, keeping a valid UTF-8 boundary. */
function shrink(value: string, excess: number): string {
  return truncateUtf8(value, Math.max(0, utf8Length(value) - excess - 64));
}

/**
 * A card after a removal: the template follows its focal content, and a card with nothing left to show
 * is dropped altogether (a bare `{template}` is noise on the device).
 */
function finishCard(next: Card): Card | null {
  const normalised = normalizeTemplate(next);
  return normalised.template === 'text' && normalised.text === undefined ? null : normalised;
}

/**
 * One step of the shrink order from the contract: card.code, card.text, card.fields from the end,
 * card.image, then url, body, title as before. Returns null when nothing is left to shrink.
 */
function shrinkOnce(fields: Fields, excess: number): Fields | null {
  const card = fields.card;
  if (card !== null) {
    if (card.code !== undefined) {
      const next: Card = { ...card };
      delete next.code;
      return { ...fields, card: finishCard(next) };
    }
    if (card.text !== undefined) {
      const next: Card = { ...card };
      delete next.text;
      return { ...fields, card: finishCard(next) };
    }
    if (card.fields !== undefined && card.fields.length > 0) {
      const next: Card = { ...card };
      const fieldsLeft = card.fields.slice(0, -1);
      if (fieldsLeft.length > 0) next.fields = fieldsLeft;
      else delete next.fields;
      return { ...fields, card: finishCard(next) };
    }
    if (card.image !== undefined) {
      const next: Card = { ...card };
      delete next.image;
      return { ...fields, card: finishCard(next) };
    }
  }
  if (fields.url !== null) return { ...fields, url: null };
  if (fields.body !== '') return { ...fields, body: shrink(fields.body, excess) };
  if (fields.subtitle !== '') return { ...fields, subtitle: shrink(fields.subtitle, excess) };
  if (fields.title !== '') return { ...fields, title: shrink(fields.title, excess) };
  if (fields.channelName !== '') return { ...fields, channelName: shrink(fields.channelName, excess) };
  if (fields.openPath !== null) return { ...fields, openPath: null };
  if (card !== null) return { ...fields, card: null };
  return null;
}

/**
 * Builds the APNs JSON. The result is guaranteed to be at most 4096 bytes. The byte count is measured
 * on the serialised JSON, so JSON escaping is included, and the output is always valid JSON.
 */
export function buildApnsPayload(input: ApnsPayloadInput): string {
  let fields: Fields = {
    title: truncateUtf8(input.title, MAX_TITLE_BYTES),
    subtitle: truncateUtf8(input.subtitle ?? '', MAX_SUBTITLE_BYTES),
    body: truncateUtf8(input.body, MAX_NOTIFICATION_BODY_BYTES),
    channelName: truncateUtf8(input.channelName, MAX_CHANNEL_NAME_BYTES),
    url: input.url !== null && utf8Length(input.url) <= MAX_URL_BYTES ? input.url : null,
    openPath:
      input.openPath !== undefined && input.openPath !== null && utf8Length(input.openPath) <= MAX_OPEN_PATH_BYTES
        ? input.openPath
        : null,
    card: input.card ?? null,
  };

  for (;;) {
    const json = serialize(input, fields);
    const size = utf8Length(json);
    if (size <= MAX_APNS_PAYLOAD_BYTES) return json;
    const next = shrinkOnce(fields, size - MAX_APNS_PAYLOAD_BYTES);
    if (next === null) {
      return serialize(input, { title: '', subtitle: '', body: '', channelName: '', url: null, openPath: null, card: null });
    }
    fields = next;
  }
}
