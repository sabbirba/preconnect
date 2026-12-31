import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/api/course_parts.dart';
import 'package:preconnect/api/repository_cache.dart';
import 'package:preconnect/api/seat_status.dart';
import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/model/past_marks.dart';
import 'package:preconnect/model/picked_grades.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart' as section;
import 'package:preconnect/pages/shared_widgets/metric_tile.dart';
import 'package:preconnect/pages/shared_widgets/course_tile.dart';
import 'package:preconnect/pages/shared_widgets/code_import.dart';
import 'package:preconnect/pages/shared_widgets/code_share.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/account_seal.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/cdn_cache.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/string_utils.dart';

part 'shared_widgets/cgpa_marks.dart';
part 'shared_widgets/cgpa_models.dart';
part 'shared_widgets/cgpa_past.dart';
part 'shared_widgets/cgpa_trend.dart';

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
  double? _targetCgpa;
  Map<String, dynamic> _otherMarks = <String, dynamic>{};
  PastMarks _pastMarks = <String, Map<String, dynamic>>{};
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
  final TextEditingController _typeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _seed();
    CdnJsonCache.revision.addListener(_onPartsChanged);
    unawaited(_start());
  }

  Future<void> _start() async {
    await _loadFromStorage();
    await CourseParts.load();
    _onPartsChanged();
  }

  void _onPartsChanged() {
    if (!mounted) return;
    var changed = false;
    for (final draft in _currentCourses) {
      if (draft.followSplit()) changed = true;
    }
    setState(() {});
    if (changed) unawaited(_saveToStorage());
  }

  void _seed() {
    _buildTitleMap();
    _seedCompletedCourses();
    _seedCurrentCourses();
  }

  void _reseed() {
    for (final draft in [..._currentCourses, ..._completedCourses]) {
      draft.dispose();
    }
    _currentCourses.clear();
    _completedCourses.clear();
    _titleByCode.clear();
    _mandatoryByCode.clear();
    _creditByCode.clear();
    _seed();
  }

  Future<void> _refresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      unawaited(CourseParts.source.refresh(force: true));
      final next = await widget.onRefresh();
      if (!mounted || next == null) return;
      setState(() {
        _info = next.info;
        _sections = next.currentSections;
        _cgpa = next.currentCgpa;
        _suggested = next.suggested;
        _advisedTerm = null;
        _reseed();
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

    final courseMarks = <String, dynamic>{
      ..._otherMarks,
      for (final draft in _currentCourses)
        if (draft.marks case final marks?)
          draft.codeValue: {
            'session': draft.sessionId,
            if (draft.titleValue.isNotEmpty) 'title': draft.titleValue,
            if (draft.creditValue.isNotEmpty) 'credit': draft.creditValue,
            'picked': draft.gradePicked,
            'own': draft.ownParts,
            'parts': marks.toJson(),
          },
    };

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
        courseMarks.isEmpty &&
        plannedList.isEmpty &&
        retakeGrades.isEmpty &&
        _plannedTerms.isEmpty &&
        _targetCgpa == null &&
        _pastMarks.isEmpty) {
      await AppStorage.instance.setString(key, '');
      return;
    }

    final payload = jsonEncode({
      'currentGrades': currentGrades,
      'gradeSessions': {
        for (final draft in _currentCourses)
          if (currentGrades.containsKey(draft.codeValue) && draft.sessionId > 0)
            draft.codeValue: draft.sessionId,
      },
      'courseMarks': courseMarks,
      'currentTerm': _currentTerm,
      'plannedTerms': _plannedTerms,
      'plannedCourses': plannedList,
      'retakeGrades': retakeGrades,
      'targetCgpa': ?_targetCgpa,
      if (_pastMarks.isNotEmpty) 'pastMarks': _pastMarks,
    });
    await AppStorage.instance.setString(key, payload);
  }

  int get _session => _currentCourses
      .map((draft) => draft.sessionId)
      .firstWhere((id) => id > 0, orElse: () => 0);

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

      final currentGrades = gradesStillCurrent(
        decoded,
        session: _session,
        term: _currentTerm,
        completed: {for (final draft in _completedCourses) draft.codeValue},
      );
      for (final draft in _currentCourses) {
        final saved = currentGrades[draft.codeValue];
        if (saved is String && _gradeOptions.contains(saved)) {
          draft
            ..grade = saved
            ..gradePicked = true;
        }
      }
      _pastMarks = readPast(decoded['pastMarks']);
      final archived = _restoreMarks(
        decoded['courseMarks'],
        decoded['currentGrades'],
      );

      final savedTarget = decoded['targetCgpa'];
      if (savedTarget is num) _targetCgpa = savedTarget.toDouble();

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

      final changed = _normalizeTerms() || archived;
      if (mounted) {
        setState(() {});
      }
      if (changed) await _saveToStorage();
    } catch (_) {}
  }

  bool _restoreMarks(Object? saved, Object? grades) {
    final session = _session;
    final drafts = {
      for (final draft in _currentCourses) draft.codeValue: draft,
    };
    final live = <String, Map<dynamic, dynamic>>{};
    final archived = <String, Map<String, dynamic>>{};
    for (final MapEntry(:key, :value)
        in saved is Map ? saved.entries : const <MapEntry>[]) {
      if (value is! Map || value['parts'] is! List) continue;
      final savedSession = (value['session'] as num?)?.toInt() ?? 0;
      if (marksApply(session, savedSession)) {
        live['$key'] = value;
      } else if ((value['parts'] as List).isNotEmpty) {
        final picked = grades is Map ? grades[key] : null;
        (archived['$savedSession'] ??= {})['$key'] = pastEntry(
          value,
          session: savedSession,
          title: _titleByCode['$key'] ?? '',
          credit: switch (_creditByCode['$key']) {
            final credit? => formatCredit(credit),
            null => '',
          },
          pickedGrade: picked is String ? picked : null,
        );
      }
    }
    _pastMarks = mergePast(_pastMarks, archived);
    var returned = false;
    final returning = _pastMarks['$session'];
    if (returning != null) {
      for (final code in drafts.keys) {
        if ((live[code]?['parts'] as List?)?.isNotEmpty ?? false) continue;
        final entry = returning.remove(code);
        if (entry is! Map) continue;
        live[code] = {...entry, 'session': session};
        returned = true;
      }
      if (returning.isEmpty) _pastMarks.remove('$session');
    }
    final others = <String, dynamic>{};
    for (final MapEntry(:key, :value) in live.entries) {
      final draft = drafts[key];
      if (draft == null) {
        others[key] = value;
        continue;
      }
      final grade = value['grade'];
      if (grade is String && _gradeOptions.contains(grade)) {
        draft.grade = grade;
      }
      final marks = CourseMarks.fromJson(value['parts'] as List);
      draft.gradePicked = value['picked'] == true;
      draft.gradePicked ? draft.marks = marks : draft.applyMarks(marks);
      draft
        ..ownParts = value['own'] != false
        ..followSplit();
    }
    _otherMarks = others;
    return archived.isNotEmpty || returned;
  }

  Future<void> _openBackup() async {
    await _saveToStorage();
    final data = await AppStorage.instance.getString(await _storageKey()) ?? '';
    final String code;
    try {
      code = await sealForAccount(data);
    } on FormatException catch (error) {
      showAppBanner(error.message);
      return;
    }
    if (!mounted) return;
    var sharing = data.isNotEmpty;
    final backup = await showAppBottomSheet<Map<String, dynamic>>(
      context,
      title: 'Backup',
      draggable: false,
      fitContent: true,
      actions: [
        AppSheetIconButton(
          onPressed: () => showAppHelp(context, 'Backup Help', 'Backup'),
          icon: Icons.help_outline_rounded,
          tooltip: 'Help',
        ),
      ],
      builder: (sheetContext, _, _) => StatefulBuilder(
        builder: (_, setSheetState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (data.isNotEmpty) ...[
              AppSegments(
                options: const [(true, 'Share'), (false, 'Import')],
                selected: sharing,
                onSelected: (value) => setSheetState(() => sharing = value),
              ),
              const Gap(14),
            ],
            if (sharing)
              CodeShareView(
                code: code,
                name: 'preconnect_marks',
                subject: 'PreConnect Backup',
                showsQr: false,
              )
            else
              CodeImportView(
                fileLabel: 'PreConnect Backup',
                withCamera: false,
                onCode: (value) async {
                  try {
                    final opened = await openForAccount(value);
                    if (sheetContext.mounted) {
                      Navigator.of(sheetContext).pop(opened);
                    }
                    return null;
                  } on FormatException catch (error) {
                    return error.message;
                  }
                },
              ),
          ],
        ),
      ),
    );
    if (backup == null || !mounted) return;
    await showAppConfirmationWithActionDialog(
      context,
      icon: Icons.file_open_outlined,
      title: 'Import Backup?',
      message:
          'This backup has ${_describe(backup)}. '
          'It replaces everything in the calculator now'
          '${_pastMarks.isEmpty ? '.' : ', but past marks on this device are kept.'}',
      confirmLabel: 'Import',
      onConfirm: () => _importBackup(backup),
    );
  }

  String _describe(Map<String, dynamic> saved) {
    Iterable<Object?> keys(String name) =>
        (saved[name] as Map?)?.keys ?? const [];
    final courses = {...keys('courseMarks'), ...keys('currentGrades')}.length;
    final past = readPast(
      saved['pastMarks'],
    ).values.fold(0, (sum, entries) => sum + entries.length);
    final planned = (saved['plannedCourses'] as List?)?.length ?? 0;
    final retakes = keys('retakeGrades').length;
    final parts = [
      if (courses > 0) 'marks or grades for ${countLabel(courses, 'course')}',
      if (planned > 0) countLabel(planned, 'planned course'),
      if (retakes > 0) countLabel(retakes, 'retake pick'),
      if (saved['targetCgpa'] != null) 'a target CGPA',
      if (past > 0) 'past marks for ${countLabel(past, 'course')}',
    ];
    return parts.isEmpty ? 'only empty semesters' : parts.join(', ');
  }

  Future<void> _importBackup(Map<String, dynamic> backup) async {
    final past = mergePast(_pastMarks, readPast(backup['pastMarks']));
    await AppStorage.instance.setString(
      await _storageKey(),
      jsonEncode({...backup, if (past.isNotEmpty) 'pastMarks': past}),
    );
    if (!mounted) return;
    setState(() {
      _targetCgpa = null;
      _reseed();
    });
    await _loadFromStorage();
    showAppBanner('Backup imported.');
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
    showAppBanner('Retake courses reset.');
  }

  @override
  void dispose() {
    CdnJsonCache.revision.removeListener(_onPartsChanged);
    _codeController.dispose();
    _titleController.dispose();
    _searchController.dispose();
    _typeController.dispose();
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
          grade: course.grade.trim().toUpperCase(),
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
          sessionId: item.semesterSessionId,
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
    final trend = _trendPoints();
    final bestRetakes = _bestRetakes;
    return AppPageScaffold(
      title: 'CGPA',
      underHeader: true,
      subtitle: 'Grade Calculator',
      actions: [
        IconButton(
          onPressed: _openBackup,
          icon: const AppIcon(Icons.ios_share_rounded),
          tooltip: 'Backup',
        ),
        AppRefreshButton(onPressed: _refresh, isLoading: _isRefreshing),
      ],
      body: AppPageList(
        padding: kCardListPadding,
        children: [
          _buildSummaryCard(context, expectedResult),
          const Gap(16),
          ..._buildTargetSection(context, expectedResult),
          if (trend.length > 1) ...[
            AppSectionHeader(title: 'CGPA Trend', help: 'CGPA Trend'),
            const Gap(12),
            AppCard(
              child: _CgpaTrendChart(points: trend, target: _targetCgpa),
            ),
            const Gap(16),
          ],
          AppSectionHeader(
            title: 'Current Courses',
            trailing: _gpaLabel(_currentCourses.map((d) => d.toSnapshot())),
          ),
          const Gap(12),
          ..._currentCourses.map((draft) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildCurrentCourseCard(context, draft),
            );
          }),
          const Gap(4),
          Row(
            children: [
              const Expanded(child: AppSectionTitle(title: 'Planned Courses')),
              AppActionButton(
                onPressed: _addTerm,
                icon: Icons.add_rounded,
                label: 'Add Semester',
              ),
            ],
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
          const Gap(4),
          if (bestRetakes.isNotEmpty) ...[
            AppSectionHeader(title: 'Best Retakes', help: 'Best Retakes'),
            const Gap(12),
            for (final (:draft, :loss) in bestRetakes)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _buildCompletedCourseCard(
                  context,
                  draft,
                  gain:
                      '+${(loss / expectedResult.totalCredits).toStringAsFixed(3)} CGPA',
                ),
              ),
            const Gap(4),
          ],
          AppSectionHeader(title: 'Completed Courses', help: 'Retake Courses'),
          const Gap(12),
          for (final MapEntry(key: semester, value: drafts)
              in _completedGroups.entries) ...[
            AppSectionHeader(
              title: formatSemesterTitle(semester),
              trailing: _gpaLabel(drafts.map((d) => d.toCompletedSnapshot())),
            ),
            const Gap(12),
            for (final draft in drafts)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _buildCompletedCourseCard(
                  context,
                  draft,
                  past: _pastFor(draft),
                ),
              ),
            const Gap(4),
          ],
          ..._buildPastSection(context),
          if (_hasCompletedRetakeModifications)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Center(
                child: AppActionButton(
                  onPressed: _resetCompletedRetakes,
                  icon: Icons.refresh_rounded,
                  label: 'Reset Retake Courses',
                ),
              ),
            ),
        ],
      ),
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
            child: AppSectionHeader(
              title: '$name Semester',
              trailing: _gpaLabel(courses.map((d) => d.toSnapshot())),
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
          label: 'Add from Wishlist or Next Semester',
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

  double? _gpa(Iterable<_CourseSnapshot> snapshots) {
    var credits = 0.0;
    var qualityPoints = 0.0;
    for (final snapshot in snapshots) {
      if (!snapshot.countsToGpa) continue;
      credits += snapshot.credit;
      qualityPoints += snapshot.qualityPoints;
    }
    return credits <= 0 ? null : qualityPoints / credits;
  }

  String? _gpaLabel(Iterable<_CourseSnapshot> snapshots) =>
      switch (_gpa(snapshots)) {
        final gpa? => 'GPA ${gpa.toStringAsFixed(2)}',
        null => null,
      };

  Map<String, List<_CompletedCourseDraft>> get _completedGroups {
    final groups = <String, List<_CompletedCourseDraft>>{};
    for (final draft in _completedCourses) {
      (groups[draft.semesterValue] ??= []).add(draft);
    }
    return groups;
  }

  List<_TrendPoint> _trendPoints() {
    final effective = <String, _CourseSnapshot>{};
    final points = <_TrendPoint>[];
    var offset = 0.0;
    double credits() => effective.values.fold(0.0, (sum, s) => sum + s.credit);
    void add(
      int term,
      Iterable<_CourseSnapshot> snapshots, {
      bool projected = true,
    }) {
      final counted = snapshots.where((s) => s.countsToGpa).toList();
      final gpa = _gpa(counted);
      if (gpa == null) return;
      for (final snapshot in counted) {
        effective[snapshot.code] = snapshot;
      }
      points.add((
        term: term,
        gpa: gpa,
        cgpa: _gpa(effective.values)! + offset / credits(),
        projected: projected,
      ));
    }

    var term = 0;
    for (final drafts in _completedGroups.values) {
      add(++term, drafts.map((d) => d.toCompletedSnapshot()), projected: false);
    }
    final official = double.tryParse(_cgpa.trim());
    if (official != null && points.isNotEmpty) {
      final (:term, :gpa, :cgpa, :projected) = points.removeLast();
      offset = (official - cgpa) * credits();
      points.add((term: term, gpa: gpa, cgpa: official, projected: projected));
    }
    add(_currentTerm, [
      ..._currentCourses.map((d) => d.toSnapshot()),
      ..._extraRetakeCourses.map((d) => d.toRetakeSnapshot()),
    ]);
    for (final planned in _plannedTerms) {
      add(
        planned,
        _plannedCourses
            .where((d) => d.term == planned)
            .map((d) => d.toSnapshot()),
      );
    }
    return points;
  }

  List<({_CompletedCourseDraft draft, double loss})> get _bestRetakes {
    final taken = {
      for (final draft in [..._currentCourses, ..._plannedCourses])
        draft.codeValue,
    };
    final latest = <String, _CompletedCourseDraft>{};
    for (final draft in _completedCourses) {
      if (draft.toCompletedSnapshot().countsToGpa) {
        latest[draft.codeValue] = draft;
      }
    }
    double loss(_CourseSnapshot s) => s.credit * (4 - s.gradePoint!);
    final items =
        [
            for (final draft in latest.values)
              if (!taken.contains(draft.codeValue) && !draft.hasRetakeSelection)
                (draft: draft, loss: loss(draft.toCompletedSnapshot())),
          ].where((item) => item.loss > 0).toList()
          ..sort((a, b) => b.loss.compareTo(a.loss));
    return items.take(3).toList();
  }

  Future<void> _pickTarget() async {
    final selected = await _pickOrType(
      title: 'Target CGPA',
      options: [for (var i = 0; i <= 15; i++) (2 + i * 0.1).toStringAsFixed(2)],
      selected: _targetCgpa?.toStringAsFixed(2),
      initial: _targetCgpa?.toStringAsFixed(2) ?? '',
      label: 'Custom',
      action: 'Set',
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      formatters: [
        FilteringTextInputFormatter.allow(RegExp(r'^[0-4](\.\d{0,2})?')),
      ],
      validate: (value) {
        final number = double.tryParse(value);
        return number == null || number <= 0 || number > 4
            ? 'Enter a CGPA up to 4.00.'
            : null;
      },
      actions: [
        if (_targetCgpa != null)
          AppSheetIconButton(
            onPressed: () => Navigator.of(context).pop(''),
            icon: Icons.refresh_rounded,
            tooltip: 'Reset',
          ),
      ],
    );
    if (!mounted || selected == null) return;
    setState(() => _targetCgpa = double.tryParse(selected));
    _saveToStorage();
  }

  List<Widget> _buildTargetSection(
    BuildContext context,
    _ExpectedResult result,
  ) {
    final degree = _info.totalCredit;
    if (degree <= 0) return const [];
    final target = _targetCgpa;
    return [
      Row(
        children: [
          const Expanded(child: AppSectionTitle(title: 'Target CGPA')),
          AppActionButton(
            onPressed: _pickTarget,
            icon: Icons.flag_outlined,
            label: target?.toStringAsFixed(2) ?? 'Set Target',
          ),
        ],
      ),
      const Gap(12),
      if (target != null) ...[
        _buildTargetCard(context, result, degree, target),
        const Gap(16),
      ],
    ];
  }

  Widget _buildTargetCard(
    BuildContext context,
    _ExpectedResult result,
    double degree,
    double target,
  ) {
    final remaining = (degree - result.totalCredits).clamp(
      0.0,
      double.infinity,
    );
    final needed = target * degree - result.qualityPoints;
    final average = remaining <= 0 ? null : needed / remaining;
    final courses = remaining ~/ 3;
    final status = switch (average) {
      null =>
        result.expectedCgpa >= target ? 'Target Reached' : 'Target Missed',
      <= 0 => 'Target Secured',
      > 4 =>
        'Out of Reach, Max ${((result.qualityPoints + remaining * 4) / degree).toStringAsFixed(2)}',
      final value => 'Need ${value.toStringAsFixed(2)} Average',
    };
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(
            context,
            status,
            '${formatCredit(remaining)} Credits Left',
          ),
          if (average != null && average <= 4 && courses > 0) ...[
            const Gap(12),
            MetricStrip(
              stats: [
                for (final grade in const ['A-', 'B+', 'B', 'B-'])
                  (
                    title: 'Max $grade',
                    value:
                        '${((remaining * 4 - needed) / ((4 - _gradePointFor(grade)!) * 3)).floor().clamp(0, courses)}',
                  ),
              ],
            ),
          ],
        ],
      ),
    );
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
      title: 'Delete Semester?',
      message: courses.isEmpty
          ? 'Delete the $name plan?'
          : 'Delete the $name plan and its ${countLabel(courses.length, 'course')}?',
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
        showAppBanner('Deleted $name.');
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
          ? '${draft.codeValue} retake reset.'
          : '${draft.codeValue} retake set to $selected.',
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
                showAppBanner('${draft.codeValue} retake removed.');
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
    ];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(
            context,
            'CGPA ${switch (delta) {
              >= 0.0005 => 'Rising to',
              <= -0.0005 => 'Dropping to',
              _ => 'Holding at',
            }} ${expectedResult.roundUpCgpaLabel}',
            '${ordinalWord(_plannedCourses.fold(_currentTerm, (term, draft) => draft.term > term ? draft.term : term))} Semester',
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
      currentGrade: draft.grade,
      isRetake: isRetake,
    );
    if (!mounted || selected == null) return;
    _setPickedGrade(draft, selected);
  }

  void _setPickedGrade(_CurrentCourseDraft draft, String grade) {
    setState(() {
      draft
        ..grade = grade
        ..gradePicked = true;
    });
    _saveToStorage();
    showAppBanner('${draft.codeValue} grade set to $grade.');
  }

  Future<String?> _pickMarkPart(String? current, Set<String> used) =>
      _pickOrType(
        title: current == null ? 'Add Part' : 'Rename $current',
        options: [
          for (final name in AppContent.markParts)
            if (!used.contains(name)) name,
        ],
        selected: current,
        initial: current ?? '',
        label: 'Custom',
        action: current == null ? 'Add' : 'Set',
        capitalization: TextCapitalization.words,
        formatters: [LengthLimitingTextInputFormatter(24)],
        validate: (value) => value.isEmpty
            ? 'Enter a name.'
            : used.contains(value)
            ? '$value is already there.'
            : null,
      );

  Future<String?> _pickMarkWeight(String name, double? current) => _pickOrType(
    title: '$name Worth',
    options: [for (var i = 1; i <= 12; i++) '${i * 5}'],
    selected: current == null ? null : formatMarks(current),
    initial: current == null ? '' : formatMarks(current),
    label: 'Custom',
    action: current == null ? 'Add' : 'Set',
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    formatters: _markFormatters,
    validate: (value) {
      final number = double.tryParse(value);
      return number == null || number <= 0 || number > 100
          ? 'Enter a number up to 100.'
          : null;
    },
  );

  Future<String?> _pickOrType({
    required String title,
    required List<String> options,
    required String? selected,
    required String initial,
    required String label,
    required String action,
    required String? Function(String value) validate,
    required List<TextInputFormatter> formatters,
    TextInputType? keyboardType,
    TextCapitalization capitalization = TextCapitalization.none,
    List<Widget> actions = const [],
  }) {
    _typeController.text = initial;
    return showAppBottomSheet<String>(
      context,
      title: title,
      initialChildSize: 0.6,
      actions: actions,
      builder: (sheetContext, textPrimary, textSecondary) => SheetListView(
        children: [
          _choiceWrap(
            options,
            selected: selected,
            onSelected: (value) => Navigator.of(sheetContext).pop(value),
          ),
          const Gap(16),
          Row(
            children: [
              Expanded(
                child: _calculatorField(
                  sheetContext,
                  _typeController,
                  capitalization: capitalization,
                  label: label,
                  keyboardType: keyboardType,
                  formatters: formatters,
                ),
              ),
              const Gap(8),
              _primaryButton(action, () {
                final value = _typeController.text.trim();
                final problem = validate(value);
                if (problem != null) {
                  showAppBanner(problem);
                  return;
                }
                Navigator.of(sheetContext).pop(value);
              }),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openCurrentCourse(_CurrentCourseDraft draft) async {
    var showsMarks = draft.marks != null || !draft.gradePicked;
    var resets = 0;
    final selected = await showAppBottomSheet<String>(
      context,
      title: draft.codeValue,
      initialChildSize: 0.92,
      actions: [
        AppSheetIconButton(
          onPressed: () => showAppHelp(context, 'Marks Help', 'Marks'),
          icon: Icons.help_outline_rounded,
          tooltip: 'Help',
        ),
      ],
      builder: (sheetContext, textPrimary, textSecondary) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => ListenableBuilder(
          listenable: CdnJsonCache.revision,
          builder: (sheetContext, _) {
            void apply(CourseMarks? marks) {
              setState(() => draft.applyMarks(marks));
              setSheetState(() {});
              _saveToStorage();
            }

            void editParts(CourseMarks? parts) =>
                setSheetState(() => draft.unsavedParts = parts);

            final split = draft.split;
            final marks =
                draft.marks ??
                (split == null ? null : CourseMarks.fromParts(split));
            final parts =
                draft.unsavedParts ??
                (marks != null && marks.addsUp
                    ? null
                    : marks ?? const CourseMarks([]));

            return SheetListView(
              children: [
                AppSegments(
                  options: const [(true, 'Marks'), (false, 'Grade')],
                  selected: showsMarks,
                  onSelected: (value) =>
                      setSheetState(() => showsMarks = value),
                ),
                const Gap(14),
                if (showsMarks && parts != null)
                  _PartsEditor(
                    marks: parts,
                    onPickName: _pickMarkPart,
                    onPickWeight: _pickMarkWeight,
                    onChanged: editParts,
                    onCancel: marks != null && marks.addsUp
                        ? () => editParts(null)
                        : null,
                    onSave: () {
                      resets++;
                      draft
                        ..unsavedParts = null
                        ..ownParts = true;
                      apply(parts);
                      showAppBanner('${draft.codeValue} parts saved.');
                    },
                  )
                else if (showsMarks) ...[
                  _MarksEditor(
                    key: ValueKey('$resets ${marks!.split}'),
                    marks: marks,
                    onChanged: apply,
                    onPickName: _pickMarkPart,
                    onPickWeight: _pickMarkWeight,
                    onEditParts: editParts,
                  ),
                  if (draft.marks != null) ...[
                    const Gap(12),
                    AppControl(
                      child: AppActionButton(
                        onPressed: () => showAppConfirmationWithActionDialog(
                          context,
                          icon: Icons.delete_outline_rounded,
                          title: 'Clear Marks?',
                          message:
                              'This removes every mark and part you set for ${draft.codeValue}.',
                          confirmLabel: 'Clear',
                          confirmColor: AppPalette.danger,
                          onConfirm: () async {
                            resets++;
                            apply(null);
                          },
                        ),
                        icon: Icons.delete_outline_rounded,
                        label: 'Clear Marks',
                        foregroundColor: AppPalette.danger,
                      ),
                    ),
                  ],
                ] else ...[
                  _choiceWrap(
                    _gradeOptions,
                    selected: draft.grade,
                    onSelected: (value) =>
                        Navigator.of(sheetContext).pop(value),
                  ),
                  const Gap(12),
                  _buildGradeGuideLegend(sheetContext),
                ],
              ],
            );
          },
        ),
      ),
    );
    if (!mounted || selected == null) return;
    _setPickedGrade(draft, selected);
  }

  Future<bool> _removePlanned(_PlannedCourseDraft draft) {
    return showAppConfirmationWithActionDialog(
      context,
      icon: Icons.delete_outline_rounded,
      title: 'Remove Course?',
      message: 'Remove ${draft.codeValue} from planned courses?',
      confirmLabel: 'Remove',
      confirmColor: AppPalette.danger,
      onConfirm: () async {
        setState(() => _plannedCourses.remove(draft));
        draft.dispose();
        _saveToStorage();
        showAppBanner('Removed ${draft.codeValue}.');
      },
    );
  }

  Widget _primaryButton(String label, VoidCallback onPressed) {
    return AppControl(
      child: AppActionButton.filled(
        onPressed: onPressed,
        label: label,
        padding: const EdgeInsets.symmetric(horizontal: 22),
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
          AppControl(
            child: AppSelectChip(
              label: option,
              selected: selected == option,
              showArrow: false,
              onTap: () => onSelected(option),
            ),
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
      onTap: () => _openCurrentCourse(draft),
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
    return AppSwipeDelete(
      key: ValueKey(draft),
      onDelete: () => _removePlanned(draft),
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
                child: AppTitleText(
                  title: draft.codeValue.isEmpty
                      ? 'Custom Course'
                      : draft.codeValue,
                  subtitle: draft.titleValue.isEmpty
                      ? 'Planned Course'
                      : displayTitle(draft.titleValue),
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
    showAppBanner('Added ${draft.codeValue}.');
  }

  void _removePlannedCode(String code) {
    final draft = _plannedCourses
        .where((item) => item.codeValue == code)
        .firstOrNull;
    if (draft == null) return;
    setState(() => _plannedCourses.remove(draft));
    draft.dispose();
    _saveToStorage();
    showAppBanner('Removed $code.');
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
      padding: const EdgeInsets.only(bottom: 12),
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
      final (wishlist, next) = await (
        _loadWishlistOptions(),
        _loadNextSemesterOptions(),
      ).all;
      if (!mounted) return;
      final sources = <String, List<_CourseOption>>{
        if (wishlist.isNotEmpty) 'Wishlist': wishlist,
        if (next != null) next.label: next.options,
      };
      var source = sources.keys.firstOrNull ?? customSource;

      await showAppBottomSheet<void>(
        context,
        title: '${ordinalWord(term)} Semester',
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
                  AppSegments(
                    options: [
                      for (final key in [...sources.keys, customSource])
                        (key, key),
                    ],
                    selected: source,
                    onSelected: (key) => setDialogState(() {
                      source = key;
                      visible = chunk;
                    }),
                  ),
                  const Gap(16),
                  if (isCustom) ...[
                    _calculatorField(
                      sheetContext,
                      codeController,
                      capitalization: TextCapitalization.characters,
                      label: 'Course Code',
                    ),
                    const Gap(12),
                    _calculatorField(
                      sheetContext,
                      titleController,
                      capitalization: TextCapitalization.words,
                      label: 'Course Title (Optional)',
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
                    _primaryButton('Add Course', () {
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
                    })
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
                          'No courses match your search.',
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
                              'Moved ${option.code} to ${ordinalWord(term)} Semester.',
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

  List<_PastCourse> get _pastCourses => [
    for (final MapEntry(key: session, value: courses)
        in _pastMarks.entries.toList().reversed)
      if (session != '$_session')
        for (final MapEntry(:key, :value) in courses.entries)
          (session: session, code: key, entry: value as Map),
  ];

  bool _isSameCourse(_PastCourse past, _CompletedCourseDraft draft) =>
      courseCodeKey(past.code) == courseCodeKey(draft.codeValue) &&
      past.entry['semester'] ==
          formatSemesterFromSessionId(draft.semesterValue);

  _PastCourse? _pastFor(_CompletedCourseDraft draft) =>
      _pastCourses.where((past) => _isSameCourse(past, draft)).firstOrNull;

  List<Widget> _buildPastSection(BuildContext context) {
    final loose = [
      for (final past in _pastCourses)
        if (!_completedCourses.any((draft) => _isSameCourse(past, draft))) past,
    ];
    if (loose.isEmpty) return const [];
    return [
      const AppSectionHeader(title: 'Past Marks'),
      const Gap(12),
      for (final past in loose)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTitleText(title: past.code, subtitle: _pastSemester(past)),
                const Gap(8),
                _seeMarksButton(past),
              ],
            ),
          ),
        ),
      const Gap(4),
    ];
  }

  Widget _seeMarksButton(_PastCourse past) {
    void open() => _openPast(past);
    return Align(
      alignment: Alignment.centerRight,
      child: Semantics(
        container: true,
        button: true,
        excludeSemantics: true,
        label: 'See Marks for ${past.code}',
        onTap: open,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: AppControl(
            child: AppActionButton(
              onPressed: open,
              icon: Icons.visibility_outlined,
              label: 'See Marks',
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openPast(_PastCourse past) => showAppBottomSheet<void>(
    context,
    title: past.code,
    initialChildSize: 0.8,
    builder: (sheetContext, textPrimary, textSecondary) => _PastMarksView(
      past: past,
      onDelete: () => showAppConfirmationWithActionDialog(
        context,
        icon: Icons.delete_outline_rounded,
        title: 'Delete Past Marks?',
        message:
            'This removes your ${past.code} marks from ${_pastSemester(past)} for good.',
        confirmLabel: 'Delete',
        confirmColor: AppPalette.danger,
        onConfirm: () async {
          if (!mounted) return;
          setState(() {
            _pastMarks[past.session]?.remove(past.code);
            if (_pastMarks[past.session]?.isEmpty ?? false) {
              _pastMarks.remove(past.session);
            }
          });
          unawaited(_saveToStorage());
          if (sheetContext.mounted) Navigator.of(sheetContext).pop();
        },
      ),
    ),
  );

  Widget _buildCompletedCourseCard(
    BuildContext context,
    _CompletedCourseDraft draft, {
    String? gain,
    _PastCourse? past,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => _pickCompletedRetake(draft),
      child: AppCard(
        child: _withSeeMarks(
          past,
          _buildCourseCard(
            badgeLabel: draft.completedGrade,
            codeLine: draft.codeValue,
            titleLine: draft.titleValue,
            creditLine: draft.creditValue,
            statusLabel: gain ?? (draft.isRequired ? 'Required' : 'Elective'),
            statusColor: gain != null || !draft.isRequired
                ? AppPalette.accent
                : AppPalette.warning,
            trailingNote: draft.hasRetakeSelection
                ? 'Retake: ${draft.selectedRetakeGrade}'
                : null,
          ),
        ),
      ),
    );
  }

  Widget _withSeeMarks(_PastCourse? past, Widget card) => past == null
      ? card
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [card, const Gap(8), _seeMarksButton(past)],
        );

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

  _ExpectedResult _buildExpectedResult() {
    final baseline = _buildBaseline();
    var totalCredits = baseline.totalCredits;
    var totalQualityPoints = baseline.qualityPoints;
    final manualRetakeByCode = {
      for (final draft in _selectedRetakeCourses) draft.codeValue: draft,
    };
    final autoRetakeByCode = <String, _CourseSnapshot>{};
    final drafts = <_CurrentCourseDraft>[
      ..._currentCourses,
      ..._plannedCourses,
    ];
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

      totalQualityPoints +=
          retakeSnapshot.qualityPoints - completedSnapshot.qualityPoints;
    }

    for (final draft in drafts) {
      final snapshot = draft.toSnapshot();
      if (!snapshot.countsToGpa) continue;
      if (retakeCodes.contains(snapshot.code)) continue;
      totalCredits += snapshot.credit;
      totalQualityPoints += snapshot.qualityPoints;
    }

    final currentCgpa = baseline.cgpa;
    final expectedCgpa = totalCredits <= 0
        ? 0.0
        : totalQualityPoints / totalCredits;
    return _ExpectedResult(
      currentCgpa: currentCgpa,
      expectedCgpa: expectedCgpa,
      cgpaDelta: expectedCgpa - currentCgpa,
      totalCredits: totalCredits,
      qualityPoints: totalQualityPoints,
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
    );
  }

  Future<String?> _pickGrade({
    required String courseCode,
    required String currentGrade,
    String? resetGrade,
    bool isRetake = false,
  }) {
    return showAppBottomSheet<String>(
      context,
      title: courseCode.isEmpty ? 'Select Grade' : courseCode,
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
        return SheetListView(
          children: [
            _choiceWrap(
              _gradeOptions,
              selected: currentGrade,
              onSelected: (value) => Navigator.of(sheetContext).pop(value),
            ),
            const Gap(12),
            _buildGradeGuideLegend(sheetContext),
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
