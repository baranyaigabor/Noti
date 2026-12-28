import type { Context } from 'hono';
import { dispatchEvent } from '../services/dispatch';
import { log, maskHookToken } from '../services/log';
import { parseWebhook } from '../services/parser';
import { bindingRateLimiter, type RateLimiter } from '../services/ratelimit';
import { readCappedText } from '../services/text';
import { isHookToken, nowSeconds } from '../services/util';
import type { AppContext, AppEnv } from '../types';

/** Body bytes read from a webhook request. Anything beyond this is dropped, never an error. */
export const MAX_HOOK_BODY_BYTES = 16 * 1024;

interface ChannelRow {
  hook_token: string;
  name: string;
  snoozed_until: number | null;
}

export type LimiterResolver = (env: AppEnv) => RateLimiter;

export const defaultLimiter: LimiterResolver = (env) => bindingRateLimiter(env.HOOK_RATE_LIMIT);

/**
 * POST and GET /h/:hook_token. Order: 410 (unknown channel), 429 (rate limit),
 * then the capped body, then 200. All APNs work runs in ctx.waitUntil().
 */
export async function handleHook(
  c: Context<AppContext, '/h/:hook_token'>,
  resolveLimiter: LimiterResolver,
): Promise<Response> {
  const hookToken = c.req.param('hook_token');
  // Malformed tokens cannot exist, so they are answered without a database read.
  if (!isHookToken(hookToken)) return c.json({ error: 'channel_deleted_or_invalid' }, 410);
  const channel = await c.env.DB.prepare('SELECT hook_token, name, snoozed_until FROM channels WHERE hook_token = ?')
    .bind(hookToken)
    .first<ChannelRow>();
  if (!channel) return c.json({ error: 'channel_deleted_or_invalid' }, 410);

  // Hono serves HEAD through the GET route. A link checker probing the URL must not send a push.
  if (c.req.raw.method === 'HEAD') return c.body(null, 200);

  const decision = await resolveLimiter(c.env).limit(hookToken);
  if (!decision.allowed) {
    c.header('Retry-After', String(decision.retryAfter));
    return c.json({ error: 'rate_limited' }, 429);
  }

  const { text, truncated } = await readCappedText(c.req.raw.body, MAX_HOOK_BODY_BYTES);
  const parseInput = {
    method: c.req.method,
    contentType: c.req.header('content-type') ?? null,
    query: new URL(c.req.url).searchParams,
    bodyText: text,
    channelName: channel.name,
  };
  const nowSec = nowSeconds();
  const env = c.env;
  c.executionCtx.waitUntil(
    (async () => {
      const event = parseWebhook(parseInput);
      await dispatchEvent(
        env,
        { hookToken: channel.hook_token, channelName: channel.name, snoozedUntil: channel.snoozed_until, event },
        nowSec,
      );
    })().catch((error: unknown) => {
      log.error('hook_background_failed', {
        hook: maskHookToken(hookToken),
        error: error instanceof Error ? error.name : 'unknown',
      });
    }),
  );

  if (truncated) log.info('hook_body_truncated', { hook: maskHookToken(hookToken), limit: MAX_HOOK_BODY_BYTES });
  return c.json({ ok: true });
}
