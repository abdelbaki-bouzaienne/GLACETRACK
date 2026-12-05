import 'package:flutter/material.dart';

import '../net/offline.dart';
import '../widgets/appeler.dart';

/// Liste branchée sur l'API, avec création et ouverture si le rôle peut écrire.
class ApiListScreen extends StatefulWidget {
  const ApiListScreen({
    super.key,
    required this.load,
    required this.titleOf,
    required this.subtitleOf,
    this.icon = Icons.list_alt,
    this.onOpen,
    this.onAdd,
    this.onDelete,
    this.onItineraire,
    this.phoneOf,
    this.addLabel = 'Ajouter',
  });

  final Future<List<Map<String, dynamic>>> Function() load;
  final String Function(Map<String, dynamic> row) titleOf;
  final String Function(Map<String, dynamic> row) subtitleOf;
  final IconData icon;
  final Future<void> Function(Map<String, dynamic> row)? onOpen;
  final Future<void> Function()? onAdd;
  /// Glisser pour supprimer (ex. doublons hors ligne).
  final Future<void> Function(Map<String, dynamic> row)? onDelete;
  final void Function(Map<String, dynamic> row)? onItineraire;
  /// Téléphone du contact. Un bouton Appeler s'affiche s'il y a un numéro.
  final String? Function(Map<String, dynamic> row)? phoneOf;
  final String addLabel;

  @override
  State<ApiListScreen> createState() => _ApiListScreenState();
}

class _ApiListScreenState extends State<ApiListScreen> {
  late Future<List<Map<String, dynamic>>> _future;
  final _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _future = widget.load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reload() => setState(() => _future = widget.load());

  void _resetSearch() {
    _search.clear();
    setState(() => _query = '');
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
          final offline = isOfflineError(snap.error!);
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(offline ? Icons.cloud_off : Icons.error_outline, size: 40),
                  const SizedBox(height: 12),
                  Text(
                    offline
                        ? 'Hors ligne — aucune donnée locale. Synchronisez une fois avec le réseau, puis réessayez.'
                        : '${snap.error}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                      onPressed: _reload, child: const Text('Réessayer')),
                ],
              ),
            ),
          );
        }
        final rows = snap.data ?? [];
        final q = _query.trim().toLowerCase();
        final shown = q.isEmpty
            ? rows
            : rows.where((r) {
                final text = '${widget.titleOf(r)} ${widget.subtitleOf(r)}'
                    .toLowerCase();
                return text.contains(q);
              }).toList();
        return Stack(
          children: [
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: TextField(
                    controller: _search,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Rechercher',
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: q.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Réinitialiser',
                              onPressed: _resetSearch,
                              icon: const Icon(Icons.clear),
                            ),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                if (widget.onDelete != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: Text(
                      'Glisser une ligne vers la gauche pour supprimer un doublon.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () async => _reload(),
                    child: shown.isEmpty
                        ? ListView(
                            children: const [
                              SizedBox(height: 48),
                              Center(
                                  child: Text('Aucun élément pour ce compte.')),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(0, 8, 0, 88),
                            itemCount: shown.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, i) {
                              final row = shown[i];
                              final tile = ListTile(
                                leading: Icon(widget.icon),
                                title: Text(widget.titleOf(row)),
                                subtitle: Text(widget.subtitleOf(row)),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (telephoneUtile(widget.phoneOf?.call(row)) !=
                                        null)
                                      TextButton(
                                        onPressed: () => appeler(
                                          context,
                                          widget.phoneOf!(row),
                                        ),
                                        child: const Text('Appeler'),
                                      ),
                                    if (widget.onItineraire != null)
                                      TextButton(
                                        onPressed: () => widget.onItineraire!(row),
                                        child: const Text('Itinéraire'),
                                      ),
                                    if (widget.onOpen != null)
                                      const Icon(Icons.chevron_right),
                                  ],
                                ),
                                onTap: widget.onOpen == null
                                    ? null
                                    : () async {
                                        await widget.onOpen!(row);
                                        if (mounted) _reload();
                                      },
                              );
                              if (widget.onDelete == null) return tile;
                              return Dismissible(
                                key: ValueKey(
                                  'row-${row['id'] ?? widget.titleOf(row)}-$i',
                                ),
                                direction: DismissDirection.endToStart,
                                background: Container(
                                  color: Theme.of(context).colorScheme.error,
                                  alignment: Alignment.centerRight,
                                  padding: const EdgeInsets.only(right: 20),
                                  child: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.white,
                                  ),
                                ),
                                confirmDismiss: (_) async {
                                  final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: const Text('Supprimer ?'),
                                      content: Text(
                                        'Supprimer « ${widget.titleOf(row)} » ?',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(ctx, false),
                                          child: const Text('Annuler'),
                                        ),
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.pop(ctx, true),
                                          child: const Text('Supprimer'),
                                        ),
                                      ],
                                    ),
                                  );
                                  return ok == true;
                                },
                                onDismissed: (_) async {
                                  try {
                                    await widget.onDelete!(row);
                                  } catch (e) {
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('$e')),
                                    );
                                  }
                                  if (mounted) _reload();
                                },
                                child: tile,
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
            if (widget.onAdd != null)
              Positioned(
                right: 16,
                bottom: 16,
                child: FloatingActionButton.extended(
                  onPressed: () async {
                    await widget.onAdd!();
                    if (mounted) _reload();
                  },
                  icon: const Icon(Icons.add),
                  label: Text(widget.addLabel),
                ),
              ),
          ],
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
