import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/client.dart';
import '../sync/sync_engine.dart';
import 'photo_queue_button.dart';

/// Bouton de prise de vue et vignettes des photos déjà enregistrées.
class PhotoSlot extends StatefulWidget {
  const PhotoSlot({
    super.key,
    required this.sync,
    required this.categorie,
    required this.linkField,
    required this.linkId,
    this.label = 'Photo',
    this.icon = Icons.photo_camera_outlined,
  });

  final SyncEngine sync;
  final String categorie;
  final String linkField;
  final String linkId;
  final String label;
  final IconData icon;

  @override
  State<PhotoSlot> createState() => _PhotoSlotState();
}

class _PhotoSlotState extends State<PhotoSlot> {
  int _reload = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PhotoQueueButton(
          sync: widget.sync,
          categorie: widget.categorie,
          linkField: widget.linkField,
          linkId: widget.linkId,
          label: widget.label,
          icon: widget.icon,
          onChanged: () => setState(() => _reload++),
        ),
        ExistingPhotos(
          api: widget.sync.api,
          categorie: widget.categorie,
          linkField: widget.linkField,
          linkId: widget.linkId,
          reload: _reload,
        ),
      ],
    );
  }
}

class _Shot {
  _Shot(this.name, this.when, this.who, this.bytes);

  final String name;
  final String when;
  final String who;
  final Uint8List? bytes;
}

class ExistingPhotos extends StatefulWidget {
  const ExistingPhotos({
    super.key,
    required this.api,
    required this.categorie,
    required this.linkField,
    required this.linkId,
    this.reload = 0,
  });

  final ApiClient api;
  final String categorie;
  final String linkField;
  final String linkId;
  final int reload;

  @override
  State<ExistingPhotos> createState() => _ExistingPhotosState();
}

class _ExistingPhotosState extends State<ExistingPhotos> {
  List<_Shot> _shots = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ExistingPhotos oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reload != widget.reload ||
        oldWidget.linkId != widget.linkId ||
        oldWidget.categorie != widget.categorie) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await widget.api.listPiecesJointes(
        linkField: widget.linkField,
        linkId: widget.linkId,
      );
      final mine = rows.where((r) => r['categorie']?.toString() == widget.categorie);
      final shots = <_Shot>[];
      for (final row in mine) {
        final id = row['document_id']?.toString();
        Uint8List? bytes;
        if (id != null && id.isNotEmpty) {
          try {
            bytes = await widget.api.downloadDocument(id);
          } catch (_) {
            bytes = null;
          }
        }
        final when = row['prise_le']?.toString() ?? '';
        shots.add(_Shot(
          row['nom_fichier']?.toString() ?? 'Photo',
          when.length >= 19 ? when.substring(0, 19).replaceAll('T', ' ') : when,
          row['prise_par_nom']?.toString() ?? '',
          bytes,
        ));
      }
      if (!mounted) return;
      setState(() {
        _shots = shots;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _open(_Shot shot) {
    final bytes = shot.bytes;
    if (bytes == null) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InteractiveViewer(
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
              const SizedBox(height: 8),
              Text(shot.name, textAlign: TextAlign.center),
              if (shot.who.isNotEmpty || shot.when.isNotEmpty)
                Text(
                  [shot.who, shot.when].where((s) => s.isNotEmpty).join(' · '),
                  style: Theme.of(ctx).textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Fermer'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _shots.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 8),
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_shots.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final shot in _shots)
            InkWell(
              onTap: shot.bytes == null ? null : () => _open(shot),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: shot.bytes == null
                        ? Container(
                            width: 96,
                            height: 72,
                            alignment: Alignment.center,
                            color: Theme.of(context).colorScheme.surfaceContainerHighest,
                            child: const Icon(Icons.broken_image_outlined),
                          )
                        : Image.memory(
                            shot.bytes!,
                            width: 96,
                            height: 72,
                            fit: BoxFit.cover,
                          ),
                  ),
                  SizedBox(
                    width: 96,
                    child: Text(
                      shot.when.isEmpty ? shot.name : shot.when,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
