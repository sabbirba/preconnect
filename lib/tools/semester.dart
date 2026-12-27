final RegExp _century = RegExp(r'\b20(?=\d{2}\b)');

String formatSemesterTitle(String? raw) {
  final cleaned = raw?.trim() ?? '';
  if (cleaned.isEmpty || cleaned == 'N/A' || cleaned == '-') return '';
  return cleaned
      .split(RegExp(r'[\s_-]+'))
      .where((part) => part.isNotEmpty)
      .map((part) => part[0].toUpperCase() + part.substring(1).toLowerCase())
      .join(' ')
      .replaceAll(_century, '');
}

String formatSemesterFromSessionIdInt(int semesterSessionId) {
  final season = switch (semesterSessionId % 10) {
    1 => 'Spring',
    2 => 'Summer',
    3 => 'Fall',
    _ => 'Session',
  };
  return formatSemesterTitle('$season ${semesterSessionId ~/ 10}');
}

String formatSemesterFromSessionId(String raw) {
  final value = int.tryParse(raw.trim());
  return value == null
      ? formatSemesterTitle(raw)
      : formatSemesterFromSessionIdInt(value);
}

String? semesterKeyFor(int semesterSessionId) {
  final known = const {1, 2, 3}.contains(semesterSessionId % 10);
  if (!known || semesterSessionId ~/ 10 < 2000) return null;
  return formatSemesterFromSessionIdInt(
    semesterSessionId,
  ).toLowerCase().replaceFirst(' ', '-');
}
