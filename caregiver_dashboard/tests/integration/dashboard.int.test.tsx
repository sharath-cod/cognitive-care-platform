/**
 * End-to-end checks of the REAL dashboard UI against the REAL backend (PostgreSQL), no mocks.
 * Run with scripts/run_dashboard_integration.sh (starts the backend, then this file).
 */
import { configure, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { MemoryRouter } from 'react-router-dom';
import { beforeAll, describe, expect, it } from 'vitest';
import App from '../../src/App';
import { ApiClient, ApiError } from '../../src/api/client';
import { AuthProvider } from '../../src/auth/AuthContext';

configure({ asyncUtilTimeout: 10000 });

const BASE = process.env.API_URL ?? 'http://127.0.0.1:8765';
const RUN = Date.now();
const PASSWORD = 'integration-password-1';

async function raw(method: string, path: string, token: string | null, body?: unknown) {
  const r = await fetch(BASE + path, { method, headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) }, body: body === undefined ? undefined : JSON.stringify(body) });
  const text = await r.text();
  return { status: r.status, json: text ? JSON.parse(text) : null };
}

function clientFor(token: string) { return new ApiClient(BASE, () => token); }

interface Seeded { id: string; name: string; ptok: string }
let A = { token: '', name: 'Ravi Caregiver', email: `ravi-${RUN}@example.com` };
let B = { token: '', name: 'Other Caregiver', email: `other-${RUN}@example.com` };
let stable: Seeded, dropping: Seeded, withdrawn: Seeded;

/** Plays one game per day for 50 days through the real sync endpoint, as the patient's phone would. */
async function playHistory(ptok: string, acc: (daysAgo: number) => number) {
  const ops = [];
  for (let d = 0; d < 50; d++) {
    const started = new Date(Date.now() - d * 86400000); started.setUTCHours(12, 0, 0, 0);
    const [game, diff] = d % 2 === 0 ? ['memory_matching', 2] : ['number_sequence', 3];
    ops.push({
      client_op_id: `op-${RUN}-${ptok.slice(-6)}-${d}`, entity_type: 'game_session', op: 'upsert', entity_id: crypto.randomUUID(),
      data: { game_code: game, difficulty: diff, started_at: started.toISOString(),
        result: { score: Math.round(acc(d) * 100), accuracy: Math.min(1, Math.max(0, acc(d) + 0.02 * Math.sin(d))), avg_response_ms: 2000 + 50 * Math.cos(d), error_count: 1, completed: true, ended_at: new Date(started.getTime() + 300000).toISOString() } },
    });
  }
  const r = await raw('POST', '/sync/push', ptok, { device_uuid: `dev-${RUN}-${ptok.slice(-6)}`, platform: 'android', app_version: '1.0', operations: ops });
  expect(r.status).toBe(200);
  expect(r.json.counts).toEqual({ applied: 50 });
}

async function seedPatient(name: string, pin: string, acc: (d: number) => number, analytics = true): Promise<Seeded> {
  const created = await raw('POST', '/patients', A.token, { preferred_name: name, pin, caregiver_sharing_consent: true, policy_version: 'v1' });
  expect(created.status).toBe(201);
  const id = created.json.id as string;
  const login = await raw('POST', '/auth/patients/login', null, { patient_id: id, pin });
  const ptok = login.json.access_token as string;
  if (analytics) expect((await raw('POST', `/patients/${id}/consents`, ptok, { purpose: 'analytics', granted: true, policy_version: 'v1' })).status).toBe(201);
  await playHistory(ptok, acc);
  return { id, name, ptok };
}

beforeAll(async () => {
  const a = await raw('POST', '/auth/caregivers/register', null, { email: A.email, password: PASSWORD, display_name: A.name, phone: '+91 98765 43210' });
  const b = await raw('POST', '/auth/caregivers/register', null, { email: B.email, password: PASSWORD, display_name: B.name });
  expect(a.status).toBe(201); expect(b.status).toBe(201);
  A.token = a.json.access_token; B.token = b.json.access_token;
  stable = await seedPatient(`Asha Stable ${RUN}`, '2468', () => 0.8);
  dropping = await seedPatient(`Bimal Dropping ${RUN}`, '1357', (d) => (d < 14 ? 0.55 : 0.8));
  withdrawn = await seedPatient(`Chitra Withdrawn ${RUN}`, '1111', () => 0.8, false);
}, 120000);

