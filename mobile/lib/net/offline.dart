import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Erreur réseau / DNS : l'app doit basculer sur le cache SQLite.
class OfflineException implements Exception {
  OfflineException([this.cause]);

  final Object? cause;

  @override
  String toString() =>
      'Hors ligne — données locales utilisées. Synchronisez dès que le réseau revient.';
}

bool isOfflineError(Object error) {
  if (error is OfflineException) return true;
  if (error is SocketException) return true;
  if (error is TimeoutException) return true;
  if (error is http.ClientException) return true;
  if (error is HttpException) return true;
  final text = error.toString().toLowerCase();
  return text.contains('socketexception') ||
      text.contains('failed host lookup') ||
      text.contains('network is unreachable') ||
      text.contains('connection refused') ||
      text.contains('connection reset') ||
      text.contains('connection abort') ||
      text.contains('broken pipe') ||
      text.contains('timed out') ||
      text.contains('timeout') ||
      text.contains('clientexception') ||
      text.contains('failed to connect') ||
      text.contains('network_unreachable') ||
      text.contains('nodename nor servname') ||
      text.contains('no address associated') ||
      text.contains('stack overflow');
}

Future<T> guardNetwork<T>(
  Future<T> Function() run, {
  Duration timeout = const Duration(seconds: 8),
}) async {
  try {
    return await run().timeout(timeout);
  } catch (e) {
    if (isOfflineError(e)) throw OfflineException(e);
    rethrow;
  }
}

/// Tente l'API, avec reprises ; en échec, lit le cache SQLite.
///
/// Au premier login le cache est vide : un timeout isolé ne doit pas
/// s'afficher comme « aucune donnée ». On ne retombe sur le local que
/// s'il contient déjà des lignes ; sinon l'erreur remonte pour réessayer.
/// [persist] mémorise la réponse API pour que dashboard et listes restent alignés.
Future<List<Map<String, dynamic>>> remoteOrLocal({
  required Future<List<Map<String, dynamic>>> Function() remote,
  required Future<List<Map<String, dynamic>>> Function() local,
  Future<void> Function(List<Map<String, dynamic>> rows)? persist,
  Duration timeout = const Duration(seconds: 25),
  int attempts = 3,
}) async {
  Object? lastError;
  for (var i = 0; i < attempts; i++) {
    try {
      final rows = await remote().timeout(timeout);
      if (persist != null) {
        try {
          await persist(rows);
        } catch (_) {}
      }
      return rows;
    } catch (e) {
      lastError = e;
      if (i < attempts - 1) {
        await Future<void>.delayed(Duration(milliseconds: 350 * (i + 1)));
      }
    }
  }
  List<Map<String, dynamic>> localRows = const [];
  try {
    localRows = await local();
  } catch (_) {}
  if (localRows.isNotEmpty) return localRows;
  final err = lastError;
  if (err != null) {
    if (isOfflineError(err)) throw OfflineException(err);
    throw err;
  }
  return localRows;
}
