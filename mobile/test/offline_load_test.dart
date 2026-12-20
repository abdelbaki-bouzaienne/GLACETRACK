import 'package:flutter_test/flutter_test.dart';
import 'package:glacetrack/net/offline.dart';

void main() {
  test('remoteOrLocal reprend après un échec puis renvoie les lignes API', () async {
    var calls = 0;
    final rows = await remoteOrLocal(
      remote: () async {
        calls++;
        if (calls < 3) throw Exception('timeout');
        return [
          {'id': '1', 'nom': 'PDV'},
        ];
      },
      local: () async => [],
      attempts: 3,
    );
    expect(calls, 3);
    expect(rows, hasLength(1));
    expect(rows.first['nom'], 'PDV');
  });

  test('remoteOrLocal ne masque pas un cache vide après échec API', () async {
    expect(
      () => remoteOrLocal(
        remote: () async => throw Exception('HTTP 500'),
        local: () async => [],
        attempts: 2,
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('remoteOrLocal retombe sur le cache local non vide', () async {
    final rows = await remoteOrLocal(
      remote: () async => throw Exception('timed out'),
      local: () async => [
        {'id': 'local', 'nom': 'Cache'},
      ],
      attempts: 1,
    );
    expect(rows.single['nom'], 'Cache');
  });
}
