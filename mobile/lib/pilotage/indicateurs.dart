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
