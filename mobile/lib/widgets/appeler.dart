import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Numéro utilisable dans un lien `tel:`, ou null s'il n'y a pas de chiffres.
String? telephoneUtile(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  final digits = trimmed.replaceAll(RegExp(r'[^\d+]'), '');
  if (digits.isEmpty) return null;
  return digits;
}

String libelleAppel(String? responsable) {
  final nom = responsable?.trim() ?? '';
  if (nom.isEmpty) return 'Appeler';
  return 'Appeler $nom';
}

Future<void> appeler(BuildContext context, String? raw) async {
  final tel = telephoneUtile(raw);
  if (tel == null) return;
  final ok = await launchUrl(Uri.parse('tel:$tel'));
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Appel impossible sur cet appareil')),
    );
  }
}
