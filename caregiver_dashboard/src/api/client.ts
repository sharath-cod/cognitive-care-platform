import type * as T from './types';

export class ApiError extends Error {
  constructor(public status: number, public code: string, message: string, public details?: unknown) {
    super(message);
    this.name = 'ApiError';
  }
}

type Query = Record<string, string | number | boolean | undefined | null>;

export class ApiClient {
  constructor(
    private baseUrl: string,
    private getToken: () => string | null,
    private onUnauthorized?: () => void,
  ) {}

  private async request<R>(method: string, path: string, body?: unknown, query?: Query, opts: { auth?: boolean } = {}): Promise<R> {
    const qs = query
      ? '?' + Object.entries(query).filter(([, v]) => v !== undefined && v !== null).map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(String(v))}`).join('&')
      : '';
    const headers: Record<string, string> = {};
    if (body !== undefined) headers['Content-Type'] = 'application/json';
    const token = this.getToken();
    if (token && opts.auth !== false) headers['Authorization'] = `Bearer ${token}`;

    let res: Response;
    try {
      res = await fetch(this.baseUrl + path + (qs === '?' ? '' : qs), { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
    } catch {
      throw new ApiError(0, 'network', 'Cannot reach the server. Check your connection and try again.');
    }
    if (res.status === 204) return undefined as R;
    const text = await res.text();
    let data: unknown = null;
    try { data = text ? JSON.parse(text) : null; } catch { data = null; }
    if (!res.ok) {
      const err = (data as { error?: { code?: string; message?: string; details?: unknown } } | null)?.error;
      if (res.status === 401 && opts.auth !== false) this.onUnauthorized?.();
      throw new ApiError(res.status, err?.code ?? `http_${res.status}`, err?.message ?? `Request failed (${res.status})`, err?.details);
    }
    return data as R;
  }

  // ---- auth
  login(email: string, password: string) { return this.request<T.TokenOut>('POST', '/auth/caregivers/login', { email, password }, undefined, { auth: false }); }
  register(email: string, password: string, display_name: string, phone?: string) {
    return this.request<T.TokenOut>('POST', '/auth/caregivers/register', { email, password, display_name, phone: phone || null }, undefined, { auth: false });
  }
  me() { return this.request<{ user_id: string; role: string; display_name: string }>('GET', '/auth/me'); }

  // ---- patients
  listPatients() { return this.request<T.Patient[]>('GET', '/patients'); }
  createPatient(b: { preferred_name: string; birth_year: number | null; pin: string; primary_language: string; caregiver_sharing_consent: boolean; policy_version: string }) {
    return this.request<T.Patient>('POST', '/patients', b);
  }
  getPatient(id: string) { return this.request<T.Patient>('GET', `/patients/${id}`); }
  updatePatient(id: string, b: Partial<Pick<T.Patient, 'preferred_name' | 'birth_year' | 'primary_language'>>) { return this.request<T.Patient>('PATCH', `/patients/${id}`, b); }
  resetPin(id: string, new_pin: string) { return this.request<void>('PUT', `/patients/${id}/pin`, { new_pin }); }
  listCaregivers(id: string) { return this.request<T.CaregiverLink[]>('GET', `/patients/${id}/caregivers`); }
  revokeCaregiver(id: string, caregiverId: string) { return this.request<void>('DELETE', `/patients/${id}/caregivers/${caregiverId}`); }
  createPairingCode(id: string) { return this.request<T.PairingCode>('POST', `/patients/${id}/pairing-codes`); }
  redeemCode(code: string) { return this.request<{ patient_id: string; preferred_name: string }>('POST', '/pairing/redeem', { code }); }
  exportPatient(id: string) { return this.request<Record<string, unknown>>('GET', `/patients/${id}/export`); }
  erasePatient(id: string, confirm_name: string) { return this.request<{ erased: boolean; not_erased: string[] }>('POST', `/patients/${id}/erase`, { confirm_name }); }
  auditLogs(id: string, limit = 30) { return this.request<T.AuditEntry[]>('GET', `/patients/${id}/audit-logs`, undefined, { limit }); }

  // ---- consent
  getConsents(id: string) { return this.request<T.ConsentState>('GET', `/patients/${id}/consents`); }
  recordConsent(id: string, purpose: string, granted: boolean, policy_version = 'v1') {
    return this.request<T.ConsentEntry>('POST', `/patients/${id}/consents`, { purpose, granted, policy_version });
  }

  // ---- activity
  listSessions(id: string, game_code?: string, limit = 100) { return this.request<T.GameSession[]>('GET', `/patients/${id}/game-sessions`, undefined, { game_code, limit }); }
  progress(id: string, from?: string, to?: string) { return this.request<T.ProgressRow[]>('GET', `/patients/${id}/progress`, undefined, { from, to }); }
  summary(id: string, days: number) { return this.request<T.Summary>('GET', `/patients/${id}/reports/summary`, undefined, { days }); }

  // ---- reminders, memories, family
  listReminders(id: string) { return this.request<T.Reminder[]>('GET', `/patients/${id}/reminders`); }
  createReminder(id: string, b: T.ReminderInput) { return this.request<T.Reminder>('POST', `/patients/${id}/reminders`, b); }
  updateReminder(id: string, rid: string, b: T.ReminderInput) { return this.request<T.Reminder>('PUT', `/patients/${id}/reminders/${rid}`, b); }
  deleteReminder(id: string, rid: string) { return this.request<void>('DELETE', `/patients/${id}/reminders/${rid}`); }
  listMemories(id: string) { return this.request<T.Memory[]>('GET', `/patients/${id}/memories`); }
  createMemory(id: string, b: T.MemoryInput) { return this.request<T.Memory>('POST', `/patients/${id}/memories`, b); }
  updateMemory(id: string, mid: string, b: T.MemoryInput) { return this.request<T.Memory>('PUT', `/patients/${id}/memories/${mid}`, b); }
  deleteMemory(id: string, mid: string) { return this.request<void>('DELETE', `/patients/${id}/memories/${mid}`); }
  listFamily(id: string) { return this.request<T.FamilyMember[]>('GET', `/patients/${id}/family-members`); }
  createFamily(id: string, b: T.FamilyInput) { return this.request<T.FamilyMember>('POST', `/patients/${id}/family-members`, b); }
  updateFamily(id: string, fid: string, b: T.FamilyInput) { return this.request<T.FamilyMember>('PUT', `/patients/${id}/family-members/${fid}`, b); }
  deleteFamily(id: string, fid: string) { return this.request<void>('DELETE', `/patients/${id}/family-members/${fid}`); }

  // ---- alerts
  notifications(unreadOnly = false, limit = 50) { return this.request<T.AppNotification[]>('GET', '/notifications', undefined, { unread_only: unreadOnly || undefined, limit }); }
  markRead(id: string) { return this.request<T.AppNotification>('POST', `/notifications/${id}/read`); }

  // ---- language
  languages() { return this.request<T.LanguageStatus[]>('GET', '/languages', undefined, undefined, { auth: false }); }
  getLanguagePref(id: string) { return this.request<T.LanguagePref>('GET', `/patients/${id}/language-preferences`); }
  putLanguagePref(id: string, b: Omit<T.LanguagePref, 'updated_at'>) { return this.request<T.LanguagePref>('PUT', `/patients/${id}/language-preferences`, b); }

  // ---- assessments (caregivers only)
  listAssessments(id: string) { return this.request<T.Assessment[]>('GET', `/patients/${id}/assessments`); }
  runAssessment(id: string, as_of?: string) { return this.request<T.Assessment>('POST', `/patients/${id}/assessments`, as_of ? { as_of } : {}); }
  requestReview(id: string, aid: string, note?: string) { return this.request<T.Assessment>('POST', `/patients/${id}/assessments/${aid}/request-review`, { note: note || null }); }
  recordReview(id: string, aid: string, reviewer_name: string, note: string) { return this.request<T.Assessment>('POST', `/patients/${id}/assessments/${aid}/review`, { reviewer_name, note }); }
  clinicianReport(id: string, aid: string) { return this.request<T.ClinicianReport>('GET', `/patients/${id}/assessments/${aid}/clinician-report`); }
}
