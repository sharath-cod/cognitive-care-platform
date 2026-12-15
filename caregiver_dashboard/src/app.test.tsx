import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';
import { ApiError } from './api/client';
import type { Assessment, Reminder } from './api/types';
import { PATIENT, fakeApi, renderAt } from './test/helpers';

const patientApi = (extra: Record<string, unknown> = {}) => fakeApi({ getPatient: vi.fn(async () => PATIENT), ...extra });

describe('sign in and route protection', () => {
  it('sends a signed-out visitor to the login page', () => {
    renderAt('/patients', fakeApi(), { signedIn: false });
    expect(screen.getByRole('heading', { name: 'Sign in' })).toBeInTheDocument();
  });

  it('validates the form before calling the API', async () => {
    const login = vi.fn();
    renderAt('/login', fakeApi({ login }), { signedIn: false });
    await userEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(/valid email/i);
    await userEvent.type(screen.getByLabelText('Email'), 'a@b.co');
    await userEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(/password/i);
    expect(login).not.toHaveBeenCalled();
  });

  it('signs in, opens the patient list and stores the session only in sessionStorage', async () => {
    const api = fakeApi({
      login: vi.fn(async () => ({ access_token: 'T', expires_in: 3600 })),
      me: vi.fn(async () => ({ user_id: 'u', role: 'caregiver', display_name: 'Ravi' })),
      listPatients: vi.fn(async () => [PATIENT]),
    });
    renderAt('/login', api, { signedIn: false });
    await userEvent.type(screen.getByLabelText('Email'), 'ravi@example.com');
    await userEvent.type(screen.getByLabelText('Password'), 'secret-password');
    await userEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByRole('heading', { name: 'My patients' })).toBeInTheDocument();
    expect(await screen.findByText('Asha')).toBeInTheDocument();
    expect(screen.getByText('Ravi')).toBeInTheDocument();
    expect(sessionStorage.getItem('ccp_session')).toContain('"token":"T"');
    expect(localStorage.length).toBe(0);
  });

  it('shows the server error for wrong credentials and stays on the login page', async () => {
    const api = fakeApi({ login: vi.fn(async () => { throw new ApiError(401, 'invalid_credentials', 'Invalid email or password'); }) });
    renderAt('/login', api, { signedIn: false });
    await userEvent.type(screen.getByLabelText('Email'), 'a@b.co');
    await userEvent.type(screen.getByLabelText('Password'), 'wrong');
    await userEvent.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('Invalid email or password');
    expect(screen.getByRole('heading', { name: 'Sign in' })).toBeInTheDocument();
  });

  it('registration needs a name and a password of at least 10 characters', async () => {
    const register = vi.fn();
    renderAt('/login', fakeApi({ register }), { signedIn: false });
    await userEvent.click(screen.getByRole('button', { name: 'Create a caregiver account' }));
    await userEvent.type(screen.getByLabelText('Email'), 'a@b.co');
    await userEvent.type(screen.getByLabelText(/^Password/), 'short');
    await userEvent.click(screen.getByRole('button', { name: 'Create account' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(/name/i);
    await userEvent.type(screen.getByLabelText('Your name'), 'Sita');
    await userEvent.click(screen.getByRole('button', { name: 'Create account' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(/at least 10/i);
    expect(register).not.toHaveBeenCalled();
  });

  it('signing out clears the session and returns to the login page', async () => {
    renderAt('/patients', fakeApi({ listPatients: vi.fn(async () => []) }));
    await userEvent.click(await screen.findByRole('button', { name: 'Sign out' }));
    expect(await screen.findByRole('heading', { name: 'Sign in' })).toBeInTheDocument();
    expect(sessionStorage.getItem('ccp_session')).toBeNull();
  });
});

describe('patients and access control', () => {
  it('lists only the patients the API returns', async () => {
    renderAt('/patients', fakeApi({ listPatients: vi.fn(async () => [PATIENT, { ...PATIENT, id: 'p2', preferred_name: 'Bimal' }]) }));
    const list = await screen.findByRole('list', { name: 'Patients' });
    expect(within(list).getAllByRole('listitem')).toHaveLength(2);
  });

  it('shows a clear access-denied page when the API says 403, and no patient data', async () => {
    const api = fakeApi({ getPatient: vi.fn(async () => { throw new ApiError(403, 'forbidden', 'You do not have access to this patient'); }) });
    renderAt('/patients/other-patient', api);
    expect(await screen.findByRole('heading', { name: /do not have access/i })).toBeInTheDocument();
    expect(screen.queryByRole('navigation', { name: 'Patient sections' })).not.toBeInTheDocument();
  });

  it('creating a patient needs the patient\'s consent and a 4-6 digit PIN', async () => {
    const createPatient = vi.fn(async () => PATIENT);
    renderAt('/patients', fakeApi({ listPatients: vi.fn(async () => []), createPatient, getPatient: vi.fn(async () => PATIENT), listCaregivers: vi.fn(async () => []), auditLogs: vi.fn(async () => []) }));
    await screen.findByText(/No patients yet/);
    await userEvent.type(screen.getByLabelText('Name'), 'Asha');
    await userEvent.type(screen.getByLabelText(/PIN for the patient/), '12');
    await userEvent.click(screen.getByRole('button', { name: 'Create patient' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(/4 to 6 digits/);
    await userEvent.clear(screen.getByLabelText(/PIN for the patient/));
    await userEvent.type(screen.getByLabelText(/PIN for the patient/), '1234');
    await userEvent.click(screen.getByRole('button', { name: 'Create patient' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(/consent/i);
    expect(createPatient).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole('checkbox'));
    await userEvent.click(screen.getByRole('button', { name: 'Create patient' }));
    await waitFor(() => expect(createPatient).toHaveBeenCalledWith(expect.objectContaining({ preferred_name: 'Asha', pin: '1234', caregiver_sharing_consent: true })));
  });

  it('linking with a pairing code reports success or the server error', async () => {
    const redeem = vi.fn().mockRejectedValueOnce(new ApiError(400, 'invalid_pairing_code', 'Invalid, expired or already used code')).mockResolvedValueOnce({ patient_id: 'p1', preferred_name: 'Asha' });
    renderAt('/patients', fakeApi({ listPatients: vi.fn(async () => []), redeemCode: redeem }));
    await screen.findByText(/No patients yet/);
    await userEvent.type(screen.getByLabelText(/^Pairing code/), 'AAAA-BBBB');
    await userEvent.click(screen.getByRole('button', { name: 'Link' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(/Invalid, expired/);
    await userEvent.click(screen.getByRole('button', { name: 'Link' }));
    expect(await screen.findByRole('status')).toHaveTextContent('Linked to Asha.');
  });

  it('the overview shows a pairing code once, with its expiry, and removing a caregiver needs confirmation', async () => {
    const revoke = vi.fn(async () => undefined);
    const api = patientApi({
      listCaregivers: vi.fn(async () => [{ caregiver_id: 'c1', display_name: 'Ravi', relationship_label: null, is_primary: true, phone: null }, { caregiver_id: 'c2', display_name: 'Sita', relationship_label: null, is_primary: false, phone: null }]),
      auditLogs: vi.fn(async () => [{ action: 'login.success', created_at: '2026-12-01T10:00:00Z', actor_user_id: null, entity_type: null, entity_id: null, request_id: null }]),
      createPairingCode: vi.fn(async () => ({ id: 'x', code: 'ABCD-EFGH', expires_at: '2026-12-01T10:15:00Z' })),
      revokeCaregiver: revoke,
    });
    renderAt('/patients/p1', api);
    await userEvent.click(await screen.findByRole('button', { name: 'Create a pairing code' }));
    expect(await screen.findByText('ABCD-EFGH')).toBeInTheDocument();
    const row = (await screen.findByText('Sita')).closest('tr')!;
    await userEvent.click(within(row).getByRole('button', { name: 'Remove access' }));
    expect(revoke).not.toHaveBeenCalled();
    await userEvent.click(within(row).getByRole('button', { name: 'Yes, remove' }));
    await waitFor(() => expect(revoke).toHaveBeenCalledWith('p1', 'c2'));
    expect(screen.getByText('login.success')).toBeInTheDocument();
  });
});

describe('data export and erasure', () => {
  const overviewApi = (extra: Record<string, unknown> = {}) => patientApi({ listCaregivers: vi.fn(async () => []), auditLogs: vi.fn(async () => []), ...extra });

  it('downloads the export as a file', async () => {
    const exportPatient = vi.fn(async () => ({ patient: { preferred_name: 'Asha' } }));
    const create = vi.fn(() => 'blob:x');
    const revoke = vi.fn();
    Object.assign(URL, { createObjectURL: create, revokeObjectURL: revoke });
    vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(() => undefined);
    renderAt('/patients/p1', overviewApi({ exportPatient }));
    await userEvent.click(await screen.findByRole('button', { name: 'Download all data' }));
    await waitFor(() => expect(exportPatient).toHaveBeenCalledWith('p1'));
    expect(create).toHaveBeenCalledTimes(1);
    expect(await screen.findByRole('status')).toHaveTextContent(/downloaded/i);
  });

  it('erasing stays disabled until the exact name is typed, then erases and returns to the patient list', async () => {
    const erasePatient = vi.fn(async () => ({ erased: true, not_erased: [] }));
    renderAt('/patients/p1', overviewApi({ erasePatient, listPatients: vi.fn(async () => []) }));
    const button = await screen.findByRole('button', { name: 'Erase all data permanently' });
    expect(button).toBeDisabled();
    await userEvent.type(screen.getByLabelText(/Type "Asha" to confirm/), 'asha');
    expect(button).toBeDisabled();
    await userEvent.clear(screen.getByLabelText(/Type "Asha" to confirm/));
    await userEvent.type(screen.getByLabelText(/Type "Asha" to confirm/), 'Asha');
    expect(button).toBeEnabled();
    await userEvent.click(button);
    await waitFor(() => expect(erasePatient).toHaveBeenCalledWith('p1', 'Asha'));
    expect(await screen.findByRole('heading', { name: 'My patients' })).toBeInTheDocument();
  });

  it('shows the server refusal when the caregiver is not allowed to erase', async () => {
    const erasePatient = vi.fn(async () => { throw new ApiError(403, 'forbidden', 'Only the patient or their main caregiver can erase their data'); });
    renderAt('/patients/p1', overviewApi({ erasePatient }));
    await userEvent.type(await screen.findByLabelText(/Type "Asha" to confirm/), 'Asha');
    await userEvent.click(screen.getByRole('button', { name: 'Erase all data permanently' }));
    expect((await screen.findAllByRole('alert'))[0]).toBeInTheDocument();
  });
});

describe('activity and progress', () => {
  it('lists game sessions and filters by game through the API', async () => {
    const listSessions = vi.fn(async () => [{ id: 's1', game_code: 'memory_matching', difficulty: 2, started_at: '2026-12-01T09:00:00Z', ended_at: null, status: 'completed', result: { score: 70, accuracy: 0.7, avg_response_ms: 1500, error_count: 2, completed: true } }]);
    renderAt('/patients/p1/activity', patientApi({ listSessions }));
    expect(await screen.findByText('70%')).toBeInTheDocument();
    expect(screen.getByText('1.5 s')).toBeInTheDocument();
    await userEvent.selectOptions(screen.getByLabelText('Game'), 'orientation');
    await waitFor(() => expect(listSessions).toHaveBeenLastCalledWith('p1', 'orientation', 200));
  });

  it('shows the summary numbers, the disclaimer and a data table for the weekly chart', async () => {
    const summary = vi.fn(async (_id: string, days: number) => ({
      period: { from: '2026-11-01', to: '2026-12-01', days }, overall: { sessions: 12, avg_score: 70, avg_accuracy: 0.8, avg_response_ms: 2000 }, active_days: 9,
      per_game: [{ game_code: 'orientation', sessions: 12, avg_score: 70, avg_accuracy: 0.8, avg_response_ms: 2000 }],
      weekly: [{ week_start: '2026-11-23', sessions: 7, avg_score: 70, avg_accuracy: 0.8, avg_response_ms: 2000 }], disclaimer: 'Activity summary only. This is not a diagnosis.',
    }));
    renderAt('/patients/p1/progress', patientApi({ summary, progress: vi.fn(async () => [{ date: '2026-12-01', game_code: 'orientation', sessions: 1, avg_score: 70, avg_accuracy: 0.8, avg_response_ms: 2000 }]) }));
    const stats = await screen.findByLabelText('Summary');
    expect(within(stats).getByText('12')).toBeInTheDocument();
    expect(within(stats).getByText('80%')).toBeInTheDocument();
    expect(screen.getByText(/not a diagnosis/i)).toBeInTheDocument();
    expect(screen.getByRole('table', { name: 'Weekly summary' })).toBeInTheDocument();
    expect(screen.getByRole('table', { name: 'Per game summary' })).toHaveTextContent('Today and Around Me');
    await userEvent.click(screen.getByRole('button', { name: 'Last 90 days' }));
    await waitFor(() => expect(summary).toHaveBeenLastCalledWith('p1', 90));
  });

  it('says so when there is nothing to show', async () => {
    const summary = vi.fn(async () => ({ period: { from: 'a', to: 'b', days: 30 }, overall: { sessions: 0, avg_score: null, avg_accuracy: null, avg_response_ms: null }, active_days: 0, per_game: [], weekly: [], disclaimer: 'x' }));
    renderAt('/patients/p1/progress', patientApi({ summary, progress: vi.fn(async () => []) }));
    expect((await screen.findAllByText('No games in this period.')).length).toBeGreaterThan(0);
  });
});

describe('reminders', () => {
  const existing: Reminder = { id: 'r1', kind: 'medicine', title: 'Morning tablet', notes: null, scheduled_at: '2030-01-01T02:30:00Z', recurrence_rule: 'FREQ=DAILY', is_active: true, updated_at: '2026-12-01T00:00:00Z' };

  it('creates a reminder with the time converted to an exact instant and the repeat rule', async () => {
    const createReminder = vi.fn(async () => existing);
    renderAt('/patients/p1/reminders', patientApi({ listReminders: vi.fn(async () => []), createReminder }));
    await userEvent.click(await screen.findByRole('button', { name: 'Add a reminder' }));
    await userEvent.type(screen.getByLabelText('What is it for?'), 'Lunch');
    await userEvent.selectOptions(screen.getByLabelText('Type'), 'meal');
    await userEvent.selectOptions(screen.getByLabelText('Repeat'), 'FREQ=DAILY');
    const when = screen.getByLabelText(/Date and time/);
    await userEvent.type(when, '2030-01-01T13:00');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(createReminder).toHaveBeenCalledTimes(1));
    const body = (createReminder.mock.calls[0] as unknown[])[1] as Record<string, unknown>;
    expect(body).toMatchObject({ kind: 'meal', title: 'Lunch', recurrence_rule: 'FREQ=DAILY', is_active: true, notes: null });
    expect(body.scheduled_at).toBe(new Date('2030-01-01T13:00').toISOString());
  });

  it('validates the form', async () => {
    const createReminder = vi.fn();
    renderAt('/patients/p1/reminders', patientApi({ listReminders: vi.fn(async () => []), createReminder }));
    await userEvent.click(await screen.findByRole('button', { name: 'Add a reminder' }));
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(/what the reminder is for/i);
    expect(createReminder).not.toHaveBeenCalled();
  });

  it('deleting needs a second click, and editing sends a PUT', async () => {
    const del = vi.fn(async () => undefined);
    const update = vi.fn(async () => existing);
    renderAt('/patients/p1/reminders', patientApi({ listReminders: vi.fn(async () => [existing]), deleteReminder: del, updateReminder: update }));
    expect(await screen.findByText('Morning tablet')).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: 'Delete' }));
    expect(del).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole('button', { name: 'Cancel' }));
    expect(del).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole('button', { name: 'Edit' }));
    await userEvent.clear(screen.getByLabelText('What is it for?'));
    await userEvent.type(screen.getByLabelText('What is it for?'), 'Evening tablet');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(update).toHaveBeenCalledWith('p1', 'r1', expect.objectContaining({ title: 'Evening tablet' })));
    await userEvent.click(screen.getByRole('button', { name: 'Delete' }));
    await userEvent.click(screen.getByRole('button', { name: 'Yes, delete' }));
    await waitFor(() => expect(del).toHaveBeenCalledWith('p1', 'r1'));
  });
});

describe('family, memories, alerts, consent, language', () => {
  it('adds a family member', async () => {
    const createFamily = vi.fn(async () => ({}));
    renderAt('/patients/p1/memories', patientApi({ listFamily: vi.fn(async () => []), listMemories: vi.fn(async () => []), createFamily }));
    await userEvent.click(await screen.findByRole('button', { name: 'Add a person' }));
    await userEvent.type(screen.getByLabelText('Name'), 'Ravi');
    await userEvent.type(screen.getByLabelText(/Who are they/), 'Son');
    await userEvent.click(within(screen.getByRole('form', { name: 'Family member form' })).getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(createFamily).toHaveBeenCalledWith('p1', { name: 'Ravi', relationship_label: 'Son', description: null }));
  });

  it('shows an emergency banner for unread emergencies and lets a caregiver mark an alert as read', async () => {
    const note = { id: 'n1', patient_id: 'p1', kind: 'emergency', severity: 'emergency', title: 'Emergency alert from Asha', body: 'I fell', read_at: null, created_at: '2026-12-01T10:00:00Z' };
    const markRead = vi.fn(async () => ({ ...note, read_at: 'now' }));
    renderAt('/alerts', fakeApi({ notifications: vi.fn(async () => [note]), markRead }));
    const banner = await screen.findAllByRole('alert');
    expect(banner[0]).toHaveTextContent('Emergency alert from Asha');
    expect(banner[0]).toHaveTextContent(/112/);
    await userEvent.click(await screen.findByRole('button', { name: 'Mark as read' }));
    await waitFor(() => expect(markRead).toHaveBeenCalledWith('n1'));
  });

  it('consent: withdrawing sharing needs confirmation; recording an agreement calls the API', async () => {
    const recordConsent = vi.fn(async () => ({}));
    const getConsents = vi.fn(async () => ({ current: [{ purpose: 'caregiver_sharing', granted: true, policy_version: 'v1', recorded_at: '2026-12-01T10:00:00Z' }], history: [] }));
    renderAt('/patients/p1/consent', patientApi({ getConsents, recordConsent }));
    expect(await screen.findByTestId('status-caregiver_sharing')).toHaveTextContent('Agreed');
    expect(screen.getByTestId('status-analytics')).toHaveTextContent('Not recorded');
    await userEvent.click(screen.getByRole('button', { name: 'Withdraw' }));
    expect(recordConsent).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole('button', { name: 'Yes, stop sharing' }));
    await waitFor(() => expect(recordConsent).toHaveBeenCalledWith('p1', 'caregiver_sharing', false));
    await userEvent.click(screen.getByRole('button', { name: /Record agreement: Activity summaries/ }));
    await waitFor(() => expect(recordConsent).toHaveBeenCalledWith('p1', 'analytics', true));
  });

  it('language settings only offer interface languages that are in progress or tested, and never a speech language', async () => {
    const put = vi.fn(async () => ({}));
    const languages = vi.fn(async () => [
      { code: 'en', name: 'English', interface_translation: 'in_progress', speech_recognition: 'planned', speech_synthesis: 'planned' },
      { code: 'hi', name: 'Hindi', interface_translation: 'in_progress', speech_recognition: 'planned', speech_synthesis: 'planned' },
      { code: 'lus', name: 'Mizo', interface_translation: 'registry_only', speech_recognition: 'registry_only', speech_synthesis: 'registry_only' },
    ]);
    renderAt('/patients/p1/settings', patientApi({ languages, getLanguagePref: vi.fn(async () => ({ interface_language: 'en', speech_recognition_language: null, tts_language: null, font_scale: 1, high_contrast: false, updated_at: 'x' })), putLanguagePref: put }));
    const select = await screen.findByLabelText('Screen language');
    expect(within(select).getAllByRole('option').map((o) => o.textContent)).toEqual(['English', 'Hindi']);
    await userEvent.selectOptions(select, 'hi');
    await userEvent.click(screen.getByRole('button', { name: 'Save' }));
    await waitFor(() => expect(put).toHaveBeenCalledWith('p1', { interface_language: 'hi', speech_recognition_language: null, tts_language: null, font_scale: 1, high_contrast: false }));
    expect(screen.getByRole('table', { name: 'Language support' })).toHaveTextContent('Not started');
  });
});

describe('language settings loading', () => {
  it('Save stays disabled until the current preferences have loaded (so defaults cannot overwrite them)', async () => {
    let release: (v: unknown) => void = () => undefined;
    const pref = new Promise((r) => { release = r; });
    const languages = vi.fn(async () => [{ code: 'en', name: 'English', interface_translation: 'in_progress', speech_recognition: 'planned', speech_synthesis: 'planned' }]);
    renderAt('/patients/p1/settings', patientApi({ languages, getLanguagePref: vi.fn(() => pref), putLanguagePref: vi.fn() }));
    const save = await screen.findByRole('button', { name: 'Save' });
    expect(save).toBeDisabled();
    release({ interface_language: 'en', speech_recognition_language: null, tts_language: null, font_scale: 1.4, high_contrast: true, updated_at: 'x' });
    await waitFor(() => expect(screen.getByRole('button', { name: 'Save' })).toBeEnabled());
    expect(screen.getByLabelText(/Text size/)).toHaveValue(1.4);
  });
});

describe('assessments and clinician report', () => {
  const assessment = (over: Partial<Assessment> = {}): Assessment => ({
    id: 'a1', method: 'baseline_v1', created_at: '2026-12-01T10:00:00Z', period_start: '2026-11-18', period_end: '2026-12-01', level: 'some_change_noted',
    summary: 'One sustained change was noted (right answers). This describes the games only and does not say why. If you are worried about memory or thinking, please speak to a doctor.',
    indicators: [{ key: 'accuracy', title: 'Right answers', status: 'unfavourable_change', flagged: true, value: -18.5, unit: 'percentage points', threshold: 10, persistent: true, sessions_used: 12, message: 'Right answers were about 19 points lower than usual.' }],
    data_quality: {}, caveats: ['Results depend on mood, tiredness and illness.'], thresholds: { accuracy_drop_pp: 10 }, is_diagnostic: false,
    disclaimer: 'This is an activity summary, not a diagnosis.', clinician_review_status: 'not_requested', review_requested_at: null, reviewed_at: null, reviewed_by_name: null, review_note: null, ...over,
  });

  it('runs an assessment and shows level, numbers, caveats and the disclaimer; wording is not diagnostic', async () => {
    const run = vi.fn(async () => assessment());
    const list = vi.fn().mockResolvedValueOnce([]).mockResolvedValue([assessment()]);
    renderAt('/patients/p1/reports', patientApi({ listAssessments: list, runAssessment: run }));
    await userEvent.click(await screen.findByRole('button', { name: 'Run an activity assessment' }));
    expect(await screen.findByTestId('level')).toHaveTextContent('One sustained change noted');
    expect(screen.getByRole('table', { name: 'Indicators' })).toHaveTextContent('-18.5 points');
    expect(screen.getByText(/not a diagnosis/, { selector: '.notice[role="note"]:not(:first-of-type)' })).toBeInTheDocument();
    const text = document.body.textContent!.toLowerCase();
    for (const w of ['dementia', 'alzheimer', 'decline', 'deteriorat', 'impair']) expect(text).not.toContain(w);
  });

  it('explains what to do when the patient has not consented to activity summaries', async () => {
    const run = vi.fn(async () => { throw new ApiError(403, 'consent_required', 'The patient has not consented'); });
    renderAt('/patients/p1/reports', patientApi({ listAssessments: vi.fn(async () => []), runAssessment: run }));
    await userEvent.click(await screen.findByRole('button', { name: 'Run an activity assessment' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(/not agreed to activity summaries/i);
  });

  it('review workflow: request, then record (with the unverified-name warning)', async () => {
    const request = vi.fn(async () => assessment({ clinician_review_status: 'pending' }));
    const record = vi.fn(async () => assessment({ clinician_review_status: 'reviewed' }));
    const list = vi.fn().mockResolvedValueOnce([assessment()]).mockResolvedValue([assessment({ clinician_review_status: 'pending', review_requested_at: '2026-12-01T11:00:00Z' })]);
    renderAt('/patients/p1/reports', patientApi({ listAssessments: list, requestReview: request, recordReview: record }));
    await userEvent.click(await screen.findByRole('button', { name: /^\d|Dec|2026/ }));
    await userEvent.click(await screen.findByRole('button', { name: 'Mark as needing clinician review' }));
    await waitFor(() => expect(request).toHaveBeenCalled());
    expect(await screen.findByText(/not verified/i)).toBeInTheDocument();
    await userEvent.type(screen.getByLabelText("Clinician's name"), 'Dr Rao');
    await userEvent.type(screen.getByLabelText('Their note'), 'Seen, routine follow-up');
    await userEvent.click(screen.getByRole('button', { name: 'Record the review' }));
    await waitFor(() => expect(record).toHaveBeenCalledWith('p1', 'a1', 'Dr Rao', 'Seen, routine follow-up'));
  });

  it('opens the clinician report with the weekly table, limitations and "not validated"', async () => {
    const report = { report_type: 'activity_summary_for_clinician', generated_at: '2026-12-01T10:00:00Z', patient: { preferred_name: 'Asha', birth_year: 1948 }, period: { recent_start: 'a', recent_end: 'b' },
      method: { name: 'baseline_v1', kind: 'transparent rule-based comparison, not machine learning', validated: false, thresholds: {} },
      result: { level: 'some_change_noted', summary: 'S', indicators: [], data_quality: {} },
      weekly_activity: [{ week_start: '2026-11-23', games_started: 6, games_finished: 5, days_played: 4, average_right_answers_percent: 72.5, median_answer_time_ms: 2100 }],
      how_to_read: ['Compares 14 days with 42 days.'], limitations: ['Not clinically validated.'], review: { status: 'not_requested', reviewed_by_self_reported: null, note: null, reviewed_at: null }, is_diagnostic: false, disclaimer: 'Not a diagnosis.' };
    renderAt('/patients/p1/reports', patientApi({ listAssessments: vi.fn(async () => [assessment()]), clinicianReport: vi.fn(async () => report) }));
    await userEvent.click(await screen.findByRole('button', { name: /Dec|2026|\d/ }));
    await userEvent.click(await screen.findByRole('button', { name: 'Open the clinician report' }));
    const art = await screen.findByRole('article', { name: 'Clinician report' });
    expect(art).toHaveTextContent('Clinically validated: no');
    expect(within(art).getByRole('table', { name: 'Weekly activity' })).toHaveTextContent('72.5%');
    expect(art).toHaveTextContent('Not clinically validated.');
  });
});

describe('session handling', () => {
  it('a 401 from the API signs the caregiver out', async () => {
    const { ApiClient } = await import('./api/client');
    const { render } = await import('@testing-library/react');
    const { MemoryRouter } = await import('react-router-dom');
    const { AuthProvider } = await import('./auth/AuthContext');
    const App = (await import('./App')).default;
    sessionStorage.setItem('ccp_session', JSON.stringify({ token: 'old', name: 'X', expiresAt: Date.now() + 3600_000 }));
    vi.stubGlobal('fetch', vi.fn(async () => new Response(JSON.stringify({ error: { code: 'invalid_token', message: 'Invalid or expired token' } }), { status: 401 })));
    render(<MemoryRouter initialEntries={['/patients']}><AuthProvider baseUrl="http://x"><App /></AuthProvider></MemoryRouter>);
    expect(await screen.findByRole('heading', { name: 'Sign in' })).toBeInTheDocument();
    expect(sessionStorage.getItem('ccp_session')).toBeNull();
    vi.unstubAllGlobals();
    expect(ApiClient).toBeDefined();
  });

  it('an expired saved session is ignored', () => {
    sessionStorage.setItem('ccp_session', JSON.stringify({ token: 'old', name: 'X', expiresAt: Date.now() - 1000 }));
    renderAt('/patients', fakeApi(), { signedIn: false });
    expect(screen.getByRole('heading', { name: 'Sign in' })).toBeInTheDocument();
  });
});
