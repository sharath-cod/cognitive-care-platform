import { useState, type FormEvent } from 'react';
import { useApi } from '../api/ApiContext';
import type { FamilyMember, Memory } from '../api/types';
import { Card, ConfirmButton, ErrorBox, Field, Loading, Notice, msg } from '../components/Common';
import { fmtDate } from '../format';
import { useAsync } from '../useAsync';
import { usePatient } from './PatientLayout';

export function MemoriesTab() {
  const { patient } = usePatient();
  const api = useApi();
  const family = useAsync(() => api.listFamily(patient.id), [api, patient.id]);
  const memories = useAsync(() => api.listMemories(patient.id), [api, patient.id]);
  const [fam, setFam] = useState<FamilyMember | 'new' | null>(null);
  const [mem, setMem] = useState<Memory | 'new' | null>(null);
  const [err, setErr] = useState<string | null>(null);

  return (
    <div>
      <Notice>Photos are kept on the patient&apos;s phone and are not uploaded, so they are not shown here yet. Names, relationships and descriptions are shared.</Notice>
      {err && <p role="alert" className="error">{err}</p>}
      <Card title="Family members" actions={<button className="btn primary" onClick={() => setFam('new')}>Add a person</button>}>
        {fam && <FamilyForm key={fam === 'new' ? 'new' : fam.id} existing={fam === 'new' ? null : fam} patientId={patient.id} onDone={() => { setFam(null); family.reload(); }} onCancel={() => setFam(null)} />}
        {family.loading && !family.data && <Loading />}
        {family.error && <ErrorBox error={family.error} />}
        {family.data && family.data.length === 0 && <p>No family members yet.</p>}
        {family.data && family.data.length > 0 && (
          <ul className="plain" aria-label="Family members">
            {family.data.map((f) => (
              <li key={f.id}>
                <strong>{f.name}</strong> <span className="muted">({f.relationship_label})</span>{f.description ? <div>{f.description}</div> : null}
                <span className="actions"><button className="btn" onClick={() => setFam(f)}>Edit</button>
                  <ConfirmButton label="Remove" confirmLabel="Yes, remove" onConfirm={async () => { try { await api.deleteFamily(patient.id, f.id); family.reload(); } catch (e) { setErr(msg(e)); } }} /></span>
              </li>
            ))}
          </ul>
        )}
      </Card>
      <Card title="Memories" actions={<button className="btn primary" onClick={() => setMem('new')}>Add a memory</button>}>
        {mem && <MemoryForm key={mem === 'new' ? 'new' : mem.id} existing={mem === 'new' ? null : mem} patientId={patient.id} onDone={() => { setMem(null); memories.reload(); }} onCancel={() => setMem(null)} />}
        {memories.loading && !memories.data && <Loading />}
        {memories.error && <ErrorBox error={memories.error} />}
        {memories.data && memories.data.length === 0 && <p>No memories yet.</p>}
        {memories.data && memories.data.length > 0 && (
          <ul className="plain" aria-label="Memories">
            {memories.data.map((m) => (
              <li key={m.id}>
                <strong>{m.title}</strong>{m.occurred_on ? <span className="muted"> ({fmtDate(m.occurred_on)})</span> : null}{m.description ? <div>{m.description}</div> : null}
                <span className="actions"><button className="btn" onClick={() => setMem(m)}>Edit</button>
                  <ConfirmButton label="Remove" confirmLabel="Yes, remove" onConfirm={async () => { try { await api.deleteMemory(patient.id, m.id); memories.reload(); } catch (e) { setErr(msg(e)); } }} /></span>
              </li>
            ))}
          </ul>
        )}
      </Card>
    </div>
  );
}

function FamilyForm({ existing, patientId, onDone, onCancel }: { existing: FamilyMember | null; patientId: string; onDone: () => void; onCancel: () => void }) {
  const api = useApi();
  const [name, setName] = useState(existing?.name ?? '');
  const [rel, setRel] = useState(existing?.relationship_label ?? '');
  const [desc, setDesc] = useState(existing?.description ?? '');
  const [error, setError] = useState<string | null>(null);
  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!name.trim() || !rel.trim()) return setError('Enter a name and who they are to the patient.');
    const body = { name: name.trim(), relationship_label: rel.trim(), description: desc.trim() || null };
    try { if (existing) await api.updateFamily(patientId, existing.id, body); else await api.createFamily(patientId, body); onDone(); } catch (err) { setError(msg(err)); }
  }
  return (
    <form onSubmit={submit} className="subform" noValidate aria-label="Family member form">
      <Field label="Name"><input value={name} onChange={(e) => setName(e.target.value)} /></Field>
      <Field label="Who are they to the patient? (for example Son)"><input value={rel} onChange={(e) => setRel(e.target.value)} /></Field>
      <Field label="A few words (optional)"><input value={desc} onChange={(e) => setDesc(e.target.value)} /></Field>
      {error && <p role="alert" className="error">{error}</p>}
      <button className="btn primary" type="submit">Save</button> <button type="button" className="btn" onClick={onCancel}>Cancel</button>
    </form>
  );
}

function MemoryForm({ existing, patientId, onDone, onCancel }: { existing: Memory | null; patientId: string; onDone: () => void; onCancel: () => void }) {
  const api = useApi();
  const [title, setTitle] = useState(existing?.title ?? '');
  const [desc, setDesc] = useState(existing?.description ?? '');
  const [date, setDate] = useState(existing?.occurred_on ?? '');
  const [error, setError] = useState<string | null>(null);
  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!title.trim()) return setError('Enter a title.');
    // media_uri is left unchanged: photos belong to the phone.
    const body = { title: title.trim(), description: desc.trim() || null, occurred_on: date || null, media_uri: existing?.media_uri ?? null };
    try { if (existing) await api.updateMemory(patientId, existing.id, body); else await api.createMemory(patientId, body); onDone(); } catch (err) { setError(msg(err)); }
  }
  return (
    <form onSubmit={submit} className="subform" noValidate aria-label="Memory form">
      <Field label="Title"><input value={title} onChange={(e) => setTitle(e.target.value)} /></Field>
      <Field label="Date (optional)"><input type="date" value={date} onChange={(e) => setDate(e.target.value)} /></Field>
      <Field label="A few words (optional)"><input value={desc} onChange={(e) => setDesc(e.target.value)} /></Field>
      {error && <p role="alert" className="error">{error}</p>}
      <button className="btn primary" type="submit">Save</button> <button type="button" className="btn" onClick={onCancel}>Cancel</button>
    </form>
  );
}
