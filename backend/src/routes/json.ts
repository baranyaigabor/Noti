import { readCappedText } from '../services/text';

/** Largest JSON body the /v1 API needs is a device registration, well under 1 KB. */
export const MAX_API_BODY_BYTES = 4 * 1024;

export type JsonBody =
  | { ok: true; value: unknown }
  | { ok: false; error: 'invalid_json'; status: 400 }
  | { ok: false; error: 'payload_too_large'; status: 413 };

/** Invalid or empty JSON is a 400 and an oversized body a 413 for the caller, never a 500. */
export async function readJsonBody(request: Request): Promise<JsonBody> {
  try {
    const { text, truncated } = await readCappedText(request.body, MAX_API_BODY_BYTES);
    if (truncated) return { ok: false, error: 'payload_too_large', status: 413 };
    return { ok: true, value: JSON.parse(text) as unknown };
  } catch {
    return { ok: false, error: 'invalid_json', status: 400 };
  }
}
