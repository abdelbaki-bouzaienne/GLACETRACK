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
    final store = widget.store;
    final results = await Future.wait([
      parc
          ? _safe(remoteOrLocal(
              remote: widget.api.cartePointsVente,
              local: store.listCartePoints,
            ))
          : Future.value(<Map<String, dynamic>>[]),
      gros || societe
          ? _safe(remoteOrLocal(
              remote: widget.api.listClients,
              local: store.listClientsArbreLocal,
            ))
          : Future.value(<Map<String, dynamic>>[]),
      gros
          ? _safe(remoteOrLocal(
              remote: widget.api.listContrats,
              local: store.listContrats,
            ))
          : Future.value(<Map<String, dynamic>>[]),
      recs
          ? _safe(remoteOrLocal(
              remote: widget.api.listReclamations,
              local: store.listReclamations,
            ))
          : Future.value(<Map<String, dynamic>>[]),
      inter
          ? _safe(remoteOrLocal(
              remote: widget.api.listInterventions,
              local: () => store.listInterventions(
                    technicienId: u.estTechnicien ? u.id : null,
                  ),
            ))
          : Future.value(<Map<String, dynamic>>[]),
      audits
          ? _safe(remoteOrLocal(
              remote: widget.api.listAudits,
              local: () => store.listAudits(
                    auditeurId: u.estAuditeur ? u.id : null,
                  ),
            ))
          : Future.value(<Map<String, dynamic>>[]),
      societe
          ? _safe(widget.api.listRevendeursGros())
          : Future.value(<Map<String, dynamic>>[]),
      societe
          ? _safe(remoteOrLocal(
              remote: widget.api.listPointsVente,
              local: store.listPointsVente,
            ))
          : Future.value(<Map<String, dynamic>>[]),
    ]);
    List<Map<String, dynamic>>? frigos;
    if (societe) {
      try {
        frigos = await remoteOrLocal(
          remote: widget.api.listRefrigerateurs,
          local: store.listRefrigerateurs,
        );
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
                    ? 'Santé du parc conservateurs sur votre périmètre.'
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
                  label: 'Parc conservateurs & volume',
                  value: '${kpis.total}',
                  detail: ' conservateurs déployés',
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
                  fonctionnel: parc?.fonctionnel.count ?? kpis.fonctionnel,
                  litresOk: parc?.fonctionnel.litres ?? volumes.ok,
                  maintenance: parc?.maintenance.count ?? kpis.maintenance,
                  litresMaint: parc?.maintenance.litres ?? volumes.maintenance,
                  panne: parc?.panne.count ?? kpis.panne,
                  litresPanne: parc?.panne.litres ?? volumes.panne,
                  affectes: parc?.affectes.count ?? kpis.total,
                  litresAffectes: parc?.affectes.litres ?? volumes.total,
                  stockConnu: parc != null,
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
    required this.fonctionnel,
    required this.litresOk,
    required this.maintenance,
    required this.litresMaint,
    required this.panne,
    required this.litresPanne,
    required this.affectes,
    required this.litresAffectes,
    required this.stockConnu,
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
