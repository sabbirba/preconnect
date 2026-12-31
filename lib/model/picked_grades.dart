int _whole(Object? value) => value is num ? value.toInt() : 0;

Map<String, Object?> gradesStillCurrent(
  Map<String, dynamic> saved, {
  required int session,
  required int term,
  required Set<String> completed,
}) {
  final grades = saved['currentGrades'];
  if (grades is! Map) return const {};
  if (session <= 0) return {...grades.cast<String, Object?>()};
  final sessions = saved['gradeSessions'];
  final marks = saved['courseMarks'];
  final marked = {
    if (marks is Map)
      for (final MapEntry(:key, :value) in marks.entries)
        if (value is Map && _whole(value['session']) > 0)
          '$key': _whole(value['session']),
  };
  final savedEarlier = marked.isNotEmpty && !marked.containsValue(session);
  final savedTerm = _whole(saved['currentTerm']);
  final termPassed = savedTerm > 0 && savedTerm < term;
  bool keeps(String code) {
    final picked = _whole(sessions is Map ? sessions[code] : null);
    final own = picked > 0 ? picked : marked[code] ?? 0;
    if (own > 0) return own == session;
    if (savedEarlier) return false;
    return !(termPassed && completed.contains(code));
  }

  return {
    for (final MapEntry(:key, :value) in grades.entries)
      if (keeps('$key')) '$key': value,
  };
}
