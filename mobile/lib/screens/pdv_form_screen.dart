import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../api/client.dart';
import '../gestion/fields.dart';
import '../net/form_errors.dart';
import '../net/offline.dart';
import '../sync/sync_engine.dart';
import '../widgets/existing_photos.dart';

class PdvFormScreen extends StatefulWidget {
  const PdvFormScreen({
    super.key,
    required this.api,
    required this.sync,
    this.existing,
  });

  final ApiClient api;
  final SyncEngine sync;
  final Map<String, dynamic>? existing;

  @override
  State<PdvFormScreen> createState() => _PdvFormScreenState();
}

class _PdvFormScreenState extends State<PdvFormScreen> {
  late final TextEditingController _code;
  late final TextEditingController _nom;
  late final TextEditingController _adresse;
  late final TextEditingController _telephone;
  late final TextEditingController _contratNumero;
  late final TextEditingController _contratDate;
  late final TextEditingController _lon;
  late final TextEditingController _lat;
  String _type = 'EPICERIE';
  String? _villeId;
  String? _villeLabel;
  String? _clientId;
  String? _clientLabel;
  late bool _actif;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _villes = [];
  List<Map<String, dynamic>> _clients = [];

  bool get _editing => widget.existing != null;

  String _dateOnly(Object? raw) {
    final s = raw?.toString() ?? '';
    return s.length >= 10 ? s.substring(0, 10) : '';
  }

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _code = TextEditingController(text: e?['code']?.toString() ?? '');
    _nom = TextEditingController(text: e?['nom']?.toString() ?? '');
    _adresse = TextEditingController(text: e?['adresse']?.toString() ?? '');
    _telephone = TextEditingController(text: e?['telephone']?.toString() ?? '');
    _contratNumero =
        TextEditingController(text: e?['contrat_numero']?.toString() ?? '');
    _contratDate =
        TextEditingController(text: _dateOnly(e?['contrat_date']));
    final pos = e?['position'];
    _lon = TextEditingController(
      text: pos is Map ? '${pos['lon'] ?? ''}' : '',
    );
    _lat = TextEditingController(
      text: pos is Map ? '${pos['lat'] ?? ''}' : '',
    );
    _type = e?['type_point_vente']?.toString() ?? 'EPICERIE';
    _villeId = e?['ville_id']?.toString();
    _clientId = e?['revendeur_detaille_id']?.toString();
    _actif = e?['actif'] != false;
    _loadRefs();
  }

  Future<void> _loadRefs() async {
    try {
      await widget.sync.store.backfillReferentiels(forcePlaceholders: true);
      var villes = await widget.sync.store.listVillesLocal();
      var clients = await widget.sync.store.listClientsLocal();
      try {
        final remoteV = await widget.api.listVilles().timeout(
              const Duration(seconds: 6),
            );
        if (remoteV.isNotEmpty) {
          await widget.sync.store.replaceVilles(remoteV);
          villes = remoteV;
        }
      } catch (_) {
        if (villes.isEmpty) {
          villes = await remoteOrLocal(
            remote: widget.api.listVilles,
            local: widget.sync.store.listVillesLocal,
          );
        }
      }
      try {
        final remoteC = await widget.api.listClients().timeout(
              const Duration(seconds: 6),
            );
        if (remoteC.isNotEmpty) clients = remoteC;
      } catch (_) {
        if (clients.isEmpty) {
          clients = await remoteOrLocal(
            remote: widget.api.listClients,
            local: widget.sync.store.listClientsLocal,
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _villes = villes;
        _clients = clients;
        _villeLabel =
            _labelOf(villes, _villeId, (v) => '${v['nom']} — ${v['code']}');
        _clientLabel = _labelOf(
            clients, _clientId, (c) => c['raison_sociale']?.toString() ?? '');
        if (villes.isEmpty || clients.isEmpty) {
          _error =
              'Villes ou clients absents du cache — synchronisez une fois '
              'en ligne (menu Synchronisation), puis rouvrez ce formulaire.';
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = formErrorMessage(
            e,
            offlineHint:
                'Hors ligne — synchronisez une fois pour charger villes et clients.',
          );
        });
      }
    }
  }

  String? _labelOf(
    List<Map<String, dynamic>> rows,
    String? id,
    String Function(Map<String, dynamic>) label,
  ) {
    if (id == null) return null;
    for (final r in rows) {
      if (r['id'].toString() == id) return label(r);
    }
    return id;
  }

  @override
  void dispose() {
    _code.dispose();
    _nom.dispose();
    _adresse.dispose();
    _telephone.dispose();
    _contratNumero.dispose();
    _contratDate.dispose();
    _lon.dispose();
    _lat.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _position() {
    final lon = double.tryParse(_lon.text.trim().replaceAll(',', '.'));
    final lat = double.tryParse(_lat.text.trim().replaceAll(',', '.'));
    if (lon == null || lat == null) return null;
    return {'lon': lon, 'lat': lat};
  }

  Future<void> _gps() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        setState(() => _error = 'Activez la localisation de l’appareil');
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        setState(() => _error = 'Permission de localisation refusée');
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      setState(() {
        _lon.text = pos.longitude.toStringAsFixed(6);
        _lat.text = pos.latitude.toStringAsFixed(6);
        _error = null;
      });
    } catch (e) {
      setState(() => _error = formErrorMessage(
            e,
            offlineHint: 'Localisation indisponible hors ligne ou sans GPS.',
          ));
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_nom.text.trim().isEmpty) {
      setState(() => _error = 'Le nom est obligatoire');
      return;
    }
    if (!_editing &&
        (_code.text.trim().isEmpty || _villeId == null || _clientId == null)) {
      setState(() => _error = 'Code, ville et client sont obligatoires');
      return;
    }
    _busy = true;
    setState(() {
      _error = null;
    });
    try {
      final position = _position();
      final contratNumero = blankToNull(_contratNumero.text);
      final contratDate = blankToNull(_contratDate.text);
      if (_editing) {
        final body = <String, dynamic>{
          'nom': _nom.text.trim(),
          'adresse': blankToNull(_adresse.text),
          'telephone': blankToNull(_telephone.text),
          'contrat_numero': contratNumero,
          'contrat_date': contratDate,
          'actif': _actif,
          'version': versionOf(widget.existing!),
        };
        if (position != null) body['position'] = position;
        try {
          await widget.api
              .patchPointVente(widget.existing!['id'].toString(), body);
        } catch (e) {
          if (!isOfflineError(e)) rethrow;
          await widget.sync.queuePointVenteUpdate(
            id: widget.existing!['id'].toString(),
            version: versionOf(widget.existing!),
            nom: _nom.text.trim(),
            adresse: blankToNull(_adresse.text),
            telephone: blankToNull(_telephone.text),
            contratNumero: contratNumero,
            contratDate: contratDate,
            actif: _actif,
            lon: position?['lon'] as double?,
            lat: position?['lat'] as double?,
          );
        }
      } else {
        try {
          await widget.api.createPointVente({
            'code': _code.text.trim(),
            'nom': _nom.text.trim(),
            'type_point_vente': _type,
            'ville_id': _villeId,
            'revendeur_detaille_id': _clientId,
            'adresse': blankToNull(_adresse.text),
            'telephone': blankToNull(_telephone.text),
            'contrat_numero': contratNumero,
            'contrat_date': contratDate,
            if (position != null) 'position': position,
          });
        } catch (e) {
          if (!isOfflineError(e)) rethrow;
          await widget.sync.queuePointVenteCreate(
            code: _code.text.trim(),
            nom: _nom.text.trim(),
            typePointVente: _type,
            villeId: _villeId!,
            clientId: _clientId!,
            adresse: blankToNull(_adresse.text),
            telephone: blankToNull(_telephone.text),
            contratNumero: contratNumero,
            contratDate: contratDate,
            lon: position?['lon'] as double?,
            lat: position?['lat'] as double?,
            villeLabel: _villeLabel,
            clientLabel: _clientLabel,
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
    final ok = await confirmAction(
        context, 'Désactiver le point de vente ${_nom.text.trim()} ?');
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await widget.api.deletePointVente(widget.existing!['id'].toString());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = formErrorMessage(
            e,
            offlineHint:
                'Hors ligne — désactivation impossible. Reconnectez-vous puis réessayez.',
          ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.existing?['id']?.toString();
    return Scaffold(
      appBar: AppBar(
          title: Text(_editing
              ? 'Modifier le point de vente'
              : 'Nouveau point de vente')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) ...[
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 12),
          ],
          if (!_editing) ...[
            TextField(
              controller: _code,
              decoration: const InputDecoration(
                  labelText: 'Code', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            LabeledDropdown(
              label: 'Type',
              value: _type,
              items: pdvTypes,
              onChanged: (v) => setState(() => _type = v),
            ),
            const SizedBox(height: 12),
            SearchablePickField(
              label: 'Ville',
              valueId: _villeId,
              valueLabel: _villeLabel,
              rows: _villes,
              itemLabel: (v) => '${v['nom']} — ${v['code']}',
              onSelected: (row) => setState(() {
                _villeId = row['id'].toString();
                _villeLabel = '${row['nom']} — ${row['code']}';
              }),
            ),
            const SizedBox(height: 12),
            SearchablePickField(
              label: 'Client détaillant',
              valueId: _clientId,
              valueLabel: _clientLabel,
              rows: _clients,
              itemLabel: (c) => '${c['raison_sociale']} — ${c['code']}',
              onSelected: (row) => setState(() {
                _clientId = row['id'].toString();
                _clientLabel = row['raison_sociale']?.toString();
              }),
            ),
          ],
          TextField(
            controller: _nom,
            decoration: const InputDecoration(
                labelText: 'Nom', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _adresse,
            decoration: const InputDecoration(
                labelText: 'Adresse', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _telephone,
            decoration: const InputDecoration(
                labelText: 'Téléphone', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _contratNumero,
            decoration: const InputDecoration(
                labelText: 'Numéro contrat', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _contratDate,
            decoration: const InputDecoration(
              labelText: 'Date contrat (AAAA-MM-JJ)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _lon,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true, signed: true),
                  decoration: const InputDecoration(
                      labelText: 'Longitude', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _lat,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true, signed: true),
                  decoration: const InputDecoration(
                      labelText: 'Latitude', border: OutlineInputBorder()),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _gps,
              icon: const Icon(Icons.my_location),
              label: const Text('Position actuelle'),
            ),
          ),
          if (_editing)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Actif'),
              value: _actif,
              onChanged: (v) => setState(() => _actif = v),
            ),
          const SizedBox(height: 8),
          SaveBar(
            busy: _busy,
            label: _editing ? 'Enregistrer' : 'Créer',
            onSave: _save,
            onDelete: _editing ? _delete : null,
          ),
          if (id != null) ...[
            const SizedBox(height: 24),
            Text('Photos', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                PhotoSlot(
                  sync: widget.sync,
                  categorie: 'FACADE',
                  linkField: 'point_vente_id',
                  linkId: id,
                  label: 'Façade',
                ),
                PhotoSlot(
                  sync: widget.sync,
                  categorie: 'INTERIEUR',
                  linkField: 'point_vente_id',
                  linkId: id,
                  label: 'Intérieur',
                ),
                PhotoSlot(
                  sync: widget.sync,
                  categorie: 'CONTRAT',
                  linkField: 'point_vente_id',
                  linkId: id,
                  label: 'Scan contrat',
                  icon: Icons.description_outlined,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