function signInAs(token: string, name: string) {
  sessionStorage.setItem('ccp_session', JSON.stringify({ token, name, expiresAt: Date.now() + 3600_000 }));
}
function renderApp(path: string) {
  return render(<MemoryRouter initialEntries={[path]}><AuthProvider baseUrl={BASE}><App /></AuthProvider></MemoryRouter>);
}

describe('sign in (real server)', () => {
  it('a wrong password shows the server message; the right one opens the patient list with this caregiver\'s patients only', async () => {
    renderApp('/login');
    await userEvent.type(screen.getByLabelText('Email'), A.email);
    await userEvent.type(screen.getByLabelText('Password'), 'not-the-password');
    await userEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('Invalid email or password');
    await userEvent.clear(screen.getByLabelText('Password'));
    await userEvent.type(screen.getByLabelText('Password'), PASSWORD);
    await userEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    const list = await screen.findByRole('list', { name: 'Patients' });
    expect(within(list).getByText(stable.name)).toBeInTheDocument();
    expect(within(list).getByText(dropping.name)).toBeInTheDocument();
    expect(screen.getByText(A.name)).toBeInTheDocument(); // name from GET /auth/me
  });

  it('another caregiver sees none of those patients', async () => {
    signInAs(B.token, B.name);
    renderApp('/patients');
    expect(await screen.findByText(/No patients yet/)).toBeInTheDocument();
    expect(screen.queryByText(stable.name)).not.toBeInTheDocument();
  });
});

describe('access control (real server)', () => {
  it('a caregiver who is not linked gets the access-denied page, with no patient data', async () => {
    signInAs(B.token, B.name);
    renderApp(`/patients/${stable.id}`);
    expect(await screen.findByRole('heading', { name: /do not have access/i })).toBeInTheDocument();
    expect(screen.queryByText(stable.name)).not.toBeInTheDocument();
    await expect(clientFor(B.token).listSessions(stable.id)).rejects.toMatchObject({ status: 403 });
    await expect(clientFor(B.token).runAssessment(stable.id)).rejects.toBeInstanceOf(ApiError);
  });

  it('a patient token cannot read assessments; a revoked/expired token is bounced to the login page', async () => {
    expect((await raw('GET', `/patients/${stable.id}/assessments`, stable.ptok)).status).toBe(403);
    signInAs('not-a-real-token', 'X');
    renderApp('/patients');
    expect(await screen.findByRole('heading', { name: 'Sign in' })).toBeInTheDocument();
    expect(sessionStorage.getItem('ccp_session')).toBeNull();
  });

  it('when the patient withdraws caregiver sharing the caregiver loses access at once, and only the patient can restore it', async () => {
    const id = withdrawn.id;
    signInAs(A.token, A.name);
    const before = renderApp(`/patients/${id}`);
    expect(await screen.findByRole('heading', { name: withdrawn.name })).toBeInTheDocument();
    before.unmount();

    expect((await raw('POST', `/patients/${id}/consents`, withdrawn.ptok, { purpose: 'caregiver_sharing', granted: false, policy_version: 'v1' })).status).toBe(201);
    renderApp(`/patients/${id}`);
    expect(await screen.findByRole('heading', { name: /do not have access/i })).toBeInTheDocument();
    expect((await raw('POST', `/patients/${id}/consents`, A.token, { purpose: 'caregiver_sharing', granted: true, policy_version: 'v1' })).status).toBe(403);
    expect((await raw('POST', `/patients/${id}/consents`, withdrawn.ptok, { purpose: 'caregiver_sharing', granted: true, policy_version: 'v1' })).status).toBe(201);
  });
});

