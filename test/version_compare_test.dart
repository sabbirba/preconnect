import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/tools/version_compare.dart';

void main() {
  test('versions compare by number, not by text', () {
    expect(isNewerVersion('2.1.10', '2.1.9'), isTrue);
    expect(isNewerVersion('2.1.9', '2.1.10'), isFalse);
    expect(isNewerVersion('2.2', '2.1.6'), isTrue);
    expect(isNewerVersion('2.1.6', '2.1.6'), isFalse);
    expect(isNewerVersion('2.1.6.0', '2.1.6'), isFalse);
    expect(isNewerVersion('3.0.0', '2.9.9+202611040'), isTrue);
    expect(isNewerVersion('17.0', '26.1'), isFalse);
    expect(isNewerVersion('', '2.1.6'), isFalse);
  });
}
