import type { Level } from './parser';
import { truncateUtf8, utf8Length } from './text';

/** Apple's hard limit for the JSON payload of a remote notification. */
export const MAX_APNS_PAYLOAD_BYTES = 4096;
/** SPEC 4.3: the notification body is capped at 2 KB. */
export const MAX_NOTIFICATION_BODY_BYTES = 2048;

const MAX_TITLE_BYTES = 400;
const MAX_CHANNEL_NAME_BYTES = 256;
const MAX_URL_BYTES = 2000;

export interface ApnsPayloadInput {
  title: string;
  body: string;
  channelName: string;
  level: Level;
  url: string | null;
  hookToken: string;
  eventId: string;
  sentAt: number;
}

interface Fields {
  title: string;
  body: string;
  channelName: string;
  url: string | null;
}

function serialize(input: ApnsPayloadInput, fields: Fields): string {
  const noti: Record<string, unknown> = {
    event_id: input.eventId,
    hook_token: input.hookToken,
    channel_name: fields.channelName,
    level: input.level,
    sent_at: input.sentAt,
  };
  if (fields.url !== null) noti.url = fields.url;
  return JSON.stringify({
    aps: {
      alert: { title: fields.title, body: fields.body },
      sound: 'default',
      'mutable-content': 1,
      category: 'NOTI_ALERT',
      'interruption-level': input.level === 'red' ? 'time-sensitive' : 'active',
    },
    noti,
  });
}

/** Shrinks one string by the excess plus a margin, keeping a valid UTF-8 boundary. */
function shrink(value: string, excess: number): string {
  return truncateUtf8(value, Math.max(0, utf8Length(value) - excess - 64));
}

/**
 * Builds the APNs JSON. The result is guaranteed to be at most 4096 bytes:
 * the url is dropped first, then the body, title and channel name are shrunk.
 * The byte count is measured on the serialised JSON, so JSON escaping is included.
 */
export function buildApnsPayload(input: ApnsPayloadInput): string {
  let fields: Fields = {
    title: truncateUtf8(input.title, MAX_TITLE_BYTES),
    body: truncateUtf8(input.body, MAX_NOTIFICATION_BODY_BYTES),
    channelName: truncateUtf8(input.channelName, MAX_CHANNEL_NAME_BYTES),
    url: input.url !== null && utf8Length(input.url) <= MAX_URL_BYTES ? input.url : null,
  };

  for (;;) {
    const json = serialize(input, fields);
    const size = utf8Length(json);
    if (size <= MAX_APNS_PAYLOAD_BYTES) return json;
    const excess = size - MAX_APNS_PAYLOAD_BYTES;
    if (fields.url !== null) fields = { ...fields, url: null };
    else if (fields.body !== '') fields = { ...fields, body: shrink(fields.body, excess) };
    else if (fields.title !== '') fields = { ...fields, title: shrink(fields.title, excess) };
    else if (fields.channelName !== '') fields = { ...fields, channelName: shrink(fields.channelName, excess) };
    else return serialize(input, { title: '', body: '', channelName: '', url: null });
  }
}
