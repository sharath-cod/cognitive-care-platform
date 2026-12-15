import { useApi } from '../api/ApiContext';
import type { AppNotification } from '../api/types';
import { ErrorBox, Loading, msg } from '../components/Common';
import { fmtDateTime } from '../format';
import { useAsync } from '../useAsync';
import { useState } from 'react';

/** Shared list. When [patientId] is given only that patient's alerts are shown. */
export function AlertsList({ patientId }: { patientId?: string }) {
  const api = useApi();
  const list = useAsync(() => api.notifications(false, 100), [api]);
  const [err, setErr] = useState<string | null>(null);
  const items = (list.data ?? []).filter((n: AppNotification) => !patientId || n.patient_id === patientId);

  async function read(n: AppNotification) {
    try { await api.markRead(n.id); list.reload(); } catch (e) { setErr(msg(e)); }
  }
  return (
    <div>
      <p className="muted">Emergency alerts are sent when the patient presses the help button on their phone. They do not call the emergency services. If someone is in danger, call 112.</p>
      {err && <p role="alert" className="error">{err}</p>}
      {list.loading && !list.data && <Loading what="Loading alerts" />}
      {list.error && <ErrorBox error={list.error} />}
      {list.data && items.length === 0 && <p>No alerts.</p>}
      <ul className="plain" aria-label="Alerts">
        {items.map((n) => (
          <li key={n.id} className={n.severity === 'emergency' ? 'alert-item emergency' : 'alert-item'}>
            <div><strong>{n.title}</strong>{n.read_at ? null : <span className="badge">new</span>}</div>
            <div>{n.body}</div>
            <div className="muted">{fmtDateTime(n.created_at)}</div>
            {!n.read_at && <button className="btn" onClick={() => read(n)}>Mark as read</button>}
          </li>
        ))}
      </ul>
    </div>
  );
}

export function AlertsPage() {
  return (<div><h1>Alerts</h1><AlertsList /></div>);
}
