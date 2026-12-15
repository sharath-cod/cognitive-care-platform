import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { ApiProvider } from '../api/ApiContext';
import { ApiClient } from '../api/client';

interface AuthValue {
  token: string | null;
  name: string | null;
  login(email: string, password: string): Promise<void>;
  register(email: string, password: string, name: string, phone?: string): Promise<void>;
  logout(): void;
}

const Ctx = createContext<AuthValue | null>(null);

const KEY = 'ccp_session';
interface Saved { token: string; name: string; expiresAt: number }

function load(): Saved | null {
  try {
    const raw = sessionStorage.getItem(KEY);
    if (!raw) return null;
    const s = JSON.parse(raw) as Saved;
    return s.expiresAt > Date.now() ? s : null;
  } catch {
    return null;
  }
}

/**
 * The token lives in sessionStorage (cleared when the tab closes), never in localStorage, and expires with the
 * server token. Any 401 from the API logs the caregiver out. `client` lets tests inject a fake API.
 */
export function AuthProvider({ baseUrl, client, children }: { baseUrl: string; client?: ApiClient; children: ReactNode }) {
  const [session, setSession] = useState<Saved | null>(() => load());
  const tokenRef = useRef<string | null>(session?.token ?? null);
  tokenRef.current = session?.token ?? null;

  const logout = useCallback(() => {
    sessionStorage.removeItem(KEY);
    setSession(null);
  }, []);

  const api = useMemo(() => client ?? new ApiClient(baseUrl, () => tokenRef.current, logout), [client, baseUrl, logout]);

  useEffect(() => {
    if (!session) return;
    const ms = session.expiresAt - Date.now();
    const t = setTimeout(logout, Math.max(0, ms));
    return () => clearTimeout(t);
  }, [session, logout]);

  const start = useCallback(async (tok: { access_token: string; expires_in: number }, fallbackName: string) => {
    tokenRef.current = tok.access_token;
    let name = fallbackName;
    try { name = (await api.me()).display_name; } catch { /* keep fallback */ }
    const s: Saved = { token: tok.access_token, name, expiresAt: Date.now() + tok.expires_in * 1000 };
    sessionStorage.setItem(KEY, JSON.stringify(s));
    setSession(s);
  }, [api]);

  const value = useMemo<AuthValue>(() => ({
    token: session?.token ?? null,
    name: session?.name ?? null,
    login: async (email, password) => { await start(await api.login(email, password), email); },
    register: async (email, password, name, phone) => { await start(await api.register(email, password, name, phone), name); },
    logout,
  }), [session, api, start, logout]);

  return <Ctx.Provider value={value}><ApiProvider client={api}>{children}</ApiProvider></Ctx.Provider>;
}

export function useAuth(): AuthValue {
  const v = useContext(Ctx);
  if (!v) throw new Error('useAuth must be used inside <AuthProvider>');
  return v;
}
