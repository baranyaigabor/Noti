import { createExecutionContext, env as workerEnv, waitOnExecutionContext } from 'cloudflare:test';
import { createApp, type AppOptions } from '../src/index';
import type { AppEnv } from '../src/types';

export const BASE = 'https://worker.test';

export function randomHex(bytes: number): string {
  const buf = new Uint8Array(bytes);
  crypto.getRandomValues(buf);
  return Array.from(buf, (b) => b.toString(16).padStart(2, '0')).join('');
}

export function newSecret(): string {
  return randomHex(32);
}

export function makeEnv(overrides: Partial<AppEnv> = {}): AppEnv {
  return { ...workerEnv, ...overrides } as AppEnv;
}

export interface CallOptions {
  method?: string;
  secret?: string;
  json?: unknown;
  raw?: string | Uint8Array;
  contentType?: string;
  headers?: Record<string, string>;
  env?: AppEnv;
  app?: ReturnType<typeof createApp>;
}

export interface CallResult {
  status: number;
  headers: Headers;
  text: string;
  json: any;
}

/**
 * Calls the Worker through Hono and waits for every ctx.waitUntil() promise,
 * so background APNs work is finished before the test asserts on it.
 */
export async function call(path: string, options: CallOptions = {}): Promise<CallResult> {
  const headers = new Headers(options.headers);
  if (options.secret !== undefined) headers.set('X-Device-Secret', options.secret);
  let body: BodyInit | undefined;
  if (options.json !== undefined) {
    headers.set('content-type', 'application/json');
    body = JSON.stringify(options.json);
  } else if (options.raw !== undefined) {
    if (options.contentType) headers.set('content-type', options.contentType);
    body = options.raw as BodyInit;
  }
  const ctx = createExecutionContext();
  const app = options.app ?? createApp();
  const res = await app.fetch(
    new Request(`${BASE}${path}`, { method: options.method ?? 'GET', headers, body }),
    options.env ?? makeEnv(),
    ctx,
  );
  await waitOnExecutionContext(ctx);
  const text = await res.text();
  let json: any = undefined;
  try {
    json = JSON.parse(text);
  } catch {
    json = undefined;
  }
  return { status: res.status, headers: res.headers, text, json };
}

export type { AppOptions };
