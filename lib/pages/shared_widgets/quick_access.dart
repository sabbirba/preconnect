part of 'package:preconnect/pages/ui_kit.dart';

class QuickAccessItem {
  const QuickAccessItem({
    required this.icon,
    this.iconWidget,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final Widget? iconWidget;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;
}

List<QuickAccessItem> defaultQuickAccessItems({
  required void Function(HomeTab tab) onTap,
}) => <QuickAccessItem>[
  QuickAccessItem(
    icon: Icons.person_outline,
    title: 'Profile',
    subtitle: 'Info & ID',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.profile),
  ),
  QuickAccessItem(
    icon: Icons.chat_bubble_outline_rounded,
    title: 'Chat',
    subtitle: 'Lounge',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.chat),
  ),
  QuickAccessItem(
    icon: Icons.schedule_outlined,
    title: 'Class',
    subtitle: 'Schedules',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.studentSchedule),
  ),
  QuickAccessItem(
    icon: Icons.assignment_outlined,
    title: 'Exam',
    subtitle: 'Schedules',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.examSchedule),
  ),
  QuickAccessItem(
    icon: Icons.alarm_outlined,
    title: 'Alarm',
    subtitle: 'Reminders',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.alarms),
  ),
  QuickAccessItem(
    icon: Icons.edit_calendar_outlined,
    title: 'Custom',
    subtitle: 'Schedules',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.personalSchedules),
  ),
  QuickAccessItem(
    icon: Icons.people_outline_rounded,
    title: 'Friends',
    subtitle: 'Schedules',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.friendSchedule),
  ),
  QuickAccessItem(
    icon: Icons.trending_up_rounded,
    title: 'Degree',
    subtitle: 'Progress',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.degreeProgress),
  ),
  QuickAccessItem(
    icon: Icons.local_library_outlined,
    title: 'Library',
    subtitle: 'LibSync',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.libSync),
  ),
  QuickAccessItem(
    icon: Icons.computer_outlined,
    title: 'Free',
    subtitle: 'Labs',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.freeLabs),
  ),
  QuickAccessItem(
    icon: Icons.insights_outlined,
    title: 'Seat',
    subtitle: 'Status',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.seatStatus),
  ),
  QuickAccessItem(
    icon: Icons.directions_bus_rounded,
    title: 'Bus',
    subtitle: 'Routes',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.bus),
  ),
  QuickAccessItem(
    icon: Icons.local_printshop_outlined,
    title: 'Printer',
    subtitle: 'Campus',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.campusPrinter),
  ),
  QuickAccessItem(
    icon: Icons.folder_copy_outlined,
    title: 'Course',
    subtitle: 'Materials',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.materials),
  ),
  QuickAccessItem(
    icon: Icons.library_books_outlined,
    title: 'DSpace',
    subtitle: 'Repository',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.dspace),
  ),
  QuickAccessItem(
    icon: Icons.calendar_today_outlined,
    title: 'Events',
    subtitle: 'Academic',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.calendar),
  ),
  QuickAccessItem(
    icon: Icons.developer_mode_outlined,
    iconWidget: const PreConnectGitHubIcon(size: 22, color: AppPalette.primary),
    title: 'Devs',
    subtitle: 'Support',
    color: AppPalette.primary,
    onTap: () => onTap(HomeTab.devs),
  ),
];

class QuickAccessGrid extends StatefulWidget {
  const QuickAccessGrid({super.key, required this.items});

  static const int initialVisibleCount = 8;
  static const int collapsedPreviewCount = 4;

  final List<QuickAccessItem> items;

  @override
  State<QuickAccessGrid> createState() => _QuickAccessGridState();
}

class _QuickAccessGridState extends State<QuickAccessGrid> {
  bool _expanded = false;

  void _toggleExpanded() {
    setState(() {
      _expanded = !_expanded;
    });
  }

  @override
  Widget build(BuildContext context) {
    final staticItems = widget.items
        .take(QuickAccessGrid.initialVisibleCount)
        .toList();
    final expandableItems = widget.items
        .skip(QuickAccessGrid.initialVisibleCount)
        .toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = quickAccessGridLayout(constraints.maxWidth);

        Widget buildCard(QuickAccessItem item, {VoidCallback? onTap}) {
          return QuickAccessCard(
            width: layout.itemWidth,
            icon: item.icon,
            iconWidget: item.iconWidget,
            title: item.title,
            subtitle: item.subtitle,
            color: item.color,
            onTap: onTap ?? item.onTap,
          );
        }

        Widget buildWrap(List<QuickAccessItem> items, {VoidCallback? onTap}) {
          return Center(
            child: Wrap(
              alignment: WrapAlignment.center,
              runAlignment: WrapAlignment.center,
              spacing: layout.spacing,
              runSpacing: layout.spacing,
              children: items
                  .map((item) => buildCard(item, onTap: onTap))
                  .toList(),
            ),
          );
        }

        if (expandableItems.isEmpty) {
          return buildWrap(staticItems);
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            buildWrap(staticItems),
            AnimatedSize(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
              alignment: Alignment.topCenter,
              child: _expanded
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: EdgeInsets.only(top: layout.spacing),
                          child: buildWrap(expandableItems),
                        ),
                        const Gap(16),
                        _buildToggle(label: 'Show Less', rotated: true),
                      ],
                    )
                  : Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        GestureDetector(
                          onTap: _toggleExpanded,
                          behavior: HitTestBehavior.opaque,
                          child: IgnorePointer(
                            child: Padding(
                              padding: EdgeInsets.only(
                                top: layout.spacing,
                                bottom: 12,
                              ),
                              child: ClipRect(
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  heightFactor: 0.5,
                                  child: ShaderMask(
                                    shaderCallback: (rect) {
                                      return const LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.black,
                                          Colors.transparent,
                                        ],
                                        stops: [0.0, 0.5],
                                      ).createShader(
                                        Rect.fromLTRB(
                                          0,
                                          0,
                                          rect.width,
                                          rect.height,
                                        ),
                                      );
                                    },
                                    blendMode: BlendMode.dstIn,
                                    child: buildWrap(
                                      expandableItems
                                          .take(
                                            QuickAccessGrid
                                                .collapsedPreviewCount,
                                          )
                                          .toList(),
                                      onTap: () {},
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        _buildToggle(label: 'Show More', rotated: false),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildToggle({required String label, required bool rotated}) {
    return AppDividerActions(
      showLines: false,
      actions: [
        AppDividerAction(
          label: label,
          onPressed: _toggleExpanded,
          pointsUp: rotated,
        ),
      ],
    );
  }
}
