import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/pages/shared_widgets/course_tile.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'package:preconnect/tools/drafts.dart';

class AllCoursesPage extends StatefulWidget {
  const AllCoursesPage({super.key, required this.info, this.onRefresh});

  final ProgressInfo info;
  final Future<ProgressInfo?> Function()? onRefresh;

  @override
  State<AllCoursesPage> createState() => _AllCoursesPageState();
}

class _AllCoursesPageState extends State<AllCoursesPage> {
  late final TextEditingController _searchController;
  String _selectedHeader = 'All';
  bool _mandatoryOnly = false;
  bool _optionalOnly = false;
  Set<String> _pinnedCodes = {};
  bool _isRefreshing = false;
  late ProgressInfo _info = widget.info;

  List<String> get _headers {
    final values =
        _info.curriculumCourses
            .map((e) => e.headerName)
            .where((e) => e.trim().isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    return ['All', ...values];
  }

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _searchController.addListener(_onSearchChanged);
    if (Drafts.instance.readList('courses.filter') case [
      final String header,
      final bool mandatoryOnly,
      final bool optionalOnly,
    ]) {
      if (_headers.contains(header)) _selectedHeader = header;
      _mandatoryOnly = mandatoryOnly;
      _optionalOnly = optionalOnly;
    }
    Drafts.instance.bind(_searchController, 'courses.search');
    _loadPins();
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    Drafts.instance.writeList('courses.filter', [
      _selectedHeader,
      _mandatoryOnly,
      _optionalOnly,
    ]);
  }

  void _onSearchChanged() {
    setState(() {});
  }

  Future<void> _loadPins() async {
    final pins = await CoursePinStore.load('all_courses');
    if (mounted) {
      setState(() {
        _pinnedCodes = pins.toSet();
      });
    }
  }

  Future<void> _refresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      final (next, _) = await (
        widget.onRefresh?.call() ?? Future<ProgressInfo?>.value(),
        _loadPins(),
      ).all;
      if (mounted && next != null) setState(() => _info = next);
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _togglePin(String code) =>
      toggleCoursePin('all_courses', _pinnedCodes, code, () => setState(() {}));

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();

    final filtered = _info.curriculumCourses.where((course) {
      if (_selectedHeader != 'All' && course.headerName != _selectedHeader) {
        return false;
      }
      if (_mandatoryOnly && !_optionalOnly && !course.isMandatory) {
        return false;
      }
      if (_optionalOnly && !_mandatoryOnly && course.isMandatory) {
        return false;
      }
      if (query.isEmpty) {
        return true;
      }
      final code = course.code.toLowerCase();
      final title = course.title.toLowerCase();
      final subHeader = course.subHeaderName.toLowerCase();
      return code.contains(query) ||
          title.contains(query) ||
          subHeader.contains(query);
    }).toList();

    filtered.sort((a, b) {
      final ap = _pinnedCodes.contains(a.code.toUpperCase()) ? 0 : 1;
      final bp = _pinnedCodes.contains(b.code.toUpperCase()) ? 0 : 1;
      if (ap != bp) return ap.compareTo(bp);
      return compareNaturalText(a.code, b.code);
    });

    return AppPageScaffold(
      title: 'All Courses',
      underHeader: true,
      subtitle: 'Search & Filter',
      actions: [
        AppRefreshButton(onPressed: () => _refresh(), isLoading: _isRefreshing),
      ],
      body: SelectionArea(
        child: AppRefreshList.builder(
          padding: kCardListPadding,
          onRefresh: _refresh,
          itemCount: 1 + (filtered.isEmpty ? 1 : filtered.length),
          itemBuilder: (context, index) {
            if (index == 0) {
              return _buildHeader(query);
            }
            if (filtered.isEmpty) {
              return const AppCard(
                child: AppEmptyState(message: 'No courses found.'),
              );
            }
            final course = filtered[index - 1];
            final isPinned = _pinnedCodes.contains(course.code.toUpperCase());
            return CourseTile(
              code: course.code,
              title: course.title,
              credit: course.credit,
              isMandatory: course.isMandatory,
              isPinned: isPinned,
              onTogglePin: () => _togglePin(course.code),
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(String query) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSearchField(controller: _searchController, query: query),
        const Gap(12),
        AppChipRow(
          children: [
            AppSelectDropdownChip<String>(
              label: _selectedHeader == 'All' ? 'All Types' : _selectedHeader,
              selected: _selectedHeader != 'All',
              title: 'Course Type',
              subtitle: 'Show one part of the curriculum',
              selectedValue: _selectedHeader,
              options: [
                for (final header in _headers)
                  AppSelectOption<String>(
                    value: header,
                    label: header == 'All' ? 'All Types' : header,
                  ),
              ],
              onSelected: (header) => setState(() => _selectedHeader = header),
            ),
            AppSelectChip(
              label: 'Required',
              selected: _mandatoryOnly,
              showArrow: false,
              onTap: () => setState(() {
                _mandatoryOnly = !_mandatoryOnly;
                if (_mandatoryOnly) _optionalOnly = false;
              }),
            ),
            AppSelectChip(
              label: 'Elective',
              selected: _optionalOnly,
              showArrow: false,
              onTap: () => setState(() {
                _optionalOnly = !_optionalOnly;
                if (_optionalOnly) _mandatoryOnly = false;
              }),
            ),
          ],
        ),
        const Gap(12),
      ],
    );
  }
}
