import { arr, isObj, nested, own, positiveInt, text, validHttpsUrl, type Obj } from '../guards';
import type { Draft } from '../draft';
import type { Level } from '../levels';
import type { Card, Field } from '../card';

interface Spec {
  state: string;
  level: Level;
  badge: string | null;
}

/** Seerr / Overseerr / Jellyseerr default payload, by notification_type. A Map cannot be reached through the prototype. */
const SPECS = new Map<string, Spec>([
  ['MEDIA_PENDING', { state: 'Waiting for approval', level: 'yellow', badge: 'PENDING' }],
  ['MEDIA_APPROVED', { state: 'Approved', level: 'green', badge: 'APPROVED' }],
  ['MEDIA_AUTO_APPROVED', { state: 'Auto-approved', level: 'green', badge: 'APPROVED' }],
  ['MEDIA_AVAILABLE', { state: 'Available', level: 'green', badge: 'AVAILABLE' }],
  ['MEDIA_DECLINED', { state: 'Declined', level: 'red', badge: 'DECLINED' }],
  ['MEDIA_FAILED', { state: 'Failed', level: 'red', badge: 'FAILED' }],
  ['ISSUE_CREATED', { state: 'Issue reported', level: 'yellow', badge: 'OPEN' }],
  ['ISSUE_COMMENT', { state: 'New comment', level: 'green', badge: 'COMMENT' }],
  ['ISSUE_RESOLVED', { state: 'Resolved', level: 'green', badge: 'RESOLVED' }],
  ['ISSUE_REOPENED', { state: 'Reopened', level: 'yellow', badge: 'REOPENED' }],
  ['TEST_NOTIFICATION', { state: 'Test', level: 'green', badge: null }],
]);

function mediaKind(raw: string | null): string | null {
  if (raw === 'movie') return 'Movie';
  if (raw === 'tv') return 'TV show';
  return null;
}

function yearFrom(obj: Obj): string | null {
  for (const item of arr(obj, 'extra', 12)) {
    if (!isObj(item)) continue;
    const name = text(own(item, 'name'), 40)?.toLowerCase() ?? '';
    const value = text(own(item, 'value'), 10) ?? '';
    if (name.includes('year') && /^\d{4}$/.test(value)) return value;
  }
  return null;
}

/** `Requested Seasons` of a series, as Seerr writes it: `1, 2`. */
function seasonsFrom(obj: Obj): string | null {
  for (const item of arr(obj, 'extra', 12)) {
    if (isObj(item) && text(own(item, 'name'), 40)?.toLowerCase().includes('season')) return text(own(item, 'value'), 60);
  }
  return null;
}

