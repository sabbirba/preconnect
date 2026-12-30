import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/schedule.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/native_shell.dart';
import 'package:preconnect/tools/holiday.dart';
import 'package:preconnect/tools/drafts.dart';

class SemesterSessionSelector extends StatelessWidget {
  const SemesterSessionSelector({
    super.key,
    required this.selectedSemesterSessionId,
    required this.onSessionChanged,
    this.iconOnly = true,
  });

  final int? selectedSemesterSessionId;
  final ValueChanged<SemesterSessionItem> onSessionChanged;
  final bool iconOnly;

  static final ValueNotifier<List<SemesterSessionItem>> sessions =
      ValueNotifier(const []);
  static Future<void>? _loading;

  static void _load() {
    _loading ??= ScheduleService()
        .fetchSemesterSessions()
        .then((value) => sessions.value = value)
        .catchError((_) {
          _loading = null;
          return const <SemesterSessionItem>[];
        });
  }

  int get _selectedId =>
      selectedSemesterSessionId ?? sessions.value.first.semesterSessionId;

  List<AppSelectOption<int>> get _options => [
    for (final session in sessions.value)
      AppSelectOption<int>(
        value: session.semesterSessionId,
        label: session.description,
        icon: Icons.calendar_month_rounded,
      ),
  ];

  void _select(int id) {
    onSessionChanged(
      sessions.value.firstWhere((s) => s.semesterSessionId == id),
    );
  }

  NativeAction get nativeAction {
    _load();
    if (sessions.value.isEmpty) {
      return const NativeAction(
        label: 'Select Semester',
        icon: Icons.filter_list_rounded,
      );
    }
    final selectedId = _selectedId;
    return NativeAction(
      label: 'Select Semester',
      icon: Icons.filter_list_rounded,
      selected: selectedId != sessions.value.first.semesterSessionId,
      menuTitle: 'Select Semester',
      menu: [
        for (final option in _options)
          NativeMenuOption(
            label: option.label,
            checked: option.value == selectedId,
            onSelected: () => _select(option.value),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _load();
    return ValueListenableBuilder<List<SemesterSessionItem>>(
      valueListenable: sessions,
      builder: (context, list, _) {
        if (list.isEmpty) return const SizedBox.shrink();
        final selectedId = _selectedId;
        final current = list.firstWhere(
          (s) => s.semesterSessionId == selectedId,
          orElse: () => list.first,
        );
        final selected = selectedId != list.first.semesterSessionId;
        if (iconOnly) {
          return AppSelectChip(
            icon: Icons.filter_list_rounded,
            selected: selected,
            showArrow: false,
            showBorder: false,
            onTap: () async {
              final value = await showAppSelectDropdown<int>(
                context,
                title: 'Select Semester',
                options: _options,
                selectedValue: selectedId,
              );
              if (value != null) _select(value);
            },
          );
        }
        return AppSelectDropdownChip<int>(
          title: 'Select Semester',
          label: current.description,
          options: _options,
          selectedValue: selectedId,
          showBorder: false,
          showArrow: true,
          selected: selected,
          onSelected: _select,
        );
      },
    );
  }
}

mixin SemesterPageState<T extends StatefulWidget> on State<T> {
  HolidayStatus currentHolidayStatus = HolidayTiming.cachedStatus;
  String? selectedSemesterName;
  int? selectedSemesterSessionId;

  Future<void> loadHolidayStatus({bool forceRefresh = false}) async {
    final status = await HolidayTiming.getTodayStatus(
      forceRefresh: forceRefresh,
    );
    if (mounted) setState(() => currentHolidayStatus = status);
  }

  Future<void> updateSemesterName() async {
    final item = await ScheduleService().resolveSemesterSessionItem(null);
    if (item != null && mounted && selectedSemesterSessionId == null) {
      setState(() => selectedSemesterName = item.description);
    }
  }

  void saveSemester(String key, SemesterSessionItem item) {
    final sessions = SemesterSessionSelector.sessions.value;
    final isLatest =
        item.semesterSessionId == sessions.firstOrNull?.semesterSessionId;
    Drafts.instance.write(key, isLatest ? '' : '${item.semesterSessionId}');
  }

  Future<void> restoreSemester(
    String key,
    ValueChanged<SemesterSessionItem> select,
  ) async {
    final id = int.tryParse(Drafts.instance.read(key));
    if (id == null) return;
    final item = await ScheduleService().resolveSemesterSessionItem(id);
    if (mounted && item != null && item.semesterSessionId == id) select(item);
  }
}
