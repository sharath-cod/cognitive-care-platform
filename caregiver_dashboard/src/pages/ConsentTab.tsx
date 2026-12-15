import { useState } from 'react';
import { useApi } from '../api/ApiContext';
import { ConfirmButton, ErrorBox, Loading, Notice, msg } from '../components/Common';
import { PURPOSES, fmtDateTime } from '../format';
import { useAsync } from '../useAsync';
import { usePatient } from './PatientLayout';

export function ConsentTab() {
  const { patient } = usePatient();
  const api = useApi();
  const state = useAsync(() => api.getConsents(patient.id), [api, patient.id]);
  const [err, setErr] = useState<string | null>(null);
  const current = new Map((state.data?.current ?? []).map((c) => [c.purpose, c]));

  async function set(purpose: string, granted: boolean) {
    setErr(null);
    try { await api.recordConsent(patient.id, purpose, granted); state.reload(); } catch (e) { setErr(msg(e)); }
  }

  return (
    <div>
      <Notice>The patient decides what is shared. You can record a choice on their behalf only if they asked you to. If sharing with caregivers is withdrawn, access ends immediately and only the patient can restore it.</Notice>
      {err && <p role="alert" className="error">{err}</p>}
      {state.loading && !state.data && <Loading />}
      {state.error && <ErrorBox error={state.error} />}
      {state.data && (
        <ul className="plain" aria-label="Consent choices">
          {PURPOSES.map((p) => {
            const c = current.get(p.key);
            const on = c?.granted === true;
            return (
              <li key={p.key} className="consent-row">
                <div>
                  <strong>{p.title}</strong> <span className={on ? 'pill on' : 'pill'} data-testid={`status-${p.key}`}>{c ? (on ? 'Agreed' : 'Withdrawn') : 'Not recorded'}</span>
                  <div className="muted">{p.text}</div>
                  {c && <div className="muted">Last changed {fmtDateTime(c.recorded_at)} (policy {c.policy_version})</div>}
                </div>
                <div>
                  {on
                    ? (p.key === 'caregiver_sharing'
                      ? <ConfirmButton label="Withdraw" confirmLabel="Yes, stop sharing" onConfirm={() => set(p.key, false)} />
                      : <button className="btn" onClick={() => set(p.key, false)} aria-label={`Withdraw ${p.title}`}>Withdraw</button>)
                    : <button className="btn primary" onClick={() => set(p.key, true)} aria-label={`Record agreement: ${p.title}`}>Record agreement</button>}
                </div>
              </li>
            );
          })}
        </ul>
      )}
      {state.data && (
        <details>
          <summary>History of consent changes</summary>
          <div className="scroll"><table aria-label="Consent history"><thead><tr><th>When</th><th>Choice</th><th>Decision</th></tr></thead>
            <tbody>{state.data.history.map((h, i) => <tr key={i}><td>{fmtDateTime(h.recorded_at)}</td><td>{PURPOSES.find((p) => p.key === h.purpose)?.title ?? h.purpose}</td><td>{h.granted ? 'Agreed' : 'Withdrawn'}</td></tr>)}</tbody></table></div>
        </details>
      )}
    </div>
  );
}
