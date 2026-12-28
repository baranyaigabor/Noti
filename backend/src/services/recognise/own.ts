import { isObj, own, text, validOpenPath, type Obj } from '../guards';
import { sanitizeCard } from '../card';
import { normalizeLevel } from '../levels';
import type { Draft } from '../draft';

/**
 * Our own scripts: a top-level `card` object in the contract format, together with title, subtitle,
 * body, level, url and open_path. Every key is validated; bad keys are ignored.
 */
export function recogniseOwnCard(obj: Obj): Draft | null {
  if (!isObj(own(obj, 'card'))) return null;
  const card = sanitizeCard(own(obj, 'card'));
  const title = text(own(obj, 'title'), 120) ?? text(own(obj, 'subject'), 120);
  const body = text(own(obj, 'body'), 500) ?? text(own(obj, 'message'), 500) ?? text(own(obj, 'text'), 500);
  const level = own(obj, 'level') ?? own(obj, 'severity');
  return {
    title,
    subtitle: text(own(obj, 'subtitle'), 120),
    body,
    level: level === undefined ? null : normalizeLevel(level),
    openPath: validOpenPath(own(obj, 'open_path')),
    card,
  };
}
