import '../api/client.dart';
import '../db/local_store.dart';
import '../models/session_user.dart';
import '../net/offline.dart';

/// Liste Conservateurs alignée sur `/api/refrigerateurs` (même source que le web).
///
/// Un succès API, y compris une liste vide, est la vérité du compte.
/// Le cache SQLite ne s'affiche qu'en cas d'échec réseau, et seulement
/// pour le périmètre du compte (sinon un ancien cache d'un autre gros
/// réapparaît dès que le serveur renvoie 0 conservateur).
Future<List<Map<String, dynamic>>> loadFrigosVisibles({
  required ApiClient api,
  required LocalStore store,
  SessionUser? user,
}) {
  return loadFrigosVisiblesFrom(
    remote: api.listRefrigerateurs,
    local: store.listRefrigerateurs,
    persistSnapshot: store.cacheRefrigerateurs,
    pendingLocal: store.pendingCreatedRefrigerateurs,
    user: user,
  );
}

Future<List<Map<String, dynamic>>> loadFrigosVisiblesFrom({
  required Future<List<Map<String, dynamic>>> Function() remote,
  required Future<List<Map<String, dynamic>>> Function() local,
  Future<void> Function(List<Map<String, dynamic>> rows)? persistSnapshot,
  Future<List<Map<String, dynamic>>> Function()? pendingLocal,
  SessionUser? user,
  int attempts = 3,
  Duration timeout = const Duration(seconds: 25),
}) async {
  Object? apiError;
  for (var i = 0; i < attempts; i++) {
    try {
      final rows = await remote().timeout(timeout);
      if (persistSnapshot != null) {
        try {
          await persistSnapshot(rows);
        } catch (_) {}
      }
      final pending = pendingLocal == null
          ? const <Map<String, dynamic>>[]
          : await pendingLocal();
      return sortFrigos(mergePendingFrigos(rows, pending));
    } catch (e) {
      apiError = e;
      if (i < attempts - 1) {
        await Future<void>.delayed(Duration(milliseconds: 350 * (i + 1)));
      }
    }
  }

  List<Map<String, dynamic>> localRows = const [];
  try {
    localRows = await local();
  } catch (_) {}
  final scoped = filterFrigosForUser(localRows, user);
  if (scoped.isNotEmpty) return sortFrigos(scoped);
  final err = apiError;
  if (err != null) {
    if (isOfflineError(err)) throw OfflineException(err);
    throw err;
  }
  return scoped;
}

/// Ajoute les créations locales encore en file, absentes de la réponse API.
List<Map<String, dynamic>> mergePendingFrigos(
  List<Map<String, dynamic>> apiRows,
  List<Map<String, dynamic>> pendingRows,
) {
  final byId = <String, Map<String, dynamic>>{};
  for (final row in apiRows) {
    final id = row['id']?.toString() ?? '';
    if (id.isEmpty) continue;
    byId[id] = row;
  }
  for (final row in pendingRows) {
    final id = row['id']?.toString() ?? '';
    if (id.isEmpty || byId.containsKey(id)) continue;
    byId[id] = row;
  }
  return byId.values.toList();
}

/// Hors ligne : un gros ne voit que son parc (et les lignes sans propriétaire).
List<Map<String, dynamic>> filterFrigosForUser(
  List<Map<String, dynamic>> rows,
  SessionUser? user,
) {
  if (user == null || !user.estGros) return rows;
  final grosId = user.revendeurGrosId?.trim() ?? '';
  if (grosId.isEmpty) return rows;
  return [
    for (final row in rows)
      if (_rowVisiblePourGros(row, grosId)) row,
  ];
}

bool _rowVisiblePourGros(Map<String, dynamic> row, String grosId) {
  final owner = row['revendeur_gros_id']?.toString().trim() ?? '';
  return owner == grosId;
}

List<Map<String, dynamic>> sortFrigos(List<Map<String, dynamic>> rows) {
  final out = [...rows]
    ..sort(
      (a, b) => (a['numero_serie'] ?? '')
          .toString()
          .compareTo((b['numero_serie'] ?? '').toString()),
    );
  return out;
}
