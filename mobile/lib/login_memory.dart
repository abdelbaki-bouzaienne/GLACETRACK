import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

const _storageKey = 'glacetrack_login_memory';
const _maxEntries = 12;

class LoginEntry {
  const LoginEntry({
    required this.identifiant,
    required this.motDePasse,
    required this.derniere,
  });

  final String identifiant;
  final String motDePasse;
  final int derniere;

  Map<String, dynamic> toJson() => {
        'identifiant': identifiant,
        'motDePasse': motDePasse,
        'derniere': derniere,
      };

  static LoginEntry? fromJson(Map<String, dynamic> raw) {
    final id = raw['identifiant']?.toString().trim() ?? '';
    final pw = raw['motDePasse']?.toString();
    if (id.isEmpty || pw == null) return null;
    final derniere = raw['derniere'];
    return LoginEntry(
      identifiant: id,
      motDePasse: pw,
      derniere: derniere is int ? derniere : 0,
    );
  }
}

List<LoginEntry> _read(SharedPreferences prefs) {
  final raw = prefs.getString(_storageKey);
  if (raw == null || raw.isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const [];
    final list = decoded['entries'];
    if (list is! List) return const [];
    final out = <LoginEntry>[];
    for (final item in list) {
      if (item is! Map) continue;
      final entry = LoginEntry.fromJson(Map<String, dynamic>.from(item));
      if (entry != null) out.add(entry);
    }
    return out;
  } catch (_) {
    return const [];
  }
}

Future<void> _write(SharedPreferences prefs, List<LoginEntry> entries) async {
  await prefs.setString(
    _storageKey,
    jsonEncode({'entries': [for (final e in entries) e.toJson()]}),
  );
}

List<String> listIdentifiants(SharedPreferences prefs) {
  final entries = [..._read(prefs)]..sort((a, b) => b.derniere.compareTo(a.derniere));
  return [for (final e in entries) e.identifiant];
}

String? passwordFor(SharedPreferences prefs, String identifiant) {
  final id = identifiant.trim().toLowerCase();
  if (id.isEmpty) return null;
  for (final e in _read(prefs)) {
    if (e.identifiant.toLowerCase() == id) return e.motDePasse;
  }
  return null;
}

LoginEntry? lastLogin(SharedPreferences prefs) {
  final entries = [..._read(prefs)]..sort((a, b) => b.derniere.compareTo(a.derniere));
  return entries.isEmpty ? null : entries.first;
}

Future<void> rememberLogin(
  SharedPreferences prefs,
  String identifiant,
  String motDePasse,
) async {
  final id = identifiant.trim();
  if (id.isEmpty) return;
  final now = DateTime.now().millisecondsSinceEpoch;
  final others = _read(prefs)
      .where((e) => e.identifiant.toLowerCase() != id.toLowerCase())
      .toList();
  final entries = [
    LoginEntry(identifiant: id, motDePasse: motDePasse, derniere: now),
    ...others,
  ].take(_maxEntries).toList();
  await _write(prefs, entries);
}

Future<void> forgetIdentifiant(SharedPreferences prefs, String identifiant) async {
  final id = identifiant.trim().toLowerCase();
  await _write(
    prefs,
    _read(prefs).where((e) => e.identifiant.toLowerCase() != id).toList(),
  );
  await forgetOfflineUser(prefs, identifiant);
}

const _offlineUsersKey = 'glacetrack_offline_users';

Map<String, String> _readOfflineUsers(SharedPreferences prefs) {
  final raw = prefs.getString(_offlineUsersKey);
  if (raw == null || raw.isEmpty) return {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return {};
    return {
      for (final e in decoded.entries)
        if (e.key is String && e.value is String) e.key as String: e.value as String,
    };
  } catch (_) {
    return {};
  }
}

/// Snapshot profil pour rouvrir l’app hors ligne après déconnexion.
Future<void> rememberOfflineUser(
  SharedPreferences prefs,
  String identifiant,
  Map<String, dynamic> utilisateur,
) async {
  final id = identifiant.trim().toLowerCase();
  if (id.isEmpty) return;
  final map = _readOfflineUsers(prefs);
  map[id] = jsonEncode(utilisateur);
  await prefs.setString(_offlineUsersKey, jsonEncode(map));
}

String? offlineUserJson(SharedPreferences prefs, String identifiant) {
  final id = identifiant.trim().toLowerCase();
  if (id.isEmpty) return null;
  return _readOfflineUsers(prefs)[id];
}

Future<void> forgetOfflineUser(
  SharedPreferences prefs,
  String identifiant,
) async {
  final id = identifiant.trim().toLowerCase();
  final map = _readOfflineUsers(prefs)..remove(id);
  await prefs.setString(_offlineUsersKey, jsonEncode(map));
}
