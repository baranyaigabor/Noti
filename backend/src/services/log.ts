/**
 * Structured logs. Callers must never pass payload content, device secrets or full hook tokens.
 * Use maskHookToken() for anything that identifies a channel.
 */
export type LogFields = Record<string, string | number | boolean | null | undefined>;

function emit(level: 'info' | 'warn' | 'error', event: string, fields: LogFields): void {
  const line = JSON.stringify({ level, event, ts: new Date().toISOString(), ...fields });
  if (level === 'error') console.error(line);
  else if (level === 'warn') console.warn(line);
  else console.log(line);
}

export const log = {
  info: (event: string, fields: LogFields = {}) => emit('info', event, fields),
  warn: (event: string, fields: LogFields = {}) => emit('warn', event, fields),
  error: (event: string, fields: LogFields = {}) => emit('error', event, fields),
};

export function maskHookToken(hookToken: string): string {
  return `${hookToken.slice(0, 6)}…`;
}
