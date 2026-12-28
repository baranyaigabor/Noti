import { isObj, own, text, validHttpsUrl } from './guards';
import { fieldLabel } from './format';

export const TEMPLATES = ['metric', 'status', 'progress', 'amount', 'message', 'error', 'image', 'media', 'data', 'text'] as const;
export type Template = (typeof TEMPLATES)[number];

const STEP_STATES = ['failed', 'running', 'done'] as const;
export type StepState = (typeof STEP_STATES)[number];

const MAX_FIELDS = 6;
const MAX_CODE_LINES = 5;
const MAX_STEPS = 50;

export interface Bar {
  value: number;
  min: number;
  max: number;
  limit?: number;
  unit?: string;
}

export interface Steps {
  total: number;
  current: number;
  state: StepState;
  label?: string;
}

export interface CodeLine {
  n?: number;
  t: string;
}

export interface CodeBlock {
  lines: CodeLine[];
  mark?: number;
  note?: string;
}

export interface Field {
  k: string;
  v: string;
  /** Unix seconds. The device shows this moment in its own time zone instead of `v`. */
  at?: number;
}

/** `{ at }` for an ISO time, to spread into a field. Empty when the time is not valid. */
export function unixField(iso: string | null): { at?: number } {
  const millis = iso === null ? Number.NaN : Date.parse(iso);
  return Number.isFinite(millis) && millis > 0 ? { at: Math.floor(millis / 1000) } : {};
}

/** The card object of a push (`noti.card`). Every key is optional except `template`. */
export interface Card {
  template: Template;
  source?: string;
  badge?: string;
  title?: string;
  value?: string;
  label?: string;
  detail?: string;
  text?: string;
  from?: string;
  bar?: Bar;
  steps?: Steps;
  code?: CodeBlock;
  image?: string;
  fields?: Field[];
  open?: string;
}

/** Which key carries the focal content of each template. */
export function hasFocal(card: Card): boolean {
  switch (card.template) {
    case 'metric':
    case 'status':
    case 'amount':
      return card.value !== undefined || card.bar !== undefined;
    case 'progress':
      return card.steps !== undefined;
    case 'message':
    case 'text':
      return card.text !== undefined;
    case 'error':
      return card.text !== undefined || card.value !== undefined || card.code !== undefined;
    case 'image':
    case 'media':
      return card.image !== undefined;
    case 'data':
      return card.fields !== undefined && card.fields.length > 0;
  }
}

/**
 * A card that lost its focal content becomes `data` (when it has fields) or `text`.
 * Returns a new object; the input is not changed.
 */
export function normalizeTemplate(card: Card): Card {
  if (hasFocal(card)) return card;
  const template: Template = card.fields !== undefined && card.fields.length > 0 ? 'data' : 'text';
  return { ...card, template };
}

function pickTemplate(raw: unknown): Template {
  return typeof raw === 'string' && (TEMPLATES as readonly string[]).includes(raw) ? (raw as Template) : 'data';
}

function finite(raw: unknown): number | null {
  return typeof raw === 'number' && Number.isFinite(raw) ? raw : null;
}

function bar(raw: unknown): Bar | undefined {
  if (!isObj(raw)) return undefined;
  const value = finite(own(raw, 'value'));
  if (value === null) return undefined;
  const min = finite(own(raw, 'min')) ?? 0;
  const max = finite(own(raw, 'max')) ?? 100;
  if (!(max > min)) return undefined;
  const limit = finite(own(raw, 'limit'));
  const unit = text(own(raw, 'unit'), 8);
  const clamped = Math.min(max, Math.max(min, value));
  return {
    value: clamped,
    min,
    max,
    ...(limit !== null && limit >= min && limit <= max ? { limit } : {}),
    ...(unit !== null ? { unit } : {}),
  };
}

