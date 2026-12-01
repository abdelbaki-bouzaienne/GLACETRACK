import 'package:flutter/material.dart';

import '../api/client.dart';
import '../models/session_user.dart';
import '../pilotage/indicateurs.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.api,
    required this.user,
    this.onOpenCarte,
    this.onOpenArbre,
  });

  final ApiClient api;
  final SessionUser? user;
  final VoidCallback? onOpenCarte;
  final VoidCallback? onOpenArbre;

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

  Future<List<Map<String, dynamic>>> _safe(Future<List<Map<String, dynamic>>> call) async {
    try {
      return await call;
    } catch (_) {
      return [];
    }
  }

  Future<_DashData> _load() async {
    final u = widget.user;
    if (u == null) return _DashData.empty();
    final gros = u.estGros;
    final parc = u.estGros || u.estSociete || u.estDetaille;
    final recs = u.estGros || u.estSociete || u.estDetaille;
    final inter = u.estTechnicien || u.estSociete;
    final audits = u.estAuditeur || u.estGros || u.estSociete;
    final societe = u.estResponsableSociete;
    final results = await Future.wait([
      parc ? _safe(widget.api.cartePointsVente()) : Future.value(<Map<String, dynamic>>[]),
      gros || societe ? _safe(widget.api.listClients()) : Future.value(<Map<String, dynamic>>[]),
      gros ? _safe(widget.api.listContrats()) : Future.value(<Map<String, dynamic>>[]),
      recs ? _safe(widget.api.listReclamations()) : Future.value(<Map<String, dynamic>>[]),
      inter ? _safe(widget.api.listInterventions()) : Future.value(<Map<String, dynamic>>[]),
      audits ? _safe(widget.api.listAudits()) : Future.value(<Map<String, dynamic>>[]),
      societe ? _safe(widget.api.listRevendeursGros()) : Future.value(<Map<String, dynamic>>[]),
      societe ? _safe(widget.api.listPointsVente()) : Future.value(<Map<String, dynamic>>[]),
    ]);
    List<Map<String, dynamic>>? frigos;
    if (societe) {
      try {
        frigos = await widget.api.listRefrigerateurs();
      } catch (_) {
        frigos = null;
      }
    }
    return _DashData(
      pdvs: results[0],
      clients: results[1],
      contrats: results[2],
      reclamations: results[3],
      interventions: results[4],
      audits: results[5],
      gros: results[6],
      points: results[7],
      frigos: frigos,
    );
  }

  void _reload() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final title = u == null
        ? 'Dashboard'
        : u.estGros
            ? 'Dashboard réseau'
            : u.estDetaille
                ? 'Dashboard client'
                : u.estTechnicien
                    ? 'Dashboard technicien'
                    : u.estAuditeur
                        ? 'Dashboard auditeur'
                        : 'Dashboard pilotage';
    return FutureBuilder<_DashData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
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
        final litres = formatLitres(kpis.litres);
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Text(title, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(
                u?.estGros == true
                    ? 'Santé du parc frigos sur votre périmètre.'
                    : 'Mêmes indicateurs que le pilotage web.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (widget.onOpenCarte != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: widget.onOpenCarte,
                    child: const Text('Ouvrir la carte →'),
                  ),
                ),
              if (u?.estGros == true) ...[
                _KpiCard(
                  label: 'Réseau filtré',
                  value: '${board.actifs}',
                  detail: '/ ${board.totalClients} clients actifs',
                  sub: '${kpis.pdv} points de vente rattachés',
                ),
                _KpiCard(
                  label: 'Parc frigos & volume',
                  value: '${kpis.total}',
                  detail: ' frigos déployés',
                  sub: 'Capacité : $litres L',
                ),
                _KpiCard(
                  label: 'Alertes froid & pannes',
                  value: '${board.alertes}',
                  detail: board.alertes > 1 ? ' clients à traiter' : ' client à traiter',
                  sub: 'Voir les points de vente en panne',
                  alert: true,
                  onTap: () {
                    final ctx = _alertesKey.currentContext;
                    if (ctx != null) {
                      Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250));
                    }
                  },
                ),
                _KpiCard(
                  label: 'Conformité & audits',
                  value: '${board.froid}%',
                  detail: ' chaîne du froid',
                  sub: '${board.aJour} / ${board.contrats} contrats actifs à jour',
                ),
                if (widget.onOpenArbre != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: widget.onOpenArbre,
                      child: const Text('Ouvrir l’arbre du réseau →'),
                    ),
                  ),
              ],
              if (u != null &&
                  (u.estDetaille || (u.estSociete && !u.estResponsableSociete)))
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Chip(label: 'Points de vente', value: '${kpis.pdv}'),
                    _Chip(label: 'Parc', value: '${kpis.total}'),
                    _Chip(label: 'Fonctionnels', value: '${kpis.fonctionnel}', tone: _Tone.ok),
                    _Chip(label: 'Maintenance', value: '${kpis.maintenance}', tone: _Tone.warn),
                    _Chip(label: 'En panne', value: '${kpis.panne}', tone: _Tone.bad),
                  ],
                ),
              if (u?.estResponsableSociete == true) ...[
                _ParcTotal(
                  frigos: parc?.total ?? kpis.total,
                  litres: parc?.litres ?? volumes.total,
                  fonctionnel: parc?.fonctionnel.count ?? kpis.fonctionnel,
                  litresOk: parc?.fonctionnel.litres ?? volumes.ok,
                  maintenance: parc?.maintenance.count ?? kpis.maintenance,
                  litresMaint: parc?.maintenance.litres ?? volumes.maintenance,
                  panne: parc?.panne.count ?? kpis.panne,
                  litresPanne: parc?.panne.litres ?? volumes.panne,
                  affectes: parc?.affectes.count ?? kpis.total,
                  litresAffectes: parc?.affectes.litres ?? volumes.total,
                  nouveau: parc?.nouveau.count ?? 0,
                  litresNouveau: parc?.nouveau.litres ?? 0,
                  horsService: parc?.horsService.count ?? 0,
                  litresHors: parc?.horsService.litres ?? 0,
                  stockMaintenance: parc?.stockMaintenance.count ?? 0,
                  litresStockMaint: parc?.stockMaintenance.litres ?? 0,
                  stockPanne: parc?.stockPanne.count ?? 0,
                  litresStockPanne: parc?.stockPanne.litres ?? 0,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Chip(label: 'Revendeurs gros', value: '${data.gros.length}'),
                    _Chip(label: 'Clients', value: '${data.clients.length}'),
                    _Chip(label: 'Points de vente', value: '${data.points.length}'),
                  ],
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
                      value: '${countStatut(data.interventions, 'PLANIFIEE') + countStatut(data.interventions, 'EN_COURS')}',
                      tone: _Tone.warn,
                    ),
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
                      value: '${countStatut(data.audits, 'PLANIFIE') + countStatut(data.audits, 'EN_COURS')}',
                      tone: _Tone.warn,
                    ),
                    _Chip(
                      label: 'Terminés',
                      value: '${countStatut(data.audits, 'TERMINE')}',
                      tone: _Tone.ok,
                    ),
                  ],
                ),
              if (u != null && (u.estGros || u.estSociete || u.estDetaille)) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text('Alertes parc', style: Theme.of(context).textTheme.titleMedium, key: _alertesKey),
                    const Spacer(),
                    Text('${alertes.length} PdV avec panne', style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
                const SizedBox(height: 8),
                if (alertes.isEmpty)
                  const Text('Aucune panne signalée sur le parc.')
                else
                  for (final pdv in alertes)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(pdv['nom']?.toString() ?? ''),
                      subtitle: Text('${pdv['code'] ?? ''} · ${asInt(pdv['nb_panne'])} en panne'),
                    ),
                const SizedBox(height: 8),
                Text(
                  '${reclamationsATraiter(data.reclamations)} réclamation${reclamationsATraiter(data.reclamations) > 1 ? 's' : ''} ouverte${reclamationsATraiter(data.reclamations) > 1 ? 's' : ''} ou en cours',
                ),
              ],
            ],
          ),
        );
      },
    );
  }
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
}

