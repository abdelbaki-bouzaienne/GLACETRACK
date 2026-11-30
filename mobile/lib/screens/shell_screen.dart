import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/client.dart';
import '../db/local_store.dart';
import '../models/session_user.dart';
import '../sync/sync_engine.dart';
import 'audit_detail_screen.dart';
import 'carte_screen.dart';
import 'intervention_detail_screen.dart';
import 'login_screen.dart';
import 'qr_lookup_screen.dart';
import 'reclamation_form_screen.dart';

class ShellScreen extends StatefulWidget {
  const ShellScreen({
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
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  int _index = 0;
  String? _syncStatus;
  bool _busy = false;
  int _pending = 0;
  int _pendingPhotos = 0;

  SessionUser? get _user => SessionUser.fromPrefs(widget.prefs);

  /// Valeurs alignées sur CHECK appareil_plateforme_check (ANDROID | IOS).
  String get _plateforme {
    try {
      if (Platform.isIOS) return 'IOS';
      if (Platform.isAndroid) return 'ANDROID';
    } catch (_) {}
    return 'ANDROID';
  }

  List<_TabSpec> get _tabs {
    final u = _user;
    final carte = _TabSpec('Carte', Icons.map_outlined, _buildCarte);
    final frigos = _TabSpec('Frigos', Icons.kitchen_outlined, _buildFrigos);
    final interventions =
        _TabSpec('Interventions', Icons.build_circle_outlined, _buildInterventions);
    final audits = _TabSpec('Audits', Icons.fact_check_outlined, _buildAudits);
    final qr = _TabSpec('QR', Icons.qr_code_scanner, _buildQrShortcut);
    if (u == null) return [carte];
    if (u.estTechnicien) return [carte, interventions, frigos, qr];
    if (u.estAuditeur) return [carte, audits, qr];
    if (u.estDetaille) {
      return [
        carte,
        frigos,
        _TabSpec('Pannes', Icons.report_problem_outlined, _buildReclamations),
        _TabSpec('Contrats', Icons.description_outlined, _buildContrats),
      ];
    }
    // Revendeur gros et société : carte du parc en premier.
    return [carte, frigos, interventions, audits];
  }

  @override
  void initState() {
    super.initState();
    _refreshPending();
  }

  Future<void> _refreshPending() async {
    final m = await widget.store.countPending();
    final p = await widget.store.countPendingPhotos();
    if (!mounted) return;
    setState(() {
      _pending = m;
      _pendingPhotos = p;
    });
  }

  Future<void> _doSync() async {
    setState(() {
      _busy = true;
      _syncStatus = 'Synchronisation…';
    });
    try {
      await widget.sync.syncAll(plateforme: _plateforme);
      await _refreshPending();
      setState(() => _syncStatus = 'Synchronisé');
    } catch (e) {
      setState(() => _syncStatus = 'Erreur : $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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

  Widget _buildCarte() {
    return CarteScreen(store: widget.store, onSync: _doSync);
  }

  Widget _buildSyncHome() {
    final u = _user;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'GLACETRACK · ${u?.roleLabel ?? ''}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text(u?.identifiant ?? ''),
        const SizedBox(height: 12),
        Text('Mutations en file : $_pending'),
        Text('Photos en file : $_pendingPhotos'),
        Text('Appareil : ${widget.prefs.getString('appareil_code') ?? '—'}'),
        Text('Curseur : ${widget.prefs.getString('sync_cursor') ?? '—'}'),
        if (_syncStatus != null) ...[
          const SizedBox(height: 8),
          Text(_syncStatus!, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : _doSync,
          icon: const Icon(Icons.cloud_sync),
          label: const Text('Synchroniser maintenant'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => QrLookupScreen(store: widget.store),
              ),
            );
          },
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Scan QR frigo'),
        ),
        const SizedBox(height: 24),
        const Text(
          'Mode offline-first : les saisies restent locales jusqu’au push '
          'idempotent (/api/sync/push). Photos uploadées au sync via '
          '/api/documents/upload.',
          style: TextStyle(color: Colors.black54),
        ),
      ],
    );
  }

  Widget _buildFrigos() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: widget.store.listRefrigerateurs(),
      builder: (context, snap) {
        final rows = snap.data ?? [];
        return RefreshIndicator(
          onRefresh: () async {
            await _doSync();
            setState(() {});
          },
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final f = rows[i];
              final etat = f['etat'] as String?;
              final color = etatColor(etat);
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: color.withValues(alpha: 0.12),
                    child: Icon(Icons.kitchen_outlined, color: color),
                  ),
                  title: Text(f['numero_serie'] as String? ?? ''),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      etatLabel(etat),
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildInterventions() {
    final uid = _user?.estTechnicien == true ? _user!.id : null;
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: widget.store.listInterventions(technicienId: uid),
      builder: (context, snap) {
        final rows = snap.data ?? [];
        if (rows.isEmpty) {
          return const Center(
            child: Text('Aucune intervention locale — synchronisez.'),
          );
        }
        return ListView.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final r = rows[i];
            return ListTile(
              leading: const Icon(Icons.build),
              title: Text(r['statut'] as String? ?? ''),
              subtitle: Text('Planifiée : ${r['date_planifiee'] ?? '—'}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => InterventionDetailScreen(
                      store: widget.store,
                      sync: widget.sync,
                      interventionId: r['id'] as String,
                    ),
                  ),
                );
                setState(() {});
                await _refreshPending();
              },
            );
          },
        );
      },
    );
  }

  Widget _buildAudits() {
    final uid = _user?.estAuditeur == true ? _user!.id : null;
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: widget.store.listAudits(auditeurId: uid),
      builder: (context, snap) {
        final rows = snap.data ?? [];
        if (rows.isEmpty) {
          return const Center(child: Text('Aucun audit local — synchronisez.'));
        }
        return ListView.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final r = rows[i];
            return ListTile(
              leading: const Icon(Icons.fact_check),
              title: Text(r['reference'] as String? ?? r['id'] as String),
              subtitle: Text('${r['statut']} · ${r['date_planifiee'] ?? ''}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AuditDetailScreen(
                      store: widget.store,
                      sync: widget.sync,
                      auditId: r['id'] as String,
                    ),
                  ),
                );
                setState(() {});
                await _refreshPending();
              },
            );
          },
        );
      },
    );
  }

  Widget _buildReclamations() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: widget.store.listReclamations(),
      builder: (context, snap) {
        final rows = snap.data ?? [];
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton.icon(
                onPressed: () async {
                  final ok = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => ReclamationFormScreen(
                        store: widget.store,
                        sync: widget.sync,
                      ),
                    ),
                  );
                  if (ok == true) {
                    setState(() {});
                    await _refreshPending();
                  }
                },
                icon: const Icon(Icons.add),
                label: const Text('Déclarer une panne'),
              ),
            ),
            Expanded(
              child: rows.isEmpty
                  ? const Center(child: Text('Aucune réclamation locale'))
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final r = rows[i];
                        return ListTile(
                          title: Text(r['reference'] as String? ?? ''),
                          subtitle: Text(r['statut'] as String? ?? ''),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildContrats() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: widget.store.listContrats(),
      builder: (context, snap) {
        final rows = snap.data ?? [];
        if (rows.isEmpty) {
          return const Center(child: Text('Aucun contrat local — synchronisez.'));
        }
        return ListView.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final r = rows[i];
            return ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text(r['reference'] as String? ?? r['id'] as String),
              subtitle: Text(r['statut'] as String? ?? ''),
            );
          },
        );
      },
    );
  }

  Widget _buildQrShortcut() {
    return Center(
      child: FilledButton.icon(
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => QrLookupScreen(store: widget.store),
            ),
          );
        },
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Ouvrir le scan QR'),
      ),
    );
  }

  void _go(int i) {
    setState(() => _index = i);
    Navigator.of(context).pop();
  }

  void _openSync() {
    Navigator.of(context).pop();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Synchronisation')),
          body: _buildSyncHome(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    final safeIndex = _index.clamp(0, tabs.length - 1);
    final u = _user;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('GLACETRACK', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            Text(
              u == null ? '' : '${u.displayName} · ${u.roleLabel}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          if (_pending + _pendingPhotos > 0)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  '${_pending + _pendingPhotos}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          IconButton(
            onPressed: _busy ? null : _doSync,
            icon: const Icon(Icons.sync),
            tooltip: 'Synchroniser',
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: scheme.primaryContainer,
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: scheme.primary,
                      child: Text(
                        (u?.displayName.isNotEmpty == true ? u!.displayName[0] : '?').toUpperCase(),
                        style: TextStyle(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 20,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      u?.displayName ?? 'Non connecté',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(u?.identifiant ?? ''),
                    const SizedBox(height: 8),
                    Chip(
                      label: Text(u?.roleLabel ?? ''),
                      visualDensity: VisualDensity.compact,
                      backgroundColor: scheme.surface,
                    ),
                  ],
                ),
              ),
              for (var i = 0; i < tabs.length; i++)
                ListTile(
                  leading: Icon(tabs[i].icon),
                  title: Text(tabs[i].label),
                  selected: i == safeIndex,
                  onTap: () => _go(i),
                ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.cloud_sync_outlined),
                title: const Text('Synchronisation'),
                subtitle: Text(
                  _pending + _pendingPhotos == 0
                      ? 'À jour'
                      : '${_pending + _pendingPhotos} en attente',
                ),
                onTap: _openSync,
              ),
              const Spacer(),
              ListTile(
                leading: Icon(Icons.logout, color: scheme.error),
                title: Text('Déconnexion', style: TextStyle(color: scheme.error)),
                onTap: _logout,
              ),
            ],
          ),
        ),
      ),
      body: tabs[safeIndex].builder(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: safeIndex,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final t in tabs)
            NavigationDestination(icon: Icon(t.icon), label: t.label),
        ],
      ),
    );
  }
}

class _TabSpec {
  _TabSpec(this.label, this.icon, this.builder);
  final String label;
  final IconData icon;
  final Widget Function() builder;
}
