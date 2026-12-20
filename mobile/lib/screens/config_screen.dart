import 'package:flutter/material.dart';

import '../api/client.dart';
import '../app_version.dart';
import '../models/session_user.dart';

class ConfigScreen extends StatelessWidget {
  const ConfigScreen({super.key, required this.api, required this.user});

  final ApiClient api;
  final SessionUser? user;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Configuration', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          'Paramètres plateforme : utilisateurs, rôles et référentiels.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 16),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.cloud_outlined),
          title: const Text('API'),
          subtitle: Text(api.baseUrl),
        ),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.info_outline),
          title: Text('Version application'),
          subtitle: Text(appVersion),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.badge_outlined),
          title: const Text('Compte connecté'),
          subtitle: Text(user == null ? '—' : '${user!.identifiant} · ${user!.roleLabel}'),
        ),
        const SizedBox(height: 12),
        Text(
          'La configuration détaillée (création d’utilisateurs, sync geo) se fait sur le web.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
