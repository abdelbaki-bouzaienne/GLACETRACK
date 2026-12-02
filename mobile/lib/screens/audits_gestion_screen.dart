import 'package:flutter/material.dart';

import '../api/client.dart';
import '../db/local_store.dart';
import '../gestion/fields.dart';
import '../net/form_errors.dart';
import '../net/offline.dart';
import '../sync/sync_engine.dart';

class AuditsGestionScreen extends StatefulWidget {
  const AuditsGestionScreen({
    super.key,
    required this.api,
    required this.store,
    required this.sync,
  });

  final ApiClient api;
  final LocalStore store;
  final SyncEngine sync;

  @override
  State<AuditsGestionScreen> createState() => _AuditsGestionScreenState();
}

class _AuditsGestionScreenState extends State<AuditsGestionScreen> {
  late Future<_AuditRefs> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_AuditRefs> _load() async {
    final audits = await remoteOrLocal(
      remote: widget.api.listAudits,
      local: widget.store.listAudits,
    );
    final pdvs = await remoteOrLocal(
      remote: widget.api.listPointsVente,
      local: widget.store.listPointsVente,
    );
    final modeles = await remoteOrLocal(
      remote: widget.api.listModelesAudit,
      local: widget.store.listModelesAudit,
    );
    List<Map<String, dynamic>> users = [];
    try {
      users = await widget.api.listUtilisateurs();
    } catch (e) {
      if (!isOfflineError(e)) rethrow;
    }
    return _AuditRefs(audits, pdvs, modeles, users);
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _plan(_AuditRefs data) async {
    final auditeurs =
        data.users.where((u) => u['profil'] == 'AUDITEUR').toList();
    if (auditeurs.isEmpty || data.modeles.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Hors ligne — auditeurs ou modèles indisponibles. Synchronisez d’abord.',
          ),
        ),
      );
      return;
    }
    String? pdvId;
    String? modeleId =
        data.modeles.isEmpty ? null : data.modeles.first['id'].toString();
    String? auditeurId;
    final ref = TextEditingController(
        text: 'AUD-${todayIso().replaceAll('-', '')}-001');
    final date = TextEditingController(text: todayIso());
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: StatefulBuilder(
          builder: (ctx, setSheet) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Planifier un audit',
                      style: Theme.of(ctx).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  TextField(
                    controller: ref,
                    decoration: const InputDecoration(
                        labelText: 'Référence', border: OutlineInputBorder()),
                  ),
                  ListTile(
                    title: const Text('Point de vente'),
                    subtitle: Text(_label(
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
                  ListTile(
                    title: const Text('Modèle'),
                    subtitle: Text(_label(
                        data.modeles,
                        modeleId,
                        (m) =>
                            m['nom']?.toString() ??
                            m['libelle']?.toString() ??
                            '')),
                    onTap: () async {
                      final row = await pickRow(
                        ctx,
                        title: 'Modèle d’audit',
                        rows: data.modeles,
                        label: (m) =>
                            m['nom']?.toString() ??
                            m['libelle']?.toString() ??
                            m['id'].toString(),
                      );
                      if (row != null)
                        setSheet(() => modeleId = row['id'].toString());
                    },
                  ),
                  ListTile(
                    title: const Text('Auditeur'),
                    subtitle: Text(_label(
                        auditeurs,
                        auditeurId,
                        (u) =>
                            u['nom_complet']?.toString() ??
                            u['identifiant'].toString())),
                    onTap: () async {
                      final row = await pickRow(
                        ctx,
                        title: 'Auditeur',
                        rows: auditeurs,
                        label: (u) => '${u['nom_complet'] ?? u['identifiant']}',
                      );
                      if (row != null)
                        setSheet(() => auditeurId = row['id'].toString());
                    },
                  ),
                  TextField(
                    controller: date,
                    decoration: const InputDecoration(
                      labelText: 'Date planifiée',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Planifier')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (ok != true || pdvId == null || modeleId == null || auditeurId == null) {
      ref.dispose();
      date.dispose();
      return;
    }
    try {
      await onlineOrQueue(
        online: () => widget.api.createAudit({
          'reference': ref.text.trim(),
          'modele_id': modeleId,
          'point_vente_id': pdvId,
          'auditeur_id': auditeurId,
          'date_planifiee': date.text.trim(),
        }),
        queue: () async {
          await widget.sync.queueAuditCreate(
            reference: ref.text.trim(),
            modeleId: modeleId!,
            pointVenteId: pdvId!,
            auditeurId: auditeurId!,
            datePlanifiee: date.text.trim(),
          );
          return {};
        },
      );
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(formErrorMessage(e))),
        );
      }
    }
    ref.dispose();
    date.dispose();
  }

  String _label(
    List<Map<String, dynamic>> rows,
    String? id,
    String Function(Map<String, dynamic>) label,
  ) {
    if (id == null) return 'Choisir…';
    for (final r in rows) {
      if (r['id'].toString() == id) {
        final text = label(r);
        return text.isEmpty ? 'Choisir…' : text;
      }
    }
    return 'Choisir…';
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_AuditRefs>(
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
                    ? 'Hors ligne — aucun audit local. Synchronisez d’abord.'
                    : '${snap.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final data = snap.data!;
        final pdvNom = {
          for (final p in data.pdvs)
            p['id'].toString(): '${p['code']} — ${p['nom']}'
        };
        return Stack(
          children: [
            RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(0, 8, 0, 88),
                itemCount: data.audits.isEmpty ? 1 : data.audits.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  if (data.audits.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                          'Aucun audit. Planifiez-en un pour un point de vente.'),
                    );
                  }
                  final a = data.audits[i];
                  return ListTile(
                    title: Text(a['reference']?.toString() ?? ''),
                    subtitle: Text(
                      '${a['statut'] ?? ''} · ${a['date_planifiee'] ?? ''}\n'
                      '${pdvNom[a['point_vente_id']?.toString()] ?? ''}',
                    ),
                    isThreeLine: true,
                    trailing: a['statut'] == 'PLANIFIE'
                        ? IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              final ok = await confirmAction(
                                  context, 'Supprimer cet audit planifié ?');
                              if (!ok) return;
                              try {
                                await widget.api
                                    .deleteAudit(a['id'].toString());
                                _reload();
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(formErrorMessage(e))));
                                }
                              }
                            },
                          )
                        : null,
                  );
                },
              ),
            ),
            Positioned(
              right: 16,
              bottom: 16,
              child: FloatingActionButton.extended(
                onPressed: () => _plan(data),
                icon: const Icon(Icons.add),
                label: const Text('Planifier'),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AuditRefs {
  _AuditRefs(this.audits, this.pdvs, this.modeles, this.users);
  final List<Map<String, dynamic>> audits;
  final List<Map<String, dynamic>> pdvs;
  final List<Map<String, dynamic>> modeles;
  final List<Map<String, dynamic>> users;
}
