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
  late final TextEditingController _dateAffectation;
  String _etat = 'FONCTIONNEL';
  String? _modeleId;
  String? _modeleLabel;
  String? _grosId;
  String? _grosLabel;
  String? _pdvId;
  String? _pdvLabel;
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _loaded;
  List<Map<String, dynamic>> _modeles = [];
  List<Map<String, dynamic>> _gros = [];
  List<Map<String, dynamic>> _pdvs = [];
  List<Map<String, dynamic>> _pdvsFiltered = [];

  bool get _editing => widget.existing != null;
  bool get _canAffectOnCreate =>
      !_editing && widget.user.canWriteParc;

  String get _today => DateTime.now().toIso8601String().substring(0, 10);

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _serie = TextEditingController(text: e?['numero_serie']?.toString() ?? '');
    final date = e?['date_acquisition']?.toString() ?? '';
    _date = TextEditingController(
        text: date.length >= 10 ? date.substring(0, 10) : '');
    _dateAffectation = TextEditingController(text: _today);
    _etat = e?['etat']?.toString() ?? 'FONCTIONNEL';
    _modeleId = e?['modele_id']?.toString();
    _grosId = e?['revendeur_gros_id']?.toString();
    _load();
  }

  static bool _isActif(Map<String, dynamic> row) {
    final a = row['actif'];
    if (a == null) return true;
    if (a is bool) return a;
    if (a is num) return a != 0;
    final s = a.toString().trim().toLowerCase();
    return s != 'false' && s != '0' && s != 'f' && s != 'non' && s != 'off';
  }

  Future<void> _applyLists({
    required List<Map<String, dynamic>> modeles,
    required List<Map<String, dynamic>> gros,
    required List<Map<String, dynamic>> pdvs,
    String? loadError,
  }) async {
    if (!mounted) return;
    final actifs = pdvs.where(_isActif).toList(growable: false);
    final usable = actifs.isNotEmpty ? actifs : pdvs;
    setState(() {
      _modeles = modeles;
      _gros = gros;
      _pdvs = usable;
      _pdvsFiltered = _filterPdvs(usable, _grosId);
      _modeleLabel = _find(modeles, _modeleId, _modeleItemLabel);
      _grosLabel = _find(
          gros, _grosId, (g) => '${g['raison_sociale']} — ${g['code']}');
      _error = loadError ??
          (modeles.isEmpty
              ? 'Aucun modèle en cache — synchronisez une fois en ligne.'
              : (usable.isEmpty && _canAffectOnCreate
                  ? 'Aucun point de vente en cache — synchronisez une fois en ligne.'
                  : null));
    });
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
        _loaded = widget.existing;
        if (!isOfflineError(e)) loadError = formErrorMessage(e);
      }
    }

    // 1) Local d’abord — UI utilisable immédiatement hors ligne.
    try {
      await widget.sync.store.backfillReferentiels();
      final modeles = await widget.sync.store.listModelesLocal();
      final gros = widget.user.estResponsableGros
          ? <Map<String, dynamic>>[]
          : await widget.sync.store.listRevendeursGrosLocal();
      final pdvs = _canAffectOnCreate
          ? await widget.sync.store.listPointsVente()
          : <Map<String, dynamic>>[];
      await _applyLists(
        modeles: modeles,
        gros: gros,
        pdvs: pdvs,
        loadError: loadError,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = formErrorMessage(
              e,
              offlineHint:
                  'Cache local illisible — synchronisez une fois en ligne.',
            ));
      }
    }

    // 2) Rafraîchissement réseau optionnel (timeout court, ignore les erreurs).
    try {
      final modeles = await remoteOrLocal(
        remote: () async {
          final rows = await widget.api.listModeles();
          await widget.sync.store.replaceModelesRefrigerateur(rows);
          return rows;
        },
        local: widget.sync.store.listModelesLocal,
      );
      final gros = widget.user.estResponsableGros
          ? <Map<String, dynamic>>[]
          : await remoteOrLocal(
              remote: widget.api.listRevendeursGros,
              local: widget.sync.store.listRevendeursGrosLocal,
            );
      final pdvs = _canAffectOnCreate
          ? await remoteOrLocal(
              remote: widget.api.listPointsVente,
              local: widget.sync.store.listPointsVente,
            )
          : <Map<String, dynamic>>[];
      await _applyLists(
        modeles: modeles,
        gros: gros,
        pdvs: pdvs,
        loadError: loadError,
      );
    } catch (_) {
      /* déjà affiché depuis le cache local */
    }
  }

  static String _modeleItemLabel(Map<String, dynamic> m) {
    final marque = m['marque']?.toString().trim() ?? '';
    var modele = m['modele']?.toString().trim() ?? '';
    final modeleLower = modele.toLowerCase();
    if (modeleLower == 'modèle' || modeleLower == 'modele') modele = '';
    final libelle = m['libelle']?.toString().trim() ?? '';
    final name = ('$marque $modele').trim().isNotEmpty
        ? ('$marque $modele').trim()
        : (libelle.toLowerCase() == 'modèle' || libelle.toLowerCase() == 'modele'
            ? ''
            : libelle);
    final vol = m['volume_litres'];
    final volLabel = vol == null || '$vol' == 'null' || '$vol'.isEmpty
        ? null
        : '$vol';
    if (name.isEmpty) {
      final id = m['id']?.toString() ?? '';
      final short =
          id.length > 8 ? id.substring(0, 8).toUpperCase() : id.toUpperCase();
      return volLabel != null
          ? 'Réf. $short ($volLabel L)'
          : (short.isEmpty ? 'Référence inconnue' : 'Réf. $short');
    }
    return volLabel != null ? '$name ($volLabel L)' : name;
  }

  List<Map<String, dynamic>> _filterPdvs(
    List<Map<String, dynamic>> pdvs,
    String? grosId,
  ) {
    if (widget.user.estResponsableGros || grosId == null || grosId.isEmpty) {
      return pdvs;
    }
    final filtered = pdvs
        .where((p) => p['revendeur_gros_id']?.toString() == grosId)
        .toList(growable: false);
    // Si les PdV API n’exposent pas revendeur_gros_id, on garde la liste.
    return filtered.isEmpty ? pdvs : filtered;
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
    _dateAffectation.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return; // anti double-tap (setState async)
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
    if (_canAffectOnCreate) {
      if (_pdvId == null) {
        setState(() => _error = 'Choisissez le point de vente d’affectation');
        return;
      }
      if (_dateAffectation.text.trim().isEmpty) {
        setState(() => _error = 'Indiquez la date d’affectation');
        return;
      }
    }
    _busy = true;
    setState(() {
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
        final serie = _serie.text.trim();
        if (await widget.sync.store.hasLocalSerie(serie)) {
          throw StateError(
            'Le n° série « $serie » existe déjà. '
            'Supprimez le doublon (glisser à gauche) ou ouvrez la fiche.',
          );
        }
        final created = await onlineOrQueue(
          online: () => widget.api.createRefrigerateur({
            'numero_serie': serie,
            'modele_id': _modeleId,
            'etat': _etat,
            if (date != null) 'date_acquisition': date,
            if (!widget.user.estResponsableGros) 'revendeur_gros_id': _grosId,
          }),
          queue: () async {
            final id = await widget.sync.queueFrigoCreate(
              numeroSerie: serie,
              modeleId: _modeleId!,
              etat: _etat,
              dateAcquisition: date,
              revendeurGrosId: widget.user.estResponsableGros
                  ? widget.user.revendeurGrosId
                  : _grosId,
            );
            return {'id': id};
          },
        );
        final frigoId = created['id']?.toString();
        if (frigoId == null || frigoId.isEmpty) {
          throw StateError('Conservateur créé sans identifiant');
        }
        if (_canAffectOnCreate && _pdvId != null) {
          final debut = _dateAffectation.text.trim();
          await onlineOrQueue(
            online: () => widget.api.createAffectation({
              'refrigerateur_id': frigoId,
              'point_vente_id': _pdvId,
              'date_debut': debut,
            }),
            queue: () async {
              await widget.sync.queueAffectationCreate(
                refrigerateurId: frigoId,
                pointVenteId: _pdvId!,
                dateDebut: debut,
              );
              return {};
            },
          );
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = formErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final ok = await confirmAction(
      context,
      'Supprimer le conservateur ${_serie.text.trim()} ? '
      'Les doublons créés hors ligne (file non synchronisée) sont retirés tout de suite.',
    );
    if (!ok) return;
    _busy = true;
    setState(() {});
    try {
      await widget.sync.deleteFrigo(widget.existing!['id'].toString());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = formErrorMessage(
            e,
            offlineHint:
                'Suppression locale si la création était encore en file ; '
                'sinon reconnectez-vous pour supprimer côté serveur.',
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
          if (!_editing && !widget.user.estResponsableGros) ...[
            SearchablePickField(
              label: 'Revendeur gros',
              valueId: _grosId,
              valueLabel: _grosLabel,
              rows: _gros,
              itemLabel: (g) => '${g['raison_sociale']} — ${g['code']}',
              onSelected: (row) => setState(() {
                _grosId = row['id'].toString();
                _grosLabel = '${row['raison_sociale']} — ${row['code']}';
                _pdvId = null;
                _pdvLabel = null;
                _pdvsFiltered = _filterPdvs(_pdvs, _grosId);
              }),
            ),
            const SizedBox(height: 12),
          ],
          SearchablePickField(
            label: 'Modèle',
            valueId: _modeleId,
            valueLabel: _modeleLabel,
            rows: _modeles,
            itemLabel: _modeleItemLabel,
            onSelected: (row) => setState(() {
              _modeleId = row['id'].toString();
              _modeleLabel = _modeleItemLabel(row);
            }),
          ),
          const SizedBox(height: 12),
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
          if (_canAffectOnCreate) ...[
            const SizedBox(height: 20),
            Text(
              'Affectation à la création',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              widget.user.estResponsableSociete
                  ? 'Proposition envoyée au gros pour confirmation.'
                  : 'Confirmée et exécutée immédiatement.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _dateAffectation,
              decoration: const InputDecoration(
                labelText: 'Date d’affectation (AAAA-MM-JJ)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SearchablePickField(
              label: 'Point de vente',
              valueId: _pdvId,
              valueLabel: _pdvLabel,
              rows: _pdvsFiltered,
              itemLabel: (p) => '${p['nom']} — ${p['code']}',
              onSelected: (row) => setState(() {
                _pdvId = row['id'].toString();
                _pdvLabel = '${row['nom']} — ${row['code']}';
              }),
            ),
          ],
          const SizedBox(height: 16),
          SaveBar(
            busy: _busy,
            label: 'Enregistrer',
            deleteLabel: 'Supprimer ce conservateur',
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
