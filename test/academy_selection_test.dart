import 'package:flutter_test/flutter_test.dart';
import 'package:tatame_plus/core/enums/user_role.dart';
import 'package:tatame_plus/features/auth/models/tatame_user.dart';
import 'package:tatame_plus/features/auth/models/academy_access.dart';
import 'package:tatame_plus/features/auth/services/session_service.dart';
import 'package:tatame_plus/features/auth/data/mock/auth_mock_repository.dart';

const choices = [
  AcademyAccess(id: 'unit-a', name: 'Academia A'),
  AcademyAccess(id: 'academy-10000', name: 'Academia futura'),
];
TatameUser user(String id, UserRole role) => TatameUser(
  id: 'same-user',
  academyId: id,
  name: 'Pessoa',
  email: 'p@example.com',
  roles: [role],
  isActive: true,
);

void main() {
  test('inicio apresenta login sem catalogo de academias', () {
    final session = SessionService();
    expect(session.hasAccountSession, isFalse);
    expect(session.academies, isEmpty);
    expect(session.selectedAcademyId, isNull);
    expect(session.isAuthenticated, isFalse);
  });
  test('varios vinculos aguardam escolha sem herdar perfil', () {
    final session = SessionService();
    session.requireAcademySelection(choices);
    expect(session.hasAccountSession, isTrue);
    expect(session.currentUser, isNull);
    expect(session.activeRole, isNull);
    expect(session.selectedAcademyId, isNull);
    expect(session.academies.length, 2);
  });
  test('vinculo unico permite entrada direta', () {
    final session = SessionService();
    session.startSession(
      user('unit-a', UserRole.student),
      academies: [choices.first],
    );
    expect(session.selectedAcademyId, 'unit-a');
    expect(session.selectedAcademyName, 'Academia A');
    expect(session.activeRole, UserRole.student);
  });
  test('troca de unidade descarta aluno e papel anteriores', () {
    final session = SessionService();
    session.startSession(user('unit-a', UserRole.teacher), academies: choices);
    session.requireAcademySelection(choices);
    expect(session.currentUser, isNull);
    expect(session.activeRole, isNull);
    session.startSession(
      user('academy-10000', UserRole.admin),
      academies: choices,
    );
    expect(session.activeRole, UserRole.admin);
    expect(session.selectedAcademyName, 'Academia futura');
  });
  test('unidade fora dos vinculos nao inicia sessao', () {
    final session = SessionService();
    expect(
      () => session.startSession(
        user('other', UserRole.admin),
        academies: choices,
      ),
      throwsStateError,
    );
    expect(session.currentUser, isNull);
    final repository = AuthMockRepository();
    repository.setAvailableAcademies(choices);
    expect(() => repository.selectAcademy('other'), throwsStateError);
    repository.selectAcademy('academy-10000');
    expect(repository.selectedAcademyId, 'academy-10000');
  });
  test('logout remove contexto e conta do app', () {
    final session = SessionService();
    session.startSession(user('unit-a', UserRole.admin), academies: choices);
    session.endSession();
    expect(session.hasAccountSession, isFalse);
    expect(session.isAuthenticated, isFalse);
    expect(session.academies, isEmpty);
    expect(session.selectedAcademyId, isNull);
  });
}
