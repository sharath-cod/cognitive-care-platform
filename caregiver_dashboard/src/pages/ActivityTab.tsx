import { useState } from 'react';
import { useApi } from '../api/ApiContext';
import { ErrorBox, Loading } from '../components/Common';
import { GAME_NAMES, fmtDateTime, gameName, num, pct, secs } from '../format';
import { useAsync } from '../useAsync';
import { usePatient } from './PatientLayout';

export function ActivityTab() {
  const { patient } = usePatient();
  const api = useApi();
  const [game, setGame] = useState('');
  const s = useAsync(() => api.listSessions(patient.id, game || undefined, 200), [api, patient.id, game]);
  return (
    <div>
      <label className="field inline"><span>Game</span>
        <select value={game} onChange={(e) => setGame(e.target.value)}>
          <option value="">All games</option>
          {Object.entries(GAME_NAMES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
        </select>
      </label>
      {s.loading && !s.data && <Loading what="Loading games" />}
      {s.error && <ErrorBox error={s.error} />}
      {s.data && s.data.length === 0 && <p>No games played yet.</p>}
      {s.data && s.data.length > 0 && (
        <div className="scroll">
          <table aria-label="Game sessions">
            <thead><tr><th>Started</th><th>Game</th><th>Level</th><th>Status</th><th>Score</th><th>Right answers</th><th>Answer time</th><th>Errors</th></tr></thead>
            <tbody>
              {s.data.map((x) => (
                <tr key={x.id}>
                  <td>{fmtDateTime(x.started_at)}</td><td>{gameName(x.game_code)}</td><td>{x.difficulty}</td><td>{x.status === 'completed' ? 'Finished' : x.status === 'abandoned' ? 'Stopped early' : 'In progress'}</td>
                  <td>{num(x.result?.score)}</td><td>{pct(x.result?.accuracy)}</td><td>{secs(x.result?.avg_response_ms)}</td><td>{num(x.result?.error_count)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <p className="muted">Scores describe how a game went on one day. They are not a medical test.</p>
    </div>
  );
}
