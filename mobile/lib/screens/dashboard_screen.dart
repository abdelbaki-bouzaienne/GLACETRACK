import 'package:flutter/material.dart';

import '../api/client.dart';
import '../db/local_store.dart';
import '../models/session_user.dart';
import '../net/offline.dart';
import '../pilotage/indicateurs.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.api,
    required this.store,
    required this.user,
    this.onOpenCarte,
    this.onOpenArbre,
    this.onOpenAffectations,
    this.onOpenInterventions,
    this.onOpenReclamations,
    this.onOpenFrigos,
    this.onOpenAudits,
    this.onOpenUtilisateurs,
    this.onOpenReferentiels,
    this.onOpenConfig,
  });

  final ApiClient api;
  final LocalStore store;
  final SessionUser? user;
  final VoidCallback? onOpenCarte;
  final VoidCallback? onOpenArbre;
  final VoidCallback? onOpenAffectations;
  final VoidCallback? onOpenInterventions;
  final VoidCallback? onOpenReclamations;
  final VoidCallback? onOpenFrigos;
  final VoidCallback? onOpenAudits;
  final VoidCallback? onOpenUtilisateurs;
  final VoidCallback? onOpenReferentiels;
  final VoidCallback? onOpenConfig;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<_DashData> _future;
  final _alertesKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<Map<String, dynamic>>> _loadList(
    Future<List<Map<String, dynamic>>> call,
    List<Object> errors,
  ) async {
    try {
      return await call;
    } catch (e) {
      errors.add(e);
      return [];
    }
  }

  Future<_DashData> _load() async {
    final u = widget.user;
    if (u == null) return _DashData.empty();
    if (u.estAdmin) {
      Object? last;
      for (var i = 0; i < 3; i++) {
        try {
          final users = await widget.api.listUtilisateurs();
          return _DashData.empty().copyWith(utilisateurs: users);
        } catch (e) {
          last = e;
          if (i < 2) {
            await Future<void>.delayed(Duration(milliseconds: 350 * (i + 1)));
          }
        }
      }
      throw last ?? Exception('Utilisateurs indisponibles');
    }
    final gros = u.estGros;
    final societe = u.estResponsableSociete;
    final parc = gros || societe || u.estDetaille;
    final recs = gros || societe || u.estDetaille;
    final inter = u.estTechnicien || societe;
    final audits = u.estAuditeur || gros || societe;
    final store = widget.store;
    final errors = <Object>[];
    final results = await Future.wait([
      parc
          ? _loadList(
              remoteOrLocal(
                remote: widget.api.listPointsVente,
                local: store.listPointsVente,
                persist: store.cachePointsVente,
              ),
              errors,
            )
          : Future.value(<Map<String, dynamic>>[]),
      gros || societe
          ? _loadList(
              remoteOrLocal(
                remote: widget.api.listClients,
                local: store.listClientsArbreLocal,
              ),
              errors,
            )
          : Future.value(<Map<String, dynamic>>[]),
      gros
          ? _loadList(
              remoteOrLocal(
                remote: widget.api.listContrats,
                local: store.listContrats,
                persist: store.cacheContrats,
              ),
              errors,
            )
          : Future.value(<Map<String, dynamic>>[]),
      recs
          ? _loadList(
              remoteOrLocal(
                remote: widget.api.listReclamations,
                local: store.listReclamations,
                persist: store.cacheReclamations,
              ),
              errors,
            )
          : Future.value(<Map<String, dynamic>>[]),
      inter
          ? _loadList(
              remoteOrLocal(
                remote: widget.api.listInterventions,
                local: () => store.listInterventions(
                      technicienId: u.estTechnicien ? u.id : null,
                    ),
                persist: store.cacheInterventions,
              ),
              errors,
            )
          : Future.value(<Map<String, dynamic>>[]),
      audits
          ? _loadList(
              remoteOrLocal(
                remote: widget.api.listAudits,
                local: () => store.listAudits(
                      auditeurId: u.estAuditeur ? u.id : null,
                    ),
                persist: store.cacheAudits,
              ),
              errors,
            )
          : Future.value(<Map<String, dynamic>>[]),
      societe
          ? _loadList(
              remoteOrLocal(
                remote: widget.api.listRevendeursGros,
                local: store.listRevendeursGrosLocal,
              ),
              errors,
            )
          : Future.value(<Map<String, dynamic>>[]),
      societe
          ? _loadList(
              remoteOrLocal(
                remote: widget.api.listPointsVente,
                local: store.listPointsVente,
                persist: store.cachePointsVente,
              ),
              errors,
            )
          : Future.value(<Map<String, dynamic>>[]),
    ]);
    List<Map<String, dynamic>>? frigos;
    if (societe || gros || u.estDetaille) {
      try {
        frigos = await remoteOrLocal(
          remote: widget.api.listRefrigerateurs,
          local: store.listRefrigerateurs,
          persist: store.cacheRefrigerateurs,
        );
      } catch (e) {
        errors.add(e);
        frigos = null;
      }
    }
    final nothingLoaded = results.every((rows) => rows.isEmpty) &&
        (frigos == null || frigos.isEmpty);
    if (nothingLoaded && errors.isNotEmpty) {
      throw errors.first;
    }
    final pdvs = _attachFrigoStats(results[0], frigos);
    return _DashData(
      pdvs: pdvs,
      clients: results[1],
      contrats: results[2],
      reclamations: results[3],
      interventions: results[4],
      audits: results[5],
      gros: results[6],
      points: societe ? results[7] : pdvs,
      frigos: frigos,
    );
  }

  /// Recalcule les compteurs PdV à partir des conservateurs (API liste),
  /// car `/api/carte/points-vente` ignore les PdV sans GPS ou sans frigo.
  List<Map<String, dynamic>> _attachFrigoStats(
    List<Map<String, dynamic>> pdvs,
    List<Map<String, dynamic>>? frigos,
  ) {
    if (frigos == null) return pdvs;
    final byPv = <String, List<Map<String, dynamic>>>{};
    for (final f in frigos) {
      final pv = f['point_vente_id']?.toString() ?? '';
      if (pv.isEmpty) continue;
      byPv.putIfAbsent(pv, () => []).add(f);
    }
    return [
      for (final p in pdvs)
        () {
          final id = p['id']?.toString() ?? p['point_vente_id']?.toString() ?? '';
          final list = byPv[id] ?? const <Map<String, dynamic>>[];
          final nApi = asInt(p['nb_frigos'] ?? p['nb_total']);
          if (list.isEmpty) {
            return {
              ...p,
              'id': id.isEmpty ? p['id'] : id,
              'nb_frigos': nApi,
              'nb_total': nApi,
            };
          }
          final n = list.length;
          return {
            ...p,
            'id': id.isEmpty ? p['id'] : id,
            'nb_frigos': n,
            'nb_total': n,
            'nb_fonctionnel': list
                .where((f) => f['etat']?.toString() == 'FONCTIONNEL')
                .length,
            'nb_maintenance': list
                .where((f) => f['etat']?.toString() == 'EN_MAINTENANCE')
                .length,
            'nb_panne': list
                .where((f) {
                  final e = f['etat']?.toString();
                  return e == 'EN_PANNE' || e == 'HORS_SERVICE';
                })
                .length,
            'refrigerateurs': list,
          };
        }(),
    ];
  }

  void _reload() => setState(() => _future = _load());

  String get _title {
    final u = widget.user;
    if (u == null) return 'Dashboard';
    if (u.estAdmin) return 'Dashboard administration';
    if (u.estResponsableSociete) return 'Dashboard pilotage';
    if (u.estGros) return 'Dashboard réseau';
    if (u.estDetaille) return 'Dashboard client';
    if (u.estTechnicien) return 'Dashboard technicien';
    if (u.estAuditeur) return 'Dashboard auditeur';
    return 'Dashboard';
  }

  String get _lede {
    final u = widget.user;
    if (u == null) return 'Vue d’ensemble.';
    if (u.estAdmin) {
      return 'Utilisateurs, rôles, configuration et référentiels — hors pilotage parc.';
    }
    if (u.estResponsableSociete) {
      return 'Gros, techniciens, contrats, interventions, audits — lecture du parc.';
    }
    if (u.estGros) return 'Santé du parc conservateurs sur votre périmètre.';
    if (u.estDetaille) {
      return 'Portail client : conservateurs, contrats, déclaration panne, suivi.';
    }
    if (u.estTechnicien) {
      return 'Interventions, carte/itinéraire, diagnostic, pièces, clôture.';
    }
    if (u.estAuditeur) {
      return 'Réalisation d’audits, photos critères, comparaison successive.';
    }
    return 'Vue d’ensemble.';
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    return FutureBuilder<_DashData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          final offline = isOfflineError(snap.error!);
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(offline ? Icons.cloud_off : Icons.error_outline, size: 40),
                  const SizedBox(height: 12),
                  Text(
                    offline
                        ? 'Hors ligne — aucune donnée locale. Réessayez une fois le réseau revenu.'
                        : 'Impossible de charger le dashboard. ${snap.error}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _reload,
                    child: const Text('Réessayer'),
                  ),
                ],
              ),
            ),
          );
        }
        final data = snap.data ?? _DashData.empty();
        final kpis = parcFromCarte(data.pdvs);
        final volumes = volumeFromCarte(data.pdvs);
        final parc = data.frigos == null ? null : parcFromFrigos(data.frigos!);
        final today = todayIso();
        final board = grosBoard(
          clients: data.clients,
          pdvs: data.pdvs,
          contrats: data.contrats,
          kpis: kpis,
          today: today,
        );
        final alertes = pdvEnPanne(data.pdvs);
        final ouvertes = data.reclamations
            .where((r) => r['statut'] == 'OUVERTE' || r['statut'] == 'EN_COURS')
            .toList();
        final intervActives = data.interventions
            .where((i) => i['statut'] == 'PLANIFIEE' || i['statut'] == 'EN_COURS')
            .toList();
        final auditsOuverts = data.audits
            .where((a) => a['statut'] == 'PLANIFIE' || a['statut'] == 'EN_COURS')
            .toList();
        final affectesN = parc?.affectes.count ?? kpis.total;
        final fonctionnelN = parc?.fonctionnel.count ?? kpis.fonctionnel;
        final dispoFroid = affectesN <= 0
            ? 0
            : ((fonctionnelN / affectesN) * 100).round();
        final clientsSansPdv =
            data.clients.where((c) => asInt(c['nb_pdv']) == 0).length;
        final pdvSansFrigo = data.pdvs
            .where((p) => asInt(p['nb_frigos'] ?? p['nb_total']) == 0)
            .length;
        final pdvSansContrat = data.points.where((p) {
          final n = p['contrat_numero']?.toString().trim() ?? '';
          return n.isEmpty;
        }).length;
        final intervRetard = intervActives.where((i) {
          final d = i['date_planifiee']?.toString() ?? '';
          return d.isNotEmpty && d.compareTo(today) < 0;
        }).length;
        final auditsRetard = auditsOuverts.where((a) {
          final d = a['date_planifiee']?.toString() ?? '';
          return d.isNotEmpty && d.compareTo(today) < 0;
        }).length;

        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Text(_title, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(_lede, style: Theme.of(context).textTheme.bodyMedium),
              if (widget.onOpenCarte != null && u?.estAdmin != true)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: widget.onOpenCarte,
                    child: const Text('Ouvrir la carte →'),
                  ),
                ),
              if (u?.estAdmin == true) ..._adminBlocks(context, data),
              if (u != null &&
                  (u.estResponsableSociete || u.estGros || u.estDetaille)) ...[
                _ParcTotal(
                  fonctionnel: fonctionnelN,
                  litresOk: parc?.fonctionnel.litres ?? volumes.ok,
                  maintenance: parc?.maintenance.count ?? kpis.maintenance,
                  litresMaint: parc?.maintenance.litres ?? volumes.maintenance,
                  panne: parc?.panne.count ?? kpis.panne,
                  litresPanne: parc?.panne.litres ?? volumes.panne,
                  affectes: affectesN,
                  litresAffectes: parc?.affectes.litres ?? volumes.total,
                  stockConnu: parc != null && (u.estResponsableSociete || u.estGros),
                  showStock: u.estResponsableSociete || u.estGros,
                  nouveau: parc?.nouveau.count ?? 0,
                  litresNouveau: parc?.nouveau.litres ?? 0,
                  horsService: parc?.horsService.count ?? 0,
                  litresHors: parc?.horsService.litres ?? 0,
                  stockMaintenance: parc?.stockMaintenance.count ?? 0,
                  litresStockMaint: parc?.stockMaintenance.litres ?? 0,
                  stockPanne: parc?.stockPanne.count ?? 0,
                  litresStockPanne: parc?.stockPanne.litres ?? 0,
                  onNouveau: widget.onOpenAffectations,
                  onMaintenance: widget.onOpenInterventions,
                  onPanne: widget.onOpenReclamations,
                  onFonctionnel: widget.onOpenFrigos,
                ),
                const SizedBox(height: 12),
                if (u.estResponsableSociete)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _Chip(label: 'Revendeurs gros', value: '${data.gros.length}'),
                      _Chip(label: 'Clients', value: '${data.clients.length}'),
                      _Chip(label: 'Points de vente', value: '${data.points.length}'),
                      _Chip(
                        label: 'Dispo froid',
                        value: '$dispoFroid%',
                        tone: _Tone.ok,
                      ),
                      _Chip(
                        label: 'Interventions actives',
                        value: '${intervActives.length}',
                        tone: _Tone.warn,
                        onTap: widget.onOpenInterventions,
                      ),
                      _Chip(
                        label: 'PdV sans contrat',
                        value: '$pdvSansContrat',
                      ),
                    ],
                  ),
                if (u.estGros)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _Chip(
                        label: 'Clients actifs',
                        value: '${board.actifs} / ${board.totalClients}',
                      ),
                      _Chip(label: 'Points de vente', value: '${data.pdvs.length}'),
                      _Chip(label: 'Clients sans PdV', value: '$clientsSansPdv'),
                      _Chip(
                        label: 'PdV sans conservateur',
                        value: '$pdvSansFrigo',
                      ),
                      _Chip(
                        label: 'Chaîne du froid',
                        value: '${board.froid}%',
                        tone: _Tone.ok,
                      ),
                      _Chip(
                        label: 'Clients en alerte',
                        value: '${board.alertes}',
                        tone: _Tone.bad,
                        onTap: () {
                          final ctx = _alertesKey.currentContext;
                          if (ctx != null) {
                            Scrollable.ensureVisible(
                              ctx,
                              duration: const Duration(milliseconds: 250),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                if (u.estDetaille)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _Chip(label: 'Points de vente', value: '${data.pdvs.length}'),
                      _Chip(
                        label: 'Réclamations ouvertes',
                        value: '${ouvertes.length}',
                        tone: _Tone.warn,
                        onTap: widget.onOpenReclamations,
                      ),
                      _Chip(
                        label: 'En panne',
                        value: '${kpis.panne}',
                        tone: _Tone.bad,
                      ),
                      _Chip(
                        label: 'Maintenance',
                        value: '${kpis.maintenance}',
                        tone: _Tone.warn,
                      ),
                    ],
                  ),
                if (u.estGros && widget.onOpenArbre != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: widget.onOpenArbre,
                      child: const Text('Ouvrir l’arbre du réseau →'),
                    ),
                  ),
              ],
              if (u?.estTechnicien == true)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Chip(label: 'Assignées', value: '${data.interventions.length}'),
                    _Chip(
                      label: 'À traiter',
                      value: '${intervActives.length}',
                      tone: _Tone.warn,
                    ),
                    _Chip(label: 'En retard', value: '$intervRetard', tone: _Tone.bad),
                    _Chip(
                      label: 'Réalisées',
                      value: '${countStatut(data.interventions, 'REALISEE')}',
                      tone: _Tone.ok,
                    ),
                  ],
                ),
              if (u?.estAuditeur == true)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Chip(label: 'Audits', value: '${data.audits.length}'),
                    _Chip(
                      label: 'À venir / en cours',
                      value: '${auditsOuverts.length}',
                      tone: _Tone.warn,
                    ),
                    _Chip(label: 'En retard', value: '$auditsRetard', tone: _Tone.bad),
                    _Chip(
                      label: 'Terminés',
                      value: '${countStatut(data.audits, 'TERMINE')}',
                      tone: _Tone.ok,
                    ),
                  ],
                ),
              if (u != null &&
                  (u.estResponsableSociete || u.estGros || u.estDetaille)) ...[
                const SizedBox(height: 16),
                _Panel(
                  title: 'Alertes parc',
                  trailing: '${alertes.length} PdV avec panne',
                  titleKey: _alertesKey,
                  empty: 'Aucune panne signalée sur le parc.',
                  children: [
                    for (final pdv in alertes.take(5))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(pdv['nom']?.toString() ?? ''),
                        subtitle: Text(
                          '${pdv['code'] ?? ''} · ${asInt(pdv['nb_panne'])} en panne',
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _Panel(
                  title: 'Réclamations ouvertes',
                  onSeeAll: widget.onOpenReclamations,
                  empty: 'Aucune réclamation ouverte.',
                  children: [
                    for (final r in ouvertes.take(6))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(r['reference']?.toString() ?? 'Réclamation'),
                        subtitle: Text(
                          (r['description']?.toString() ?? '').length > 72
                              ? '${(r['description']?.toString() ?? '').substring(0, 72)}…'
                              : (r['description']?.toString() ?? ''),
                        ),
                        trailing: Text(
                          r['priorite']?.toString() ?? '',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                  ],
                ),
              ],
              if (u != null && (u.estResponsableSociete || u.estTechnicien)) ...[
                const SizedBox(height: 12),
                _Panel(
                  title: 'Interventions',
                  onSeeAll: widget.onOpenInterventions,
                  empty: 'Aucune intervention active.',
                  children: [
                    for (final i in intervActives.take(6))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(i['type_intervention']?.toString() ?? 'Intervention'),
                        subtitle: Text(
                          '${i['date_planifiee'] ?? '—'} · ${i['statut'] ?? ''}',
                        ),
                      ),
                  ],
                ),
              ],
              if (u != null &&
                  (u.estResponsableSociete || u.estAuditeur || u.estGros)) ...[
                const SizedBox(height: 12),
                _Panel(
                  title: 'Audits',
                  onSeeAll: widget.onOpenAudits,
                  empty: 'Aucun audit à venir.',
                  children: [
                    for (final a in auditsOuverts.take(6))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(a['reference']?.toString() ?? 'Audit'),
                        subtitle: Text(
                          '${a['date_planifiee'] ?? '—'} · ${a['statut'] ?? ''}',
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  List<Widget> _adminBlocks(BuildContext context, _DashData data) {
    final users = data.utilisateurs;
    final actifs = users.where((u) => u['actif'] != false).length;
    final byProfil = <String, int>{};
    for (final u in users) {
      final p = u['profil']?.toString() ?? '';
      byProfil[p] = (byProfil[p] ?? 0) + 1;
    }
    final sorted = byProfil.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _Chip(label: 'Comptes', value: '${users.length}'),
          _Chip(label: 'Actifs', value: '$actifs', tone: _Tone.ok),
          _Chip(
            label: 'Inactifs',
            value: '${users.length - actifs}',
            tone: _Tone.warn,
          ),
          _Chip(label: 'Profils distincts', value: '${byProfil.length}'),
        ],
      ),
      const SizedBox(height: 16),
      _Panel(
        title: 'Répartition par rôle',
        onSeeAll: widget.onOpenUtilisateurs,
        empty: 'Aucun utilisateur chargé (hors ligne ?).',
        children: [
          for (final e in sorted)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_profilLabel(e.key)),
              trailing: Text(
                '${e.value}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
      const SizedBox(height: 12),
      _Panel(
        title: 'Raccourcis config',
        empty: '',
        children: [
          if (widget.onOpenReferentiels != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Référentiels géo / zones →'),
              onTap: widget.onOpenReferentiels,
            ),
          if (widget.onOpenConfig != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Configuration plateforme →'),
              onTap: widget.onOpenConfig,
            ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Le pilotage parc (carte, interventions, KPIs) est réservé au responsable société.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    ];
  }
}

String _profilLabel(String profil) {
  const map = {
    'ADMIN_SOCIETE': 'Admin société',
    'RESPONSABLE_SOCIETE': 'Responsable société',
    'RESPONSABLE_REVENDEUR_GROS': 'Responsable revendeur gros',
    'AGENT_REVENDEUR_GROS': 'Agent revendeur gros',
    'RESPONSABLE_REVENDEUR_DETAILLE': 'Revendeur détaillant',
    'VENDEUR_DETAILLE': 'Vendeur détaillant',
    'AUDITEUR': 'Auditeur',
    'TECHNICIEN': 'Technicien',
  };
  return map[profil] ?? profil;
}

class _DashData {
  _DashData({
    required this.pdvs,
    required this.clients,
    required this.contrats,
    required this.reclamations,
    required this.interventions,
    required this.audits,
    required this.gros,
    required this.points,
    this.frigos,
    this.utilisateurs = const [],
  });

  factory _DashData.empty() => _DashData(
        pdvs: const [],
        clients: const [],
        contrats: const [],
        reclamations: const [],
        interventions: const [],
        audits: const [],
        gros: const [],
        points: const [],
      );

  final List<Map<String, dynamic>> pdvs;
  final List<Map<String, dynamic>> clients;
  final List<Map<String, dynamic>> contrats;
  final List<Map<String, dynamic>> reclamations;
  final List<Map<String, dynamic>> interventions;
  final List<Map<String, dynamic>> audits;
  final List<Map<String, dynamic>> gros;
  final List<Map<String, dynamic>> points;
  final List<Map<String, dynamic>>? frigos;
  final List<Map<String, dynamic>> utilisateurs;

  _DashData copyWith({
    List<Map<String, dynamic>>? utilisateurs,
  }) {
    return _DashData(
      pdvs: pdvs,
      clients: clients,
      contrats: contrats,
      reclamations: reclamations,
      interventions: interventions,
      audits: audits,
      gros: gros,
      points: points,
      frigos: frigos,
      utilisateurs: utilisateurs ?? this.utilisateurs,
    );
  }
}

enum _Tone { neutral, ok, warn, bad }

class _ParcTotal extends StatelessWidget {
  const _ParcTotal({
    required this.fonctionnel,
    required this.litresOk,
    required this.maintenance,
    required this.litresMaint,
    required this.panne,
    required this.litresPanne,
    required this.affectes,
    required this.litresAffectes,
    required this.stockConnu,
    this.showStock = true,
    required this.nouveau,
    required this.litresNouveau,
    required this.horsService,
    required this.litresHors,
    required this.stockMaintenance,
    required this.litresStockMaint,
    required this.stockPanne,
    required this.litresStockPanne,
    this.onNouveau,
    this.onMaintenance,
    this.onPanne,
    this.onFonctionnel,
  });

  final int fonctionnel;
  final int litresOk;
  final int maintenance;
  final int litresMaint;
  final int panne;
  final int litresPanne;
  final int affectes;
  final int litresAffectes;
  final bool stockConnu;
  final bool showStock;
  final int nouveau;
  final int litresNouveau;
  final int horsService;
  final int litresHors;
  final int stockMaintenance;
  final int litresStockMaint;
  final int stockPanne;
  final int litresStockPanne;
  final VoidCallback? onNouveau;
  final VoidCallback? onMaintenance;
  final VoidCallback? onPanne;
  final VoidCallback? onFonctionnel;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final nouveauColor = dark ? const Color(0xFF8EB4F0) : const Color(0xFF1D4F91);
    final horsColor = dark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9);
    final stockCount = nouveau + horsService + stockMaintenance + stockPanne;
    final stockLitres = litresNouveau + litresHors + litresStockMaint + litresStockPanne;
    final affParts = partsPourcent([fonctionnel, maintenance, panne]);
    final stockParts = partsPourcent([nouveau, stockMaintenance, stockPanne, horsService]);
    final headParts = stockConnu ? partsPourcent([affectes, stockCount]) : null;
    final affColor = dark ? const Color(0xFF7ED4D2) : const Color(0xFF0D6B6E);
    final libreColor = dark ? const Color(0xFFF0A06A) : const Color(0xFFC45C26);
    final stock = <Widget>[
      if (nouveau > 0)
        _EtatCarte(
          count: nouveau,
          label: 'Nouveau',
          litres: litresNouveau,
          color: nouveauColor,
          labelFirst: true,
          onLabel: onNouveau,
          part: stockParts[0],
        ),
      if (stockMaintenance > 0)
        _EtatCarte(
          count: stockMaintenance,
          label: 'Maintenance',
          litres: litresStockMaint,
          color: const Color(0xFFB54708),
          labelFirst: true,
          onLabel: onMaintenance,
          part: stockParts[1],
        ),
      if (stockPanne > 0)
        _EtatCarte(
          count: stockPanne,
          label: 'Panne',
          litres: litresStockPanne,
          color: const Color(0xFFB42318),
          labelFirst: true,
          onLabel: onPanne,
          part: stockParts[2],
        ),
      if (horsService > 0)
        _EtatCarte(
          count: horsService,
          label: 'Hors service',
          litres: litresHors,
          color: horsColor,
          labelFirst: true,
          part: stockParts[3],
        ),
    ];
    final affecte = _Cadre(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Entete(
            count: affectes,
            titre: 'PARC TOTAL AFFECTÉ',
            litres: litresAffectes,
            part: headParts?[0],
            partColor: affColor,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _EtatCarte(
                count: fonctionnel,
                label: 'Fonctionnel',
                litres: litresOk,
                color: const Color(0xFF067647),
                onLabel: onFonctionnel,
                part: affParts[0],
              ),
            const SizedBox(width: 8),
            _EtatCarte(
              count: maintenance,
              label: 'Maintenance',
              litres: litresMaint,
              color: const Color(0xFFB54708),
              onLabel: onMaintenance,
              part: affParts[1],
            ),
            const SizedBox(width: 8),
            _EtatCarte(
              count: panne,
              label: 'Panne',
              litres: litresPanne,
              color: const Color(0xFFB42318),
              onLabel: onPanne,
              part: affParts[2],
            ),
            ],
          ),
        ],
      ),
    );
    final libre = _Cadre(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Entete(
            count: stockConnu ? stockCount : null,
            titre: 'PARC NON AFFECTÉ',
            litres: stockConnu ? stockLitres : null,
            part: headParts?[1],
            partColor: libreColor,
          ),
          if (stock.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                for (var i = 0; i < stock.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  stock[i],
                ],
              ],
            ),
          ],
        ],
      ),
    );
    if (!showStock) return affecte;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 720) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: affecte),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: libre),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            affecte,
            const SizedBox(height: 12),
            libre,
          ],
        );
      },
    );
  }
}