/** Seerr media, issue and request events. The title says who did what; the body the most useful detail. */
export function recogniseSeerr(obj: Obj): Draft | null {
  const type = text(own(obj, 'notification_type'), 40);
  const spec = type === null ? undefined : SPECS.get(type);
  if (type === null || spec === undefined) return null;

  // The default subject is `Dune: Part Two (2024)`.
  const rawSubject = text(own(obj, 'subject'), 120);
  const dated = rawSubject === null ? null : /^(.{1,110}) \((\d{4})\)$/.exec(rawSubject);
  const subject = dated?.[1] ?? rawSubject;
  const message = text(own(obj, 'message'), 500);
  const media = nested(obj, 'media');
  const request = nested(obj, 'request');
  const issue = nested(obj, 'issue');
  const comment = nested(obj, 'comment');
  const kind = mediaKind(media === null ? null : text(own(media, 'media_type'), 10));
  const tmdbId = media === null ? null : positiveInt(own(media, 'tmdbId'));
  const requester = request === null ? null : text(own(request, 'requestedBy_username'), 60);
  const reporter = issue === null ? null : text(own(issue, 'reportedBy_username'), 60);
  const commenter = comment === null ? null : text(own(comment, 'commentedBy_username'), 60);
  const issueId = issue === null ? null : positiveInt(own(issue, 'issue_id'));
  const issueType = issue === null ? null : text(own(issue, 'issue_type'), 20);
  const requestId = request === null ? null : positiveInt(own(request, 'request_id'));
  const year = dated?.[2] ?? yearFrom(obj);
  const seasons = seasonsFrom(obj);
  const name = subject ?? 'Media';
  const detail = [kind, year].filter((part): part is string => part !== null).join(' · ') || null;

  let title: string;
  let body: string | null = detail;
  let fieldKey = 'REQUESTED BY';
  let fieldValue = requester;
  switch (type) {
    case 'MEDIA_PENDING':
      title = requester !== null ? `${requester} requested ${name}` : `${name} needs approval`;
      break;
    case 'MEDIA_APPROVED':
      title = `${name} approved`;
      break;
    case 'MEDIA_AUTO_APPROVED':
      title = `${name} approved automatically`;
      break;
    case 'MEDIA_AVAILABLE':
      title = `${name} is ready to watch`;
      break;
    case 'MEDIA_DECLINED':
      title = `${name} request declined`;
      break;
    case 'MEDIA_FAILED':
      title = `${name} failed`;
      break;
    case 'ISSUE_CREATED':
      title = reporter !== null ? `${reporter} reported a problem with ${name}` : `Problem reported with ${name}`;
      body = issueType !== null ? `${issueType.charAt(0).toUpperCase()}${issueType.slice(1)} issue` : detail;
      fieldKey = 'REPORTED BY';
      fieldValue = reporter;
      break;
    case 'ISSUE_COMMENT':
      title = commenter !== null ? `${commenter} commented on ${name}` : `New comment on ${name}`;
      body = text(own(comment ?? {}, 'comment_message'), 200);
      fieldKey = 'COMMENT BY';
      fieldValue = commenter;
      break;
    case 'ISSUE_RESOLVED':
      title = `${name} problem resolved`;
      fieldKey = 'REPORTED BY';
      fieldValue = reporter;
      break;
    case 'ISSUE_REOPENED':
      title = `${name} problem reopened`;
      fieldKey = 'REPORTED BY';
      fieldValue = reporter;
      break;
    default:
      title = 'Seerr test notification';
      body = null;
  }

  // Open target: an issue page, the requests list, or the title's own page on the sender.
  const issueKind = type.startsWith('ISSUE_') && issueId !== null;
  let openPath: string | null = null;
  if (issueKind) openPath = `/issues/${issueId}`;
  else if (type === 'MEDIA_PENDING') openPath = '/requests';
  else if (kind !== null && tmdbId !== null) openPath = `/${kind === 'Movie' ? 'movie' : 'tv'}/${tmdbId}`;

  const fields: Field[] = [];
  if (fieldValue !== null) fields.push({ k: fieldKey, v: fieldValue });
  if (seasons !== null) fields.push({ k: 'SEASONS', v: seasons });
  const image = validHttpsUrl(own(obj, 'image'));
  const media_ = media !== null;
  const card: Card = {
    template: media_ ? 'media' : 'message',
    source: 'Seerr',
    badge: spec.badge ?? 'TEST',
    title: media_ ? name : undefined,
    detail: detail ?? undefined,
    text: message ?? undefined,
    from: fieldValue ?? undefined,
    image: image ?? undefined,
    fields: fields.length > 0 ? fields : undefined,
    open: openPath !== null ? 'Open in Seerr' : undefined,
  };
  // Remove undefined keys so the card stays clean JSON.
  for (const key of Object.keys(card) as (keyof Card)[]) {
    if (card[key] === undefined) delete card[key];
  }

  return {
    title,
    subtitle: `Seerr · ${spec.state}`,
    body,
    level: spec.level,
    url: null,
    openPath,
    card,
    incidentKey: requestId !== null ? `seerr:request:${requestId}` : issueId !== null ? `seerr:issue:${issueId}` : null,
  };
}
