import { AlertsList } from './AlertsPage';
import { usePatient } from './PatientLayout';

export function PatientAlertsTab() {
  const { patient } = usePatient();
  return <AlertsList patientId={patient.id} />;
}
