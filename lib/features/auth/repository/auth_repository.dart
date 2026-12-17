import '../models/academy_access.dart';
import '../models/tatame_user.dart';

abstract class AuthRepository {
  String? _selectedAcademyId;
  List<AcademyAccess> _availableAcademies = const [];
  String? get selectedAcademyId => _selectedAcademyId;
  List<AcademyAccess> get availableAcademies => _availableAcademies;

  void setAvailableAcademies(List<AcademyAccess> values) {
    _availableAcademies = List.unmodifiable(values);
    if (!_availableAcademies.any((item) => item.id == _selectedAcademyId)) {
      _selectedAcademyId = null;
    }
  }

  void selectAcademy(String? academyId) {
    if (academyId != null &&
        !_availableAcademies.any((item) => item.id == academyId)) {
      throw StateError('Academia não vinculada à conta.');
    }
    _selectedAcademyId = academyId;
  }

  Future<TatameUser?> enterAcademy(String academyId) async {
    selectAcademy(academyId);
    return restoreSession();
  }

  /// Login
  Future<TatameUser?> login({required String email, required String password});

  /// Recupera uma sessão já autenticada
  Future<TatameUser?> restoreSession();

  /// Solicita o cadastro de um novo usuário
  Future<void> register({
    required String invitationCode,
    required String displayName,
    required String email,
    required String password,
    String? phone,
  });

  /// Envia um e-mail para redefinição da senha.
  Future<void> sendPasswordResetEmail({required String email});

  /// Troca a senha do usuário autenticado.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  });

  /// Logout
  Future<void> logout();
}

class RegistrationException implements Exception {
  final String message;

  const RegistrationException(this.message);

  @override
  String toString() => message;
}

class PasswordManagementException implements Exception {
  final String message;

  const PasswordManagementException(this.message);

  @override
  String toString() => message;
}
