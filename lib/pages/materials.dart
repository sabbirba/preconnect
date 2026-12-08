import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/api/materials.dart';
import 'package:preconnect/model/materials.dart';
import 'package:preconnect/pages/home_tab.dart';
import 'package:preconnect/pages/shared_materials.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/api/chat.dart';
import 'package:url_launcher/url_launcher.dart';

class MaterialsPage extends StatefulWidget {
  const MaterialsPage({super.key});

  @override
  State<MaterialsPage> createState() => _MaterialsPageState();
}

class _MaterialsPageState extends State<MaterialsPage> {
  final MaterialsService _service = MaterialsService();
  final TextEditingController _searchController = TextEditingController();

  String? _selectedSource;
  MaterialCollection? _selectedCollection;
  MaterialSources? _sources;
  List<MaterialCollection>? _collections;
  MaterialDetail? _detail;
  Object? _error;
  bool _loading = true;
  bool _isRefreshing = false;
  final Set<String> _expandedCategories = <String>{};
  List<({String source, MaterialCollection course})> _courses = const [];
  bool _openedDirect = false;

  @override
  void initState() {
    super.initState();
    HomeTabRegistry.registerBackHandler(HomeTab.materials, _handleBack);
    _searchController.addListener(_onSearchChanged);
    _sources = _service.getCachedSourcesSync();
    _loading = _sources == null;
    final cachedSources = _sources;
    if (cachedSources != null) {
      _setCourses({
        for (final source in cachedSources.all)
          source: _service.getCachedCollectionsSync(source) ?? const [],
      });
    }
    unawaited(_loadSources(forceRefresh: _sources != null));
  }

