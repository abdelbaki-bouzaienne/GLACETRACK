import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../sync/sync_engine.dart';

/// Capture une photo (caméra ou galerie) et la met en file d'upload offline.
class PhotoQueueButton extends StatelessWidget {
  const PhotoQueueButton({
    super.key,
    required this.sync,
    required this.categorie,
    required this.linkField,
    required this.linkId,
    this.label = 'Photo',
    this.icon = Icons.photo_camera_outlined,
    this.onChanged,
  });

  final SyncEngine sync;
  final String categorie;
  final String linkField;
  final String linkId;
  final String label;
  final IconData icon;
  final VoidCallback? onChanged;

  Future<void> _pick(BuildContext context, ImageSource source) async {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1920,
    );
    if (file == null) return;
    var queued = false;
    try {
      await sync.api.uploadPhoto(
        file: File(file.path),
        categorie: categorie,
        linkField: linkField,
        linkId: linkId,
      );
    } catch (_) {
      queued = true;
      await sync.queuePhoto(
        localPath: file.path,
        categorie: categorie,
        linkField: linkField,
        linkId: linkId,
      );
    }
    onChanged?.call();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            queued
                ? '$label mise en file — elle partira à la synchronisation'
                : '$label envoyée',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () async {
        await showModalBottomSheet<void>(
          context: context,
          builder: (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.photo_camera),
                  title: const Text('Caméra'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pick(context, ImageSource.camera);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.photo_library),
                  title: const Text('Galerie'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pick(context, ImageSource.gallery);
                  },
                ),
              ],
            ),
          ),
        );
      },
      icon: Icon(icon),
      label: Text(label),
    );
  }
}
