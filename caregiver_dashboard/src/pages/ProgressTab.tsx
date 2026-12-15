import { useMemo, useState } from 'react';
import { useApi } from '../api/ApiContext';
import { Card, ErrorBox, Loading, Notice } from '../components/Common';
import { TrendChart, WeeklyBars } from '../components/Charts';
import { fmtDate, gameName, num, pct, secs } from '../format';
import { useAsync } from '../useAsync';
import { usePatient } from './PatientLayout';

export function ProgressTab() {
  const { patient } = usePatient();
  const api = useApi();
  const [days, setDays] = useState(30);
  const summary = useAsync(() => api.summary(patient.id, days), [api, patient.id, days]);
  const rows = useAsync(() => {
    const to = new Date();
    const from = new Date(Date.now() - days * 86400000);
    const d = (x: Date) => x.toISOString().slice(0, 10);
    return api.progress(patient.id, d(from), d(to));
  }, [api, patient.id, days]);

  const trend = useMemo(() => {
    const games = [...new Set((rows.data ?? []).map((r) => r.game_code))];
    const byDate = new Map<string, Record<string, number | string | null>>();
    for (const r of rows.data ?? []) {
      const row = byDate.get(r.date) ?? { date: r.date };
      row[r.game_code] = r.avg_accuracy == null ? null : Math.round(r.avg_accuracy * 100);
      byDate.set(r.date, row);
    }
    return { games, data: [...byDate.values()].sort((a, b) => String(a.date).localeCompare(String(b.date))) };
  }, [rows.data]);

  const s = summary.data;
  return (
    <div>
      <div className="range" role="group" aria-label="Period">
        {[7, 30, 90].map((d) => <button key={d} className={d === days ? 'btn primary' : 'btn'} aria-pressed={d === days} onClick={() => setDays(d)}>Last {d} days</button>)}
      </div>
      {summary.loading && !s && <Loading what="Loading progress" />}
      {summary.error && <ErrorBox error={summary.error} />}
      {s && (
        <>
          <div className="stats" aria-label="Summary">
            <div className="stat"><span>Games played</span><strong>{s.overall.sessions}</strong></div>
            <div className="stat"><span>Days played</span><strong>{s.active_days}</strong></div>
            <div className="stat"><span>Right answers</span><strong>{pct(s.overall.avg_accuracy)}</strong></div>
            <div className="stat"><span>Usual answer time</span><strong>{secs(s.overall.avg_response_ms)}</strong></div>
          </div>
          <Notice>{s.disclaimer}</Notice>
          <Card title="Games played each week">
            {s.weekly.length === 0 ? <p>No games in this period.</p> : (
              <>
                <WeeklyBars data={s.weekly} />
                <div className="scroll"><table aria-label="Weekly summary"><thead><tr><th>Week starting</th><th>Games</th><th>Right answers</th><th>Answer time</th></tr></thead>
                  <tbody>{s.weekly.map((w) => <tr key={w.week_start}><td>{fmtDate(w.week_start)}</td><td>{w.sessions}</td><td>{pct(w.avg_accuracy)}</td><td>{secs(w.avg_response_ms)}</td></tr>)}</tbody></table></div>
              </>
            )}
          </Card>
          <Card title="By game">
            {s.per_game.length === 0 ? <p>No games in this period.</p> : (
              <div className="scroll"><table aria-label="Per game summary"><thead><tr><th>Game</th><th>Games</th><th>Average score</th><th>Right answers</th><th>Answer time</th></tr></thead>
                <tbody>{s.per_game.map((g) => <tr key={g.game_code}><td>{gameName(g.game_code)}</td><td>{g.sessions}</td><td>{num(g.avg_score, 1)}</td><td>{pct(g.avg_accuracy)}</td><td>{secs(g.avg_response_ms)}</td></tr>)}</tbody></table></div>
            )}
          </Card>
        </>
      )}
      <Card title="Right answers over time">
        {rows.error && <ErrorBox error={rows.error} />}
        {rows.data && trend.data.length === 0 && <p>No games in this period.</p>}
        {trend.data.length > 0 && <TrendChart data={trend.data} xKey="date" percent series={trend.games.map((g) => ({ key: g, name: gameName(g) }))} />}
      </Card>
    </div>
  );
}