class _Cadre extends StatelessWidget {
  const _Cadre({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
        color: scheme.surface.withValues(alpha: 0.45),
      ),
      child: child,
    );
  }
}

class _Entete extends StatelessWidget {
  const _Entete({
    required this.count,
    required this.titre,
    required this.litres,
    this.part,
    this.partColor,
  });

  final int? count;
  final String titre;
  final int? litres;
  final int? part;
  final Color? partColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          count == null ? '—' : '$count',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w700, height: 1),
        ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 4,
          children: [
            Text(
              titre,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 0.6),
            ),
            if (part != null && partColor != null) _PartPill(part: part!, color: partColor!),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          litres == null ? '—' : '${formatLitres(litres!)} L',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _EtatCarte extends StatelessWidget {
  const _EtatCarte({
    required this.count,
    required this.label,
    required this.litres,
    required this.color,
    this.labelFirst = false,
    this.onLabel,
    this.part,
  });

  final int count;
  final String label;
  final int litres;
  final Color color;
  final bool labelFirst;
  final VoidCallback? onLabel;
  final int? part;

  @override
  Widget build(BuildContext context) {
    final etiquette = Text(
      label,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        decoration: onLabel == null ? null : TextDecoration.underline,
      ),
    );
    final ligne = Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      runSpacing: 2,
      children: [
        onLabel == null ? etiquette : GestureDetector(onTap: onLabel, child: etiquette),
        if (part != null) _PartPill(part: part!, color: color),
      ],
    );
    final nombre = Text('$count', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color));
    final volume = Text('${formatLitres(litres)} L', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color));
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            if (labelFirst) ligne,
            nombre,
            if (!labelFirst) ligne,
            volume,
          ],
        ),
      ),
    );
  }
}

