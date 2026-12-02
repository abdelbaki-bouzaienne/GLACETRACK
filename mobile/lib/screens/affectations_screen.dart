import 'package:flutter/material.dart';

import '../api/client.dart';
import '../db/local_store.dart';
import '../gestion/fields.dart';
import '../models/session_user.dart';
import '../net/form_errors.dart';
import '../net/offline.dart';
import '../sync/sync_engine.dart';

class AffectationsScreen extends StatefulWidget {
  const AffectationsScreen({
    super.key,
    required this.api,
    required this.store,
    required this.sync,
    required this.user,
  });

  final ApiClient api;
  final LocalStore store;
  final SyncEngine sync;
  final SessionUser user;

  @override
  State<AffectationsScreen> createState() => _AffectationsScreenState();
}

class _AffectationsScreenState extends State<AffectationsScreen> {
  late Future<_AffData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_AffData> _load() async {
    final store = widget.store;
    final aff = await remoteOrLocal(
      remote: widget.api.listAffectations,
      local: store.listAffectations,
    );
    final pdvs = await remoteOrLocal(
      remote: widget.api.listPointsVente,
      local: store.listPointsVente,
    );
    final frigos = await remoteOrLocal(
      remote: widget.api.listRefrigerateurs,
      local: store.listRefrigerateurs,
    );
    return _AffData(aff, pdvs, frigos);
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _act(Future<void> Function() run) async {
    try {
      await run();
      _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(formErrorMessage(e))),
      );
    }
  }

  Future<void> _create(_AffData data) async {
    final pris = {for (final a in data.aff) a['refrigerateur_id'].toString()};
    final libres =
        data.frigos.where((f) => !pris.contains(f['id'].toString())).toList();
    String? frigoId;
    String? pdvId;
    final date = TextEditingController(text: todayIso());
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: StatefulBuilder(
          builder: (ctx, setSheet) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Affecter un conservateur',
                      style: Theme.of(ctx).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  ListTile(
                    title: const Text('Conservateur non affecté'),
                    subtitle: Text(_name(libres, frigoId,
                        (f) => f['numero_serie']?.toString() ?? '')),
                    onTap: () async {
                      final row = await pickRow(
                        ctx,
                        title: 'Conservateur',
                        rows: libres,
                        label: (f) => '${f['numero_serie']} · ${f['etat']}',
                      );
                      if (row != null)
                        setSheet(() => frigoId = row['id'].toString());
                    },
                  ),
                  ListTile(
                    title: const Text('Point de vente'),
                    subtitle: Text(_name(
                        data.pdvs, pdvId, (p) => '${p['code']} — ${p['nom']}')),
                    onTap: () async {
                      final row = await pickRow(
                        ctx,
                        title: 'Point de vente',
                        rows: data.pdvs,
                        label: (p) => '${p['code']} — ${p['nom']}',
                      );
                      if (row != null)
                        setSheet(() => pdvId = row['id'].toString());
                    },
                  ),
                  TextField(
                    controller: date,
                    decoration: const InputDecoration(
                      labelText: 'Date de début',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.user.estResponsableGros
                        ? 'Création gros : confirmation et exécution sont marquées tout de suite.'
                        : 'La société propose la livraison. Le revendeur gros confirmera puis exécutera.',
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Affecter'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (ok != true || frigoId == null || pdvId == null) {
      date.dispose();
      return;
    }
    final debut = date.text.trim();
    date.dispose();
    await _act(() async {
      await onlineOrQueue(
        online: () => widget.api.createAffectation({
          'refrigerateur_id': frigoId,
          'point_vente_id': pdvId,
          'date_debut': debut,
        }),
        queue: () async {
          await widget.sync.queueAffectationCreate(
            refrigerateurId: frigoId!,
            pointVenteId: pdvId!,
            dateDebut: debut,
          );
          return {};
        },
      );
    });
  }

  String _name(
    List<Map<String, dynamic>> rows,
    String? id,
    String Function(Map<String, dynamic>) label,
  ) {
    if (id == null) return 'Choisir…';
    for (final r in rows) {
      if (r['id'].toString() == id) return label(r);
    }
    return 'Choisir…';
  }

  @override
  Widget build(BuildContext context) {
    final write = widget.user.canWriteParc;
    final gros = widget.user.estResponsableGros;
    return FutureBuilder<_AffData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                isOfflineError(snap.error!)
                    ? 'Hors ligne — aucune affectation locale. Synchronisez d’abord.'
                    : '${snap.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final data = snap.data!;
        final serie = {
          for (final f in data.frigos)
            f['id'].toString(): f['numero_serie']?.toString() ?? ''
        };
        final pdv = {
          for (final p in data.pdvs)
            p['id'].toString(): '${p['code']} — ${p['nom']}'
        };
        return Stack(
          children: [
            RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(0, 8, 0, 88),
                itemCount: data.aff.isEmpty ? 1 : data.aff.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  if (data.aff.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Aucune affectation active.'),
                    );
                  }
                  final a = data.aff[i];
                  final ouverte = a['periode_fin'] == null;
                  final id = a['id'].toString();
                  return ListTile(
                    title: Text(
                        serie[a['refrigerateur_id'].toString()] ?? 'Conservateur'),
                    subtitle: Text(
                      '${pdv[a['point_vente_id'].toString()] ?? 'Point de vente'}\n'
                      'depuis ${a['periode_debut'] ?? '—'}'
                      '${a['confirme_le'] == null ? '' : ' · confirmée'}'
                      '${a['execute_le'] == null ? '' : ' · exécutée'}',
                    ),
                    isThreeLine: true,
                    trailing: write && ouverte
                        ? PopupMenuButton<String>(
                            onSelected: (action) async {
                              if (action == 'confirmer') {
                                await _act(
                                    () => widget.api.confirmerAffectation(id));
                              } else if (action == 'executer') {
                                await _act(
                                    () => widget.api.executerAffectation(id));
                              } else if (action == 'cloturer') {
                                await _act(
                                    () => widget.api.cloturerAffectation(id, {
                                          'date_fin': todayIso(),
                                          'version': versionOf(a),
                                        }));
                              } else if (action == 'supprimer') {
                                final ok = await confirmAction(
                                  context,
                                  'Supprimer cette affectation ? Si un historique existe, clôturez-la.',
                                );
                                if (ok)
                                  await _act(
                                      () => widget.api.deleteAffectation(id));
                              }
                            },
                            itemBuilder: (_) => [
                              if (gros && a['confirme_le'] == null)
                                const PopupMenuItem(
                                    value: 'confirmer',
                                    child: Text('Confirmer')),
                              if (gros && a['execute_le'] == null)
                                const PopupMenuItem(
                                    value: 'executer', child: Text('Exécuter')),
                              const PopupMenuItem(
                                  value: 'cloturer', child: Text('Clôturer')),
                              const PopupMenuItem(
                                  value: 'supprimer', child: Text('Supprimer')),
                            ],
                          )
                        : null,
                  );
                },
              ),
            ),
            if (write)
              Positioned(
                right: 16,
                bottom: 16,
                child: FloatingActionButton.extended(
                  onPressed: () => _create(data),
                  icon: const Icon(Icons.add),
                  label: const Text('Affecter'),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _AffData {
  _AffData(this.aff, this.pdvs, this.frigos);
  final List<Map<String, dynamic>> aff;
  final List<Map<String, dynamic>> pdvs;
  final List<Map<String, dynamic>> frigos;
}
