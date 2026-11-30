/// Normalise un frigo de `/api/carte/points-vente` (volume, marque, état).
Map<String, dynamic> carteFrigo(Map raw) {
  final vol = raw['volume_litres'];
  return {
    'numero_serie': raw['numero_serie']?.toString() ?? '',
    'etat': raw['etat']?.toString() ?? '',
    'marque': raw['marque']?.toString() ?? '',
    'modele': raw['modele']?.toString() ?? '',
    'volume_litres': vol is num ? vol.toInt() : int.tryParse('$vol') ?? 0,
  };
}

List<Map<String, dynamic>> carteFrigos(dynamic raw) {
  if (raw is! List) return [];
  return [
    for (final item in raw)
      if (item is Map) carteFrigo(item),
  ];
}

int litresParEtats(List<Map<String, dynamic>> frigos, List<String> etats) {
  var total = 0;
  for (final f in frigos) {
    if (etats.contains(f['etat'])) {
      total += (f['volume_litres'] as num?)?.toInt() ?? 0;
    }
  }
  return total;
}

int litresTotal(List<Map<String, dynamic>> points) {
  var total = 0;
  for (final p in points) {
    final frigos = p['frigos'];
    if (frigos is! List) continue;
    for (final f in frigos) {
      if (f is Map) total += (f['volume_litres'] as num?)?.toInt() ?? 0;
    }
  }
  return total;
}

class CarteFiltres {
  const CarteFiltres({
    this.q = '',
    this.zoneId = '',
    this.villeId = '',
    this.revendeurId = '',
    this.etat = '',
  });

  final String q;
  final String zoneId;
  final String villeId;
  final String revendeurId;
  final String etat;

  bool get actif =>
      q.trim().isNotEmpty ||
      zoneId.isNotEmpty ||
      villeId.isNotEmpty ||
      revendeurId.isNotEmpty ||
      etat.isNotEmpty;

  CarteFiltres copyWith({
    String? q,
    String? zoneId,
    String? villeId,
    String? revendeurId,
    String? etat,
  }) {
    return CarteFiltres(
      q: q ?? this.q,
      zoneId: zoneId ?? this.zoneId,
      villeId: villeId ?? this.villeId,
      revendeurId: revendeurId ?? this.revendeurId,
      etat: etat ?? this.etat,
    );
  }
}

List<Map<String, dynamic>> filtrerPoints(
  List<Map<String, dynamic>> points,
  CarteFiltres f,
) {
  final q = f.q.trim().toLowerCase();
  return [
    for (final p in points)
      if (_garde(p, f, q)) p,
  ];
}

bool _garde(Map<String, dynamic> p, CarteFiltres f, String q) {
  if (f.zoneId.isNotEmpty && p['zone_id'] != f.zoneId) return false;
  if (f.villeId.isNotEmpty && p['ville_id'] != f.villeId) return false;
  if (f.revendeurId.isNotEmpty && p['revendeur_gros_id'] != f.revendeurId) {
    return false;
  }
  if (f.etat == 'FONCTIONNEL' && ((p['nb_ok'] as num?)?.toInt() ?? 0) == 0) {
    return false;
  }
  if (f.etat == 'EN_MAINTENANCE' && ((p['nb_maint'] as num?)?.toInt() ?? 0) == 0) {
    return false;
  }
  if (f.etat == 'EN_PANNE' && ((p['nb_panne'] as num?)?.toInt() ?? 0) == 0) {
    return false;
  }
  if (q.isEmpty) return true;
  final frigos = p['frigos'];
  final series = frigos is List
      ? [
          for (final item in frigos)
            if (item is Map) item['numero_serie']?.toString() ?? '',
        ]
      : const <String>[];
  final hay = [
    p['code'],
    p['nom'],
    p['ville_nom'],
    p['zone_nom'],
    p['revendeur_gros_nom'],
    p['revendeur_detaille_nom'],
    ...series,
  ].whereType<String>().join(' ').toLowerCase();
  return hay.contains(q);
}

List<({String id, String label})> optionsUniques(
  List<Map<String, dynamic>> points,
  String idKey,
  String labelKey,
) {
  final map = <String, String>{};
  for (final p in points) {
    final id = p[idKey]?.toString() ?? '';
    final label = p[labelKey]?.toString() ?? '';
    if (id.isNotEmpty && label.isNotEmpty) map[id] = label;
  }
  final out = [
    for (final e in map.entries) (id: e.key, label: e.value),
  ]..sort((a, b) => a.label.compareTo(b.label));
  return out;
}
