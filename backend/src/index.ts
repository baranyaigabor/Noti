import { Hono } from 'hono';
import { channelRoutes } from './routes/channels';
import { deviceRoutes } from './routes/device';
import { defaultLimiter, handleHook, type LimiterResolver } from './routes/hook';
import { syncRoutes } from './routes/sync';
import { log } from './services/log';
import { bindingRateLimiter, type RateLimiter } from './services/ratelimit';
import { isDeviceSecret } from './services/validation';
import type { AppContext, AppEnv } from './types';

export interface AppOptions {
  /** Test seam: inject a deterministic limiter. Production uses the Workers Rate Limiting binding. */
  rateLimiter?: (env: AppEnv) => RateLimiter;
  /** Test seam for the per-IP limiter on /v1/*. */
  apiRateLimiter?: (env: AppEnv) => RateLimiter;
  /** Test seam for the claim limiter (POST /v1/sync/claim). */
  claimRateLimiter?: (env: AppEnv) => RateLimiter;
}

/** Rate limit key for a client. One IPv6 customer owns at least a /64, so the whole /64 counts as one client. */
export function clientKey(ip: string): string {
  if (!ip.includes(':')) return ip;
  const [head = '', tail] = ip.split('::');
  const left = head === '' ? [] : head.split(':');
  const right = tail === undefined || tail === '' ? [] : tail.split(':');
  const zeros = tail === undefined ? 0 : Math.max(0, 8 - left.length - right.length);
  const groups = [...left, ...Array.from({ length: zeros }, () => '0'), ...right];
  return `${groups.slice(0, 4).map((group) => group.toLowerCase().replace(/^0+(?=.)/, '')).join(':')}::/64`;
}

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, '0')).join('');
}

export function createApp(options: AppOptions = {}): Hono<AppContext> {
  const resolveLimiter: LimiterResolver = options.rateLimiter ?? defaultLimiter;
  const resolveApiLimiter = options.apiRateLimiter ?? ((env: AppEnv) => bindingRateLimiter(env.API_RATE_LIMIT));
  const resolveClaimLimiter = options.claimRateLimiter ?? ((env: AppEnv) => bindingRateLimiter(env.CLAIM_RATE_LIMIT));
  const app = new Hono<AppContext>();

  // Anyone can invent a device secret, so writes are braked per client IP. Cloudflare always sets this header.
  app.use('/v1/*', async (c, next) => {
    const ip = c.req.header('cf-connecting-ip');
    if (ip !== undefined) {
      const decision = await resolveApiLimiter(c.env).limit(clientKey(ip));
      if (!decision.allowed) {
        c.header('Retry-After', String(decision.retryAfter));
        return c.json({ error: 'rate_limited' }, 429);
      }
    }
    await next();
  });

  // Every /v1/* call needs a well-formed X-Device-Secret. Unknown devices are handled per route.
  app.use('/v1/*', async (c, next) => {
    const secret = (c.req.header('x-device-secret') ?? '').toLowerCase();
    if (!isDeviceSecret(secret)) return c.json({ error: 'unauthorized' }, 401);
    c.set('deviceSecret', secret);
    await next();
  });

  // Claims are the guessing surface of pairing: 10 a minute per client IP, so a few typos never lock anyone out.
  // Without a client IP (local development only) the key is a hash of the device secret, never the secret itself.
  app.use('/v1/sync/claim', async (c, next) => {
    if (c.req.method !== 'POST') return next();
    const ip = c.req.header('cf-connecting-ip');
    const key = ip !== undefined ? `ip:${clientKey(ip)}` : `device:${await sha256Hex(c.var.deviceSecret)}`;
    const decision = await resolveClaimLimiter(c.env).limit(key);
    if (!decision.allowed) {
      c.header('Retry-After', String(decision.retryAfter));
      return c.json({ error: 'rate_limited' }, 429);
    }
    await next();
  });

  app.route('/v1', deviceRoutes);
  app.route('/v1', channelRoutes);
  app.route('/v1', syncRoutes);
  app.on(['GET', 'POST'], '/h/:hook_token', (c) => handleHook(c, resolveLimiter));

  app.notFound((c) => c.json({ error: 'not_found' }, 404));
  app.onError((error, c) => {
    log.error('unhandled_error', { error: error.name });
    return c.json({ error: 'internal_error' }, 500);
  });

  return app;
}

const app = createApp();
export default app;
