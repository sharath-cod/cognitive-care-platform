import { useState, type FormEvent } from 'react';
import { Navigate } from 'react-router-dom';
import { useAuth } from '../auth/AuthContext';
import { Field, msg } from '../components/Common';

export function LoginPage() {
  const auth = useAuth();
  const [mode, setMode] = useState<'login' | 'register'>('login');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [name, setName] = useState('');
  const [phone, setPhone] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  if (auth.token) return <Navigate to="/patients" replace />;

  async function submit(e: FormEvent) {
    e.preventDefault();
    setError(null);
    if (!/^\S+@\S+\.\S+$/.test(email)) return setError('Enter a valid email address.');
    if (!password) return setError('Enter your password.');
    if (mode === 'register') {
      if (!name.trim()) return setError('Enter your name.');
      if (password.length < 10) return setError('Choose a password of at least 10 characters.');
    }
    setBusy(true);
    try {
      if (mode === 'login') await auth.login(email.trim(), password);
      else await auth.register(email.trim(), password, name.trim(), phone.trim() || undefined);
    } catch (err) {
      setError(msg(err));
    } finally {
      setBusy(false);
    }
  }

  return (
    <main className="login">
      <h1>Cognitive Care</h1>
      <p className="muted">Caregiver dashboard. A supportive tool for daily routines. It does not diagnose or treat any condition.</p>
      <form onSubmit={submit} className="card" aria-label={mode === 'login' ? 'Sign in' : 'Create account'} noValidate>
        <h2>{mode === 'login' ? 'Sign in' : 'Create a caregiver account'}</h2>
        {mode === 'register' && <Field label="Your name"><input value={name} onChange={(e) => setName(e.target.value)} autoComplete="name" /></Field>}
        <Field label="Email"><input type="email" value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="email" /></Field>
        <Field label="Password" hint={mode === 'register' ? 'At least 10 characters' : undefined}>
          <input type="password" value={password} onChange={(e) => setPassword(e.target.value)} autoComplete={mode === 'login' ? 'current-password' : 'new-password'} />
        </Field>
        {mode === 'register' && <Field label="Phone (shown to the patient so they can call you)"><input value={phone} onChange={(e) => setPhone(e.target.value)} autoComplete="tel" /></Field>}
        {error && <p role="alert" className="error">{error}</p>}
        <button className="btn primary" type="submit" disabled={busy}>{busy ? 'Please wait...' : mode === 'login' ? 'Sign in' : 'Create account'}</button>
        <button type="button" className="link" onClick={() => { setMode(mode === 'login' ? 'register' : 'login'); setError(null); }}>
          {mode === 'login' ? 'Create a caregiver account' : 'I already have an account'}
        </button>
      </form>
    </main>
  );
}