enum _Tone { neutral, ok, warn, bad }

class _ParcTotal extends StatelessWidget {
  const _ParcTotal({
    required this.frigos,
    required this.litres,
    required this.fonctionnel,
    required this.litresOk,
    required this.maintenance,
    required this.litresMaint,
    required this.panne,
    required this.litresPanne,
    required this.affectes,
    required this.litresAffectes,
    required this.nouveau,
    required this.litresNouveau,
    required this.horsService,
    required this.litresHors,
    required this.stockMaintenance,
    required this.litresStockMaint,
    required this.stockPanne,
    required this.litresStockPanne,
  });

  final int frigos;
  final int litres;
  final int fonctionnel;
  final int litresOk;
  final int maintenance;
  final int litresMaint;
  final int panne;
  final int litresPanne;
  final int affectes;
  final int litresAffectes;
  final int nouveau;
  final int litresNouveau;
  final int horsService;
  final int litresHors;
  final int stockMaintenance;
  final int litresStockMaint;
  final int stockPanne;
  final int litresStockPanne;

  int get _stock => nouveau + horsService + stockMaintenance + stockPanne;

  @override
  Widget build(BuildContext context) {
    final terrain = Row(
      children: [
        _EtatCarte(count: fonctionnel, label: 'Fonctionnel', litres: litresOk, color: const Color(0xFF067647)),
        const SizedBox(width: 8),
        _EtatCarte(count: maintenance, label: 'Maintenance', litres: litresMaint, color: const Color(0xFFB54708)),
        const SizedBox(width: 8),
        _EtatCarte(count: panne, label: 'Panne', litres: litresPanne, color: const Color(0xFFB42318)),
      ],
    );
    final stock = <Widget>[
      if (nouveau > 0)
        _EtatCarte(count: nouveau, label: 'Nouveau', litres: litresNouveau, color: const Color(0xFF0D6B6E)),
      if (stockMaintenance > 0)
        _EtatCarte(count: stockMaintenance, label: 'Maintenance', litres: litresStockMaint, color: const Color(0xFFB54708)),
      if (stockPanne > 0)
        _EtatCarte(count: stockPanne, label: 'Panne', litres: litresStockPanne, color: const Color(0xFFB42318)),
      if (horsService > 0)
        _EtatCarte(count: horsService, label: 'Hors service', litres: litresHors, color: const Color(0xFF667085)),
    ];
    return Column(
      children: [
        Text(
          '$frigos',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w700, height: 1),
        ),
        const SizedBox(height: 4),
        Text(
          'PARC TOTAL FRIGOS',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 0.6),
        ),
        const SizedBox(height: 2),
        Text(
          '${formatLitres(litres)} L',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        if (_stock > 0) ...[
          _Groupe(count: affectes, label: 'affectés', litres: litresAffectes),
          const SizedBox(height: 6),
        ],
        terrain,
        if (_stock > 0) ...[
          const SizedBox(height: 12),
          _Groupe(count: _stock, label: 'non affectés', litres: litres - litresAffectes),
          const SizedBox(height: 6),
          Row(
            children: [
              for (var i = 0; i < stock.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: stock[i]),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _Groupe extends StatelessWidget {
  const _Groupe({required this.count, required this.label, required this.litres});

  final int count;
  final String label;
  final int litres;

  @override
  Widget build(BuildContext context) {
    return Text(
      '$count $label · ${formatLitres(litres)} L'.toUpperCase(),
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 0.4),
    );
  }
}

class _EtatCarte extends StatelessWidget {
  const _EtatCarte({
    required this.count,
    required this.label,
    required this.litres,
    required this.color,
  });

  final int count;
  final String label;
  final int litres;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text('$count', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color)),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            Text('${formatLitres(litres)} L', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.value,
    this.tone = _Tone.neutral,
  });

  final String label;
  final String value;
  final _Tone tone;

  @override
  Widget build(BuildContext context) {
    final color = switch (tone) {
      _Tone.ok => const Color(0xFF1F8A3B),
      _Tone.warn => const Color(0xFFD97808),
      _Tone.bad => const Color(0xFFD12323),
      _Tone.neutral => Theme.of(context).colorScheme.onSurface,
    };
    return Container(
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
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    required this.detail,
    required this.sub,
    this.alert = false,
    this.onTap,
  });

  final String label;
  final String value;
  final String detail;
  final String sub;
  final bool alert;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final border = alert ? const Color(0xFFD12323) : const Color(0xFF0D6B6E);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: border.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 6),
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: value,
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: detail),
                ]),
              ),
              const SizedBox(height: 4),
              Text(sub, style: TextStyle(color: alert ? const Color(0xFFD12323) : null)),
            ],
          ),
        ),
      ),
    );
  }
}
