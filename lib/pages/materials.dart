import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/api/materials.dart';
import 'package:preconnect/model/materials.dart';
import 'package:preconnect/pages/home_tab.dart';
import 'package:preconnect/pages/shared_materials.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/api/chat.dart';
import 'package:preconnect/tools/file_open.dart';
import 'package:preconnect/tools/material_downloads.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:url_launcher/url_launcher.dart';
import 'package:preconnect/tools/drafts.dart';
import 'package:preconnect/tools/last_screen.dart';

class MaterialsPage extends StatefulWidget {
  const MaterialsPage({super.key});

  @override
  State<MaterialsPage> createState() => _MaterialsPageState();
}

class _MaterialsPageState extends State<MaterialsPage> {
  final MaterialsService _service = MaterialsService();
  final MaterialDownloads _downloads = MaterialDownloads.instance;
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
  bool _showDownloads = false;
  final Map<String, int> _visible = {};
  final Set<String> _downloadingFolders = <String>{};

  @override
  void initState() {
    super.initState();
    HomeTabRegistry.registerBackHandler(
      HomeTab.materials,
      _handleBack,
      nested: () =>
          _showDownloads ||
          _selectedCollection != null ||
          _selectedSource != null,
    );
    _searchController.addListener(_onQueryChanged);
    _downloads.addListener(_onSearchChanged);
    unawaited(_downloads.load());
    _sources = _service.getCachedSourcesSync();
    _loading = _sources == null;
    final cachedSources = _sources;
    if (cachedSources != null) {
      _setCourses({
        for (final source in cachedSources.all)
          source: _service.getCachedCollectionsSync(source) ?? const [],
      });
    }
    _reopenLast();
    unawaited(_loadSources(forceRefresh: _sources != null));
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    Drafts.instance.writeList('files.open', [
      _showDownloads,
      _selectedSource,
      _selectedCollection?.code,
      _openedDirect,
      _expandedCategories.toList(),
    ]);
  }

  void _reopenLast() {
    final search = Drafts.instance.read('files.search');
    if (Drafts.instance.readList('files.open') case [
      final bool downloads,
      final String? source,
      final String? code,
      final bool direct,
      final List<dynamic> folders,
    ]) {
      if (source != null) {
        final collections = _service.getCachedCollectionsSync(source);
        final course = collections
            ?.where((course) => course.code == code)
            .firstOrNull;
        if (course == null) {
          unawaited(_selectSource(source));
        } else {
          _selectedSource = source;
          _collections = collections;
          _openedDirect = direct;
          unawaited(_selectCollection(course));
        }
      }
      _showDownloads = !kIsWeb && downloads;
      _expandedCategories.addAll(folders.cast<String>());
    }
    _searchController.text = search;
  }

  @override
  void dispose() {
    HomeTabRegistry.unregisterBackHandler(HomeTab.materials, _handleBack);
    _downloads.removeListener(_onSearchChanged);
    _searchController
      ..removeListener(_onQueryChanged)
      ..dispose();
    super.dispose();
  }

  void _onQueryChanged() {
    Drafts.instance.write('files.search', _searchController.text);
    _visible.clear();
    _onSearchChanged();
  }

  List<T> _page<T>(String key, List<T> items) =>
      items.take(_visible[key] ?? kShowMoreStep).toList(growable: false);

  List<Widget> _stepButtons(String key, int total) {
    if (total <= kShowMoreStep) return const [];
    return [
      buildStepButtons(
        shown: math.min(_visible[key] ?? kShowMoreStep, total),
        total: total,
        initial: kShowMoreStep,
        onChanged: (count) => setState(() => _visible[key] = count),
      ),
    ];
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  bool _handleBack() {
    if (_showDownloads) {
      _searchController.clear();
      setState(() {
        _showDownloads = false;
        _expandedCategories.clear();
      });
      return true;
    }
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
        if (_selectedSource == null) _loading = false;
        _error = null;
      });
      unawaited(_loadCourses(sources, forceRefresh: forceRefresh));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (_sources == null) _error = error;
        if (_selectedSource == null) _loading = false;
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

  static const _pinnedSources = ['youtube', 'braculeaks'];

