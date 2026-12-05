String formatLitres(int n) {
  final negative = n < 0;
  final digits = n.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write('\u202f');
    buf.write(digits[i]);
  }
  return negative ? '-$buf' : buf.toString();
}

String todayIso([DateTime? now]) {
  final d = now ?? DateTime.now();
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

int asInt(dynamic value) {
  if (value is num) return value.round();
  return int.tryParse('${value ?? ''}') ?? 0;
}

class ParcKpis {
  const ParcKpis({
    required this.pdv,
    required this.fonctionnel,
    required this.maintenance,
    required this.panne,
    required this.total,
    required this.litres,
  });

  final int pdv;
  final int fonctionnel;
  final int maintenance;
  final int panne;
  final int total;
  final int litres;
}

class GrosBoard {
  const GrosBoard({
    required this.actifs,
    required this.totalClients,
    required this.alertes,
    required this.aJour,
    required this.contrats,
    required this.froid,
  });

  final int actifs;
  final int totalClients;
  final int alertes;
  final int aJour;
  final int contrats;
  final int froid;
}

ParcKpis parcFromCarte(List<Map<String, dynamic>> pdvs) {
  var f = 0, m = 0, p = 0, total = 0, litres = 0;
  for (final pdv in pdvs) {
    f += asInt(pdv['nb_fonctionnel']);
    m += asInt(pdv['nb_maintenance']);
    p += asInt(pdv['nb_panne']);
    total += asInt(pdv['nb_total']);
    final frigos = pdv['refrigerateurs'];
    if (frigos is List) {
      for (final raw in frigos) {
        if (raw is Map) litres += asInt(raw['volume_litres']);
      }
    }
  }
  return ParcKpis(
    pdv: pdvs.length,
    fonctionnel: f,
    maintenance: m,
    panne: p,
    total: total,
    litres: litres,
  );
}

class VolumeSplit {
  const VolumeSplit({
    required this.ok,
    required this.maintenance,
    required this.panne,
  });

  final int ok;
  final int maintenance;
  final int panne;
  int get total => ok + maintenance + panne;
}

class Bucket {
  const Bucket({required this.count, required this.litres});

  final int count;
  final int litres;
}

class ParcFrigos {
  const ParcFrigos({
    required this.fonctionnel,
    required this.maintenance,
    required this.panne,
    required this.nouveau,
    required this.horsService,
    required this.stockMaintenance,
    required this.stockPanne,
  });

  final Bucket fonctionnel;
  final Bucket maintenance;
  final Bucket panne;
  final Bucket nouveau;
  final Bucket horsService;
  final Bucket stockMaintenance;
  final Bucket stockPanne;

  Bucket get affectes => Bucket(
        count: fonctionnel.count + maintenance.count + panne.count,
        litres: fonctionnel.litres + maintenance.litres + panne.litres,
      );

  Bucket get nonAffectes => Bucket(
        count: nouveau.count + horsService.count + stockMaintenance.count + stockPanne.count,
        litres: nouveau.litres + horsService.litres + stockMaintenance.litres + stockPanne.litres,
      );

  int get total => affectes.count + nonAffectes.count;
  int get litres => affectes.litres + nonAffectes.litres;
}

bool _assigne(Map<String, dynamic> frigo) {
  final id = frigo['point_vente_id'];
  return id != null && id.toString().isNotEmpty;
}

/// Même découpage que le dashboard web : le terrain d'un côté, le stock de l'autre.
ParcFrigos parcFromFrigos(List<Map<String, dynamic>> frigos) {
  var f = 0, fl = 0, m = 0, ml = 0, p = 0, pl = 0;
  var n = 0, nl = 0, h = 0, hl = 0, sm = 0, sml = 0, sp = 0, spl = 0;
  for (final raw in frigos) {
    final litres = asInt(raw['volume_litres']);
    final etat = raw['etat']?.toString();
    if (_assigne(raw)) {
      if (etat == 'FONCTIONNEL') {
        f++;
        fl += litres;
      } else if (etat == 'EN_MAINTENANCE') {
        m++;
        ml += litres;
      } else {
        p++;
        pl += litres;
      }
    } else if (etat == 'FONCTIONNEL') {
      n++;
      nl += litres;
    } else if (etat == 'HORS_SERVICE') {
      h++;
      hl += litres;
    } else if (etat == 'EN_MAINTENANCE') {
      sm++;
      sml += litres;
    } else {
      sp++;
      spl += litres;
    }
  }
  return ParcFrigos(
    fonctionnel: Bucket(count: f, litres: fl),
    maintenance: Bucket(count: m, litres: ml),
    panne: Bucket(count: p, litres: pl),
    nouveau: Bucket(count: n, litres: nl),
    horsService: Bucket(count: h, litres: hl),
    stockMaintenance: Bucket(count: sm, litres: sml),
    stockPanne: Bucket(count: sp, litres: spl),
  );
}

VolumeSplit volumeFromCarte(List<Map<String, dynamic>> pdvs) {
  var ok = 0, maint = 0, panne = 0;
  for (final pdv in pdvs) {
    final frigos = pdv['refrigerateurs'];
    if (frigos is! List) continue;
    for (final raw in frigos) {
      if (raw is! Map) continue;
      final litres = asInt(raw['volume_litres']);
      final etat = raw['etat']?.toString();
      if (etat == 'FONCTIONNEL') {
        ok += litres;
      } else if (etat == 'EN_MAINTENANCE') {
        maint += litres;
      } else if (etat == 'EN_PANNE' || etat == 'HORS_SERVICE') {
        panne += litres;
      }
    }
  }
  return VolumeSplit(ok: ok, maintenance: maint, panne: panne);
}

GrosBoard grosBoard({
  required List<Map<String, dynamic>> clients,
  required List<Map<String, dynamic>> pdvs,
  required List<Map<String, dynamic>> contrats,
  required ParcKpis kpis,
  required String today,
}) {
  final actifs = clients.where((c) => c['actif'] != false).length;
  final alertes = <String>{};
  for (final pdv in pdvs) {
    if (asInt(pdv['nb_panne']) <= 0) continue;
    final id = pdv['revendeur_detaille_id']?.toString();
    if (id != null && id.isNotEmpty) alertes.add(id);
  }
  final base = contrats.where((c) {
    final s = c['statut']?.toString();
    return s == 'ACTIF' || s == 'EXPIRE';
  });
  final aJour = contrats.where((c) {
    if (c['statut']?.toString() != 'ACTIF') return false;
    final fin = c['date_fin']?.toString();
    if (fin == null || fin.isEmpty) return true;
    return fin.compareTo(today) >= 0;
  });
  final froid = kpis.total == 0 ? 0 : ((kpis.fonctionnel / kpis.total) * 100).round();
  return GrosBoard(
    actifs: actifs,
    totalClients: clients.length,
    alertes: alertes.length,
    aJour: aJour.length,
    contrats: base.length,
    froid: froid,
  );
}

List<Map<String, dynamic>> pdvEnPanne(List<Map<String, dynamic>> pdvs) {
  final rows = pdvs.where((p) => asInt(p['nb_panne']) > 0).toList();
  rows.sort((a, b) => asInt(b['nb_panne']).compareTo(asInt(a['nb_panne'])));
  return rows.take(5).toList();
}

int reclamationsATraiter(List<Map<String, dynamic>> rows) {
  return rows.where((r) {
    final s = r['statut']?.toString();
    return s == 'OUVERTE' || s == 'EN_COURS';
  }).length;
}

int countStatut(List<Map<String, dynamic>> rows, String statut) {
  return rows.where((r) => r['statut']?.toString() == statut).length;
}

/// Parts entières qui totalisent 100. Le reste va aux plus grands restes.
List<int> partsPourcent(List<int> counts) {
  final total = counts.fold<int>(0, (sum, n) => sum + n);
  if (total <= 0) return List<int>.filled(counts.length, 0);
  final floors = [for (final n in counts) (n * 100) ~/ total];
  var rest = 100 - floors.fold<int>(0, (sum, n) => sum + n);
  final order = List<int>.generate(counts.length, (i) => i)
    ..sort((a, b) {
      final rem = (counts[b] * 100 % total).compareTo(counts[a] * 100 % total);
      return rem != 0 ? rem : a.compareTo(b);
    });
  final out = [...floors];
  for (final i in order) {
    if (rest <= 0) break;
    out[i] += 1;
    rest -= 1;
  }
  return out;
}
