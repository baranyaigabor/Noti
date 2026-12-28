import { formatMoney, humaniseWords } from '../format';
import { nested, numberOf, own, text, type Obj } from '../guards';
import type { Draft } from '../draft';
import type { Level } from '../levels';
import type { Card, Field } from '../card';

const CAPTURE_FIELDS_FAILED = ['amount', 'amount_due', 'amount_total'] as const;
const CAPTURE_FIELDS_PAID = ['amount_received', 'amount_paid', 'amount_total', 'amount'] as const;

function amountOf(object: Obj, type: string): { amount: number; currency: string | null } | null {
  const keys = type.includes('failed') ? CAPTURE_FIELDS_FAILED : CAPTURE_FIELDS_PAID;
  for (const key of keys) {
    const value = numberOf(own(object, key));
    if (value !== null) return { amount: value, currency: text(own(object, 'currency'), 3) };
  }
  return null;
}

function cardBrand(object: Obj): string | null {
  const details = nested(object, 'payment_method_details');
  const card = details === null ? null : nested(details, 'card');
  if (card === null) return null;
  const brand = text(own(card, 'brand'), 20);
  const last4 = text(own(card, 'last4'), 4);
  if (brand === null || last4 === null || !/^\d{4}$/.test(last4)) return null;
  return `${humaniseWords(brand).replace(/^\w/, (c) => c.toUpperCase())} ${last4}`;
}

function customerOf(object: Obj): string | null {
  const details = nested(object, 'customer_details');
  const billing = nested(object, 'billing_details');
  return (
    (details === null ? null : text(own(details, 'name'), 60)) ??
    (billing === null ? null : text(own(billing, 'name'), 60)) ??
    text(own(object, 'customer_name'), 60)
  );
}

/** Stripe events: `type` plus `data.object`. Amounts are minor units and formatted per currency. */
export function recogniseStripe(obj: Obj): Draft | null {
  const type = text(own(obj, 'type'), 80);
  const data = nested(obj, 'data');
  const object = data === null ? null : nested(data, 'object');
  if (type === null || object === null) return null;

  const money = amountOf(object, type);
  const formatted = money === null ? null : formatMoney(money.amount, money.currency);
  const description = text(own(object, 'description'), 120);
  const customer = customerOf(object);
  const brand = cardBrand(object);
  const failure = nested(object, 'last_payment_error');
  const failureMessage = failure === null ? null : text(own(failure, 'message'), 200);

  let title: string;
  let subtitle: string;
  let level: Level;
  let badge: string;
  let body: string | null = description;
  let label: string | null = null;
  switch (type) {
    case 'payment_intent.succeeded':
    case 'charge.succeeded':
    case 'checkout.session.completed':
      title = formatted !== null ? `${formatted} payment received` : 'Payment received';
      subtitle = 'Stripe · Paid';
      level = 'green';
      badge = 'PAID';
      label = 'PAYMENT';
      break;
    case 'payment_intent.payment_failed':
    case 'charge.failed':
      title = formatted !== null ? `Payment of ${formatted} failed` : 'Payment failed';
      subtitle = 'Stripe · Failed';
      level = 'red';
      badge = 'FAILED';
      label = 'PAYMENT';
      body = failureMessage ?? description;
      break;
    case 'invoice.paid':
      title = formatted !== null ? `${formatted} invoice paid` : 'Invoice paid';
      subtitle = 'Stripe · Paid';
      level = 'green';
      badge = 'PAID';
      label = 'INVOICE';
      break;
    case 'invoice.payment_failed':
      title = formatted !== null ? `Invoice of ${formatted} failed` : 'Invoice payment failed';
      subtitle = 'Stripe · Failed';
      level = 'red';
      badge = 'FAILED';
      label = 'INVOICE';
      break;
    case 'charge.refunded':
    case 'refund.created':
      title = formatted !== null ? `${formatted} refunded` : 'Refund issued';
      subtitle = 'Stripe · Refunded';
      level = 'yellow';
      badge = 'REFUND';
      label = 'REFUND';
      break;
    case 'customer.subscription.created':
      title = 'New subscription';
      subtitle = 'Stripe · Subscription';
      level = 'green';
      badge = 'NEW';
      break;
    case 'customer.subscription.deleted':
      title = 'Subscription cancelled';
      subtitle = 'Stripe · Cancelled';
      level = 'yellow';
      badge = 'CANCELLED';
      break;
    default: {
      // Unknown types: the event name read as words; the level from the words in the name.
      const words = humaniseWords(type.replace(/\./g, ' ')).toLowerCase();
      title = words.charAt(0).toUpperCase() + words.slice(1);
      subtitle = 'Stripe';
      level = /failed|declined|past_due|uncollectible/.test(type) ? 'red' : /cancel|refund|expire|warning/.test(type) ? 'yellow' : 'green';
      badge = level === 'red' ? 'FAILED' : level === 'yellow' ? 'WARNING' : 'INFO';
    }
  }

  const fields: Field[] = [];
  if (customer !== null) fields.push({ k: 'CUSTOMER', v: customer });
  if (brand !== null) fields.push({ k: 'METHOD', v: brand });
  const card: Card =
    formatted !== null && label !== null
      ? { template: 'amount', source: 'Stripe', badge, value: formatted, label, open: 'Open payment', ...(fields.length > 0 ? { fields } : {}) }
      : { template: fields.length > 0 ? 'data' : 'text', source: 'Stripe', badge, ...(fields.length > 0 ? { fields } : {}), ...(body !== null ? { text: body } : {}) };

  return {
    title,
    subtitle,
    body,
    level,
    card,
  };
}
