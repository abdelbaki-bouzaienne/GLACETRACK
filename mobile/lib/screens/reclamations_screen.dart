import 'package:flutter/material.dart';

import '../api/client.dart';
import '../gestion/fields.dart';
import '../models/session_user.dart';
import '../net/form_errors.dart';
import '../net/offline.dart';
import '../sync/sync_engine.dart';
import '../widgets/existing_photos.dart';
import 'reclamation_form_screen.dart';

class ReclamationsScreen extends StatefulWidget {
  const ReclamationsScreen({
    super.key,
    required this.api,
    required this.sync,
    required this.user,
  });

  final ApiClient api;
  final SyncEngine sync;
  final SessionUser user;

  @override
  State<ReclamationsScreen> createState() => _ReclamationsScreenState();
}

class _ReclamationsScreenState extends State<ReclamationsScreen> {
  late Future<List<Map<String, dynamic>>> _future;

  Future<List<Map<String, dynamic>>> _load() => remoteOrLocal(
        remote: widget.api.listReclamations,
        local: widget.sync.store.listReclamations,
        persist: widget.sync.store.cacheReclamations,
      );

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  void _reload() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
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
              child: Text(
                isOfflineError(snap.error!)
                    ? 'Hors ligne — aucune réclamation locale. Synchronisez d’abord.'
                    : '${snap.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final rows = snap.data ?? [];
        return Stack(
          children: [
            RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(0, 8, 0, 88),
                itemCount: rows.isEmpty ? 1 : rows.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  if (rows.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Aucune réclamation.'),
                    );
                  }
                  final r = rows[i];
                  final statut = r['statut']?.toString() ?? '';
                  return ListTile(
                    title: Text(r['reference']?.toString() ?? ''),
                    subtitle: Text.rich(TextSpan(children: [
                      TextSpan(
                        text: _statutLabel(statut),
                        style: TextStyle(color: _statutColor(statut), fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: ' · ${_prioriteLabel(r['priorite']?.toString() ?? '')}'),
                    ])),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ReclamationDetailScreen(
                            api: widget.api,
                            sync: widget.sync,
                            user: user,
                            row: r,
                          ),
                        ),
                      );
                      _reload();
                    },
                  );
                },
              ),
            ),
            if (user.canCreateReclamation)
              Positioned(
                right: 16,
                bottom: 16,
                child: FloatingActionButton.extended(
                  onPressed: () async {
                    final ok = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => ReclamationFormScreen(
                          store: widget.sync.store,
                          sync: widget.sync,
                          api: widget.api,
                        ),
                      ),
                    );
                    if (ok == true) _reload();
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Panne'),
                ),
              ),
          ],
        );
      },
    );
  }
}

class ReclamationDetailScreen extends StatelessWidget {
  const ReclamationDetailScreen({
    super.key,
    required this.api,
    required this.sync,
    required this.user,
    required this.row,
  });

  final ApiClient api;
  final SyncEngine sync;
  final SessionUser user;
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final id = row['id'].toString();
    final statut = row['statut']?.toString() ?? '';
    return Scaffold(
      appBar:
          AppBar(title: Text(row['reference']?.toString() ?? 'Réclamation')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('${row['statut']} · ${row['priorite']}'),
          const SizedBox(height: 8),
          Text(row['description']?.toString() ?? ''),
          const SizedBox(height: 16),
          Text('Photos', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PhotoSlot(
                sync: sync,
                categorie: 'REPARATION',
                linkField: 'reclamation_id',
                linkId: id,
                label: 'Photo panne',
              ),
              PhotoSlot(
                sync: sync,
                categorie: 'REFRIGERATEUR',
                linkField: 'reclamation_id',
                linkId: id,
                label: 'Vue conservateur',
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (user.canValiderReclamation && statut == 'OUVERTE')
            FilledButton(
              onPressed: () async {
                try {
                  await api.validerReclamation(id);
                  if (context.mounted) Navigator.pop(context);
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(formErrorMessage(e))));
                  }
                }
              },
              child: const Text('Valider la panne'),
            ),
          if (user.canValiderReclamation &&
              statut != 'CLOTUREE' &&
              row['peut_cloturer'] != false) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () async {
                final ok = await confirmAction(
                    context, 'Clôturer cette réclamation ?');
                if (!ok) return;
                try {
                  await api.cloturerReclamation(id);
                  if (context.mounted) Navigator.pop(context);
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(formErrorMessage(e))));
                  }
                }
              },
              child: const Text('Clôturer'),
            ),
          ],
          if ((user.estDetaille || user.canValiderReclamation) &&
              row['confirmation_ok'] != true &&
              statut != 'OUVERTE') ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () async {
                try {
                  await api.confirmerReparation(id);
                  if (context.mounted) Navigator.pop(context);
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(formErrorMessage(e))));
                  }
                }
              },
              child: const Text('Confirmer la réparation'),
            ),
          ],
        ],
      ),
    );
  }
}

String _statutLabel(String statut) {
  switch (statut) {
    case 'OUVERTE':
      return 'Ouverte';
    case 'EN_COURS':
      return 'En cours';
    case 'RESOLUE':
      return 'Résolue';
    case 'CLOTUREE':
      return 'Clôturée';
    default:
      return statut;
  }
}

String _prioriteLabel(String priorite) {
  switch (priorite) {
    case 'BASSE':
      return 'Basse';
    case 'NORMALE':
      return 'Normale';
    case 'HAUTE':
      return 'Haute';
    case 'URGENTE':
      return 'Urgente';
    default:
      return priorite;
  }
}

Color _statutColor(String statut) {
  switch (statut) {
    case 'OUVERTE':
      return const Color(0xFFD12323);
    case 'EN_COURS':
      return const Color(0xFFD97808);
    case 'RESOLUE':
      return const Color(0xFF1F8A3B);
    default:
      return const Color(0xFF5C6770);
  }
}
