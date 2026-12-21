import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/api/routine_link.dart';

void main() {
  test('parses semester and unique section ids', () {
    final link = RoutineLink.parse(
      'https://preconnect.app/planner/#routine=20271.101.102',
    );
    expect(link.term, 20271);
    expect(link.ids, [101, 102]);
  });
  test('rejects unrelated links and duplicate or invalid picks', () {
    for (final value in [
      'https://example.org/planner/#routine=20271.1',
      'https://preconnect.app/planner/#routine=20271.1.1',
      'https://preconnect.app/planner/#routine=20271.0',
    ]) {
      expect(() => RoutineLink.parse(value), throwsFormatException);
    }
  });
}
