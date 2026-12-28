const encoder = new TextEncoder();

/**
 * apns-collapse-id for an event with an incident key: SHA-256 over the hook token and the key,
 * as 64 lowercase hex characters (within the 64-byte limit). The token is part of the input, so two
 * channels never share an id, and recovered replaces triggered for the same rule on one channel.
 */
export async function collapseIdFor(hookToken: string, incidentKey: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', encoder.encode(`${hookToken}\n${incidentKey}`));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, '0')).join('');
}
