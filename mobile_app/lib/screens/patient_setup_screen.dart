import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';

class PatientSetupScreen extends StatelessWidget {
  const PatientSetupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final AuthController auth = context.watch<AuthController>();
    return Scaffold(
      appBar: AppBar(title: const Text('Who will use this phone?')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: <Widget>[
            if (auth.patients.isEmpty)
              const Text('No patients yet. Add the first one below.', style: TextStyle(fontSize: 20)),
            for (final Map<String, dynamic> p in auth.patients)
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: const Icon(Icons.person, size: 40),
                  title: Text(p['preferred_name'] as String, style: const TextStyle(fontSize: 22)),
                  subtitle: const Text('Use this phone for this person'),
                  onTap: () => auth.selectPatient(p),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (BuildContext _) => ChangeNotifierProvider<AuthController>.value(
                  value: auth,
                  child: const _NewPatientDialog(),
                ),
              ),
              icon: const Icon(Icons.add),
              label: const Text('Add a new patient'),
            ),
            if (auth.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(auth.error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 18)),
              ),
          ],
        ),
      ),
    );
  }
}

class _NewPatientDialog extends StatefulWidget {
  const _NewPatientDialog();

  @override
  State<_NewPatientDialog> createState() => _NewPatientDialogState();
}

class _NewPatientDialogState extends State<_NewPatientDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _pin = TextEditingController();
  bool _consent = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Enter a name.');
      return;
    }
    if (!RegExp(r'^\d{4,6}$').hasMatch(_pin.text)) {
      setState(() => _error = 'The PIN must be 4 to 6 digits.');
      return;
    }
    if (!_consent) {
      setState(() => _error = 'Consent is needed to create a profile.');
      return;
    }
    final AuthController auth = context.read<AuthController>();
    final NavigatorState nav = Navigator.of(context);
    await auth.createPatient(_name.text, _pin.text, _consent);
    if (auth.error == null) {
      nav.pop();
    } else {
      setState(() => _error = auth.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool busy = context.watch<AuthController>().busy;
    return AlertDialog(
      title: const Text('New patient'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name'),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pin,
              decoration: const InputDecoration(labelText: 'PIN (4 to 6 digits)'),
              keyboardType: TextInputType.number,
              obscureText: true,
              maxLength: 6,
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _consent,
              onChanged: (bool? v) => setState(() => _consent = v ?? false),
              title: const Text(
                'The patient agrees that their caregiver(s) can see their activity and settings.',
              ),
            ),
            if (_error != null)
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 16)),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
