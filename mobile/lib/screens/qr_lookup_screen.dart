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

String _cameraErrorMessage(MobileScannerException error) {
  switch (error.errorCode) {
    case MobileScannerErrorCode.permissionDenied:
      return 'Accès caméra refusé. Autorisez la caméra dans les réglages '
          'de l’appareil, ou saisissez le n° de série ci-dessous.';
    case MobileScannerErrorCode.unsupported:
      return 'Aucune caméra utilisable sur cet appareil. '
          'Saisissez le n° de série ou collez le lien QR.';
    case MobileScannerErrorCode.controllerAlreadyInitialized:
    case MobileScannerErrorCode.controllerDisposed:
    case MobileScannerErrorCode.controllerUninitialized:
    case MobileScannerErrorCode.genericError:
      final detail = error.errorDetails?.message?.trim();
      if (detail != null && detail.isNotEmpty) {
        return 'Caméra indisponible ($detail). Utilisez la saisie manuelle.';
      }
      return 'Caméra indisponible. Utilisez la saisie manuelle ci-dessous.';
  }
}

/// Scan QR frigo (caméra) ou saisie manuelle du n° de série / payload.
class QrLookupScreen extends StatefulWidget {
  const QrLookupScreen({
    super.key,
    required this.store,
    this.api,
    this.sync,
    this.user,
    this.embedded = false,
  });

  final LocalStore store;
  final ApiClient? api;
  final SyncEngine? sync;
  final SessionUser? user;
  /// true = page dans le shell (pas de second AppBar).
  final bool embedded;

  @override
  State<QrLookupScreen> createState() => _QrLookupScreenState();
}

class _QrLookupScreenState extends State<QrLookupScreen>
    with WidgetsBindingObserver {
  final _manual = TextEditingController();
  MobileScannerController? _scanner;
  Map<String, dynamic>? _found;
  String? _pdvLabel;
  String? _modeleLabel;
  String? _error;
  String? _cameraError;
  String? _lastCode;
  bool _useCamera = !kIsWeb;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_useCamera) _ensureScanner();
  }

  void _ensureScanner() {
    _scanner ??= MobileScannerController(
      detectionSpeed: DetectionSpeed.normal,
      facing: CameraFacing.back,
      autoStart: true,
    );
  }

  Future<void> _disposeScanner() async {
    final c = _scanner;
    _scanner = null;
    if (c != null) {
      try {
        await c.dispose();
      } catch (_) {
        /* déjà disposé */
      }
    }
  }

  Future<void> _setUseCamera(bool value) async {
    if (value == _useCamera) return;
    if (!value) {
      await _disposeScanner();
      if (!mounted) return;
      setState(() {
        _useCamera = false;
        _cameraError = null;
      });
      return;
    }
    _ensureScanner();
    if (!mounted) return;
    setState(() {
      _useCamera = true;
      _cameraError = null;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _scanner;
    if (!_useCamera || c == null || kIsWeb) return;
    switch (state) {
      case AppLifecycleState.resumed:
        if (!c.value.isRunning) {
          c.start().catchError((_) {});
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        if (c.value.isRunning) {
          c.stop().catchError((_) {});
        }
    }
  }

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

  void _onCameraError(MobileScannerException error) {
    final msg = _cameraErrorMessage(error);
    if (!mounted) return;
    // Permission / pas de caméra → bascule auto sur saisie manuelle.
    if (error.errorCode == MobileScannerErrorCode.permissionDenied ||
        error.errorCode == MobileScannerErrorCode.unsupported) {
      _disposeScanner().then((_) {
        if (!mounted) return;
        setState(() {
          _useCamera = false;
          _cameraError = msg;
        });
      });
      return;
    }
    setState(() => _cameraError = msg);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _manual.dispose();
    final c = _scanner;
    _scanner = null;
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canOpen = widget.api != null &&
        widget.sync != null &&
        widget.user != null &&
        _found != null;
    final scanner = _scanner;
    final toggleCamera = !kIsWeb
        ? IconButton(
            tooltip: _useCamera ? 'Saisie manuelle' : 'Caméra',
            onPressed: () => _setUseCamera(!_useCamera),
            icon: Icon(_useCamera ? Icons.keyboard : Icons.qr_code_scanner),
          )
        : null;
    final body = Column(
        children: [
          if (widget.embedded) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Scan QR conservateur',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (toggleCamera != null) toggleCamera,
                ],
              ),
            ),
          ],
          if (_useCamera && !kIsWeb && scanner != null)
            SizedBox(
              height: 280,
              child: MobileScanner(
                controller: scanner,
                errorBuilder: (context, error, child) {
                  // Déférer pour éviter setState pendant le build.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _onCameraError(error);
                  });
                  return ColoredBox(
                    color: Colors.black,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline,
                                color: Colors.white, size: 36),
                            const SizedBox(height: 12),
                            Text(
                              _cameraErrorMessage(error),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white),
                            ),
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed: () => _setUseCamera(false),
                              child: const Text('Saisie manuelle'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
                onDetect: (capture) {
                  final raw = capture.barcodes.firstOrNull?.rawValue;
                  if (raw != null && raw.isNotEmpty) {
                    _resolve(raw);
                  }
                },
              ),
            ),
          if (_cameraError != null && !_useCamera)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(_cameraError!),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: () => _setUseCamera(true),
                            child: const Text('Réessayer caméra'),
                          ),
                          TextButton(
                            onPressed: () =>
                                setState(() => _cameraError = null),
                            child: const Text('OK'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          // Saisie toujours disponible (sous la caméra ou seule).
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
                      helperText:
                          'Ex. test, GLACETRACK:FRIGO:test ou https://…/q/frigo/test',
                    ),
                    onSubmitted: _resolve,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _busy ? null : () => _resolve(_manual.text.trim()),
                  child: const Text('Chercher'),
                ),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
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
    );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan QR conservateur'),
        actions: [if (toggleCamera != null) toggleCamera],
      ),
      body: body,
    );
  }
}
