import { useState, type FormEvent } from 'react';
import { useNavigate } from 'react-router-dom';
import { useApi } from '../api/ApiContext';
import type { PairingCode } from '../api/types';
import { Card, ConfirmButton, ErrorBox, Field, Loading, Notice, msg } from '../components/Common';
import { fmtDateTime } from '../format';
import { useAsync } from '../useAsync';
import { usePatient } from './PatientLayout';

export function OverviewTab() {
  const { patient, reload } = usePatient();
  const api = useApi();
  const [name, setName] = useState(patient.preferred_name);
  const [year, setYear] = useState(patient.birth_year ? String(patient.birth_year) : '');
  const [pin, setPin] = useState('');
  const [code, setCode] = useState<PairingCode | null>(null);
  const [status, setStatus] = useState<{ ok?: string; err?: string }>({});
  const caregivers = useAsync(() => api.listCaregivers(patient.id), [api, patient.id]);
  const audit = useAsync(() => api.auditLogs(patient.id, 25), [api, patient.id]);
  const nav = useNavigate();
  const [confirmName, setConfirmName] = useState('');

  async function save(e: FormEvent) {
    e.preventDefault();
    setStatus({});
    const y = year ? Number(year) : null;
    if (!name.trim()) return setStatus({ err: 'The name cannot be empty.' });
    if (y !== null && (y < 1900 || y > 2100)) return setStatus({ err: 'Enter a valid birth year.' });
    try { await api.updatePatient(patient.id, { preferred_name: name.trim(), birth_year: y }); setStatus({ ok: 'Saved.' }); reload(); } catch (err) { setStatus({ err: msg(err) }); }
  }
  async function resetPin(e: FormEvent) {
    e.preventDefault();
    setStatus({});
    if (!/^\d{4,6}$/.test(pin)) return setStatus({ err: 'The PIN must be 4 to 6 digits.' });
    try { await api.resetPin(patient.id, pin); setPin(''); setStatus({ ok: 'PIN changed. Tell the patient their new PIN.' }); } catch (err) { setStatus({ err: msg(err) }); }
  }
  async function makeCode() {
    setStatus({});
    try { setCode(await api.createPairingCode(patient.id)); } catch (err) { setStatus({ err: msg(err) }); }
  }

  async function download() {
    setStatus({});
    try {
      const data = await api.exportPatient(patient.id);
      const url = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' }));
      const a = document.createElement('a');
      a.href = url; a.download = `patient-data-${patient.id.slice(0, 8)}.json`; a.click();
      URL.revokeObjectURL(url);
      setStatus({ ok: 'The file was downloaded. It contains personal information: keep it safe.' });
    } catch (err) { setStatus({ err: msg(err) }); }
  }
  async function erase(e: FormEvent) {
    e.preventDefault();
    setStatus({});
    try { await api.erasePatient(patient.id, confirmName); nav('/patients'); } catch (err) { setStatus({ err: msg(err) }); }
  }

  return (
    <div className="grid2">
      {status.err && <p role="alert" className="error full">{status.err}</p>}
      {status.ok && <p role="status" className="ok full">{status.ok}</p>}
      <Card title="Profile">
        <form onSubmit={save} noValidate>
          <Field label="Name"><input value={name} onChange={(e) => setName(e.target.value)} /></Field>
          <Field label="Birth year"><input inputMode="numeric" value={year} onChange={(e) => setYear(e.target.value)} /></Field>
          <button className="btn primary" type="submit">Save</button>
        </form>
      </Card>
      <Card title="Reset the patient's PIN">
        <form onSubmit={resetPin} noValidate>
          <Field label="New PIN (4 to 6 digits)"><input type="password" inputMode="numeric" value={pin} onChange={(e) => setPin(e.target.value)} autoComplete="off" /></Field>
          <button className="btn" type="submit">Change PIN</button>
        </form>
      </Card>
      <Card title="Caregivers with access">
        {caregivers.loading && !caregivers.data && <Loading />}
        {caregivers.error && <ErrorBox error={caregivers.error} />}
        {caregivers.data && (
          <table>
            <thead><tr><th>Name</th><th>Role</th><th /></tr></thead>
            <tbody>
              {caregivers.data.map((c) => (
                <tr key={c.caregiver_id}>
                  <td>{c.display_name}</td><td>{c.is_primary ? 'Main caregiver' : 'Caregiver'}</td>
                  <td><ConfirmButton label="Remove access" confirmLabel="Yes, remove" onConfirm={async () => { try { await api.revokeCaregiver(patient.id, c.caregiver_id); caregivers.reload(); } catch (err) { setStatus({ err: msg(err) }); } }} /></td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
        <h4>Add another caregiver</h4>
        <button className="btn" onClick={makeCode}>Create a pairing code</button>
        {code && (
          <div role="status" className="notice">
            <p>Code: <strong className="code">{code.code}</strong></p>
            <p>Valid once, until {fmtDateTime(code.expires_at)}. Give it only to the person you want to link. Creating a new code cancels this one.</p>
          </div>
        )}
      </Card>
      <Card title="Patient's data">
        <p>Download a copy of everything the server holds about this patient, or erase it for good.</p>
        <button className="btn" onClick={download}>Download all data</button>
        <h4>Erase all data</h4>
        <Notice>This permanently deletes the patient and everything linked to them (games, reminders, memories, consents, reports). It cannot be undone. Only the patient or their main caregiver can do this. Data stored only on the patient&apos;s phone is not removed.</Notice>
        <form onSubmit={erase}>
          <Field label={`Type "${patient.preferred_name}" to confirm`}><input value={confirmName} onChange={(e) => setConfirmName(e.target.value)} autoComplete="off" /></Field>
          <button className="btn danger" type="submit" disabled={confirmName.trim() !== patient.preferred_name}>Erase all data permanently</button>
        </form>
      </Card>
      <Card title="Recent activity log">
        <Notice>Shows who did what for this patient (sign-ins, changes, consent, reports). It never shows PINs, passwords or pairing codes.</Notice>
        {audit.loading && !audit.data && <Loading />}
        {audit.error && <ErrorBox error={audit.error} />}
        {audit.data && <div className="scroll"><table><thead><tr><th>When</th><th>Action</th></tr></thead><tbody>{audit.data.map((a, i) => <tr key={i}><td>{fmtDateTime(a.created_at)}</td><td>{a.action}</td></tr>)}</tbody></table></div>}
      </Card>
    </div>
  );
}
