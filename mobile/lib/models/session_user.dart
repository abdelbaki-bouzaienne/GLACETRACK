import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class SessionUser {
  SessionUser({
    required this.id,
    required this.identifiant,
    required this.profil,
    this.nomComplet,
  });

  final String id;
  final String identifiant;
  final String profil;
  final String? nomComplet;

  bool get estTechnicien => profil == 'TECHNICIEN';
  bool get estAuditeur => profil == 'AUDITEUR';
  bool get estDetaille =>
      profil == 'RESPONSABLE_REVENDEUR_DETAILLE' ||
      profil == 'VENDEUR_DETAILLE';
  bool get estGros =>
      profil == 'RESPONSABLE_REVENDEUR_GROS' || profil == 'AGENT_REVENDEUR_GROS';
  bool get estSociete =>
      profil == 'ADMIN_SOCIETE' || profil == 'RESPONSABLE_SOCIETE';

  String get displayName {
    final n = nomComplet?.trim();
    if (n != null && n.isNotEmpty) return n;
    return identifiant;
  }

  String get roleLabel {
    if (estTechnicien) return 'Technicien';
    if (estAuditeur) return 'Auditeur';
    if (estDetaille) return 'Revendeur détaillé';
    if (estGros) return 'Revendeur gros';
    if (estSociete) return 'Société';
    return profil;
  }

  static SessionUser? fromPrefs(SharedPreferences prefs) {
    final raw = prefs.getString('utilisateur');
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return SessionUser(
        id: m['id'] as String,
        identifiant: m['identifiant'] as String? ?? '',
        profil: m['profil'] as String? ?? '',
        nomComplet: m['nom_complet'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}
