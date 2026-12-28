import type { Ctx, Draft } from '../draft';
import type { Obj } from '../guards';
import { recogniseOwnCard } from './own';
import { recogniseNodeStats } from './nodestats';
import { recogniseWideAwake } from './wideawake';
import { recogniseSeerr } from './seerr';
import { recogniseUptimeKuma } from './uptime';
import { recogniseGitHub } from './github';
import { recogniseStripe } from './stripe';
import { recogniseSentry } from './sentry';
import { recogniseAlerts } from './alerts';
import { recogniseHomeAssistant } from './homeassistant';
import { recogniseDiscord, recogniseSlack } from './chat';

export type Recogniser = (obj: Obj, ctx: Ctx) => Draft | null;

/**
 * Ordered by how specific the shape is. The first recogniser that returns a draft wins; anything
 * unknown falls through to the generic JSON reader.
 */
export const RECOGNISERS: readonly Recogniser[] = [
  recogniseOwnCard,
  recogniseNodeStats,
  recogniseWideAwake,
  recogniseSeerr,
  recogniseUptimeKuma,
  recogniseGitHub,
  recogniseStripe,
  recogniseSentry,
  recogniseAlerts,
  recogniseHomeAssistant,
  recogniseDiscord,
  recogniseSlack,
];
