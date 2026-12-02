import 'package:flutter/material.dart';

import '../api/client.dart';
import '../gestion/fields.dart';
import '../models/session_user.dart';
import '../net/form_errors.dart';
import '../net/offline.dart';
import '../sync/sync_engine.dart';
import '../widgets/existing_photos.dart';
import 'api_list_screen.dart';

class ContratsScreen extends StatefulWidget {
  const ContratsScreen({
    super.key,
    required this.api,
    required this.sync,
    required this.user,
  });

  final ApiClient api;
  final SyncEngine sync;
  final SessionUser user;

  @override
  State<ContratsScreen> createState() => _ContratsScreenState();
}

class _ContratsScreenState extends State<ContratsScreen> {
  late Future<List<Map<String, dynamic>>> _future;

  Future<List<Map<String, dynamic>>> _load() => remoteOrLocal(
        remote: widget.api.listContrats,
        local: widget.sync.store.listContrats,
      );

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _open([Map<String, dynamic>? existing]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ContratFormScreen(
          api: widget.api,
          sync: widget.sync,
          user: widget.user,
          existing: existing,
        ),
      ),
    );
    if (saved == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final write = widget.user.canWriteContrat;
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
                    ? 'Hors ligne — aucun contrat local. Synchronisez d’abord.'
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
                      child: Text('Aucun contrat pour ce compte.'),
                    );
                  }
                  final r = rows[i];
                  return ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: Text(r['reference']?.toString() ?? ''),
                    subtitle: Text(
                      '${typeContratLabel(r['type_contrat']?.toString())} · ${r['statut'] ?? ''}',
                    ),
                    onTap: () => _open(r),
                  );
                },
              ),
            ),
            if (write)
              Positioned(
                right: 16,
                bottom: 16,
                child: FloatingActionButton.extended(
                  onPressed: () => _open(),
                  icon: const Icon(Icons.add),
                  label: const Text('Contrat'),
                ),
              ),
          ],
        );
      },
    );
  }
}

class ContratFormScreen extends StatefulWidget {
  const ContratFormScreen({
    super.key,
    required this.api,
    required this.sync,
    required this.user,
    this.existing,
  });

  final ApiClient api;
  final SyncEngine sync;
  final SessionUser user;
  final Map<String, dynamic>? existing;

  @override
  State<ContratFormScreen> createState() => _ContratFormScreenState();
}

class _ContratFormScreenState extends State<ContratFormScreen> {
  late final TextEditingController _ref;
  late final TextEditingController _debut;
  late final TextEditingController _fin;
  late final TextEditingController _signataire;
  String _type = 'EQUIPEMENT';
  String _statut = 'BROUILLON';
  String _cible = 'detaille';
  String? _clientId;
  String? _clientLabel;
  String? _grosId;
  String? _grosLabel;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _clients = [];
  List<Map<String, dynamic>> _gros = [];

