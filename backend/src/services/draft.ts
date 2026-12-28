import type { Card } from './card';
import type { Level } from './levels';

/** What a recogniser or the generic reader can say about one webhook. Every field is optional in spirit: null = not given. */
export interface Draft {
  title: string | null;
  subtitle?: string | null;
  body: string | null;
  level: Level | null;
  url?: string | null;
  openPath?: string | null;
  card?: Card | null;
  /** Same key = same incident (for example recovered replaces triggered). Hashed with the hook token before use. */
  incidentKey?: string | null;
}

export interface Ctx {
  channelName: string;
}
