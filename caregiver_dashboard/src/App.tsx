import { Navigate, Route, Routes, useLocation } from 'react-router-dom';
import { useAuth } from './auth/AuthContext';
import { ActivityTab } from './pages/ActivityTab';
import { AlertsPage } from './pages/AlertsPage';
import { ConsentTab } from './pages/ConsentTab';
import { Layout } from './pages/Layout';
import { LoginPage } from './pages/LoginPage';
import { MemoriesTab } from './pages/MemoriesTab';
import { OverviewTab } from './pages/OverviewTab';
import { PatientAlertsTab } from './pages/PatientAlertsTab';
import { PatientLayout } from './pages/PatientLayout';
import { PatientsPage } from './pages/PatientsPage';
import { ProgressTab } from './pages/ProgressTab';
import { RemindersTab } from './pages/RemindersTab';
import { ReportsTab } from './pages/ReportsTab';
import { SettingsTab } from './pages/SettingsTab';

/** Every page except the login page needs a signed-in caregiver. Patient pages also need server-side access. */
function RequireAuth({ children }: { children: JSX.Element }) {
  const { token } = useAuth();
  const loc = useLocation();
  if (!token) return <Navigate to="/login" replace state={{ from: loc.pathname }} />;
  return children;
}

export default function App() {
  return (
    <Routes>
      <Route path="/login" element={<LoginPage />} />
      <Route element={<RequireAuth><Layout /></RequireAuth>}>
        <Route path="/" element={<Navigate to="/patients" replace />} />
        <Route path="/patients" element={<PatientsPage />} />
        <Route path="/alerts" element={<AlertsPage />} />
        <Route path="/patients/:patientId" element={<PatientLayout />}>
          <Route index element={<OverviewTab />} />
          <Route path="activity" element={<ActivityTab />} />
          <Route path="progress" element={<ProgressTab />} />
          <Route path="reminders" element={<RemindersTab />} />
          <Route path="memories" element={<MemoriesTab />} />
          <Route path="alerts" element={<PatientAlertsTab />} />
          <Route path="consent" element={<ConsentTab />} />
          <Route path="reports" element={<ReportsTab />} />
          <Route path="settings" element={<SettingsTab />} />
        </Route>
        <Route path="*" element={<p>Page not found.</p>} />
      </Route>
    </Routes>
  );
}
