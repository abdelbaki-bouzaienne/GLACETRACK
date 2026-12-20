import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/client.dart';
import '../app_version.dart';
import '../db/local_store.dart';
import '../login_memory.dart';
import '../net/offline.dart';
import '../sync/sync_engine.dart';
import '../theme/app_theme.dart';
import '../widgets/brand_logo.dart';
import 'shell_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.api, required this.prefs});

  final ApiClient api;
  final SharedPreferences prefs;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _idCtrl;
  late final TextEditingController _pwCtrl;
  late List<String> _historique;
  String? _error;
  bool _loading = false;
  bool _memoriser = true;
  String? _apiVersion;
  bool _apiUnreachable = false;

  @override
  void initState() {
    super.initState();
    final saved = lastLogin(widget.prefs);
    _historique = listIdentifiants(widget.prefs);
    _idCtrl = TextEditingController(text: saved?.identifiant ?? 'technicien');
    _pwCtrl = TextEditingController(text: saved?.motDePasse ?? 'tech123');
    _loadHealth();
  }

  Future<void> _loadHealth() async {
    try {
      final health = await widget.api.fetchHealth();
      if (!mounted) return;
      setState(() {
        _apiVersion = health['version']?.toString();
        _apiUnreachable = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _apiUnreachable = true);
    }
  }

  @override
  void dispose() {
    _idCtrl.dispose();
    _pwCtrl.dispose();
    super.dispose();
  }

  void _applyIdentifiant(String value) {
    setState(() {
      _idCtrl.text = value;
      _idCtrl.selection = TextSelection.collapsed(offset: value.length);
      final known = passwordFor(widget.prefs, value);
      if (known != null) _pwCtrl.text = known;
    });
  }

  Future<void> _oublierCompte() async {
    final id = _idCtrl.text.trim();
    if (id.isEmpty) return;
    await forgetIdentifiant(widget.prefs, id);
    setState(() {
      _historique = listIdentifiants(widget.prefs);
      _pwCtrl.clear();
    });
  }

  bool _motDePasseConnu(String id, String pw) {
    final known = passwordFor(widget.prefs, id);
    return known != null && known == pw;
  }

  Future<bool> _ouvrirHorsLigne(String id, String pw) async {
    if (!_motDePasseConnu(id, pw)) return false;
    // Session encore en prefs (app tuée sans déconnexion).
    var user = widget.prefs.getString('utilisateur');
    var token = widget.prefs.getString('access_token');
    if (user == null || user.isEmpty) {
      user = offlineUserJson(widget.prefs, id);
      if (user == null || user.isEmpty) return false;
      await widget.prefs.setString('utilisateur', user);
    }
    if (token == null || token.isEmpty) {
      await widget.prefs.setString('access_token', ApiClient.offlineToken);
    }
    return true;
  }

  void _ouvrirShell() {
    final store = LocalStore();
    final sync = SyncEngine(api: widget.api, store: store, prefs: widget.prefs);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ShellScreen(
          api: widget.api,
          store: store,
          sync: sync,
          prefs: widget.prefs,
        ),
      ),
    );
  }

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final id = _idCtrl.text.trim();
      final pw = _pwCtrl.text;
      try {
        await widget.api.login(id, pw);
      } catch (e) {
        if (isOfflineError(e) && await _ouvrirHorsLigne(id, pw)) {
          if (_memoriser) {
            await rememberLogin(widget.prefs, id, pw);
            _historique = listIdentifiants(widget.prefs);
          }
          if (!mounted) return;
          _ouvrirShell();
          return;
        }
        rethrow;
      }
      final rawUser = widget.prefs.getString('utilisateur');
      if (rawUser != null && rawUser.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawUser);
          if (decoded is Map) {
            await rememberOfflineUser(
              widget.prefs,
              id,
              Map<String, dynamic>.from(decoded),
            );
          }
        } catch (_) {}
      }
      if (_memoriser) {
        await rememberLogin(widget.prefs, id, pw);
        _historique = listIdentifiants(widget.prefs);
      }
      if (widget.prefs.getBool('clear_local_cache') == true) {
        try {
          await LocalStore().clearBusinessCache();
        } catch (_) {}
        await widget.prefs.remove('clear_local_cache');
      }
      if (!mounted) return;
      _ouvrirShell();
    } catch (e) {
      setState(() {
        _error = isOfflineError(e)
            ? 'Hors ligne — connectez-vous une fois en ligne (case « Mémoriser » cochée), puis vous pourrez rouvrir ce compte sans réseau.'
            : e.toString();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool get _compteConnu {
    final id = _idCtrl.text.trim().toLowerCase();
    return _historique.any((e) => e.toLowerCase() == id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Align(alignment: Alignment.centerRight, child: ThemeModeButton()),
              const SizedBox(height: 12),
              const BrandLogo(variant: BrandLogoVariant.hero),
              const SizedBox(height: 20),
              const Text(
                'Terrain offline — technicien, auditeur, détaillant',
              ),
              const SizedBox(height: 32),
              TextField(
                controller: _idCtrl,
                decoration: InputDecoration(
                  labelText: 'Identifiant',
                  helperText: _historique.isEmpty
                      ? null
                      : 'Choisissez un compte mémorisé ou saisissez-en un nouveau',
                  suffixIcon: _historique.isEmpty
                      ? null
                      : PopupMenuButton<String>(
                          tooltip: 'Comptes mémorisés',
                          icon: const Icon(Icons.arrow_drop_down),
                          onSelected: _applyIdentifiant,
                          itemBuilder: (context) => [
                            for (final id in _historique)
                              PopupMenuItem(value: id, child: Text(id)),
                          ],
                        ),
                ),
                autofillHints: const [AutofillHints.username],
                textInputAction: TextInputAction.next,
                onChanged: (value) {
                  final known = passwordFor(widget.prefs, value);
                  setState(() {
                    if (known != null) _pwCtrl.text = known;
                  });
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pwCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Mot de passe'),
                autofillHints: const [AutofillHints.password],
                onSubmitted: (_) => _loading ? null : _submit(),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _memoriser,
                onChanged: (v) => setState(() => _memoriser = v ?? true),
                title: const Text(
                  'Mémoriser identifiant et mot de passe sur cet appareil',
                  style: TextStyle(fontSize: 14),
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              if (_compteConnu)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _oublierCompte,
                    child: const Text('Oublier ce compte sur cet appareil'),
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _loading ? null : _submit,
                child: Text(_loading ? 'Connexion…' : 'Se connecter'),
              ),
              const SizedBox(height: 16),
              Text(
                'Démo : technicien/tech123 · auditeur/audit123 · client.rd01/client123',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Text(
                _apiVersion == null
                    ? 'Application $appVersion${_apiUnreachable ? ' · API injoignable' : ''}'
                    : 'Application $appVersion · API $_apiVersion',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_apiVersion != null && _apiVersion != appVersion) ...[
                const SizedBox(height: 8),
                Text(
                  'Versions différentes : reconstruire l’API, le web et l’APK ensemble.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
