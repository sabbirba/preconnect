import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/tools/app_logout.dart';

void main() {
  group('extension sign-out helpers', () {
    test('sso logout returns to the Connect home page', () {
      final uri = AppLogout.ssoLogoutUri(idToken: ' token ');
      expect(uri.toString(), startsWith(ApiConfig.logoutEndpoint));
      expect(uri.queryParameters['client_id'], ApiConfig.clientId);
      expect(
        uri.queryParameters['post_logout_redirect_uri'],
        '${ApiConfig.connectOrigin}/',
      );
      expect(uri.queryParameters['id_token_hint'], 'token');
    });

    test('sso logout leaves out an empty id token', () {
      expect(
        AppLogout.ssoLogoutUri(idToken: '  ').queryParameters,
        isNot(contains('id_token_hint')),
      );
      expect(
        AppLogout.ssoLogoutUri().queryParameters,
        isNot(contains('id_token_hint')),
      );
    });

    test('spots the Connect page reached after signing out', () {
      expect(
        AppLogout.isConnectLogoutRedirect('https://connect.bracu.ac.bd'),
        isTrue,
      );
      expect(
        AppLogout.isConnectLogoutRedirect('https://connect.bracu.ac.bd/'),
        isTrue,
      );
      expect(
        AppLogout.isConnectLogoutRedirect(
          'https://connect.bracu.ac.bd/student/profile/overview',
        ),
        isTrue,
      );
    });

    test('ignores other pages and sites', () {
      for (final url in [
        'http://connect.bracu.ac.bd/',
        'https://example.com/',
        'https://connect.bracu.ac.bd/student/advising',
        '::not a url::',
      ]) {
        expect(AppLogout.isConnectLogoutRedirect(url), isFalse, reason: url);
      }
    });
  });
}
