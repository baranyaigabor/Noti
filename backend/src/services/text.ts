const encoder = new TextEncoder();
const decoder = new TextDecoder('utf-8');

export function utf8Length(text: string): number {
  return encoder.encode(text).length;
}

/** Removes a trailing, incomplete UTF-8 sequence so the bytes decode without U+FFFD. */
function dropPartialTail(bytes: Uint8Array): Uint8Array {
  for (let i = bytes.length - 1, back = 0; i >= 0 && back < 4; i--, back++) {
    const byte = bytes[i] ?? 0;
    if ((byte & 0xc0) === 0x80) continue; // continuation byte, keep looking for the lead byte
    const needed = byte >= 0xf0 ? 4 : byte >= 0xe0 ? 3 : byte >= 0xc0 ? 2 : 1;
    return bytes.length - i < needed ? bytes.subarray(0, i) : bytes;
  }
  return bytes;
}

/** Keeps at most maxBytes, always ending on a character boundary. */
export function cutUtf8Bytes(bytes: Uint8Array, maxBytes: number): Uint8Array {
  if (bytes.length <= maxBytes) return dropPartialTail(bytes);
  return dropPartialTail(bytes.subarray(0, Math.max(0, maxBytes)));
}

export function truncateUtf8(text: string, maxBytes: number): string {
  const bytes = encoder.encode(text);
  if (bytes.length <= maxBytes) return text;
  return decoder.decode(cutUtf8Bytes(bytes, maxBytes));
}

export function truncateChars(text: string, maxChars: number): string {
  const chars = Array.from(text);
  return chars.length <= maxChars ? text : chars.slice(0, maxChars).join('');
}

/**
 * Reads a request body as a stream and stops at maxBytes. An oversized body is
 * truncated, never rejected. The reader is cancelled once the cap is reached.
 */
export async function readCappedText(
  body: ReadableStream<Uint8Array> | null,
  maxBytes: number,
): Promise<{ text: string; truncated: boolean }> {
  if (body === null) return { text: '', truncated: false };
  const reader = body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  let truncated = false;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    if (total + value.byteLength > maxBytes) {
      chunks.push(value.subarray(0, maxBytes - total));
      total = maxBytes;
      truncated = true;
      await reader.cancel().catch(() => undefined);
      break;
    }
    chunks.push(value);
    total += value.byteLength;
  }
  const merged = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    merged.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return { text: decoder.decode(dropPartialTail(merged)), truncated };
}
