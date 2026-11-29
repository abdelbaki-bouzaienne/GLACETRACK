import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/client.dart';
import '../db/local_store.dart';
import '../sync/sync_engine.dart';
import 'home_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.api, required this.prefs});

  final ApiClient api;
  final SharedPreferences prefs;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _idCtrl = TextEditingController(text: 'resp.rgtun01');
  final _pwCtrl = TextEditingController(text: 'gros123');
  String? _error;
  bool _loading = false;

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.api.login(_idCtrl.text.trim(), _pwCtrl.text);
      if (!mounted) return;
      final store = LocalStore();
      final sync = SyncEngine(api: widget.api, store: store, prefs: widget.prefs);
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => HomeScreen(
            api: widget.api,
            store: store,
            sync: sync,
            prefs: widget.prefs,
          ),
        ),
      );
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 48),
              Text(
                'GLACETRACK',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF0A4F59),
                    ),
              ),
              const SizedBox(height: 8),
              const Text('Terrain offline — inventaire & visites'),
              const SizedBox(height: 32),
              TextField(
                controller: _idCtrl,
                decoration: const InputDecoration(labelText: 'Identifiant'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pwCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Mot de passe'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _loading ? null : _submit,
                child: Text(_loading ? 'Connexion…' : 'Se connecter'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