  bool get _editing => widget.existing != null;
  bool get _write => widget.user.canWriteContrat;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _ref = TextEditingController(
      text: e?['reference']?.toString() ??
          'ENG-${todayIso().replaceAll('-', '')}-001',
    );
    _debut = TextEditingController(text: _date(e?['date_signature']));
    _fin = TextEditingController(text: _date(e?['date_fin']));
    _signataire = TextEditingController(text: widget.user.displayName);
    _type = e?['type_contrat']?.toString() ?? 'EQUIPEMENT';
    _statut = e?['statut']?.toString() ?? 'BROUILLON';
    _clientId = e?['revendeur_detaille_id']?.toString();
    _grosId =
        e?['revendeur_gros_id']?.toString() ?? widget.user.revendeurGrosId;
    _cible =
        e?['revendeur_gros_id'] != null && e?['revendeur_detaille_id'] == null
            ? 'gros'
            : 'detaille';
    if (_write) _load();
  }

  String _date(Object? raw) {
    final s = raw?.toString() ?? '';
    return s.length >= 10 ? s.substring(0, 10) : '';
  }

  Future<void> _load() async {
    try {
      final clients = await remoteOrLocal(
        remote: widget.api.listClients,
        local: widget.sync.store.listClientsLocal,
      );
      final gros = widget.user.canWriteSociete
          ? await remoteOrLocal(
              remote: widget.api.listRevendeursGros,
              local: widget.sync.store.listRevendeursGrosLocal,
            )
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _clients = clients;
        _gros = gros;
      });
    } catch (e) {
      if (mounted) setState(() => _error = formErrorMessage(e));
    }
  }

  @override
  void dispose() {
    _ref.dispose();
    _debut.dispose();
    _fin.dispose();
    _signataire.dispose();
    super.dispose();
  }

  List<(String, String)> get _types => widget.user.canWriteSociete
      ? contratTypes
      : contratTypes.where((t) => t.$1 != 'REVENDEUR_GROS').toList();

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_editing) {
        await widget.api.patchContrat(widget.existing!['id'].toString(), {
          'type_contrat': _type,
          'date_signature': blankToNull(_debut.text),
          'date_fin': blankToNull(_fin.text),
          'statut': _statut,
          'version': versionOf(widget.existing!),
        });
      } else {
        final body = <String, dynamic>{
          'reference': _ref.text.trim(),
          'type_contrat': _type,
          'date_signature': blankToNull(_debut.text),
          'date_fin': blankToNull(_fin.text),
          'statut': _statut,
        };
        if (_cible == 'gros') {
          body['revendeur_gros_id'] = _grosId;
        } else {
          body['revendeur_detaille_id'] = _clientId;
        }
        await onlineOrQueue(
          online: () => widget.api.createContrat(body),
          queue: () async {
            await widget.sync.queueContratCreate(body);
            return {};
          },
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = formErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sign() async {
    if (_signataire.text.trim().isEmpty) {
      setState(() => _error = 'Nom du signataire obligatoire');
      return;
    }
    final partie = widget.user.estDetaille
        ? 'REVENDEUR'
        : widget.user.canWriteSociete
            ? 'SOCIETE'
            : 'REVENDEUR';
    setState(() => _busy = true);
    try {
      await widget.api.signerContrat(widget.existing!['id'].toString(), {
        'partie': partie,
        'signataire_nom': _signataire.text.trim(),
        'fonction': widget.user.roleLabel,
        'mode_signature': 'TABLETTE',
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Signature enregistrée')),
        );
      }
    } catch (e) {
      setState(() => _error = formErrorMessage(
            e,
            offlineHint:
                'Hors ligne — signature impossible. Reconnectez-vous puis réessayez.',
          ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await confirmAction(
        context, 'Résilier le contrat ${_ref.text.trim()} ?');
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await widget.api.deleteContrat(widget.existing!['id'].toString());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = formErrorMessage(
            e,
            offlineHint:
                'Hors ligne — résiliation impossible. Reconnectez-vous puis réessayez.',
          ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.existing?['id']?.toString();
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Contrat' : 'Nouveau contrat')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) ...[
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 12),
          ],
          if (!_write)
            Text('${_ref.text} · ${typeContratLabel(_type)} · $_statut'),
          if (_write && !_editing)
            TextField(
              controller: _ref,
              decoration: const InputDecoration(
                  labelText: 'Référence', border: OutlineInputBorder()),
            ),
          if (_write) ...[
            const SizedBox(height: 12),
            LabeledDropdown(
              label: 'Type',
              value: _type,
              items: _types,
              onChanged: (v) => setState(() => _type = v),
            ),
            const SizedBox(height: 12),
            if (!_editing)
              LabeledDropdown(
                label: 'Rattaché à',
                value: _cible,
                items: [
                  ('detaille', 'Client détaillant'),
                  if (widget.user.canWriteSociete ||
                      widget.user.revendeurGrosId != null)
                    ('gros', 'Revendeur gros'),
                ],
                onChanged: (v) => setState(() => _cible = v),
              ),
            if (!_editing && _cible == 'detaille')
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Client'),
                subtitle: Text(_clientLabel ?? 'Choisir…'),
                onTap: () async {
                  final row = await pickRow(
                    context,
                    title: 'Client',
                    rows: _clients,
                    label: (c) => '${c['code']} — ${c['raison_sociale']}',
                  );
                  if (row == null) return;
                  setState(() {
                    _clientId = row['id'].toString();
                    _clientLabel = row['raison_sociale']?.toString();
                  });
                },
              ),
            if (!_editing && _cible == 'gros' && widget.user.canWriteSociete)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Revendeur gros'),
                subtitle: Text(_grosLabel ?? 'Choisir…'),
                onTap: () async {
                  final row = await pickRow(
                    context,
                    title: 'Revendeur gros',
                    rows: _gros,
                    label: (g) => '${g['code']} — ${g['raison_sociale']}',
                  );
                  if (row == null) return;
                  setState(() {
                    _grosId = row['id'].toString();
                    _grosLabel = '${row['code']} — ${row['raison_sociale']}';
                  });
                },
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _debut,
              decoration: const InputDecoration(
                labelText: 'Date de signature',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _fin,
              decoration: const InputDecoration(
                labelText: 'Date de fin',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            LabeledDropdown(
              label: 'Statut',
              value: _statut,
              items: contratStatuts,
              onChanged: (v) => setState(() => _statut = v),
            ),
            const SizedBox(height: 16),
            SaveBar(
              busy: _busy,
              label: _editing ? 'Enregistrer' : 'Créer',
              onSave: _save,
              onDelete: _editing ? _delete : null,
            ),
          ],
          if (id != null && widget.user.canSignContrat) ...[
            const SizedBox(height: 24),
            Text('Signature', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              controller: _signataire,
              decoration: const InputDecoration(
                labelText: 'Signataire',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.tonal(
                onPressed: _busy ? null : _sign, child: const Text('Signer')),
            const SizedBox(height: 16),
            PhotoSlot(
              sync: widget.sync,
              categorie: 'CONTRAT',
              linkField: 'contrat_id',
              linkId: id,
              label: 'Photo du contrat',
            ),
          ],
        ],
      ),
    );
  }
}
