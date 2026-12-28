import { formatDateTime } from '../format';
import { nested, numberOf, own, positiveInt, text, validHttpUrl, type Obj } from '../guards';
import type { Draft } from '../draft';
import type { Level } from '../levels';
import type { Card, Field } from '../card';

/** Uptime Kuma heartbeat.status: 0 = down (red), 1 = up (green), 2 = pending (yellow), other numbers = green. */
export function uptimeLevel(status: unknown): Level | null {
  let numeric: number | null = null;
  if (typeof status === 'number') numeric = status;
  else if (typeof status === 'string' && /^\d{1,3}$/.test(status.trim())) numeric = Number(status.trim());
  if (numeric === null || !Number.isFinite(numeric)) return null;
  if (numeric === 0) return 'red';
  if (numeric === 2) return 'yellow';
  return 'green';
}

/** Uptime Kuma webhook: `heartbeat` + `monitor` + `msg`. The incident key is the monitor, so recovery replaces the outage. */
export function recogniseUptimeKuma(obj: Obj): Draft | null {
  const heartbeat = nested(obj, 'heartbeat');
  if (heartbeat === null) return null;
  const level = uptimeLevel(own(heartbeat, 'status'));
  if (level === null) return null;

  const monitor = nested(obj, 'monitor');
  const name = (monitor === null ? null : text(own(monitor, 'name'), 120)) ?? 'Monitor';
  const verb = level === 'red' ? 'down' : level === 'yellow' ? 'pending' : 'up';
  const state = level === 'red' ? 'Critical' : level === 'yellow' ? 'Pending' : 'Resolved';
  const badge = level === 'red' ? 'CRITICAL' : level === 'yellow' ? 'PENDING' : 'RESOLVED';
  const message = text(own(obj, 'msg'), 300) ?? text(own(heartbeat, 'msg'), 300);
  const ping = numberOf(own(heartbeat, 'ping'));
  const time = text(own(heartbeat, 'time'), 40);
  const checked = time === null ? null : formatDateTime(time);

  const fields: Field[] = [];
  if (message !== null) fields.push({ k: 'RESPONSE', v: message });
  if (ping !== null) fields.push({ k: 'PING', v: `${Math.round(ping)} ms` });
  if (checked !== null) fields.push({ k: 'CHECKED', v: checked });

  const card: Card = {
    template: 'status',
    source: 'Uptime Kuma',
    badge,
    value: verb.toUpperCase(),
    label: name.toUpperCase().slice(0, 40),
    open: 'Open site',
    ...(fields.length > 0 ? { fields } : {}),
  };
  const monitorId = monitor === null ? null : positiveInt(own(monitor, 'id'));

  return {
    title: `${name} is ${verb}`,
    subtitle: `Uptime · ${state}`,
    body: message,
    level,
    url: monitor === null ? null : validHttpUrl(own(monitor, 'url')),
    card,
    incidentKey: monitorId === null ? null : `kuma:${monitorId}`,
  };
}
