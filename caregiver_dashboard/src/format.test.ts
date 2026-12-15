import { describe, expect, it } from 'vitest';
import { LEVEL_TEXT, PURPOSES, fmtDate, gameName, isoToLocalInput, localInputToIso, num, pct, secs } from './format';

describe('format', () => {
  it('formats numbers, percentages and times, with a dash for missing values', () => {
    expect(pct(0.756)).toBe('76%');
    expect(pct(null)).toBe('-');
    expect(secs(1500)).toBe('1.5 s');
    expect(secs(undefined)).toBe('-');
    expect(num(70, 1)).toBe('70.0');
    expect(num(null)).toBe('-');
  });

  it('names games and falls back to the code', () => {
    expect(gameName('number_sequence')).toBe('Number Sequence');
    expect(gameName('new_game')).toBe('new_game');
  });

  it('datetime-local round trips to the same instant', () => {
    const iso = localInputToIso('2030-01-01T08:30');
    expect(iso.endsWith('Z')).toBe(true);
    expect(new Date(iso).getTime()).toBe(new Date('2030-01-01T08:30').getTime());
    expect(isoToLocalInput(iso)).toBe('2030-01-01T08:30');
    expect(() => localInputToIso('not a date')).toThrow();
  });

  it('formats date-only strings without shifting the day', () => {
    expect(fmtDate('2026-12-03')).toContain('3');
    expect(fmtDate(null)).toBe('-');
  });

  it('has text for every assessment level and every consent purpose', () => {
    for (const l of ['not_enough_data', 'no_change_noted', 'some_change_noted', 'several_changes_noted']) expect(LEVEL_TEXT[l]).toBeTruthy();
    expect(PURPOSES.map((p) => p.key)).toEqual(['caregiver_sharing', 'location_sharing', 'face_recognition', 'data_sync', 'analytics']);
  });

  it('level wording never names a condition', () => {
    for (const t of Object.values(LEVEL_TEXT)) expect(t.toLowerCase()).not.toMatch(/dementia|alzheimer|decline|diagnos|risk/);
  });
});
