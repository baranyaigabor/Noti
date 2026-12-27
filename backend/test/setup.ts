import { applyD1Migrations, env } from 'cloudflare:test';

// Apply the real migrations from migrations/ to the isolated local D1 database.
await applyD1Migrations(env.DB, env.TEST_MIGRATIONS);
