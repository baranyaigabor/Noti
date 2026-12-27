import type { D1Migration } from '@cloudflare/vitest-plugin';

// Test-only binding injected by vitest.config.ts (migrations read from disk).
declare global {
  namespace Cloudflare {
    interface Env {
      TEST_MIGRATIONS: D1Migration[];
    }
  }
}

export {};