describe('data shown comes from the real API', () => {
  it('overview: caregiver list, pairing code, activity log', async () => {
    signInAs(A.token, A.name);
    renderApp(`/patients/${stable.id}`);
    const row = (await screen.findByText(A.name, { selector: 'td' })).closest('tr')!;
    expect(row).toHaveTextContent('Main caregiver');
    await userEvent.click(screen.getByRole('button', { name: 'Create a pairing code' }));
    expect(await screen.findByText(/^[A-Z2-9]{4}-[A-Z2-9]{4}$/)).toBeInTheDocument();
    expect(await screen.findByText('patient.create')).toBeInTheDocument();
  });

  it('game activity lists all 50 sessions and filters by game', async () => {
    signInAs(A.token, A.name);
    renderApp(`/patients/${stable.id}/activity`);
    const table = await screen.findByRole('table', { name: 'Game sessions' });
    expect(within(table).getAllByRole('row')).toHaveLength(51); // header + 50
    await userEvent.selectOptions(screen.getByLabelText('Game'), 'number_sequence');
    await waitFor(() => expect(within(screen.getByRole('table', { name: 'Game sessions' })).getAllByRole('row')).toHaveLength(26));
  });

  it('progress shows real weekly and per-game numbers', async () => {
    signInAs(A.token, A.name);
    renderApp(`/patients/${stable.id}/progress`);
    const stats = await screen.findByLabelText('Summary');
    const statValue = (label: string) => within(screen.getByLabelText('Summary')).getByText(label).parentElement!.querySelector('strong')!.textContent;
    await waitFor(() => expect(statValue('Games played')).toBe('30')); // last 30 days -> 30 games, one per day
    expect(statValue('Days played')).toBe('30');
    expect(stats).toHaveTextContent('Right answers');
    const perGame = screen.getByRole('table', { name: 'Per game summary' });
    expect(perGame).toHaveTextContent('Memory Matching');
    expect(perGame).toHaveTextContent('Number Sequence');
    expect(screen.getByText(/not a diagnosis/i)).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: 'Last 90 days' }));
    await waitFor(() => expect(statValue('Games played')).toBe('50'));
  });
});

describe('managing content (real server)', () => {
  it('create, edit and delete a reminder through the UI and see it on the server', async () => {
    signInAs(A.token, A.name);
    renderApp(`/patients/${stable.id}/reminders`);
    await userEvent.click(await screen.findByRole('button', { name: 'Add a reminder' }));
    await userEvent.type(screen.getByLabelText('What is it for?'), 'Blood pressure tablet');
    await userEvent.selectOptions(screen.getByLabelText('Repeat'), 'FREQ=DAILY');
    await userEvent.type(screen.getByLabelText(/Date and time/), '2030-01-01T08:00');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    const row = (await screen.findByText('Blood pressure tablet')).closest('tr')!;
    const server = await clientFor(A.token).listReminders(stable.id);
    expect(server).toHaveLength(1);
    expect(server[0]).toMatchObject({ title: 'Blood pressure tablet', recurrence_rule: 'FREQ=DAILY', kind: 'medicine' });
    expect(new Date(server[0].scheduled_at).getTime()).toBe(new Date('2030-01-01T08:00').getTime());

    await userEvent.click(within(row).getByRole('button', { name: 'Edit' }));
    await userEvent.clear(screen.getByLabelText('What is it for?'));
    await userEvent.type(screen.getByLabelText('What is it for?'), 'Evening tablet');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    await screen.findByText('Evening tablet');
    expect((await clientFor(A.token).listReminders(stable.id))[0].title).toBe('Evening tablet');

    const row2 = (await screen.findByText('Evening tablet')).closest('tr')!;
    await userEvent.click(within(row2).getByRole('button', { name: 'Delete' }));
    await userEvent.click(within(row2).getByRole('button', { name: 'Yes, delete' }));
    await waitFor(async () => expect(await clientFor(A.token).listReminders(stable.id)).toHaveLength(0));
  });

  it('family members and memories are saved on the server', async () => {
    signInAs(A.token, A.name);
    renderApp(`/patients/${stable.id}/memories`);
    await userEvent.click(await screen.findByRole('button', { name: 'Add a person' }));
    await userEvent.type(screen.getByLabelText('Name'), 'Ravi');
    await userEvent.type(screen.getByLabelText(/Who are they/), 'Son');
    await userEvent.click(within(screen.getByRole('form', { name: 'Family member form' })).getByRole('button', { name: 'Save' }));
    await screen.findByText('Ravi');
    await userEvent.click(screen.getByRole('button', { name: 'Add a memory' }));
    await userEvent.type(screen.getByLabelText('Title'), 'Our wedding');
    await userEvent.click(within(screen.getByRole('form', { name: 'Memory form' })).getByRole('button', { name: 'Save' }));
    await screen.findByText('Our wedding');
    const c = clientFor(A.token);
    expect((await c.listFamily(stable.id)).map((f) => [f.name, f.relationship_label])).toEqual([['Ravi', 'Son']]);
    expect((await c.listMemories(stable.id)).map((m) => m.title)).toEqual(['Our wedding']);
  });

  it('language preferences are saved, and an unsupported speech language is impossible to choose', async () => {
    signInAs(A.token, A.name);
    renderApp(`/patients/${stable.id}/settings`);
    const select = await screen.findByLabelText('Screen language');
    await waitFor(() => expect(within(select).getAllByRole('option').map((o) => o.textContent)).toEqual(['English', 'Hindi']));
    await waitFor(() => expect(screen.getByRole('button', { name: 'Save' })).toBeEnabled());
    await userEvent.selectOptions(select, 'hi');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    expect(await screen.findByRole('status')).toHaveTextContent(/Saved/);
    expect(await clientFor(A.token).getLanguagePref(stable.id)).toMatchObject({ interface_language: 'hi', speech_recognition_language: null, tts_language: null });
    // the server itself also refuses a speech language that has not been tested
    expect((await raw('PUT', `/patients/${stable.id}/language-preferences`, A.token, { interface_language: 'en', speech_recognition_language: 'hi' })).status).toBe(422);
  });
});

