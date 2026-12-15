import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { BrowserRouter } from 'react-router-dom';
import App from './App';
import { AuthProvider } from './auth/AuthContext';
import './styles.css';

// /api is proxied to the backend by Vite (development) and by nginx (Docker), so the browser sees one origin.
const baseUrl = import.meta.env.VITE_API_BASE ?? '/api';

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <BrowserRouter>
      <AuthProvider baseUrl={baseUrl}>
        <App />
      </AuthProvider>
    </BrowserRouter>
  </StrictMode>,
);
