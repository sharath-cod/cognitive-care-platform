export const GAME_NAMES: Record<string, string> = {
  memory_matching: 'Memory Matching',
  picture_recognition: 'Picture Recognition',
  pattern_recognition: 'Pattern Recognition',
  word_association: 'Word Association',
  number_sequence: 'Number Sequence',
  attention_training: 'Attention Training',
  orientation: 'Today and Around Me',
};
export const gameName = (code: string) => GAME_NAMES[code] ?? code;

export const pct = (v: number | null | undefined) => (v == null ? '-' : `${Math.round(v * 100)}%`);
export const secs = (ms: number | null | undefined) => (ms == null ? '-' : `${(ms / 1000).toFixed(1)} s`);
export const num = (v: number | null | undefined, d = 0) => (v == null ? '-' : v.toFixed(d));

export function fmtDateTime(iso: string | null | undefined): string {
  if (!iso) return '-';
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? '-' : d.toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' });
}
export function fmtDate(iso: string | null | undefined): string {
  if (!iso) return '-';
  const d = new Date(iso.length === 10 ? `${iso}T00:00:00` : iso);
  return Number.isNaN(d.getTime()) ? '-' : d.toLocaleDateString(undefined, { dateStyle: 'medium' });
}

/** <input type="datetime-local"> value (local time, no zone) -> ISO string with the correct instant (UTC). */
export function localInputToIso(value: string): string {
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) throw new Error('Invalid date');
  return d.toISOString();
}
/** ISO string -> value for <input type="datetime-local"> in the viewer's local time. */
export function isoToLocalInput(iso: string): string {
  const d = new Date(iso);
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
}

export const REPEAT_OPTIONS: Array<[string, string]> = [['', 'Does not repeat'], ['FREQ=DAILY', 'Every day'], ['FREQ=WEEKLY', 'Every week']];
export const KIND_OPTIONS: Array<[string, string]> = [['medicine', 'Medicine'], ['appointment', 'Appointment'], ['meal', 'Meal'], ['event', 'Important event'], ['custom', 'Other']];

export const PURPOSES: Array<{ key: string; title: string; text: string }> = [
  { key: 'caregiver_sharing', title: 'Share activity with caregivers', text: 'Lets caregivers see games, reminders and settings. If this is withdrawn, caregivers lose access to this patient and only the patient can restore it.' },
  { key: 'location_sharing', title: 'Share location in an emergency', text: 'Allows a one-time location to be sent with an emergency alert. The app does not track the patient.' },
  { key: 'face_recognition', title: 'Face recognition', text: 'Needed before any face can be added. Face recognition itself is not built yet.' },
  { key: 'data_sync', title: 'Back up data to the server', text: 'Lets the phone copy its data to the server.' },
  { key: 'analytics', title: 'Activity summaries (assessments)', text: 'Needed to run the non-diagnostic activity assessment.' },
];

export const LEVEL_TEXT: Record<string, string> = {
  not_enough_data: 'Not enough data yet',
  no_change_noted: 'No sustained change noted',
  some_change_noted: 'One sustained change noted',
  several_changes_noted: 'Several sustained changes noted',
};
