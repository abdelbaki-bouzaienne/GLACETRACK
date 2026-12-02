import 'package:flutter/material.dart';

import '../api/client.dart';
import '../db/local_store.dart';
import '../net/form_errors.dart';
import '../net/offline.dart';
import '../sync/sync_engine.dart';
import '../widgets/existing_photos.dart';

class ReclamationFormScreen extends StatefulWidget {
  const ReclamationFormScreen({
    super.key,
    required this.store,
    required this.sync,
    this.api,
  });

  final LocalStore store;
  final SyncEngine sync;
  final ApiClient? api;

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
    if (widget.api != null) {
      try {
        final affs = await widget.api!.listAffectations();
        final pdvs = await widget.api!.listPointsVente();
        final frigos = await widget.api!.listRefrigerateurs();
        final pdvNom = {
          for (final p in pdvs) p['id'].toString(): p['nom']?.toString() ?? ''
        };
        final serie = {
          for (final f in frigos)
            f['id'].toString(): f['numero_serie']?.toString() ?? '',
        };
        setState(() {
          _affs = [
            for (final a in affs)
              {
                ...a,
                '_label':
                    '${serie[a['refrigerateur_id'].toString()] ?? 'Conservateur'} · ${pdvNom[a['point_vente_id'].toString()] ?? 'PdV'}',
              },
          ];
          if (_affs.isNotEmpty) _affId = _affs.first['id'].toString();
        });
        return;
      } catch (_) {}
    }
    final affs = await widget.store.listAffectations();
    final actives = affs.where((a) {
      final s = (a['statut'] as String?)?.toUpperCase();
      return s == null || s == 'ACTIVE' || s == 'AFFECTE' || s == 'LIVREE';
    }).toList();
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
      var queued = false;
      final created = widget.api == null
          ? <String, dynamic>{
              'id': await widget.sync.queueReclamation(
                affectationId: _affId!,
                description: _desc.text.trim(),
              ),
            }
          : await onlineOrQueue(
              online: () => widget.api!.createReclamation({
                'reference': 'PAN-${DateTime.now().millisecondsSinceEpoch}',
                'affectation_id': _affId,
                'description': _desc.text.trim(),
                'priorite': 'NORMALE',
              }),
              queue: () async {
                queued = true;
                final id = await widget.sync.queueReclamation(
                  affectationId: _affId!,
                  description: _desc.text.trim(),
                );
                return {'id': id};
              },
            );
      setState(() {
        _createdId = created['id'].toString();
        _status = queued || widget.api == null
            ? 'Hors ligne — panne en file. Ajoutez les photos.'
            : 'Panne enregistrée — ajoutez les photos';
      });
    } catch (e) {
      setState(() => _status = formErrorMessage(e));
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
              child: Text(_status!,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Affectation conservateur',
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
                          a['_label']?.toString() ??
                              (a['refrigerateur_id'] as String?)
                                  ?.substring(0, 8) ??
                              '?',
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
              child: Text(widget.api == null
                  ? 'Enregistrer hors-ligne'
                  : 'Enregistrer'),
            )
          else ...[
            PhotoSlot(
              sync: widget.sync,
              categorie: 'REPARATION',
              linkField: 'reclamation_id',
              linkId: _createdId!,
              label: 'Photo panne',
            ),
            const SizedBox(height: 8),
            PhotoSlot(
              sync: widget.sync,
              categorie: 'REFRIGERATEUR',
              linkField: 'reclamation_id',
              linkId: _createdId!,
              label: 'Vue conservateur',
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
