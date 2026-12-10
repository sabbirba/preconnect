import 'dart:async';
import 'dart:convert';

import 'package:preconnect/api/api_config.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:http/http.dart' as http;
import 'package:preconnect/api/api_client.dart';
import 'package:preconnect/api/preferences_store.dart';
import 'package:preconnect/pages/api_test.dart';
import 'package:preconnect/pages/settings.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/build_info.dart';
import 'package:preconnect/tools/cached_image.dart';
import 'package:preconnect/tools/cdn_cache.dart';
import 'package:preconnect/tools/preconnect_constants.dart';
import 'package:preconnect/tools/string_utils.dart';

const String _githubToken = String.fromEnvironment('GITHUB_TOKEN');
const String _contributorsRosterUrl =
    'https://raw.githubusercontent.com/sabbirba/preconnect/main/contributors.json';
const String _sponsorsRosterUrl =
    'https://raw.githubusercontent.com/sabbirba/preconnect/main/sponsors.json';
const String _sponsorsCacheKey = 'devs_sponsors_roster_v1';

class DevsPage extends StatefulWidget {
  const DevsPage({super.key});

  static Future<void> preload({bool forceRefresh = false}) async {
    await _DevsPageState.preloadData(forceRefresh: forceRefresh);
    unawaited(_loadSponsorsRoster(forceRefresh: forceRefresh));
  }

  @override
  State<DevsPage> createState() => _DevsPageState();
}

class _DevsPageState extends State<DevsPage> {
  late Future<String> _subtitleFuture;
  List<_ContributorProfile> _contributors = const <_ContributorProfile>[];
  bool _contributorsLoading = false;
  List<_SponsorEntry> get _sponsors =>
      CdnJsonCache.peek<List<_SponsorEntry>>(_sponsorsCacheKey) ??
      const <_SponsorEntry>[];
  int _secretTapCount = 0;
  bool _isOpeningSecret = false;
  static List<_ContributorProfile>? _cachedContributors;
  static Future<List<_ContributorProfile>>? _preloadFuture;
  @override
  void initState() {
    super.initState();
    _subtitleFuture = _buildVersionSubtitle();
    if (_cachedContributors != null) {
      _contributors = _cachedContributors!;
    }
    CdnJsonCache.revision.addListener(_onRemoteChanged);
    _loadContributors();
    unawaited(_loadSponsorsRoster());
  }

  @override
  void dispose() {
    CdnJsonCache.revision.removeListener(_onRemoteChanged);
    super.dispose();
  }

  void _onRemoteChanged() {
    if (mounted) setState(() {});
  }

  static Future<List<_ContributorProfile>> preloadData({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _cachedContributors != null) {
      return _cachedContributors!;
    }
    if (!forceRefresh) {
      final inFlight = _preloadFuture;
      if (inFlight != null) {
        return inFlight;
      }
    }

    final future = _loadContributorsStatic(forceRefresh: forceRefresh);
    _preloadFuture = future;
    try {
      final contributors = await future;
      _cachedContributors = contributors;
      return contributors;
    } finally {
      if (identical(_preloadFuture, future)) {
        _preloadFuture = null;
      }
    }
  }

  Future<String> _buildVersionSubtitle() async {
    return BuildInfo.displayVersion();
  }

