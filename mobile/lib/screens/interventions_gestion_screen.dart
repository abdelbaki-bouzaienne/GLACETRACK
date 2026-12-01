import 'package:flutter/material.dart';

import '../api/client.dart';
import '../gestion/fields.dart';

class InterventionsGestionScreen extends StatefulWidget {
  const InterventionsGestionScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<InterventionsGestionScreen> createState() =>
      _InterventionsGestionScreenState();
}

class _InterventionsGestionScreenState
    extends State<InterventionsGestionScreen> {
  late Future<_InterData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_InterData> _load() async {
    final rows = await widget.api.listInterventions();
    final users = await widget.api.listUtilisateurs();
    final affs = await widget.api.listAffectations();
    final frigos = await widget.api.listRefrigerateurs();
    final pdvs = await widget.api.listPointsVente();
    final recs = await widget.api.listReclamations();
    return _InterData(rows, users, affs, frigos, pdvs, recs);
  }

  void _reload() => setState(() => _future = _load());

  String _affLabel(_InterData data, String? id) {
    Map<String, dynamic>? aff;
    for (final a in data.affs) {
      if (a['id'].toString() == id) aff = a;
    }
    if (aff == null) return 'Affectation';
    final serie = data.frigos
        .where((f) => f['id'].toString() == aff!['refrigerateur_id'].toString())
        .map((f) => f['numero_serie']?.toString() ?? '')
        .firstOrNull;
    final pdv = data.pdvs
        .where((p) => p['id'].toString() == aff!['point_vente_id'].toString())
        .map((p) => p['nom']?.toString() ?? '')
        .firstOrNull;
    return '${serie ?? 'Conservateur'} · ${pdv ?? 'PdV'}';
  }

  Future<void> _create(_InterData data) async {
    final techs = data.users.where((u) => u['profil'] == 'TECHNICIEN').toList();
    String? affId;
    String? techId;
    String? recId;
    var type = 'CORRECTIVE';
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
                  Text('Planifier une intervention',
                      style: Theme.of(ctx).textTheme.titleMedium),
                  ListTile(
                    title: const Text('Affectation'),
                    subtitle: Text(
                        affId == null ? 'Choisir…' : _affLabel(data, affId)),
                    onTap: () async {
                      final row = await pickRow(
                        ctx,
                        title: 'Affectation',
                        rows: data.affs,
                        label: (a) => _affLabel(data, a['id'].toString()),
                      );
                      if (row != null)
                        setSheet(() => affId = row['id'].toString());
                    },
                  ),
                  ListTile(
                    title: const Text('Technicien'),
                    subtitle:
                        Text(techId == null ? 'Choisir…' : _nom(techs, techId)),
                    onTap: () async {
                      final row = await pickRow(
                        ctx,
                        title: 'Technicien',
                        rows: techs,
                        label: (u) =>
                            u['nom_complet']?.toString() ??
                            u['identifiant'].toString(),
                      );
                      if (row != null)
                        setSheet(() => techId = row['id'].toString());
                    },
                  ),
                  ListTile(
                    title: const Text('Réclamation (optionnel)'),
                    subtitle: Text(recId == null
                        ? 'Aucune'
                        : _nom(data.recs, recId, 'reference')),
                    onTap: () async {
                      final row = await pickRow(
                        ctx,
                        title: 'Réclamation',
                        rows: data.recs,
                        label: (r) => r['reference']?.toString() ?? '',
                      );
                      if (row != null)
                        setSheet(() => recId = row['id'].toString());
                    },
                  ),
                  LabeledDropdown(
                    label: 'Type',
                    value: type,
                    items: interventionTypes,
                    onChanged: (v) => setSheet(() => type = v),
                  ),
                  const SizedBox(height: 12),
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
    if (ok != true || affId == null || techId == null) {
      date.dispose();
      return;
    }
    try {
      await widget.api.createIntervention({
        'affectation_id': affId,
        'technicien_id': techId,
        'type_intervention': type,
        'date_planifiee': date.text.trim(),
        if (recId != null) 'reclamation_id': recId,
      });
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
    date.dispose();
  }

  String _nom(List<Map<String, dynamic>> rows, String? id,
      [String field = 'nom_complet']) {
    for (final r in rows) {
      if (r['id'].toString() == id) {
        return r[field]?.toString() ?? r['identifiant']?.toString() ?? '';
      }
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_InterData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) return Center(child: Text('${snap.error}'));
        final data = snap.data!;
        return Stack(
          children: [
            RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(0, 8, 0, 88),
                itemCount: data.rows.isEmpty ? 1 : data.rows.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  if (data.rows.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Aucune intervention.'),
                    );
                  }
                  final r = data.rows[i];
                  return ListTile(
                    leading: const Icon(Icons.build),
                    title: Text('${r['type_intervention']} · ${r['statut']}'),
                    subtitle: Text(
                      '${r['date_planifiee'] ?? '—'} · ${_nom(data.users, r['technicien_id']?.toString())}',
                    ),
                  );
                },
              ),
            ),
            Positioned(
              right: 16,
              bottom: 16,
              child: FloatingActionButton.extended(
                onPressed: () => _create(data),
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

class _InterData {
  _InterData(
      this.rows, this.users, this.affs, this.frigos, this.pdvs, this.recs);
  final List<Map<String, dynamic>> rows;
  final List<Map<String, dynamic>> users;
  final List<Map<String, dynamic>> affs;
  final List<Map<String, dynamic>> frigos;
  final List<Map<String, dynamic>> pdvs;
  final List<Map<String, dynamic>> recs;
}
