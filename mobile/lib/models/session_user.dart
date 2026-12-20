import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class SessionUser {
  SessionUser({
    required this.id,
    required this.identifiant,
    required this.profil,
    this.nomComplet,
    this.revendeurGrosId,
    this.revendeurDetailleId,
  });

  final String id;
  final String identifiant;
  final String profil;
  final String? nomComplet;
  final String? revendeurGrosId;
  final String? revendeurDetailleId;

  bool get estTechnicien => profil == 'TECHNICIEN';
  bool get estAuditeur => profil == 'AUDITEUR';
  bool get estDetaille =>
      profil == 'RESPONSABLE_REVENDEUR_DETAILLE' ||
      profil == 'VENDEUR_DETAILLE';
  bool get estGros =>
      profil == 'RESPONSABLE_REVENDEUR_GROS' ||
      profil == 'AGENT_REVENDEUR_GROS';
  bool get estAdmin => profil == 'ADMIN_SOCIETE';
  bool get estSociete =>
      profil == 'ADMIN_SOCIETE' || profil == 'RESPONSABLE_SOCIETE';
  bool get estResponsableSociete => profil == 'RESPONSABLE_SOCIETE';
  bool get estResponsableGros => profil == 'RESPONSABLE_REVENDEUR_GROS';

  /// CRUD clients et points de vente — responsable revendeur gros.
  bool get canWriteReseau => estResponsableGros;

  /// CRUD conservateurs et affectations — gros ou responsable société.
  bool get canWriteParc => estResponsableGros || estResponsableSociete;

  /// Gros, techniciens, interventions, contrats, audits — responsable société.
  bool get canWriteSociete => estResponsableSociete;

  bool get canCreateReclamation =>
      estResponsableSociete || estResponsableGros || estDetaille;

  bool get canValiderReclamation => estResponsableSociete || estResponsableGros;

  bool get canPlanAudit => estResponsableSociete || estResponsableGros;

  bool get canWriteContrat => estResponsableSociete || estResponsableGros;

  bool get canSignContrat => canWriteContrat || estDetaille;

  String get displayName {
    final n = nomComplet?.trim();
    if (n != null && n.isNotEmpty) return n;
    return identifiant;
  }

  String get roleLabel {
    if (estTechnicien) return 'Technicien';
    if (estAuditeur) return 'Auditeur';
    if (estDetaille) return 'Revendeur détaillant';
    if (estGros) return 'Revendeur gros';
    if (estResponsableSociete) return 'Responsable société';
    if (estAdmin) return 'Admin société';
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
        revendeurGrosId: m['revendeur_gros_id'] as String?,
        revendeurDetailleId: m['revendeur_detaille_id'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}
