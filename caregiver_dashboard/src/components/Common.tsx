import { useState, type ReactNode } from 'react';
import { ApiError } from '../api/client';

export function Loading({ what = 'Loading' }: { what?: string }) {
  return <p role="status" className="muted">{what}...</p>;
}

export function ErrorBox({ error }: { error: Error }) {
  const e = error as ApiError;
  if (e.status === 403) return <AccessDenied />;
  return (
    <div role="alert" className="error">
      <strong>Something went wrong.</strong> {error.message}
      {e.code ? <span className="muted"> ({e.code})</span> : null}
    </div>
  );
}

export function AccessDenied() {
  return (
    <div role="alert" className="error">
      <h2>You do not have access to this patient</h2>
      <p>You can only see patients you are linked to, and only while the patient shares their activity with caregivers. Ask the patient&apos;s main caregiver for a pairing code.</p>
    </div>
  );
}

/** Two-step button for destructive actions: first click asks, second confirms. */
export function ConfirmButton({ label, confirmLabel = 'Yes, confirm', onConfirm, danger = true, disabled }: {
  label: string; confirmLabel?: string; onConfirm: () => void | Promise<void>; danger?: boolean; disabled?: boolean;
}) {
  const [asking, setAsking] = useState(false);
  if (!asking) return <button type="button" className={danger ? 'btn danger' : 'btn'} disabled={disabled} onClick={() => setAsking(true)}>{label}</button>;
  return (
    <span className="confirm" role="group" aria-label={`Confirm: ${label}`}>
      <button type="button" className="btn danger" onClick={async () => { setAsking(false); await onConfirm(); }}>{confirmLabel}</button>
      <button type="button" className="btn" onClick={() => setAsking(false)}>Cancel</button>
    </span>
  );
}

export function Field({ label, children, hint }: { label: string; children: ReactNode; hint?: string }) {
  return (
    <label className="field">
      <span>{label}</span>
      {children}
      {hint ? <small className="muted">{hint}</small> : null}
    </label>
  );
}

export function Card({ title, children, actions }: { title: string; children: ReactNode; actions?: ReactNode }) {
  return (
    <section className="card" aria-label={title}>
      <header className="card-head"><h3>{title}</h3>{actions}</header>
      {children}
    </section>
  );
}

export const Notice = ({ children }: { children: ReactNode }) => <p className="notice" role="note">{children}</p>;
export const msg = (e: unknown) => (e instanceof Error ? e.message : String(e));