class _PartPill extends StatelessWidget {
  const _PartPill({required this.part, required this.color});

  final int part;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final onPill = ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : const Color(0xFF142028);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(99)),
      child: Text(
        '$part\u202f%',
        style: TextStyle(color: onPill, fontSize: 10, fontWeight: FontWeight.w800, height: 1.3),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    required this.children,
    required this.empty,
    this.trailing,
    this.onSeeAll,
    this.titleKey,
  });

  final String title;
  final String empty;
  final String? trailing;
  final VoidCallback? onSeeAll;
  final Key? titleKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                key: titleKey,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (trailing != null)
              Text(trailing!, style: Theme.of(context).textTheme.bodySmall),
            if (onSeeAll != null)
              TextButton(onPressed: onSeeAll, child: const Text('Voir tout')),
          ],
        ),
        const SizedBox(height: 4),
        if (children.isEmpty && empty.isNotEmpty)
          Text(empty, style: Theme.of(context).textTheme.bodyMedium)
        else
          ...children,
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.value,
    this.tone = _Tone.neutral,
    this.onTap,
  });

  final String label;
  final String value;
  final _Tone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = switch (tone) {
      _Tone.ok => const Color(0xFF1F8A3B),
      _Tone.warn => const Color(0xFFD97808),
      _Tone.bad => const Color(0xFFD12323),
      _Tone.neutral => Theme.of(context).colorScheme.onSurface,
    };
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelSmall),
          Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
    if (onTap == null) return child;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(12), child: child);
  }
}

