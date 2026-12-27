/** Optional secrets and vars that are not declared in wrangler.toml. Missing values never break the webhook. */
export interface OptionalSecrets {
  APNS_KEY_P8?: string;
  APNS_KEY_ID?: string;
  APNS_TEAM_ID?: string;
  PUBLIC_BASE_URL?: string;
}

/** Generated Env (wrangler types) plus the optional secrets above. */
export type AppEnv = Env & OptionalSecrets;

export interface AppContext {
  Bindings: AppEnv;
  Variables: { deviceSecret: string };
}

export type Platform = 'ios' | 'macos' | 'watchos';
export type ApnsEnvironment = 'production' | 'sandbox';