  Future<void> _loadContributors({bool forceRefresh = false}) async {
    if (_contributorsLoading) return;
    _contributorsLoading = true;
    try {
      final fresh = await preloadData(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _contributors = fresh;
      });
    } finally {
      _contributorsLoading = false;
    }
  }

  Future<void> _refreshContributors() async {
    await Future.wait([
      _loadContributors(forceRefresh: true),
      _loadSponsorsRoster(forceRefresh: true),
    ]);
  }

  static Future<List<_ContributorProfile>> _loadContributorsStatic({
    bool forceRefresh = false,
  }) async {
    try {
      if (!forceRefresh) {
        final cached = await _readCachedContributorsStatic();
        if (cached.isNotEmpty) {
          return await _buildContributors(
            cached,
            forceRosterRefresh: forceRefresh,
          );
        }
      }

      final uri = Uri.parse(
        'https://api.github.com/repos/sabbirba/preconnect/contributors',
      );
      final response = await _githubGet(uri);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return await _buildContributors(
          const <_ContributorProfile>[],
          forceRosterRefresh: forceRefresh,
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        return await _buildContributors(
          const <_ContributorProfile>[],
          forceRosterRefresh: forceRefresh,
        );
      }
      final contributors = await Future.wait(
        decoded.whereType<Map>().map((raw) async {
          final contributor = _ContributorProfile.fromGitHubContributor(
            raw.cast<String, dynamic>(),
          );
          return _enrichContributorIfNeeded(contributor);
        }),
      );
      final merged = await _buildContributors(
        contributors,
        forceRosterRefresh: forceRefresh,
      );
      final visibleContributors = merged
          .where((item) => !_isBotContributor(item))
          .toList();
      if (visibleContributors.isNotEmpty) {
        await AppPreferencesStore()
            .setJson(_contributorsCacheKey, <String, dynamic>{
              'ts': DateTime.now().millisecondsSinceEpoch,
              'items': contributors.map((item) => item.toJson()).toList(),
            });
      }
      return merged;
    } catch (_) {
      return _buildContributors(
        const <_ContributorProfile>[],
        forceRosterRefresh: forceRefresh,
      );
    }
  }

  static Future<List<_ContributorProfile>>
  _readCachedContributorsStatic() async {
    final raw = await AppPreferencesStore().getJsonMap(_contributorsCacheKey);
    if (raw == null) return const <_ContributorProfile>[];
    final items = raw['items'];
    if (items is! List || items.isEmpty) {
      return const <_ContributorProfile>[];
    }
    return items
        .whereType<Map>()
        .map((entry) => _ContributorProfile.fromJson(entry.cast()))
        .where((item) => item.name.isNotEmpty && item.avatarUrl.isNotEmpty)
        .where((item) => !_isBotContributor(item))
        .toList();
  }

  static const String _rosterCacheKey = 'devs_contributors_roster_v1';

  static List<_ContributorProfile>? _decodeRoster(dynamic decoded) {
    if (decoded is! List) return null;
    final roster = decoded
        .whereType<Map>()
        .map((raw) => _ContributorProfile.fromRemoteJson(raw.cast()))
        .where((item) => item.handle.isNotEmpty)
        .toList();
    return roster.isEmpty ? null : roster;
  }

  static Future<List<_ContributorProfile>> _loadRoster({
    bool forceRefresh = false,
  }) async {
    final roster = await CdnJsonCache.load<List<_ContributorProfile>>(
      url: _contributorsRosterUrl,
      cacheKey: _rosterCacheKey,
      decode: _decodeRoster,
      forceRefresh: forceRefresh,
    );
    return roster ?? const <_ContributorProfile>[];
  }

  static Future<List<_ContributorProfile>> _buildContributors(
    List<_ContributorProfile> items, {
    bool forceRosterRefresh = false,
  }) async {
    final roster = await _loadRoster(forceRefresh: forceRosterRefresh);
    final merged = <_ContributorProfile>[...roster, ...items];
    final enriched = await Future.wait(merged.map(_enrichContributorIfNeeded));
    final visible = enriched.where((item) => !_isBotContributor(item)).toList();
    return _orderContributors(_dedupeContributors(visible), roster);
  }

  static const String _enrichmentCacheKey = 'devs_enrichment_v1';
  static Map<String, _ContributorProfile>? _enrichmentCache;

  static Future<Map<String, _ContributorProfile>> _loadEnrichmentCache() async {
    final cache = _enrichmentCache;
    if (cache != null) return cache;
    final raw = await AppPreferencesStore().getJsonMap(_enrichmentCacheKey);
    final loaded = <String, _ContributorProfile>{};
    if (raw != null) {
      for (final entry in raw.entries) {
        final value = entry.value;
        if (value is Map) {
          loaded[entry.key] = _ContributorProfile.fromJson(value.cast());
        }
      }
    }
    _enrichmentCache = loaded;
    return loaded;
  }

  static Future<void> _saveEnrichmentCache(
    Map<String, _ContributorProfile> cache,
  ) async {
    await AppPreferencesStore().setJson(
      _enrichmentCacheKey,
      cache.map((key, value) => MapEntry(key, value.toJson())),
    );
  }

  static Future<_ContributorProfile> _enrichContributorIfNeeded(
    _ContributorProfile contributor,
  ) async {
    if (!_isGitHubBackedContributor(contributor)) {
      return contributor;
    }
    final handle = contributor.handle.trim();
    if (handle.isEmpty || handle.toLowerCase().endsWith('[bot]')) {
      return contributor;
    }

    final cache = await _loadEnrichmentCache();
    final cached = cache[contributor.key];
    if (cached != null) {
      return contributor.copyWith(
        name: cached.name,
        avatarUrl: cached.avatarUrl,
        url: cached.url,
      );
    }

    try {
      final uri = Uri.parse('https://api.github.com/users/$handle');
      final response = await _githubGet(uri);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return contributor;
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return contributor;
      final profile = decoded.cast<String, dynamic>();
      final resolvedName = '${profile['name'] ?? ''}'.trim();
      final resolvedAvatar = '${profile['avatar_url'] ?? ''}'.trim();
      final resolvedUrl = '${profile['html_url'] ?? ''}'.trim();
      final enriched = contributor.copyWith(
        name: resolvedName.isEmpty ? contributor.handle : resolvedName,
        avatarUrl: resolvedAvatar.isEmpty
            ? contributor.avatarUrl
            : resolvedAvatar,
        url: resolvedUrl.isEmpty ? contributor.url : resolvedUrl,
      );
      cache[contributor.key] = enriched;
      unawaited(_saveEnrichmentCache(cache));
      return enriched;
    } catch (_) {
      return contributor;
    }
  }

  static bool _isGitHubBackedContributor(_ContributorProfile contributor) {
    final linkLabel = contributor.linkLabel.trim().toLowerCase();
    final url = contributor.url.trim().toLowerCase();
    return linkLabel == 'github' || url.contains('github.com/');
  }

  static bool _isBotContributor(_ContributorProfile contributor) {
    final handle = contributor.handle.trim().toLowerCase();
    final url = contributor.url.trim().toLowerCase();
    return handle.isEmpty ||
        handle.endsWith('[bot]') ||
        url.contains('/apps/') ||
        url.contains('github-actions[bot]') ||
        url.contains('dependabot');
  }

  Future<void> _onHeaderSecretTap() async {
    if (_isOpeningSecret) return;
    _secretTapCount += 1;
    if (_secretTapCount < 25) return;
    _secretTapCount = 0;
    if (!mounted) return;

    _isOpeningSecret = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute(
          settings: const RouteSettings(
            name: '/secure_access',
            arguments: PreConnectRouteTokens.privateAccess,
          ),
          builder: (_) => const ApiTestPage(),
        ),
      );
    } finally {
      if (mounted) {
        _isOpeningSecret = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _subtitleFuture,
      builder: (context, snapshot) {
        final subtitle = snapshot.data ?? 'App Version';
        return AppPageScaffold(
          title: 'Devs & Support',
          subtitle: subtitle,
          icon: Icons.developer_mode_outlined,
          iconWidget: const PreConnectGitHubIcon(size: 24),
          onHeaderTap: _onHeaderSecretTap,

          actions: [
            IconButton(
              tooltip: 'Settings',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const SettingsPage(),
                    settings: const RouteSettings(name: '/settings'),
                  ),
                );
              },
              icon: const AppIcon(
                Icons.settings_outlined,
                color: AppPalette.primary,
              ),
            ),
          ],
          body: SelectionArea(
            child: AppRefreshList(
              onRefresh: _refreshContributors,
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
              children: [
                const _IntroCard(),
                const Gap(_sectionGap),
                _buildPeopleSection(),
                if (_sponsors.isNotEmpty) ...[
                  const Gap(_sectionGap),
                  _buildSponsoredSection(),
                ],
                const Gap(_sectionGap),
                _buildFundingSection(),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPeopleSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AppSectionTitle(title: 'People Behind It'),
        const Gap(8),
        if (_contributors.isEmpty && _contributorsLoading)
          const AppLoading()
        else
          _ContributorsGrid(contributors: _contributors),
      ],
    );
  }

  Widget _buildSponsoredSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AppSectionTitle(title: 'Sponsored'),
        const Gap(8),
        _SponsoredStrip(sponsors: _sponsors),
      ],
    );
  }

  Widget _buildFundingSection() {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [SupportersGrid(), Gap(_sectionGap), FundingSupportContent()],
    );
  }
}

