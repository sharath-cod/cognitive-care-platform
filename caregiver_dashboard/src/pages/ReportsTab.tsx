import { useState, type FormEvent } from 'react';
import { useApi } from '../api/ApiContext';
import { ApiError } from '../api/client';
import type { Assessment, ClinicianReport } from '../api/types';
import { Card, ErrorBox, Field, Loading, Notice, msg } from '../components/Common';
import { LEVEL_TEXT, fmtDate, fmtDateTime } from '../format';
import { useAsync } from '../useAsync';
import { usePatient } from './PatientLayout';

export function ReportsTab() {
  const { patient } = usePatient();
  const api = useApi();
  const list = useAsync(() => api.listAssessments(patient.id), [api, patient.id]);
  const [selected, setSelected] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [consentNeeded, setConsentNeeded] = useState(false);
  const [busy, setBusy] = useState(false);

  async function run() {
    setErr(null); setConsentNeeded(false); setBusy(true);
    try {
      const a = await api.runAssessment(patient.id);
      setSelected(a.id);
      list.reload();
    } catch (e) {
      if (e instanceof ApiError && e.code === 'consent_required') setConsentNeeded(true); else setErr(msg(e));
    } finally { setBusy(false); }
  }

  const current = list.data?.find((a) => a.id === selected) ?? null;

  return (
    <div>
      <Notice>
        The activity assessment compares how games went in the last 2 weeks with the 6 weeks before. <strong>It is not a diagnosis</strong> and not a medical test.
        Many everyday things (tiredness, mood, illness, a new phone) change results. If you are worried about memory or thinking, please speak to a doctor.
      </Notice>
      <button className="btn primary" onClick={run} disabled={busy}>{busy ? 'Working...' : 'Run an activity assessment'}</button>
      {consentNeeded && (
        <p role="alert" className="error">
          The patient has not agreed to activity summaries. Ask them to switch on &quot;Activity summaries&quot; in Privacy and consent on their phone, or record their agreement on the Consent tab if they asked you to.
        </p>
      )}
      {err && <p role="alert" className="error">{err}</p>}
      {list.loading && !list.data && <Loading />}
      {list.error && <ErrorBox error={list.error} />}
      {list.data && list.data.length === 0 && <p>No assessments yet.</p>}
      {list.data && list.data.length > 0 && (
        <Card title="Earlier assessments">
          <ul className="plain" aria-label="Assessments">
            {list.data.map((a) => (
              <li key={a.id}>
                <button className="link" onClick={() => setSelected(a.id)} aria-pressed={a.id === selected}>{fmtDateTime(a.created_at)}</button> - {LEVEL_TEXT[a.level] ?? a.level}
                {a.clinician_review_status !== 'not_requested' ? <span className="pill">{a.clinician_review_status === 'reviewed' ? 'Reviewed' : 'Review requested'}</span> : null}
              </li>
            ))}
          </ul>
        </Card>
      )}
      {current && <AssessmentView key={current.id} a={current} patientId={patient.id} onChanged={list.reload} />}
    </div>
  );
}