describe('emergency alerts (real server)', () => {
  it('an alert raised from the patient\'s phone shows in the dashboard, can be marked read, and is not visible to others', async () => {
    const r = await raw('POST', `/patients/${stable.id}/emergency-alerts`, stable.ptok, { message: 'I fell in the kitchen' });
    expect(r.status).toBe(200);
    expect(r.json.notified_caregivers).toBe(1);

    signInAs(A.token, A.name);
    const first = renderApp('/alerts');
    const banner = (await screen.findAllByRole('alert'))[0];
    expect(banner).toHaveTextContent(`Emergency alert from ${stable.name}`);
    expect(banner).toHaveTextContent('112');
    expect(await screen.findByText('I fell in the kitchen')).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: 'Mark as read' }));
    await waitFor(async () => expect(await clientFor(A.token).notifications(true)).toHaveLength(0));
    first.unmount();

    signInAs(B.token, B.name);
    renderApp('/alerts');
    expect(await screen.findByText('No alerts.')).toBeInTheDocument();
  });
});

describe('consent and assessments (real server)', () => {
  it('a stable history gives "no sustained change", the clinician report works, and the wording is not diagnostic', async () => {
    signInAs(A.token, A.name);
    renderApp(`/patients/${stable.id}/reports`);
    await userEvent.click(await screen.findByRole('button', { name: 'Run an activity assessment' }));
    expect(await screen.findByTestId('level')).toHaveTextContent('No sustained change noted');
    expect(screen.getByRole('table', { name: 'Indicators' })).toHaveTextContent('Right answers');
    const text = document.body.textContent!.toLowerCase();
    for (const w of ['dementia', 'alzheimer', 'decline', 'deteriorat', 'impair']) expect(text).not.toContain(w);

    await userEvent.click(screen.getByRole('button', { name: 'Open the clinician report' }));
    const report = await screen.findByRole('article', { name: 'Clinician report' });
    expect(report).toHaveTextContent('Clinically validated: no');
    expect(within(report).getByRole('table', { name: 'Weekly activity' }).querySelectorAll('tbody tr').length).toBeGreaterThanOrEqual(6);
  });

  it('a sustained drop in right answers is flagged in the UI', async () => {
    signInAs(A.token, A.name);
    renderApp(`/patients/${dropping.id}/reports`);
    await userEvent.click(await screen.findByRole('button', { name: 'Run an activity assessment' }));
    expect(await screen.findByTestId('level')).toHaveTextContent('One sustained change noted');
    const table = screen.getByRole('table', { name: 'Indicators' });
    const flagged = table.querySelector('tr.flagged')!;
    expect(flagged).toHaveTextContent('Right answers');
    expect(flagged).toHaveTextContent('Sustained change');
  });

  it('without the patient\'s analytics consent the assessment is refused with an explanation, and works again after consent', async () => {
    signInAs(A.token, A.name);
    renderApp(`/patients/${withdrawn.id}/reports`);
    await userEvent.click(await screen.findByRole('button', { name: 'Run an activity assessment' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(/not agreed to activity summaries/i);
    expect(await raw('POST', `/patients/${withdrawn.id}/assessments`, A.token, {})).toMatchObject({ status: 403 });
    expect((await raw('POST', `/patients/${withdrawn.id}/consents`, withdrawn.ptok, { purpose: 'analytics', granted: true, policy_version: 'v1' })).status).toBe(201);
    await userEvent.click(screen.getByRole('button', { name: 'Run an activity assessment' }));
    expect(await screen.findByTestId('level')).toBeInTheDocument();
  });

  it('the consent tab reflects the real record and recording a withdrawal changes it on the server', async () => {
    signInAs(A.token, A.name);
    renderApp(`/patients/${stable.id}/consent`);
    expect(await screen.findByTestId('status-analytics')).toHaveTextContent('Agreed');
    await userEvent.click(screen.getByRole('button', { name: 'Withdraw Activity summaries (assessments)' }));
    await waitFor(() => expect(screen.getByTestId('status-analytics')).toHaveTextContent('Withdrawn'));
    const state = await clientFor(A.token).getConsents(stable.id);
    expect(state.current.find((c) => c.purpose === 'analytics')?.granted).toBe(false);
    expect(state.history.length).toBeGreaterThanOrEqual(2); // append-only
  });

  it('every dashboard action left an audit trail', async () => {
    const logs = await clientFor(A.token).auditLogs(stable.id, 100);
    const actions = new Set(logs.map((l) => l.action));
    for (const a of ['patient.create', 'consent.grant', 'consent.withdraw', 'assessment.run', 'assessment.clinician_report', 'reminder.create', 'reminder.update', 'reminder.delete', 'family_member.create', 'memory_record.create', 'pairing.create']) {
      expect(actions.has(a), a).toBe(true);
    }
  });
});


describe('data rights (real server)', () => {
  it('a primary caregiver erases a patient through the UI; the data is gone and the other patients are untouched', async () => {
    const created = await raw('POST', '/patients', A.token, { preferred_name: `Erase Me ${RUN}`, pin: '9753', caregiver_sharing_consent: true, policy_version: 'v1' });
    expect(created.status).toBe(201);
    const id = created.json.id as string;
    const name = created.json.preferred_name as string;
    await raw('POST', `/patients/${id}/reminders`, A.token, { kind: 'meal', title: 'Lunch', scheduled_at: new Date(Date.now() + 3600000).toISOString() });
    const exported = await raw('GET', `/patients/${id}/export`, A.token);
    expect(exported.status).toBe(200);
    expect(exported.json.reminders).toHaveLength(1);

    signInAs(A.token, A.name);
    renderApp(`/patients/${id}`);
    const button = await screen.findByRole('button', { name: 'Erase all data permanently' });
    expect(button).toBeDisabled();
    await userEvent.type(screen.getByLabelText(/to confirm/), name);
    await userEvent.click(button);
    await screen.findByRole('heading', { name: 'My patients' });

    expect((await raw('GET', `/patients/${id}`, A.token)).status).toBe(403);
    expect((await raw('POST', '/auth/patients/login', null, { patient_id: id, pin: '9753' })).status).toBe(401);
    const list = (await raw('GET', '/patients', A.token)).json as Array<{ id: string }>;
    expect(list.some((p) => p.id === id)).toBe(false);
    expect(list.some((p) => p.id === stable.id)).toBe(true); // other patients are untouched
  });

  it('a second caregiver cannot erase, and a wrong name is refused', async () => {
    expect((await raw('POST', `/patients/${stable.id}/erase`, B.token, { confirm_name: stable.name })).status).toBe(403);
    expect((await raw('POST', `/patients/${stable.id}/erase`, A.token, { confirm_name: 'wrong name' })).status).toBe(422);
    expect((await raw('GET', `/patients/${stable.id}`, A.token)).status).toBe(200);
  });
});
