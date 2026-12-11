import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/api/repository_cache.dart';
import 'package:preconnect/api/seat_status.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart' as section;
import 'package:preconnect/pages/shared_widgets/metric_tile.dart';
import 'package:preconnect/pages/shared_widgets/course_tile.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/string_utils.dart';

part 'shared_widgets/cgpa_models.dart';

typedef CgpaInputs = ({
  ProgressInfo info,
  List<section.Section> currentSections,
  String currentCgpa,
  List<CurriculumCourse> suggested,
});

class CgpaCalculatorPage extends StatefulWidget {
  const CgpaCalculatorPage({
    super.key,
    required this.info,
    required this.currentSections,
    required this.currentCgpa,
    required this.suggested,
    required this.onRefresh,
  });

  final ProgressInfo info;
  final List<section.Section> currentSections;
  final String currentCgpa;
  final List<CurriculumCourse> suggested;
  final Future<CgpaInputs?> Function() onRefresh;

  @override
  State<CgpaCalculatorPage> createState() => _CgpaCalculatorPageState();
}

class _CgpaCalculatorPageState extends State<CgpaCalculatorPage> {
  final List<_CurrentCourseDraft> _currentCourses = <_CurrentCourseDraft>[];
  final List<_PlannedCourseDraft> _plannedCourses = <_PlannedCourseDraft>[];
  final List<int> _plannedTerms = <int>[];
  int? _advisedTerm;
  int _savedTerm = 0;
  final List<_CompletedCourseDraft> _completedCourses =
      <_CompletedCourseDraft>[];
  final Map<String, String> _titleByCode = <String, String>{};
  final Map<String, bool> _mandatoryByCode = <String, bool>{};
  final Map<String, double> _creditByCode = <String, double>{};
  late ProgressInfo _info = widget.info;
  late List<section.Section> _sections = widget.currentSections;
  late String _cgpa = widget.currentCgpa;
  late List<CurriculumCourse> _suggested = widget.suggested;
  bool _isRefreshing = false;
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _seed();
    _loadFromStorage();
  }

  void _seed() {
    _buildTitleMap();
    _seedCompletedCourses();
    _seedCurrentCourses();
  }

  Future<void> _refresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      final next = await widget.onRefresh();
      if (!mounted || next == null) return;
      setState(() {
        for (final draft in [..._currentCourses, ..._completedCourses]) {
          draft.dispose();
        }
        _currentCourses.clear();
        _completedCourses.clear();
        _titleByCode.clear();
        _mandatoryByCode.clear();
        _creditByCode.clear();
        _info = next.info;
        _sections = next.currentSections;
        _cgpa = next.currentCgpa;
        _suggested = next.suggested;
        _advisedTerm = null;
        _seed();
      });
      await _loadFromStorage();
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<String> _storageKey() async {
    final studentId = await AppStorage.instance.getString(
      StorageKeys.studentId,
    );
    final trimmed = studentId?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return 'cgpa_calc_data_$trimmed';
    }
    return 'cgpa_calc_data_default';
  }

  Future<void> _saveToStorage() async {
    final currentGrades = <String, String>{};
    for (final draft in _currentCourses) {
      if (draft.codeValue.isNotEmpty && draft.grade != 'A') {
        currentGrades[draft.codeValue] = draft.grade;
      }
    }

    final plannedList = _plannedCourses.map((draft) {
      return {
        'term': draft.term,
        'code': draft.codeValue,
        'title': draft.titleValue,
        'credit': draft.creditValue,
        'grade': draft.grade,
      };
    }).toList();

    final retakeGrades = <String, String>{};
    for (final draft in _completedCourses) {
      if (draft.hasRetakeSelection && draft.codeValue.isNotEmpty) {
        retakeGrades[draft.codeValue] = draft.selectedRetakeGrade!;
      }
    }

    final key = await _storageKey();
    _savedTerm = _currentTerm;
    if (currentGrades.isEmpty &&
        plannedList.isEmpty &&
        retakeGrades.isEmpty &&
        _plannedTerms.isEmpty) {
      await AppStorage.instance.setString(key, '');
      return;
    }

    final payload = jsonEncode({
      'currentGrades': currentGrades,
      'currentTerm': _currentTerm,
      'plannedTerms': _plannedTerms,
      'plannedCourses': plannedList,
      'retakeGrades': retakeGrades,
    });
    await AppStorage.instance.setString(key, payload);
  }

  int get _currentTerm {
    final advised = _advisedTerm;
    if (advised != null && advised > 0) return advised;
    final semesters = {
      for (final draft in _completedCourses)
        if (draft.semesterValue.isNotEmpty) draft.semesterValue,
    };
    final counted = semesters.length + 1;
    return counted > _savedTerm ? counted : _savedTerm;
  }

  int get _nextTerm =>
      _plannedTerms.isEmpty ? _currentTerm + 1 : _plannedTerms.last + 1;

  Future<void> _loadAdvisedTerm() async {
    if (_advisedTerm != null) return;
    try {
      final stored = await RepositoryCache.instance.readStringMap({
        'noOfSemester',
      });
      _advisedTerm = int.tryParse((stored['noOfSemester'] ?? '').trim()) ?? 0;
    } catch (_) {
      _advisedTerm = 0;
    }
  }

  bool _normalizeTerms() {
    final first = _currentTerm + 1;
    var changed = _savedTerm != _currentTerm;
    for (final draft in [..._plannedCourses]) {
      if (draft.term <= 0) {
        draft.term = first;
        changed = true;
      } else if (draft.term < first) {
        _plannedCourses.remove(draft);
        draft.dispose();
        changed = true;
      }
    }
    final terms = {
      for (final term in _plannedTerms)
        if (term >= first) term,
      for (final draft in _plannedCourses) draft.term,
    }.toList()..sort();
    if (terms.length != _plannedTerms.length) changed = true;
    _plannedTerms
      ..clear()
      ..addAll(terms);
    return changed;
  }

  Future<void> _loadFromStorage() async {
    try {
      await _loadAdvisedTerm();
      if (mounted) setState(() {});
      final key = await _storageKey();
      final raw = await AppStorage.instance.getString(key);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;

      final currentGrades = decoded['currentGrades'];
      if (currentGrades is Map) {
        for (final draft in _currentCourses) {
          final saved = currentGrades[draft.codeValue];
          if (saved is String && _gradeOptions.contains(saved)) {
            draft.grade = saved;
          }
        }
      }

      final savedCurrent = decoded['currentTerm'];
      if (savedCurrent is num) _savedTerm = savedCurrent.toInt();

      final savedTerms = decoded['plannedTerms'];
      _plannedTerms.clear();
      if (savedTerms is List) {
        _plannedTerms.addAll(savedTerms.whereType<num>().map((t) => t.toInt()));
      }

      final plannedList = decoded['plannedCourses'];
      if (plannedList is List) {
        for (final draft in _plannedCourses) {
          draft.dispose();
        }
        _plannedCourses.clear();
        for (final item in plannedList) {
          if (item is Map) {
            final code = (item['code'] ?? '').toString();
            final title = (item['title'] ?? '').toString();
            final credit = (item['credit'] ?? '3').toString();
            final grade = (item['grade'] ?? 'A').toString();
            final term = item['term'];
            _plannedCourses.add(
              _PlannedCourseDraft(
                term: term is num ? term.toInt() : 0,
                code: code,
                title: title,
                credit: credit,
                grade: _normalizeGrade(grade),
              ),
            );
          }
        }
      }

      final retakeGrades = decoded['retakeGrades'];
      if (retakeGrades is Map) {
        for (final draft in _completedCourses) {
          final saved = retakeGrades[draft.codeValue];
          if (saved is String && _gradeOptions.contains(saved)) {
            draft.selectedRetakeGrade = saved;
          }
        }
      }

      final changed = _normalizeTerms();
      if (mounted) {
        setState(() {});
      }
      if (changed) await _saveToStorage();
    } catch (_) {}
  }

  bool get _hasCompletedRetakeModifications =>
      _completedCourses.any((draft) => draft.hasRetakeSelection);

  void _resetCompletedRetakes() {
    setState(() {
      for (final draft in _completedCourses) {
        draft.selectedRetakeGrade = null;
      }
    });
    _saveToStorage();
    showAppBanner('All retake courses reset');
  }

  @override
  void dispose() {
    _codeController.dispose();
    _titleController.dispose();
    _searchController.dispose();
    for (final draft in _currentCourses) {
      draft.dispose();
    }
    for (final draft in _plannedCourses) {
      draft.dispose();
    }
    for (final draft in _completedCourses) {
      draft.dispose();
    }
    super.dispose();
  }

  void _buildTitleMap() {
    _mandatoryByCode.addAll(_info.mandatoryByCode);
    for (final course in _info.curriculumCourses) {
      final code = course.code.trim().toUpperCase();
      final title = course.title.trim();
      if (code.isNotEmpty && course.credit > 0) {
        _creditByCode[code] = course.credit.toDouble();
      }
      if (code.isEmpty || title.isEmpty) continue;
      _titleByCode[code] = title;
    }
    for (final course in _info.completedCourses) {
      final code = course.code.trim().toUpperCase();
      final title = course.title.trim();
      if (code.isEmpty || title.isEmpty) continue;
      _titleByCode.putIfAbsent(code, () => title);
    }
  }

  void _seedCompletedCourses() {
    final completed = [..._info.completedCourses]
      ..sort(
        (a, b) => _semesterRank(
          a.semesterSession,
        ).compareTo(_semesterRank(b.semesterSession)),
      );
    for (final course in completed) {
      _completedCourses.add(
        _CompletedCourseDraft(
          code: course.code,
          title: course.title,
          credit: formatCredit(course.credit),
          grade: _normalizeImportedGrade(course.grade),
          gradePoint: course.gradePoint,
          semester: course.semesterSession,
          isRequired: _mandatoryByCode[courseCodeKey(course.code)] ?? false,
        ),
      );
    }
  }

  void _seedCurrentCourses() {
    final seen = <String>{};
    final sorted = [..._sections]
      ..sort((a, b) => compareNaturalText(a.courseCode, b.courseCode));
    for (final item in sorted) {
      final code = item.courseCode.trim().toUpperCase();
      if (code.isEmpty || seen.contains(code)) continue;
      seen.add(code);
      final title = (_titleByCode[code] ?? (item.name ?? '')).trim();
      _currentCourses.add(
        _CurrentCourseDraft(
          code: code,
          title: title,
          credit: item.courseCredit <= 0 ? '' : '${item.courseCredit}',
          isRequired: _mandatoryByCode[courseCodeKey(code)] ?? true,
        ),
      );
    }
    for (final item in _info.inProgressCourses) {
      final code = item.code.trim().toUpperCase();
      if (code.isEmpty || seen.contains(code)) continue;
      seen.add(code);
      final title = (_titleByCode[code] ?? item.title).trim();
      _currentCourses.add(
        _CurrentCourseDraft(
          code: code,
          title: title,
          credit: item.credit <= 0 ? '' : '${item.credit}',
          isRequired: _mandatoryByCode[courseCodeKey(code)] ?? true,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final expectedResult = _buildExpectedResult();
    return AppPageScaffold(
      title: 'CGPA',
      subtitle: 'Grade Calculator',
      icon: Icons.calculate_outlined,
      actions: [
        AppRefreshButton(onPressed: _refresh, isLoading: _isRefreshing),
      ],
      body: ListView(
        padding: kPageListPadding,
        children: [
          _buildSummaryCard(context, expectedResult),
          const Gap(16),
          _buildSectionHeader(
            context,
            title: 'Current Courses',
            subtitle: _termLabel(_currentTerm, _currentCourses),
          ),
          const Gap(12),
          ..._currentCourses.map((draft) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildCurrentCourseCard(context, draft),
            );
          }),
          const Gap(16),
          _buildSectionHeader(
            context,
            title: 'Planned Courses',
            subtitle: _plannedSummary(),
            trailing: AppActionButton(
              onPressed: _addTerm,
              icon: Icons.add_rounded,
              label: 'Add Semester',
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
          ),
          const Gap(12),
          if (_plannedTerms.isEmpty && _extraRetakeCourses.isEmpty)
            _buildAddCoursesCard(
              label: 'Plan ${ordinalWord(_nextTerm)} Semester',
              onTap: _addTerm,
            ),
          for (final term in _plannedTerms) ..._buildTermSection(context, term),
          ..._extraRetakeCourses.map((draft) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildRetakeCourseCard(context, draft),
            );
          }),
          const Gap(16),
          const AppSectionTitle(title: 'Completed Courses'),
          const Gap(12),
          ..._completedCourses.map((draft) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildCompletedCourseCard(context, draft),
            );
          }),
          if (_hasCompletedRetakeModifications)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Center(
                child: AppActionButton(
                  onPressed: _resetCompletedRetakes,
                  icon: Icons.refresh_rounded,
                  iconSize: 16,
                  label: 'Reset Retake Courses',
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  borderRadius: 14,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(
    BuildContext context, {
    required String title,
    String? subtitle,
    Widget? trailing,
  }) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppSectionTitle(title: title),
              if (subtitle != null && subtitle.isNotEmpty) ...[
                const Gap(2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppPalette.textSecondary(context),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const Gap(12), trailing],
      ],
    );
  }

  Widget _buildAddCoursesCard({
    required String label,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AppCard(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppIcon(
                    Icons.add_circle_outline_rounded,
                    size: 18,
                    color: AppPalette.primary,
                  ),
                  const Gap(8),
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: AppPalette.primary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildTermSection(BuildContext context, int term) {
    final courses = _plannedCourses
        .where((draft) => draft.term == term)
        .toList();
    final name = ordinalWord(term);
    return [
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$name Semester',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.textPrimary(context),
                  ),
                ),
                const Gap(2),
                Text(
                  courses.isEmpty
                      ? 'No courses yet'
                      : _termStats(term, courses),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppPalette.textSecondary(context),
                  ),
                ),
              ],
            ),
          ),
          const Gap(8),
          AppGlassIconButton(
            icon: Icons.add_rounded,
            tooltip: 'Add Course',
            onTap: () => _showAddPlannedCourseSheet(term),
          ),
          const Gap(8),
          AppGlassIconButton(
            icon: Icons.delete_outline_rounded,
            tooltip: 'Delete Semester',
            color: AppPalette.danger,
            onTap: () => _removeTerm(term),
          ),
        ],
      ),
      const Gap(10),
      if (courses.isEmpty)
        _buildAddCoursesCard(
          label: 'Add from wishlist or next semester',
          onTap: () => _showAddPlannedCourseSheet(term),
        ),
      for (final draft in courses)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _buildPlannedCourseCard(context, draft),
        ),
      const Gap(4),
    ];
  }

  ({double credits, double gpa}) _termGpa(Iterable<_CurrentCourseDraft> list) {
    var credits = 0.0;
    var qualityPoints = 0.0;
    for (final draft in list) {
      final snapshot = draft.toSnapshot();
      if (!snapshot.countsToGpa) continue;
      credits += snapshot.credit;
      qualityPoints += snapshot.qualityPoints;
    }
    return (credits: credits, gpa: credits <= 0 ? 0 : qualityPoints / credits);
  }

  String _termStats(int term, Iterable<_CurrentCourseDraft> list) {
    final stats = _termGpa(list);
    final cgpa = _buildExpectedResult(throughTerm: term).expectedCgpa;
    final parts = [
      if (stats.credits > 0) 'GPA ${stats.gpa.toStringAsFixed(2)}',
      'CGPA ${cgpa.toStringAsFixed(2)}',
      creditLabel(stats.credits),
    ];
    return parts.join('  •  ');
  }

  String _termLabel(int term, Iterable<_CurrentCourseDraft> list) {
    final name = '${ordinalWord(term)} Semester';
    if (list.isEmpty) return name;
    return '$name  •  ${_termStats(term, list)}';
  }

  Future<void> _addTerm() async {
    final term = _nextTerm;
    setState(() => _plannedTerms.add(term));
    _saveToStorage();
    await _showAddPlannedCourseSheet(term);
  }

  Future<bool> _removeTerm(int term) {
    final courses = _plannedCourses
        .where((draft) => draft.term == term)
        .toList();
    final name = '${ordinalWord(term)} Semester';
    return showAppConfirmationWithActionDialog(
      context,
      icon: Icons.delete_outline_rounded,
      title: 'Delete Semester',
      message: courses.isEmpty
          ? 'Delete the $name plan?'
          : 'Delete the $name plan and its ${courses.length} ${courses.length == 1 ? 'course' : 'courses'}?',
      confirmLabel: 'Delete',
      confirmColor: AppPalette.danger,
      onConfirm: () async {
        setState(() {
          for (final draft in courses) {
            _plannedCourses.remove(draft);
            draft.dispose();
          }
          _plannedTerms.remove(term);
          for (var i = 0; i < _plannedTerms.length; i++) {
            if (_plannedTerms[i] > term) _plannedTerms[i] -= 1;
          }
          for (final draft in _plannedCourses) {
            if (draft.term > term) draft.term -= 1;
          }
        });
        _saveToStorage();
        showAppBanner('Deleted $name');
      },
    );
  }

  List<_CompletedCourseDraft> get _selectedRetakeCourses {
    final list = _completedCourses
        .where((draft) => draft.hasRetakeSelection)
        .toList();
    list.sort((a, b) => compareNaturalText(a.codeValue, b.codeValue));
    return list;
  }

  List<_CompletedCourseDraft> get _extraRetakeCourses {
    final taken = {
      for (final draft in [..._currentCourses, ..._plannedCourses])
        draft.codeValue,
    };
    final seen = <String>{};
    return [
      for (final draft in _selectedRetakeCourses)
        if (!taken.contains(draft.codeValue) && seen.add(draft.codeValue))
          draft,
    ];
  }

  Future<void> _pickCompletedRetake(_CompletedCourseDraft draft) async {
    final selected = await _pickGrade(
      courseCode: draft.codeValue,
      subtitle: 'Choose retake grade',
      currentGrade: draft.selectedRetakeGrade ?? draft.completedGrade,
      resetGrade: draft.completedGrade,
      isRetake: true,
    );
    if (!mounted || selected == null) return;
    final wasReset = selected == draft.completedGrade;
    setState(() {
      draft.selectedRetakeGrade = wasReset ? null : selected;
    });
    _saveToStorage();
    showAppBanner(
      wasReset
          ? '${draft.codeValue} retake reset'
          : '${draft.codeValue} retake set to $selected',
    );
  }

  Widget _buildRetakeCourseCard(
    BuildContext context,
    _CompletedCourseDraft draft,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => _pickCompletedRetake(draft),
      child: AppCard(
        child: Row(
          children: [
            Expanded(
              child: _buildCourseCard(
                badgeLabel: draft.selectedRetakeGrade ?? draft.completedGrade,
                codeLine: draft.codeValue,
                titleLine: draft.titleValue,
                creditLine: draft.creditValue,
                statusLabel: 'Retake',
                statusColor: AppPalette.info,
                trailingNote: 'Was ${draft.completedGrade}',
              ),
            ),
            const Gap(4),
            IconButton(
              onPressed: () {
                setState(() {
                  for (final item in _completedCourses) {
                    if (item.codeValue == draft.codeValue) {
                      item.selectedRetakeGrade = null;
                    }
                  }
                });
                _saveToStorage();
                showAppBanner('${draft.codeValue} retake removed');
              },
              icon: AppIcon(
                Icons.delete_outline_rounded,
                size: 20,
                color: AppPalette.textSecondary(context),
              ),
              tooltip: 'Remove',
            ),
          ],
        ),
      ),
    );
  }

  Set<String> get _completedEffectiveCodes {
    final codes = <String>{};
    for (final draft in _completedCourses) {
      final snapshot = draft.toCompletedSnapshot();
      if (!snapshot.countsToGpa || snapshot.code.isEmpty) continue;
      codes.add(snapshot.code);
    }
    return codes;
  }

  Widget _buildSummaryCard(
    BuildContext context,
    _ExpectedResult expectedResult,
  ) {
    final delta = expectedResult.cgpaDelta;
    final deltaValue = delta.abs().clamp(0.0, 1.0);
    final deltaColor = delta >= 0 ? AppPalette.accent : AppPalette.warning;
    final stats = <({String title, String value})>[
      (title: 'Current', value: expectedResult.currentCgpaLabel),
      (title: 'Expected', value: expectedResult.expectedCgpaLabel),
      (
        title: 'Delta',
        value:
            '${expectedResult.cgpaDelta >= 0 ? '+' : ''}${expectedResult.cgpaDelta.toStringAsFixed(3)}',
      ),
      (title: 'Round Up', value: expectedResult.roundUpCgpaLabel),
      (title: 'Courses', value: '${expectedResult.evaluatedCourseCount}'),
      (title: 'Retakes', value: '${expectedResult.retakeCount}'),
      (title: 'Credits', value: formatCredit(expectedResult.selectedCredits)),
      (
        title: 'Term GPA',
        value: expectedResult.selectedCredits > 0
            ? expectedResult.selectedGpa.toStringAsFixed(2)
            : '-',
      ),
    ];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Summary',
            style: TextStyle(
              color: AppPalette.textPrimary(context),
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Gap(12),
          MetricStrip(stats: stats),
          const Gap(12),
          Row(
            children: [
              Expanded(
                child: SimpleProgressBar(value: deltaValue, color: deltaColor),
              ),
              const Gap(12),
              Text(
                '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(3)}',
                style: TextStyle(
                  color: deltaColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickDraftGrade(
    _CurrentCourseDraft draft, {
    required bool isRetake,
  }) async {
    final selected = await _pickGrade(
      courseCode: draft.codeValue,
      subtitle: 'Choose expected grade',
      currentGrade: draft.grade,
      isRetake: isRetake,
    );
    if (!mounted || selected == null) return;
    setState(() {
      draft.grade = selected;
    });
    _saveToStorage();
    showAppBanner('${draft.codeValue} grade set to $selected');
  }

  Future<bool> _removePlanned(_PlannedCourseDraft draft) {
    return showAppConfirmationWithActionDialog(
      context,
      icon: Icons.delete_outline_rounded,
      title: 'Remove Course',
      message: 'Remove ${draft.codeValue} from planned courses?',
      confirmLabel: 'Remove',
      confirmColor: AppPalette.danger,
      onConfirm: () async {
        setState(() => _plannedCourses.remove(draft));
        draft.dispose();
        _saveToStorage();
        showAppBanner('Removed ${draft.codeValue}');
      },
    );
  }

  Widget _sheetTextField(
    TextEditingController controller, {
    required TextCapitalization capitalization,
    required String label,
    required String hint,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    return TextField(
      controller: controller,
      textCapitalization: capitalization,
      style: TextStyle(color: textPrimary),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: TextStyle(color: textSecondary),
        hintStyle: TextStyle(color: textSecondary.withValues(alpha: 0.6)),
        isDense: true,
        filled: AppGlass.enabled ? true : null,
        fillColor: AppGlass.enabled ? AppGlass.fill(context) : null,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: AppGlass.enabled
                ? AppGlass.rim(context)
                : textSecondary.withValues(alpha: 0.24),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppPalette.primary),
        ),
      ),
    );
  }

  Widget _choiceWrap(
    Iterable<String> options, {
    required String? selected,
    required ValueChanged<String> onSelected,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final option in options)
          AppSelectChip(
            label: option,
            selected: selected == option,
            showArrow: false,
            onTap: () => onSelected(option),
          ),
      ],
    );
  }

  Widget _buildCurrentCourseCard(
    BuildContext context,
    _CurrentCourseDraft draft,
  ) {
    final isRetake = _completedEffectiveCodes.contains(draft.codeValue);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => _pickDraftGrade(draft, isRetake: isRetake),
      child: AppCard(
        child: _buildCourseCard(
          badgeLabel: draft.grade,
          codeLine: draft.codeValue,
          titleLine: draft.titleValue,
          creditLine: draft.creditValue,
          statusLabel: isRetake
              ? 'Retake'
              : (draft.isRequired ? 'Required' : 'Elective'),
          statusColor: isRetake
              ? AppPalette.info
              : (draft.isRequired ? AppPalette.warning : AppPalette.accent),
        ),
      ),
    );
  }

  Widget _buildPlannedCourseCard(
    BuildContext context,
    _PlannedCourseDraft draft,
  ) {
    final isRetake = _completedEffectiveCodes.contains(draft.codeValue);
    return Dismissible(
      key: ValueKey(draft),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => _removePlanned(draft),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: AppPalette.danger.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(18),
        ),
        child: const AppIcon(
          Icons.delete_outline_rounded,
          color: AppPalette.danger,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _pickDraftGrade(draft, isRetake: isRetake),
        child: AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SectionBadge(
                label: draft.grade,
                color: AppPalette.primary,
                size: 40,
                fontSize: 13,
              ),
              const Gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      draft.codeValue.isEmpty
                          ? 'Custom Course'
                          : draft.codeValue,
                      style: TextStyle(
                        color: AppPalette.textPrimary(context),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Gap(2),
                    Text(
                      draft.titleValue.isEmpty
                          ? 'Planned Course'
                          : displayTitle(draft.titleValue),
                      style: TextStyle(
                        color: AppPalette.textSecondary(context),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const Gap(8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    creditLabel(double.tryParse(draft.creditValue) ?? 3),
                    style: TextStyle(
                      color: AppPalette.textPrimary(context),
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Gap(2),
                  Text(
                    isRetake ? 'Retake' : 'Planned',
                    style: TextStyle(
                      color: isRetake ? AppPalette.info : AppPalette.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const Gap(4),
              IconButton(
                onPressed: () => _removePlanned(draft),
                icon: AppIcon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: AppPalette.textSecondary(context),
                ),
                tooltip: 'Remove',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<List<_CourseOption>> _loadWishlistOptions() async {
    final byCode = <String, _CourseOption>{};
    for (final key in [
      StorageKeys.wishlistCourses,
      StorageKeys.wishlistQueue,
    ]) {
      try {
        final raw = await AppStorage.instance.getString(key);
        if (raw == null || raw.trim().isEmpty) continue;
        final decoded = jsonDecode(raw);
        if (decoded is! List) continue;
        for (final item in decoded.whereType<Map>()) {
          final code = _optionCode('${item['code'] ?? ''}');
          if (code.isEmpty) continue;
          final name = '${item['name'] ?? ''}'.trim();
          final credit = item['credit'];
          byCode.putIfAbsent(
            code,
            () => _CourseOption(
              code: code,
              title: name.isNotEmpty ? name : (_titleByCode[code] ?? ''),
              credit: credit is num && credit > 0
                  ? credit.toDouble()
                  : (_creditByCode[code] ?? 3),
            ),
          );
        }
      } catch (_) {}
    }
    for (final course in _suggested) {
      final code = _optionCode(course.code);
      if (code.isEmpty) continue;
      byCode.putIfAbsent(
        code,
        () => _CourseOption(
          code: code,
          title: _titleByCode[code] ?? course.title.trim(),
          credit: course.credit > 0 ? course.credit.toDouble() : 3,
        ),
      );
    }
    return _rankOptions(byCode.values);
  }

  List<_CourseOption> _rankOptions(Iterable<_CourseOption> options) {
    final current = {for (final draft in _currentCourses) draft.codeValue};
    final retakes = _completedEffectiveCodes;
    int rank(_CourseOption option) {
      if (!_titleByCode.containsKey(option.code)) return 3;
      if (retakes.contains(option.code)) return 1;
      return (_mandatoryByCode[courseCodeKey(option.code)] ?? false) ? 0 : 2;
    }

    return options.where((option) => !current.contains(option.code)).toList()
      ..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0 ? byRank : compareNaturalText(a.code, b.code);
      });
  }

  Future<({String label, List<_CourseOption> options})?>
  _loadNextSemesterOptions() async {
    try {
      final service = SeatStatusService();
      final details = await service.preloadData();
      final id = service.liveSemesterId;
      final label = service.liveSemesterLabel;
      if (id == null || label == null) return null;
      final byCode = <String, _CourseOption>{};
      for (final item in details.values) {
        if (item.semesterSessionId != id || item.parentSectionId != null) {
          continue;
        }
        final code = _optionCode(item.courseCode);
        if (code.isEmpty) continue;
        final credit = item.courseCredit > 0
            ? item.courseCredit.toDouble()
            : (_creditByCode[code] ?? 0.0);
        if (credit <= 0) continue;
        byCode.putIfAbsent(
          code,
          () => _CourseOption(
            code: code,
            title: _titleByCode[code] ?? displayTitle(item.courseName),
            credit: credit,
          ),
        );
      }
      if (byCode.isEmpty) return null;
      return (label: label, options: _rankOptions(byCode.values));
    } catch (_) {
      return null;
    }
  }

  String _optionCode(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), '').toUpperCase();

  void _addPlanned(_PlannedCourseDraft draft) {
    setState(() => _plannedCourses.add(draft));
    _saveToStorage();
    showAppBanner('Added ${draft.codeValue}');
  }

  void _removePlannedCode(String code) {
    final draft = _plannedCourses
        .where((item) => item.codeValue == code)
        .firstOrNull;
    if (draft == null) return;
    setState(() => _plannedCourses.remove(draft));
    draft.dispose();
    _saveToStorage();
    showAppBanner('Removed $code');
  }

  Widget _sheetLabel(String text, Color color) {
    return Text(
      text,
      style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600),
    );
  }

  Widget _optionTile(
    BuildContext context,
    _CourseOption option, {
    required int term,
    required VoidCallback onTap,
  }) {
    final planned = _plannedCourses
        .where((item) => item.codeValue == option.code)
        .firstOrNull;
    final isCurrent = _currentCourses.any(
      (item) => item.codeValue == option.code,
    );
    final isRetake = _completedEffectiveCodes.contains(option.code);
    final isRequired = _mandatoryByCode[courseCodeKey(option.code)] ?? false;
    final (String status, Color color) = isCurrent
        ? ('Current', AppPalette.textSecondary(context))
        : planned != null
        ? (
            planned.term == term ? 'Added' : ordinalWord(planned.term),
            AppPalette.accent,
          )
        : isRetake
        ? ('Retake', AppPalette.info)
        : !_titleByCode.containsKey(option.code)
        ? ('Outside', AppPalette.textSecondary(context))
        : (
            isRequired ? 'Required' : 'Elective',
            CourseRow.requirementColor(isRequired),
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: isCurrent ? null : onTap,
        child: AppCard(
          child: CourseRow(
            badge: planned?.grade ?? '+',
            badgeColor: planned != null
                ? AppPalette.accent
                : AppPalette.primary,
            code: option.code,
            title: option.title,
            credit: creditLabel(option.credit),
            status: status,
            statusColor: color,
          ),
        ),
      ),
    );
  }

  Future<void> _showAddPlannedCourseSheet(int term) async {
    const customSource = 'Custom';
    const chunk = 24;
    final codeController = _codeController..clear();
    final titleController = _titleController..clear();
    final searchController = _searchController..clear();
    var selectedCredit = '3';
    var selectedGrade = 'A';
    var query = '';
    var visible = chunk;
    VoidCallback? onSearch;
    final creditOptions = [
      '1',
      '1.5',
      '2',
      '3',
      '4',
      '4.5',
      '6',
      '8',
      '10',
      '12',
      '18',
    ];

    try {
      final wishlist = await _loadWishlistOptions();
      final next = await _loadNextSemesterOptions();
      if (!mounted) return;
      final sources = <String, List<_CourseOption>>{
        if (wishlist.isNotEmpty) 'Wishlist': wishlist,
        if (next != null) next.label: next.options,
      };
      var source = sources.keys.firstOrNull ?? customSource;

      await showAppBottomSheet<void>(
        context,
        title: 'Add Planned Course',
        subtitle: '${ordinalWord(term)} Semester',
        initialChildSize: 0.9,
        builder: (sheetContext, textPrimary, textSecondary) {
          return StatefulBuilder(
            builder: (dialogContext, setDialogState) {
              if (onSearch == null) {
                onSearch = () {
                  if (query == searchController.text) return;
                  setDialogState(() {
                    query = searchController.text;
                    visible = chunk;
                  });
                };
                searchController.addListener(onSearch!);
              }
              final dragController = bottomSheetScrollController(sheetContext);
              final isCustom = source == customSource;
              final options = sources[source] ?? const <_CourseOption>[];
              final needle = query.trim().toUpperCase();
              final compact = _optionCode(needle);
              final filtered = needle.isEmpty
                  ? options
                  : options
                        .where(
                          (item) =>
                              item.code.contains(compact) ||
                              item.title.toUpperCase().contains(needle),
                        )
                        .toList();
              final shown = filtered.take(visible).toList();
              return ListView(
                controller: dragController,
                physics: const ClampingScrollPhysics(),
                padding: const EdgeInsets.only(top: 10, bottom: 24),
                children: [
                  AppChipRow(
                    children: [
                      for (final key in [...sources.keys, customSource])
                        AppSelectChip(
                          label: key,
                          selected: source == key,
                          showArrow: false,
                          onTap: () => setDialogState(() {
                            source = key;
                            visible = chunk;
                          }),
                        ),
                    ],
                  ),
                  const Gap(16),
                  if (isCustom) ...[
                    _sheetTextField(
                      codeController,
                      capitalization: TextCapitalization.characters,
                      label: 'Course Code',
                      hint: 'e.g. CSE421',
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                    ),
                    const Gap(12),
                    _sheetTextField(
                      titleController,
                      capitalization: TextCapitalization.words,
                      label: 'Course Title (Optional)',
                      hint: 'e.g. Computer Networks',
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                    ),
                    const Gap(16),
                    _sheetLabel('Credits', textPrimary),
                    const Gap(8),
                    _choiceWrap(
                      creditOptions,
                      selected: selectedCredit,
                      onSelected: (value) =>
                          setDialogState(() => selectedCredit = value),
                    ),
                    const Gap(16),
                  ],
                  _sheetLabel('Expected Grade', textPrimary),
                  const Gap(8),
                  _choiceWrap(
                    _gradeOptions.take(13),
                    selected: selectedGrade,
                    onSelected: (value) =>
                        setDialogState(() => selectedGrade = value),
                  ),
                  const Gap(16),
                  if (isCustom)
                    AppActionButton(
                      onPressed: () {
                        final rawCode = codeController.text.trim();
                        _addPlanned(
                          _PlannedCourseDraft(
                            term: term,
                            code: rawCode.isEmpty
                                ? 'PLANNED ${_plannedCourses.length + 1}'
                                : rawCode.toUpperCase(),
                            title: titleController.text.trim(),
                            credit: selectedCredit,
                            grade: selectedGrade,
                          ),
                        );
                        Navigator.of(sheetContext).pop();
                      },
                      outlined: false,
                      label: 'Add Course',
                      backgroundColor: AppPalette.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      borderRadius: 14,
                      fontSize: 15,
                    )
                  else ...[
                    AppSearchField(
                      controller: searchController,
                      hintText: 'Search $source',
                      query: query,
                    ),
                    const Gap(12),
                    if (filtered.isEmpty)
                      AppCard(
                        child: Text(
                          'No matching courses.',
                          style: TextStyle(color: textSecondary),
                        ),
                      ),
                    for (final option in shown)
                      _optionTile(
                        sheetContext,
                        option,
                        term: term,
                        onTap: () {
                          final existing = _plannedCourses
                              .where((item) => item.codeValue == option.code)
                              .firstOrNull;
                          if (existing == null) {
                            _addPlanned(
                              _PlannedCourseDraft(
                                term: term,
                                code: option.code,
                                title: option.title,
                                credit: formatCredit(option.credit),
                                grade: selectedGrade,
                              ),
                            );
                          } else if (existing.term == term) {
                            _removePlannedCode(option.code);
                          } else {
                            setState(() => existing.term = term);
                            _saveToStorage();
                            showAppBanner(
                              'Moved ${option.code} to ${ordinalWord(term)}',
                            );
                          }
                          setDialogState(() {});
                        },
                      ),
                    buildStepButtons(
                      shown: shown.length,
                      total: filtered.length,
                      initial: chunk,
                      onChanged: (count) =>
                          setDialogState(() => visible = count),
                    ),
                  ],
                  const Gap(16),
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => openExternalUrl(
                      'https://www.bracu.ac.bd/academics/policies-and-procedures',
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: AppGlass.decorate(
                        context,
                        BoxDecoration(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: textSecondary.withValues(alpha: 0.24),
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Official BRAC University Policies & Procedures:',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Gap(8),
                          Text(
                            '1. Retake Policy (for courses with an "F" grade):\n"The best of the grades received is counted for the calculation of the CGPA."',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              height: 1.35,
                            ),
                          ),
                          const Gap(8),
                          Text(
                            '2. Repeat Policy (for grade improvement):\n"A student may repeat a course once in order to improve the grade, however, s/he must repeat the course within 2 semesters of the initial enrollment on the course. There will not be any cap on the grade of the repeated course and the latest grade earned would be counted for the CGPA calculation."',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      if (onSearch case final listener?) {
        searchController.removeListener(listener);
      }
    }
  }

  Widget _buildCompletedCourseCard(
    BuildContext context,
    _CompletedCourseDraft draft,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => _pickCompletedRetake(draft),
      child: AppCard(
        child: _buildCourseCard(
          badgeLabel: draft.completedGrade,
          codeLine: draft.semesterValue.isEmpty
              ? draft.codeValue
              : '${draft.codeValue} • ${formatSemesterTitle(draft.semesterValue)}',
          titleLine: draft.titleValue,
          creditLine: draft.creditValue,
          statusLabel: draft.isRequired ? 'Required' : 'Elective',
          statusColor: draft.isRequired
              ? AppPalette.warning
              : AppPalette.accent,
          trailingNote: draft.hasRetakeSelection
              ? 'Retake: ${draft.selectedRetakeGrade}'
              : null,
        ),
      ),
    );
  }

  Widget _buildCourseCard({
    required String badgeLabel,
    required String codeLine,
    required String titleLine,
    required String creditLine,
    required String statusLabel,
    required Color statusColor,
    String? trailingNote,
  }) {
    final resolvedCode = codeLine.trim().isEmpty ? '--' : codeLine.trim();
    final resolvedTitle = titleLine.trim().isEmpty
        ? resolvedCode
        : titleLine.trim();
    final resolvedCredit = creditLine.trim().isEmpty ? '--' : creditLine.trim();
    return CourseRow(
      badge: badgeLabel,
      code: resolvedCode,
      title: resolvedTitle,
      credit: switch (double.tryParse(resolvedCredit)) {
        final value? => creditLabel(value),
        null => '$resolvedCredit Credits',
      },
      status: statusLabel,
      statusColor: statusColor,
      note: trailingNote?.trim() ?? '',
    );
  }

  String? _plannedSummary() {
    var credits = 0.0;
    var qualityPoints = 0.0;
    for (final draft in _plannedCourses) {
      final snapshot = draft.toSnapshot();
      if (!snapshot.countsToGpa) continue;
      credits += snapshot.credit;
      qualityPoints += snapshot.qualityPoints;
    }
    if (credits <= 0) return null;
    return 'GPA ${(qualityPoints / credits).toStringAsFixed(2)}  •  ${creditLabel(credits)}';
  }

  _ExpectedResult _buildExpectedResult({int? throughTerm}) {
    final planned = throughTerm == null
        ? _plannedCourses
        : _plannedCourses.where((draft) => draft.term <= throughTerm).toList();
    final baseline = _buildBaseline();
    var selectedCredits = 0.0;
    var selectedQualityPoints = 0.0;
    var totalCredits = baseline.totalCredits;
    var totalQualityPoints = baseline.qualityPoints;
    final manualRetakeByCode = {
      for (final draft in _selectedRetakeCourses) draft.codeValue: draft,
    };
    final autoRetakeByCode = <String, _CourseSnapshot>{};
    final drafts = <_CurrentCourseDraft>[..._currentCourses, ...planned];
    for (final draft in drafts) {
      final snapshot = draft.toSnapshot();
      if (!snapshot.countsToGpa || snapshot.code.isEmpty) continue;
      if (!baseline.effectiveByCode.containsKey(snapshot.code)) continue;
      autoRetakeByCode[snapshot.code] = snapshot;
    }
    final retakeCodes = <String>{
      ...manualRetakeByCode.keys,
      ...autoRetakeByCode.keys,
    };

    for (final code in retakeCodes) {
      final completedSnapshot = baseline.effectiveByCode[code];
      if (completedSnapshot == null || !completedSnapshot.countsToGpa) {
        continue;
      }
      final manualDraft = manualRetakeByCode[code];
      final retakeSnapshot =
          autoRetakeByCode[code] ?? manualDraft?.toRetakeSnapshot();
      if (retakeSnapshot == null || !retakeSnapshot.countsToGpa) continue;

      selectedCredits += retakeSnapshot.credit;
      selectedQualityPoints += retakeSnapshot.qualityPoints;
      totalQualityPoints +=
          retakeSnapshot.qualityPoints - completedSnapshot.qualityPoints;
    }

    for (final draft in drafts) {
      final snapshot = draft.toSnapshot();
      if (!snapshot.countsToGpa) continue;
      if (retakeCodes.contains(snapshot.code)) continue;
      selectedCredits += snapshot.credit;
      selectedQualityPoints += snapshot.qualityPoints;
      totalCredits += snapshot.credit;
      totalQualityPoints += snapshot.qualityPoints;
    }

    final evaluatedCourseCount =
        _currentCourses.length + planned.length + _extraRetakeCourses.length;
    final retakeCount = retakeCodes.length;

    final currentCgpa = baseline.cgpa;
    final expectedCgpa = totalCredits <= 0
        ? 0.0
        : totalQualityPoints / totalCredits;
    final selectedGpa = selectedCredits <= 0
        ? 0.0
        : selectedQualityPoints / selectedCredits;
    return _ExpectedResult(
      currentCgpa: currentCgpa,
      expectedCgpa: expectedCgpa,
      selectedGpa: selectedGpa,
      cgpaDelta: expectedCgpa - currentCgpa,
      selectedCredits: selectedCredits,
      usedOfficialCgpa: baseline.usedOfficialCgpa,
      retakeCount: retakeCount,
      evaluatedCourseCount: evaluatedCourseCount,
    );
  }

  _Baseline _buildBaseline() {
    final effectiveByCode = <String, _CourseSnapshot>{};
    for (final draft in _completedCourses) {
      final snapshot = draft.toCompletedSnapshot();
      if (!snapshot.countsToGpa || snapshot.code.isEmpty) continue;
      effectiveByCode[snapshot.code] = snapshot;
    }

    var derivedCredits = 0.0;
    var derivedQualityPoints = 0.0;
    for (final snapshot in effectiveByCode.values) {
      derivedCredits += snapshot.credit;
      derivedQualityPoints += snapshot.qualityPoints;
    }

    final officialCgpa = double.tryParse(_cgpa.trim());
    final usedOfficialCgpa = officialCgpa != null && derivedCredits > 0;
    final cgpa = usedOfficialCgpa
        ? officialCgpa
        : (derivedCredits <= 0 ? 0.0 : derivedQualityPoints / derivedCredits);
    final qualityPoints = cgpa * derivedCredits;

    return _Baseline(
      cgpa: cgpa,
      totalCredits: derivedCredits,
      qualityPoints: qualityPoints,
      effectiveByCode: effectiveByCode,
      usedOfficialCgpa: usedOfficialCgpa,
    );
  }

  Future<String?> _pickGrade({
    required String courseCode,
    required String subtitle,
    required String currentGrade,
    String? resetGrade,
    bool isRetake = false,
  }) {
    return showAppBottomSheet<String>(
      context,
      title: courseCode.isEmpty ? 'Select grade' : courseCode,
      subtitle: subtitle,
      initialChildSize: 0.64,
      actions: [
        if (resetGrade != null)
          AppSheetIconButton(
            onPressed: () => Navigator.of(context).pop(resetGrade),
            icon: Icons.refresh_rounded,
            tooltip: 'Reset',
          ),
      ],
      builder: (sheetContext, textPrimary, textSecondary) {
        final dragController = bottomSheetScrollController(sheetContext);
        return ListView(
          controller: dragController,
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _choiceWrap(
              _gradeOptions,
              selected: currentGrade,
              onSelected: (value) => Navigator.of(sheetContext).pop(value),
            ),
            const Gap(12),
            _buildGradeGuideLegend(sheetContext, textPrimary, textSecondary),
          ],
        );
      },
    );
  }

  int _semesterRank(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return -1;
    final numeric = int.tryParse(cleaned);
    if (numeric != null) return numeric;
    final lower = cleaned.toLowerCase();
    final yearMatch = RegExp(r'(19|20)\d{2}').firstMatch(lower);
    final year = yearMatch == null ? 0 : int.tryParse(yearMatch.group(0)!) ?? 0;
    var season = 0;
    if (lower.contains('spring')) {
      season = 1;
    } else if (lower.contains('summer')) {
      season = 2;
    } else if (lower.contains('fall')) {
      season = 3;
    }
    return (year * 10) + season;
  }
}
