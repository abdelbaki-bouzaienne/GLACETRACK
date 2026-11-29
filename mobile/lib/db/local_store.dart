import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Cache SQLite offline-first : référentiels locaux + file de mutations.
class LocalStore {
  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'glacetrack.sqlite');
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE points_vente (
            id TEXT PRIMARY KEY,
            code TEXT NOT NULL,
            nom TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            updated_at TEXT,
            version INTEGER NOT NULL DEFAULT 1
          )
        ''');
        await db.execute('''
          CREATE TABLE refrigerateurs (
            id TEXT PRIMARY KEY,
            numero_serie TEXT NOT NULL,
            etat TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            updated_at TEXT,
            version INTEGER NOT NULL DEFAULT 1
          )
        ''');
        await db.execute('''
          CREATE TABLE affectations (
            id TEXT PRIMARY KEY,
            refrigerateur_id TEXT NOT NULL,
            point_vente_id TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            updated_at TEXT,
            version INTEGER NOT NULL DEFAULT 1
          )
        ''');
        await db.execute('''
          CREATE TABLE pending_mutations (
            cle TEXT PRIMARY KEY,
            type TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            client_cree_le TEXT NOT NULL,
            envoyee INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
    );
    return _db!;
  }

  Future<void> upsertPointVente(Map<String, dynamic> row) async {
    final d = await db;
    await d.insert(
      'points_vente',
      {
        'id': row['id'],
        'code': row['code'] ?? '',
        'nom': row['nom'] ?? '',
        'payload_json': jsonEncode(row),
        'updated_at': row['updated_at']?.toString(),
        'version': row['version'] ?? 1,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> upsertRefrigerateur(Map<String, dynamic> row) async {
    final d = await db;
    await d.insert(
      'refrigerateurs',
      {
        'id': row['id'],
        'numero_serie': row['numero_serie'] ?? '',
        'etat': row['etat'] ?? '',
        'payload_json': jsonEncode(row),
        'updated_at': row['updated_at']?.toString(),
        'version': row['version'] ?? 1,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> upsertAffectation(Map<String, dynamic> row) async {
    final d = await db;
    await d.insert(
      'affectations',
      {
        'id': row['id'],
        'refrigerateur_id': row['refrigerateur_id'] ?? '',
        'point_vente_id': row['point_vente_id'] ?? '',
        'payload_json': jsonEncode(row),
        'updated_at': row['updated_at']?.toString(),
        'version': row['version'] ?? 1,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> listPointsVente() async {
    final d = await db;
    return d.query('points_vente', orderBy: 'code');
  }

  Future<List<Map<String, dynamic>>> listRefrigerateurs() async {
    final d = await db;
    return d.query('refrigerateurs', orderBy: 'numero_serie');
  }

  Future<List<Map<String, dynamic>>> listAffectations() async {
    final d = await db;
    return d.query('affectations');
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
}
