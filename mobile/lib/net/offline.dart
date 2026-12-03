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
      text.contains('no address associated');
}

Future<T> guardNetwork<T>(Future<T> Function() run) async {
  try {
    return await run();
  } catch (e) {
    if (isOfflineError(e)) throw OfflineException(e);
    rethrow;
  }
}

/// Tente l'API ; si le téléphone est hors ligne, lit le cache SQLite.
Future<List<Map<String, dynamic>>> remoteOrLocal({
  required Future<List<Map<String, dynamic>>> Function() remote,
  required Future<List<Map<String, dynamic>>> Function() local,
}) async {
  try {
    return await remote();
  } catch (e) {
    if (!isOfflineError(e)) rethrow;
    return local();
  }
}
