import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../api/client.dart';
import '../carte/carte_points.dart';
import '../carte/osrm.dart';
import '../db/local_store.dart';
import '../net/offline.dart';
import '../widgets/appeler.dart';
import '../widgets/pdv_pin.dart';

/// Carte du parc. Même source que le web : `GET /api/carte/points-vente`.
class CarteScreen extends StatefulWidget {
  const CarteScreen({
    super.key,
    required this.api,
    required this.store,
    this.versId,
  });

  final ApiClient api;
  final LocalStore store;
  final String? versId;

  @override
  State<CarteScreen> createState() => _CarteScreenState();
}

class _CarteScreenState extends State<CarteScreen> {
  final _map = MapController();
  final _search = TextEditingController();
  List<Map<String, dynamic>> _points = [];
  CarteFiltres _filtres = const CarteFiltres();
  bool _loading = true;
  String? _error;
  List<LatLng> _route = [];
  LatLng? _me;
  String? _routeInfo;
  String? _routeError;
  bool _routeBusy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _visibles => filtrerPoints(_points, _filtres);

  Map<String, dynamic> _fromApi(Map<String, dynamic> p) {
    final frigos = carteFrigos(p['refrigerateurs']);
    return {
      'id': p['point_vente_id']?.toString() ?? '',
      'code': p['code']?.toString() ?? '',
      'nom': p['nom']?.toString() ?? '',
      'adresse': p['adresse']?.toString() ?? '',
      'type': p['type_point_vente']?.toString() ?? 'AUTRE',
      'zone_id': p['zone_id']?.toString() ?? '',
      'zone_nom': p['zone_nom']?.toString() ?? '',
      'ville_id': p['ville_id']?.toString() ?? '',
      'ville_nom': p['ville_nom']?.toString() ?? '',
      'revendeur_gros_id': p['revendeur_gros_id']?.toString() ?? '',
      'revendeur_gros_nom': p['revendeur_gros_nom']?.toString() ?? '',
      'revendeur_detaille_nom': p['revendeur_detaille_nom']?.toString() ?? '',
      'telephone': p['telephone']?.toString() ?? '',
      'responsable': p['responsable']?.toString() ?? '',
      'lat': (p['lat'] as num).toDouble(),
      'lon': (p['lon'] as num).toDouble(),
      'frigos': frigos,
      'nb_panne': (p['nb_panne'] as num?)?.toInt() ?? 0,
      'nb_maint': (p['nb_maintenance'] as num?)?.toInt() ?? 0,
      'nb_ok': (p['nb_fonctionnel'] as num?)?.toInt() ?? 0,
    };
  }

