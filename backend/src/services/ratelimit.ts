/**
 * Per-channel rate limit (60 requests per minute, configured in wrangler.toml).
 * Behind an interface so tests can inject a deterministic limiter.
 */
export type RateLimitDecision = { allowed: true } | { allowed: false; retryAfter: number };

export interface RateLimiter {
  limit(key: string): Promise<RateLimitDecision>;
}

/**
 * The binding's period is 60 s, so a client blocked now is free again within a minute.
 * The binding does not report the exact reset time, so the full period is sent.
 */
export const RATE_LIMIT_RETRY_AFTER_SECONDS = 60;

/** Workers Rate Limiting binding. Counts are approximate and per Cloudflare location (see SPEC/README). */
export function bindingRateLimiter(binding: RateLimit): RateLimiter {
  return {
    async limit(key: string): Promise<RateLimitDecision> {
      const { success } = await binding.limit({ key });
      return success ? { allowed: true } : { allowed: false, retryAfter: RATE_LIMIT_RETRY_AFTER_SECONDS };
    },
  };
}
