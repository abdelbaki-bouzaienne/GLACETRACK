import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../api/client.dart';
import '../gestion/fields.dart';
import '../net/form_errors.dart';
import '../net/offline.dart';
import '../sync/sync_engine.dart';
import '../widgets/appeler.dart';

class ClientFormScreen extends StatefulWidget {
  const ClientFormScreen({
    super.key,
    required this.api,
    required this.sync,
    this.existing,
  });

  final ApiClient api;
  final SyncEngine sync;
  final Map<String, dynamic>? existing;

  @override
  State<ClientFormScreen> createState() => _ClientFormScreenState();
}

class _ClientFormScreenState extends State<ClientFormScreen> {
  late final TextEditingController _code;
  late final TextEditingController _raison;
  late final TextEditingController _responsable;
  late final TextEditingController _adresse;
  late final TextEditingController _telephone;
  late final TextEditingController _email;
  late final TextEditingController _pdvCode;
  late final TextEditingController _contratNumero;
  late final TextEditingController _contratDate;
  late final TextEditingController _lon;
  late final TextEditingController _lat;
  late bool _actif;
  bool _avecPdv = true;
  String _pdvType = 'EPICERIE';
  String? _villeId;
  String? _villeLabel;
  List<Map<String, dynamic>> _villes = [];
  bool _busy = false;
  String? _error;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _code = TextEditingController(text: e?['code']?.toString() ?? '');
    _raison =
        TextEditingController(text: e?['raison_sociale']?.toString() ?? '');
    _responsable =
        TextEditingController(text: e?['responsable']?.toString() ?? '');
    _adresse = TextEditingController(text: e?['adresse']?.toString() ?? '');
    _telephone = TextEditingController(text: e?['telephone']?.toString() ?? '');
    _email = TextEditingController(text: e?['email']?.toString() ?? '');
    _pdvCode = TextEditingController();
    _contratNumero = TextEditingController();
    _contratDate = TextEditingController();
    _lon = TextEditingController();
    _lat = TextEditingController();
    _actif = e?['actif'] != false;
    if (!_editing) _loadVilles();
  }

  Future<void> _loadVilles() async {
    try {
      // Local d’abord (évite timeout / listes vides hors ligne).
      await widget.sync.store.backfillReferentiels(forcePlaceholders: true);
      var villes = await widget.sync.store.listVillesLocal();
      if (villes.isEmpty) {
        villes = await remoteOrLocal(
          remote: widget.api.listVilles,
          local: widget.sync.store.listVillesLocal,
        );
      } else {
        // Enrichissement silencieux en ligne.
        try {
          final remote = await widget.api.listVilles().timeout(
                const Duration(seconds: 6),
              );
          if (remote.isNotEmpty) {
            await widget.sync.store.replaceVilles(remote);
            villes = remote;
          }
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _villes = villes;
        if (villes.isEmpty) {
          _error =
              'Aucune ville en cache — synchronisez une fois en ligne '
              '(menu Synchronisation) pour remplir le combo Ville.';
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = formErrorMessage(
              e,
              offlineHint:
                  'Hors ligne — synchronisez une fois pour charger les villes.',
            ));
      }
    }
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
        setState(() => _error = 'Permission localisation refusée');
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      setState(() {
        _lon.text = pos.longitude.toStringAsFixed(6);
        _lat.text = pos.latitude.toStringAsFixed(6);
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = formErrorMessage(e));
      }
    }
  }

  @override
  void dispose() {
    _code.dispose();
    _raison.dispose();
    _responsable.dispose();
    _adresse.dispose();
    _telephone.dispose();
    _email.dispose();
    _pdvCode.dispose();
    _contratNumero.dispose();
    _contratDate.dispose();
    _lon.dispose();
    _lat.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_raison.text.trim().isEmpty ||
        (!_editing && _code.text.trim().isEmpty)) {
      setState(() => _error = 'Code et raison sociale sont obligatoires');
      return;
    }
    if (!_editing && _avecPdv && _villeId == null) {
      setState(() => _error = 'Choisissez la ville du point de vente principal');
      return;
    }
    _busy = true;
    setState(() {
      _error = null;
    });
    try {
      if (_editing) {
        await onlineOrQueue(
          online: () => widget.api.patchClient(
            widget.existing!['id'].toString(),
            {
              'raison_sociale': _raison.text.trim(),
              'responsable': blankToNull(_responsable.text),
              'adresse': blankToNull(_adresse.text),
              'telephone': blankToNull(_telephone.text),
              'email': blankToNull(_email.text),
              'actif': _actif,
            },
          ),
          queue: () async {
            await widget.sync.queueClientUpdate(
              id: widget.existing!['id'].toString(),
              raisonSociale: _raison.text.trim(),
              responsable: blankToNull(_responsable.text),
              adresse: blankToNull(_adresse.text),
              telephone: blankToNull(_telephone.text),
              email: blankToNull(_email.text),
              actif: _actif,
            );
            return {};
          },
        );
      } else {
        final created = await onlineOrQueue(
          online: () => widget.api.createClient({
            'code': _code.text.trim(),
            'raison_sociale': _raison.text.trim(),
            'responsable': blankToNull(_responsable.text),
            'adresse': blankToNull(_adresse.text),
            'telephone': blankToNull(_telephone.text),
            'email': blankToNull(_email.text),
          }),
          queue: () async {
            await widget.sync.queueClientCreate(
              code: _code.text.trim(),
              raisonSociale: _raison.text.trim(),
              responsable: blankToNull(_responsable.text),
              adresse: blankToNull(_adresse.text),
              telephone: blankToNull(_telephone.text),
              email: blankToNull(_email.text),
            );
            return {};
          },
        );
        if (_avecPdv) {
          final clientId = created['id']?.toString();
          final rawCode = _pdvCode.text.trim().isEmpty
              ? '${_code.text.trim()}-PV'
              : _pdvCode.text.trim();
          final pdvCode =
              rawCode.length <= 30 ? rawCode : rawCode.substring(0, 30);
          if (clientId != null && clientId.isNotEmpty) {
            final lon =
                double.tryParse(_lon.text.trim().replaceAll(',', '.'));
            final lat =
                double.tryParse(_lat.text.trim().replaceAll(',', '.'));
            final contratNumero = blankToNull(_contratNumero.text);
            final contratDate = blankToNull(_contratDate.text);
            await onlineOrQueue(
              online: () => widget.api.createPointVente({
                'code': pdvCode,
                'nom': _raison.text.trim(),
                'type_point_vente': _pdvType,
                'ville_id': _villeId,
                'revendeur_detaille_id': clientId,
                'adresse': blankToNull(_adresse.text),
                'telephone': blankToNull(_telephone.text),
                if (contratNumero != null) 'contrat_numero': contratNumero,
                if (contratDate != null) 'contrat_date': contratDate,
                if (lon != null && lat != null)
                  'position': {'lon': lon, 'lat': lat},
              }),
              queue: () async {
                await widget.sync.queuePointVenteCreate(
                  code: pdvCode,
                  nom: _raison.text.trim(),
                  typePointVente: _pdvType,
                  villeId: _villeId!,
                  clientId: clientId,
                  adresse: blankToNull(_adresse.text),
                  telephone: blankToNull(_telephone.text),
                  contratNumero: contratNumero,
                  contratDate: contratDate,
                  lon: lon,
                  lat: lat,
                  villeLabel: _villeLabel,
                  clientLabel: _raison.text.trim(),
                );
                return {};
              },
            );
          }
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
      context,
      'Désactiver le client ${_raison.text.trim()} ?',
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await widget.api.deleteClient(widget.existing!['id'].toString());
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
    return Scaffold(
      appBar: AppBar(
          title: Text(_editing ? 'Modifier le client' : 'Nouveau client')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) ...[
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 12),
          ],
          if (!_editing)
            TextField(
              controller: _code,
              decoration: const InputDecoration(
                  labelText: 'Code', border: OutlineInputBorder()),
            ),
          if (!_editing) const SizedBox(height: 12),
          TextField(
            controller: _raison,
            decoration: const InputDecoration(
              labelText: 'Raison sociale',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _responsable,
            decoration: const InputDecoration(
                labelText: 'Responsable', border: OutlineInputBorder()),
            onChanged: (_) => setState(() {}),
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
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
                labelText: 'Téléphone', border: OutlineInputBorder()),
            onChanged: (_) => setState(() {}),
          ),
          if (telephoneUtile(_telephone.text) != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => appeler(context, _telephone.text),
              icon: const Icon(Icons.phone_outlined),
              label: Text(libelleAppel(_responsable.text)),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
                labelText: 'Email', border: OutlineInputBorder()),
          ),
          if (_editing)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Actif'),
              value: _actif,
              onChanged: (v) => setState(() => _actif = v),
            ),
          if (!_editing) ...[
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Créer aussi le point de vente principal'),
              subtitle: const Text(
                  'Nom, adresse et téléphone repris du client'),
              value: _avecPdv,
              onChanged: (v) => setState(() => _avecPdv = v),
            ),
            if (_avecPdv) ...[
              TextField(
                controller: _pdvCode,
                decoration: InputDecoration(
                  labelText: 'Code PdV',
                  hintText: '${_code.text.trim().isEmpty ? 'CODE' : _code.text.trim()}-PV',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              LabeledDropdown(
                label: 'Type',
                value: _pdvType,
                items: pdvTypes,
                onChanged: (v) => setState(() => _pdvType = v),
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
              if (_villes.isEmpty)
                TextButton(
                  onPressed: _busy ? null : _loadVilles,
                  child: const Text('Recharger les villes'),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _contratNumero,
                decoration: const InputDecoration(
                  labelText: 'Numéro contrat',
                  border: OutlineInputBorder(),
                ),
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
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Longitude',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _lat,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Latitude',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _gps,
                  icon: const Icon(Icons.my_location),
                  label: const Text('Position actuelle (GPS)'),
                ),
              ),
            ],
          ],
          const SizedBox(height: 16),
          SaveBar(
            busy: _busy,
            label: _editing ? 'Enregistrer' : 'Créer',
            onSave: _save,
            onDelete: _editing ? _delete : null,
          ),
        ],
      ),
    );
  }
}
