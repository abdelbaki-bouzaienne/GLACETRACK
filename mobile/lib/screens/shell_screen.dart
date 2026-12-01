import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/client.dart';
import '../db/local_store.dart';
import '../models/session_user.dart';
import '../sync/sync_engine.dart';
import '../theme/app_theme.dart';
import '../widgets/brand_logo.dart';
import '../pilotage/indicateurs.dart';
import 'affectations_screen.dart';
import 'api_list_screen.dart';
import 'arbre_screen.dart';
import 'dashboard_screen.dart';
import 'audit_detail_screen.dart';
import 'audits_gestion_screen.dart';
import 'carte_screen.dart';
import 'client_form_screen.dart';
import 'contrats_screen.dart';
import 'frigo_form_screen.dart';
import 'intervention_detail_screen.dart';
import 'interventions_gestion_screen.dart';
import 'login_screen.dart';
import 'pdv_form_screen.dart';
import 'qr_lookup_screen.dart';
import 'reclamations_screen.dart';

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
  int _reclamationsOuvertes = 0;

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
    final carte = _TabSpec('Carte', Icons.place_outlined, _buildCarte);
    final frigos = _TabSpec('Conservateurs', Icons.kitchen_outlined, _buildFrigos);
    final interventions =
        _TabSpec('Interventions', Icons.build_outlined, _buildInterventions);
    final audits = _TabSpec('Audits', Icons.fact_check_outlined, _buildAudits);
    final qr = _TabSpec('QR', Icons.qr_code_scanner, _buildQrShortcut);
    final accueil = _TabSpec('Accueil', Icons.grid_view_outlined, _buildDashboard);
    final clients = _TabSpec('Clients', Icons.person_outline, _buildClients);
    final pdv = _TabSpec('PDV', Icons.storefront_outlined, _buildPdv);
    final pannes =
        _TabSpec('Pannes', Icons.error_outline, _buildReclamationsLive);
    if (u == null) return [carte];
    if (u.estTechnicien) return [accueil, carte, interventions, frigos, qr];
    if (u.estAuditeur) return [accueil, carte, audits, qr];
    if (u.estDetaille) {
      return [
        accueil,
        carte,
        pdv,
        frigos,
        pannes,
      ];
    }
    if (u.estGros) {
      return [accueil, carte, clients, pdv, frigos];
    }
    return [accueil, carte, frigos, interventions, audits];
  }

  /// Entrées du menu absentes de la barre du bas (même périmètre que le web).
  List<_TabSpec> get _menuExtras {
    final u = _user;
    final affectations =
        _TabSpec('Affectations', Icons.swap_horiz, _buildAffectations);
    final reclamations =
        _TabSpec('Réclamations', Icons.error_outline, _buildReclamationsLive);
    final audits = _TabSpec('Audits', Icons.fact_check_outlined, _buildAudits);
    final arbre = _TabSpec('Arbre', Icons.account_tree_outlined, _buildArbre);
    final contrats =
        _TabSpec('Contrats', Icons.description_outlined, _buildContratsLive);
    final clients = _TabSpec('Clients', Icons.person_outline, _buildClients);
    final pdv = _TabSpec('PDV', Icons.storefront_outlined, _buildPdv);
    if (u != null && u.estGros) {
      return [arbre, affectations, reclamations, audits, contrats];
    }
    if (u != null && u.estSociete) {
      return [arbre, clients, pdv, affectations, reclamations, contrats];
    }
    if (u != null && u.estDetaille) return [contrats];
    return [];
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
    final u = _user;
    if (u != null && (u.estGros || u.estSociete || u.estDetaille)) {
      try {
        final rows = await widget.api.listReclamations();
        if (!mounted) return;
        setState(() => _reclamationsOuvertes = reclamationsATraiter(rows));
      } catch (_) {}
    }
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

  Widget _buildDashboard() {
    final u = _user;
    return DashboardScreen(
      api: widget.api,
      user: u,
      onOpenCarte: () {
        final i = _tabs.indexWhere((t) => t.label == 'Carte');
        if (i >= 0) setState(() => _index = i);
      },
          onOpenArbre: u != null && (u.estGros || u.estSociete)
          ? () => _pushExtra(
              _TabSpec('Arbre', Icons.account_tree_outlined, _buildArbre))
          : null,
      onOpenAffectations: u != null && (u.estGros || u.estSociete)
          ? () => _pushExtra(
              _TabSpec('Affectations', Icons.swap_horiz, _buildAffectations))
          : null,
      onOpenInterventions: u != null && (u.estSociete || u.estTechnicien)
          ? () {
              final i = _tabs.indexWhere((t) => t.label == 'Interventions');
              if (i >= 0) {
                setState(() => _index = i);
              }
            }
          : null,
      onOpenReclamations: u != null && (u.estGros || u.estSociete || u.estDetaille)
          ? () => _pushExtra(
              _TabSpec('Réclamations', Icons.error_outline, _buildReclamationsLive))
          : null,
      onOpenFrigos: () {
        final i = _tabs.indexWhere((t) => t.label == 'Conservateurs');
        if (i >= 0) setState(() => _index = i);
      },
    );
  }

  Widget _buildArbre() {
    final u = _user;
    final title = u == null ? null : '${u.displayName} — réseau';
    return ArbreScreen(
      api: widget.api,
      bannerTitle: title,
      onItineraire: _ouvrirItineraire,
    );
  }

  void _ouvrirItineraire(String pdvId) {
    if (pdvId.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Itinéraire')),
          body: CarteScreen(
            api: widget.api,
            store: widget.store,
            versId: pdvId,
          ),
        ),
      ),
    );
  }

  Widget _buildCarte() {
    return CarteScreen(api: widget.api, store: widget.store);
  }

  Widget _buildClients() {
    final write = _user?.canWriteReseau == true;
    return ApiListScreen(
      icon: Icons.storefront_outlined,
      load: widget.api.listClients,
      addLabel: 'Client',
      onAdd: write
          ? () async {
              await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => ClientFormScreen(api: widget.api),
                ),
              );
            }
          : null,
      onOpen: write
          ? (r) async {
              await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) =>
                      ClientFormScreen(api: widget.api, existing: r),
                ),
              );
            }
          : null,
      titleOf: (r) => r['raison_sociale']?.toString() ?? '',
      subtitleOf: (r) =>
          '${r['code'] ?? ''} · ${r['nb_pdv'] ?? 0} PDV · ${r['nb_frigos'] ?? 0} conservateurs',
      phoneOf: (r) => r['telephone']?.toString(),
    );
  }

  Widget _buildPdv() {
    final write = _user?.canWriteReseau == true;
    return ApiListScreen(
      icon: Icons.place_outlined,
      load: widget.api.listPointsVente,
      addLabel: 'Point de vente',
      onAdd: write
          ? () async {
              await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) =>
                      PdvFormScreen(api: widget.api, sync: widget.sync),
                ),
              );
            }
          : null,
      onOpen: write
          ? (r) async {
              await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => PdvFormScreen(
                    api: widget.api,
                    sync: widget.sync,
                    existing: r,
                  ),
                ),
              );
            }
          : null,
      onItineraire: (r) => _ouvrirItineraire(r['id']?.toString() ?? ''),
      titleOf: (r) => r['nom']?.toString() ?? '',
      subtitleOf: (r) {
        final adresse = r['adresse']?.toString() ?? '';
        final n = r['nb_frigos'] ?? 0;
        return '${r['code'] ?? ''}${adresse.isEmpty ? '' : ' · $adresse'} · $n conservateurs';
      },
    );
  }

  Widget _buildAffectations() {
    final u = _user;
    if (u == null) return const SizedBox.shrink();
    return AffectationsScreen(api: widget.api, user: u);
  }

  Widget _buildReclamationsLive() {
    final u = _user;
    if (u == null) return const SizedBox.shrink();
    return ReclamationsScreen(api: widget.api, sync: widget.sync, user: u);
  }

  Widget _buildContratsLive() {
    final u = _user;
    if (u == null) return const SizedBox.shrink();
    return ContratsScreen(api: widget.api, sync: widget.sync, user: u);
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
          Text(_syncStatus!,
              style: const TextStyle(fontWeight: FontWeight.w600)),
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
          label: const Text('Scan QR conservateur'),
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
    final u = _user;
    if (u != null && u.canWriteParc) {
      return ApiListScreen(
        icon: Icons.kitchen_outlined,
        load: () => _frigosVisibles(widget.api),
        addLabel: 'Conservateur',
        onAdd: () async {
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => FrigoFormScreen(
                api: widget.api,
                sync: widget.sync,
                user: u,
              ),
            ),
          );
        },
        onOpen: (r) async {
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => FrigoFormScreen(
                api: widget.api,
                sync: widget.sync,
                user: u,
                existing: r,
              ),
            ),
          );
        },
        titleOf: _frigoTitle,
        subtitleOf: _frigoSubtitle,
      );
    }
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
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
    if (_user?.canWriteSociete == true) {
      return InterventionsGestionScreen(api: widget.api);
    }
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
    if (_user?.canPlanAudit == true && _user?.estAuditeur != true) {
      return AuditsGestionScreen(api: widget.api);
    }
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

  void _openExtra(_TabSpec spec) {
    Navigator.of(context).pop();
    _pushExtra(spec);
  }

  void _pushExtra(_TabSpec spec) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(spec.label)),
          body: spec.builder(),
        ),
      ),
    ).then((_) => _refreshPending());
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
    final extras = _menuExtras;
    final safeIndex = _index.clamp(0, tabs.length - 1);
    final u = _user;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('GLACETRACK',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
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
          const ThemeModeButton(),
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
                    const BrandLogo(),
                    const SizedBox(height: 16),
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: scheme.primary,
                      child: Text(
                        (u?.displayName.isNotEmpty == true
                                ? u!.displayName[0]
                                : '?')
                            .toUpperCase(),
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
              Expanded(
                child: ListView(
                  children: [
                    for (var i = 0; i < tabs.length; i++)
                      ListTile(
                        leading: Icon(tabs[i].icon),
                        iconColor: scheme.primary,
                        title: Text(tabs[i].label),
                        selected: i == safeIndex,
                        onTap: () => _go(i),
                      ),
                    if (extras.isNotEmpty) const Divider(),
                    for (final extra in extras)
                      ListTile(
                        leading: Icon(extra.icon),
                        iconColor: scheme.primary,
                        title: Text(extra.label),
                        trailing: extra.label == 'Réclamations' && _reclamationsOuvertes > 0
                            ? CircleAvatar(
                                radius: 12,
                                backgroundColor: const Color(0xFFD12323),
                                child: Text(
                                  '$_reclamationsOuvertes',
                                  style: const TextStyle(color: Colors.white, fontSize: 12),
                                ),
                              )
                            : null,
                        onTap: () => _openExtra(extra),
                      ),
                    const Divider(),
                    ListTile(
                      leading: Icon(Icons.cloud_sync_outlined, color: scheme.primary),
                      title: const Text('Synchronisation'),
                      subtitle: Text(
                        _pending + _pendingPhotos == 0
                            ? 'À jour'
                            : '${_pending + _pendingPhotos} en attente',
                      ),
                      onTap: _openSync,
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: Icon(Icons.logout, color: scheme.error),
                title:
                    Text('Déconnexion', style: TextStyle(color: scheme.error)),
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

/// Même ensemble que l'arbre : la liste API, complétée par les frigos
/// déjà visibles sous chaque point de vente. Si la liste échoue, l'arbre
/// reste affiché.
Future<List<Map<String, dynamic>>> _frigosVisibles(ApiClient api) async {
  Object? apiError;
  var apiRows = <Map<String, dynamic>>[];
  try {
    apiRows = await api.listRefrigerateurs();
  } catch (e) {
    apiError = e;
  }
  final fromTree = <Map<String, dynamic>>[];
  try {
    final clients = await api.listClientsArbre();
    for (final client in clients) {
      final pdvs = client['points_vente'];
      if (pdvs is! List) continue;
      for (final pdv in pdvs) {
        if (pdv is! Map) continue;
        final frigos = pdv['frigos'];
        if (frigos is! List) continue;
        for (final raw in frigos) {
          if (raw is Map) fromTree.add(Map<String, dynamic>.from(raw));
        }
      }
    }
  } catch (_) {}

  final byId = <String, Map<String, dynamic>>{};
  for (final row in fromTree) {
    final id = row['id']?.toString() ?? '';
    if (id.isEmpty) continue;
    byId[id] = row;
  }
  for (final row in apiRows) {
    final id = row['id']?.toString() ?? '';
    if (id.isEmpty) continue;
    final merged = Map<String, dynamic>.from(byId[id] ?? {});
    row.forEach((key, value) {
      final empty = value == null || (value is String && value.trim().isEmpty);
      if (!empty || !merged.containsKey(key)) merged[key] = value;
    });
    byId[id] = merged;
  }
  if (byId.isEmpty && apiError != null) throw apiError;
  final out = byId.values.toList()
    ..sort(
      (a, b) => (a['numero_serie'] ?? '')
          .toString()
          .compareTo((b['numero_serie'] ?? '').toString()),
    );
  return out;
}

String _frigoTitle(Map<String, dynamic> r) {
  final serie = r['numero_serie']?.toString().trim() ?? '';
  return serie.isEmpty ? 'Conservateur' : serie;
}

String _frigoSubtitle(Map<String, dynamic> r) {
  final nom = '${r['marque'] ?? ''} ${r['modele'] ?? ''}'.trim();
  final etat = r['etat']?.toString();
  final vol = r['volume_litres'];
  final parts = <String>[
    if (nom.isNotEmpty) nom,
    if (etat != null && etat.isNotEmpty) etatLabel(etat),
    if (vol != null) '$vol L',
  ];
  return parts.join(' · ');
}
