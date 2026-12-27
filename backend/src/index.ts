import { Hono } from 'hono';
import { channelRoutes } from './routes/channels';
import { deviceRoutes } from './routes/device';
import { defaultLimiter, handleHook, type LimiterResolver } from './routes/hook';
import { log } from './services/log';
import type { RateLimiter } from './services/ratelimit';
import { isDeviceSecret } from './services/validation';
import type { AppContext, AppEnv } from './types';

export interface AppOptions {
  /** Test seam: inject a deterministic limiter. Production uses the Workers Rate Limiting binding. */
  rateLimiter?: (env: AppEnv) => RateLimiter;
}

export function createApp(options: AppOptions = {}): Hono<AppContext> {
  const resolveLimiter: LimiterResolver = options.rateLimiter ?? defaultLimiter;
  const app = new Hono<AppContext>();

  // Every /v1/* call needs a well-formed X-Device-Secret. Unknown devices are handled per route.
  app.use('/v1/*', async (c, next) => {
    const secret = (c.req.header('x-device-secret') ?? '').toLowerCase();
    if (!isDeviceSecret(secret)) return c.json({ error: 'unauthorized' }, 401);
    c.set('deviceSecret', secret);
    await next();
  });

  app.route('/v1', deviceRoutes);
  app.route('/v1', channelRoutes);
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
