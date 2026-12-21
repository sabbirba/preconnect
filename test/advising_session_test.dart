import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/api/advising_service.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/model/advising_phase.dart';

void main() {
  test(
    'the session key is the portfolio id plus the time, added as numbers',
    () {
      expect(advisingSessionKey('49538', 1797824314049), '1797824363587');
      expect(advisingSessionKey('7', 1000), '1007');
    },
  );

  test('every phase registers its own session before any other call', () {
    String path(AdvisingPhase phase) =>
        ApiConfig.advisingSessionPath('49538', phase, '1797824363587');
    expect(
      path(AdvisingPhase.phaseOne),
      '/adv/v1/advising/49538/phase-one-session?sessionKey=1797824363587',
    );
    expect(
      path(AdvisingPhase.phaseTwo),
      '/adv/v1/advising/49538/phase-two-session?sessionKey=1797824363587',
    );
    expect(
      path(AdvisingPhase.selfRegistration),
      '/adv/v1/advising/49538/self-registration-session?sessionKey=1797824363587',
    );
  });

  test(
    'the session request is an empty text body and later calls carry its key',
    () {
      final headers = AdvisingHelperService().buildRequestHeaders(
        publicKey: '1797824363587',
      );
      expect(headers['x-advising-session'], '1797824363587');
      expect(headers['x-realm'], 'bracu');
      expect(headers['x-source'], '3');
      expect(
        AdvisingHelperService().buildRequestHeaders(
          contentType: 'text/plain',
        )['Content-Type'],
        'text/plain',
      );
      expect(
        AdvisingHelperService().buildRequestHeaders().containsKey(
          'x-advising-session',
        ),
        isFalse,
      );
    },
  );
}
