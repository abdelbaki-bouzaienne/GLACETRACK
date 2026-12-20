import 'package:flutter/material.dart';

import '../api/client.dart';
import '../net/offline.dart';

class ReferentielsScreen extends StatefulWidget {
  const ReferentielsScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<ReferentielsScreen> createState() => _ReferentielsScreenState();
}

class _ReferentielsScreenState extends State<ReferentielsScreen> {
  late Future<_RefsData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_RefsData> _load() async {
    final villes = await widget.api.listVilles();
    final modeles = await widget.api.listModeles();
    return _RefsData(villes: villes, modeles: modeles);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_RefsData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                isOfflineError(snap.error!)
                    ? 'Hors ligne — référentiels non mis en cache. Synchronisez en ligne.'
                    : 'Erreur : ${snap.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final data = snap.data!;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Référentiels', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Lecture mobile. La mise à jour des gouvernorats et zones se fait sur le web.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Villes / imadas'),
              trailing: Text('${data.villes.length}'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Modèles de conservateur'),
              trailing: Text('${data.modeles.length}'),
            ),
            const Divider(),
            Text('Modèles', style: Theme.of(context).textTheme.titleMedium),
            for (final m in data.modeles.take(40))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  [
                    m['marque'],
                    m['modele'],
                  ].where((v) => v != null && '$v'.trim().isNotEmpty).join(' '),
                ),
                subtitle: Text(
                  m['volume_min_litres'] != null &&
                          m['volume_max_litres'] != null &&
                          m['volume_min_litres'] != m['volume_max_litres']
                      ? '${m['volume_min_litres']}–${m['volume_max_litres']} L'
                      : (m['volume_litres'] != null
                          ? '${m['volume_litres']} L'
                          : ''),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _RefsData {
  _RefsData({required this.villes, required this.modeles});
  final List<Map<String, dynamic>> villes;
  final List<Map<String, dynamic>> modeles;
}