  void _fit(List<LatLng> coords) {
    if (coords.isEmpty) return;
    try {
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: coords,
          padding: const EdgeInsets.all(48),
          maxZoom: 13,
        ),
      );
    } catch (_) {}
  }

  Future<void> _itineraire(Map<String, dynamic> p) async {
    setState(() {
      _routeBusy = true;
      _routeError = null;
      _routeInfo = null;
    });
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        throw Exception('Localisation désactivée sur l\'appareil');
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        throw Exception('Autorisez la localisation pour calculer l\'itinéraire');
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      final dest = LatLng(p['lat'] as double, p['lon'] as double);
      if (!mounted) return;
      setState(() => _me = LatLng(pos.latitude, pos.longitude));
      final route = await fetchDrivingRoute(
        fromLon: pos.longitude,
        fromLat: pos.latitude,
        toLon: dest.longitude,
        toLat: dest.latitude,
      );
      if (!mounted) return;
      setState(() {
        _route = route.points;
        final acc = pos.accuracy.isFinite ? ' (±${pos.accuracy.round()} m)' : '';
        _routeInfo =
            'Ma position$acc → ${p['nom']} · ${formatDistance(route.distanceM)} · ${formatDuration(route.durationS)}';
      });
      _fit([...route.points, _me!]);
    } catch (e) {
      if (!mounted) return;
      final here = _me;
      setState(() {
        _routeError = here == null
            ? '$e'.replaceFirst('Exception: ', '')
            : messageItineraire(e, here.latitude, here.longitude);
      });
    } finally {
      if (mounted) setState(() => _routeBusy = false);
    }
  }

  void _clearRoute() {
    setState(() {
      _route = [];
      _me = null;
      _routeInfo = null;
      _routeError = null;
    });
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
      rows = await widget.store.listCartePoints();
      if (rows.isEmpty) {
        error = isOfflineError(e)
            ? 'Hors ligne — aucun point local. Synchronisez une fois en ligne.'
            : '$e';
      }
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
      final cible = widget.versId;
      if (cible != null) {
        final match = rows.where((p) => p['id'] == cible);
        if (match.isNotEmpty) {
          _itineraire(match.first);
          return;
        }
      }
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
    final frigos = (p['frigos'] as List).whereType<Map>().map(carteFrigo).toList();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        var busy = false;
        return StatefulBuilder(
          builder: (context, setSheet) {
            final okL = litresParEtats(frigos, const ['FONCTIONNEL']);
            final maintL = litresParEtats(frigos, const ['EN_MAINTENANCE']);
            final panneL = litresParEtats(frigos, const ['EN_PANNE', 'HORS_SERVICE']);
            final meta = [
              if ((p['ville_nom'] as String?)?.isNotEmpty == true) p['ville_nom'],
              if ((p['zone_nom'] as String?)?.isNotEmpty == true) p['zone_nom'],
            ].join(' · ');
            return SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                shrinkWrap: true,
                children: [
                  Text(p['code'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(p['nom'] as String? ?? '', style: Theme.of(context).textTheme.titleLarge),
                  Text(
                    pdvTypeSpec(p['type'] as String?).label,
                    style: TextStyle(
                      color: pdvTypeSpec(p['type'] as String?).color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (meta.isNotEmpty) Text(meta),
                  if ((p['revendeur_gros_nom'] as String?)?.isNotEmpty == true)
                    Text(p['revendeur_gros_nom'] as String),
                  if ((p['adresse'] as String).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(p['adresse'] as String),
                    ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _volumeTile('${p['nb_ok']}', 'Fonctionnel', okL, const Color(0xFF067647)),
                      const SizedBox(width: 8),
                      _volumeTile('${p['nb_maint']}', 'Maintenance', maintL, const Color(0xFFB54708)),
                      const SizedBox(width: 8),
                      _volumeTile('${p['nb_panne']}', 'Panne', panneL, const Color(0xFFB42318)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('Conservateurs (${frigos.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (frigos.isEmpty)
                    const Text('Aucun conservateur affecté.')
                  else
                    for (final f in frigos)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.kitchen_outlined, color: etatColor(f['etat'] as String?)),
                        title: Text(f['numero_serie'] as String? ?? ''),
                        subtitle: Text(
                          [
                            [f['marque'], f['modele']].where((s) => s != null && '$s'.isNotEmpty).join(' '),
                            if ((f['volume_litres'] as int? ?? 0) > 0) '${f['volume_litres']} L',
                          ].where((s) => s.isNotEmpty).join(' · '),
                        ),
                        trailing: Text(
                          etatLabel(f['etat'] as String?),
                          style: TextStyle(
                            color: etatColor(f['etat'] as String?),
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: busy
                        ? null
                        : () async {
                            setSheet(() => busy = true);
                            await _itineraire(p);
                            if (sheetContext.mounted) setSheet(() => busy = false);
                          },
                    icon: busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.near_me_outlined),
                    label: Text(
                      busy ? 'Localisation / calcul…' : 'Itinéraire depuis ma position',
                    ),
                  ),
                  if (telephoneUtile(p['telephone'] as String?) != null) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => appeler(context, p['telephone'] as String?),
                      icon: const Icon(Icons.phone_outlined),
                      label: Text(
                        (p['responsable'] as String?)?.trim().isNotEmpty == true
                            ? 'Appeler ${p['responsable']}'
                            : 'Appeler le responsable',
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  const Text(
                    'Départ = GPS de cet appareil · Arrivée = ce point de vente (OSRM).',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  if (_routeError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_routeError!, style: const TextStyle(color: Color(0xFFB42318))),
                    ),
                  if (_routeInfo != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_routeInfo!, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openFiltres() async {
    _search.text = _filtres.q;
    var draft = _filtres;
    final zones = optionsUniques(_points, 'zone_id', 'zone_nom');
    final revendeurs = optionsUniques(_points, 'revendeur_gros_id', 'revendeur_gros_nom');
    final chosen = await showModalBottomSheet<CarteFiltres>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheet) {
            final base = draft.zoneId.isEmpty
                ? _points
                : _points.where((p) => p['zone_id'] == draft.zoneId).toList();
            final villes = optionsUniques(base, 'ville_id', 'ville_nom');
            return Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Filtres', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _search,
                    decoration: const InputDecoration(
                      labelText: 'Recherche',
                      hintText: 'PdV, conservateur, ville…',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                    onChanged: (v) => setSheet(() => draft = draft.copyWith(q: v)),
                  ),
                  const SizedBox(height: 8),
                  _menu(
                    'Zone',
                    draft.zoneId,
                    zones,
                    (v) => setSheet(() => draft = draft.copyWith(zoneId: v, villeId: '')),
                  ),
                  _menu(
                    'Ville',
                    draft.villeId,
                    villes,
                    (v) => setSheet(() => draft = draft.copyWith(villeId: v)),
                  ),
                  _menu(
                    'Revendeur gros',
                    draft.revendeurId,
                    revendeurs,
                    (v) => setSheet(() => draft = draft.copyWith(revendeurId: v)),
                  ),
                  _menu(
                    'État des conservateurs',
                    draft.etat,
                    const [
                      (id: 'FONCTIONNEL', label: 'Avec conservateur fonctionnel'),
                      (id: 'EN_MAINTENANCE', label: 'Avec conservateur en maintenance'),
                      (id: 'EN_PANNE', label: 'Avec conservateur en panne'),
                    ],
                    (v) => setSheet(() => draft = draft.copyWith(etat: v)),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () {
                          _search.clear();
                          Navigator.pop(context, const CarteFiltres());
                        },
                        child: const Text('Effacer'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, draft.copyWith(q: _search.text)),
                        child: const Text('Appliquer'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    if (!mounted || chosen == null) return;
    setState(() => _filtres = chosen);
    final visibles = filtrerPoints(_points, chosen);
    _fit([
      for (final p in visibles) LatLng(p['lat'] as double, p['lon'] as double),
    ]);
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

    final visibles = _visibles;
    final frigos = visibles.fold<int>(0, (n, p) {
      final list = p['frigos'];
      return n + (list is List ? list.length : 0);
    });
    final centre = visibles.isNotEmpty ? visibles.first : _points.first;
    final center = LatLng(centre['lat'] as double, centre['lon'] as double);
    return Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${visibles.length} PdV · $frigos conservateurs · ${litresTotal(visibles)} L',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Filtres',
                      onPressed: _openFiltres,
                      icon: Badge(
                        isLabelVisible: _filtres.actif,
                        child: const Icon(Icons.tune),
                      ),
                    ),
                  ],
                ),
                SingleChildScrollView(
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
                if (_routeBusy)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: 4),
                      child: Text('Localisation / calcul de l\'itinéraire…', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                if (_routeInfo != null || _routeError != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _routeInfo ?? _routeError!,
                          style: TextStyle(
                            fontSize: 12,
                            color: _routeError != null ? const Color(0xFFB42318) : null,
                          ),
                        ),
                      ),
                      TextButton(onPressed: _clearRoute, child: const Text('Effacer')),
                    ],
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
              if (_route.isNotEmpty)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: _route,
                      color: const Color(0xFF0F6E7C),
                      strokeWidth: 5,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (_me != null)
                    Marker(
                      point: _me!,
                      width: 18,
                      height: 18,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xFF1D6FE8),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                      ),
                    ),
                  for (final p in visibles)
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

Widget _volumeTile(String count, String label, int litres, Color color) {
  return Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(
            count,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color),
          ),
          Text(label, style: const TextStyle(fontSize: 11)),
          Text(
            '$litres L',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    ),
  );
}

Widget _menu(
  String label,
  String value,
  List<({String id, String label})> options,
  ValueChanged<String> onChanged,
) {
  return Padding(
    padding: const EdgeInsets.only(top: 8),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final current = value;
        return DropdownMenu<String>(
          key: ValueKey('$label-$current-${options.length}'),
          initialSelection: current,
          label: Text(label),
          expandedInsets: EdgeInsets.zero,
          width: constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width - 32,
          enableFilter: true,
          enableSearch: true,
          requestFocusOnTap: true,
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
            isDense: true,
          ),
          dropdownMenuEntries: [
            const DropdownMenuEntry(value: '', label: 'Tous'),
            for (final o in options)
              DropdownMenuEntry(value: o.id, label: o.label),
          ],
          onSelected: (v) => onChanged(v ?? ''),
        );
      },
    ),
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