  static List<String> _pinned(List<String> sources) {
    int rank(String source) {
      final index = _pinnedSources.indexOf(source.toLowerCase());
      return index < 0 ? _pinnedSources.length : index;
    }

    final indexed = sources.indexed.toList()
      ..sort((a, b) {
        final byRank = rank(a.$2).compareTo(rank(b.$2));
        return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
      });
    return [for (final entry in indexed) entry.$2];
  }

  List<String> get _filteredSources {
    final query = _searchController.text.trim().toLowerCase();
    final sources = _pinned(_sources?.all ?? const <String>[]);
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
    final String title;
    final String subtitle;
    if (_showDownloads) {
      title = 'Downloaded';
      subtitle = 'Course Materials';
    } else if (selectedCol != null) {
      title = selectedCol.code;
      subtitle = selectedSrc ?? 'Course Materials';
    } else if (selectedSrc != null) {
      title = selectedSrc;
      subtitle = 'Course Materials';
    } else {
      title = 'Materials';
      subtitle = 'Sources';
    }
    return AppBackScope(
      canGoBack: true,
      onBack: () {
        if (!_handleBack()) HomeTabRegistry.setActive(HomeTab.dashboard);
      },
      child: AppPageScaffold(
        title: title,
        subtitle: subtitle,
        pullToRefresh: true,
        showBack: true,
        actions: [
          if (!kIsWeb && !_showDownloads && selectedSrc == null)
            IconButton(
              tooltip: 'Downloaded',
              onPressed: _openDownloads,
              icon: AppIcon(
                _downloads.items.isEmpty
                    ? Icons.download_for_offline_outlined
                    : Icons.download_for_offline_rounded,
                size: HeaderActionButton.iconSize,
                color: AppPalette.primary,
              ),
            ),
          if (!_showDownloads &&
              selectedSrc != null &&
              !(_sources?.links.contains(selectedSrc) ?? false))
            IconButton(
              tooltip: 'Source',
              onPressed: () {
                final sourceLink = _sourceUrl(
                  selectedCol?.sources.firstOrNull ?? selectedSrc,
                );
                if (sourceLink.isNotEmpty) {
                  openExternalUrl(
                    sourceLink,
                    failureMessage: 'Could not open the source.',
                  );
                }
              },
              icon: const PreConnectGitHubIcon(
                size: HeaderActionButton.iconSize,
                color: AppPalette.primary,
              ),
            ),
          if (_showDownloads && _downloads.items.isNotEmpty)
            IconButton(
              tooltip: 'Delete All',
              onPressed: _confirmDeleteAll,
              icon: const AppIcon(
                Icons.delete_sweep_outlined,
                size: HeaderActionButton.iconSize,
                color: AppPalette.primary,
              ),
            ),
          AppRefreshButton(
            onPressed: _showDownloads ? _reloadDownloads : _refresh,
            isLoading: _showDownloads
                ? _isRefreshing
                : _loading || _isRefreshing,
          ),
        ],
        body: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: Column(
            children: [
              AppSearchField(controller: _searchController),
              const Gap(12),
              _buildBody(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_showDownloads) return _buildDownloads();
    if (_loading) {
      return const Expanded(child: AppLoading());
    }
    if (_error != null) {
      return Expanded(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Could not load files. Try again.'),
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
      return _buildCardList<Widget>(
        emptyMessage: 'No sources or courses found.',
        items: [
          if (_searchController.text.trim().isEmpty &&
              ChatService.instance.settings.value.materialsEnabled)
            ActionBannerCard(
              title: 'From Classmates',
              icon: Icons.people_outline_rounded,
              onTap: () => LastScreen.open<void>(
                context,
                'materials',
                const SharedMaterialsPage(),
              ),
            ),
          for (final source in _page('sources', sources))
            ActionBannerCard(
              title: source,
              icon: source.toLowerCase() == 'youtube'
                  ? Icons.smart_display_outlined
                  : Icons.source_outlined,
              onTap: () => _selectSource(source),
            ),
          ..._stepButtons('sources', sources.length),
          if (courses.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: AppSectionTitle(title: 'Courses'),
            ),
          for (final item in _page('courses', courses))
            ActionBannerCard(
              title: item.course.code,
              subtitle: [
                if (item.course.title.toUpperCase() != item.course.code)
                  item.course.title,
                item.source,
              ].join(' • '),
              icon: Icons.folder_outlined,
              onTap: () => _openCourse(item.source, item.course),
            ),
          ..._stepButtons('courses', courses.length),
          if (_searchController.text.trim().isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: _MaterialsSubmissionCard(),
            ),
        ],
        builder: (widget) => widget,
      );
    }
    if (_selectedCollection == null) {
      final collections = _filteredCollections;
      return _buildCardList<Widget>(
        emptyMessage: 'No materials found.',
        items: [
          for (final collection in collections)
            ActionBannerCard(
              title: collection.code,
              subtitle: collection.title.toUpperCase() == collection.code
                  ? null
                  : collection.title,
              icon: Icons.folder_outlined,
              onTap: () => _selectCollection(collection),
            ),
        ],
        builder: (widget) => widget,
      );
    }
    final categories = _filteredCategories;
    final entries = <Widget>[
      ...categories
          .where((category) => _flatCategories.contains(category.name))
          .expand((category) => category.files)
          .map(_buildFileCard),
      ...categories
          .where((category) => !_flatCategories.contains(category.name))
          .map(_buildCategoryTile),
    ];
    return Expanded(
      child: categories.isEmpty
          ? buildRefreshEmptyState(
              onRefresh: _refresh,
              message: 'No files found.',
              topSpacing: 40,
            )
          : AppRefreshList(
              onRefresh: _refresh,
              padding: const EdgeInsets.only(bottom: 6),
              children: entries,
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
              padding: const EdgeInsets.only(bottom: 6),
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

  Widget _buildCategoryTile(
    MaterialCategory category, {
    String? id,
    String? subtitle,
  }) {
    final key = id ?? category.name;
    final isExpanded =
        _searchController.text.trim().isNotEmpty ||
        _expandedCategories.contains(key);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() {
                if (!_expandedCategories.add(key)) {
                  _expandedCategories.remove(key);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          category.name,
                          style: TextStyle(
                            color: AppPalette.textPrimary(context),
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle,
                            style: TextStyle(
                              color: AppPalette.textSecondary(context),
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  _folderTrailing(category),
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: AppIcon(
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

  Widget _buildFileCard(MaterialFile file, {String? subtitle}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppSwipeDelete(
        key: ValueKey('file-${file.url}'),
        enabled: _downloads.isDownloaded(file),
        radius: 14,
        onDelete: () => _confirmDelete(file),
        child: AppHoldMenu(
          items: (context) => _fileMenu(context, file),
          child: ActionBannerCard(
            title: file.name,
            subtitle: subtitle,
            icon: _fileIcon(file.path),
            trailing: _fileTrailing(file),
            onTap: () => _openFile(file),
          ),
        ),
      ),
    );
  }

  List<AppMenuItem> _fileMenu(BuildContext context, MaterialFile file) {
    final saved = _downloads.find(file);
    final code = _selectedCollection?.code;
    return [
      AppMenuItem(
        label: 'Open',
        icon: Icons.open_in_new_rounded,
        onSelected: () => _openFile(file),
      ),
      AppMenuItem(
        label: 'Share Link',
        icon: Icons.ios_share_rounded,
        onSelected: () => shareAppText(context, file.url),
      ),
      if (saved != null)
        AppMenuItem(
          label: 'Delete',
          icon: Icons.delete_outline_rounded,
          destructive: true,
          onSelected: () => _confirmDelete(file),
        )
      else if (code != null &&
          MaterialDownloads.canDownload(file) &&
          !_downloads.isActive(file))
        AppMenuItem(
          label: 'Download',
          icon: Icons.download_for_offline_outlined,
          onSelected: () => _download(file, code),
        ),
    ];
  }

  Widget _fileTrailing(MaterialFile file) {
    final color = AppPalette.textSecondary(context);
    if (!MaterialDownloads.canDownload(file)) {
      return AppIcon(Icons.open_in_new_rounded, size: 19, color: color);
    }
    if (_showDownloads) {
      return _deleteButton(() => _confirmDelete(file));
    }
    if (_downloads.isDownloaded(file)) {
      return const AppIcon(
        Icons.download_done_rounded,
        size: 20,
        color: AppPalette.primary,
      );
    }
    if (_downloads.isActive(file)) {
      return SizedBox.square(
        dimension: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          value: _downloads.progress(file),
        ),
      );
    }
    final code = _selectedCollection?.code;
    return InkResponse(
      radius: 20,
      onTap: code == null ? null : () => _download(file, code),
      child: Padding(
        padding: const EdgeInsets.only(left: 12),
        child: AppIcon(Icons.download_rounded, size: 20, color: color),
      ),
    );
  }

  void _openDownloads() {
    FocusScope.of(context).unfocus();
    _searchController.clear();
    setState(() {
      _showDownloads = true;
      _expandedCategories.clear();
    });
  }

  Future<void> _openFile(MaterialFile file) async {
    final saved = _downloads.find(file);
    if (saved != null) {
      if (!await NativeFile.open(_downloads.localPath(saved))) {
        showAppBanner('Could not open the file.');
      }
      return;
    }
    await launchUrl(
      Uri.parse(file.url),
      mode: LaunchMode.externalApplication,
      webOnlyWindowName: '_blank',
    );
  }

  Future<void> _download(MaterialFile file, String code) async {
    final saved = await _downloads.download(
      file,
      source: _selectedSource ?? file.source,
      code: code,
    );
    if (saved == null) showAppBanner('Could not download the file.');
  }

  Widget _deleteButton(VoidCallback onTap) => InkResponse(
    radius: 20,
    onTap: onTap,
    child: const Padding(
      padding: EdgeInsets.symmetric(horizontal: 8),
      child: AppIcon(
        Icons.delete_outline_rounded,
        size: 20,
        color: AppPalette.danger,
      ),
    ),
  );

  Widget _folderTrailing(MaterialCategory category) {
    if (_showDownloads) {
      return _deleteButton(() => _confirmDeleteFolder(category));
    }
    final files = category.files
        .where(MaterialDownloads.canDownload)
        .toList(growable: false);
    if (files.isEmpty || _selectedCollection == null) {
      return const SizedBox.shrink();
    }
    final Widget icon;
    VoidCallback? onTap;
    if (_downloadingFolders.contains(category.name)) {
      icon = const AppSpinner(size: 20);
    } else if (files.every(_downloads.isDownloaded)) {
      icon = const AppIcon(
        Icons.download_done_rounded,
        size: 20,
        color: AppPalette.primary,
      );
    } else {
      icon = AppIcon(
        Icons.download_rounded,
        size: 20,
        color: AppPalette.textSecondary(context),
      );
      onTap = () => _confirmDownloadFolder(category.name, files);
    }
    return InkResponse(
      radius: 20,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: icon,
      ),
    );
  }

  Future<void> _downloadFolder(String name, List<MaterialFile> files) async {
    final code = _selectedCollection?.code;
    if (code == null || !_downloadingFolders.add(name)) return;
    setState(() {});
    final total = files.where((file) => !_downloads.isDownloaded(file)).length;
    final saved = await _downloads.downloadAll(
      files,
      source: _selectedSource ?? '',
      code: code,
    );
    if (!mounted) return;
    setState(() {
      _downloadingFolders.remove(name);
    });
    if (saved < total) {
      showAppBanner(
        '${total - saved} of $total files could not be downloaded.',
      );
    }
  }

  Future<bool> _confirm({
    required IconData icon,
    required String title,
    required String message,
    required String confirmLabel,
    required Future<void> Function() onConfirm,
  }) {
    return showAppConfirmationWithActionDialog(
      context,
      icon: icon,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      confirmColor: AppPalette.danger,
      onConfirm: onConfirm,
    );
  }

  Future<bool> _confirmDeleteAll() => _confirm(
    icon: Icons.delete_sweep_outlined,
    title: 'Delete All Downloads',
    message: 'Remove every downloaded file from this device.',
    confirmLabel: 'Delete All',
    onConfirm: _downloads.deleteAll,
  );

  Future<void> _confirmDownloadFolder(
    String name,
    List<MaterialFile> files,
  ) async {
    final count = files.where((file) => !_downloads.isDownloaded(file)).length;
    final confirmed = await showAppConfirmationWithActionDialog(
      context,
      icon: Icons.download_rounded,
      title: 'Download Folder?',
      message: 'Save ${countLabel(count, 'file')} from $name.',
      confirmLabel: 'Download',
      onConfirm: () async {},
    );
    if (confirmed) await _downloadFolder(name, files);
  }

  Future<void> _reloadDownloads() async {
    if (_isRefreshing) return;
    setState(() {
      _isRefreshing = true;
    });
    await _downloads.reload();
    if (!mounted) return;
    setState(() {
      _isRefreshing = false;
    });
  }

  Future<bool> _confirmDelete(MaterialFile file) => _confirm(
    icon: Icons.delete_outline_rounded,
    title: 'Delete File',
    message: 'Remove ${file.name} from this device.',
    confirmLabel: 'Delete',
    onConfirm: () => _downloads.deleteFiles([file]),
  );

  Future<bool> _confirmDeleteFolder(MaterialCategory category) {
    final count = category.files.length;
    return _confirm(
      icon: Icons.delete_outline_rounded,
      title: 'Delete Folder',
      message:
          'Remove ${countLabel(count, 'file')} in '
          '${category.name} from this device.',
      confirmLabel: 'Delete',
      onConfirm: () => _downloads.deleteFiles(category.files),
    );
  }

  Widget _buildDownloads() {
    final query = _searchController.text.trim().toLowerCase();
    final all = _downloads.items;
    final items = query.isEmpty
        ? all
        : all
              .where(
                (item) =>
                    item.name.toLowerCase().contains(query) ||
                    item.path.toLowerCase().contains(query) ||
                    item.code.toLowerCase().contains(query) ||
                    item.source.toLowerCase().contains(query),
              )
              .toList(growable: false);
    final folders =
        <
          String,
          ({String? folder, String label, List<MaterialDownload> items})
        >{};
    for (final item in items) {
      final slash = item.path.indexOf('/');
      final folder = slash > 0 ? item.path.substring(0, slash) : null;
      final key = folder == null
          ? item.url
          : '${item.source}\n${item.code}\n$folder';
      folders
          .putIfAbsent(
            key,
            () => (
              folder: folder,
              label: '${item.code} • ${item.source}',
              items: <MaterialDownload>[],
            ),
          )
          .items
          .add(item);
    }
    if (items.isEmpty) {
      return Expanded(
        child: Center(
          child: Text(
            all.isEmpty ? 'No downloads yet.' : 'No files found.',
            style: TextStyle(color: AppPalette.textSecondary(context)),
          ),
        ),
      );
    }
    return Expanded(
      child: AppPageList(
        padding: const EdgeInsets.only(bottom: 6),
        children: [
          for (final entry in folders.entries)
            entry.value.folder == null
                ? _buildFileCard(
                    entry.value.items.single.material,
                    subtitle: entry.value.label,
                  )
                : _buildCategoryTile(
                    MaterialCategory(
                      name: entry.value.folder!,
                      files: entry.value.items
                          .map((item) => item.material)
                          .toList(growable: false),
                    ),
                    id: 'downloads\n${entry.key}',
                    subtitle: entry.value.label,
                  ),
        ],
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
    return Column(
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
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Expanded(
                child: ActionBannerCard(
                  centered: true,
                  showTrailingIcon: false,
                  iconWidget: const PreConnectGitHubIcon(size: 22),
                  title: 'Submit',
                  subtitle: 'Via GitHub',
                  onTap: () => openExternalUrl(
                    kPreConnectMaterialsIssueUrl,
                    failureMessage: 'Could not open GitHub Issues.',
                  ),
                ),
              ),
              Expanded(
                child: ActionBannerCard(
                  centered: true,
                  showTrailingIcon: false,
                  iconWidget: const AppIcon(
                    Icons.mail_outline_rounded,
                    size: 22,
                    color: AppPalette.primary,
                  ),
                  title: 'Send',
                  subtitle: 'Via Email',
                  onTap: () => openMailComposer(
                    kPreConnectEmail,
                    subject: 'Course Materials Submission',
                    failureMessage: 'Could not open the email app.',
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
