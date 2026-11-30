import 'package:flutter_test/flutter_test.dart';
import 'package:glacetrack/models/session_user.dart';

void main() {
  test('SessionUser role helpers', () {
    final tech = SessionUser(
      id: '1',
      identifiant: 'technicien',
      profil: 'TECHNICIEN',
    );
    expect(tech.estTechnicien, isTrue);
    expect(tech.roleLabel, 'Technicien');

    final aud = SessionUser(
      id: '2',
      identifiant: 'auditeur',
      profil: 'AUDITEUR',
    );
    expect(aud.estAuditeur, isTrue);

    final det = SessionUser(
      id: '3',
      identifiant: 'client.rd01',
      profil: 'RESPONSABLE_REVENDEUR_DETAILLE',
    );
    expect(det.estDetaille, isTrue);
  });
}
