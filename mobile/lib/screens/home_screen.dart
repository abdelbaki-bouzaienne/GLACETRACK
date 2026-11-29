import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../api/client.dart';
import '../db/local_store.dart';
import '../sync/sync_engine.dart';
import 'login_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.api,
    required this.store,
    required this.sync,
    required this.prefs,
  });

  final ApiClient api;
  final LocalStore store;
  final SyncEngine sync;
  final SharedPreferences prefs;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> _pvs = [];
  List<Map<String, dynamic>> _frigos = [];
  List<Map<String, dynamic>> _affs = [];
  String? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reloadLocal();
  }

  Future<void> _reloadLocal() async {
    final pvs = await widget.store.listPointsVente();
    final frigos = await widget.store.listRefrigerateurs();
    final affs = await widget.store.listAffectations();
    if (!mounted) return;
    setState(() {
      _pvs = pvs;
      _frigos = frigos;
      _affs = affs;
    });
  }

  Future<void> _sync() async {
    setState(() {
      _busy = true;
      _status = 'Synchronisation…';
    });
    try {
      await widget.sync.syncAll();
      await _reloadLocal();
      setState(() => _status = 'Synchronisé');
    } catch (e) {
      setState(() => _status = 'Erreur sync : $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addVisite() async {
    if (_affs.isEmpty) {
      setState(() => _status = 'Aucune affectation locale — synchronisez d’abord');
      return;
    }
    final aff = _affs.first;
    await widget.sync.queueVisite(
      affectationId: aff['id'] as String,
      lon: 10.1815,
      lat: 36.8065,
      commentaire: 'Visite saisie hors-ligne',
    );
    setState(() => _status = 'Visite mise en file (push au prochain sync)');
  }

  Future<void> _addReclamation() async {
    if (_affs.isEmpty) {
      setState(() => _status = 'Aucune affectation locale — synchronisez d’abord');
      return;
    }
    final aff = _affs.first;
    final ref =
        'R-MOB-${DateTime.now().toUtc().toIso8601String().substring(0, 10).replaceAll('-', '')}-${const Uuid().v4().substring(0, 4).toUpperCase()}';
    await widget.sync.queueReclamation(
      affectationId: aff['id'] as String,
      reference: ref,
      description: 'Réclamation saisie hors-ligne',
    );
    setState(() => _status = 'Réclamation $ref en file');
  }

  Future<void> _logout() async {
    await widget.prefs.remove('access_token');
    await widget.prefs.remove('utilisateur');
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => LoginScreen(api: widget.api, prefs: widget.prefs),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('GLACETRACK'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _sync,
            icon: const Icon(Icons.sync),
            tooltip: 'Synchroniser',
          ),
          IconButton(
            onPressed: _logout,
            icon: const Icon(Icons.logout),
            tooltip: 'Déconnexion',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_status!, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          Text('Points de vente (${_pvs.length})',
              style: Theme.of(context).textTheme.titleMedium),
          ..._pvs.take(20).map(
                (pv) => ListTile(
                  dense: true,
                  title: Text(pv['nom'] as String? ?? ''),
                  subtitle: Text(pv['code'] as String? ?? ''),
                ),
              ),
          const SizedBox(height: 12),
          Text('Réfrigérateurs (${_frigos.length})',
              style: Theme.of(context).textTheme.titleMedium),
          ..._frigos.take(20).map(
                (f) => ListTile(
                  dense: true,
                  title: Text(f['numero_serie'] as String? ?? ''),
                  subtitle: Text(f['etat'] as String? ?? ''),
                ),
              ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _busy ? null : _addVisite,
            icon: const Icon(Icons.place),
            label: const Text('Saisir une visite (offline)'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _addReclamation,
            icon: const Icon(Icons.report_problem_outlined),
            label: const Text('Saisir une réclamation (offline)'),
          ),
        ],
      ),
    );
  }
}
