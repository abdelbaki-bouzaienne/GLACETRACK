import 'package:flutter/material.dart';

import '../api/client.dart';
import '../gestion/fields.dart';
import '../models/session_user.dart';
import '../net/form_errors.dart';
import '../net/offline.dart';
import '../sync/sync_engine.dart';
import '../widgets/existing_photos.dart';

class FrigoFormScreen extends StatefulWidget {
  const FrigoFormScreen({
    super.key,
    required this.api,
    required this.sync,
    required this.user,
    this.existing,
  });

  final ApiClient api;
  final SyncEngine sync;
  final SessionUser user;
  final Map<String, dynamic>? existing;

  @override
  State<FrigoFormScreen> createState() => _FrigoFormScreenState();
}

class _FrigoFormScreenState extends State<FrigoFormScreen> {
  late final TextEditingController _serie;
  late final TextEditingController _date;
  String _etat = 'FONCTIONNEL';
  String? _modeleId;
  String? _modeleLabel;
  String? _grosId;
  String? _grosLabel;
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _loaded;
  List<Map<String, dynamic>> _modeles = [];
  List<Map<String, dynamic>> _gros = [];

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _serie = TextEditingController(text: e?['numero_serie']?.toString() ?? '');
    final date = e?['date_acquisition']?.toString() ?? '';
    _date = TextEditingController(
        text: date.length >= 10 ? date.substring(0, 10) : '');
    _etat = e?['etat']?.toString() ?? 'FONCTIONNEL';
    _modeleId = e?['modele_id']?.toString();
    _grosId = e?['revendeur_gros_id']?.toString();
    _load();
  }

  Future<void> _load() async {
    String? loadError;
    if (_editing) {
      try {
        final full = await widget.api
            .getRefrigerateur(widget.existing!['id'].toString());
        if (!mounted) return;
        _loaded = full;
        _etat = full['etat']?.toString() ?? _etat;
        _modeleId = full['modele_id']?.toString() ?? _modeleId;
        _grosId = full['revendeur_gros_id']?.toString() ?? _grosId;
        final date = full['date_acquisition']?.toString() ?? '';
        if (date.length >= 10) _date.text = date.substring(0, 10);
        final serie = full['numero_serie']?.toString() ?? '';
        if (serie.isNotEmpty) _serie.text = serie;
      } catch (e) {
        if (isOfflineError(e)) {
          _loaded = widget.existing;
        } else {
          loadError = formErrorMessage(e);
        }
      }
    }
    try {
      final modeles = await remoteOrLocal(
        remote: widget.api.listModeles,
        local: widget.sync.store.listModelesLocal,
      );
      List<Map<String, dynamic>> gros = [];
      if (!widget.user.estResponsableGros) {
        gros = await remoteOrLocal(
          remote: widget.api.listRevendeursGros,
          local: widget.sync.store.listRevendeursGrosLocal,
        );
      }
      if (!mounted) return;
      setState(() {
        _modeles = modeles;
        _gros = gros;
        _modeleLabel = _find(modeles, _modeleId,
            (m) => '${m['marque']} ${m['modele']} (${m['volume_litres']} L)');
        _grosLabel = _find(
            gros, _grosId, (g) => '${g['code']} — ${g['raison_sociale']}');
        _error = loadError ??
            (modeles.isEmpty
                ? 'Hors ligne — synchronisez une fois pour charger les modèles.'
                : null);
      });
    } catch (e) {
      if (mounted) setState(() => _error = formErrorMessage(e));
    }
  }

  String? _find(
    List<Map<String, dynamic>> rows,
    String? id,
    String Function(Map<String, dynamic>) label,
  ) {
    if (id == null) return null;
    for (final r in rows) {
      if (r['id'].toString() == id) return label(r);
    }
    return null;
  }

  @override
  void dispose() {
    _serie.dispose();
    _date.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_modeleId == null) {
      setState(() => _error = 'Choisissez un modèle');
      return;
    }
    if (!_editing && _serie.text.trim().isEmpty) {
      setState(() => _error = 'Le numéro de série est obligatoire');
      return;
    }
    if (!_editing && !widget.user.estResponsableGros && _grosId == null) {
      setState(() => _error = 'Choisissez le revendeur gros');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final date = blankToNull(_date.text);
      if (_editing) {
        await onlineOrQueue(
          online: () => widget.api.patchRefrigerateur(
            widget.existing!['id'].toString(),
            {
              'etat': _etat,
              'modele_id': _modeleId,
              if (date != null) 'date_acquisition': date,
              'version': versionOf(_loaded ?? widget.existing!),
            },
          ),
          queue: () async {
            await widget.sync.queueFrigoUpdate(
              id: widget.existing!['id'].toString(),
              version: versionOf(_loaded ?? widget.existing!),
              etat: _etat,
              modeleId: _modeleId,
              dateAcquisition: date,
            );
            return {};
          },
        );
      } else {
        await onlineOrQueue(
          online: () => widget.api.createRefrigerateur({
            'numero_serie': _serie.text.trim(),
            'modele_id': _modeleId,
            'etat': _etat,
            if (date != null) 'date_acquisition': date,
            if (!widget.user.estResponsableGros) 'revendeur_gros_id': _grosId,
          }),
          queue: () async {
            await widget.sync.queueFrigoCreate(
              numeroSerie: _serie.text.trim(),
              modeleId: _modeleId!,
              etat: _etat,
              dateAcquisition: date,
              revendeurGrosId: widget.user.estResponsableGros
                  ? widget.user.revendeurGrosId
                  : _grosId,
            );
            return {};
          },
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = formErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await confirmAction(
      context,
      'Supprimer le conservateur ${_serie.text.trim()} ? Impossible s’il est encore affecté.',
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await widget.api.deleteRefrigerateur(widget.existing!['id'].toString());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = formErrorMessage(
            e,
            offlineHint:
                'Hors ligne — suppression impossible. Reconnectez-vous puis réessayez.',
          ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.existing?['id']?.toString();
    return Scaffold(
      appBar:
          AppBar(title: Text(_editing ? 'Modifier le conservateur' : 'Nouveau conservateur')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) ...[
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 12),
          ],
          if (_editing && _serie.text.trim().isNotEmpty) ...[
            Text(_serie.text.trim(),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
          ],
          if (!_editing)
            TextField(
              controller: _serie,
              decoration: const InputDecoration(
                labelText: 'N° série',
                border: OutlineInputBorder(),
              ),
            ),
          if (!_editing) const SizedBox(height: 12),
          if (!_editing && !widget.user.estResponsableGros)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Revendeur gros'),
              subtitle: Text(_grosLabel ?? 'Choisir…'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final row = await pickRow(
                  context,
                  title: 'Revendeur gros',
                  rows: _gros,
                  label: (g) => '${g['code']} — ${g['raison_sociale']}',
                );
                if (row == null) return;
                setState(() {
                  _grosId = row['id'].toString();
                  _grosLabel = '${row['code']} — ${row['raison_sociale']}';
                });
              },
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Modèle'),
            subtitle: Text(_modeleLabel ?? 'Choisir…'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final row = await pickRow(
                context,
                title: 'Modèle',
                rows: _modeles,
                label: (m) =>
                    '${m['marque']} ${m['modele']} · ${m['volume_litres']} L',
              );
              if (row == null) return;
              setState(() {
                _modeleId = row['id'].toString();
                _modeleLabel =
                    '${row['marque']} ${row['modele']} (${row['volume_litres']} L)';
              });
            },
          ),
          TextField(
            controller: _date,
            decoration: const InputDecoration(
              labelText: 'Date d’acquisition (AAAA-MM-JJ)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          LabeledDropdown(
            label: 'État',
            value: _etat,
            items: frigoEtats,
            onChanged: (v) => setState(() => _etat = v),
          ),
          if (!_editing) ...[
            const SizedBox(height: 8),
            const Text(
                'Le conservateur est créé sans point de vente. Affectez-le ensuite.'),
          ],
          const SizedBox(height: 16),
          SaveBar(
            busy: _busy,
            label: 'Enregistrer',
            onSave: _save,
            onDelete: _editing ? _delete : null,
          ),
          if (id != null) ...[
            const SizedBox(height: 24),
            Text('Photos', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                PhotoSlot(
                  sync: widget.sync,
                  categorie: 'EMPLACEMENT',
                  linkField: 'refrigerateur_id',
                  linkId: id,
                  label: 'Emplacement',
                ),
                PhotoSlot(
                  sync: widget.sync,
                  categorie: 'REFRIGERATEUR',
                  linkField: 'refrigerateur_id',
                  linkId: id,
                  label: 'Vue du conservateur',
                ),
                PhotoSlot(
                  sync: widget.sync,
                  categorie: 'PLAQUE',
                  linkField: 'refrigerateur_id',
                  linkId: id,
                  label: 'Plaque',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
