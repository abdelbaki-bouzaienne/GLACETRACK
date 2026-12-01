import 'package:flutter/material.dart';

import '../models/session_user.dart';

/// Entrée de menu alignée sur `navForRole` du web.
class NavDest {
  const NavDest({
    required this.id,
    required this.label,
    required this.icon,
    this.group,
  });

  final String id;
  final String label;
  final IconData icon;
  /// Sous-groupe optionnel (ex. « Réseau »), comme sur le web.
  final String? group;
}

/// Catalogue complet du tiroir, dans le même ordre que le web.
List<NavDest> drawerNavFor(SessionUser? user) {
  if (user == null) {
    return const [NavDest(id: 'accueil', label: 'Accueil', icon: Icons.grid_view_outlined)];
  }
  if (user.estAdmin) {
    return const [
      NavDest(id: 'accueil', label: 'Dashboard', icon: Icons.grid_view_outlined),
      NavDest(id: 'utilisateurs', label: 'Utilisateurs', icon: Icons.manage_accounts_outlined),
      NavDest(id: 'referentiels', label: 'Référentiels', icon: Icons.map_outlined),
      NavDest(id: 'config', label: 'Configuration', icon: Icons.settings_outlined),
      NavDest(id: 'profil', label: 'Mon profil', icon: Icons.person_outline),
    ];
  }
  if (user.estResponsableSociete) {
    return const [
      NavDest(id: 'accueil', label: 'Dashboard', icon: Icons.grid_view_outlined),
      NavDest(id: 'carte', label: 'Carte', icon: Icons.place_outlined),
      NavDest(id: 'gros', label: 'Revendeurs gros', icon: Icons.apartment_outlined),
      NavDest(id: 'clients', label: 'Clients', icon: Icons.person_outline, group: 'Réseau'),
      NavDest(id: 'pdv', label: 'Points de vente', icon: Icons.storefront_outlined, group: 'Réseau'),
      NavDest(id: 'conservateurs', label: 'Conservateurs', icon: Icons.kitchen_outlined, group: 'Réseau'),
      NavDest(id: 'affectations', label: 'Affectations', icon: Icons.swap_horiz, group: 'Réseau'),
      NavDest(id: 'reclamations', label: 'Réclamations', icon: Icons.error_outline, group: 'Réseau'),
      NavDest(id: 'techniciens', label: 'Techniciens', icon: Icons.engineering_outlined),
      NavDest(id: 'interventions', label: 'Interventions', icon: Icons.build_outlined),
      NavDest(id: 'audits', label: 'Audits', icon: Icons.fact_check_outlined),
      NavDest(id: 'contrats', label: 'Contrats', icon: Icons.description_outlined),
      NavDest(id: 'profil', label: 'Mon profil', icon: Icons.person_outline),
    ];
  }
  if (user.estGros) {
    return const [
      NavDest(id: 'accueil', label: 'Dashboard', icon: Icons.grid_view_outlined),
      NavDest(id: 'carte', label: 'Carte', icon: Icons.place_outlined),
      NavDest(id: 'clients', label: 'Clients', icon: Icons.person_outline),
      NavDest(id: 'pdv', label: 'Points de vente', icon: Icons.storefront_outlined),
      NavDest(id: 'conservateurs', label: 'Conservateurs', icon: Icons.kitchen_outlined),
      NavDest(id: 'affectations', label: 'Affectations', icon: Icons.swap_horiz),
      NavDest(id: 'reclamations', label: 'Réclamations', icon: Icons.error_outline),
      NavDest(id: 'audits', label: 'Audits', icon: Icons.fact_check_outlined),
      NavDest(id: 'contrats', label: 'Contrats', icon: Icons.description_outlined),
      NavDest(id: 'profil', label: 'Mon profil', icon: Icons.person_outline),
    ];
  }
  if (user.estDetaille) {
    return const [
      NavDest(id: 'accueil', label: 'Dashboard', icon: Icons.grid_view_outlined),
      NavDest(id: 'carte', label: 'Carte', icon: Icons.place_outlined),
      NavDest(id: 'pdv', label: 'Points de vente', icon: Icons.storefront_outlined),
      NavDest(id: 'conservateurs', label: 'Conservateurs', icon: Icons.kitchen_outlined),
      NavDest(id: 'reclamations', label: 'Réclamations', icon: Icons.error_outline),
      NavDest(id: 'contrats', label: 'Contrats', icon: Icons.description_outlined),
      NavDest(id: 'profil', label: 'Mon profil', icon: Icons.person_outline),
    ];
  }
  if (user.estTechnicien) {
    return const [
      NavDest(id: 'accueil', label: 'Dashboard', icon: Icons.grid_view_outlined),
      NavDest(id: 'carte', label: 'Carte', icon: Icons.place_outlined),
      NavDest(id: 'conservateurs', label: 'Conservateurs', icon: Icons.kitchen_outlined),
      NavDest(id: 'interventions', label: 'Interventions', icon: Icons.build_outlined),
      NavDest(id: 'profil', label: 'Mon profil', icon: Icons.person_outline),
      // Extra terrain (pas sur le web).
      NavDest(id: 'qr', label: 'Scan QR', icon: Icons.qr_code_scanner),
    ];
  }
  if (user.estAuditeur) {
    return const [
      NavDest(id: 'accueil', label: 'Dashboard', icon: Icons.grid_view_outlined),
      NavDest(id: 'carte', label: 'Carte', icon: Icons.place_outlined),
      NavDest(id: 'audits', label: 'Audits', icon: Icons.fact_check_outlined),
      NavDest(id: 'profil', label: 'Mon profil', icon: Icons.person_outline),
      // Extra terrain (pas sur le web).
      NavDest(id: 'qr', label: 'Scan QR', icon: Icons.qr_code_scanner),
    ];
  }
  return const [
    NavDest(id: 'accueil', label: 'Dashboard', icon: Icons.grid_view_outlined),
    NavDest(id: 'profil', label: 'Mon profil', icon: Icons.person_outline),
  ];
}

/// Destinations de la barre du bas (sous-ensemble pratique).
List<String> bottomNavIdsFor(SessionUser? user) {
  if (user == null) return const ['accueil'];
  if (user.estAdmin) {
    return const ['accueil', 'utilisateurs', 'referentiels', 'config', 'profil'];
  }
  if (user.estResponsableSociete) {
    return const ['accueil', 'carte', 'conservateurs', 'interventions', 'audits'];
  }
  if (user.estGros) {
    return const ['accueil', 'carte', 'clients', 'pdv', 'conservateurs'];
  }
  if (user.estDetaille) {
    return const ['accueil', 'carte', 'pdv', 'conservateurs', 'reclamations'];
  }
  if (user.estTechnicien) {
    return const ['accueil', 'carte', 'conservateurs', 'interventions', 'qr'];
  }
  if (user.estAuditeur) {
    return const ['accueil', 'carte', 'audits', 'qr', 'profil'];
  }
  return const ['accueil', 'profil'];
}
