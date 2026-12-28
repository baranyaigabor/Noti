import { arr, isObj, nested, own, text, validHttpsUrl, validHttpUrl, type Obj } from '../guards';
import { discordColorToLevel, levelWord, slackColorToLevel, type Level } from '../levels';
import { fieldLabel, splitFirstLine, stripMarkdown, stripSlack } from '../format';
import type { Ctx, Draft } from '../draft';
import type { Card, Field } from '../card';

function fieldsFrom(items: unknown[], nameKey: string, valueKey: string, strip: (value: string) => string): Field[] {
  const out: Field[] = [];
  for (const item of items) {
    if (out.length >= 6) break;
    if (!isObj(item)) continue;
    const name = text(own(item, nameKey), 40);
    const value = text(own(item, valueKey), 200);
    if (name === null || value === null) continue;
    const plain = strip(value).slice(0, 80);
    if (plain !== '') out.push({ k: fieldLabel(strip(name)), v: plain });
  }
  return out;
}

/** Discord webhook body: `embeds` (first one is used) or a bare `content` with `username`. */
export function recogniseDiscord(obj: Obj, ctx: Ctx): Draft | null {
  const embeds = arr(obj, 'embeds', 10).filter(isObj);
  const username = text(own(obj, 'username'), 80);
  const content = text(own(obj, 'content'), 2000);

  if (embeds.length === 0) {
    if (content === null || username === null) return null;
    const { first, rest } = splitFirstLine(stripMarkdown(content));
    const titled = first.length > 0 && first.length <= 80;
    return {
      title: titled ? first : username,
      subtitle: `${username} · Info`,
      body: titled ? (rest.slice(0, 500) || null) : stripMarkdown(content).slice(0, 500),
      level: 'green',
      card: { template: 'text', source: username, text: stripMarkdown(content).slice(0, 500) },
    };
  }

  const embed = embeds[0];
  if (embed === undefined) return null;
  const author = own(embed, 'author');
  const authorName = isObj(author) ? text(own(author, 'name'), 80) : null;
  const headline = text(own(embed, 'title'), 200);
  const description = text(own(embed, 'description'), 1000);
  const plainDescription = description === null ? null : stripMarkdown(description).slice(0, 500);
  const fields = fieldsFrom(arr(embed, 'fields', 6), 'name', 'value', stripMarkdown);
  const imageNode = nested(embed, 'image');
  const image = imageNode === null ? null : validHttpsUrl(own(imageNode, 'url'));
  const thumbNode = nested(embed, 'thumbnail');
  const thumbnail = image !== null || thumbNode === null ? null : validHttpsUrl(own(thumbNode, 'url'));
  const level: Level = discordColorToLevel(own(embed, 'color')) ?? 'green';
  const title = headline ?? authorName ?? content ?? username ?? ctx.channelName;
  const body = plainDescription ?? (fields[0] !== undefined ? fields[0].v : null);
  const source = authorName ?? username ?? 'Discord';
  const card: Card = {
    template: image !== null ? 'image' : thumbnail !== null ? 'media' : fields.length > 0 ? 'data' : 'text',
    source,
    badge: level === 'red' ? 'CRITICAL' : level === 'yellow' ? 'WARNING' : 'INFO',
    ...(image !== null ? { image } : {}),
    ...(thumbnail !== null ? { image: thumbnail, title } : {}),
    ...(fields.length > 0 ? { fields } : {}),
    ...(plainDescription !== null ? { text: plainDescription } : {}),
  };
  return {
    title,
    subtitle: `${source} · ${levelWord(level)}`,
    body: body === title ? null : body,
    level,
    url: validHttpUrl(own(embed, 'url')),
    card,
  };
}

/** Slack incoming webhook: `text` plus `attachments` (first used) or `blocks`. */
export function recogniseSlack(obj: Obj, ctx: Ctx): Draft | null {
  const bodyText = text(own(obj, 'text'), 1000);
  const attachments = arr(obj, 'attachments', 10).filter(isObj);
  const blocks = arr(obj, 'blocks', 20).filter(isObj);
  if (bodyText === null || (attachments.length === 0 && blocks.length === 0)) return null;

  const attachment = attachments[0];
  const plainText = stripSlack(bodyText);
  const { first, rest } = splitFirstLine(plainText);
  if (attachment === undefined) {
    const titled = first.length > 0 && first.length <= 80;
    return {
      title: titled ? first : ctx.channelName,
      subtitle: 'Slack · Info',
      body: titled ? rest || null : plainText.slice(0, 500),
      level: 'green',
      card: { template: 'text', source: 'Slack', text: plainText.slice(0, 500) },
    };
  }

  const attachmentTitle = text(own(attachment, 'title'), 200);
  const attachmentText = text(own(attachment, 'text'), 1000);
  const level: Level = slackColorToLevel(own(attachment, 'color')) ?? 'green';
  const title = attachmentTitle === null ? (first || ctx.channelName) : stripSlack(attachmentTitle);
  const body = attachmentText === null ? (plainText === title ? null : plainText.slice(0, 500)) : stripSlack(attachmentText).slice(0, 500);
  const fields = fieldsFrom(arr(attachment, 'fields', 6), 'title', 'value', stripSlack);
  const link = validHttpUrl(own(attachment, 'title_link'));
  return {
    title,
    subtitle: `Slack · ${levelWord(level)}`,
    body,
    level,
    url: link,
    card: {
      template: fields.length > 0 ? 'data' : 'text',
      source: 'Slack',
      ...(fields.length > 0 ? { fields } : {}),
      ...(body !== null ? { text: body } : {}),
    },
  };
}
