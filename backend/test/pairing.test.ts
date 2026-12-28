import { describe, expect, it } from 'vitest';
import {
  formatPairCode,
  generatePairCode,
  normalizePairCode,
  PAIR_CODE_ALPHABET,
} from '../src/services/pairing';

describe('generatePairCode', () => {
  it('returns 8 symbols of Crockford base32 and never I, L, O or U', () => {
    for (let i = 0; i < 200; i++) {
      const code = generatePairCode();
      expect(code).toMatch(/^[0-9A-HJKMNP-TV-Z]{8}$/);
    }
  });

  it('uses exactly the 32-symbol alphabet', () => {
    expect(PAIR_CODE_ALPHABET).toHaveLength(32);
    expect(new Set(PAIR_CODE_ALPHABET).size).toBe(32);
    for (const forbidden of ['I', 'L', 'O', 'U']) expect(PAIR_CODE_ALPHABET).not.toContain(forbidden);
  });
});

describe('formatPairCode', () => {
  it('shows an 8 symbol code as XXXX-XXXX', () => {
    expect(formatPairCode('K7PX4M2Q')).toBe('K7PX-4M2Q');
  });
});

describe('normalizePairCode', () => {
  it('is case-insensitive and ignores spaces and dashes', () => {
    expect(normalizePairCode('k7px-4m2q')).toBe('K7PX4M2Q');
    expect(normalizePairCode(' K7PX 4M2Q ')).toBe('K7PX4M2Q');
    expect(normalizePairCode('k7px4m2q')).toBe('K7PX4M2Q');
  });

  it('maps O to 0 and I or L to 1', () => {
    expect(normalizePairCode('O0OO-IIL1')).toBe('00001111');
  });

  it('rejects wrong length and symbols outside the alphabet', () => {
    expect(normalizePairCode('K7PX-4M2')).toBeNull();
    expect(normalizePairCode('K7PX-4M2QQ')).toBeNull();
    expect(normalizePairCode('K7PX-4M2U')).toBeNull();
    expect(normalizePairCode('K7PX-4M2!')).toBeNull();
    expect(normalizePairCode('')).toBeNull();
  });

  it('round-trips every generated code', () => {
    for (let i = 0; i < 50; i++) {
      const code = generatePairCode();
      expect(normalizePairCode(formatPairCode(code))).toBe(code);
    }
  });
});
