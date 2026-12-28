import { formatBytes, formatClock, formatDuration, formatNumber, formatPercent, humaniseWords } from '../format';
import { nested, numberOf, own, text, validHttpUrl, type Obj } from '../guards';
import type { Draft } from '../draft';
import type { Level } from '../levels';
import { unixField, type Card, type Field } from '../card';

/** Known labels for the usual metrics. Other keys are humanised. */
const METRIC_LABELS = new Map<string, string>([
  ['cpu.usage', 'CPU'],
  ['memory.usage', 'Memory'],
  ['gpu.usage', 'GPU'],
  ['disk', 'Disk'],
  ['disk.usage', 'Disk'],
]);

function metricLabel(key: string | null): string {
  if (key === null) return 'Metric';
  const known = METRIC_LABELS.get(key);
  if (known !== undefined) return known;
  const words = humaniseWords(key);
  return words.charAt(0).toUpperCase() + words.slice(1);
}

function isPercentKey(key: string | null): boolean {
  return key !== null && (key.endsWith('.usage') || key === 'disk');
}

/**
 * NodeStats alerts, old and new shape. Triggered (high or low) and offline are red, recovered is green.
 * The incident key is the rule id, so a recovered event replaces the triggered one on the device.
 */
export function recogniseNodeStats(obj: Obj): Draft | null {
  const rule = nested(obj, 'rule');
  const transition = text(own(obj, 'transition'), 20);
  const source = text(own(obj, 'source'), 40);
  const isAlert = transition === 'triggered' || transition === 'recovered';
  if (source !== 'NodeStats' && !(rule !== null && isAlert)) return null;

  const kind = rule === null ? null : text(own(rule, 'kind'), 20);
  const offline = kind === 'offline';
  const low = kind === 'low';
  const recovered = transition === 'recovered';
  const node = nested(obj, 'node');
  const nodeName = node === null ? null : (text(own(node, 'name'), 80) ?? text(own(node, 'hostname'), 80));
  const metric = nested(obj, 'metric');
  const metricKey = (metric === null ? null : text(own(metric, 'key'), 80)) ?? (rule === null ? null : text(own(rule, 'metricKey'), 80));
  const unit = (metric === null ? null : text(own(metric, 'unit'), 8)) ?? (isPercentKey(metricKey) ? '%' : null);
  // The short known label first: `CPU 96%` reads better than `CPU usage 96%`.
  const metricName =
    METRIC_LABELS.get(metricKey ?? '') ?? (metric === null ? null : text(own(metric, 'label'), 40)) ?? metricLabel(metricKey);
  const percent = unit === '%';

  const value = numberOf(own(obj, 'value'));
  const threshold = rule === null ? null : numberOf(own(rule, 'threshold'));
  const ruleWindow = rule === null ? null : numberOf(own(rule, 'durationSeconds'));
  const lasted = numberOf(own(obj, 'durationSeconds'));
  const peak = numberOf(own(obj, 'peak'));
  const startedAt = text(own(obj, 'startedAt'), 40);

  const fmt = (n: number): string => {
    if (percent) return formatPercent(n);
    if (unit === 'B' || unit === 'bytes') return formatBytes(n) ?? formatNumber(n);
    if (unit === 'B/s') return `${formatBytes(n) ?? formatNumber(n)}/s`;
    return unit ? `${formatNumber(n)} ${unit}` : formatNumber(n);
  };
  const short = (n: number): string => (percent ? `${Math.round(n)}%` : fmt(n));
  const onNode = nodeName === null ? '' : ` on ${nodeName}`;
  const state = recovered ? 'Resolved' : offline ? 'Offline' : 'Critical';
  const level: Level = recovered ? 'green' : 'red';
  const thresholdText = threshold === null ? null : fmt(threshold);
  const windowText = ruleWindow === null ? null : formatDuration(ruleWindow);
  const lastedText = lasted === null ? null : formatDuration(lasted);

  let title: string;
  let body: string | null;
  if (offline && recovered) {
    title = `${nodeName ?? 'Node'} is back online`;
    body = lastedText !== null ? `Was offline for ${lastedText}` : null;
  } else if (offline) {
    title = `${nodeName ?? 'Node'} is offline`;
    body = lastedText !== null ? `Offline for ${lastedText}` : windowText !== null ? `No response for ${windowText}` : 'No response';
  } else if (recovered) {
    title = `${metricName} back to normal${onNode}`;
    body =
      value === null
        ? 'Back within limits'
        : `${fmt(value)} now${lastedText === null ? '' : `, was ${low ? 'low' : 'high'} for ${lastedText}`}`;
  } else {
    title = value === null ? `${metricName} ${low ? 'low' : 'high'}${onNode}` : `${metricName} ${short(value)}${onNode}`;
    body =
      thresholdText === null
        ? null
        : `${low ? 'Below' : 'Above'} ${thresholdText}${windowText === null ? '' : ` for ${windowText}`}`;
  }

  const fields: Field[] = [];
  if (nodeName !== null) fields.push({ k: 'NODE', v: nodeName });
  if (!offline && !recovered) {
    if (thresholdText !== null) fields.push({ k: 'LIMIT', v: thresholdText });
    if (windowText !== null) fields.push({ k: 'FOR', v: windowText });
    const since = startedAt === null ? null : formatClock(startedAt);
    if (since !== null) fields.push({ k: 'SINCE', v: since, ...unixField(startedAt) });
  }
  if (recovered) {
    if (peak !== null) fields.push({ k: 'PEAK', v: fmt(peak) });
    if (lastedText !== null) fields.push({ k: 'LASTED', v: lastedText });
  }

  const sourceName = source ?? 'NodeStats';
  const shownValue = value !== null ? fmt(value) : offline ? (recovered ? 'ONLINE' : 'OFFLINE') : null;
  const limitBar =
    percent && value !== null && value >= 0 && value <= 100
      ? {
          value,
          min: 0,
          max: 100,
          ...(threshold !== null && threshold >= 0 && threshold <= 100 ? { limit: threshold } : {}),
          unit: '%',
        }
      : null;
  const card: Card = {
    template: offline ? 'status' : 'metric',
    source: sourceName,
    badge: recovered ? 'RESOLVED' : 'CRITICAL',
    ...(offline ? {} : { label: metricName.toUpperCase() }),
    open: `Open ${sourceName}`.slice(0, 24),
    ...(shownValue !== null ? { value: shownValue } : {}),
    ...(limitBar !== null ? { bar: limitBar } : {}),
    ...(fields.length > 0 ? { fields: fields.slice(0, 6) } : {}),
  };

  return {
    title,
    subtitle: `${sourceName} · ${state}`,
    body,
    level,
    url: validHttpUrl(own(obj, 'url')),
    card,
    incidentKey: rule === null ? null : text(own(rule, 'id'), 80),
  };
}
