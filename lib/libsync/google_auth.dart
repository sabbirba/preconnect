import 'dart:convert';
import 'libsync_config.dart';
import 'client_creator.dart';

class GoogleAuthHelper {
  GoogleAuthHelper._();

  static Future<Map<String, dynamic>> refreshAccessToken(String refreshToken) =>
      _request({'grant_type': 'refresh_token', 'refresh_token': refreshToken});

  static Future<Map<String, dynamic>> exchangeCodeForTokens(String code) =>
      _request({'grant_type': 'authorization_code', 'code': code});

  static Future<Map<String, dynamic>> _request(Map<String, String> body) async {
    final client = createLibSyncClient();
    try {
      final response = await client
          .post(
            Uri.parse(LibSyncConfig.googleTokenUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(LibSyncConfig.requestTimeout);

      if (response.statusCode != 200) {
        throw Exception('Could not sign in with Google');
      }

      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        return decoded.cast<String, dynamic>();
      }
      throw Exception('Invalid Google sign-in response');
    } finally {
      client.close();
    }
  }
}
