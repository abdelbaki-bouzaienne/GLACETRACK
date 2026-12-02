import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../api/client.dart';
import '../db/local_store.dart';
import '../models/session_user.dart';
import '../sync/sync_engine.dart';
import 'frigo_form_screen.dart';

/// Extrait le n° série d’un payload QR (URL deep-link, legacy ou brut).
String? parseFrigoQrPayload(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return null;

  final legacy = RegExp(r'^GLACETRACK:FRIGO:(.+)$', caseSensitive: false)
      .firstMatch(t);
  if (legacy != null) return legacy.group(1)!.trim();

  final pathOnly = RegExp(r'(?:^|/)q/frigo/([^/?#]+)', caseSensitive: false)
      .firstMatch(t);
  if (pathOnly != null) {
    return Uri.decodeComponent(pathOnly.group(1)!).trim();
  }

  return t;
}

/// Scan QR frigo (caméra) ou saisie manuelle du n° de série / payload.
class QrLookupScreen extends StatefulWidget {
  const QrLookupScreen({
    super.key,
    required this.store,
    this.api,
    this.sync,
    this.user,
  });

  final LocalStore store;
  final ApiClient? api;
  final SyncEngine? sync;
  final SessionUser? user;

  @override
  State<QrLookupScreen> createState() => _QrLookupScreenState();
}

class _QrLookupScreenState extends State<QrLookupScreen> {
  final _manual = TextEditingController();
  Map<String, dynamic>? _found;
  String? _pdvLabel;
  String? _modeleLabel;
  String? _error;
  String? _lastCode;
  bool _useCamera = !kIsWeb;
  bool _busy = false;

  Future<void> _resolve(String code) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty || trimmed == _lastCode) return;
    _lastCode = trimmed;
    setState(() {
      _busy = true;
      _error = null;
      _found = null;
      _pdvLabel = null;
      _modeleLabel = null;
    });
    try {
      final serie = parseFrigoQrPayload(trimmed) ?? trimmed;
      var frigo = await widget.store.findFrigoByQr(trimmed);
      frigo ??= await widget.store.findFrigoByQr(serie);
      if (frigo == null && widget.api != null) {
        try {
          final remote = await widget.api!.listRefrigerateurs();
          for (final r in remote) {
            final ns = r['numero_serie']?.toString() ?? '';
            final qp = r['qr_payload']?.toString() ?? '';
            if (ns.toLowerCase() == serie.toLowerCase() ||
                qp == trimmed ||
                parseFrigoQrPayload(qp) == serie) {
              frigo = r;
              break;
            }
          }
        } catch (_) {
          /* hors ligne */
        }
      }
      String? pdv;
      String? modele;
      if (frigo != null) {
        final mid = frigo['modele_id']?.toString();
        if (frigo['marque'] != null || frigo['modele'] != null) {
          modele =
              '${frigo['marque'] ?? ''} ${frigo['modele'] ?? ''}'.trim();
          final vol = frigo['volume_litres'];
          if (vol != null) modele = '$modele · $vol L';
        } else if (mid != null) {
          final modeles = await widget.store.listModelesLocal();
          for (final m in modeles) {
            if (m['id']?.toString() == mid) {
              modele =
                  '${m['marque']} ${m['modele']} · ${m['volume_litres']} L';
              break;
            }
          }
        }
        final pid = frigo['point_vente_id']?.toString();
        if (pid != null && pid.isNotEmpty) {
          final pdvs = await widget.store.listPointsVente();
          for (final p in pdvs) {
            if (p['id']?.toString() == pid) {
              pdv = '${p['nom']} — ${p['code']}';
              break;
            }
          }
          pdv ??= 'PdV $pid';
        } else {
          pdv = 'Non affecté';
        }
      }
      if (!mounted) return;
      setState(() {
        _found = frigo;
        _pdvLabel = pdv;
        _modeleLabel = modele;
        _error = frigo == null
            ? 'Aucun conservateur pour « $serie » — synchronisez ou vérifiez le périmètre.'
            : null;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openFiche() async {
    final f = _found;
    final u = widget.user;
    final api = widget.api;
    final sync = widget.sync;
    if (f == null || u == null || api == null || sync == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FrigoFormScreen(
          api: api,
          sync: sync,
          user: u,
          existing: f,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _manual.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canOpen = widget.api != null &&
        widget.sync != null &&
        widget.user != null &&
        _found != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan QR conservateur'),
        actions: [
          if (!kIsWeb)
            IconButton(
              tooltip: _useCamera ? 'Saisie manuelle' : 'Caméra',
              onPressed: () => setState(() => _useCamera = !_useCamera),
              icon: Icon(_useCamera ? Icons.keyboard : Icons.qr_code_scanner),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_useCamera && !kIsWeb)
            SizedBox(
              height: 280,
              child: MobileScanner(
                onDetect: (capture) {
                  final raw = capture.barcodes.firstOrNull?.rawValue;
                  if (raw != null && raw.isNotEmpty) {
                    _resolve(raw);
                  }
                },
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _manual,
                      decoration: const InputDecoration(
                        labelText: 'N° série / lien QR / payload',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: _resolve,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _resolve(_manual.text.trim()),
                    child: const Text('Chercher'),
                  ),
                ],
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (_found != null)
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    _found!['numero_serie'] as String? ?? '',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text('État : ${_found!['etat'] ?? '—'}'),
                  if (_modeleLabel != null && _modeleLabel!.isNotEmpty)
                    Text('Modèle : $_modeleLabel'),
                  if (_pdvLabel != null) Text('Point de vente : $_pdvLabel'),
                  const SizedBox(height: 16),
                  if (canOpen)
                    FilledButton.icon(
                      onPressed: _openFiche,
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Ouvrir la fiche'),
                    )
                  else
                    const Text(
                      'Synchronisez pour enrichir la fiche, ou ouvrez Conservateurs.',
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
