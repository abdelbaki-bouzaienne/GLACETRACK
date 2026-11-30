import 'package:flutter/material.dart';

import '../db/local_store.dart';
import '../sync/sync_engine.dart';
import '../widgets/photo_queue_button.dart';

class ReclamationFormScreen extends StatefulWidget {
  const ReclamationFormScreen({
    super.key,
    required this.store,
    required this.sync,
  });

  final LocalStore store;
  final SyncEngine sync;

  @override
  State<ReclamationFormScreen> createState() => _ReclamationFormScreenState();
}

class _ReclamationFormScreenState extends State<ReclamationFormScreen> {
  List<Map<String, dynamic>> _affs = [];
  String? _affId;
  final _desc = TextEditingController();
  String? _createdId;
  String? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final affs = await widget.store.listAffectations();
    // Préférer affectations actives si le champ est présent
    final actives = affs
        .where((a) {
          final s = (a['statut'] as String?)?.toUpperCase();
          return s == null || s == 'ACTIVE' || s == 'AFFECTE' || s == 'LIVREE';
        })
        .toList();
    setState(() {
      _affs = actives.isEmpty ? affs : actives;
      if (_affs.isNotEmpty) _affId = _affs.first['id'] as String;
    });
  }

  Future<void> _submit() async {
    if (_affId == null || _desc.text.trim().isEmpty) {
      setState(() => _status = 'Choisir une affectation et décrire la panne');
      return;
    }
    setState(() => _busy = true);
    try {
      final id = await widget.sync.queueReclamation(
        affectationId: _affId!,
        description: _desc.text.trim(),
      );
      setState(() {
        _createdId = id;
        _status = 'Réclamation créée en file offline — ajoutez des photos';
      });
    } catch (e) {
      setState(() => _status = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Déclarer une panne')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_status!, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Affectation frigo',
              border: OutlineInputBorder(),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: _affId,
                items: _affs
                    .map(
                      (a) => DropdownMenuItem(
                        value: a['id'] as String,
                        child: Text(
                          '${(a['refrigerateur_id'] as String?)?.substring(0, 8) ?? '?'} @ PV ${(a['point_vente_id'] as String?)?.substring(0, 8) ?? '?'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: _createdId != null
                    ? null
                    : (v) => setState(() => _affId = v),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _desc,
            enabled: _createdId == null,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Description de la panne',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          if (_createdId == null)
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: const Text('Enregistrer hors-ligne'),
            )
          else ...[
            PhotoQueueButton(
              sync: widget.sync,
              categorie: 'REPARATION',
              linkField: 'reclamation_id',
              linkId: _createdId!,
              label: 'Photo de la panne',
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Terminé'),
            ),
          ],
        ],
      ),
    );
  }
}
