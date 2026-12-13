import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/auth.dart';
import 'package:preconnect/api/profile.dart';
import 'package:preconnect/api/progress.dart';
import 'package:preconnect/api/schedule.dart';
import 'package:preconnect/features/auth/data/oauth_exchange.dart';
import 'package:preconnect/features/schedule/application/session_resolver.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/pages/home.dart';
import 'package:preconnect/tools/app_navigator.dart';
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/tools/pkce.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/pages/onboarding.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:preconnect/pages/shared_widgets/preconnect_webview.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.idp});

  final String? idp;

  static String? pkceVerifier;

  static Future<void> clearSessionArtifacts() async {
    pkceVerifier = null;
    await _clearWebSession();
  }

  static Future<void> _clearWebSession([WebViewController? controller]) async {
    if (kIsWeb) return;
    try {
      await (
        WebViewCookieManager().clearCookies(),
        controller?.clearLocalStorage() ?? Future<void>.value(),
      ).all;
    } catch (_) {}
  }

  static Future<void> openAccountSecurity(BuildContext context) {
    if (kIsWeb) {
      return openExternalUrl(ApiConfig.accountSecurityUrl);
    }
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => PreConnectWebViewPage(
          url: Uri.parse(ApiConfig.accountSecurityUrl),
          onBack: () async => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  static const Duration _loginRequestTimeout = Duration(seconds: 12);

  WebViewController? _webViewController;
  final ValueNotifier<bool> _pageLoading = ValueNotifier(true);
  bool _handledRedirect = false;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) return;
    final controller = preConnectWebViewController();
    _attachNavigationDelegate(controller);
    _webViewController = controller;
    unawaited(_loadFreshLogin(controller));
  }

  Future<void> _loadFreshLogin(WebViewController controller) async {
    final verifier = LoginPage.pkceVerifier = generatePkceVerifier();
    final url = ApiConfig.authUrlWithPkce(
      codeChallengeS256(verifier),
      idp: widget.idp,
    );
    await LoginPage._clearWebSession(controller);
    if (mounted) await controller.loadRequest(Uri.parse(url));
  }

  void _attachNavigationDelegate(WebViewController controller) {
    controller.setNavigationDelegate(
      NavigationDelegate(
        onPageStarted: (_) => _setPageLoading(true),
        onPageFinished: (_) => _setPageLoading(false),
        onWebResourceError: (_) => _setPageLoading(false),
        onNavigationRequest: (request) {
          if (_isRedirectUrl(request.url)) {
            _handleRedirect(request.url);
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ),
    );
  }

  void _setPageLoading(bool value) {
    if (mounted) _pageLoading.value = value;
  }

  bool _isRedirectUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.host == 'connect.bracu.ac.bd';
  }

  void _handleRedirect(String url) {
    if (_handledRedirect) return;
    final authCode = Uri.parse(url).queryParameters['code'];
    if (authCode == null || authCode.isEmpty) return;
    _handledRedirect = true;
    final idp = widget.idp;
    final signIn = _signIn(authCode, LoginPage.pkceVerifier);
    AuthService.trackSignIn(signIn);
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const HomePage()),
      (route) => false,
    );
    unawaited(signIn.then((error) => _finishSignIn(error, idp)));
  }

  static void _finishSignIn(String? error, String? idp) {
    if (error == null) {
      RefreshBus.instance.notify(reason: 'auth');
      unawaited(_warmAuthenticatedData());
      return;
    }
    AppNavigator.key.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => LoginPage(idp: idp)),
      (route) => false,
    );
    showAppBanner(error);
  }

  static Future<String?> _signIn(String code, String? verifier) async {
    const failed = 'Sign-in failed. Please try again.';
    if (verifier == null || verifier.isEmpty) return failed;
    final exchange = OAuthCodeExchange();
    final AuthTokens tokens;
    try {
      tokens = await exchange.exchange(
        code: code,
        verifier: verifier,
        timeout: _loginRequestTimeout,
      );
    } catch (_) {
      return failed;
    }
    final linked = await exchange.hasConnectProfile(
      tokens,
      timeout: _loginRequestTimeout,
    );
    if (linked != true) {
      unawaited(AuthService().endSsoSessions([tokens.refreshToken]));
      return linked == false
          ? 'This account is not linked to BRACU Connect. Sign in with your Connect account.'
          : failed;
    }
    try {
      await exchange.persist(tokens);
    } catch (_) {
      await AuthService().clearLocalSession();
      unawaited(AuthService().endSsoSessions([tokens.refreshToken]));
      return failed;
    }
    return null;
  }

  static Future<void> _warmAuthenticatedData() async {
    await Future.wait(
      [
        ProfileService().fetchProfile().then((_) {}),
        AttendanceService().getAttendanceInfo().then((_) {}),
        PaymentService().getPaymentInfo().then((_) {}),
        ProgressService().getProgress().then((_) {}),
        () async {
          final semesterSessionId =
              await resolveCurrentSessionSemesterIdWithRetry();
          if (semesterSessionId == null) return;
          await ScheduleService().fetchStudentScheduleForSemester(
            semesterSessionId: semesterSessionId,
          );
        }(),
      ].map((task) => task.catchError((_) {})),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      throw UnsupportedError(
        'LoginPage is available only on native platforms.',
      );
    }

    return PreConnectWebViewPage(
      controller: _webViewController,
      loading: _pageLoading,
      onBack: _back,
      onHome: _exit,
    );
  }

  Future<void> _back() async {
    final controller = _webViewController!;
    if (await controller.canGoBack()) return controller.goBack();
    if (mounted) _exit();
  }

  void _exit() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) return navigator.popUntil((route) => route.isFirst);
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const OnboardingPage()),
      (route) => false,
    );
  }

  @override
  void dispose() {
    _webViewController = null;
    _pageLoading.dispose();
    super.dispose();
  }
}