const _contributorsCacheKey = 'devs_contributors_v3';
const double _sectionGap = 20;

class _IntroCard extends StatelessWidget {
  const _IntroCard();

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppPalette.textSecondary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Made by the BRACU Students.',
                style: TextStyle(
                  color: AppPalette.textPrimary(context),
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Gap(2),
              Text(
                'PreConnect is a 100% databaseless, student-run, open-source initiative dedicated to simplifying academic life at BRAC University. '
                'All data stays securely on your device. '
                'Everything from class schedules and seat status tracking to campus utilities is created and maintained by BRACU students, for students. '
                'If you have an idea, spot a bug, or want to help, we would love to hear from you on GitHub. '
                'You can open an issue, share suggestions, or submit a pull request.',
                style: TextStyle(color: textSecondary),
              ),
            ],
          ),
        ),
        const Gap(12),
        QuickAccessGrid(
          items: [
            QuickAccessItem(
              icon: Icons.code_rounded,
              iconWidget: const PreConnectGitHubIcon(size: 24),
              title: 'GitHub',
              subtitle: 'Repository',
              color: AppPalette.primary,
              onTap: () => openExternalUrl(kPreConnectRepositoryUrl),
            ),
            QuickAccessItem(
              icon: Icons.forum_outlined,
              iconWidget: const PreConnectDiscordIcon(
                size: 24,
                color: AppPalette.primary,
              ),
              title: 'Discord',
              subtitle: 'Community',
              color: AppPalette.primary,
              onTap: () => openExternalUrl(
                kPreConnectDiscordUrl,
                failureMessage: 'Unable to open Discord.',
              ),
            ),
            QuickAccessItem(
              icon: Icons.mail_outline_rounded,
              title: 'Email',
              subtitle: 'Support',
              color: AppPalette.primary,
              onTap: () => openMailComposer(
                kPreConnectEmail,
                failureMessage: 'Unable to open email client.',
              ),
            ),
            QuickAccessItem(
              icon: Icons.api_rounded,
              title: 'Swagger',
              subtitle: 'API Docs',
              color: AppPalette.primary,
              onTap: () => openExternalUrl(
                ApiConfig.realtimeApiBase,
                failureMessage: 'Unable to open api.preconnect.app.',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ContributorsGrid extends StatelessWidget {
  const _ContributorsGrid({required this.contributors});

  final List<_ContributorProfile> contributors;

  @override
  Widget build(BuildContext context) {
    return PeopleGrid(
      tiles: [
        for (final contributor in contributors)
          (
            avatar: (size) => _ContributorAvatar(
              name: contributor.name,
              url: contributor.avatarUrl,
              size: size,
            ),
            name: displayTitle(contributor.name),
            detail: contributor.role,
            onTap: () => openExternalUrl(contributor.url),
          ),
      ],
    );
  }
}

class _SponsoredStrip extends StatelessWidget {
  const _SponsoredStrip({required this.sponsors});

  final List<_SponsorEntry> sponsors;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        itemCount: sponsors.length,
        separatorBuilder: (_, _) => const Gap(10),
        itemBuilder: (context, i) {
          final sponsor = sponsors[i];
          return _SponsoredTile(
            title: sponsor.title,
            subtitle: sponsor.subtitle,
            iconWidget: sponsor.iconUrl.isEmpty
                ? const AppIcon(
                    Icons.favorite_rounded,
                    size: 22,
                    color: AppPalette.primary,
                  )
                : ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: CachedImage(
                      url: sponsor.iconUrl,
                      width: 22,
                      height: 22,
                      fit: BoxFit.cover,
                      error: const AppIcon(
                        Icons.favorite_rounded,
                        size: 22,
                        color: AppPalette.primary,
                      ),
                    ),
                  ),
            url: sponsor.url,
          );
        },
      ),
    );
  }
}

