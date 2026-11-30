import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../db/local_store.dart';

/// Carte du parc (points de vente synchronisés, tuiles OpenStreetMap).
class CarteScreen extends StatefulWidget {
  const CarteScreen({super.key, required this.store, required this.onSync});

  final LocalStore store;
  final Future<void> Function() onSync;

  @override
  State<CarteScreen> createState() => _CarteScreenState();
}

class _CarteScreenState extends State<CarteScreen> {
  final _map = MapController();
  List<Map<String, dynamic>> _points = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await widget.store.listCartePoints();
    if (!mounted) return;
    setState(() {
      _points = rows;
      _loading = false;
    });
    if (rows.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || rows.isEmpty) return;
      final coords = [
        for (final p in rows) LatLng(p['lat'] as double, p['lon'] as double),
      ];
      try {
        _map.fitCamera(
          CameraFit.coordinates(
            coordinates: coords,
            padding: const EdgeInsets.all(48),
            maxZoom: 13,
          ),
        );
      } catch (_) {}
    });
  }

  Color _color(Map<String, dynamic> p) {
    if ((p['nb_panne'] as int) > 0) return const Color(0xFFB42318);
    if ((p['nb_maint'] as int) > 0) return const Color(0xFFB54708);
    return const Color(0xFF067647);
  }

  void _open(Map<String, dynamic> p) {
    final frigos = (p['frigos'] as List).cast<Map<String, String>>();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              Text(
                p['nom'] as String? ?? '',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(p['code'] as String? ?? ''),
              if ((p['adresse'] as String).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(p['adresse'] as String),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  _pill(context, '${p['nb_ok']} fonctionnel', const Color(0xFF067647)),
                  _pill(context, '${p['nb_maint']} maintenance', const Color(0xFFB54708)),
                  _pill(context, '${p['nb_panne']} panne', const Color(0xFFB42318)),
                ],
              ),
              const SizedBox(height: 8),
              if (frigos.isEmpty)
                const Text('Aucun frigo affecté localement.')
              else
                for (final f in frigos)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.kitchen_outlined, color: etatColor(f['etat'])),
                    title: Text(f['numero_serie'] ?? ''),
                    subtitle: Text(etatLabel(f['etat'])),
                  ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_points.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.map_outlined, size: 48, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 12),
              Text(
                'Aucun point géolocalisé',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              const Text(
                'Synchronisez pour charger les points de vente. '
                'La carte du revendeur gros utilise ces coordonnées.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () async {
                  await widget.onSync();
                  await _load();
                },
                icon: const Icon(Icons.cloud_sync),
                label: const Text('Synchroniser'),
              ),
            ],
          ),
        ),
      );
    }

    final center = LatLng(_points.first['lat'] as double, _points.first['lon'] as double);
    return Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Text(
                  '${_points.length} point${_points.length > 1 ? 's' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                _dot(const Color(0xFF067647), 'OK'),
                const SizedBox(width: 8),
                _dot(const Color(0xFFB54708), 'Maint.'),
                const SizedBox(width: 8),
                _dot(const Color(0xFFB42318), 'Panne'),
              ],
            ),
          ),
        ),
        Expanded(
          child: FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: center,
              initialZoom: 8,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'tn.glacetrack.glacetrack',
              ),
              MarkerLayer(
                markers: [
                  for (final p in _points)
                    Marker(
                      point: LatLng(p['lat'] as double, p['lon'] as double),
                      width: 44,
                      height: 44,
                      child: GestureDetector(
                        onTap: () => _open(p),
                        child: Icon(
                          Icons.location_on,
                          color: _color(p),
                          size: 40,
                          shadows: const [Shadow(blurRadius: 4, color: Colors.black26)],
                        ),
                      ),
                    ),
                ],
              ),
              const RichAttributionWidget(
                attributions: [
                  TextSourceAttribution('OpenStreetMap'),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Widget _dot(Color color, String label) {
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.circle, size: 10, color: color),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(fontSize: 12)),
    ],
  );
}

Widget _pill(BuildContext context, String label, Color color) {
  return Chip(
    label: Text(label),
    visualDensity: VisualDensity.compact,
    side: BorderSide(color: color.withValues(alpha: 0.4)),
    labelStyle: TextStyle(color: color, fontWeight: FontWeight.w600),
  );
}

Color etatColor(String? etat) {
  switch (etat) {
    case 'EN_PANNE':
      return const Color(0xFFB42318);
    case 'EN_MAINTENANCE':
      return const Color(0xFFB54708);
    case 'FONCTIONNEL':
      return const Color(0xFF067647);
    default:
      return const Color(0xFF475467);
  }
}

String etatLabel(String? etat) {
  switch (etat) {
    case 'EN_PANNE':
      return 'En panne';
    case 'EN_MAINTENANCE':
      return 'En maintenance';
    case 'FONCTIONNEL':
      return 'Fonctionnel';
    default:
      return etat ?? '—';
  }
}
