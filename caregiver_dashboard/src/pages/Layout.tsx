import { useEffect } from 'react';
import { Link, Outlet, useNavigate } from 'react-router-dom';
import { useApi } from '../api/ApiContext';
import { useAuth } from '../auth/AuthContext';
import { useAsync } from '../useAsync';

const POLL_MS = 30000;

/** Top bar for signed-in pages: shows unread alerts (emergencies are highlighted) and checks every 30 seconds. */
export function Layout() {
  const auth = useAuth();
  const api = useApi();
  const nav = useNavigate();
  const unread = useAsync(() => api.notifications(true, 50), [api]);
  useEffect(() => {
    const t = setInterval(unread.reload, POLL_MS);
    return () => clearInterval(t);
  }, [unread.reload]);
  const items = unread.data ?? [];
  const emergencies = items.filter((n) => n.severity === 'emergency');

  return (
    <>
      <header className="topbar">
        <Link to="/patients" className="brand">Cognitive Care</Link>
        <nav aria-label="Main">
          <Link to="/patients">Patients</Link>
          <Link to="/alerts">Alerts{items.length > 0 ? <span className="badge" aria-label={`${items.length} unread alerts`}>{items.length}</span> : null}</Link>
        </nav>
        <span className="muted who">{auth.name}</span>
        <button className="btn" onClick={() => { auth.logout(); nav('/login'); }}>Sign out</button>
      </header>
      {emergencies.length > 0 && (
        <div role="alert" className="emergency-banner">
          <strong>Emergency alert{emergencies.length > 1 ? 's' : ''}:</strong>{' '}
          {emergencies.slice(0, 3).map((n) => n.title).join('; ')} <Link to="/alerts">View</Link>. If someone is in danger, call the emergency services (112 in India).
        </div>
      )}
      <main className="page"><Outlet /></main>
    </>
  );
}
