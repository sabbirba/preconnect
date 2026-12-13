import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/tools/client_bridge.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/token_refresh.dart';
import 'package:preconnect/tools/web_tokens.dart';

const Duration _refreshLeadTime = Duration(minutes: 5);

Future<bool> ensureFreshWebExtensionSession({bool forceRefresh = false}) async {
  final storage = WebExtensionTokenStorage.instance;
  final (accessToken, refreshToken) = await (
    storage.read(key: PreConnectStorageKeys.accessToken),
    storage.read(key: PreConnectStorageKeys.refreshToken),
  ).all;
  if (refreshToken == null || refreshToken.trim().isEmpty) {
    return false;
  }

  if (!forceRefresh && accessToken != null && accessToken.isNotEmpty) {
    final expiresAt = tokenExpiry(accessToken);
    if (DateTime.now().isBefore(expiresAt.subtract(_refreshLeadTime))) {
      return true;
    }
  }

  final status = await refreshSessionTokens(
    refreshToken: refreshToken,
    persistTokens: (accessToken, refreshToken, idToken) async {
      await storage.write(
        key: PreConnectStorageKeys.accessToken,
        value: accessToken,
      );
      await storage.write(
        key: PreConnectStorageKeys.refreshToken,
        value: refreshToken,
      );
      if (idToken != null && idToken.isNotEmpty) {
        await storage.write(key: PreConnectStorageKeys.idToken, value: idToken);
      }
      clearTransientCaches();
    },
    clearTokens: () async {
      await storage.deleteAll();
      clearTransientCaches();
    },
  );
  return status == TokenRefreshStatus.refreshed;
}