function steps(raw: unknown): Steps | undefined {
  if (!isObj(raw)) return undefined;
  const total = finite(own(raw, 'total'));
  const current = finite(own(raw, 'current'));
  const state = own(raw, 'state');
  if (total === null || current === null || !Number.isInteger(total) || !Number.isInteger(current)) return undefined;
  if (total < 1 || total > MAX_STEPS || current < 1 || current > total) return undefined;
  if (typeof state !== 'string' || !(STEP_STATES as readonly string[]).includes(state)) return undefined;
  const label = text(own(raw, 'label'), 60);
  return { total, current, state: state as StepState, ...(label !== null ? { label } : {}) };
}

function codeLine(raw: unknown): CodeLine | null {
  if (!isObj(raw)) return null;
  const t = typeof own(raw, 't') === 'string' ? (own(raw, 't') as string).slice(0, 160) : null;
  if (t === null || t.trim() === '') return null;
  const n = finite(own(raw, 'n'));
  return { t, ...(n !== null && Number.isInteger(n) && n >= 1 && n <= 99999 ? { n } : {}) };
}

function code(raw: unknown): CodeBlock | undefined {
  if (!isObj(raw) || !Array.isArray(own(raw, 'lines'))) return undefined;
  const lines = (own(raw, 'lines') as unknown[]).slice(0, MAX_CODE_LINES).map(codeLine).filter((line): line is CodeLine => line !== null);
  if (lines.length === 0) return undefined;
  const mark = finite(own(raw, 'mark'));
  const note = text(own(raw, 'note'), 80);
  const markIsLine = mark !== null && lines.some((line) => line.n === mark);
  return {
    lines,
    ...(markIsLine ? { mark } : {}),
    ...(note !== null ? { note } : {}),
  };
}

function fields(raw: unknown): Field[] | undefined {
  if (!Array.isArray(raw)) return undefined;
  const out: Field[] = [];
  for (const item of raw.slice(0, MAX_FIELDS * 2)) {
    if (out.length >= MAX_FIELDS) break;
    if (!isObj(item)) continue;
    const k = text(own(item, 'k'), 40);
    const v = text(own(item, 'v'), 80);
    if (k === null || v === null) continue;
    const at = finite(own(item, 'at'));
    out.push({ k: fieldLabel(k), v, ...(at !== null && at > 0 && at < 1e11 ? { at: Math.floor(at) } : {}) });
  }
  return out.length > 0 ? out : undefined;
}

/**
 * Validates a card from any JSON. Unknown keys are ignored, bad keys are dropped, every string is
 * clamped. Returns null when the input is not an object.
 */
export function sanitizeCard(raw: unknown): Card | null {
  if (!isObj(raw)) return null;
  const badge = text(own(raw, 'badge'), 14);
  const picked: Partial<Record<keyof Card, unknown>> = {
    source: text(own(raw, 'source'), 40),
    badge: badge === null ? null : badge.toUpperCase(),
    title: text(own(raw, 'title'), 120),
    value: text(own(raw, 'value'), 40),
    label: text(own(raw, 'label'), 40),
    detail: text(own(raw, 'detail'), 120),
    text: text(own(raw, 'text'), 500),
    from: text(own(raw, 'from'), 60),
    open: text(own(raw, 'open'), 24),
    image: validHttpsUrl(own(raw, 'image')),
  };
  const card: Card = { template: pickTemplate(own(raw, 'template')) };
  for (const key of ['source', 'badge', 'title', 'value', 'label', 'detail', 'text', 'from', 'open', 'image'] as const) {
    const value = picked[key];
    if (typeof value === 'string' && value !== '') card[key] = value;
  }
  const barValue = bar(own(raw, 'bar'));
  if (barValue !== undefined) card.bar = barValue;
  const stepsValue = steps(own(raw, 'steps'));
  if (stepsValue !== undefined) card.steps = stepsValue;
  const codeValue = code(own(raw, 'code'));
  if (codeValue !== undefined) card.code = codeValue;
  const fieldList = fields(own(raw, 'fields'));
  if (fieldList !== undefined) card.fields = fieldList;
  return normalizeTemplate(card);
}
