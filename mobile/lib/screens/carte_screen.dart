import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../api/client.dart';
import '../db/local_store.dart';
import '../widgets/pdv_pin.dart';

/// Carte du parc. Même source que le web : `GET /api/carte/points-vente`.
class CarteScreen extends StatefulWidget {
  const CarteScreen({super.key, required this.api, required this.store});

  final ApiClient api;
  final LocalStore store;

  @override
  State<CarteScreen> createState() => _CarteScreenState();
}

class _CarteScreenState extends State<CarteScreen> {
  final _map = MapController();
  List<Map<String, dynamic>> _points = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, dynamic> _fromApi(Map<String, dynamic> p) {
    final frigos = <Map<String, String>>[
      for (final raw in (p['refrigerateurs'] as List<dynamic>? ?? []))
        if (raw is Map)
          {
            'numero_serie': raw['numero_serie']?.toString() ?? '',
            'etat': raw['etat']?.toString() ?? '',
          },
    ];
    return {
      'id': p['point_vente_id'],
      'code': p['code']?.toString() ?? '',
      'nom': p['nom']?.toString() ?? '',
      'adresse': p['adresse']?.toString() ?? '',
      'type': p['type_point_vente']?.toString() ?? 'AUTRE',
      'lat': (p['lat'] as num).toDouble(),
      'lon': (p['lon'] as num).toDouble(),
      'frigos': frigos,
      'nb_panne': (p['nb_panne'] as num?)?.toInt() ?? 0,
      'nb_maint': (p['nb_maintenance'] as num?)?.toInt() ?? 0,
      'nb_ok': (p['nb_fonctionnel'] as num?)?.toInt() ?? 0,
    };
  }

  Future<void> _load() async {
    if (_loading == false && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    List<Map<String, dynamic>> rows = [];
    String? error;
    try {
      final remote = await widget.api.cartePointsVente();
      await widget.store.cacheCartePoints(remote);
      rows = [
        for (final p in remote)
          if (p['lat'] is num && p['lon'] is num) _fromApi(p),
      ];
    } catch (e) {
      error = '$e';
      rows = await widget.store.listCartePoints();
      if (rows.isNotEmpty) error = null;
    }
    if (!mounted) return;
    setState(() {
      _points = rows;
      _error = rows.isEmpty ? error : null;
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
              Text(
                pdvTypeSpec(p['type'] as String?).label,
                style: TextStyle(
                  color: pdvTypeSpec(p['type'] as String?).color,
                  fontWeight: FontWeight.w600,
                ),
              ),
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
              Text(
                _error ??
                    'Aucun point de vente géolocalisé pour ce compte.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: const Text('Recharger la carte'),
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
                  '${_points.length}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final spec in pdvTypes) ...[
                          _dot(spec.color, spec.label),
                          const SizedBox(width: 10),
                        ],
                      ],
                    ),
                  ),
                ),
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
                      width: 36,
                      height: 44,
                      alignment: Alignment.topCenter,
                      child: GestureDetector(
                        onTap: () => _open(p),
                        child: PdvPin(
                          type: p['type'] as String?,
                          panne: ((p['nb_panne'] as num?)?.toInt() ?? 0) > 0,
                          maintenance: ((p['nb_maint'] as num?)?.toInt() ?? 0) > 0,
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
