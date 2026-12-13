import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:http/http.dart' as http;
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/tools/http/http_utils.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/auth.dart';
import 'package:preconnect/model/advising_phase.dart';
import 'package:preconnect/pages/advising_phase.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/pages/wishlist.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/token_refresh.dart';
import 'package:preconnect/tools/token_storage.dart';

class ApiTestPage extends StatefulWidget {
  const ApiTestPage({super.key});

  @override
  State<ApiTestPage> createState() => _ApiTestPageState();
}

class _ApiTestPageState extends State<ApiTestPage> {
  final TextEditingController _urlController = TextEditingController(
    text: '${ApiConfig.connectApiBase}/adp/v1/staffs/7487',
  );

  final TextEditingController _bodyController = TextEditingController();
  static const Set<String> _bodyMethods = <String>{'POST', 'PUT', 'PATCH'};

  final List<String> _methods = const <String>[
    'GET',
    'POST',
    'PUT',
    'PATCH',
    'DELETE',
  ];

  String _method = 'GET';
  bool _isLoading = false;
  bool _showTokens = false;
  String _responseText = '';
  String? _accessToken;
  String? _refreshToken;
  String? _idToken;

  @override
  void dispose() {
    _urlController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadTokens());
  }

  Future<void> _loadTokens() async {
    final (accessToken, refreshToken, idToken) = await (
      TokenStorage.instance.read(key: PreConnectStorageKeys.accessToken),
      TokenStorage.instance.read(key: PreConnectStorageKeys.refreshToken),
      TokenStorage.instance.read(key: PreConnectStorageKeys.idToken),
    ).all;
    if (!mounted) return;
    setState(() {
      _accessToken = accessToken?.trim().isEmpty == true ? null : accessToken;
      _refreshToken = refreshToken?.trim().isEmpty == true
          ? null
          : refreshToken;
      _idToken = idToken?.trim().isEmpty == true ? null : idToken;
    });
  }

  Future<void> _sendRequest() async {
    if (_isLoading) return;
    final rawUrl = _urlController.text.trim();
    if (rawUrl.isEmpty) {
      showAppBanner('Enter a URL.');
      return;
    }
    var accessToken = _accessToken;
    if (accessToken == null) {
      showAppBanner('Sign in first.');
      return;
    }
    final method = _method;
    final Uri uri;
    try {
      uri = _resolveUri(rawUrl);
    } on FormatException {
      showAppBanner('Enter a valid URL.');
      return;
    }
    final rawBody = _bodyMethods.contains(method)
        ? _bodyController.text.trim()
        : '';
    if (rawBody.isNotEmpty) {
      try {
        jsonDecode(rawBody);
      } on FormatException {
        showAppBanner("Body isn't valid JSON.");
        return;
      }
    }
    final payload = rawBody.isEmpty ? null : rawBody;
    if (method != 'GET' && !await _confirmWrite(method, uri)) return;
    if (!mounted) return;
    setState(() => _isLoading = true);
    final startedAt = DateTime.now();
    String result;
    try {
      var response = await _perform(
        uri: uri,
        method: method,
        accessToken: accessToken,
        body: payload,
      );
      if (response.statusCode == 401 &&
          await AuthService().refreshTokenStatus() ==
              TokenRefreshStatus.refreshed) {
        await _loadTokens();
        accessToken = _accessToken;
        if (accessToken != null) {
          response = await _perform(
            uri: uri,
            method: method,
            accessToken: accessToken,
            body: payload,
          );
        }
      }
      final tookMs = DateTime.now().difference(startedAt).inMilliseconds;
      final body = _prettyBody(response.body);
      result =
          '${response.statusCode} ${response.reasonPhrase ?? ''} • ${tookMs}ms'
          '${body.isEmpty ? '' : '\n\n$body'}';
    } catch (error) {
      result = 'Request failed: $error';
    }
    if (!mounted) return;
    setState(() {
      _responseText = result;
      _isLoading = false;
    });
  }

  Future<bool> _confirmWrite(String method, Uri uri) {
    return showAppConfirmationWithActionDialog(
      context,
      icon: Icons.warning_amber_rounded,
      title: 'Send $method?',
      message:
          'Send $method to ${uri.host}? This changes your data on that '
          'server.',
      confirmLabel: 'Send',
      confirmColor: AppPalette.danger,
      onConfirm: () async {},
    );
  }

  Uri _resolveUri(String rawUrl) {
    final normalized = rawUrl.trim();
    if (normalized.startsWith('http://') || normalized.startsWith('https://')) {
      return Uri.parse(normalized);
    }
    final path = normalized.startsWith('/') ? normalized : '/$normalized';
    return Uri.parse('${ApiConfig.connectApiBase}$path');
  }

  Future<http.Response> _perform({
    required Uri uri,
    required String method,
    required String accessToken,
    String? body,
  }) async {
    final req = http.Request(method, uri);
    req.headers.addAll(<String, String>{
      'Authorization': 'Bearer $accessToken',
      'X-REALM': 'bracu',
      'Accept': 'application/json',
    });
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = body;
    }

    final streamed = await HttpUtils.client
        .send(req)
        .timeout(const Duration(seconds: 20));
    return http.Response.fromStream(streamed);
  }

  String _prettyBody(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return '';
    try {
      final decoded = jsonDecode(text);
      const encoder = JsonEncoder.withIndent('  ');
      return encoder.convert(decoded);
    } catch (_) {
      return raw;
    }
  }

  _JwtSnapshot _snapshotJwt(String? token) {
    final raw = token?.trim() ?? '';
    if (raw.isEmpty) return const _JwtSnapshot();

    final parts = raw.split('.');
    if (parts.length != 3) return const _JwtSnapshot();

    try {
      final payloadJson = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final decoded = jsonDecode(payloadJson);
      if (decoded is! Map) return const _JwtSnapshot();

      return _JwtSnapshot(claims: decoded.cast<String, dynamic>());
    } catch (_) {
      return const _JwtSnapshot();
    }
  }

  String _formatClaims(Map<String, dynamic>? claims) {
    if (claims == null || claims.isEmpty) return '';
    const encoder = JsonEncoder.withIndent('  ');
    return encoder.convert(claims);
  }

  @override
  Widget build(BuildContext context) {
    final claims = _showTokens
        ? _formatClaims(_snapshotJwt(_accessToken).claims)
        : '';
    return AppPageScaffold(
      title: 'Connect API Test',
      subtitle: 'SSO Auth Session',
      icon: Icons.science_outlined,
      actions: [
        HeaderActionButton(
          icon: _showTokens
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined,
          tooltip: _showTokens ? 'Hide Tokens' : 'Show Tokens',
          onTap: _toggleTokens,
        ),
      ],
      body: AppRefreshList(
        onRefresh: _loadTokens,
        children: [
          const AppSectionTitle(title: 'Developer Tools'),
          const Gap(8),
          QuickAccessGrid(
            items: [
              _tool(
                const WishlistPage(),
                icon: Icons.star_outline_rounded,
                title: 'Wishlist',
                subtitle: 'Advising',
                color: AppPalette.warning,
              ),
              for (final phase in AdvisingPhase.values)
                _tool(
                  AdvisingPhasePage(phase: phase),
                  icon: phase.icon,
                  title: phase.label,
                  subtitle: phase.subtitle,
                  color: phase.color,
                ),
            ],
          ),
          const Gap(20),
          if (_showTokens) ...[
            const AppSectionTitle(title: 'Tokens'),
            const Gap(8),
            if (claims.isNotEmpty) ...[
              _TokenField(label: 'Access Token Details', value: claims),
              const Gap(12),
            ],
            _TokenField(label: 'Access Token', value: _accessToken),
            const Gap(12),
            _TokenField(label: 'Refresh Token', value: _refreshToken),
            const Gap(12),
            _TokenField(label: 'ID Token', value: _idToken),
            const Gap(20),
          ],
          const AppSectionTitle(title: 'Request'),
          const Gap(8),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 92,
                  child: AppSelectDropdownChip<String>(
                    label: _method,
                    title: 'Method',
                    compact: true,
                    options: [
                      for (final m in _methods)
                        AppSelectOption(value: m, label: m),
                    ],
                    selectedValue: _method,
                    onSelected: (value) => setState(() => _method = value),
                  ),
                ),
                const Gap(8),
                Expanded(
                  child: TextField(
                    controller: _urlController,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    style: TextStyle(
                      color: AppPalette.textPrimary(context),
                      fontSize: 14,
                    ),
                    decoration: appInputDecoration(
                      context,
                      borderRadius: 14,
                      hintText:
                          '${ApiConfig.connectApiBase}/adp/v1/staffs/7487',
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_bodyMethods.contains(_method)) ...[
            const Gap(12),
            TextField(
              controller: _bodyController,
              minLines: 4,
              maxLines: 12,
              keyboardType: TextInputType.multiline,
              autocorrect: false,
              enableSuggestions: false,
              style: TextStyle(
                color: AppPalette.textPrimary(context),
                fontSize: 12,
                fontFamily: 'monospace',
                height: 1.4,
              ),
              decoration: appInputDecoration(
                context,
                borderRadius: 14,
                hintText: '{\n  "key": "value"\n}',
              ),
            ),
          ],
          const Gap(12),
          SizedBox(
            width: double.infinity,
            child: AppActionButton(
              onPressed: _isLoading ? null : _sendRequest,
              icon: Icons.play_arrow_rounded,
              label: 'Send',
              borderRadius: 14,
              isLoading: _isLoading,
            ),
          ),
          if (_responseText.isNotEmpty) ...[
            const Gap(12),
            _TokenField(label: 'Response', value: _responseText),
          ],
        ],
      ),
    );
  }

  Future<void> _toggleTokens() async {
    if (!_showTokens && !await requireLocalAuth('show tokens')) return;
    if (mounted) setState(() => _showTokens = !_showTokens);
  }

  QuickAccessItem _tool(
    Widget page, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
  }) {
    return QuickAccessItem(
      icon: icon,
      title: title,
      subtitle: subtitle,
      color: color,
      onTap: () =>
          Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
    );
  }
}

class _JwtSnapshot {
  const _JwtSnapshot({this.claims});

  final Map<String, dynamic>? claims;
}

class _TokenField extends StatelessWidget {
  const _TokenField({required this.label, required this.value});

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final text = value?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppPalette.textSecondary(context),
          ),
        ),
        const Gap(6),
        SizedBox(
          width: double.infinity,
          child: AppCard(
            child: SelectableText(
              text.isEmpty ? 'Not available' : text,
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                height: 1.4,
                color: text.isEmpty
                    ? AppPalette.textSecondary(context)
                    : AppPalette.textPrimary(context),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
