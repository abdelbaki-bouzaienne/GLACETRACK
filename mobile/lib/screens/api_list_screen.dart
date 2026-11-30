import 'package:flutter/material.dart';

/// Liste simple branchée sur l'API (même données que les écrans web).
class ApiListScreen extends StatefulWidget {
  const ApiListScreen({
    super.key,
    required this.load,
    required this.titleOf,
    required this.subtitleOf,
    this.icon = Icons.list_alt,
  });

  final Future<List<Map<String, dynamic>>> Function() load;
  final String Function(Map<String, dynamic> row) titleOf;
  final String Function(Map<String, dynamic> row) subtitleOf;
  final IconData icon;

  @override
  State<ApiListScreen> createState() => _ApiListScreenState();
}

class _ApiListScreenState extends State<ApiListScreen> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off, size: 40),
                  const SizedBox(height: 12),
                  Text(
                    '${snap.error}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => setState(() => _future = widget.load()),
                    child: const Text('Réessayer'),
                  ),
                ],
              ),
            ),
          );
        }
        final rows = snap.data ?? [];
        if (rows.isEmpty) {
          return const Center(child: Text('Aucun élément pour ce compte.'));
        }
        return RefreshIndicator(
          onRefresh: () async {
            setState(() => _future = widget.load());
            await _future;
          },
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: rows.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final row = rows[i];
              return ListTile(
                leading: Icon(widget.icon),
                title: Text(widget.titleOf(row)),
                subtitle: Text(widget.subtitleOf(row)),
              );
            },
          ),
        );
      },
    );
  }
}

String typeContratLabel(String? type) {
  switch (type) {
    case 'REVENDEUR_GROS':
      return 'Contrat revendeur gros';
    case 'REVENDEUR_DETAILLE':
      return 'Contrat détaillant';
    case 'EQUIPEMENT':
      return 'Engagement équipements (PdV)';
    default:
      return type ?? '';
  }
}
