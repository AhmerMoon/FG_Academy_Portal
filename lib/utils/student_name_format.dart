String formatStudentName(String value) {
  final name = value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  return name.replaceAllMapped(
    RegExp(r'(^|[^a-z])([a-z])'),
    (match) => '${match.group(1)}${match.group(2)!.toUpperCase()}',
  );
}
