import { afterEach, describe, expect, it, vi } from 'vitest';
import { sendApnsPush, SILENT_PUSH_PAYLOAD } from '../src/services/apns';

const base = {
  jwt: 'a.b.c',
  token: 'ab'.repeat(32),
  environment: 'sandbox' as const,
  bundleId: 'com.baranyaigabor.noti.mac',
  payload: '{"aps":{}}',
};

function captureFetch() {
  return vi.spyOn(globalThis, 'fetch').mockImplementation(async () => new Response('{}', { status: 200 }));
}

afterEach(() => {
  vi.restoreAllMocks();
});

describe('sendApnsPush headers', () => {
  it('alerts keep the Phase 1 headers: type alert, priority 10, no collapse id', async () => {
    const spy = captureFetch();
    await sendApnsPush(base);
    const headers = new Headers((spy.mock.calls[0]![1] as RequestInit).headers);
    expect(headers.get('apns-push-type')).toBe('alert');
    expect(headers.get('apns-priority')).toBe('10');
    expect(headers.get('apns-collapse-id')).toBeNull();
    expect(headers.get('apns-topic')).toBe(base.bundleId);
  });

  it('a background push uses type background and priority 5', async () => {
    const spy = captureFetch();
    await sendApnsPush({ ...base, pushType: 'background', priority: 5, payload: SILENT_PUSH_PAYLOAD });
    const init = spy.mock.calls[0]![1] as RequestInit;
    const headers = new Headers(init.headers);
    expect(headers.get('apns-push-type')).toBe('background');
    expect(headers.get('apns-priority')).toBe('5');
    expect(String(init.body)).toBe('{"aps":{"content-available":1},"noti_sync":1}');
  });

  it('sends apns-collapse-id when one is given', async () => {
    const spy = captureFetch();
    await sendApnsPush({ ...base, collapseId: '3f9a2c1e-0000-4000-8000-000000000001' });
    const headers = new Headers((spy.mock.calls[0]![1] as RequestInit).headers);
    expect(headers.get('apns-collapse-id')).toBe('3f9a2c1e-0000-4000-8000-000000000001');
  });

  it('the silent payload is exactly the contract JSON', () => {
    expect(SILENT_PUSH_PAYLOAD).toBe('{"aps":{"content-available":1},"noti_sync":1}');
  });
});