export function AssessmentView({ a, patientId, onChanged }: { a: Assessment; patientId: string; onChanged: () => void }) {
  const api = useApi();
  const [report, setReport] = useState<ClinicianReport | null>(null);
  const [note, setNote] = useState('');
  const [reviewer, setReviewer] = useState('');
  const [reviewNote, setReviewNote] = useState('');
  const [err, setErr] = useState<string | null>(null);

  async function request() { setErr(null); try { await api.requestReview(patientId, a.id, note); onChanged(); } catch (e) { setErr(msg(e)); } }
  async function record(e: FormEvent) {
    e.preventDefault(); setErr(null);
    if (!reviewer.trim() || !reviewNote.trim()) return setErr('Enter the clinician\'s name and their note.');
    try { await api.recordReview(patientId, a.id, reviewer.trim(), reviewNote.trim()); onChanged(); } catch (e2) { setErr(msg(e2)); }
  }
  async function openReport() { setErr(null); try { setReport(await api.clinicianReport(patientId, a.id)); } catch (e) { setErr(msg(e)); } }
  function download() {
    if (!report) return;
    const url = URL.createObjectURL(new Blob([JSON.stringify(report, null, 2)], { type: 'application/json' }));
    const link = document.createElement('a');
    link.href = url; link.download = `activity-summary-${a.period_end}.json`; link.click();
    URL.revokeObjectURL(url);
  }

  return (
    <Card title={`Assessment: ${fmtDate(a.period_start)} to ${fmtDate(a.period_end)}`}>
      <h4 data-testid="level">{LEVEL_TEXT[a.level] ?? a.level}</h4>
      <p>{a.summary}</p>
      <div className="scroll"><table aria-label="Indicators">
        <thead><tr><th>What was compared</th><th>Result</th><th>Change</th><th>Explanation</th></tr></thead>
        <tbody>
          {a.indicators.map((i) => (
            <tr key={i.key} className={i.flagged ? 'flagged' : ''}>
              <td>{i.title}</td>
              <td>{i.status === 'insufficient_data' ? 'Not enough data' : i.flagged ? 'Sustained change' : i.status === 'favourable_change' ? 'Better than usual' : 'Similar to usual'}</td>
              <td>{i.value == null ? '-' : `${i.value > 0 ? '+' : ''}${i.value} ${i.unit === 'percent' ? '%' : 'points'}`}</td>
              <td>{i.message}</td>
            </tr>
          ))}
        </tbody>
      </table></div>
      <details><summary>Things to keep in mind</summary><ul>{a.caveats.map((c) => <li key={c}>{c}</li>)}</ul></details>
      <p className="notice" role="note">{a.disclaimer}</p>

      <h4>Clinician review</h4>
      {err && <p role="alert" className="error">{err}</p>}
      {a.clinician_review_status === 'not_requested' && (
        <div>
          <Field label="Note for the clinician (optional)"><input value={note} onChange={(e) => setNote(e.target.value)} /></Field>
          <button className="btn" onClick={request}>Mark as needing clinician review</button>
        </div>
      )}
      {a.clinician_review_status === 'pending' && (
        <form onSubmit={record} noValidate>
          <p>Review requested {fmtDateTime(a.review_requested_at)}. After a clinician has looked at it, record their name and note. <em>The name is not verified: there are no clinician accounts yet.</em></p>
          <Field label="Clinician's name"><input value={reviewer} onChange={(e) => setReviewer(e.target.value)} /></Field>
          <Field label="Their note"><input value={reviewNote} onChange={(e) => setReviewNote(e.target.value)} /></Field>
          <button className="btn primary" type="submit">Record the review</button>
        </form>
      )}
      {a.clinician_review_status === 'reviewed' && <p>Reviewed {fmtDateTime(a.reviewed_at)} by {a.reviewed_by_name} (name entered by a caregiver, not verified): {a.review_note}</p>}

      <h4>Report to share with a clinician</h4>
      <button className="btn" onClick={openReport}>Open the clinician report</button>
      {report && (
        <article className="report" aria-label="Clinician report">
          <h3>Activity summary for a clinician</h3>
          <p><strong>{report.patient.preferred_name}</strong>{report.patient.birth_year ? `, born ${report.patient.birth_year}` : ''}. Generated {fmtDateTime(report.generated_at)}.</p>
          <p><strong>Method:</strong> {report.method.name}, {report.method.kind}. Clinically validated: <strong>{report.method.validated ? 'yes' : 'no'}</strong>.</p>
          <p><strong>Result:</strong> {LEVEL_TEXT[report.result.level] ?? report.result.level}. {report.result.summary}</p>
          <h4>Week by week</h4>
          <div className="scroll"><table aria-label="Weekly activity">
            <thead><tr><th>Week starting</th><th>Games started</th><th>Finished</th><th>Days played</th><th>Right answers</th><th>Median answer time</th></tr></thead>
            <tbody>{report.weekly_activity.map((w) => <tr key={w.week_start}><td>{fmtDate(w.week_start)}</td><td>{w.games_started}</td><td>{w.games_finished}</td><td>{w.days_played}</td><td>{w.average_right_answers_percent == null ? '-' : `${w.average_right_answers_percent}%`}</td><td>{w.median_answer_time_ms == null ? '-' : `${(w.median_answer_time_ms / 1000).toFixed(1)} s`}</td></tr>)}</tbody>
          </table></div>
          <h4>How to read this</h4><ul>{report.how_to_read.map((t) => <li key={t}>{t}</li>)}</ul>
          <h4>Limitations</h4><ul>{report.limitations.map((t) => <li key={t}>{t}</li>)}</ul>
          <p className="notice">{report.disclaimer}</p>
          <div className="no-print"><button className="btn" onClick={() => window.print()}>Print</button> <button className="btn" onClick={download}>Download as a file</button></div>
        </article>
      )}
    </Card>
  );
}