class _SponsoredTile extends StatelessWidget {
  const _SponsoredTile({
    required this.title,
    required this.subtitle,
    required this.iconWidget,
    this.url,
  });

  final String title;
  final String subtitle;
  final Widget iconWidget;
  final String? url;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 240,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: url == null ? null : () => openExternalUrl(url!),
        child: AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              iconWidget,
              const Gap(12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.textPrimary(context),
                      ),
                    ),
                    const Gap(2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppPalette.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

List<_ContributorProfile> _dedupeContributors(List<_ContributorProfile> items) {
  final seen = <String>{};
  final output = <_ContributorProfile>[];
  for (final item in items) {
    if (seen.add(item.identity)) output.add(item);
  }
  return output;
}

List<_ContributorProfile> _orderContributors(
  List<_ContributorProfile> items,
  List<_ContributorProfile> roster,
) {
  final rosterOrder = <String, int>{
    for (var i = 0; i < roster.length; i++) roster[i].key: i,
  };
  final indexed = items.asMap().entries.toList();
  indexed.sort((a, b) {
    final aRank = rosterOrder[a.value.key] ?? (rosterOrder.length + a.key);
    final bRank = rosterOrder[b.value.key] ?? (rosterOrder.length + b.key);
    return aRank.compareTo(bRank);
  });
  return indexed.map((entry) => entry.value).toList();
}

class _ContributorAvatar extends StatelessWidget {
  const _ContributorAvatar({
    required this.name,
    required this.url,
    required this.size,
  });

  final String name;
  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isEmpty ? '' : name.trim()[0].toUpperCase();
    final fallback = ColoredBox(
      color: AppPalette.primary.withValues(alpha: 0.15),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            fontSize: size * 0.4,
            fontWeight: FontWeight.w700,
            color: AppPalette.primary,
          ),
        ),
      ),
    );
    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: CachedImage(
          url: url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          placeholder: fallback,
          error: fallback,
        ),
      ),
    );
  }
}

