import { afterEach, describe, expect, it, vi } from 'vitest';
import { ApiClient, ApiError } from './client';

function mockFetch(status: number, body: unknown) {
  const f = vi.fn(async () => new Response(status === 204 ? null : JSON.stringify(body), { status }));
  vi.stubGlobal('fetch', f);
  return f;
}
afterEach(() => vi.unstubAllGlobals());

describe('ApiClient', () => {
  it('sends the bearer token and JSON body', async () => {
    const f = mockFetch(200, []);
    await new ApiClient('http://x', () => 'abc').listPatients();
    const [url, init] = f.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe('http://x/patients');
    expect((init.headers as Record<string, string>).Authorization).toBe('Bearer abc');
  });

  it('does not send the token to login', async () => {
    const f = mockFetch(200, { access_token: 't', expires_in: 60 });
    await new ApiClient('http://x', () => 'abc').login('a@b.co', 'pw');
    const [, init] = f.mock.calls[0] as unknown as [string, RequestInit];
    expect((init.headers as Record<string, string>).Authorization).toBeUndefined();
    expect(JSON.parse(init.body as string)).toEqual({ email: 'a@b.co', password: 'pw' });
  });

  it('builds query strings and skips empty values', async () => {
    const f = mockFetch(200, []);
    await new ApiClient('http://x', () => 't').listSessions('p1', undefined, 50);
    expect((f.mock.calls[0] as unknown as [string])[0]).toBe('http://x/patients/p1/game-sessions?limit=50');
    await new ApiClient('http://x', () => 't').listSessions('p1', 'orientation', 5);
    expect((f.mock.calls[1] as unknown as [string])[0]).toBe('http://x/patients/p1/game-sessions?game_code=orientation&limit=5');
  });

  it('maps the standard error body to ApiError', async () => {
    mockFetch(403, { error: { code: 'forbidden', message: 'No access', request_id: 'r' } });
    const err = await new ApiClient('http://x', () => 't').getPatient('p').catch((e) => e);
    expect(err).toBeInstanceOf(ApiError);
    expect(err).toMatchObject({ status: 403, code: 'forbidden', message: 'No access' });
  });

  it('turns a network failure into a friendly error', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => { throw new TypeError('Failed to fetch'); }));
    const err = await new ApiClient('http://x', () => 't').listPatients().catch((e) => e);
    expect(err).toMatchObject({ status: 0, code: 'network' });
    expect(err.message).toMatch(/cannot reach the server/i);
  });

  it('calls onUnauthorized for 401 on normal calls but not for a failed login', async () => {
    const on = vi.fn();
    mockFetch(401, { error: { code: 'invalid_token', message: 'x' } });
    await new ApiClient('http://x', () => 't', on).listPatients().catch(() => undefined);
    expect(on).toHaveBeenCalledTimes(1);
    mockFetch(401, { error: { code: 'invalid_credentials', message: 'Invalid email or password' } });
    await new ApiClient('http://x', () => null, on).login('a@b.co', 'bad').catch(() => undefined);
    expect(on).toHaveBeenCalledTimes(1);
  });

  it('handles 204 and non-JSON error bodies', async () => {
    mockFetch(204, null);
    await expect(new ApiClient('http://x', () => 't').deleteReminder('p', 'r')).resolves.toBeUndefined();
    vi.stubGlobal('fetch', vi.fn(async () => new Response('<html>bad gateway</html>', { status: 502 })));
    const err = await new ApiClient('http://x', () => 't').listPatients().catch((e) => e);
    expect(err).toMatchObject({ status: 502, code: 'http_502' });
  });
});
