import 'indicateurs.dart';

Map<String, dynamic>? filterPdv(Map<String, dynamic> pdv, String needle) {
  bool hit(dynamic value) => '${value ?? ''}'.toLowerCase().contains(needle);
  if (hit(pdv['code']) || hit(pdv['nom']) || hit(pdv['adresse']) || hit(pdv['ville_nom'])) {
    return pdv;
  }
  final frigos = pdv['frigos'];
  if (frigos is! List) return null;
  final kept = <Map<String, dynamic>>[];
  for (final raw in frigos) {
    if (raw is Map && hit(raw['numero_serie'])) {
      kept.add(Map<String, dynamic>.from(raw));
    }
  }
  if (kept.isEmpty) return null;
  final litres = kept.fold<int>(0, (sum, f) => sum + asInt(f['volume_litres']));
  return {
    ...pdv,
    'frigos': kept,
    'nb_frigos': kept.length,
    'volume_total_litres': litres,
  };
}

Map<String, dynamic>? filterClient(Map<String, dynamic> client, String needle) {
  bool hit(dynamic value) => '${value ?? ''}'.toLowerCase().contains(needle);
  if (hit(client['code']) ||
      hit(client['raison_sociale']) ||
      hit(client['responsable']) ||
      hit(client['telephone'])) {
    return client;
  }
  final raw = client['points_vente'];
  if (raw is! List) return null;
  final points = <Map<String, dynamic>>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final pdv = filterPdv(Map<String, dynamic>.from(item), needle);
    if (pdv != null) points.add(pdv);
  }
  if (points.isEmpty) return null;
  final frigos = points.fold<int>(0, (sum, p) => sum + asInt(p['nb_frigos']));
  final litres = points.fold<int>(0, (sum, p) => sum + asInt(p['volume_total_litres']));
  return {
    ...client,
    'points_vente': points,
    'nb_pdv': points.length,
    'nb_frigos': frigos,
    'volume_total_litres': litres,
  };
}

List<Map<String, dynamic>> filterArbre(List<Map<String, dynamic>> clients, String rawQuery) {
  final needle = rawQuery.trim().toLowerCase();
  if (needle.isEmpty) return clients;
  final out = <Map<String, dynamic>>[];
  for (final client in clients) {
    final kept = filterClient(client, needle);
    if (kept != null) out.add(kept);
  }
  return out;
}

const etatOrdre = ['FONCTIONNEL', 'EN_PANNE', 'EN_MAINTENANCE', 'HORS_SERVICE'];

String etatLabel(String etat, int n) {
  switch (etat) {
    case 'FONCTIONNEL':
      return n > 1 ? 'fonctionnels' : 'fonctionnel';
    case 'EN_PANNE':
      return 'en panne';
    case 'EN_MAINTENANCE':
      return 'en maintenance';
    case 'HORS_SERVICE':
      return 'hors service';
  }
  return etat.toLowerCase().replaceAll('_', ' ');
}

class GroupeFrigos {
  GroupeFrigos(this.etat, this.items);
  final String etat;
  final List<Map<String, dynamic>> items;
  int get n => items.length;
  int get litres => items.fold(0, (sum, f) => sum + asInt(f['volume_litres']));
}

List<GroupeFrigos> frigosParEtat(List<dynamic> frigos) {
  final buckets = <String, List<Map<String, dynamic>>>{};
  for (final raw in frigos) {
    if (raw is! Map) continue;
    final item = Map<String, dynamic>.from(raw);
    final etat = item['etat']?.toString() ?? 'AUTRE';
    buckets.putIfAbsent(etat, () => []).add(item);
  }
  final keys = buckets.keys.toList()
    ..sort((a, b) {
      final ia = etatOrdre.indexOf(a);
      final ib = etatOrdre.indexOf(b);
      return (ia < 0 ? 99 : ia).compareTo(ib < 0 ? 99 : ib);
    });
  return [for (final key in keys) GroupeFrigos(key, buckets[key]!)];
}
