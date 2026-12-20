import 'dart:convert';

import 'package:flutter/material.dart';

import '../db/local_store.dart';
import '../net/form_errors.dart';
import '../sync/sync_engine.dart';
import '../widgets/existing_photos.dart';

class AuditDetailScreen extends StatefulWidget {
  const AuditDetailScreen({
    super.key,
    required this.store,
    required this.sync,
    required this.auditId,
  });

  final LocalStore store;
  final SyncEngine sync;
  final String auditId;

  @override
  State<AuditDetailScreen> createState() => _AuditDetailScreenState();
}

class _AuditDetailScreenState extends State<AuditDetailScreen> {
  Map<String, dynamic>? _payload;
  List<Map<String, dynamic>> _criteres = [];
  Map<String, String> _answers = {};
  bool _busy = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final row = await widget.store.getAudit(widget.auditId);
    if (row == null) return;
    final payload =
        Map<String, dynamic>.from(jsonDecode(row['payload_json'] as String) as Map);
    final modeleId = payload['modele_id'] as String? ?? '';
    final criteres = await widget.store.listCriteres(modeleId);
    final resultats = await widget.store.listResultats(widget.auditId);
    final answers = <String, String>{};
    for (final r in resultats) {
      answers[r['critere_id'] as String] = r['resultat'] as String? ?? '';
    }
    setState(() {
      _payload = payload;
      _criteres = criteres;
      _answers = answers;
    });
  }

  Future<void> _setResultat(String critereId, String resultat) async {
    setState(() => _busy = true);
    try {
      await widget.sync.queueResultatAudit(
        auditId: widget.auditId,
        critereId: critereId,
        resultat: resultat,
        gravite: resultat == 'NON_CONFORME' ? 'MAJEURE' : null,
      );
      setState(() {
        _answers[critereId] = resultat;
        _status = 'Critère enregistré (offline)';
      });
    } catch (e) {
      setState(() => _status = formErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cloturer() async {
    if (_payload == null) return;
    setState(() => _busy = true);
    try {
      final version = (_payload!['version'] as int?) ?? 1;
      await widget.sync.queueAuditUpdate(
        id: widget.auditId,
        version: version,
        statut: 'TERMINE',
        dateRealisation: DateTime.now().toUtc(),
      );
      await _load();
      setState(() => _status = 'Audit clôturé (file sync)');
    } catch (e) {
      setState(() => _status = formErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_payload == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(_payload!['reference']?.toString() ?? 'Audit'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_status!, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          Text('Statut : ${_payload!['statut']}'),
          Text('Planifié : ${_payload!['date_planifiee'] ?? '—'}'),
          const SizedBox(height: 8),
          PhotoSlot(
            sync: widget.sync,
            categorie: 'AUDIT',
            linkField: 'audit_id',
            linkId: widget.auditId,
            label: 'Photo audit',
          ),
          const Divider(height: 32),
          Text('Checklist', style: Theme.of(context).textTheme.titleMedium),
          if (_criteres.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Aucun critère local — synchronisez les modèles d’audit.'),
            ),
          ..._criteres.map((c) {
            final id = c['id'] as String;
            final current = _answers[id];
            return Card(
              margin: const EdgeInsets.symmetric(vertical: 6),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${c['libelle']} — ${c['code']}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final v in [
                          'CONFORME',
                          'NON_CONFORME',
                          'NON_APPLICABLE',
                        ])
                          ChoiceChip(
                            label: Text(v == 'NON_APPLICABLE' ? 'N/A' : v),
                            selected: current == v,
                            onSelected: _busy
                                ? null
                                : (_) => _setResultat(id, v),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _cloturer,
            child: const Text('Clôturer l’audit'),
          ),
        ],
      ),
    );
  }
}