class _SponsorEntry {
  const _SponsorEntry({
    required this.title,
    required this.subtitle,
    required this.iconUrl,
    required this.url,
  });

  final String title;
  final String subtitle;
  final String iconUrl;
  final String url;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    'subtitle': subtitle,
    'iconUrl': iconUrl,
    'url': url,
  };

  factory _SponsorEntry.fromJson(Map<String, dynamic> json) {
    return _SponsorEntry(
      title: '${json['title'] ?? ''}'.trim(),
      subtitle: '${json['subtitle'] ?? ''}'.trim(),
      iconUrl: '${json['iconUrl'] ?? ''}'.trim(),
      url: '${json['url'] ?? ''}'.trim(),
    );
  }
}

List<_SponsorEntry>? _decodeSponsorsRoster(dynamic decoded) {
  if (decoded is! List) return null;
  final sponsors = decoded
      .whereType<Map>()
      .map((raw) => _SponsorEntry.fromJson(raw.cast()))
      .where((item) => item.title.isNotEmpty && item.url.isNotEmpty)
      .toList();
  return sponsors.isEmpty ? null : sponsors;
}

Future<List<_SponsorEntry>> _loadSponsorsRoster({
  bool forceRefresh = false,
}) async {
  final sponsors = await CdnJsonCache.load<List<_SponsorEntry>>(
    url: _sponsorsRosterUrl,
    cacheKey: _sponsorsCacheKey,
    decode: _decodeSponsorsRoster,
    forceRefresh: forceRefresh,
  );
  return sponsors ?? const <_SponsorEntry>[];
}

