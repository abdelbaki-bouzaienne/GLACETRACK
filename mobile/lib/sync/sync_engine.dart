import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../api/client.dart';
import '../db/local_store.dart';

class SyncEngine {
  SyncEngine({required this.api, required this.store, required this.prefs});

  final ApiClient api;
  final LocalStore store;
  final SharedPreferences prefs;
  final _uuid = const Uuid();

  String? get appareilId => prefs.getString('appareil_id');
  String? get lastCursor => prefs.getString('sync_cursor');

  Future<void> pull() async {
    final data = await api.syncPull(
      since: lastCursor,
      appareilId: appareilId,
    );
    final tables = data['tables'] as Map<String, dynamic>? ?? {};
    for (final row in (tables['point_vente'] as List<dynamic>? ?? [])) {
      await store.upsertPointVente(Map<String, dynamic>.from(row as Map));
    }
    for (final row in (tables['refrigerateur'] as List<dynamic>? ?? [])) {
      await store.upsertRefrigerateur(Map<String, dynamic>.from(row as Map));
    }
    for (final row in (tables['affectation_equipement'] as List<dynamic>? ?? [])) {
      await store.upsertAffectation(Map<String, dynamic>.from(row as Map));
    }
    final cursor = data['curseur']?.toString();
    if (cursor != null) await prefs.setString('sync_cursor', cursor);
  }

  Future<void> push() async {
    final id = appareilId;
    if (id == null) return;
    final pending = await store.pendingMutations();
    if (pending.isEmpty) return;
    final mutations = pending
        .map(
          (m) => {
            'cle': m['cle'],
            'type': m['type'],
            'payload': jsonDecode(m['payload_json'] as String),
            'client_cree_le': m['client_cree_le'],
          },
        )
        .toList();
    final result = await api.syncPush({
      'appareil_id': id,
      'mutations': mutations,
      'horloge_appareil': DateTime.now().toUtc().toIso8601String(),
      'version_appli': '1.0.0',
    });
    for (final r in (result['resultats'] as List<dynamic>? ?? [])) {
      final statut = r['statut'];
      if (statut == 'acceptee' || statut == 'deja_recue') {
        await store.markSent(r['cle'] as String);
      }
    }
  }

  Future<void> syncAll() async {
    await push();
    await pull();
  }

  Future<void> queueVisite({
    required String affectationId,
    required double lon,
    required double lat,
    String? commentaire,
  }) async {
    final now = DateTime.now().toUtc();
    final cle = _uuid.v4();
    final visiteId = _uuid.v4();
    await store.enqueueMutation(
      cle: cle,
      type: 'visite.create',
      payload: {
        'id': visiteId,
        'affectation_id': affectationId,
        'lon': lon,
        'lat': lat,
        'precision_gps_m': 15,
        'date_visite': now.toIso8601String(),
        'commentaire': commentaire,
      },
      clientCreeLe: now,
    );
  }

  Future<void> queueReclamation({
    required String affectationId,
    required String reference,
    required String description,
  }) async {
    final now = DateTime.now().toUtc();
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'reclamation.create',
      payload: {
        'id': _uuid.v4(),
        'reference': reference,
        'affectation_id': affectationId,
        'description': description,
        'priorite': 'NORMALE',
        'client_cree_le': now.toIso8601String(),
      },
      clientCreeLe: now,
    );
  }
}
