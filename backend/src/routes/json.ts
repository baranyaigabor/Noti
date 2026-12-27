export type JsonBody = { ok: true; value: unknown } | { ok: false };

/** Invalid or empty JSON is a 400 for the caller, never a 500. */
export async function readJsonBody(request: Request): Promise<JsonBody> {
  try {
    return { ok: true, value: await request.json() };
  } catch {
    return { ok: false };
  }
}
