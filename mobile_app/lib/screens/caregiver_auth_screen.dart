import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';

class CaregiverAuthScreen extends StatefulWidget {
  const CaregiverAuthScreen({super.key});

  @override
  State<CaregiverAuthScreen> createState() => _CaregiverAuthScreenState();
}

class _CaregiverAuthScreenState extends State<CaregiverAuthScreen> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _name = TextEditingController();
  bool _register = false;
  String? _localError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  void _submit(AuthController auth) {
    final String email = _email.text.trim();
    if (!email.contains('@') || _password.text.isEmpty) {
      setState(() => _localError = 'Enter a valid email and password.');
      return;
    }
    if (_register && (_password.text.length < 10 || _name.text.trim().isEmpty)) {
      setState(() => _localError = 'Enter your name and a password of at least 10 characters.');
      return;
    }
    setState(() => _localError = null);
    if (_register) {
      auth.registerCaregiver(email, _password.text, _name.text);
    } else {
      auth.caregiverLogin(email, _password.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AuthController auth = context.watch<AuthController>();
    final String? error = _localError ?? auth.error;
    return Scaffold(
      appBar: AppBar(title: const Text('Caregiver setup')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: <Widget>[
            Text(
              'A caregiver sets up this phone once. This step needs internet.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 24),
            if (_register) ...<Widget>[
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Your name'),
                textCapitalization: TextCapitalization.words,
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email'),
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              decoration: InputDecoration(
                labelText: _register ? 'Password (at least 10 characters)' : 'Password',
              ),
              obscureText: true,
            ),
            const SizedBox(height: 16),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 18)),
              ),
            FilledButton(
              onPressed: auth.busy ? null : () => _submit(auth),
              child: auth.busy
                  ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3))
                  : Text(_register ? 'Create account' : 'Sign in'),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => setState(() {
                _register = !_register;
                _localError = null;
              }),
              child: Text(_register ? 'I already have an account' : 'Create a caregiver account'),
            ),
          ],
        ),
      ),
    );
  }
}
