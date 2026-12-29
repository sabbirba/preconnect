import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/api/api_client.dart';

void main() {
  test('an error page is not written out in full', () {
    expect(
      const ApiException(503, '<!DOCTYPE html><html>Down</html>').toString(),
      'ApiException(503)',
    );
    expect(const ApiException(404).toString(), 'ApiException(404)');
    expect(
      const ApiException(400, 'Bad input').toString(),
      'ApiException(400: Bad input)',
    );
    expect(
      ApiException(500, 'x' * 300).toString(),
      'ApiException(500: ${'x' * 200}...)',
    );
  });
}
