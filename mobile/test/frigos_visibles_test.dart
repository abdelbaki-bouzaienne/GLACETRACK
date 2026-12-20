import 'package:flutter_test/flutter_test.dart';
import 'package:glacetrack/models/session_user.dart';
import 'package:glacetrack/parc/frigos_visibles.dart';

void main() {
  final gros = SessionUser(
    id: 'u-secgg',
    identifiant: 'resp.rgtun01',
    profil: 'RESPONSABLE_REVENDEUR_GROS',
    nomComplet: 'ali ellough',
    revendeurGrosId: '298bfdb1-7863-450e-9b75-e6129aa535f1',
  );

  test('une liste API vide reste vide même si le cache local a d\'autres frigos',
      () async {
    final rows = await loadFrigosVisiblesFrom(
      remote: () async => [],
      local: () async => [
        {
          'id': 'other',
          'numero_serie': 'SN-AHT-2024-0002',
          'revendeur_gros_id': '11111111-1111-1111-1111-111111111001',
        },
      ],
      persistSnapshot: (_) async {},
      pendingLocal: () async => [],
      user: gros,
      attempts: 1,
    );
    expect(rows, isEmpty);
  });

  test('hors ligne, un gros ne voit pas le cache d\'un autre revendeur', () async {
    final rows = await loadFrigosVisiblesFrom(
      remote: () async => throw Exception('timed out'),
      local: () async => [
        {
          'id': 'tun',
          'numero_serie': 'SN-AHT-2024-0002',
          'revendeur_gros_id': '11111111-1111-1111-1111-111111111001',
        },
        {
          'id': 'mine',
          'numero_serie': 'SN-NC-1',
          'revendeur_gros_id': '298bfdb1-7863-450e-9b75-e6129aa535f1',
        },
      ],
      user: gros,
      attempts: 1,
    );
    expect(rows, hasLength(1));
    expect(rows.single['numero_serie'], 'SN-NC-1');
  });

  test('une création locale en file reste visible après un succès API vide',
      () async {
    final rows = await loadFrigosVisiblesFrom(
      remote: () async => [],
      local: () async => [],
      persistSnapshot: (_) async {},
      pendingLocal: () async => [
        {
          'id': 'local-new',
          'numero_serie': 'SN-LOCAL',
          'revendeur_gros_id': '298bfdb1-7863-450e-9b75-e6129aa535f1',
        },
      ],
      user: gros,
      attempts: 1,
    );
    expect(rows.single['numero_serie'], 'SN-LOCAL');
  });
}
