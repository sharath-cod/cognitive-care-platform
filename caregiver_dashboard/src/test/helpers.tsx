import { render } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { vi } from 'vitest';
import App from '../App';
import type { ApiClient } from '../api/client';
import { AuthProvider } from '../auth/AuthContext';

type Impl = Record<string, unknown>;

/** A fake API. Anything not provided throws, so a test never silently calls something unexpected. */
export function fakeApi(overrides: Impl = {}): ApiClient {
  const defaults: Impl = { notifications: vi.fn(async () => []) };
  const all = { ...defaults, ...overrides };
  return new Proxy({}, {
    get: (_t, prop: string) => {
      if (prop === 'then') return undefined;
      return prop in all ? all[prop] : vi.fn(async () => { throw new Error(`Unexpected API call: ${prop}`); });
    },
  }) as unknown as ApiClient;
}

export function signIn(name = 'Care Giver') {
  sessionStorage.setItem('ccp_session', JSON.stringify({ token: 'tok', name, expiresAt: Date.now() + 3600_000 }));
}

export function renderAt(path: string, api: ApiClient, opts: { signedIn?: boolean } = {}) {
  if (opts.signedIn !== false) signIn();
  return render(
    <MemoryRouter initialEntries={[path]}>
      <AuthProvider baseUrl="" client={api}>
        <App />
      </AuthProvider>
    </MemoryRouter>,
  );
}

export const PATIENT = { id: 'p1', preferred_name: 'Asha', birth_year: 1948, primary_language: 'en' };
