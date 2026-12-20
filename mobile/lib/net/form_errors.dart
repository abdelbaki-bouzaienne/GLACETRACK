import 'offline.dart';

/// Message utilisateur pour les formulaires : jamais de ClientException / 500 brut.
String formErrorMessage(
  Object error, {
  String offlineHint =
      'Hors ligne — action enregistrée en local si possible, sinon synchronisez puis réessayez.',
}) {
  if (isOfflineError(error)) return offlineHint;
  var text = error.toString().trim();
  text = text.replaceFirst(RegExp(r'^Exception:\s*', caseSensitive: false), '');
  final low = text.toLowerCase();
  if (low.contains('internal server error') || low == '500') {
    return 'Le serveur a refusé l’enregistrement (périmètre, doublon ou donnée invalide). '
        'Vérifiez ville, client et code, puis réessayez.';
  }
  if (text.length > 280) return '${text.substring(0, 280)}…';
  return text;
}

/// Tente l’API ; si hors ligne, exécute le fallback local (file SQLite).
Future<T> onlineOrQueue<T>({
  required Future<T> Function() online,
  required Future<T> Function() queue,
}) async {
  try {
    return await online();
  } catch (e) {
    if (!isOfflineError(e)) rethrow;
    return queue();
  }
}
