bool isNewerVersion(String candidate, String current) {
  List<int> parts(String value) => RegExp(r'\d+')
      .allMatches(value.split('+').first)
      .map((match) => int.parse(match.group(0)!))
      .toList();
  final a = parts(candidate);
  final b = parts(current);
  if (a.isEmpty || b.isEmpty) return false;
  for (var i = 0; i < a.length || i < b.length; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}
