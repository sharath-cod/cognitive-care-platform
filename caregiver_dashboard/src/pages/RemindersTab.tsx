import { useState, type FormEvent } from 'react';
import { useApi } from '../api/ApiContext';
import type { Reminder } from '../api/types';
import { Card, ConfirmButton, ErrorBox, Field, Loading, msg } from '../components/Common';
import { KIND_OPTIONS, REPEAT_OPTIONS, fmtDateTime, isoToLocalInput, localInputToIso } from '../format';
import { useAsync } from '../useAsync';
import { usePatient } from './PatientLayout';

const kindLabel = (k: string) => KIND_OPTIONS.find(([v]) => v === k)?.[1] ?? k;
const repeatLabel = (r: string | null) => REPEAT_OPTIONS.find(([v]) => v === (r ?? ''))?.[1] ?? 'Repeats';

export function RemindersTab() {
  const { patient } = usePatient();
  const api = useApi();
  const list = useAsync(() => api.listReminders(patient.id), [api, patient.id]);
  const [editing, setEditing] = useState<Reminder | 'new' | null>(null);
  const [err, setErr] = useState<string | null>(null);

  return (
    <div>
      <p className="muted">Reminders appear on the patient&apos;s phone the next time it is online and keeps working offline after that. Changes made on the phone are shown here too.</p>
      {err && <p role="alert" className="error">{err}</p>}
      <button className="btn primary" onClick={() => setEditing('new')}>Add a reminder</button>
      {editing && <ReminderForm key={editing === 'new' ? 'new' : editing.id} existing={editing === 'new' ? null : editing} patientId={patient.id} onDone={() => { setEditing(null); list.reload(); }} onCancel={() => setEditing(null)} />}
      {list.loading && !list.data && <Loading />}
      {list.error && <ErrorBox error={list.error} />}
      {list.data && list.data.length === 0 && <p>No reminders yet.</p>}
      {list.data && list.data.length > 0 && (
        <div className="scroll"><table aria-label="Reminders">
          <thead><tr><th>What</th><th>Type</th><th>When</th><th>Repeat</th><th>On</th><th /></tr></thead>
          <tbody>
            {list.data.map((r) => (
              <tr key={r.id}>
                <td>{r.title}{r.notes ? <div className="muted">{r.notes}</div> : null}</td><td>{kindLabel(r.kind)}</td><td>{fmtDateTime(r.scheduled_at)}</td><td>{repeatLabel(r.recurrence_rule)}</td><td>{r.is_active ? 'Yes' : 'No'}</td>
                <td className="actions">
                  <button className="btn" onClick={() => setEditing(r)}>Edit</button>
                  <ConfirmButton label="Delete" confirmLabel="Yes, delete" onConfirm={async () => { try { await api.deleteReminder(patient.id, r.id); list.reload(); } catch (e) { setErr(msg(e)); } }} />
                </td>
              </tr>
            ))}
          </tbody>
        </table></div>
      )}
    </div>
  );
}

function ReminderForm({ existing, patientId, onDone, onCancel }: { existing: Reminder | null; patientId: string; onDone: () => void; onCancel: () => void }) {
  const api = useApi();
  const [title, setTitle] = useState(existing?.title ?? '');
  const [kind, setKind] = useState(existing?.kind ?? 'medicine');
  const [when, setWhen] = useState(existing ? isoToLocalInput(existing.scheduled_at) : '');
  const [repeat, setRepeat] = useState(existing?.recurrence_rule ?? '');
  const [notes, setNotes] = useState(existing?.notes ?? '');
  const [active, setActive] = useState(existing?.is_active ?? true);
  const [error, setError] = useState<string | null>(null);

  async function submit(e: FormEvent) {
    e.preventDefault();
    setError(null);
    if (!title.trim()) return setError('Write what the reminder is for.');
    if (!when) return setError('Choose a date and time.');
    const body = { kind, title: title.trim(), notes: notes.trim() || null, scheduled_at: localInputToIso(when), recurrence_rule: repeat || null, is_active: active };
    try {
      if (existing) await api.updateReminder(patientId, existing.id, body); else await api.createReminder(patientId, body);
      onDone();
    } catch (err) { setError(msg(err)); }
  }

  return (
    <Card title={existing ? 'Change reminder' : 'New reminder'}>
      <form onSubmit={submit} noValidate>
        <Field label="What is it for?"><input value={title} onChange={(e) => setTitle(e.target.value)} /></Field>
        <Field label="Type"><select value={kind} onChange={(e) => setKind(e.target.value)}>{KIND_OPTIONS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></Field>
        <Field label="Date and time" hint="In your time zone"><input type="datetime-local" value={when} onChange={(e) => setWhen(e.target.value)} /></Field>
        <Field label="Repeat"><select value={repeat} onChange={(e) => setRepeat(e.target.value)}>{REPEAT_OPTIONS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></Field>
        <Field label="Note (optional)"><input value={notes} onChange={(e) => setNotes(e.target.value)} /></Field>
        <label className="check"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> Reminder is on</label>
        {error && <p role="alert" className="error">{error}</p>}
        <button className="btn primary" type="submit">Save</button> <button type="button" className="btn" onClick={onCancel}>Cancel</button>
      </form>
    </Card>
  );
}