class _ContributorProfile {
  const _ContributorProfile({
    required this.handle,
    required this.name,
    required this.role,
    required this.avatarUrl,
    required this.linkLabel,
    required this.url,
  });

  const _ContributorProfile.github({
    required this.handle,
    required this.role,
    String? name,
    String? avatarUrl,
    String? url,
  }) : name = name ?? handle,
       avatarUrl = avatarUrl ?? 'https://github.com/$handle.png',
       linkLabel = 'GitHub',
       url = url ?? 'https://github.com/$handle';

  final String handle;
  final String name;
  final String role;
  final String avatarUrl;
  final String linkLabel;
  final String url;

  _ContributorProfile copyWith({
    String? handle,
    String? name,
    String? role,
    String? avatarUrl,
    String? linkLabel,
    String? url,
  }) {
    return _ContributorProfile(
      handle: handle ?? this.handle,
      name: name ?? this.name,
      role: role ?? this.role,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      linkLabel: linkLabel ?? this.linkLabel,
      url: url ?? this.url,
    );
  }

  String get key => handle.trim().toLowerCase();

  Map<String, dynamic> toJson() => <String, dynamic>{
    'handle': handle,
    'name': name,
    'role': role,
    'avatarUrl': avatarUrl,
    'linkLabel': linkLabel,
    'url': url,
  };

  factory _ContributorProfile.fromJson(Map<String, dynamic> json) {
    final linkLabel = '${json['linkLabel'] ?? ''}'.trim();
    return _ContributorProfile(
      handle: '${json['handle'] ?? ''}'.trim(),
      name: '${json['name'] ?? ''}'.trim(),
      role: '${json['role'] ?? ''}'.trim(),
      avatarUrl: '${json['avatarUrl'] ?? ''}'.trim(),
      linkLabel: linkLabel.isEmpty ? 'GitHub' : linkLabel,
      url: '${json['url'] ?? ''}'.trim(),
    );
  }

  factory _ContributorProfile.fromRemoteJson(Map<String, dynamic> json) {
    final handle = '${json['handle'] ?? ''}'.trim();
    final linkLabel = '${json['linkLabel'] ?? ''}'.trim();
    final name = '${json['name'] ?? ''}'.trim();
    final avatarUrl = '${json['avatarUrl'] ?? ''}'.trim();
    final url = '${json['url'] ?? ''}'.trim();
    return _ContributorProfile(
      handle: handle,
      name: name.isEmpty ? handle : name,
      role: '${json['role'] ?? ''}'.trim(),
      avatarUrl: avatarUrl.isEmpty
          ? 'https://github.com/$handle.png'
          : avatarUrl,
      linkLabel: linkLabel.isEmpty ? 'GitHub' : linkLabel,
      url: url.isEmpty ? 'https://github.com/$handle' : url,
    );
  }

  factory _ContributorProfile.fromGitHubContributor(Map<String, dynamic> json) {
    final login = '${json['login'] ?? ''}'.trim();
    return _ContributorProfile.github(
      handle: login,
      name: login,
      role: 'Contributor',
      avatarUrl: '${json['avatar_url'] ?? ''}'.trim(),
      url: '${json['html_url'] ?? ''}'.trim(),
    );
  }

  String get identity {
    final normalizedUrl = url.trim().toLowerCase().replaceFirst(
      RegExp(r'/$'),
      '',
    );
    return normalizedUrl.isEmpty ? key : normalizedUrl;
  }
}

Future<http.Response> _githubGet(Uri uri) {
  return ApiClient().publicGet(
    uri.toString(),
    headers: {
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      if (_githubToken.isNotEmpty) 'Authorization': 'Bearer $_githubToken',
    },
    acceptedStatusCodes: const <int>{200},
    cacheDuration: const Duration(minutes: 1),
  );
}
