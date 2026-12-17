import 'package:flutter/foundation.dart';
import '../../../core/enums/user_role.dart';
import '../models/tatame_user.dart';
import '../models/academy_access.dart';

class SessionService extends ChangeNotifier {
  String? _selectedAcademyId;
  List<AcademyAccess> _academies = const [];
  bool _hasAccountSession = false;
  TatameUser? _currentUser;
  UserRole? _activeRole;

  String? get selectedAcademyId => _selectedAcademyId;
  List<AcademyAccess> get academies => _academies;
  bool get hasAccountSession => _hasAccountSession;
  TatameUser? get currentUser => _currentUser;
  UserRole? get activeRole => _activeRole;
  bool get isAuthenticated => _currentUser != null;
  String get selectedAcademyName {
    for (final academy in _academies) {
      if (academy.id == _selectedAcademyId) {
        return academy.name;
      }
    }
    return '';
  }

  void requireAcademySelection(List<AcademyAccess> values) {
    if (values.isEmpty) {
      throw StateError('Nenhuma academia vinculada.');
    }
    _academies = List.unmodifiable(values);
    _hasAccountSession = true;
    _selectedAcademyId = null;
    _currentUser = null;
    _activeRole = null;
    notifyListeners();
  }

  void startSession(TatameUser user, {required List<AcademyAccess> academies}) {
    if (!academies.any((item) => item.id == user.academyId)) {
      throw StateError('A sessão não corresponde aos vínculos da conta.');
    }
    _academies = List.unmodifiable(academies);
    _hasAccountSession = true;
    _selectedAcademyId = user.academyId;
    _currentUser = user;
    _activeRole = user.roles.length == 1 ? user.roles.first : null;
    notifyListeners();
  }

  void changeActiveRole(UserRole role) {
    if (_currentUser == null || !_currentUser!.hasRole(role)) {
      return;
    }
    _activeRole = role;
    notifyListeners();
  }

  void clearActiveRole() {
    _activeRole = null;
    notifyListeners();
  }

  void endSession() {
    _academies = const [];
    _hasAccountSession = false;
    _selectedAcademyId = null;
    _currentUser = null;
    _activeRole = null;
    notifyListeners();
  }
}
