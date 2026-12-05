import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../db/local_store.dart';
import '../net/form_errors.dart';
import '../sync/sync_engine.dart';
import '../widgets/existing_photos.dart';

class InterventionDetailScreen extends StatefulWidget {
  const InterventionDetailScreen({
    super.key,
    required this.store,
    required this.sync,
    required this.interventionId,
  });

  final LocalStore store;
  final SyncEngine sync;
  final String interventionId;

  @override
  State<InterventionDetailScreen> createState() =>
      _InterventionDetailScreenState();
}

class _InterventionDetailScreenState extends State<InterventionDetailScreen> {
  Map<String, dynamic>? _row;
  Map<String, dynamic>? _payload;
  final _diagnostic = TextEditingController();
  final _pieces = TextEditingController();
  final _rapport = TextEditingController();
  final _signe = TextEditingController();
  bool _busy = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final row = await widget.store.getIntervention(widget.interventionId);
    if (row == null) return;
    final payload = Map<String, dynamic>.from(
        jsonDecode(row['payload_json'] as String) as Map);
    setState(() {
      _row = row;
      _payload = payload;
      _diagnostic.text = payload['diagnostic'] as String? ?? '';
      _pieces.text = payload['pieces_utilisees'] as String? ?? '';
      _rapport.text = payload['rapport'] as String? ?? '';
      _signe.text = payload['signe_par_nom'] as String? ?? '';
    });
  }

  Future<void> _save({bool cloturer = false}) async {
    if (_row == null || _payload == null) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final version =
          (_row!['version'] as int?) ?? (_payload!['version'] as int?) ?? 1;
      final now = DateTime.now().toUtc();
      await widget.sync.queueInterventionUpdate(
        id: widget.interventionId,
        version: version,
        diagnostic:
            _diagnostic.text.trim().isEmpty ? null : _diagnostic.text.trim(),
        piecesUtilisees:
            _pieces.text.trim().isEmpty ? null : _pieces.text.trim(),
        rapport: _rapport.text.trim().isEmpty ? null : _rapport.text.trim(),
        signeParNom: cloturer
            ? (_signe.text.trim().isEmpty ? 'Terrain' : _signe.text.trim())
            : (_signe.text.trim().isEmpty ? null : _signe.text.trim()),
        signeLe: cloturer ? now : null,
        dateRealisation: cloturer ? now : null,
        statut: cloturer
            ? 'REALISEE'
            : (_payload!['statut'] == 'PLANIFIEE' ? 'EN_COURS' : null),
      );
      await _load();
      setState(() => _status = cloturer
          ? 'Clôture en file sync'
          : 'Diagnostic enregistré (offline)');
    } catch (e) {
      setState(() => _status = formErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _visiteGps() async {
    final affId = _payload?['affectation_id'] as String?;
    if (affId == null) {
      setState(() => _status = 'Pas d’affectation liée');
      return;
    }
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        setState(() => _status = 'GPS refusé — visite non enregistrée');
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      await widget.sync.queueVisite(
        affectationId: affId,
        lon: pos.longitude,
        lat: pos.latitude,
        precisionGpsM: pos.accuracy,
        commentaire: 'Visite intervention',
      );
      setState(() => _status =
          'Visite GPS ${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)} en file');
    } catch (e) {
      setState(() => _status = formErrorMessage(
            e,
            offlineHint: 'GPS indisponible — visite non enregistrée.',
          ));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_payload == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final statut = _payload!['statut']?.toString() ?? '';
    return Scaffold(
      appBar: AppBar(title: Text('Intervention · $statut')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_status!,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          Text('Planifiée : ${_payload!['date_planifiee'] ?? '—'}'),
          Text('Type : ${_payload!['type_intervention'] ?? '—'}'),
          const SizedBox(height: 16),
          TextField(
            controller: _diagnostic,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Diagnostic',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pieces,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Pièces utilisées',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _rapport,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Compte rendu',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _signe,
            decoration: const InputDecoration(
              labelText: 'Signé par (nom)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PhotoSlot(
                sync: widget.sync,
                categorie: 'AVANT',
                linkField: 'intervention_id',
                linkId: widget.interventionId,
                label: 'Photo avant',
              ),
              PhotoSlot(
                sync: widget.sync,
                categorie: 'APRES',
                linkField: 'intervention_id',
                linkId: widget.interventionId,
                label: 'Photo après',
                icon: Icons.photo_camera,
              ),
              PhotoSlot(
                sync: widget.sync,
                categorie: 'PLAQUE',
                linkField: 'intervention_id',
                linkId: widget.interventionId,
                label: 'Plaque / pièce',
              ),
            ],
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _busy ? null : _visiteGps,
            icon: const Icon(Icons.my_location),
            label: const Text('Enregistrer visite GPS'),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _busy ? null : () => _save(cloturer: false),
            child: const Text('Enregistrer (offline)'),
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            onPressed: _busy || statut == 'REALISEE'
                ? null
                : () => _save(cloturer: true),
            child: const Text('Clôturer + signer'),
          ),
        ],
      ),
    );
  }
}
