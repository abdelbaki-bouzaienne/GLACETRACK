import 'dart:convert';

import 'package:path/path.dart' as p;

import '../carte/carte_points.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Cache SQLite offline-first (schéma Drift-ready : tables miroir API v2.1).
///
/// Remplaçable par Drift (`NativeDatabase` + tables générées) sans changer
/// le protocole `/api/sync/pull|push` ni les noms de tables métier.
class LocalStore {
  LocalStore._();

  /// Une seule instance : login, shell et sync partagent la même connexion SQLite.
  /// Plusieurs `openDatabase` concurrents au premier login laissaient des lectures vides.
  static final LocalStore instance = LocalStore._();

  factory LocalStore() => instance;

  Database? _db;
  Future<Database>? _opening;

  Future<Database> get db async {
    final existing = _db;
    if (existing != null) return existing;
    return _opening ??= _openDb();
  }

  Future<Database> _openDb() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final path = p.join(dir.path, 'glacetrack.sqlite');
      final opened = await openDatabase(
        path,
        version: 4,
        onCreate: (db, version) async {
          await _createV2(db);
          await _createV3(db);
          await _createV4(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await _createV2(db);
          }
          if (oldVersion < 3) {
            await _createV3(db);
          }
          if (oldVersion < 4) {
            await _createV4(db);
          }
        },
      );
      _db = opened;
      return opened;
    } catch (e) {
      _opening = null;
      rethrow;
    }
  }

  Future<void> _createV2(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS points_vente (
        id TEXT PRIMARY KEY,
        code TEXT NOT NULL,
        nom TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        updated_at TEXT,
        version INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS refrigerateurs (
        id TEXT PRIMARY KEY,
        numero_serie TEXT NOT NULL,
        etat TEXT NOT NULL,
        qr_payload TEXT,
        payload_json TEXT NOT NULL,
        updated_at TEXT,
        version INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS affectations (
        id TEXT PRIMARY KEY,
        refrigerateur_id TEXT NOT NULL,
        point_vente_id TEXT NOT NULL,
        statut TEXT,
        payload_json TEXT NOT NULL,
        updated_at TEXT,
        version INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS reclamations (
        id TEXT PRIMARY KEY,
        reference TEXT NOT NULL,
        affectation_id TEXT NOT NULL,
        statut TEXT,
        payload_json TEXT NOT NULL,
        updated_at TEXT,
        version INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS interventions (
        id TEXT PRIMARY KEY,
        technicien_id TEXT,
        affectation_id TEXT,
        statut TEXT,
        date_planifiee TEXT,
        payload_json TEXT NOT NULL,
        updated_at TEXT,
        version INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS audits (
        id TEXT PRIMARY KEY,
        reference TEXT,
        modele_id TEXT,
        point_vente_id TEXT,
        auditeur_id TEXT,
        statut TEXT,
        date_planifiee TEXT,
        payload_json TEXT NOT NULL,
        updated_at TEXT,
        version INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS resultats_audit (
        id TEXT PRIMARY KEY,
        audit_id TEXT NOT NULL,
        critere_id TEXT NOT NULL,
        resultat TEXT,
        payload_json TEXT NOT NULL,
        updated_at TEXT,
        version INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS modeles_audit (
        id TEXT PRIMARY KEY,
        code TEXT NOT NULL,
        nom TEXT NOT NULL,
        payload_json TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS criteres_audit (
        id TEXT PRIMARY KEY,
        modele_id TEXT NOT NULL,
        code TEXT NOT NULL,
        libelle TEXT NOT NULL,
        ordre INTEGER NOT NULL DEFAULT 0,
        payload_json TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS contrats (
        id TEXT PRIMARY KEY,
        reference TEXT,
        point_vente_id TEXT,
        statut TEXT,
        payload_json TEXT NOT NULL,
        updated_at TEXT,
        version INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pieces_jointes (
        id TEXT PRIMARY KEY,
        categorie TEXT,
        intervention_id TEXT,
        reclamation_id TEXT,
        audit_id TEXT,
        refrigerateur_id TEXT,
        point_vente_id TEXT,
        payload_json TEXT NOT NULL,
        updated_at TEXT,
        version INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pending_mutations (
        cle TEXT PRIMARY KEY,
        type TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        client_cree_le TEXT NOT NULL,
        envoyee INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pending_photos (
        id TEXT PRIMARY KEY,
        local_path TEXT NOT NULL,
        categorie TEXT NOT NULL,
        link_field TEXT NOT NULL,
        link_id TEXT NOT NULL,
        envoyee INTEGER NOT NULL DEFAULT 0,
        client_cree_le TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createV3(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS modeles_refrigerateur (
        id TEXT PRIMARY KEY,
        marque TEXT,
        modele TEXT,
        volume_litres INTEGER,
        payload_json TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createV4(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS villes (
        id TEXT PRIMARY KEY,
        nom TEXT,
        code TEXT,
        payload_json TEXT NOT NULL
      )
    ''');
  }

  Future<int> countRows(String table) async {
    final d = await db;
    final r = await d.rawQuery('SELECT COUNT(*) AS c FROM $table');
    return Sqflite.firstIntValue(r) ?? 0;
  }

  /// Inventaire SQLite pour l’écran Synchronisation.
  Future<Map<String, int>> localInventory() async {
    return {
      'points_vente': await countRows('points_vente'),
      'refrigerateurs': await countRows('refrigerateurs'),
      'affectations': await countRows('affectations'),
      'reclamations': await countRows('reclamations'),
      'interventions': await countRows('interventions'),
      'audits': await countRows('audits'),
      'modeles': await countRows('modeles_refrigerateur'),
      'villes': await countRows('villes'),
      'contrats': await countRows('contrats'),
      'mutations_en_file': await countPending(),
      'photos_en_file': await countPendingPhotos(),
    };
  }

  Future<void> upsertVille(Map<String, dynamic> row) async {
    final id = row['id']?.toString();
    if (id == null || id.isEmpty) return;
    final d = await db;
    await d.insert(
      'villes',
      {
        'id': id,
        'nom': row['nom']?.toString() ?? '',
        'code': row['code']?.toString() ?? '',
        'payload_json': jsonEncode(row),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> replaceVilles(List<Map<String, dynamic>> rows) async {
    for (final row in rows) {
      await upsertVille(row);
    }
  }

  double? _asDouble(dynamic v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  Future<void> upsertGeneric(
    String table,
    Map<String, dynamic> row, {
    required Map<String, Object?> columns,
  }) async {
    final d = await db;
    await d.insert(
      table,
      {
        ...columns,
        'payload_json': jsonEncode(row),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Retire les champs lourds / non JSON (geom PostGIS) avant cache SQLite.
  Map<String, dynamic> _slimRow(Map<String, dynamic> row) {
    final out = Map<String, dynamic>.from(row);
    out.remove('geom');
    return out;
  }

  Future<void> upsertPointVente(Map<String, dynamic> row) {
    final slim = _slimRow(row);
    return upsertGeneric(
      'points_vente',
      slim,
      columns: {
        'id': slim['id'],
        'code': slim['code'] ?? '',
        'nom': slim['nom'] ?? '',
        'updated_at': slim['updated_at']?.toString(),
        'version': slim['version'] ?? 1,
      },
    );
  }

  Future<void> upsertRefrigerateur(Map<String, dynamic> row) => upsertGeneric(
        'refrigerateurs',
        row,
        columns: {
          'id': row['id'],
          'numero_serie': row['numero_serie'] ?? '',
          'etat': row['etat'] ?? '',
          'qr_payload': row['qr_payload'] ?? row['numero_serie'] ?? '',
          'updated_at': row['updated_at']?.toString(),
          'version': row['version'] ?? 1,
        },
      );

  Future<void> upsertAffectation(Map<String, dynamic> row) => upsertGeneric(
        'affectations',
        row,
        columns: {
          'id': row['id'],
          'refrigerateur_id': row['refrigerateur_id'] ?? '',
          'point_vente_id': row['point_vente_id'] ?? '',
          'statut': row['statut']?.toString(),
          'updated_at': row['updated_at']?.toString(),
          'version': row['version'] ?? 1,
        },
      );

  Future<void> upsertReclamation(Map<String, dynamic> row) => upsertGeneric(
        'reclamations',
        row,
        columns: {
          'id': row['id'],
          'reference': row['reference'] ?? '',
          'affectation_id': row['affectation_id'] ?? '',
          'statut': row['statut']?.toString(),
          'updated_at': row['updated_at']?.toString(),
          'version': row['version'] ?? 1,
        },
      );

  Future<void> upsertIntervention(Map<String, dynamic> row) => upsertGeneric(
        'interventions',
        row,
        columns: {
          'id': row['id'],
          'technicien_id': row['technicien_id']?.toString(),
          'affectation_id': row['affectation_id']?.toString(),
          'statut': row['statut']?.toString(),
          'date_planifiee': row['date_planifiee']?.toString(),
          'updated_at': row['updated_at']?.toString(),
          'version': row['version'] ?? 1,
        },
      );

  Future<void> upsertAudit(Map<String, dynamic> row) => upsertGeneric(
        'audits',
        row,
        columns: {
          'id': row['id'],
          'reference': row['reference']?.toString(),
          'modele_id': row['modele_id']?.toString(),
          'point_vente_id': row['point_vente_id']?.toString(),
          'auditeur_id': row['auditeur_id']?.toString(),
          'statut': row['statut']?.toString(),
          'date_planifiee': row['date_planifiee']?.toString(),
          'updated_at': row['updated_at']?.toString(),
          'version': row['version'] ?? 1,
        },
      );

  Future<void> upsertResultatAudit(Map<String, dynamic> row) => upsertGeneric(
        'resultats_audit',
        row,
        columns: {
          'id': row['id'],
          'audit_id': row['audit_id'] ?? '',
          'critere_id': row['critere_id'] ?? '',
          'resultat': row['resultat']?.toString(),
          'updated_at': row['updated_at']?.toString(),
          'version': row['version'] ?? 1,
        },
      );

  Future<void> upsertModeleAudit(Map<String, dynamic> row) async {
    final d = await db;
    await d.insert(
      'modeles_audit',
      {
        'id': row['id'],
        'code': row['code'] ?? '',
        'nom': row['nom'] ?? '',
        'payload_json': jsonEncode(row),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> upsertCritereAudit(Map<String, dynamic> row) async {
    final d = await db;
    await d.insert(
      'criteres_audit',
      {
        'id': row['id'],
        'modele_id': row['modele_id'] ?? '',
        'code': row['code'] ?? '',
        'libelle': row['libelle'] ?? '',
        'ordre': row['ordre'] ?? 0,
        'payload_json': jsonEncode(row),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> upsertContrat(Map<String, dynamic> row) => upsertGeneric(
        'contrats',
        row,
        columns: {
          'id': row['id'],
          'reference': row['reference']?.toString(),
          'point_vente_id': row['point_vente_id']?.toString(),
          'statut': row['statut']?.toString(),
          'updated_at': row['updated_at']?.toString(),
          'version': row['version'] ?? 1,
        },
      );

  Future<void> upsertPieceJointe(Map<String, dynamic> row) => upsertGeneric(
        'pieces_jointes',
        row,
        columns: {
          'id': row['id'],
          'categorie': row['categorie']?.toString(),
          'intervention_id': row['intervention_id']?.toString(),
          'reclamation_id': row['reclamation_id']?.toString(),
          'audit_id': row['audit_id']?.toString(),
          'refrigerateur_id': row['refrigerateur_id']?.toString(),
          'point_vente_id': row['point_vente_id']?.toString(),
          'updated_at': row['updated_at']?.toString(),
          'version': row['version'] ?? 1,
        },
      );

  bool _blank(dynamic value) =>
      value == null || (value is String && value.trim().isEmpty);

  /// Fusionne les colonnes indexées et le JSON métier pour l'UI hors ligne.
  /// Une colonne vide ne doit pas écraser un nom / code encore présent dans le JSON.
  Map<String, dynamic> rowWithPayload(Map<String, dynamic> row) {
    final out = <String, dynamic>{};
    final raw = row['payload_json'];
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) out.addAll(Map<String, dynamic>.from(decoded));
      } catch (_) {}
    }
    row.forEach((key, value) {
      if (key == 'payload_json') return;
      if (_blank(value) && !_blank(out[key])) return;
      if (value != null) out[key] = value;
    });
    return out;
  }

  List<Map<String, dynamic>> rowsWithPayload(List<Map<String, dynamic>> rows) =>
      [for (final row in rows) rowWithPayload(row)];

  Future<List<Map<String, dynamic>>> listPointsVente() async {
    final d = await db;
    final rows = rowsWithPayload(await d.query('points_vente', orderBy: 'code'));
    return enrichPointsVente(rows);
  }

  /// Compte les conservateurs affectés quand l'API n'a pas fourni `nb_frigos`.
  Future<List<Map<String, dynamic>>> enrichPointsVente(
    List<Map<String, dynamic>> rows,
  ) async {
    final d = await db;
    final affs = await d.query('affectations');
    final frigos = await d.query('refrigerateurs');
    final etatById = <String, String>{
      for (final f in frigos)
        if (f['id'] != null) f['id'] as String: (f['etat'] as String?) ?? '',
    };
    final byPv = <String, List<String>>{};
    final seen = <String>{};
    for (final a in affs) {
      final pv = a['point_vente_id']?.toString() ?? '';
      final fid = a['refrigerateur_id']?.toString() ?? '';
      if (pv.isEmpty || fid.isEmpty) continue;
      seen.add('$pv|$fid');
      byPv.putIfAbsent(pv, () => []).add(etatById[fid] ?? '');
    }
    for (final f in rowsWithPayload(frigos)) {
      final pv = f['point_vente_id']?.toString() ?? '';
      final fid = f['id']?.toString() ?? '';
      if (pv.isEmpty || fid.isEmpty) continue;
      if (!seen.add('$pv|$fid')) continue;
      byPv.putIfAbsent(pv, () => []).add(f['etat']?.toString() ?? '');
    }
    return [
      for (final row in rows)
        () {
          final id = row['id']?.toString() ??
              row['point_vente_id']?.toString() ??
              '';
          final etats = byPv[id] ?? const <String>[];
          final nApi = row['nb_frigos'] ?? row['nb_total'];
          final n = etats.isNotEmpty
              ? etats.length
              : (nApi is num ? nApi.toInt() : int.tryParse('$nApi') ?? 0);
          return {
            ...row,
            'id': id.isEmpty ? row['id'] : id,
            'nb_frigos': n,
            'nb_total': n,
            'nb_panne': etats
                .where((e) => e == 'EN_PANNE' || e == 'HORS_SERVICE')
                .length,
            'nb_maintenance':
                etats.where((e) => e == 'EN_MAINTENANCE').length,
            'nb_fonctionnel':
                etats.where((e) => e == 'FONCTIONNEL').length,
          };
        }(),
    ];
  }

  Future<void> cachePointsVente(List<Map<String, dynamic>> rows) async {
    final keep = <String>{};
    for (final row in rows) {
      final id = row['id']?.toString() ?? row['point_vente_id']?.toString();
      if (id == null || id.isEmpty) continue;
      keep.add(id);
      await upsertPointVente({...row, 'id': id});
    }
    await _dropRowsAbsentFromSnapshot(
      'points_vente',
      keep,
      pendingTypes: const {'point_vente.create'},
    );
  }

  Future<void> cacheRefrigerateurs(List<Map<String, dynamic>> rows) async {
    final keep = <String>{};
    for (final row in rows) {
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      keep.add(id);
      await upsertRefrigerateur(row);
    }
    await _dropRowsAbsentFromSnapshot(
      'refrigerateurs',
      keep,
      pendingTypes: const {'refrigerateur.create'},
    );
  }

  Future<void> cacheAffectations(List<Map<String, dynamic>> rows) async {
    final keep = <String>{};
    for (final row in rows) {
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      keep.add(id);
      await upsertAffectation(row);
    }
    await _dropRowsAbsentFromSnapshot(
      'affectations',
      keep,
      pendingTypes: const {'affectation_equipement.create'},
    );
  }

  /// Conservateurs créés hors ligne, pas encore acceptés par le serveur.
  Future<List<Map<String, dynamic>>> pendingCreatedRefrigerateurs() async {
    final ids = await _pendingPayloadIds(const {'refrigerateur.create'});
    if (ids.isEmpty) return const [];
    final rows = await listRefrigerateurs();
    return [
      for (final row in rows)
        if (ids.contains(row['id']?.toString() ?? '')) row,
    ];
  }

  Future<Set<String>> _pendingPayloadIds(Set<String> types) async {
    final ids = <String>{};
    for (final m in await pendingMutations()) {
      final type = m['type']?.toString() ?? '';
      if (!types.contains(type)) continue;
      final raw = m['payload_json'];
      if (raw is! String) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) continue;
        final id = decoded['id']?.toString() ?? '';
        if (id.isNotEmpty) ids.add(id);
      } catch (_) {}
    }
    return ids;
  }

  /// Une liste API complète remplace le cache : les lignes d'un autre
  /// périmètre (compte précédent, gros réaffecté) ne doivent pas rester.
  Future<void> _dropRowsAbsentFromSnapshot(
    String table,
    Set<String> keep, {
    required Set<String> pendingTypes,
  }) async {
    keep.addAll(await _pendingPayloadIds(pendingTypes));
    final d = await db;
    final existing = await d.query(table, columns: ['id']);
    for (final row in existing) {
      final id = row['id']?.toString() ?? '';
      if (id.isEmpty || keep.contains(id)) continue;
      await d.delete(table, where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<void> cacheReclamations(List<Map<String, dynamic>> rows) async {
    for (final row in rows) {
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      await upsertReclamation(row);
    }
  }

  Future<void> cacheInterventions(List<Map<String, dynamic>> rows) async {
    for (final row in rows) {
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      await upsertIntervention(row);
    }
  }

  Future<void> cacheAudits(List<Map<String, dynamic>> rows) async {
    for (final row in rows) {
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      await upsertAudit(row);
    }
  }

  Future<void> cacheContrats(List<Map<String, dynamic>> rows) async {
    for (final row in rows) {
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      await upsertContrat(row);
    }
  }

  /// Vide le cache métier au changement de compte (évite d'afficher un autre périmètre).
  Future<void> clearBusinessCache() async {
    final d = await db;
    for (final table in [
      'points_vente',
      'refrigerateurs',
      'affectations',
      'reclamations',
      'interventions',
      'audits',
      'resultats_audit',
      'contrats',
      'pieces_jointes',
      'villes',
      'pending_mutations',
      'pending_photos',
    ]) {
      try {
        await d.delete(table);
      } catch (_) {}
    }
  }

  /// Mémorise lat/lon renvoyés par `/api/carte/points-vente` pour l'usage hors ligne.
  Future<void> cacheCartePoints(List<Map<String, dynamic>> points) async {
    final d = await db;
    for (final p in points) {
      final id = (p['point_vente_id'] ?? p['id'])?.toString();
      if (id == null || id.isEmpty) continue;
      final existing = await d.query('points_vente', where: 'id = ?', whereArgs: [id]);
      final payload = <String, dynamic>{};
      if (existing.isNotEmpty) {
        final raw = existing.first['payload_json'];
        if (raw is String && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) payload.addAll(Map<String, dynamic>.from(decoded));
        }
      }
      payload['id'] = id;
      final code = (p['code'] ?? p['point_vente_code'])?.toString().trim() ?? '';
      final nom = (p['nom'] ?? p['point_vente_nom'])?.toString().trim() ?? '';
      if (code.isNotEmpty) payload['code'] = code;
      if (nom.isNotEmpty) payload['nom'] = nom;
      payload['code'] = payload['code'] ?? '';
      payload['nom'] = payload['nom'] ?? '';
      if (p['adresse'] != null) payload['adresse'] = p['adresse'];
      if (p['type_point_vente'] != null) {
        payload['type_point_vente'] = p['type_point_vente'];
      }
      for (final key in [
        'zone_id',
        'zone_nom',
        'ville_id',
        'ville_nom',
        'revendeur_gros_id',
        'revendeur_gros_nom',
        'revendeur_detaille_nom',
        'telephone',
        'responsable',
      ]) {
        if (p[key] != null) payload[key] = p[key].toString();
      }
      if (p['refrigerateurs'] is List) {
        payload['refrigerateurs'] = p['refrigerateurs'];
      }
      payload['lat'] = p['lat'];
      payload['lon'] = p['lon'];
      await upsertPointVente(payload);
    }
  }

  /// Points de vente géolocalisés (lat/lon du pull) + compteurs d'état des frigos.
  Future<List<Map<String, dynamic>>> listCartePoints() async {
    final d = await db;
    final pvs = await d.query('points_vente', orderBy: 'nom');
    final affs = await d.query('affectations');
    final frigos = await d.query('refrigerateurs');
    final etatById = <String, String>{
      for (final f in frigos)
        if (f['id'] != null) f['id'] as String: (f['etat'] as String?) ?? '',
    };
    final serieById = <String, String>{
      for (final f in frigos)
        if (f['id'] != null)
          f['id'] as String: (f['numero_serie'] as String?) ?? '',
    };
    final frigosByPv = <String, List<Map<String, String>>>{};
    for (final a in affs) {
      final pv = a['point_vente_id'] as String?;
      final fid = a['refrigerateur_id'] as String?;
      if (pv == null || fid == null || fid.isEmpty) continue;
      frigosByPv.putIfAbsent(pv, () => []).add({
        'numero_serie': serieById[fid] ?? '',
        'etat': etatById[fid] ?? '',
      });
    }
    final out = <Map<String, dynamic>>[];
    for (final pv in pvs) {
      Map<String, dynamic> payload = {};
      final raw = pv['payload_json'];
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) payload = Map<String, dynamic>.from(decoded);
      }
      final lat = _asDouble(payload['lat']);
      final lon = _asDouble(payload['lon']);
      if (lat == null || lon == null) continue;
      final cached = carteFrigos(payload['refrigerateurs']);
      final local = frigosByPv[pv['id'] as String] ?? const <Map<String, String>>[];
      final fr = cached.isNotEmpty ? cached : local.map(carteFrigo).toList();
      out.add({
        'id': pv['id'],
        'code': pv['code'],
        'nom': pv['nom'],
        'adresse': payload['adresse']?.toString() ?? '',
        'type': payload['type_point_vente']?.toString() ?? 'AUTRE',
        'zone_id': payload['zone_id']?.toString() ?? '',
        'zone_nom': payload['zone_nom']?.toString() ?? '',
        'ville_id': payload['ville_id']?.toString() ?? '',
        'ville_nom': payload['ville_nom']?.toString() ?? '',
        'revendeur_gros_id': payload['revendeur_gros_id']?.toString() ?? '',
        'revendeur_gros_nom': payload['revendeur_gros_nom']?.toString() ?? '',
        'revendeur_detaille_nom': payload['revendeur_detaille_nom']?.toString() ?? '',
        'telephone': payload['telephone']?.toString() ?? '',
        'responsable': payload['responsable']?.toString() ?? '',
        'lat': lat,
        'lon': lon,
        'frigos': fr,
        'nb_panne': fr.where((f) => f['etat'] == 'EN_PANNE' || f['etat'] == 'HORS_SERVICE').length,
        'nb_maint': fr.where((f) => f['etat'] == 'EN_MAINTENANCE').length,
        'nb_ok': fr.where((f) => f['etat'] == 'FONCTIONNEL').length,
      });
    }
    return out;
  }

  Future<List<Map<String, dynamic>>> listRefrigerateurs() async {
    final d = await db;
    return rowsWithPayload(
        await d.query('refrigerateurs', orderBy: 'numero_serie'));
  }

  Future<List<Map<String, dynamic>>> listAffectations({String? statut}) async {
    final d = await db;
    final rows = statut == null
        ? await d.query('affectations')
        : await d.query('affectations', where: 'statut = ?', whereArgs: [statut]);
    return rowsWithPayload(rows);
  }

  Future<List<Map<String, dynamic>>> listReclamations() async {
    final d = await db;
    return rowsWithPayload(
        await d.query('reclamations', orderBy: 'reference DESC'));
  }

  Future<List<Map<String, dynamic>>> listInterventions({String? technicienId}) async {
    final d = await db;
    final rows = technicienId == null
        ? await d.query('interventions', orderBy: 'date_planifiee DESC')
        : await d.query(
            'interventions',
            where: 'technicien_id = ?',
            whereArgs: [technicienId],
            orderBy: 'date_planifiee DESC',
          );
    return rowsWithPayload(rows);
  }

  Future<Map<String, dynamic>?> getIntervention(String id) async {
    final d = await db;
    final rows = await d.query('interventions', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : rowWithPayload(rows.first);
  }

  Future<List<Map<String, dynamic>>> listAudits({String? auditeurId}) async {
    final d = await db;
    final rows = auditeurId == null
        ? await d.query('audits', orderBy: 'date_planifiee DESC')
        : await d.query(
            'audits',
            where: 'auditeur_id = ?',
            whereArgs: [auditeurId],
            orderBy: 'date_planifiee DESC',
          );
    return rowsWithPayload(rows);
  }

  Future<Map<String, dynamic>?> getAudit(String id) async {
    final d = await db;
    final rows = await d.query('audits', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : rowWithPayload(rows.first);
  }

  Future<List<Map<String, dynamic>>> listCriteres(String modeleId) async {
    final d = await db;
    return rowsWithPayload(await d.query(
      'criteres_audit',
      where: 'modele_id = ?',
      whereArgs: [modeleId],
      orderBy: 'ordre ASC',
    ));
  }

  Future<List<Map<String, dynamic>>> listResultats(String auditId) async {
    final d = await db;
    return rowsWithPayload(await d.query(
      'resultats_audit',
      where: 'audit_id = ?',
      whereArgs: [auditId],
    ));
  }

  Future<List<Map<String, dynamic>>> listContrats() async {
    final d = await db;
    return rowsWithPayload(await d.query('contrats', orderBy: 'reference'));
  }

  Future<List<Map<String, dynamic>>> listModelesAudit() async {
    final d = await db;
    return rowsWithPayload(await d.query('modeles_audit', orderBy: 'code'));
  }

  Future<void> upsertModeleRefrigerateur(Map<String, dynamic> row) async {
    final id = row['id']?.toString();
    if (id == null || id.isEmpty) return;
    final d = await db;
    final volume = row['volume_litres'];
    await d.insert(
      'modeles_refrigerateur',
      {
        'id': id,
        'marque': row['marque']?.toString() ?? '',
        'modele': row['modele']?.toString() ?? '',
        'volume_litres': volume is num
            ? volume.round()
            : int.tryParse('${volume ?? ''}'),
        'payload_json': jsonEncode(row),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> replaceModelesRefrigerateur(
    List<Map<String, dynamic>> rows,
  ) async {
    final keep = <String>{};
    for (final row in rows) {
      final id = row['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      keep.add(id);
      await upsertModeleRefrigerateur(row);
    }
    final d = await db;
    final existing = await d.query('modeles_refrigerateur', columns: ['id']);
    for (final row in existing) {
      final id = row['id']?.toString() ?? '';
      if (id.isEmpty || keep.contains(id)) continue;
      await d.delete('modeles_refrigerateur', where: 'id = ?', whereArgs: [id]);
    }
  }

  static bool _isPlaceholderModeleName(String? marque, String? modele) {
    final m = (modele ?? '').trim();
    final b = (marque ?? '').trim();
    final mLower = m.toLowerCase();
    if (mLower == 'modèle' || mLower == 'modele') return true;
    if (m.isNotEmpty || b.isNotEmpty) return false;
    return true;
  }

  /// True si le cache modèles ne contient que des libellés génériques « Modèle ».
  Future<bool> modelesLookPlaceholder() async {
    final rows = await listModelesLocal(allowDerive: false);
    if (rows.isEmpty) return true;
    var placeholders = 0;
    for (final r in rows) {
      if (_isPlaceholderModeleName(
        r['marque']?.toString(),
        r['modele']?.toString(),
      )) {
        placeholders++;
      }
    }
    return placeholders >= rows.length;
  }

  List<Map<String, dynamic>> _modelesFromFrigos(
    List<Map<String, dynamic>> frigos,
  ) {
    final byId = <String, Map<String, dynamic>>{};
    for (final f in frigos) {
      final id = f['modele_id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final marque = '${f['marque'] ?? f['modele_marque'] ?? ''}'.trim();
      final modele =
          '${f['modele'] ?? f['modele_nom'] ?? f['modele_libelle'] ?? ''}'
              .trim();
      final volume = f['volume_litres'] ?? f['modele_volume_litres'];
      final next = {
        'id': id,
        'marque': marque,
        // Ne jamais stocker le libellé générique « Modèle » : le form
        // le réaffiche tel quel dans le combo.
        'modele': (modele.toLowerCase() == 'modèle' ||
                modele.toLowerCase() == 'modele')
            ? ''
            : modele,
        'libelle': f['modele_libelle'] ?? modele,
        'volume_litres': volume,
        'code': f['modele_code'] ?? id,
      };
      final existing = byId[id];
      if (existing == null ||
          (_isPlaceholderModeleName(
                existing['marque']?.toString(),
                existing['modele']?.toString(),
              ) &&
              !_isPlaceholderModeleName(marque, next['modele']?.toString()))) {
        byId[id] = next;
      }
    }
    return byId.values.toList()
      ..sort((a, b) => '${a['marque']}${a['modele']}'
          .compareTo('${b['marque']}${b['modele']}'));
  }

  List<Map<String, dynamic>> _villesFromPdvs(
    List<Map<String, dynamic>> pdvs,
  ) {
    final byId = <String, Map<String, dynamic>>{};
    for (final pv in pdvs) {
      final id = pv['ville_id']?.toString() ?? '';
      if (id.isEmpty) continue;
      byId.putIfAbsent(id, () {
        final nom = pv['ville_nom']?.toString() ?? id;
        final code = pv['ville_code']?.toString() ?? '';
        return {
          'id': id,
          'nom': nom,
          'code': code.isEmpty ? nom : code,
        };
      });
    }
    return byId.values.toList()
      ..sort((a, b) => '${a['nom']}'.compareTo('${b['nom']}'));
  }

  /// Remplit modèles / villes à partir du parc déjà en SQLite (sync ancien).
  ///
  /// [forcePlaceholders] : remplace aussi les lignes dont le nom est encore
  /// le générique « Modèle » (backfill trop tôt, avant enrichissement).
  Future<void> backfillReferentiels({bool forcePlaceholders = false}) async {
    final modelesCount = await countRows('modeles_refrigerateur');
    final needModeles = modelesCount == 0 ||
        (forcePlaceholders && await modelesLookPlaceholder());
    if (needModeles) {
      final derived = _modelesFromFrigos(await listRefrigerateurs());
      if (derived.isNotEmpty &&
          (modelesCount == 0 ||
              !_modelesListPlaceholder(derived))) {
        await replaceModelesRefrigerateur(derived);
      }
    }
    if (await countRows('villes') == 0) {
      final derived = _villesFromPdvs(await listPointsVente());
      if (derived.isNotEmpty) await replaceVilles(derived);
    }
  }

  bool _modelesListPlaceholder(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return true;
    return rows.every(
      (r) => _isPlaceholderModeleName(
        r['marque']?.toString(),
        r['modele']?.toString(),
      ),
    );
  }

  /// Cache dédié (rempli au sync / chargement online), sinon déduit des frigos.
  Future<List<Map<String, dynamic>>> listModelesLocal({
    bool allowDerive = true,
  }) async {
    final d = await db;
    final cached =
        await d.query('modeles_refrigerateur', orderBy: 'marque, modele');
    if (cached.isNotEmpty) {
      final rows = rowsWithPayload(cached);
      if (!allowDerive || !_modelesListPlaceholder(rows)) return rows;
      final derived = _modelesFromFrigos(await listRefrigerateurs());
      if (derived.isNotEmpty && !_modelesListPlaceholder(derived)) {
        await replaceModelesRefrigerateur(derived);
        return derived;
      }
      return rows;
    }
    if (!allowDerive) return const [];
    final derived = _modelesFromFrigos(await listRefrigerateurs());
    if (derived.isNotEmpty) {
      await replaceModelesRefrigerateur(derived);
    }
    return derived;
  }

  /// Villes du cache dédié, sinon déduites des PdV.
  Future<List<Map<String, dynamic>>> listVillesLocal() async {
    final d = await db;
    final cached = await d.query('villes', orderBy: 'nom');
    if (cached.isNotEmpty) return rowsWithPayload(cached);
    final derived = _villesFromPdvs(await listPointsVente());
    if (derived.isNotEmpty) await replaceVilles(derived);
    return derived;
  }

  /// Clients détaillants déduits de l’arbre / PdV locaux.
  Future<List<Map<String, dynamic>>> listClientsLocal() async {
    final tree = await listClientsArbreLocal();
    return [
      for (final c in tree)
        {
          'id': c['id'],
          'code': c['code'],
          'raison_sociale': c['raison_sociale'],
          'telephone': c['telephone'],
          'nb_pdv': c['nb_pdv'],
          'nb_frigos': c['nb_frigos'],
        },
    ];
  }

  /// Approximation hors ligne depuis les PdV synchronisés.
  Future<List<Map<String, dynamic>>> listRevendeursGrosLocal() async {
    final pdvs = await listPointsVente();
    final byId = <String, Map<String, dynamic>>{};
    final clientsByGros = <String, Set<String>>{};
    final frigosByGros = <String, int>{};
    for (final pv in pdvs) {
      final id = pv['revendeur_gros_id']?.toString() ?? '';
      if (id.isEmpty) continue;
      byId.putIfAbsent(id, () {
        return {
          'id': id,
          'code': pv['revendeur_gros_code'] ?? id,
          'raison_sociale':
              pv['revendeur_gros_nom'] ?? 'Revendeur gros',
          'telephone': pv['telephone'],
          'nb_clients': 0,
          'nb_frigos': 0,
        };
      });
      final clientId = pv['revendeur_detaille_id']?.toString() ??
          pv['client_id']?.toString();
      if (clientId != null && clientId.isNotEmpty) {
        clientsByGros.putIfAbsent(id, () => <String>{}).add(clientId);
      }
      final n = pv['nb_frigos'];
      frigosByGros[id] =
          (frigosByGros[id] ?? 0) + (n is num ? n.toInt() : 0);
    }
    for (final e in byId.entries) {
      e.value['nb_clients'] = clientsByGros[e.key]?.length ?? 0;
      e.value['nb_frigos'] = frigosByGros[e.key] ?? 0;
    }
    return byId.values.toList()
      ..sort((a, b) =>
          '${a['raison_sociale']}'.compareTo('${b['raison_sociale']}'));
  }

  Future<Map<String, dynamic>?> findFrigoByQr(String code) async {
    final d = await db;
    final q = code.trim();
    // Legacy GLACETRACK:FRIGO:serie ou deep-link …/q/frigo/serie
    var serie = q;
    final legacy = RegExp(r'^GLACETRACK:FRIGO:(.+)$', caseSensitive: false)
        .firstMatch(q);
    if (legacy != null) {
      serie = legacy.group(1)!.trim();
    } else {
      final path = RegExp(r'(?:^|/)q/frigo/([^/?#]+)', caseSensitive: false)
          .firstMatch(q);
      if (path != null) {
        serie = Uri.decodeComponent(path.group(1)!).trim();
      }
    }
    final rows = await d.query(
      'refrigerateurs',
      where: 'numero_serie = ? OR qr_payload = ? OR id = ? OR numero_serie = ?',
      whereArgs: [q, q, q, serie],
    );
    return rows.isEmpty ? null : rowWithPayload(rows.first);
  }

  /// Arbre clients approximatif depuis le cache PdV / conservateurs (hors ligne).
  Future<List<Map<String, dynamic>>> listClientsArbreLocal() async {
    final pdvs = await listPointsVente();
    final frigos = await listRefrigerateurs();
    final affs = await listAffectations();
    final frigoById = {for (final f in frigos) f['id']?.toString() ?? '': f};
    final frigosByPdv = <String, List<Map<String, dynamic>>>{};
    for (final a in affs) {
      final pv = a['point_vente_id']?.toString() ?? '';
      final fid = a['refrigerateur_id']?.toString() ?? '';
      if (pv.isEmpty || fid.isEmpty) continue;
      final f = frigoById[fid];
      if (f != null) frigosByPdv.putIfAbsent(pv, () => []).add(f);
    }
    final byClient = <String, Map<String, dynamic>>{};
    for (final pv in pdvs) {
      final clientId = pv['revendeur_detaille_id']?.toString() ??
          pv['client_id']?.toString() ??
          'local';
      final client = byClient.putIfAbsent(clientId, () {
        return {
          'id': clientId,
          'code': pv['revendeur_detaille_code'] ?? pv['code'] ?? clientId,
          'raison_sociale':
              pv['revendeur_detaille_nom'] ?? pv['nom'] ?? 'Client local',
          'points_vente': <Map<String, dynamic>>[],
          'nb_pdv': 0,
          'nb_frigos': 0,
          'volume_total_litres': 0,
        };
      });
      final list = (client['points_vente'] as List).cast<Map<String, dynamic>>();
      final attached = frigosByPdv[pv['id']?.toString() ?? ''] ?? const [];
      final litres = attached.fold<int>(
        0,
        (sum, f) => sum + (f['volume_litres'] is num ? (f['volume_litres'] as num).toInt() : 0),
      );
      list.add({
        ...pv,
        'frigos': attached,
        'nb_frigos': attached.length,
        'volume_total_litres': litres,
      });
      client['nb_pdv'] = list.length;
      client['nb_frigos'] =
          (client['nb_frigos'] as int) + attached.length;
      client['volume_total_litres'] =
          (client['volume_total_litres'] as int) + litres;
    }
    return byClient.values.toList()
      ..sort((a, b) => '${a['raison_sociale']}'.compareTo('${b['raison_sociale']}'));
  }

  Future<void> enqueueMutation({
    required String cle,
    required String type,
    required Map<String, dynamic> payload,
    required DateTime clientCreeLe,
  }) async {
    final d = await db;
    await d.insert(
      'pending_mutations',
      {
        'cle': cle,
        'type': type,
        'payload_json': jsonEncode(payload),
        'client_cree_le': clientCreeLe.toUtc().toIso8601String(),
        'envoyee': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Annule les mutations en file qui concernent cet id (create/update).
  Future<int> cancelPendingForEntity({
    required String id,
    String? alsoField,
  }) async {
    final d = await db;
    final pending = await pendingMutations();
    var n = 0;
    for (final m in pending) {
      final raw = m['payload_json'];
      if (raw is! String) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) continue;
        final payload = Map<String, dynamic>.from(decoded);
        final hit = payload['id']?.toString() == id ||
            (alsoField != null && payload[alsoField]?.toString() == id);
        if (!hit) continue;
        await d.delete(
          'pending_mutations',
          where: 'cle = ?',
          whereArgs: [m['cle']],
        );
        n++;
      } catch (_) {}
    }
    return n;
  }

  Future<void> deleteLocalById(String table, String id) async {
    final d = await db;
    await d.delete(table, where: 'id = ?', whereArgs: [id]);
  }

  /// Supprime un conservateur local + file associée (créations non poussées).
  Future<void> deleteRefrigerateurLocal(String id) async {
    await cancelPendingForEntity(id: id, alsoField: 'refrigerateur_id');
    final d = await db;
    await d.delete(
      'affectations',
      where: 'refrigerateur_id = ?',
      whereArgs: [id],
    );
    await d.delete('refrigerateurs', where: 'id = ?', whereArgs: [id]);
  }

  Future<bool> hasLocalSerie(String numeroSerie) async {
    final needle = numeroSerie.trim().toUpperCase();
    if (needle.isEmpty) return false;
    for (final r in await listRefrigerateurs()) {
      if ((r['numero_serie']?.toString() ?? '').trim().toUpperCase() ==
          needle) {
        return true;
      }
    }
    return false;
  }

  Future<List<Map<String, dynamic>>> pendingMutations() async {
    final d = await db;
    return d.query('pending_mutations', where: 'envoyee = 0');
  }

  Future<void> markSent(String cle) async {
    final d = await db;
    await d.update(
      'pending_mutations',
      {'envoyee': 1},
      where: 'cle = ?',
      whereArgs: [cle],
    );
  }

  Future<int> countPending() async {
    final d = await db;
    final r = await d.rawQuery(
      'SELECT COUNT(*) AS c FROM pending_mutations WHERE envoyee = 0',
    );
    return Sqflite.firstIntValue(r) ?? 0;
  }

  Future<void> enqueuePhoto({
    required String id,
    required String localPath,
    required String categorie,
    required String linkField,
    required String linkId,
  }) async {
    final d = await db;
    await d.insert(
      'pending_photos',
      {
        'id': id,
        'local_path': localPath,
        'categorie': categorie,
        'link_field': linkField,
        'link_id': linkId,
        'envoyee': 0,
        'client_cree_le': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<List<Map<String, dynamic>>> pendingPhotos() async {
    final d = await db;
    return d.query('pending_photos', where: 'envoyee = 0');
  }

  Future<void> markPhotoSent(String id) async {
    final d = await db;
    await d.update(
      'pending_photos',
      {'envoyee': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> countPendingPhotos() async {
    final d = await db;
    final r = await d.rawQuery(
      'SELECT COUNT(*) AS c FROM pending_photos WHERE envoyee = 0',
    );
    return Sqflite.firstIntValue(r) ?? 0;
  }
}
