import { useEffect, useState, type FormEvent } from 'react';
import { useApi } from '../api/ApiContext';
import { Card, ErrorBox, Field, Loading, Notice, msg } from '../components/Common';
import { useAsync } from '../useAsync';
import { usePatient } from './PatientLayout';

const STATUS_TEXT: Record<string, string> = { registry_only: 'Not started', planned: 'Planned', in_progress: 'In progress', tested: 'Tested' };

export function SettingsTab() {
  const { patient } = usePatient();
  const api = useApi();
  const langs = useAsync(() => api.languages(), [api]);
  const pref = useAsync(() => api.getLanguagePref(patient.id), [api, patient.id]);
  const [lang, setLang] = useState('en');
  const [scale, setScale] = useState('1');
  const [contrast, setContrast] = useState(false);
  const [status, setStatus] = useState<{ ok?: string; err?: string }>({});

  useEffect(() => {
    if (pref.data) { setLang(pref.data.interface_language); setScale(String(pref.data.font_scale)); setContrast(pref.data.high_contrast); }
  }, [pref.data]);

  const usable = (langs.data ?? []).filter((l) => l.interface_translation === 'in_progress' || l.interface_translation === 'tested');
  // Do not allow saving until the current values are loaded, otherwise defaults could overwrite them.
  const ready = !!langs.data && !!pref.data;

  async function save(e: FormEvent) {
    e.preventDefault(); setStatus({});
    const f = Number(scale);
    if (!(f >= 0.8 && f <= 2.5)) return setStatus({ err: 'Text size must be between 0.8 and 2.5.' });
    try {
      await api.putLanguagePref(patient.id, { interface_language: lang, speech_recognition_language: null, tts_language: null, font_scale: f, high_contrast: contrast });
      setStatus({ ok: 'Saved. The phone picks this up the next time it is online.' });
    } catch (err) { setStatus({ err: msg(err) }); }
  }

  return (
    <div className="grid2">
      <Card title="Language and display">
        {pref.loading && !pref.data && <Loading />}
        {pref.error && <ErrorBox error={pref.error} />}
        <form onSubmit={save} noValidate>
          <Field label="Screen language"><select value={lang} onChange={(e) => setLang(e.target.value)}>{usable.map((l) => <option key={l.code} value={l.code}>{l.name}</option>)}</select></Field>
          <Field label="Text size (0.8 to 2.5)"><input type="number" step="0.1" min="0.8" max="2.5" value={scale} onChange={(e) => setScale(e.target.value)} /></Field>
          <label className="check"><input type="checkbox" checked={contrast} onChange={(e) => setContrast(e.target.checked)} /> High contrast</label>
          <p className="muted">Speaking and listening languages cannot be chosen yet: none has been tested.</p>
          {status.err && <p role="alert" className="error">{status.err}</p>}
          {status.ok && <p role="status" className="ok">{status.ok}</p>}
          <button className="btn primary" type="submit" disabled={!ready}>Save</button>
        </form>
      </Card>
      <Card title="Language support">
        <Notice>Screens, listening and speaking are tracked separately. A language is only marked &quot;Tested&quot; after it was checked with real examples. Hindi text has not yet been reviewed by native speakers.</Notice>
        {langs.error && <ErrorBox error={langs.error} />}
        {langs.data && (
          <div className="scroll"><table aria-label="Language support"><thead><tr><th>Language</th><th>Screens</th><th>Listening</th><th>Speaking</th></tr></thead>
            <tbody>{langs.data.map((l) => <tr key={l.code}><td>{l.name}</td><td>{STATUS_TEXT[l.interface_translation]}</td><td>{STATUS_TEXT[l.speech_recognition]}</td><td>{STATUS_TEXT[l.speech_synthesis]}</td></tr>)}</tbody></table></div>
        )}
      </Card>
    </div>
  );
}
