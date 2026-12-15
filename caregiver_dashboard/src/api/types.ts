export interface TokenOut { access_token: string; token_type: string; expires_in: number; role: string; user_id: string; patient_id?: string | null; caregiver_id?: string | null }
export interface Patient { id: string; preferred_name: string; birth_year: number | null; primary_language: string }
export interface CaregiverLink { caregiver_id: string; display_name: string; relationship_label: string | null; is_primary: boolean; phone: string | null }
export interface PairingCode { id: string; code: string; expires_at: string }
export interface Reminder { id: string; kind: string; title: string; notes: string | null; scheduled_at: string; recurrence_rule: string | null; is_active: boolean; updated_at: string }
export interface ReminderInput { kind: string; title: string; notes: string | null; scheduled_at: string; recurrence_rule: string | null; is_active: boolean }
export interface Memory { id: string; title: string; description: string | null; media_uri: string | null; occurred_on: string | null; updated_at: string }
export interface MemoryInput { title: string; description: string | null; occurred_on: string | null; media_uri?: string | null }
export interface FamilyMember { id: string; name: string; relationship_label: string; description: string | null; photo_uri: string | null; face_consent_id: string | null; updated_at: string }
export interface FamilyInput { name: string; relationship_label: string; description: string | null }
export interface GameResult { score: number; accuracy: number; avg_response_ms: number | null; error_count: number; completed: boolean }
export interface GameSession { id: string; game_code: string; difficulty: number; started_at: string; ended_at: string | null; status: string; result: GameResult | null }
export interface ProgressRow { date: string; game_code: string; sessions: number; avg_score: number | null; avg_accuracy: number | null; avg_response_ms: number | null }
export interface Aggregate { sessions: number; avg_score: number | null; avg_accuracy: number | null; avg_response_ms: number | null }
export interface Summary {
  period: { from: string; to: string; days: number };
  overall: Aggregate;
  active_days: number;
  per_game: Array<Aggregate & { game_code: string }>;
  weekly: Array<Aggregate & { week_start: string }>;
  disclaimer: string;
}
export interface ConsentEntry { purpose: string; granted: boolean; policy_version: string; recorded_at: string }
export interface ConsentState { current: ConsentEntry[]; history: ConsentEntry[] }
export interface AppNotification { id: string; patient_id: string | null; kind: string; severity: string; title: string; body: string | null; read_at: string | null; created_at: string }
export interface Indicator { key: string; title: string; status: string; flagged: boolean; value: number | null; unit: string; threshold: number; persistent: boolean | null; sessions_used: number; message: string }
export interface Assessment {
  id: string; method: string; created_at: string; period_start: string; period_end: string; level: string; summary: string | null;
  indicators: Indicator[]; data_quality: Record<string, unknown>; caveats: string[]; thresholds: Record<string, number>;
  is_diagnostic: boolean; disclaimer: string; clinician_review_status: string; review_requested_at: string | null;
  reviewed_at: string | null; reviewed_by_name: string | null; review_note: string | null;
}
export interface ClinicianReport {
  report_type: string; generated_at: string; patient: { preferred_name: string; birth_year: number | null };
  period: { recent_start: string; recent_end: string }; method: { name: string; kind: string; validated: boolean; thresholds: Record<string, number> };
  result: { level: string; summary: string; indicators: Indicator[]; data_quality: Record<string, unknown> };
  weekly_activity: Array<{ week_start: string; games_started: number; games_finished: number; days_played: number; average_right_answers_percent: number | null; median_answer_time_ms: number | null }>;
  how_to_read: string[]; limitations: string[]; review: { status: string; reviewed_by_self_reported: string | null; note: string | null; reviewed_at: string | null };
  is_diagnostic: boolean; disclaimer: string;
}
export interface LanguageStatus { code: string; name: string; interface_translation: string; speech_recognition: string; speech_synthesis: string }
export interface LanguagePref { interface_language: string; speech_recognition_language: string | null; tts_language: string | null; font_scale: number; high_contrast: boolean; updated_at: string }
export interface AuditEntry { action: string; created_at: string; actor_user_id: string | null; entity_type: string | null; entity_id: string | null; request_id: string | null }
