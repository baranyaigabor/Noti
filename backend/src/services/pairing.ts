/** Crockford base32 without I, L, O, U: 32 symbols, so one random byte masked to 5 bits is uniform. */
export const PAIR_CODE_ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
export const PAIR_CODE_LENGTH = 8;
export const PAIR_CODE_TTL_SECONDS = 5 * 60;

/** A new 8-symbol code from the CSPRNG, without dashes. */
export function generatePairCode(): string {
  const bytes = new Uint8Array(PAIR_CODE_LENGTH);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, (byte) => PAIR_CODE_ALPHABET[byte & 31]).join('');
}

/** What the user sees: XXXX-XXXX. */
export function formatPairCode(code: string): string {
  return `${code.slice(0, 4)}-${code.slice(4)}`;
}

/**
 * What the user typed, mapped to the stored form. Case-insensitive, spaces and dashes ignored,
 * O reads as 0, I and L read as 1. Anything else that is not 8 alphabet symbols gives null.
 */
export function normalizePairCode(input: string): string | null {
  const cleaned = input.toUpperCase().replace(/[\s-]/g, '').replace(/O/g, '0').replace(/[IL]/g, '1');
  if (cleaned.length !== PAIR_CODE_LENGTH) return null;
  for (const ch of cleaned) if (!PAIR_CODE_ALPHABET.includes(ch)) return null;
  return cleaned;
}
