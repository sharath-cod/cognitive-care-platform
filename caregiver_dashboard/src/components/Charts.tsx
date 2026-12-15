import { CartesianGrid, Legend, Line, LineChart, ResponsiveContainer, Tooltip, XAxis, YAxis, Bar, BarChart } from 'recharts';

const COLORS = ['#00796b', '#1565c0', '#e65100', '#6a1b9a', '#2e7d32', '#ad1457', '#455a64'];

/** Charts always come with the same numbers in a table underneath (accessibility + easy checking). */
export function TrendChart({ data, xKey, series, percent }: { data: Array<Record<string, number | string | null>>; xKey: string; series: Array<{ key: string; name: string }>; percent?: boolean }) {
  return (
    <div>
      <div className="chart" aria-hidden="true">
        <ResponsiveContainer width="100%" height={260}>
          <LineChart data={data}>
            <CartesianGrid strokeDasharray="3 3" />
            <XAxis dataKey={xKey} />
            <YAxis domain={percent ? [0, 100] : undefined} unit={percent ? '%' : undefined} />
            <Tooltip />
            <Legend />
            {series.map((s, i) => <Line key={s.key} type="monotone" dataKey={s.key} name={s.name} stroke={COLORS[i % COLORS.length]} connectNulls dot />)}
          </LineChart>
        </ResponsiveContainer>
      </div>
      <details>
        <summary>Show the numbers</summary>
        <div className="scroll">
          <table>
            <thead><tr><th>{xKey}</th>{series.map((s) => <th key={s.key}>{s.name}</th>)}</tr></thead>
            <tbody>{data.map((row, i) => <tr key={i}><td>{String(row[xKey])}</td>{series.map((s) => <td key={s.key}>{row[s.key] ?? '-'}</td>)}</tr>)}</tbody>
          </table>
        </div>
      </details>
    </div>
  );
}

export function WeeklyBars({ data }: { data: Array<{ week_start: string; sessions: number }> }) {
  return (
    <div className="chart" aria-hidden="true">
      <ResponsiveContainer width="100%" height={220}>
        <BarChart data={data}>
          <CartesianGrid strokeDasharray="3 3" />
          <XAxis dataKey="week_start" />
          <YAxis allowDecimals={false} />
          <Tooltip />
          <Bar dataKey="sessions" name="Games played" fill="#00796b" />
        </BarChart>
      </ResponsiveContainer>
    </div>
  );
}
