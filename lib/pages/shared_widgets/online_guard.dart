import 'package:preconnect/api/api_client.dart';
import 'package:preconnect/pages/ui_kit.dart' show showAppBanner;

Future<bool> ensureOnline({bool notify = true}) async {
  final online = await ApiClient().hasConnection();
  if (!online && notify) showAppBanner('Offline. Showing stored data.');
  return online;
}
