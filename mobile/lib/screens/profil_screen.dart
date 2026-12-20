import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/client.dart';
import '../app_version.dart';
import '../models/session_user.dart';

class ProfilScreen extends StatefulWidget {
  const ProfilScreen({super.key, required this.prefs, this.api});

  final SharedPreferences prefs;
  final ApiClient? api;

  @override
  State<ProfilScreen> createState() => _ProfilScreenState();
}

class _ProfilScreenState extends State<ProfilScreen> {
  String? _apiVersion;

  @override
  void initState() {
    super.initState();
    _loadHealth();
  }

  Future<void> _loadHealth() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final health = await api.fetchHealth();
      if (!mounted) return;
      setState(() => _apiVersion = health['version']?.toString());
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final user = SessionUser.fromPrefs(widget.prefs);
    final rows = <(String, String)>[
      ('Identifiant', user?.identifiant ?? '—'),
      ('Nom', user?.displayName ?? '—'),
      ('Profil', user?.roleLabel ?? '—'),
      ('Code profil', user?.profil ?? '—'),
      ('Version application', appVersion),
      ('Version API', _apiVersion ?? '—'),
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
        if (_apiVersion != null && _apiVersion != appVersion)
          Text(
            'Versions différentes : reconstruire l’API, le web et l’APK ensemble.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}
