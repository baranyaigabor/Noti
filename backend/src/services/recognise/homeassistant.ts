import { nested, own, text, validHttpUrl, validHttpsUrl, type Obj } from '../guards';
import type { Draft } from '../draft';
import type { Card } from '../card';

/**
 * Home Assistant style notifications: `{title, message, data: {image, url}}`. The picture (https only)
 * becomes an image card; the link is used only when it is a full http(s) URL.
 */
export function recogniseHomeAssistant(obj: Obj): Draft | null {
  const data = nested(obj, 'data');
  if (data === null) return null;
  const image = validHttpsUrl(own(data, 'image'));
  const url = validHttpUrl(own(data, 'url'));
  if (image === null && url === null) return null;
  const title = text(own(obj, 'title'), 120);
  const message = text(own(obj, 'message'), 500);
  if (title === null && message === null) return null;
  const card: Card = {
    template: image !== null ? 'image' : 'message',
    source: 'Home Assistant',
    ...(image !== null ? { image } : {}),
    ...(message !== null ? { text: message } : {}),
    ...(url !== null ? { open: 'Open' } : {}),
  };
  return {
    title: title ?? 'Home Assistant',
    subtitle: 'Home Assistant · Info',
    body: message,
    level: null,
    url,
    card,
  };
}
