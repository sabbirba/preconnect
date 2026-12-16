import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/api/progress.dart';
import 'package:preconnect/api/schedule.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart' as section;
import 'package:preconnect/pages/all_courses.dart';
import 'package:preconnect/pages/cgpa_calculator.dart';
import 'package:preconnect/pages/requirement_courses.dart';
import 'package:preconnect/pages/shared_widgets/grade_card.dart';
import 'package:preconnect/pages/shared_widgets/metric_tile.dart';
import 'package:preconnect/features/schedule/application/session_resolver.dart';
import 'package:preconnect/pages/shared_widgets/course_tile.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/api/repository_cache.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/course_prereq.dart';
import 'package:preconnect/tools/preload_cache.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/pages/shared_widgets/online_guard.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/string_utils.dart';

part 'profile_sections/progress_helpers.dart';

class DegreeProgressPage extends StatefulWidget {
  const DegreeProgressPage({super.key});

  static Future<void> preload() async {
    await _DegreeProgressPageState.cache.load();
  }

  @override
  State<DegreeProgressPage> createState() => _DegreeProgressPageState();
}

class _DegreeProgressPageState extends State<DegreeProgressPage>
    with RefreshBusState, CachedPageState<DegreeProgressPage, ProgressInfo?> {
  static const int _coursesChunkSize = 7;
  static final CachedPageController<ProgressInfo?> cache =
      CachedPageController<ProgressInfo?>(
        ({bool forceRefresh = false}) => forceRefresh
            ? ProgressService().fetchProgress(
                fromGet: true,
                cacheDuration: Duration.zero,
              )
            : ProgressService().getProgress(),
      );

  @override
  CachedPageController<ProgressInfo?> get pageCache => cache;

  bool _isRefreshing = false;
  String _cgpa = '--';
  String _fullProgramName = '';
  ProgressSummary? _summary;
  List<section.Section> _currentSemesterSections = const [];
  Object? _wishlistKey;
  List<_WishlistCourse> _wishlist = const [];
  int _wishlistVisibleCount = _coursesChunkSize;
  int _currentVisibleCount = _coursesChunkSize;
  int _completedVisibleCount = _coursesChunkSize;

  @override
  void initState() {
    super.initState();
    final forceRefresh = isRefreshingFrom('auth');
    if (!forceRefresh) {
      latestData = cache.value ?? ProgressService().getProgressSync();
      if (latestData != null) {
        cache.value = latestData;
      }
    }
    final syncCgpa = (AppStorage.instance.getStringSync(StorageKeys.cgpa) ?? '')
        .trim();
    if (syncCgpa.isNotEmpty) {
      _cgpa = syncCgpa;
    }
    final syncProg =
        (AppStorage.instance.getStringSync(StorageKeys.program) ?? '').trim();
    if (syncProg.isNotEmpty) {
      _fullProgramName = syncProg;
    }
    cache.addListener(onCacheUpdated);
    pageFuture = forceRefresh || latestData == null
        ? preloadData(forceRefresh: forceRefresh).then((info) {
            latestData = info;
            if (info != null) {
              unawaited(_refreshFromNetworkSilent());
            }
            return info;
          })
        : Future<ProgressInfo?>.value(latestData);
    unawaited(_warmAndBind());
    unawaited(_loadCgpa());
    unawaited(_loadSummary());
    unawaited(_loadCurrentSemesterCourses());
    bindRefreshBus(_onRefreshSignal);
  }

  static Future<ProgressInfo?> preloadData({bool forceRefresh = false}) async {
    final info = await cache.load(forceRefresh: forceRefresh);
    if (info != null) {
      cache.value = info;
    }
    return info;
  }

  Future<void> _warmAndBind() async {
    final info = await preloadData(forceRefresh: isRefreshingFrom('auth'));
    if (info != null) showData(info);
  }

  @override
  void dispose() {
    unbindRefreshBus(_onRefreshSignal);
    super.dispose();
  }

  @override
  void onCacheUpdated() {
    super.onCacheUpdated();
    if (mounted && cache.value != null) unawaited(_loadSummary());
  }

  void _onRefreshSignal() {
    if (!mounted) return;
    final reason = refreshBusReason;
    if (reason == 'degree_progress') return;
    if (reason != 'home_dashboard' &&
        reason != 'student_profile' &&
        reason != 'auth' &&
        reason != 'cache_cleared' &&
        reason != 'mercure_event') {
      return;
    }
    if (reason == 'auth' || reason == 'cache_cleared') {
      cache.clear();
      setState(() {
        latestData = null;
        pageFuture = preloadData(forceRefresh: true).then((info) {
          latestData = info;
          return info;
        });
      });
    }
    unawaited(_refresh(notify: false));
  }

  Future<void> _loadCgpa() async {
    if (!mounted) return;
    final (rawCgpa, rawProgram) = await (
      RepositoryCache.instance.readString(StorageKeys.cgpa),
      RepositoryCache.instance.readString(StorageKeys.program),
    ).all;
    final value = (rawCgpa ?? '').trim();
    final resolvedProgram = (rawProgram ?? '').trim();
    final nextCgpa = value.isEmpty ? '--' : value;
    if (_cgpa == nextCgpa && _fullProgramName == resolvedProgram) return;
    setState(() {
      _cgpa = nextCgpa;
      _fullProgramName = resolvedProgram;
    });
  }

  Future<void> _loadSummary() async {
    final summary = await ProgressService().getProgressSummary();
    if (!mounted || summary == null || _sameSummary(_summary, summary)) return;
    setState(() {
      _summary = summary;
    });
  }

  Future<void> _refreshFromNetworkSilent() async {
    final freshInfo = await ProgressService().fetchProgress();
    if (!mounted) return;
    final freshSummary = await ProgressService().getProgressSummary(
      fromFetch: true,
    );
    final shouldUpdateInfo = freshInfo != null;
    final shouldUpdateSummary =
        freshSummary != null && !_sameSummary(_summary, freshSummary);
    if (!shouldUpdateInfo && !shouldUpdateSummary) return;
    setState(() {
      if (shouldUpdateInfo) {
        latestData = freshInfo;
        cache.value = freshInfo;
      }
      if (shouldUpdateSummary) {
        _summary = freshSummary;
      }
    });
  }

  Future<(ProgressInfo?, ProgressSummary?)> _fetchProgressWithSummary() async {
    final info = await ProgressService().fetchProgress(
      cacheDuration: Duration.zero,
    );
    final summary = await ProgressService().getProgressSummary(fromFetch: true);
    return (info, summary);
  }

  Future<void> _refresh({bool notify = true}) async {
    if (_isRefreshing) return;
    if (!await ensureOnline(notify: notify)) return;
    if (!mounted) return;
    if (_wishlistVisibleCount != _coursesChunkSize ||
        _currentVisibleCount != _coursesChunkSize ||
        _completedVisibleCount != _coursesChunkSize) {
      setState(() {
        _wishlistVisibleCount = _coursesChunkSize;
        _currentVisibleCount = _coursesChunkSize;
        _completedVisibleCount = _coursesChunkSize;
      });
    }
    setState(() {
      _isRefreshing = true;
    });
    try {
      final progressFuture = _fetchProgressWithSummary()..ignore();
      final currentSessionSemesterId =
          await resolveCurrentSessionSemesterIdWithRetry();
      if (currentSessionSemesterId == null) {
        await progressFuture;
        return;
      }
      final freshScheduleJson = await ScheduleService()
          .fetchStudentScheduleForSemester(
            semesterSessionId: currentSessionSemesterId,
            fromGet: true,
          );
      final (freshInfo, freshSummary) = await progressFuture;
      final freshSections = section.parseSectionsFromScheduleJson(
        freshScheduleJson,
      );
      unawaited(_loadCgpa());
      if (!mounted) return;
      final shouldUpdateInfo = freshInfo != null;
      final shouldUpdateSummary =
          freshSummary != null && !_sameSummary(_summary, freshSummary);
      final shouldUpdateSections = !_sameSections(
        _currentSemesterSections,
        freshSections,
      );
      if (shouldUpdateInfo || shouldUpdateSummary || shouldUpdateSections) {
        setState(() {
          if (shouldUpdateInfo) {
            latestData = freshInfo;
            cache.value = freshInfo;
          }
          if (shouldUpdateSummary) {
            _summary = freshSummary;
          }
          if (shouldUpdateSections) {
            _currentSemesterSections = freshSections;
          }
        });
      }
      if (notify) {
        RefreshBus.instance.notify(reason: 'degree_progress');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
      }
    }
  }

  Map<String, String> _courseTitleMap(ProgressInfo info) {
    final titles = <String, String>{};
    for (final c in [
      ...info.curriculumCourses.map((c) => (c.code, c.title)),
      ...info.completedCourses.map((c) => (c.code, c.title)),
      ...info.inProgressCourses.map((c) => (c.code, c.title)),
    ]) {
      final title = c.$2.trim();
      if (title.isNotEmpty) titles.putIfAbsent(c.$1.toUpperCase(), () => title);
    }
    return titles;
  }

  List<section.Section> _sectionsForDisplay(Map<String, String> titles) {
    return _currentSemesterSections.where((current) {
      final resolvedTitle = _resolveCurrentCourseTitle(current, titles).trim();
      final hasNoRealName =
          resolvedTitle.isEmpty ||
          resolvedTitle.toUpperCase() ==
              current.courseCode.trim().toUpperCase();
      return !(current.courseCredit <= 0 && hasNoRealName);
    }).toList();
  }

  Set<String> _currentCodesFor(ProgressInfo info) => {
    ..._currentSemesterSections
        .map((section) => section.courseCode.trim().toUpperCase())
        .where((code) => code.isNotEmpty),
    ...info.inProgressCourses
        .map((c) => c.code.trim().toUpperCase())
        .where((code) => code.isNotEmpty),
  };

  Future<ProgressInfo?> _reloadedInfo() async {
    await _refresh();
    return mounted ? latestData : null;
  }

  Future<({ProgressInfo info, Set<String> currentSemesterCodes})?>
  _reloadedRequirement() async {
    final info = await _reloadedInfo();
    if (info == null) return null;
    return (info: info, currentSemesterCodes: _currentCodesFor(info));
  }

  Future<CgpaInputs?> _cgpaInputs() async {
    await _refresh();
    final info = latestData;
    if (!mounted || info == null) return null;
    return (
      info: info,
      currentSections: _sectionsForDisplay(_courseTitleMap(info)),
      currentCgpa: _cgpa,
      suggested: [
        for (final item in _buildWishlistCourses(
          info: info,
          currentSections: _currentSemesterSections,
        ))
          item.course,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppPageScaffold(
      title: 'Degree Progress',
      underHeader: true,
      subtitle: 'Curriculum Based',
      icon: Icons.trending_up_rounded,
      actions: [
        AppRefreshButton(onPressed: () => _refresh(), isLoading: _isRefreshing),
      ],
      body: FutureBuilder<ProgressInfo?>(
        future: pageFuture,
        builder: (context, snapshot) {
          final info = latestData ?? snapshot.data;
          if (snapshot.hasError && info == null) {
            return buildRefreshErrorState(
              onRefresh: _refresh,
              topSpacing: 180,
              error: snapshot.error,
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting &&
              info == null) {
            return buildRefreshLoadingState(
              onRefresh: _refresh,
              topSpacing: 180,
            );
          }

          if (info == null) {
            return buildRefreshEmptyState(
              onRefresh: _refresh,
              topSpacing: 180,
              message: 'No progress data available.',
            );
          }

          final completedCredit = info.completedCredit;
          final totalCredit = info.totalCredit;
          final completion = totalCredit <= 0
              ? 0.0
              : (completedCredit / totalCredit).clamp(0.0, 1.0);
          final summary = _summary;
          final summaryTotal = summary?.totalCredit ?? totalCredit;
          final summaryCompleted = summary?.completedCredit ?? completedCredit;
          final summaryPercent =
              summary?.completionPercent ?? (completion * 100);
          final remainingCredit = (summaryTotal - summaryCompleted)
              .clamp(0, double.infinity)
              .toDouble();
          final mandatoryByCode = info.mandatoryByCode;
          final courseTitleByCode = _courseTitleMap(info);
          final currentSectionsForDisplay = _sectionsForDisplay(
            courseTitleByCode,
          );
          final attemptedCredit = currentSectionsForDisplay.isNotEmpty
              ? currentSectionsForDisplay.fold<double>(
                  0,
                  (sum, section) => sum + section.courseCredit,
                )
              : info.inProgressCourses.fold<double>(
                  0,
                  (sum, c) => sum + c.credit,
                );
          final summaryStats = [
            (title: 'Total', value: formatCredit(summaryTotal)),
            (title: 'Done', value: formatCredit(summaryCompleted)),
            (title: 'Attempt', value: formatCredit(attemptedCredit)),
            (title: 'Left', value: formatCredit(remainingCredit)),
          ];
          final topCourses = [...info.completedCourses]
            ..sort((a, b) => compareNaturalText(a.code, b.code));
          final completedCodes = info.completedCourses
              .where((c) => c.isPassed)
              .map((c) => c.code.trim().toUpperCase())
              .toSet();
          final inProgressCodes = info.inProgressCourses
              .map((c) => c.code.trim().toUpperCase())
              .where((code) => code.isNotEmpty)
              .toSet();
          final currentSemesterCodes = {
            ..._currentSemesterSections
                .map((s) => s.courseCode.trim().toUpperCase())
                .where((code) => code.isNotEmpty),
            ...inProgressCodes,
          };
          final requiredByCode = <String, CurriculumCourse>{};
          for (final course in info.curriculumCourses) {
            final code = course.code.trim().toUpperCase();
            if (!course.isMandatory) continue;
            if (completedCodes.contains(code)) continue;
            if (currentSemesterCodes.contains(code)) continue;
            requiredByCode.putIfAbsent(code, () => course);
          }
          final wishlistCourses = _buildWishlistCourses(
            info: info,
            currentSections: _currentSemesterSections,
          );
          final wishlistCoursesForDisplay = wishlistCourses
              .take(_wishlistVisibleCount)
              .toList();
          final currentSectionsVisible = currentSectionsForDisplay
              .take(_currentVisibleCount)
              .toList();
          final topCoursesVisible = topCourses
              .take(_completedVisibleCount)
              .toList();

          return SelectionArea(
            child: AppRefreshList(
              onRefresh: _refresh,
              padding: kPageListPadding,
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _resolveProgramTitle(info),
                        style: TextStyle(
                          color: AppPalette.textPrimary(context),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Gap(12),
                      MetricStrip(stats: summaryStats),
                      const Gap(12),
                      Row(
                        children: [
                          Expanded(
                            child: SimpleProgressBar(
                              value: completion,
                              color: AppPalette.primary,
                            ),
                          ),
                          const Gap(12),
                          SizedBox(
                            width: 44,
                            child: Text(
                              '${summaryPercent.toStringAsFixed(1)}%',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                color: AppPalette.textSecondary(context),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Gap(12),
                ActionBannerCard(
                  icon: Icons.calculate_outlined,
                  title: 'CGPA Calculator',
                  subtitle: 'Estimate your grade point average',
                  onTap: () async {
                    if (!await requireLocalAuth('open CGPA Calculator') ||
                        !context.mounted) {
                      return;
                    }
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => CgpaCalculatorPage(
                          info: info,
                          currentSections: currentSectionsForDisplay,
                          currentCgpa: _cgpa,
                          suggested: [
                            for (final item in wishlistCourses) item.course,
                          ],
                          onRefresh: _cgpaInputs,
                        ),
                      ),
                    );
                  },
                ),
                const Gap(12),
                ActionBannerCard(
                  icon: Icons.tune,
                  title: 'All Courses',
                  subtitle: 'Browse your full course catalogue',
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AllCoursesPage(
                          info: info,
                          onRefresh: _reloadedInfo,
                        ),
                      ),
                    );
                  },
                ),
                const Gap(12),
                const GradeSheetCard(),
                const Gap(12),
                if (info.headerProgress.isNotEmpty) ...[
                  AppSectionHeader(
                    title: 'Requirement Progress',
                    help: const [
                      (
                        'Requirement Groups',
                        'Each card is a part of your degree, such as General Education or Program Core.',
                      ),
                      (
                        'Earned Credits',
                        'The number on the right is the credits you have earned in that group.',
                      ),
                      (
                        'Remaining',
                        'Below the name you see the credits the group needs and how many are left.',
                      ),
                      (
                        'Progress Bar',
                        'The bar fills as you earn credits, with the percentage done beside it.',
                      ),
                      (
                        'From Connect',
                        'These figures come from Connect. Pull down to refresh after grades are published.',
                      ),
                    ],
                  ),
                  const Gap(12),
                  ...info.headerProgress.map((item) {
                    final requiredCredit = item.requiredCredit;
                    final earnedCredit = item.earnedCredit;
                    final remainingForHeader = (requiredCredit - earnedCredit)
                        .clamp(0, double.infinity)
                        .toDouble();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => RequirementCoursesPage(
                                info: info,
                                headerTitle: item.title,
                                currentSemesterCodes: _currentCodesFor(info),
                                onRefresh: _reloadedRequirement,
                              ),
                            ),
                          );
                        },
                        child: AppCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          style: TextStyle(
                                            color: AppPalette.textPrimary(
                                              context,
                                            ),
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const Gap(2),
                                        Text(
                                          'Required ${formatCredit(requiredCredit)} Credits • Remaining ${formatCredit(remainingForHeader)} Credits',
                                          style: TextStyle(
                                            color: AppPalette.textSecondary(
                                              context,
                                            ),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Gap(12),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        creditLabel(earnedCredit),
                                        style: TextStyle(
                                          color: AppPalette.textPrimary(
                                            context,
                                          ),
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const Gap(12),
                              Row(
                                children: [
                                  Expanded(
                                    child: SimpleProgressBar(
                                      value: item.percent,
                                      color: AppPalette.primary,
                                    ),
                                  ),
                                  const Gap(12),
                                  SizedBox(
                                    width: 44,
                                    child: Text(
                                      '${(item.percent * 100).toStringAsFixed(1)}%',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        color: AppPalette.textSecondary(
                                          context,
                                        ),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                  const Gap(4),
                ],
                if (info.majorOptions.isNotEmpty ||
                    info.minorOptions.isNotEmpty)
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Major / Minor Options',
                          style: TextStyle(
                            color: AppPalette.textPrimary(context),
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (info.majorOptions.isNotEmpty) ...[
                          const Gap(12),
                          _OptionWrap(
                            title: 'Majors',
                            items: info.majorOptions,
                          ),
                        ],
                        if (info.minorOptions.isNotEmpty) ...[
                          const Gap(12),
                          _OptionWrap(
                            title: 'Minors',
                            items: info.minorOptions,
                          ),
                        ],
                      ],
                    ),
                  ),
                if (info.majorOptions.isNotEmpty ||
                    info.minorOptions.isNotEmpty)
                  const Gap(12),
                AppSectionHeader(
                  title: 'Wishlist for Next Semester',
                  help: const [
                    (
                      'Suggestions',
                      'Courses from your curriculum that you have not passed and are not taking now.',
                    ),
                    (
                      'Prerequisites',
                      'A course is listed only if it has no prerequisite, or you passed or are taking its prerequisites.',
                    ),
                    (
                      'Order',
                      'Courses with no prerequisite come first, then required courses before electives.',
                    ),
                    (
                      'Advising',
                      'Use this as a guide. Offered sections and advising rules decide what you can take.',
                    ),
                  ],
                ),
                const Gap(12),
                if (wishlistCourses.isEmpty)
                  AppCard(
                    child: Text(
                      'No next-semester suggestions available yet.',
                      style: TextStyle(
                        color: AppPalette.textSecondary(context),
                      ),
                    ),
                  )
                else ...[
                  ...wishlistCoursesForDisplay.map((course) {
                    final item = course.course;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        child: CourseRow(
                          badge: 'WL',
                          code: item.code,
                          title: item.title.isEmpty ? item.code : item.title,
                          credit: creditLabel(item.credit),
                          status: item.isMandatory ? 'Required' : 'Elective',
                          statusColor: CourseRow.requirementColor(
                            item.isMandatory,
                          ),
                          rightWidth: 108,
                        ),
                      ),
                    );
                  }),
                  buildStepButtons(
                    shown: wishlistCoursesForDisplay.length,
                    total: wishlistCourses.length,
                    initial: _coursesChunkSize,
                    padding: const EdgeInsets.only(bottom: 10),
                    onChanged: (count) =>
                        setState(() => _wishlistVisibleCount = count),
                  ),
                  const Gap(4),
                ],
                if (currentSectionsForDisplay.isNotEmpty) ...[
                  AppSectionHeader(
                    title: 'Current Semester Courses',
                    help: const [
                      (
                        'Enrolled Sections',
                        'The courses you are taking this semester, with your section number on the left.',
                      ),
                      (
                        'Course Line',
                        'The course code is followed by the semester it belongs to.',
                      ),
                      (
                        'Required or Elective',
                        'The label on the right shows whether the course is required in your curriculum.',
                      ),
                    ],
                  ),
                  const Gap(12),
                  ...currentSectionsVisible.map((current) {
                    final isRequired =
                        mandatoryByCode[courseCodeKey(current.courseCode)] ??
                        _isLikelyRequired(current.courseType);
                    final rawSubtitle = _resolveCurrentCourseTitle(
                      current,
                      courseTitleByCode,
                    );
                    final showSubtitle =
                        rawSubtitle.isNotEmpty &&
                        rawSubtitle.toUpperCase() !=
                            current.courseCode.trim().toUpperCase();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: AppCard(
                        child: CourseRow(
                          badge: formatSectionBadge(current.sectionName),
                          code:
                              '${current.courseCode} • ${formatSemesterFromSessionIdInt(current.semesterSessionId)}',
                          title: showSubtitle ? rawSubtitle : '',
                          credit: creditLabel(current.courseCredit),
                          status: isRequired ? 'Required' : 'Elective',
                          statusColor: CourseRow.requirementColor(isRequired),
                        ),
                      ),
                    );
                  }),
                  buildStepButtons(
                    shown: currentSectionsVisible.length,
                    total: currentSectionsForDisplay.length,
                    initial: _coursesChunkSize,
                    padding: const EdgeInsets.only(bottom: 10),
                    onChanged: (count) =>
                        setState(() => _currentVisibleCount = count),
                  ),
                  const Gap(4),
                ],
                AppSectionHeader(
                  title: 'Completed Courses',
                  help: const [
                    (
                      'Your Record',
                      'Every course you have finished, sorted by course code.',
                    ),
                    (
                      'Grades',
                      'Each card shows the grade and credits you earned.',
                    ),
                    (
                      'Retakes',
                      'To see how a retake could change your CGPA, open CGPA Calculator above.',
                    ),
                  ],
                ),
                const Gap(12),
                if (topCourses.isEmpty)
                  AppCard(
                    child: Text(
                      'No completed course found.',
                      style: TextStyle(
                        color: AppPalette.textSecondary(context),
                      ),
                    ),
                  )
                else
                  ...topCoursesVisible.map((course) {
                    final semester = formatSemesterTitle(
                      course.semesterSession,
                    );
                    final titleLine = semester.isEmpty
                        ? course.code
                        : '${course.code} • $semester';
                    final isRequired =
                        mandatoryByCode[courseCodeKey(course.code)] ?? false;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: AppCard(
                        child: CourseRow(
                          badge: course.grade.isEmpty ? '--' : course.grade,
                          badgeColor: course.isPassed
                              ? AppPalette.primary
                              : AppPalette.danger,
                          code: titleLine,
                          title: course.title.isEmpty
                              ? course.code
                              : course.title,
                          credit: creditLabel(course.credit),
                          status: !course.isPassed
                              ? 'Retake needed'
                              : isRequired
                              ? 'Required'
                              : 'Elective',
                          statusColor: course.isPassed
                              ? CourseRow.requirementColor(isRequired)
                              : AppPalette.danger,
                        ),
                      ),
                    );
                  }),
                buildStepButtons(
                  shown: topCoursesVisible.length,
                  total: topCourses.length,
                  initial: _coursesChunkSize,
                  padding: const EdgeInsets.only(bottom: 10),
                  onChanged: (count) =>
                      setState(() => _completedVisibleCount = count),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
