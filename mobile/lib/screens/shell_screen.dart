import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/client.dart';
import '../db/local_store.dart';
import '../login_memory.dart';
import '../models/session_user.dart';
import '../navigation/role_nav.dart';
import '../net/offline.dart';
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
import 'config_screen.dart';
import 'contrats_screen.dart';
import 'frigo_form_screen.dart';
import 'intervention_detail_screen.dart';
import 'interventions_gestion_screen.dart';
import 'login_screen.dart';
import 'pdv_form_screen.dart';
import 'profil_screen.dart';
import 'qr_lookup_screen.dart';
import 'reclamations_screen.dart';
import 'referentiels_screen.dart';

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
  bool _ready = false;
  int _dataEpoch = 0;
  int _pending = 0;
  int _pendingPhotos = 0;
  Map<String, int> _inventory = const {};
  String? _lastSyncAt;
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

  List<NavDest> get _drawerItems => drawerNavFor(_user);

  List<NavDest> get _bottomItems {
    final byId = {for (final d in _drawerItems) d.id: d};
    return [
      for (final id in bottomNavIdsFor(_user))
        if (byId[id] != null) byId[id]!,
    ];
  }

  Widget _pageFor(String id) {
    switch (id) {
      case 'accueil':
        return _buildDashboard();
      case 'carte':
        return _buildCarte();
      case 'clients':
        return _buildClients();
      case 'pdv':
        return _buildPdv();
      case 'conservateurs':
        return _buildFrigos();
      case 'affectations':
        return _buildAffectations();
      case 'reclamations':
        return _buildReclamationsLive();
      case 'interventions':
        return _buildInterventions();
      case 'audits':
        return _buildAudits();
      case 'contrats':
        return _buildContratsLive();
      case 'gros':
        return _buildGros();
      case 'techniciens':
        return _buildTechniciens();
      case 'utilisateurs':
        return _buildUtilisateurs();
      case 'referentiels':
        return ReferentielsScreen(api: widget.api);
      case 'config':
        return ConfigScreen(api: widget.api, user: _user);
      case 'profil':
        return ProfilScreen(prefs: widget.prefs);
      case 'qr':
        return QrLookupScreen(
          store: widget.store,
          api: widget.api,
          sync: widget.sync,
          user: _user,
          embedded: true,
        );
      default:
        return const Center(child: Text('Page indisponible'));
    }
  }

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  /// Premier login : le cache SQLite est vide. On précharge les listes API
  /// (puis on synchronise) avant d'afficher dashboard / listes, sinon un
  /// échec isolé s'affichait comme des compteurs à 0 jusqu'au refresh.
  Future<void> _bootstrap() async {
    await _refreshPending();
    if (!widget.api.isOfflineSession) {
      if (mounted) {
        setState(() {
          _busy = true;
          _syncStatus = 'Chargement des données…';
        });
      }
      try {
        await _prefetchOnlineLists();
      } catch (_) {}
      var needSync = (widget.prefs.getString('last_sync_at') ?? '').isEmpty;
      try {
        final inv = await widget.store.localInventory();
        if ((inv['points_vente'] ?? 0) == 0 &&
            (inv['refrigerateurs'] ?? 0) == 0 &&
            (inv['interventions'] ?? 0) == 0 &&
            (inv['audits'] ?? 0) == 0) {
          needSync = true;
        }
      } catch (_) {
        needSync = true;
      }
      if (needSync) {
        try {
          await widget.sync.syncAll(
            plateforme: _plateforme,
            onStep: (s) {
              if (mounted) setState(() => _syncStatus = s);
            },
          );
        } catch (_) {}
      }
      if (mounted) setState(() => _busy = false);
    }
    await _refreshPending();
    if (!mounted) return;
    setState(() {
      _ready = true;
      _dataEpoch++;
    });
  }

  Future<void> _prefetchOnlineLists() async {
    final u = _user;
    if (u == null) return;
    Future<void> pull(
      Future<List<Map<String, dynamic>>> Function() remote,
      Future<List<Map<String, dynamic>>> Function() local, {
      Future<void> Function(List<Map<String, dynamic>> rows)? persist,
    }) async {
      try {
        await remoteOrLocal(remote: remote, local: local, persist: persist);
      } catch (_) {}
    }

    if (u.estAdmin) {
      try {
        await widget.api.listUtilisateurs();
      } catch (_) {}
      return;
    }
    if (u.estGros || u.estResponsableSociete || u.estDetaille) {
      await pull(
        widget.api.listPointsVente,
        widget.store.listPointsVente,
        persist: widget.store.cachePointsVente,
      );
      await pull(
        widget.api.listRefrigerateurs,
        widget.store.listRefrigerateurs,
        persist: widget.store.cacheRefrigerateurs,
      );
      await pull(
        widget.api.listAffectations,
        widget.store.listAffectations,
        persist: widget.store.cacheAffectations,
      );
    }
    if (u.estGros || u.estResponsableSociete) {
      await pull(widget.api.listClients, widget.store.listClientsArbreLocal);
    }
    if (u.estGros) {
      await pull(
        widget.api.listContrats,
        widget.store.listContrats,
        persist: widget.store.cacheContrats,
      );
    }
    if (u.estGros || u.estResponsableSociete || u.estDetaille) {
      await pull(
        widget.api.listReclamations,
        widget.store.listReclamations,
        persist: widget.store.cacheReclamations,
      );
    }
    if (u.estResponsableSociete || u.estTechnicien) {
      await pull(
        widget.api.listInterventions,
        () => widget.store.listInterventions(
              technicienId: u.estTechnicien ? u.id : null,
            ),
        persist: widget.store.cacheInterventions,
      );
    }
    if (u.estResponsableSociete || u.estAuditeur || u.estGros) {
      await pull(
        widget.api.listAudits,
        () => widget.store.listAudits(
              auditeurId: u.estAuditeur ? u.id : null,
            ),
        persist: widget.store.cacheAudits,
      );
    }
    if (u.estResponsableSociete) {
      await pull(
        widget.api.listRevendeursGros,
        widget.store.listRevendeursGrosLocal,
      );
    }
  }

  Future<void> _refreshPending() async {
    try {
      await widget.store.backfillReferentiels();
    } catch (_) {}
    final m = await widget.store.countPending();
    final p = await widget.store.countPendingPhotos();
    final inv = await widget.store.localInventory();
    final last = widget.prefs.getString('last_sync_at');
    if (!mounted) return;
    setState(() {
      _pending = m;
      _pendingPhotos = p;
      _inventory = inv;
      _lastSyncAt = last;
    });
    final u = _user;
    if (u != null && (u.estGros || u.estSociete || u.estDetaille)) {
      try {
        final rows = await remoteOrLocal(
          remote: widget.api.listReclamations,
          local: widget.store.listReclamations,
          persist: widget.store.cacheReclamations,
        );
        if (!mounted) return;
        setState(() => _reclamationsOuvertes = reclamationsATraiter(rows));
      } catch (_) {}
    }
  }

  Future<void> _doSync({bool fullPull = false}) async {
    setState(() {
      _busy = true;
      _syncStatus = fullPull
          ? 'Rechargement complet depuis le serveur…'
          : 'Synchronisation…';
    });
    // Affiche tout de suite la barre de progression.
    await Future<void>.delayed(Duration.zero);
    try {
      final report = await widget.sync.syncAll(
        plateforme: _plateforme,
        fullPull: fullPull,
        onStep: (s) {
          if (mounted) setState(() => _syncStatus = s);
        },
      );
      await _refreshPending();
      if (!mounted) return;
      setState(() {
        _syncStatus = 'OK — ${report.summary}';
        _dataEpoch++;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncStatus = isOfflineError(e)
            ? 'Hors ligne — impossible de synchroniser. '
                'Les saisies restent en file locale jusqu’au retour réseau.'
            : 'Erreur : $e';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _fmtSyncAt(String? iso) {
    if (iso == null || iso.isEmpty) return 'jamais';
    try {
      final d = DateTime.parse(iso).toLocal();
      final m = d.month.toString().padLeft(2, '0');
      final day = d.day.toString().padLeft(2, '0');
      final h = d.hour.toString().padLeft(2, '0');
      final min = d.minute.toString().padLeft(2, '0');
      return '$day/$m/${d.year} $h:$min';
    } catch (_) {
      return iso;
    }
  }

  Future<void> _logout() async {
    final id = _user?.identifiant;
    final raw = widget.prefs.getString('utilisateur');
    if (id != null && raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          await rememberOfflineUser(
            widget.prefs,
            id,
            Map<String, dynamic>.from(decoded),
          );
        }
      } catch (_) {}
    }
    await widget.prefs.remove('access_token');
    await widget.prefs.remove('utilisateur');
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => LoginScreen(api: widget.api, prefs: widget.prefs),
      ),
    );
  }

  void _openNavId(String id, {bool popDrawer = false}) {
    if (popDrawer && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    final bottom = _bottomItems;
    final i = bottom.indexWhere((d) => d.id == id);
    if (i >= 0) {
      setState(() => _index = i);
      return;
    }
    NavDest? dest;
    for (final d in _drawerItems) {
      if (d.id == id) {
        dest = d;
        break;
      }
    }
    final found = dest;
    if (found == null) return;
    _pushPage(found.label, () => _pageFor(found.id));
  }

  Widget _buildDashboard() {
    final u = _user;
    return DashboardScreen(
      key: ValueKey('dash-$_dataEpoch'),
      api: widget.api,
      store: widget.store,
      user: u,
      onOpenCarte: u != null && !u.estAdmin ? () => _openNavId('carte') : null,
      onOpenArbre: u != null && (u.estGros || u.estResponsableSociete)
          ? () => _pushPage('Arbre', _buildArbre)
          : null,
      onOpenAffectations: u != null && (u.estGros || u.estResponsableSociete)
          ? () => _openNavId('affectations')
          : null,
      onOpenInterventions:
          u != null && (u.estResponsableSociete || u.estTechnicien)
              ? () => _openNavId('interventions')
              : null,
      onOpenReclamations:
          u != null && (u.estGros || u.estResponsableSociete || u.estDetaille)
              ? () => _openNavId('reclamations')
              : null,
      onOpenFrigos: u != null && !u.estAdmin
          ? () => _openNavId('conservateurs')
          : null,
      onOpenAudits: u != null &&
              (u.estResponsableSociete || u.estAuditeur || u.estGros)
          ? () => _openNavId('audits')
          : null,
      onOpenUtilisateurs:
          u?.estAdmin == true ? () => _openNavId('utilisateurs') : null,
      onOpenReferentiels:
          u?.estAdmin == true ? () => _openNavId('referentiels') : null,
      onOpenConfig: u?.estAdmin == true ? () => _openNavId('config') : null,
    );
  }

  Widget _buildArbre() {
    final u = _user;
    final title = u == null ? null : '${u.displayName} — réseau';
    return ArbreScreen(
      api: widget.api,
      store: widget.store,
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
    return CarteScreen(
      key: ValueKey('carte-$_dataEpoch'),
      api: widget.api,
      store: widget.store,
    );
  }

  Widget _buildClients() {
    final write = _user?.canWriteReseau == true;
    return ApiListScreen(
      key: ValueKey('clients-$_dataEpoch'),
      icon: Icons.storefront_outlined,
      load: () => remoteOrLocal(
        remote: widget.api.listClients,
        local: () async {
          final tree = await widget.store.listClientsArbreLocal();
          return [
            for (final c in tree)
              {
                ...c,
                'nb_pdv': c['nb_pdv'],
                'nb_frigos': c['nb_frigos'],
              },
          ];
        },
      ),
      addLabel: 'Client',
      onAdd: write
          ? () async {
              await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => ClientFormScreen(
                    api: widget.api,
                    sync: widget.sync,
                  ),
                ),
              );
            }
          : null,
      onOpen: write
          ? (r) async {
              await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) =>
                      ClientFormScreen(
                        api: widget.api,
                        sync: widget.sync,
                        existing: r,
                      ),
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
      key: ValueKey('pdv-$_dataEpoch'),
      icon: Icons.place_outlined,
      load: () => remoteOrLocal(
        remote: widget.api.listPointsVente,
        local: widget.store.listPointsVente,
        persist: widget.store.cachePointsVente,
      ),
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
      titleOf: (r) {
        final nom = r['nom']?.toString().trim() ?? '';
        if (nom.isNotEmpty) return nom;
        final code = r['code']?.toString().trim() ?? '';
        if (code.isNotEmpty) return code;
        return 'Point de vente';
      },
      subtitleOf: (r) {
        final code = r['code']?.toString().trim() ?? '';
        final adresse = r['adresse']?.toString().trim() ?? '';
        final n = r['nb_frigos'] ?? r['nb_total'] ?? 0;
        return [
          if (code.isNotEmpty) code,
          if (adresse.isNotEmpty) adresse,
          '$n conservateurs',
        ].join(' · ');
      },
    );
  }

  Widget _buildAffectations() {
    final u = _user;
    if (u == null) return const SizedBox.shrink();
    return AffectationsScreen(
      api: widget.api,
      store: widget.store,
      sync: widget.sync,
      user: u,
    );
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
    final inv = _inventory;
    final offline = widget.api.isOfflineSession;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'GLACETRACK · ${u?.roleLabel ?? ''}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text(u?.identifiant ?? ''),
        if (offline)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Session hors ligne — lecture / création locale uniquement. '
              'Reconnectez-vous en ligne pour synchroniser.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: 16),
        Text('Dernière sync : ${_fmtSyncAt(_lastSyncAt)}',
            style: Theme.of(context).textTheme.titleSmall),
        Text('Appareil : ${widget.prefs.getString('appareil_code') ?? '—'}'),
        const SizedBox(height: 16),
        Text('↑ Vers le serveur (file locale)',
            style: Theme.of(context).textTheme.titleMedium),
        Text('Mutations en attente : $_pending'),
        Text('Photos en attente : $_pendingPhotos'),
        const SizedBox(height: 16),
        Text('↓ Depuis le serveur (cache SQLite)',
            style: Theme.of(context).textTheme.titleMedium),
        Text('Conservateurs : ${inv['refrigerateurs'] ?? 0}'),
        Text('Points de vente : ${inv['points_vente'] ?? 0}'),
        Text('Affectations : ${inv['affectations'] ?? 0}'),
        Text('Réclamations : ${inv['reclamations'] ?? 0}'),
        Text('Interventions : ${inv['interventions'] ?? 0}'),
        Text('Audits : ${inv['audits'] ?? 0}'),
        Text('Modèles frigo : ${inv['modeles'] ?? 0}'),
        Text('Villes : ${inv['villes'] ?? 0}'),
        Text('Contrats : ${inv['contrats'] ?? 0}'),
        if ((inv['refrigerateurs'] ?? 0) == 0 &&
            (inv['points_vente'] ?? 0) == 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Cache parc vide — synchronisez une fois en ligne '
              '(bouton ci-dessous) avant de couper le réseau.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          )
        else if ((inv['modeles'] ?? 0) == 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Modèles frigo absents du cache dédié — rouvrez Conservateurs '
              'ou faites « Tout recharger » en ligne pour les compléter.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_busy) ...[
          const SizedBox(height: 12),
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(
            _syncStatus ?? 'Synchronisation en cours…',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(
            'L’app reste utilisable ; ne fermez pas pendant le transfert.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ] else if (_syncStatus != null) ...[
          const SizedBox(height: 12),
          Text(_syncStatus!,
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy || offline ? null : () => _doSync(),
          icon: const Icon(Icons.cloud_sync),
          label: Text(_busy
              ? 'Synchronisation…'
              : 'Synchroniser (↑ push + ↓ pull)'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy || offline ? null : () => _doSync(fullPull: true),
          icon: const Icon(Icons.download),
          label: const Text('Tout recharger depuis le serveur'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => QrLookupScreen(
                  store: widget.store,
                  api: widget.api,
                  sync: widget.sync,
                  user: _user,
                ),
              ),
            );
          },
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Scan QR conservateur'),
        ),
        const SizedBox(height: 24),
        Text(
          'La sync est bien bidirectionnelle :\n'
          '• ↑ push : vos créations / photos en file partent vers PostgreSQL\n'
          '• ↓ pull : le parc (PdV, conservateurs, affectations…) et les '
          'référentiels (modèles, villes) remplissent SQLite pour le hors ligne\n'
          'Sans sync préalable, le téléphone n’a rien à lire hors réseau.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildFrigos() {
    final u = _user;
    if (u != null && u.canWriteParc) {
      return ApiListScreen(
        key: ValueKey('frigos-$_dataEpoch'),
        icon: Icons.kitchen_outlined,
        load: () => _frigosVisibles(widget.api, widget.store),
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
        onDelete: (r) async {
          final id = r['id']?.toString();
          if (id == null || id.isEmpty) return;
          await widget.sync.deleteFrigo(id);
        },
        titleOf: _frigoTitle,
        subtitleOf: _frigoSubtitle,
      );
    }
    return FutureBuilder<List<Map<String, dynamic>>>(
      key: ValueKey('frigos-ro-$_dataEpoch'),
      future: remoteOrLocal(
        remote: widget.api.listRefrigerateurs,
        local: widget.store.listRefrigerateurs,
        persist: widget.store.cacheRefrigerateurs,
      ),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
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
      return InterventionsGestionScreen(
        key: ValueKey('interv-g-$_dataEpoch'),
        api: widget.api,
        store: widget.store,
        sync: widget.sync,
      );
    }
    final uid = _user?.estTechnicien == true ? _user!.id : null;
    return FutureBuilder<List<Map<String, dynamic>>>(
      key: ValueKey('interv-$_dataEpoch'),
      future: remoteOrLocal(
        remote: widget.api.listInterventions,
        local: () => widget.store.listInterventions(technicienId: uid),
        persist: widget.store.cacheInterventions,
      ),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('${snap.error}', textAlign: TextAlign.center),
            ),
          );
        }
        final rows = snap.data ?? [];
        if (rows.isEmpty) {
          return const Center(
            child: Text('Aucune intervention pour ce compte.'),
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
      return AuditsGestionScreen(
        api: widget.api,
        store: widget.store,
        sync: widget.sync,
      );
    }
    final uid = _user?.estAuditeur == true ? _user!.id : null;
    return FutureBuilder<List<Map<String, dynamic>>>(
      key: ValueKey('audits-$_dataEpoch'),
      future: remoteOrLocal(
        remote: widget.api.listAudits,
        local: () => widget.store.listAudits(auditeurId: uid),
        persist: widget.store.cacheAudits,
      ),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('${snap.error}', textAlign: TextAlign.center),
            ),
          );
        }
        final rows = snap.data ?? [];
        if (rows.isEmpty) {
          return const Center(child: Text('Aucun audit pour ce compte.'));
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

  Widget _buildGros() {
    return ApiListScreen(
      key: ValueKey('gros-$_dataEpoch'),
      icon: Icons.apartment_outlined,
      load: () => remoteOrLocal(
        remote: widget.api.listRevendeursGros,
        local: widget.store.listRevendeursGrosLocal,
      ),
      titleOf: (r) => r['raison_sociale']?.toString() ?? '',
      subtitleOf: (r) =>
          '${r['code'] ?? ''} · ${r['nb_clients'] ?? 0} clients · ${r['nb_frigos'] ?? 0} conservateurs',
      phoneOf: (r) => r['telephone']?.toString(),
    );
  }

  Widget _buildTechniciens() {
    return ApiListScreen(
      icon: Icons.engineering_outlined,
      load: () async {
        try {
          final users = await widget.api.listUtilisateurs();
          return users
              .where((u) => u['profil']?.toString() == 'TECHNICIEN')
              .toList();
        } catch (e) {
          if (isOfflineError(e)) {
            throw OfflineException(
              'Hors ligne — liste techniciens non mise en cache. Synchronisez en ligne.',
            );
          }
          rethrow;
        }
      },
      titleOf: (r) =>
          r['nom_complet']?.toString() ?? r['identifiant']?.toString() ?? '',
      subtitleOf: (r) =>
          '${r['identifiant'] ?? ''} · ${r['actif'] == false ? 'Inactif' : 'Actif'}',
      phoneOf: (r) => r['telephone']?.toString(),
    );
  }

  Widget _buildUtilisateurs() {
    return ApiListScreen(
      icon: Icons.manage_accounts_outlined,
      load: () async {
        try {
          return await widget.api.listUtilisateurs();
        } catch (e) {
          if (isOfflineError(e)) {
            throw OfflineException(
              'Hors ligne — utilisateurs non mis en cache. Synchronisez en ligne.',
            );
          }
          rethrow;
        }
      },
      titleOf: (r) =>
          r['nom_complet']?.toString() ?? r['identifiant']?.toString() ?? '',
      subtitleOf: (r) =>
          '${r['identifiant'] ?? ''} · ${r['profil'] ?? ''}',
      phoneOf: (r) => r['telephone']?.toString(),
    );
  }

  void _pushPage(String title, Widget Function() builder) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: Text(title)),
              body: builder(),
            ),
          ),
        )
        .then((_) => _refreshPending());
  }

  void _openSync() {
    if (Navigator.of(context).canPop()) Navigator.of(context).pop();
    _pushPage('Synchronisation', _buildSyncHome);
  }

  List<Widget> _drawerTiles(ColorScheme scheme, List<NavDest> bottom) {
    final selectedId =
        bottom.isEmpty ? null : bottom[_index.clamp(0, bottom.length - 1)].id;
    final bottomIds = {for (final d in bottom) d.id};
    final tiles = <Widget>[];
    String? lastGroup;
    for (final dest in _drawerItems) {
      if (dest.group != null && dest.group != lastGroup) {
        tiles.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              dest.group!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        );
        lastGroup = dest.group;
      }
      tiles.add(
        ListTile(
          leading: Icon(dest.icon),
          iconColor: scheme.primary,
          title: Text(dest.label),
          selected: dest.id == selectedId,
          trailing: dest.id == 'reclamations' && _reclamationsOuvertes > 0
              ? CircleAvatar(
                  radius: 12,
                  backgroundColor: const Color(0xFFD12323),
                  child: Text(
                    '$_reclamationsOuvertes',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                )
              : null,
          onTap: () {
            if (bottomIds.contains(dest.id)) {
              final i = bottom.indexWhere((d) => d.id == dest.id);
              setState(() => _index = i);
              Navigator.of(context).pop();
            } else {
              _openNavId(dest.id, popDrawer: true);
            }
          },
        ),
      );
    }
    return tiles;
  }

  @override
  Widget build(BuildContext context) {
    final bottom = _bottomItems;
    final safeIndex = bottom.isEmpty ? 0 : _index.clamp(0, bottom.length - 1);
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
              _busy && _syncStatus != null
                  ? _syncStatus!
                  : (u == null ? '' : '${u.displayName} · ${u.roleLabel}'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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
          if (_busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              onPressed: _ready ? () => _doSync() : null,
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
                    ..._drawerTiles(scheme, bottom),
                    const Divider(),
                    ListTile(
                      leading: Icon(Icons.cloud_sync_outlined,
                          color: scheme.primary),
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
      body: Column(
        children: [
          if (_busy)
            Material(
              color: scheme.secondaryContainer,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _syncStatus ?? 'Synchronisation…',
                        style: TextStyle(
                          color: scheme.onSecondaryContainer,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            const SizedBox.shrink(),
          Expanded(
            child: !_ready
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 16),
                          Text(
                            'Chargement des données du compte…',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                : bottom.isEmpty
                    ? const SizedBox.shrink()
                    : _pageFor(bottom[safeIndex].id),
          ),
        ],
      ),
      bottomNavigationBar: bottom.isEmpty
          ? null
          : NavigationBar(
              selectedIndex: safeIndex,
              onDestinationSelected: (i) => setState(() => _index = i),
              destinations: [
                for (final t in bottom)
                  NavigationDestination(icon: Icon(t.icon), label: t.label),
              ],
            ),
    );
  }
}

/// Même ensemble que l'arbre : la liste API, complétée par les frigos
/// déjà visibles sous chaque point de vente. Hors ligne : cache SQLite.
Future<List<Map<String, dynamic>>> _frigosVisibles(
  ApiClient api,
  LocalStore store,
) async {
  Object? apiError;
  var apiRows = <Map<String, dynamic>>[];
  try {
    apiRows = await remoteOrLocal(
      remote: api.listRefrigerateurs,
      local: store.listRefrigerateurs,
      persist: store.cacheRefrigerateurs,
    );
  } catch (e) {
    apiError = e;
  }
  final fromTree = <Map<String, dynamic>>[];
  try {
    final clients = await remoteOrLocal(
      remote: api.listClientsArbre,
      local: store.listClientsArbreLocal,
    );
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
  if (byId.isEmpty) {
    final local = await store.listRefrigerateurs();
    for (final row in local) {
      final id = row['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      byId[id] = row;
    }
  }
  if (byId.isEmpty && apiError != null) {
    if (isOfflineError(apiError)) throw OfflineException(apiError);
    throw apiError;
  }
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