  @override
  void dispose() {
    HomeTabRegistry.unregisterBackHandler(HomeTab.materials, _handleBack);
    _searchController
      ..removeListener(_onSearchChanged)
      ..dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  bool _handleBack() {
    if (_selectedCollection != null) {
      _searchController.clear();
      setState(() {
        if (_openedDirect) {
          _openedDirect = false;
          _selectedSource = null;
          _collections = null;
        }
        _selectedCollection = null;
        _detail = null;
        _error = null;
        _loading = false;
        _isRefreshing = false;
        _expandedCategories.clear();
      });
      return true;
    }
    if (_selectedSource != null) {
      _searchController.clear();
      setState(() {
        _selectedSource = null;
        _collections = null;
        _error = null;
        _loading = false;
        _isRefreshing = false;
      });
      return true;
    }
    return false;
  }

  Future<void> _loadSources({bool forceRefresh = false}) async {
    if (_sources == null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final sources = await _service.loadSources(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _sources = sources;
        _loading = false;
        _error = null;
      });
      unawaited(_loadCourses(sources, forceRefresh: forceRefresh));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (_sources == null) _error = error;
        _loading = false;
      });
    }
  }

  void _setCourses(Map<String, List<MaterialCollection>> bySource) {
    final seen = <String>{};
    final order = <String, int>{};
    final courses = <({String source, MaterialCollection course})>[];
    for (final entry in bySource.entries) {
      order[entry.key] = order.length;
      for (final course in entry.value) {
        if (seen.add('${entry.key}\n${course.code.toUpperCase()}')) {
          courses.add((source: entry.key, course: course));
        }
      }
    }
    courses.sort((a, b) {
      final byCode = a.course.code.compareTo(b.course.code);
      return byCode != 0
          ? byCode
          : order[a.source]!.compareTo(order[b.source]!);
    });
    _courses = courses;
  }

  Future<void> _loadCourses(
    MaterialSources sources, {
    bool forceRefresh = false,
  }) async {
    final names = sources.all;
    final lists = await Future.wait(
      names.map(
        (source) => _service
            .loadCollections(source, forceRefresh: forceRefresh)
            .catchError(
              (Object _) =>
                  _service.getCachedCollectionsSync(source) ??
                  const <MaterialCollection>[],
            ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _setCourses({
        for (var index = 0; index < names.length; index++)
          names[index]: lists[index],
      });
    });
  }

  void _openCourse(String source, MaterialCollection course) {
    FocusScope.of(context).unfocus();
    _selectedSource = source;
    _collections = _service.getCachedCollectionsSync(source);
    _openedDirect = true;
    unawaited(_selectCollection(course));
  }

  Future<void> _selectSource(String source, {bool forceRefresh = false}) async {
    final cached = forceRefresh
        ? null
        : _service.getCachedCollectionsSync(source);
    if (!forceRefresh || _collections == null) {
      setState(() {
        _openedDirect = false;
        _selectedSource = source;
        _selectedCollection = null;
        _collections = cached;
        _detail = null;
        _loading = cached == null;
        _error = null;
        _searchController.clear();
        _expandedCategories.clear();
      });
    }
    if (cached != null) {
      unawaited(_selectSource(source, forceRefresh: true));
      return;
    }
    try {
      final collections = await _service.loadCollections(
        source,
        forceRefresh: forceRefresh,
      );
      if (!mounted || _selectedSource != source) return;
      setState(() {
        _collections = collections;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || _selectedSource != source) return;
      setState(() {
        if (_collections == null) _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _selectCollection(
    MaterialCollection collection, {
    bool forceRefresh = false,
  }) async {
    final cached = forceRefresh
        ? null
        : _service.getCachedDetailSync(
            collection.code,
            source: _selectedSource ?? '',
          );
    if (!forceRefresh || _detail == null) {
      setState(() {
        _selectedCollection = collection;
        _detail = cached;
        _loading = cached == null;
        _error = null;
        _searchController.clear();
        _expandedCategories.clear();
      });
    }
    if (cached != null) {
      unawaited(_selectCollection(collection, forceRefresh: true));
      return;
    }
    try {
      final detail = await _service.loadDetail(
        collection.code,
        source: _selectedSource ?? '',
        forceRefresh: forceRefresh,
      );
      if (!mounted || _selectedCollection?.code != collection.code) return;
      setState(() {
        _detail = detail;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || _selectedCollection?.code != collection.code) return;
      setState(() {
        if (_detail == null) _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _refresh() async {
    if (_isRefreshing) return;
    setState(() {
      _isRefreshing = true;
    });
    try {
      final collection = _selectedCollection;
      if (collection != null) {
        await _selectCollection(collection, forceRefresh: true);
        return;
      }
      final source = _selectedSource;
      if (source != null) {
        await _selectSource(source, forceRefresh: true);
        return;
      }
      await _loadSources(forceRefresh: true);
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
      }
    }
  }

  String _sourceUrl(String source) {
    final trimmed = source.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    return 'https://github.com/$trimmed';
  }

  List<String> get _filteredSources {
    final query = _searchController.text.trim().toLowerCase();
    final sources = _sources?.all ?? const <String>[];
    if (query.isEmpty) return sources;
    return sources
        .where((s) => s.toLowerCase().contains(query))
        .toList(growable: false);
  }

  List<({String source, MaterialCollection course})> get _filteredCourses {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return _courses;
    final compact = query.replaceAll(RegExp(r'\s+'), '');
    return _courses
        .where(
          (item) =>
              item.course.code.toLowerCase().contains(compact) ||
              item.course.title.toLowerCase().contains(query) ||
              item.source.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  List<MaterialCollection> get _filteredCollections {
    final query = _searchController.text.trim().toLowerCase();
    final collections = _collections ?? const <MaterialCollection>[];
    if (query.isEmpty) return collections;
    return collections
        .where(
          (item) =>
              item.code.toLowerCase().contains(query) ||
              item.title.toLowerCase().contains(query) ||
              item.sources.any((s) => s.toLowerCase().contains(query)),
        )
        .toList(growable: false);
  }

  List<MaterialCategory> get _filteredCategories {
    final query = _searchController.text.trim().toLowerCase();
    final categories = _detail?.categories ?? const <MaterialCategory>[];
    if (query.isEmpty) return categories;
    return categories
        .map((category) {
          final categoryMatches = category.name.toLowerCase().contains(query);
          final files = categoryMatches
              ? category.files
              : category.files
                    .where(
                      (file) =>
                          file.name.toLowerCase().contains(query) ||
                          file.path.toLowerCase().contains(query) ||
                          file.source.toLowerCase().contains(query),
                    )
                    .toList(growable: false);
          return MaterialCategory(name: category.name, files: files);
        })
        .where((category) => category.files.isNotEmpty)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final selectedCol = _selectedCollection;
    final selectedSrc = _selectedSource;
    final searching = _searchController.text.trim().isNotEmpty;
    final String title;
    final String subtitle;
    if (selectedCol != null) {
      title = selectedCol.code;
      subtitle = selectedSrc ?? 'Course Materials';
    } else if (selectedSrc != null) {
      title = selectedSrc;
      subtitle = 'Course Materials';
    } else {
      title = 'Sources';
      subtitle = 'Course Materials';
    }
    return AppBackScope(
      canGoBack: true,
      onBack: () {
        if (!_handleBack()) HomeTabRegistry.setActive(HomeTab.dashboard);
      },
      child: AppPageScaffold(
        title: title,
        subtitle: subtitle,
        icon: Icons.folder_copy_outlined,
        showBack: true,
        actions: [
          if (selectedSrc != null &&
              !(_sources?.links.contains(selectedSrc) ?? false))
            IconButton(
              tooltip: 'Source',
              onPressed: () {
                final sourceLink = _sourceUrl(
                  selectedCol?.sources.firstOrNull ?? selectedSrc,
                );
                if (sourceLink.isNotEmpty) {
                  openExternalUrl(
                    context,
                    sourceLink,
                    failureMessage: 'Unable to open source.',
                  );
                }
              },
              icon: const PreConnectGitHubIcon(
                size: HeaderActionButton.iconSize,
                color: AppPalette.primary,
              ),
            ),
          AppRefreshButton(
            onPressed: _refresh,
            isLoading: _loading || _isRefreshing,
          ),
        ],
        body: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            children: [
              AppSearchField(controller: _searchController),
              const Gap(12),
              _buildBody(),
              if (selectedSrc == null && !searching)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: _MaterialsSubmissionCard(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Expanded(child: AppLoading());
    }
    if (_error != null) {
      return Expanded(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Unable to load files. Please try again.'),
              const Gap(16),
              AppActionButton(label: 'Retry', onPressed: _refresh),
            ],
          ),
        ),
      );
    }
    if (_selectedSource == null) {
      final sources = _filteredSources;
      final courses = _filteredCourses;
      final chevron = Icon(
        Icons.chevron_right_rounded,
        color: AppPalette.textSecondary(context),
      );
      return _buildCardList<Widget>(
        emptyMessage: 'No sources or courses found.',
        items: [
          if (_searchController.text.trim().isEmpty &&
              ChatService.instance.settings.value.materialsEnabled)
            AppActionCard(
              title: 'From Classmates',
              subtitle: 'Shared in your course and section chats',
              leadingIcon: Icons.groups_outlined,
              trailing: chevron,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SharedMaterialsPage(),
                ),
              ),
            ),
          for (final source in sources)
            AppActionCard(
              title: source,
              leadingIcon: Icons.source_outlined,
              trailing: chevron,
              onTap: () => _selectSource(source),
            ),
          if (courses.isNotEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: AppSectionTitle(title: 'Courses'),
            ),
          for (final item in courses)
            AppActionCard(
              title: item.course.code,
              subtitle: [
                if (item.course.title.toUpperCase() != item.course.code)
                  item.course.title,
                item.source,
              ].join(' · '),
              leadingIcon: Icons.folder_outlined,
              trailing: chevron,
              onTap: () => _openCourse(item.source, item.course),
            ),
        ],
        builder: (widget) => widget,
      );
    }
    if (_selectedCollection == null) {
      final collections = _filteredCollections;
      return _buildCardList(
        emptyMessage: 'No materials found.',
        items: collections,
        builder: (collection) => AppActionCard(
          title: collection.code,
          subtitle: collection.title.toUpperCase() == collection.code
              ? null
              : collection.title,
          leadingIcon: Icons.folder_outlined,
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: AppPalette.textSecondary(context),
          ),
          onTap: () => _selectCollection(collection),
        ),
      );
    }
    final categories = _filteredCategories;
    return Expanded(
      child: categories.isEmpty
          ? buildRefreshEmptyState(
              onRefresh: _refresh,
              message: 'No file found.',
              topSpacing: 40,
            )
          : AppRefreshList(
              onRefresh: _refresh,
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                ...categories
                    .where(
                      (category) => _flatCategories.contains(category.name),
                    )
                    .expand((category) => category.files)
                    .map(_buildFileCard),
                ...categories
                    .where(
                      (category) => !_flatCategories.contains(category.name),
                    )
                    .map(_buildCategoryTile),
              ],
            ),
    );
  }

  Widget _buildCardList<T>({
    required String emptyMessage,
    required List<T> items,
    required Widget Function(T item) builder,
  }) {
    return Expanded(
      child: items.isEmpty
          ? buildRefreshEmptyState(
              onRefresh: _refresh,
              message: emptyMessage,
              topSpacing: 40,
            )
          : AppRefreshList(
              onRefresh: _refresh,
              padding: const EdgeInsets.only(bottom: 24),
              children: items
                  .map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: builder(item),
                    ),
                  )
                  .toList(growable: false),
            ),
    );
  }

  Widget _buildCategoryTile(MaterialCategory category) {
    final isExpanded =
        _searchController.text.trim().isNotEmpty ||
        _expandedCategories.contains(category.name);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() {
                if (!_expandedCategories.add(category.name)) {
                  _expandedCategories.remove(category.name);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      category.name,
                      style: TextStyle(
                        color: AppPalette.textPrimary(context),
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.expand_more_rounded,
                      color: AppPalette.textSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: isExpanded
                ? Column(
                    children: [
                      const Gap(4),
                      ...category.files.map(_buildFileCard),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildFileCard(MaterialFile file) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppActionCard(
        title: file.name,
        leadingIcon: _fileIcon(file.path),
        trailing: Icon(
          Icons.open_in_new_rounded,
          size: 19,
          color: AppPalette.textSecondary(context),
        ),
        onTap: () => launchUrl(
          Uri.parse(file.url),
          mode: LaunchMode.externalApplication,
          webOnlyWindowName: '_blank',
        ),
      ),
    );
  }
}

const _flatCategories = {'Videos', 'Drive', 'Links', 'Materials'};

IconData _fileIcon(String path) {
  final extension = path.split('.').last.toLowerCase();
  return switch (extension) {
    'pdf' => Icons.picture_as_pdf_outlined,
    'ppt' || 'pptx' => Icons.slideshow_outlined,
    'xls' || 'xlsx' || 'csv' => Icons.table_chart_outlined,
    'doc' || 'docx' || 'gdoc' => Icons.description_outlined,
    'md' || 'txt' || 'typ' => Icons.article_outlined,
    'java' ||
    'py' ||
    'dart' ||
    'js' ||
    'ts' ||
    'c' ||
    'cpp' ||
    'h' ||
    'html' ||
    'css' ||
    'gradle' => Icons.code_rounded,
    'ipynb' => Icons.developer_board_outlined,
    'json' ||
    'xml' ||
    'yaml' ||
    'yml' ||
    'sql' ||
    'db' => Icons.data_object_outlined,
    'png' ||
    'jpg' ||
    'jpeg' ||
    'gif' ||
    'webp' ||
    'svg' => Icons.image_outlined,
    'mp3' || 'wav' || 'aac' || 'm4a' || 'flac' => Icons.audio_file_outlined,
    'mp4' || 'mov' || 'avi' || 'mkv' || 'webm' => Icons.video_file_outlined,
    'ttf' ||
    'ttc' ||
    'otf' ||
    'woff' ||
    'woff2' => Icons.font_download_outlined,
    'excalidraw' => Icons.draw_outlined,
    'zip' || '7z' || 'rar' || 'tar' || 'gz' || 'bz2' => Icons.archive_outlined,
    'apk' => Icons.android_rounded,
    'gitignore' || 'gitkeep' || 'ini' => Icons.settings_outlined,
    'epub' || 'mobi' => Icons.menu_book_outlined,
    'youtube' => Icons.smart_display_outlined,
    'drive' => Icons.add_to_drive_outlined,
    'link' => Icons.link_rounded,
    _ => Icons.insert_drive_file_outlined,
  };
}

class _MaterialsSubmissionCard extends StatelessWidget {
  const _MaterialsSubmissionCard();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = AppPalette.textSecondary(
      context,
    ).withValues(alpha: isDark ? 0.22 : 0.16);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Help fellow students by submitting yours.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppPalette.textSecondary(context),
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18)),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ActionBannerCard(
                    centered: true,
                    showBorder: false,
                    showTrailingIcon: false,
                    iconWidget: const PreConnectGitHubIcon(size: 22),
                    title: 'Submit',
                    subtitle: 'Via GitHub',
                    onTap: () => openExternalUrl(
                      context,
                      kPreConnectMaterialsIssueUrl,
                      failureMessage: 'Unable to open GitHub Issues.',
                    ),
                  ),
                ),
                Container(width: 1, color: borderColor),
                Expanded(
                  child: ActionBannerCard(
                    centered: true,
                    showBorder: false,
                    showTrailingIcon: false,
                    iconWidget: const Icon(
                      Icons.mail_outline_rounded,
                      size: 22,
                      color: AppPalette.primary,
                    ),
                    title: 'Send',
                    subtitle: 'Via Email',
                    onTap: () => openMailComposer(
                      context,
                      kPreConnectEmail,
                      subject: 'Course Materials Submission',
                      failureMessage: 'Unable to open email client.',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
