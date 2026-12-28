import { arr, isObj, nested, own, text, validHttpUrl, type Obj } from '../guards';
import { classify, type Level } from '../levels';
import type { Draft } from '../draft';
import type { Card, Field } from '../card';

/**
 * Alertmanager and Grafana unified alerting: an `alerts` array whose items carry `labels` and
 * `annotations`. The fingerprint is the incident key, so the resolved notice replaces the firing one.
 */
export function recogniseAlerts(obj: Obj): Draft | null {
  const alerts = arr(obj, 'alerts', 20).filter(isObj);
  const first = alerts[0];
  if (first === undefined) return null;
  const labels = nested(first, 'labels');
  if (labels === null) return null;

  const annotations = nested(first, 'annotations');
  const status = text(own(first, 'status'), 20) ?? text(own(obj, 'status'), 20) ?? 'firing';
  const resolved = status.toLowerCase() === 'resolved';
  const severity = text(own(labels, 'severity'), 20);
  const level: Level = resolved ? 'green' : (classify(severity) ?? 'red');
  const alertName = text(own(labels, 'alertname'), 120) ?? 'Alert';
  const instance = text(own(labels, 'instance'), 120);
  const count = alerts.length;
  const sender = own(obj, 'orgId') !== undefined ? 'Grafana' : 'Alertmanager';
  const onInstance = instance === null ? '' : ` on ${instance}`;
  const title = `${alertName}${onInstance}${resolved ? ' resolved' : ''}${count > 1 ? ` (+${count - 1} more)` : ''}`;
  const body =
    annotations === null ? null : (text(own(annotations, 'summary'), 300) ?? text(own(annotations, 'description'), 300));

  const fields: Field[] = [];
  if (instance !== null) fields.push({ k: 'INSTANCE', v: instance });
  if (severity !== null) fields.push({ k: 'SEVERITY', v: severity.toUpperCase() });
  if (count > 1) fields.push({ k: 'ALERTS', v: String(count) });
  const card: Card = {
    template: 'status',
    source: sender,
    badge: resolved ? 'RESOLVED' : level === 'red' ? 'CRITICAL' : 'WARNING',
    value: resolved ? 'RESOLVED' : 'FIRING',
    title: alertName,
    ...(fields.length > 0 ? { fields } : {}),
  };
  const fingerprint = text(own(first, 'fingerprint'), 80);
  const state = resolved ? 'Resolved' : level === 'red' ? 'Critical' : level === 'yellow' ? 'Warning' : 'Info';

  return {
    title,
    subtitle: `${sender} · ${state}`,
    body,
    level,
    url: validHttpUrl(own(first, 'generatorURL')) ?? validHttpUrl(own(obj, 'externalURL')),
    card,
    // A grouped payload has no single incident: only one alert is keyed.
    incidentKey: fingerprint === null || count !== 1 ? null : `alert:${fingerprint}`,
  };
}
