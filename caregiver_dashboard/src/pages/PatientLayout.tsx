import { NavLink, Outlet, useOutletContext, useParams } from 'react-router-dom';
import { useApi } from '../api/ApiContext';
import type { Patient } from '../api/types';
import { ErrorBox, Loading } from '../components/Common';
import { useAsync } from '../useAsync';

export interface PatientCtx { patient: Patient; reload: () => void }
export const usePatient = () => useOutletContext<PatientCtx>();

const TABS: Array<[string, string]> = [['', 'Overview'], ['activity', 'Game activity'], ['progress', 'Progress'], ['reminders', 'Reminders'], ['memories', 'Family & memories'], ['alerts', 'Alerts'], ['consent', 'Consent'], ['reports', 'Reports'], ['settings', 'Language']];

export function PatientLayout() {
  const { patientId = '' } = useParams();
  const api = useApi();
  const p = useAsync(() => api.getPatient(patientId), [api, patientId]);
  if (p.loading && !p.data) return <Loading what="Loading patient" />;
  if (p.error) return <ErrorBox error={p.error} />;
  if (!p.data) return null;
  return (
    <div>
      <h1>{p.data.preferred_name}</h1>
      <nav className="tabs" aria-label="Patient sections">
        {TABS.map(([to, label]) => <NavLink key={to} to={to} end={to === ''} className={({ isActive }) => (isActive ? 'tab active' : 'tab')}>{label}</NavLink>)}
      </nav>
      <Outlet context={{ patient: p.data, reload: p.reload } satisfies PatientCtx} />
    </div>
  );
}
