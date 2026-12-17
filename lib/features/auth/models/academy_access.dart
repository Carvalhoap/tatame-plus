class AcademyAccess {
  final String id;
  final String name;
  const AcademyAccess({required this.id, required this.name});
}

class AcademySelectionRequired implements Exception {
  final List<AcademyAccess> academies;
  const AcademySelectionRequired(this.academies);
}
