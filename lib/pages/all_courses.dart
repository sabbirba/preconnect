import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/pages/shared_widgets/course_tile.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/token_storage.dart';

class AllCoursesPage extends StatefulWidget {
  const AllCoursesPage({super.key, required this.info});

  final ProgressInfo info;

  @override
  State<AllCoursesPage> createState() => _AllCoursesPageState();
}

class _AllCoursesPageState extends State<AllCoursesPage> {
  late final TextEditingController _searchController;
  String _selectedHeader = 'All';
  bool _mandatoryOnly = false;
  bool _optionalOnly = false;
  Set<String> _pinnedCodes = {};

  List<String> get _headers {
    final values =
        widget.info.curriculumCourses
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
    _loadPins();
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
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

  Future<void> _togglePin(String code) async {
    final key = code.trim().toUpperCase();
    if (key.isEmpty) return;
    final current = Set<String>.from(_pinnedCodes);
    final willPin = !current.contains(key);
    if (willPin) {
      current.add(key);
    } else {
      current.remove(key);
    }
    setState(() {
      _pinnedCodes = current;
    });
    await CoursePinStore.save('all_courses', current);
    if (mounted) {
      showAppSnackBar(
        context,
        willPin ? '$key pinned to top' : '$key unpinned',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();

    final filtered = widget.info.curriculumCourses.where((course) {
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
      subtitle: 'Search & Filter',
      icon: Icons.menu_book_outlined,
      body: SelectionArea(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
          itemCount: 1 + (filtered.isEmpty ? 1 : filtered.length),
          itemBuilder: (context, index) {
            if (index == 0) {
              return _buildHeader(context, query);
            }
            if (filtered.isEmpty) {
              return const AppCard(
                child: AppEmptyState(message: 'No course found.'),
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

  Widget _buildHeader(BuildContext context, String query) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSearchField(
          controller: _searchController,
          query: query,
          keySuffix: 'all-courses',
        ),
        const Gap(12),
        Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: _headers.map((header) {
              final selected = _selectedHeader == header;
              return AppSelectChip(
                label: header,
                selected: selected,
                compact: true,
                showArrow: false,
                onTap: () => setState(() => _selectedHeader = header),
              );
            }).toList(),
          ),
        ),
        const Gap(12),
        Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              AppSelectChip(
                label: 'Mandatory',
                selected: _mandatoryOnly,
                compact: true,
                showArrow: false,
                onTap: () => setState(() {
                  _mandatoryOnly = !_mandatoryOnly;
                  if (_mandatoryOnly) _optionalOnly = false;
                }),
              ),
              AppSelectChip(
                label: 'Optional',
                selected: _optionalOnly,
                compact: true,
                showArrow: false,
                onTap: () => setState(() {
                  _optionalOnly = !_optionalOnly;
                  if (_optionalOnly) _mandatoryOnly = false;
                }),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
