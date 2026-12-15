import { useState, type FormEvent } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { useApi } from '../api/ApiContext';
import { Card, ErrorBox, Field, Loading, msg } from '../components/Common';
import { useAsync } from '../useAsync';

export function PatientsPage() {
  const api = useApi();
  const nav = useNavigate();
  const patients = useAsync(() => api.listPatients(), [api]);
  const [form, setForm] = useState({ name: '', year: '', pin: '', consent: false });
  const [code, setCode] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [info, setInfo] = useState<string | null>(null);

  async function create(e: FormEvent) {
    e.preventDefault();
    setError(null);
    if (!form.name.trim()) return setError('Enter the patient\'s name.');
    if (!/^\d{4,6}$/.test(form.pin)) return setError('The PIN must be 4 to 6 digits.');
    if (!form.consent) return setError('The patient\'s consent to share activity with caregivers is needed.');
    const year = form.year ? Number(form.year) : null;
    if (year !== null && (year < 1900 || year > 2100)) return setError('Enter a valid birth year.');
    try {
      const p = await api.createPatient({ preferred_name: form.name.trim(), birth_year: year, pin: form.pin, primary_language: 'en', caregiver_sharing_consent: true, policy_version: 'v1' });
      nav(`/patients/${p.id}`);
    } catch (err) { setError(msg(err)); }
  }

  async function redeem(e: FormEvent) {
    e.preventDefault();
    setError(null); setInfo(null);
    try {
      const r = await api.redeemCode(code.trim());
      setInfo(`Linked to ${r.preferred_name}.`);
      setCode('');
      patients.reload();
    } catch (err) { setError(msg(err)); }
  }

  return (
    <div>
      <h1>My patients</h1>
      {patients.loading && !patients.data && <Loading what="Loading patients" />}
      {patients.error && <ErrorBox error={patients.error} />}
      {patients.data && patients.data.length === 0 && <p>No patients yet. Add one below, or link to an existing patient with a pairing code.</p>}
      {patients.data && patients.data.length > 0 && (
        <ul className="patient-list" aria-label="Patients">
          {patients.data.map((p) => (
            <li key={p.id} className="card"><Link to={`/patients/${p.id}`}><strong>{p.preferred_name}</strong></Link>{p.birth_year ? <span className="muted"> born {p.birth_year}</span> : null}</li>
          ))}
        </ul>
      )}
      {error && <p role="alert" className="error">{error}</p>}
      {info && <p role="status" className="ok">{info}</p>}
      <div className="grid2">
        <Card title="Link to a patient with a pairing code">
          <form onSubmit={redeem}>
            <Field label="Pairing code" hint="Ask the patient or their main caregiver to generate one. Codes work once and expire after 15 minutes."><input value={code} onChange={(e) => setCode(e.target.value)} placeholder="ABCD-EFGH" /></Field>
            <button className="btn" type="submit" disabled={!code.trim()}>Link</button>
          </form>
        </Card>
        <Card title="Add a new patient">
          <form onSubmit={create} noValidate>
            <Field label="Name"><input value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} /></Field>
            <Field label="Birth year (optional)"><input inputMode="numeric" value={form.year} onChange={(e) => setForm({ ...form, year: e.target.value })} /></Field>
            <Field label="PIN for the patient (4 to 6 digits)"><input inputMode="numeric" type="password" value={form.pin} onChange={(e) => setForm({ ...form, pin: e.target.value })} autoComplete="off" /></Field>
            <label className="check"><input type="checkbox" checked={form.consent} onChange={(e) => setForm({ ...form, consent: e.target.checked })} /> The patient agrees that their caregivers can see their activity and settings.</label>
            <button className="btn primary" type="submit">Create patient</button>
          </form>
        </Card>
      </div>
    </div>
  );
}
