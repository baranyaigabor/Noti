export function randomHex(bytes: number): string {
  const buffer = new Uint8Array(bytes);
  crypto.getRandomValues(buffer);
  return Array.from(buffer, (byte) => byte.toString(16).padStart(2, '0')).join('');
}

/** 'wh_' + 32 random bytes as hex (SPEC 4.1). */
export function newHookToken(): string {
  return `wh_${randomHex(32)}`;
}

export function isHookToken(value: string): boolean {
  return /^wh_[a-f0-9]{64}$/.test(value);
}

/** Public device id: 16 random bytes as hex. It is never derived from the secret. */
export function newPublicId(): string {
  return randomHex(16);
}

/** Internal group id. It is never sent to a client. */
export function newGroupId(): string {
  return randomHex(16);
}

export function nowSeconds(): number {
  return Math.floor(Date.now() / 1000);
}
