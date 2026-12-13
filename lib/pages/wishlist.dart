import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/api/advising_service.dart';
import 'package:preconnect/api/api_client.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/profile.dart';
import 'package:preconnect/api/progress.dart';
import 'package:preconnect/api/wishlist_engine.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/storage_keys.dart';

enum _WishlistWindow { open, closed, completed }

typedef _CourseRow = ({
  String code,
  String name,
  int credit,
  Map<String, dynamic>? course,
});

class WishlistPage extends StatefulWidget {
  const WishlistPage({super.key});

  @override
  State<WishlistPage> createState() => _WishlistPageState();
}

class _WishlistPageState extends State<WishlistPage> {
  final WishlistService _service = WishlistService();
  final WishlistAutoEngine _engine = WishlistAutoEngine.instance;
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _pendingCodes = <String>{};
  bool _isLoading = true;
  bool _isConfirmed = false;
  bool _isConfirming = false;
  String? _errorMessage;
  String? _portfolioId;
  String? _publicKey;
  DateTime? _opensAt;
  _WishlistWindow _window = _WishlistWindow.closed;
  WishlistCreditLimit? _creditLimit;
  List<Map<String, dynamic>> _wishlistCourses = [];
  List<_CourseRow> _courseRows = [];
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _engine.addListener(_handleEngineChanged);
    if (_engine.isRunning) _engine.onWishlistChanged = _handleWishlistChanged;
    _loadInitialData();
    _searchController.addListener(() {
      if (!mounted || _searchQuery == _searchController.text) return;
      setState(() => _searchQuery = _searchController.text);
    });
  }

  @override
  void dispose() {
    _engine.removeListener(_handleEngineChanged);
    if (_engine.onWishlistChanged == _handleWishlistChanged) {
      _engine.onWishlistChanged = null;
    }
    _searchController.dispose();
    super.dispose();
  }

  void _handleEngineChanged() {
    if (mounted) setState(() {});
  }

  void _handleWishlistChanged() {
    if (mounted) _loadInitialData(showLoading: false);
  }

  Future<void> _loadInitialData({bool showLoading = true}) async {
    if (!mounted) return;
    if (showLoading) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final (_, portfolioId) = await (
        _engine.load(),
        resolvePortfolioId(
          prefs: AppStorage.instance,
          refreshProfile: () => ProfileService().getProfile(fromFetch: true),
        ),
      ).all;
      if (portfolioId == null) {
        throw Exception('Failed to resolve student portfolio profile.');
      }
      _portfolioId = portfolioId;
      _opensAt = await _readOpensAt();
      await _openWindow(portfolioId);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = advisingErrorMessage(e);
        _isLoading = false;
      });
    }
  }

  Future<DateTime?> _readOpensAt() async {
    final info = await AdvisingService().getAdvisingInfo();
    final phase = (info?['advisingPhase'] ?? '').toUpperCase();
    if (phase.isNotEmpty && !phase.contains('WISHLIST')) return null;
    final opensAt = DateTime.tryParse(info?['advisingStartDate'] ?? '');
    return opensAt != null && opensAt.isAfter(DateTime.now()) ? opensAt : null;
  }

  Future<void> _openWindow(String portfolioId) async {
    final publicKey = DateTime.now().millisecondsSinceEpoch.toString();
    _publicKey = publicKey;
    try {
      _creditLimit = await _service.openSession(portfolioId, publicKey);
      _window = _WishlistWindow.open;
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        _window = _WishlistWindow.closed;
        await _loadCatalog();
        return;
      }
      if (e.statusCode != 412) rethrow;
      _window = _WishlistWindow.completed;
    }
    await _refreshWishlistData();
  }

  Future<void> _loadCatalog() async {
    final progress = await ProgressService().getProgress();
    final passedCodes = {
      for (final course in progress?.completedCourses ?? const [])
        if (course.isPassed) normalizeWishlistCode(course.code),
    };
    final rowsByCode = <String, _CourseRow>{};
    for (final course in progress?.curriculumCourses ?? const []) {
      final code = normalizeWishlistCode(course.code);
      if (code.isEmpty || passedCodes.contains(code)) continue;
      rowsByCode.putIfAbsent(
        code,
        () => (
          code: code,
          name: course.title,
          credit: course.credit.round(),
          course: null,
        ),
      );
    }
    if (!mounted) return;
    setState(() {
      _wishlistCourses = [];
      _courseRows = rowsByCode.values.toList(growable: false);
      _isConfirmed = false;
      _isLoading = false;
      _errorMessage = null;
    });
  }

  Future<void> _refreshWishlistData() async {
    final portfolioId = _portfolioId;
    final publicKey = _publicKey;
    if (portfolioId == null || publicKey == null) return;

    try {
      final (wishlist, offered, confirmed) = await (
        _service.fetchWishlist(portfolioId, publicKey),
        _service.fetchOffered(portfolioId, publicKey),
        _service.fetchConfirmed(portfolioId, publicKey),
      ).all;
      final options = mergeWishlistCourseOptions(wishlist, offered);
      await AppStorage.instance.setString(
        StorageKeys.wishlistCourses,
        jsonEncode([
          for (final course in wishlist)
            {
              'code': wishlistCourseCode(course),
              'name': '${course['name']}',
              'credit': wishlistCourseCredit(course),
            },
        ]),
      );

      if (!mounted) return;
      setState(() {
        _wishlistCourses = wishlist;
        _courseRows = [
          for (final course in options)
            (
              code: wishlistCourseCode(course),
              name: '${course['name']}',
              credit: wishlistCourseCredit(course),
              course: course,
            ),
        ];
        _isConfirmed = confirmed;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = advisingErrorMessage(e);
        _isLoading = false;
      });
    }
  }

  List<_CourseRow> get _visibleRows {
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return _courseRows;
    return _courseRows
        .where(
          (row) =>
              row.code.toLowerCase().contains(query) ||
              row.name.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  bool _isInWishlist(_CourseRow row) {
    final course = row.course;
    return course != null && wishlistContainsCourse(_wishlistCourses, course);
  }

  void _onCourseTap(_CourseRow row) {
    final course = row.course;
    if (course != null && _isInWishlist(row)) {
      _mutateNow(row, () => _removeCourse(course));
      return;
    }
    final canAddNow =
        course != null &&
        _window == _WishlistWindow.open &&
        !_engine.isRunning &&
        !_engine.isQueued(row.code);
    if (canAddNow) {
      _mutateNow(row, () => _addCourse(course));
      return;
    }
    _engine.toggle(row.code, row.name, row.credit);
  }

  Future<void> _addCourse(Map<String, dynamic> course) =>
      _service.addCourse(_portfolioId!, _publicKey!, course);

  Future<void> _removeCourse(Map<String, dynamic> course) =>
      _service.removeCourse(_portfolioId!, _publicKey!, course);

  Future<void> _mutateNow(
    _CourseRow row,
    Future<void> Function() action,
  ) async {
    if (_portfolioId == null || _publicKey == null) return;
    if (_pendingCodes.contains(row.code)) return;
    setState(() => _pendingCodes.add(row.code));
    try {
      await action();
      await _refreshWishlistData();
    } catch (e) {
      showAppBanner(advisingErrorMessage(e));
    } finally {
      if (mounted) setState(() => _pendingCodes.remove(row.code));
    }
  }

  void _toggleEngine() {
    final portfolioId = _portfolioId;
    if (_engine.isRunning) {
      _engine.stop();
      return;
    }
    if (portfolioId == null) return;
    _engine.start(
      portfolioId: portfolioId,
      opensAt: _opensAt,
      onWishlistChanged: _handleWishlistChanged,
    );
  }

  Future<void> _promptConfirmWishlist() async {
    final count = _wishlistCourses.length;
    final credits = wishlistCredits(_wishlistCourses);
    await showAppConfirmationWithActionDialog(
      context,
      icon: Icons.check_circle_outline_rounded,
      title: 'Confirm Wishlist?',
      message:
          'Submit ${wishlistCourseCount(count)} ($credits credits) to Connect.',
      confirmLabel: 'Confirm',
      confirmColor: AppPalette.accent,
      onConfirm: _confirmWishlist,
    );
  }

  Future<void> _confirmWishlist() async {
    final portfolioId = _portfolioId;
    final publicKey = _publicKey;
    if (portfolioId == null || publicKey == null) return;
    setState(() => _isConfirming = true);
    try {
      await _service.confirm(portfolioId, publicKey);
      showAppBanner('Wishlist confirmed');
      await _refreshWishlistData();
    } catch (e) {
      showAppBanner(advisingErrorMessage(e));
    } finally {
      if (mounted) setState(() => _isConfirming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    final errorMessage = _errorMessage;
    Widget body;
    if (_isLoading) {
      body = const Center(child: AppLoading());
    } else if (errorMessage != null) {
      body = AppErrorState(
        title: 'Wishlist Unavailable',
        message: errorMessage,
        onRetry: _loadInitialData,
      );
    } else {
      final rows = _visibleRows;
      final list = AppRefreshList(
        onRefresh: () => _loadInitialData(showLoading: false),
        children: [
          _buildSummary(textPrimary, textSecondary),
          if (_engine.activityLogs.isNotEmpty) ...[
            const Gap(12),
            AppActivityLog(logs: _engine.activityLogs),
          ],
          const Gap(12),
          AppSearchField(controller: _searchController, query: _searchQuery),
          const Gap(12),
          if (rows.isEmpty)
            AppEmptyCard(
              message: _searchQuery.trim().isEmpty
                  ? 'No courses to choose'
                  : 'No matching courses',
            )
          else
            for (final row in rows)
              _buildCourseRow(row, textPrimary, textSecondary),
        ],
      );
      body = Column(
        children: [
          _buildControls(),
          Expanded(child: list),
        ],
      );
    }

    return AppPageScaffold(
      pullToRefresh: true,
      title: 'Advising',
      subtitle: 'Wishlist',
      icon: Icons.star_outline_rounded,
      actions: [
        AppOpenInBrowserButton(
          url: ApiConfig.connectAdvisingUrl(ApiConfig.wishlistPageSegment),
        ),
        AppRefreshButton(onPressed: _loadInitialData, isLoading: _isLoading),
      ],
      body: body,
    );
  }

  Widget _buildControls() {
    final isRunning = _engine.isRunning;
    final canStart =
        isRunning ||
        _window == _WishlistWindow.open ||
        (_window == _WishlistWindow.closed && _opensAt != null);
    final canConfirm =
        _wishlistCourses.isNotEmpty &&
        isWithinWishlistLimit(
          wishlistCredits(_wishlistCourses),
          _creditLimit,
        ) &&
        !_isConfirming;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: AppChipRow(
        children: [
          AppActionButton(
            label: isRunning ? 'Stop' : 'Start',
            foregroundColor: isRunning ? AppPalette.danger : AppPalette.accent,
            onPressed: canStart ? _toggleEngine : null,
            padding: EdgeInsets.zero,
            borderRadius: 14,
            fontSize: 12,
          ),
          if (_window == _WishlistWindow.open && !_isConfirmed)
            AppActionButton(
              label: 'Confirm',
              isLoading: _isConfirming,
              foregroundColor: AppPalette.accent,
              onPressed: canConfirm ? _promptConfirmWishlist : null,
              padding: EdgeInsets.zero,
              borderRadius: 14,
              fontSize: 12,
            ),
        ],
      ),
    );
  }

  Widget _buildSummary(Color textPrimary, Color textSecondary) {
    final count = _wishlistCourses.length;
    final credits = wishlistCredits(_wishlistCourses);
    final limit = _creditLimit;
    final withinLimit = isWithinWishlistLimit(credits, limit);
    final isOpen = _window == _WishlistWindow.open;
    final queued = _engine.queue.length;
    final statusColor = _isConfirmed
        ? AppPalette.accent
        : withinLimit || !isOpen
        ? textSecondary
        : AppPalette.warning;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              countLabel(count, 'Course'),
              creditLabel(credits),
              if (queued > 0) '$queued Queued',
            ].join(' · '),
            style: TextStyle(
              color: textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Gap(2),
          Text(
            _summaryStatus(limit, withinLimit),
            style: TextStyle(
              color: statusColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  String _summaryStatus(WishlistCreditLimit? limit, bool withinLimit) {
    if (_window == _WishlistWindow.completed) return 'Wishlist Phase Completed';
    if (_window == _WishlistWindow.closed) {
      final opensAt = _opensAt;
      return opensAt == null
          ? 'Wishlist Is Closed'
          : 'Opens ${formatDateTimeLabel(opensAt, separator: ' · ')}';
    }
    if (_isConfirmed) return 'Confirmed on Connect';
    if (limit == null) return 'Not Confirmed';
    final range = '${limit.min}–${limit.max} Credits';
    return withinLimit ? 'Limit $range' : 'Choose $range to Confirm';
  }

  Widget _buildCourseRow(
    _CourseRow row,
    Color textPrimary,
    Color textSecondary,
  ) {
    final isSelected = _isInWishlist(row);
    final queued = _engine.queuedItem(row.code);
    final isFailed = queued?.status == WishlistQueueStatus.failed;
    final isPending =
        _pendingCodes.contains(row.code) ||
        queued?.status == WishlistQueueStatus.adding;
    final isActive = isSelected || queued != null;
    final highlightColor = isSelected
        ? AppPalette.accent
        : isFailed
        ? AppPalette.warning
        : AppPalette.primary;
    final label = queued == null ? null : (queued.note ?? 'Queued');
    final canPick = !isPending && _window != _WishlistWindow.completed;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: canPick ? () => _onCourseTap(row) : null,
          child: AppCard(
            isHighlighted: isActive,
            highlightColor: highlightColor,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.code,
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Gap(2),
                      Text(
                        titleCaseText(row.name),
                        style: TextStyle(color: textSecondary, fontSize: 11),
                      ),
                      if (label != null) ...[
                        const Gap(2),
                        Text(
                          label,
                          style: TextStyle(
                            color: isFailed
                                ? AppPalette.warning
                                : AppPalette.primary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Gap(12),
                Text(
                  creditLabel(row.credit),
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (canPick || isPending) ...[
                  const Gap(12),
                  SizedBox(
                    width: 24,
                    child: isPending
                        ? const Center(child: AppSpinner(size: 18))
                        : PickTick(
                            selected: isActive,
                            color: highlightColor,
                            tooltip: isSelected
                                ? 'Remove From Wishlist'
                                : queued != null
                                ? 'Remove From Queue'
                                : 'Add To Wishlist',
                          ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
