import { classify, type Level } from '../levels';
import { nested, own, text, validHttpUrl, type Obj } from '../guards';
import type { Draft } from '../draft';
import type { Card, Field } from '../card';

/** Sentry sends counts as strings or as integers. */
function countOf(raw: unknown): string | null {
  if (typeof raw === 'number' && Number.isSafeInteger(raw) && raw >= 0) return String(raw);
  return text(raw, 12);
}

/**
 * Sentry issue and event alerts (`action` plus `data.issue` or `data.event`), and metric alerts
 * (`data.metric_alert`). Error levels are red, warnings yellow, resolved green.
 */
export function recogniseSentry(obj: Obj): Draft | null {
  const action = text(own(obj, 'action'), 40);
  const data = nested(obj, 'data');
  if (action === null || data === null) return null;
  const metric = nested(data, 'metric_alert');
  const issue = nested(data, 'issue') ?? nested(data, 'event');
  if (metric === null && issue === null) return null;

  if (metric !== null) {
    const status = text(own(metric, 'status'), 20)?.toLowerCase() ?? action;
    const level: Level = status === 'resolved' ? 'green' : status === 'warning' ? 'yellow' : 'red';
    const rule = nested(metric, 'alert_rule');
    const name = text(own(metric, 'title'), 120) ?? (rule === null ? null : text(own(rule, 'name'), 120)) ?? 'Metric alert';
    const resolved = level === 'green';
    const card: Card = {
      template: 'status',
      source: 'Sentry',
      badge: resolved ? 'RESOLVED' : level === 'yellow' ? 'WARNING' : 'CRITICAL',
      value: resolved ? 'RESOLVED' : 'ALERT',
      label: 'METRIC',
      open: 'Open issue',
    };
    return {
      title: name,
      subtitle: `Sentry · ${resolved ? 'Resolved' : level === 'yellow' ? 'Warning' : 'Critical'}`,
      body: null,
      level,
      url: validHttpUrl(own(metric, 'web_url')),
      card,
    };
  }

  if (issue === null) return null;
  const issueNode = issue;
  const resolved = action === 'resolved';
  const level: Level = resolved ? 'green' : (classify(own(issueNode, 'level')) ?? 'green');
  const meta = nested(issueNode, 'metadata');
  const type = meta === null ? null : text(own(meta, 'type'), 80);
  const value = meta === null ? null : text(own(meta, 'value'), 300);
  const culprit = text(own(issueNode, 'culprit'), 200);
  const issueTitle = text(own(issueNode, 'title'), 200);
  const title = type !== null && culprit !== null ? `${type} in ${culprit}` : (issueTitle ?? 'Sentry issue');
  const count = countOf(own(issueNode, 'count'));
  const users = countOf(own(issueNode, 'userCount'));
  const body =
    count !== null && users !== null
      ? `${count} times, ${users} users`
      : count !== null
        ? `${count} times`
        : (value ?? null);
  const project = nested(issueNode, 'project');
  const projectSlug = project === null ? null : text(own(project, 'slug'), 40);
  const fields: Field[] = [];
  if (count !== null) fields.push({ k: 'SEEN', v: `${count} times` });
  if (users !== null) fields.push({ k: 'USERS', v: users });
  if (projectSlug !== null) fields.push({ k: 'PROJECT', v: projectSlug });
  const state = resolved ? 'Resolved' : level === 'red' ? 'Error' : level === 'yellow' ? 'Warning' : 'Info';
  const card: Card = {
    template: 'error',
    source: 'Sentry',
    badge: resolved ? 'RESOLVED' : level === 'red' ? 'ERROR' : level === 'yellow' ? 'WARNING' : 'INFO',
    ...(value !== null ? { text: value } : {}),
    open: 'Open issue',
    ...(fields.length > 0 ? { fields } : {}),
  };
  return {
    title,
    subtitle: `Sentry · ${state}`,
    body,
    level,
    url: validHttpUrl(own(issueNode, 'web_url')) ?? validHttpUrl(own(issueNode, 'permalink')),
    card,
  };
}
