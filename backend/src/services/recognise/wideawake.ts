import { fieldLabel } from '../format';
import { arr, isObj, own, text, type Obj } from '../guards';
import type { Draft } from '../draft';
import type { Level } from '../levels';
import type { Card, Field } from '../card';

interface Detail {
  label: string;
  value: string;
  note: string | null;
}

function details(obj: Obj): Detail[] {
  const out: Detail[] = [];
  for (const item of arr(obj, 'details', 8)) {
    if (!isObj(item)) continue;
    const label = text(own(item, 'label'), 40);
    const value = text(own(item, 'value'), 120);
    if (label === null || value === null) continue;
    out.push({ label, value, note: text(own(item, 'note'), 80) });
  }
  return out;
}

function valueOf(list: Detail[], label: string): string | null {
  return list.find((detail) => detail.label === label)?.value ?? null;
}

/** `18%` -> 18. Anchored and bounded, so it cannot backtrack badly. */
function percentOf(raw: string | null): number | null {
  if (raw === null) return null;
  const match = /^(\d{1,3}(?:\.\d{1,2})?)%$/.exec(raw.trim());
  return match === null ? null : Number(match[1]);
}

/** `(threshold: 20%)` -> 20. */
function thresholdOf(note: string | null): number | null {
  if (note === null) return null;
  const match = /threshold:\s*(\d{1,3}(?:\.\d{1,2})?)%/.exec(note);
  return match === null ? null : Number(match[1]);
}

const SEVERITY_WORD = new Map<string, string>([
  ['critical', 'Critical'],
  ['warning', 'Warning'],
  ['info', 'Info'],
]);

/** WideAwake's own webhook (source "WideAwake"). Severity sets the colour; the event sets the wording. */
export function recogniseWideAwake(obj: Obj): Draft | null {
  if (text(own(obj, 'source'), 40) !== 'WideAwake') return null;
  const event = text(own(obj, 'event'), 40);
  const severity = text(own(obj, 'severity'), 20) ?? 'info';
  const level: Level = severity === 'critical' ? 'red' : severity === 'warning' ? 'yellow' : 'green';
  const host = text(own(obj, 'host'), 80) ?? 'This Mac';
  const list = details(obj);
  const action = valueOf(list, 'Action');
  const isTest = own(obj, 'isTest') === true || event === 'test';
  const subtitle = `WideAwake · ${isTest ? 'Test' : (SEVERITY_WORD.get(severity) ?? 'Info')}`;
  const badge = isTest ? 'TEST' : severity.toUpperCase().slice(0, 14);
  const fields: Field[] = [{ k: 'HOST', v: host }];

  if (isTest) {
    const message = text(own(obj, 'message'), 300) ?? list[0]?.value ?? null;
    const card: Card = { template: 'text', source: 'WideAwake', badge, ...(message !== null ? { text: message } : {}) };
    return { title: `Test from ${host}`, subtitle, body: message, level: 'green', card };
  }

  if (event === 'lowBattery') {
    const batteryDetail = list.find((detail) => detail.label === 'Battery') ?? null;
    const percent = percentOf(batteryDetail?.value ?? null);
    const limit = thresholdOf(batteryDetail?.note ?? null);
    if (action !== null) fields.push({ k: 'ACTION', v: action });
    if (limit !== null) fields.push({ k: 'LIMIT', v: `${limit}%` });
    const shownPercent = batteryDetail?.value ?? null;
    const card: Card = {
      template: 'metric',
      source: 'WideAwake',
      badge,
      label: 'BATTERY',
      ...(shownPercent !== null ? { value: shownPercent } : {}),
      ...(percent !== null
        ? { bar: { value: Math.min(100, percent), min: 0, max: 100, ...(limit !== null ? { limit } : {}), unit: '%' } }
        : {}),
      fields,
    };
    return {
      title: shownPercent !== null ? `${host} battery at ${shownPercent}` : `${host} battery is low`,
      subtitle,
      body: action,
      level,
      card,
    };
  }

  if (event === 'overheating') {
    const thermal = valueOf(list, 'Thermal state');
    if (thermal !== null) fields.push({ k: 'THERMAL', v: thermal });
    if (action !== null) fields.push({ k: 'ACTION', v: action });
    const card: Card = { template: 'status', source: 'WideAwake', badge, value: 'HOT', label: 'THERMAL STATE', fields };
    const body = thermal === null ? action : `Thermal state ${thermal}${action !== null && action !== 'None (alert only)' ? ` · ${action}` : ''}`;
    return { title: `${host} is overheating`, subtitle, body, level, card };
  }

  if (event === 'ssidLost') {
    if (action !== null) fields.push({ k: 'ACTION', v: action });
    const card: Card = { template: 'status', source: 'WideAwake', badge, value: 'OFF NETWORK', label: 'WI-FI', fields };
    return { title: `${host} left trusted Wi-Fi`, subtitle, body: 'Session stopped', level, card };
  }

  if (event === 'timerExpired') {
    if (action !== null) fields.push({ k: 'ACTION', v: action });
    const card: Card = { template: 'status', source: 'WideAwake', badge, value: 'EXPIRED', label: 'TIMER', fields };
    return { title: `Timer expired on ${host}`, subtitle, body: 'Session stopped', level, card };
  }

  // Unknown event: the sender's own title and message, and the details as fields.
  for (const detail of list.slice(0, 5)) fields.push({ k: fieldLabel(detail.label), v: detail.value });
  const title = text(own(obj, 'title'), 120) ?? host;
  const card: Card = { template: 'data', source: 'WideAwake', badge, fields: fields.slice(0, 6) };
  return { title, subtitle, body: text(own(obj, 'message'), 300), level, card };
}
