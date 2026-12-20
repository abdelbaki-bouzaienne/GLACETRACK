import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/session_user.dart';

class ProfilScreen extends StatelessWidget {
  const ProfilScreen({super.key, required this.prefs});

  final SharedPreferences prefs;

  @override
  Widget build(BuildContext context) {
    final user = SessionUser.fromPrefs(prefs);
    final rows = <(String, String)>[
      ('Identifiant', user?.identifiant ?? '—'),
      ('Nom', user?.displayName ?? '—'),
      ('Profil', user?.roleLabel ?? '—'),
      ('Code profil', user?.profil ?? '—'),
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Mon profil', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          'Les digests e-mail et le changement de mot de passe restent sur le web.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 16),
        for (final row in rows)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(row.$1),
            subtitle: Text(row.$2),
          ),
      ],
    );
  }
}
