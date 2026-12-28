export type Level = 'red' | 'yellow' | 'green';

const RED_WORDS = new Set([
  'red', 'error', 'err', 'critical', 'crit', 'fatal', 'alert', 'firing', 'alerting', 'down', 'fail', 'failed',
  'declined', 'danger',
]);
const YELLOW_WORDS = new Set(['yellow', 'warn', 'warning', 'degraded', 'pending', 'waiting']);
const GREEN_WORDS = new Set(['green', 'ok', 'info', 'success', 'resolved', 'up', 'good', 'paid']);

/** Known keyword -> level, or null when the word is not recognised. Never throws. */
export function classify(raw: unknown): Level | null {
  if (typeof raw !== 'string') return null;
  const word = raw.trim().toLowerCase();
  if (RED_WORDS.has(word)) return 'red';
  if (YELLOW_WORDS.has(word)) return 'yellow';
  if (GREEN_WORDS.has(word)) return 'green';
  return null;
}

/** Anything unrecognised, missing or non-string is green. */
export function normalizeLevel(raw: unknown): Level {
  return classify(raw) ?? 'green';
}

/** Short state word for subtitles and fallbacks. */
export function levelWord(level: Level): string {
  if (level === 'red') return 'Critical';
  if (level === 'yellow') return 'Warning';
  return 'OK';
}

/**
 * Colour -> level by hue: red, orange/yellow, otherwise green. Neutral greys (small spread between
 * the channels) are green.
 */
export function rgbToLevel(red: number, green: number, blue: number): Level {
  const max = Math.max(red, green, blue);
  const min = Math.min(red, green, blue);
  if (max - min < 40) return 'green';
  if (red === max) return green >= red * 0.5 ? 'yellow' : 'red';
  return 'green';
}

/** Discord embed colour (decimal integer). Null when the value is not a colour. */
export function discordColorToLevel(raw: unknown): Level | null {
  if (typeof raw !== 'number' || !Number.isInteger(raw) || raw < 0 || raw > 0xffffff) return null;
  return rgbToLevel((raw >> 16) & 0xff, (raw >> 8) & 0xff, raw & 0xff);
}

/** Slack attachment colour: good/warning/danger keywords or a #RRGGBB hex string. */
export function slackColorToLevel(raw: unknown): Level | null {
  if (typeof raw !== 'string') return null;
  const word = raw.trim().toLowerCase();
  if (word === 'good') return 'green';
  if (word === 'warning') return 'yellow';
  if (word === 'danger') return 'red';
  const hex = word.startsWith('#') ? word.slice(1) : word;
  if (!/^[0-9a-f]{6}$/.test(hex)) return null;
  return rgbToLevel(parseInt(hex.slice(0, 2), 16), parseInt(hex.slice(2, 4), 16), parseInt(hex.slice(4, 6), 16));
}
