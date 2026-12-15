import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../language/tr.dart';
import '../settings/settings_controller.dart';

/// Large number pad. Reusable and unit-testable on its own.
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.onSubmit, this.enabled = true});
  final void Function(String pin) onSubmit;
  final bool enabled;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';

  void _add(String d) {
    if (_pin.length < 6) setState(() => _pin += d);
  }

  void _back() {
    if (_pin.isNotEmpty) setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  void _submit() {
    if (_pin.length >= 4) {
      final String p = _pin;
      setState(() => _pin = '');
      widget.onSubmit(p);
    }
  }

  Widget _key(String label, VoidCallback? onTap, {Key? key}) {
    return Padding(
      padding: const EdgeInsets.all(6),
      child: SizedBox(
        width: 88,
        height: 72,
        child: OutlinedButton(
          key: key,
          onPressed: widget.enabled ? onTap : null,
          child: Text(label, style: const TextStyle(fontSize: 28)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          height: 40,
          child: Text('\u25CF ' * _pin.length, key: const Key('pin-dots'), style: const TextStyle(fontSize: 28)),
        ),
        for (final List<String> row in const <List<String>>[
          <String>['1', '2', '3'],
          <String>['4', '5', '6'],
          <String>['7', '8', '9'],
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[for (final String d in row) _key(d, () => _add(d), key: Key('pin-$d'))],
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _key('\u232B', _back, key: const Key('pin-back')),
            _key('0', () => _add('0'), key: const Key('pin-0')),
            _key('OK', _submit, key: const Key('pin-ok')),
          ],
        ),
      ],
    );
  }
}

class PinLoginScreen extends StatelessWidget {
  const PinLoginScreen({super.key});

  Future<void> _confirmReset(BuildContext context, AuthController auth) async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Caregiver setup'),
        content: const Text(
            'This switches the phone to caregiver setup. Data already saved on the phone is kept.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Continue')),
        ],
      ),
    );
    if (yes == true) await auth.resetDevice();
  }

  @override
  Widget build(BuildContext context) {
    final AuthController auth = context.watch<AuthController>();
    final String name = context.watch<SettingsController>().patientName ?? '';
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: <Widget>[
                Text(context.tr('pin.hello', args: <String, String>{'name': name}), style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 8),
                Text(context.tr('pin.enter'), style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                PinPad(enabled: !auth.busy, onSubmit: auth.patientLogin),
                if (auth.busy) const Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()),
                if (auth.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(auth.error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 18)),
                  ),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () => _confirmReset(context, auth),
                  child: Text(context.tr('pin.caregiver_setup')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
