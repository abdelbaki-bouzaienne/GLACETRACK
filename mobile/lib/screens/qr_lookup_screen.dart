import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../db/local_store.dart';

/// Scan QR frigo (caméra) ou saisie manuelle du n° de série / payload.
class QrLookupScreen extends StatefulWidget {
  const QrLookupScreen({super.key, required this.store});

  final LocalStore store;

  @override
  State<QrLookupScreen> createState() => _QrLookupScreenState();
}

class _QrLookupScreenState extends State<QrLookupScreen> {
  final _manual = TextEditingController();
  Map<String, dynamic>? _found;
  String? _error;
  bool _useCamera = !kIsWeb;

  Future<void> _resolve(String code) async {
    final frigo = await widget.store.findFrigoByQr(code);
    setState(() {
      _found = frigo;
      _error = frigo == null ? 'Aucun conservateur local pour « $code » — sync d’abord' : null;
    });
  }

  @override
  Widget build(BuildContext context) {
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
                        labelText: 'N° série / QR payload',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: _resolve,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => _resolve(_manual.text.trim()),
                    child: const Text('Chercher'),
                  ),
                ],
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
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
                  Text('État : ${_found!['etat'] ?? '—'}'),
                  Text('ID : ${_found!['id']}'),
                  const SizedBox(height: 8),
                  Text(
                    _found!['payload_json'] as String? ?? '',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
