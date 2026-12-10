import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/extra_classes.dart';
import 'package:preconnect/api/seat_status.dart';
import 'package:preconnect/model/extra_class.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/pages/shared_widgets/entry_card.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/tools/time_utils.dart';

class ExtraClassesPage extends StatefulWidget {
  const ExtraClassesPage({
    super.key,
    required this.semesterSessionId,
    required this.officialSections,
    required this.isRamadan,
    this.loadSections,
    this.store,
  });

  final int semesterSessionId;
  final List<Section> officialSections;
  final bool isRamadan;
  final Future<List<Section>> Function()? loadSections;
  final ExtraClassesStore? store;

  @override
  State<ExtraClassesPage> createState() => _ExtraClassesState();
}

class _ExtraClassesState extends State<ExtraClassesPage> {
  late final _store = widget.store ?? ExtraClassesStore();
  List<ExtraClass> _extras = [];
  List<Section> _catalogue = [];
  final _search = TextEditingController();
  String get _query => _search.text.trim().toLowerCase();
  bool get _canChange => !_busy && _storageError == null;
  String? _storageError;
  String? _catalogueError;
  bool _loading = true;
  bool _catalogueLoading = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await Future.wait([
      _loadSaved().whenComplete(() {
        if (mounted) setState(() => _loading = false);
      }),
      _loadCatalogue(),
    ]);
  }

  Future<void> _loadSaved() async {
    try {
      final saved = await _store.load();
      if (!mounted) return;
      setState(() {
        _extras = saved
            .where(
              (item) =>
                  item.section.semesterSessionId == widget.semesterSessionId,
            )
            .toList();
        _storageError = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _storageError = 'Could not load extra classes.');
      }
    }
  }

  Future<void> _loadCatalogue({bool forceRefresh = false}) async {
    setState(() => _catalogueLoading = true);
    try {
      final catalogue = widget.loadSections != null
          ? await widget.loadSections!()
          : (await SeatStatusService().sectionsForSemester(
              widget.semesterSessionId,
              forceRefresh: forceRefresh,
            )).values.map((item) => Section.fromJson(item.toJson())).toList();
      final sections =
          catalogue
              .where(
                (item) => item.semesterSessionId == widget.semesterSessionId,
              )
              .where(
                (item) => item.sectionSchedule.classSchedules.any(
                  (meeting) => AppTime.weekdayFromName(meeting.day) != null,
                ),
              )
              .toList()
            ..sort((a, b) {
              final course = a.courseCode.compareTo(b.courseCode);
              return course == 0
                  ? a.sectionName.compareTo(b.sectionName)
                  : course;
            });
      if (!mounted) return;
      setState(() {
        _catalogue = sections;
        _catalogueError = sections.isEmpty ? 'No sections available.' : null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _catalogueError = 'Could not load sections.');
      }
    } finally {
      if (mounted) setState(() => _catalogueLoading = false);
    }
  }

  void _showHelp() {
    showAppBottomSheet<void>(
      context,
      title: 'Extra Classes Help',
      initialChildSize: 0.65,
      builder: (sheetContext, textPrimary, textSecondary) => ListView(
        controller: bottomSheetScrollController(sheetContext),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          buildInstructionStep(
            context,
            stepNumber: '1',
            title: 'Find Classes',
            body:
                'Search by course, section or faculty. Tap Refresh to reload available sections.',
          ),
          const SizedBox(height: 12),
          buildInstructionStep(
            context,
            stepNumber: '2',
            title: 'Add Classes',
            body:
                'Tap a section to add all its class days. Matching times share a row; different times stay separate.',
          ),
          const SizedBox(height: 12),
          buildInstructionStep(
            context,
            stepNumber: '3',
            title: 'Remove Classes',
            body:
                'Tap a ticked section to remove it. A divider separates your extras from available sections.',
          ),
          const SizedBox(height: 12),
          buildInstructionStep(
            context,
            stepNumber: '4',
            title: 'Overlapping Classes',
            body:
                'Time overlaps are allowed, and both classes stay in your routine. Choose which class to attend.',
          ),
          const SizedBox(height: 12),
          buildInstructionStep(
            context,
            stepNumber: '5',
            title: 'Faculty Permission',
            body:
                'Always email or contact the section’s faculty member and get their permission before attending.',
          ),
          const SizedBox(height: 12),
          buildInstructionStep(
            context,
            stepNumber: '6',
            title: 'Local Routine',
            body:
                'Extras appear in Alarms and stay on this device. They do not change Connect enrolment or exam schedules.',
          ),
        ],
      ),
    );
  }

  Future<void> _persist(Future<void> Function() save) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await save();
      await _loadSaved();
      RefreshBus.instance.notify(reason: 'extra_classes');
    } catch (_) {
      if (mounted) {
        showAppBanner('Could not save extra classes.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static bool matchesQuery(Section section, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final code = section.courseCode.toLowerCase();
    final name = section.sectionName.toLowerCase();
    final token =
        '$code $code-$name $code $name ${section.faculties.toLowerCase()} '
        '${section.roomNumber.toLowerCase()}';
    return token.contains(q) || token.contains(q.replaceAll('-', ' '));
  }

  Iterable<Widget> _meetingCards(Section section) sync* {
    final group = RegExp(
      r'\(([^)]+)\)',
    ).firstMatch(section.sectionName)?.group(1)?.trim();
    final groups = <(Object, Object), List<ClassSchedule>>{};
    for (final meeting in section.sectionSchedule.classSchedules) {
      final time = (
        AppTime.parseTime(meeting.startTime) ?? meeting.startTime,
        AppTime.parseTime(meeting.endTime) ?? meeting.endTime,
      );
      groups.putIfAbsent(time, () => []).add(meeting);
    }
    for (final (index, meetings) in groups.values.indexed) {
      yield Padding(
        padding: EdgeInsets.only(top: index == 0 ? 0 : 8),
        child: ScheduleEntryCard(
          sectionName: section.sectionName,
          courseCode: group == null
              ? section.courseCode
              : '${section.courseCode} ($group)',
          schedule: meetings.first,
          isRamadan: widget.isRamadan,
          weekdays: meetings
              .map((meeting) => normalizeWeekday(meeting.day))
              .toSet()
              .toList(),
          roomNumber: roomsForDays(
            section.roomNumber,
            meetings.map((meeting) => meeting.day),
          ),
          faculties: section.faculties,
          consumedSeat: section.capacity > 0 ? section.consumedSeat : null,
          capacity: section.capacity > 0 ? section.capacity : null,
          singleLine: true,
          wrapInCard: false,
        ),
      );
    }
  }

  void _toggle(Section section, ExtraClass? extra) => _persist(
    () => extra != null
        ? _store.remove(extra.key)
        : _store.save(
            ExtraClass(
              section: section,
              days: section.sectionSchedule.classSchedules
                  .map((meeting) => meeting.day.toUpperCase())
                  .where((day) => AppTime.weekdayFromName(day) != null)
                  .toSet(),
            ),
          ),
  );

  Widget _sectionCard(Section section, {ExtraClass? extra}) {
    final picked = extra != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _canChange ? () => _toggle(section, extra) : null,
          child: AppCard(
            isHighlighted: picked,
            highlightColor: AppPalette.primary,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ..._meetingCards(extra?.selectedSection ?? section),
                    ],
                  ),
                ),
                const Gap(12),
                PickTick(
                  selected: picked,
                  tooltip: picked ? 'Remove Classes' : 'Add Classes',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final savedKeys = _extras.map((item) => item.key).toSet();
    final officialIds = widget.officialSections
        .map((item) => item.sectionId)
        .toSet();
    final results = _catalogue
        .where(
          (section) =>
              !officialIds.contains(section.sectionId) &&
              !savedKeys.contains(
                '${section.semesterSessionId}|${section.sectionId}',
              ) &&
              matchesQuery(section, _query),
        )
        .toList();
    return AppPageScaffold(
      title: 'Extra Classes',
      subtitle: 'Personal Routine',
      pullToRefresh: true,
      actions: [
        AppRefreshButton(
          isLoading: _catalogueLoading,
          onPressed: () => _loadCatalogue(forceRefresh: true),
        ),
        IconButton(
          tooltip: 'Help',
          onPressed: _showHelp,
          icon: const AppIcon(
            Icons.help_outline_rounded,
            color: AppPalette.primary,
          ),
        ),
      ],
      body: _loading
          ? const Center(child: AppLoading())
          : Column(
              children: [
                Padding(
                  padding: kPageListPadding.copyWith(bottom: 12),
                  child: AppSearchField(controller: _search, query: _query),
                ),
                if (_storageError != null)
                  Padding(
                    padding: kPageListPadding.copyWith(top: 0, bottom: 12),
                    child: Row(
                      children: [
                        Expanded(child: Text(_storageError!)),
                        const Gap(12),
                        AppActionButton(onPressed: _loadSaved, label: 'Retry'),
                      ],
                    ),
                  ),
                if (_catalogueError != null)
                  Padding(
                    padding: kPageListPadding.copyWith(top: 0, bottom: 12),
                    child: Text(_catalogueError!),
                  ),
                Expanded(
                  child: AppRefreshList.builder(
                    onRefresh: () => _loadCatalogue(forceRefresh: true),
                    padding: kPageListPadding.copyWith(top: 0),
                    itemCount: _extras.length + results.length,
                    itemBuilder: (context, index) {
                      final card = index < _extras.length
                          ? _sectionCard(
                              _extras[index].section,
                              extra: _extras[index],
                            )
                          : _sectionCard(results[index - _extras.length]);
                      final header = _extras.isEmpty
                          ? null
                          : index == 0
                          ? AppSectionHeader(
                              title: 'Added',
                              trailing: '${_extras.length}',
                            )
                          : index == _extras.length
                          ? AppSectionHeader(
                              title: 'All Sections',
                              trailing: '${results.length}',
                            )
                          : null;
                      if (header == null) return card;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: EdgeInsets.only(
                              top: index == 0 ? 0 : 8,
                              bottom: 12,
                            ),
                            child: header,
                          ),
                          card,
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
