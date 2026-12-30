import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/api/api_client.dart';
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/api/exam_map.dart';
import 'package:preconnect/api/profile.dart';
import 'package:preconnect/api/custom_schedules.dart';
import 'package:preconnect/api/extra_classes.dart';
import 'package:preconnect/api/schedule.dart';
import 'package:preconnect/pages/class_schedule.dart';
import 'package:preconnect/pages/exam_schedule.dart';
import 'package:preconnect/pages/degree_progress.dart';
import 'package:preconnect/pages/alarms.dart';
import 'package:preconnect/pages/free_labs.dart';
import 'package:preconnect/pages/student_profile.dart';
import 'package:preconnect/pages/friend_schedule.dart';
import 'package:preconnect/pages/devs.dart';
import 'package:preconnect/pages/calendar.dart';
import 'package:preconnect/pages/bus.dart';
import 'package:preconnect/pages/seat_status.dart';
import 'package:preconnect/pages/custom_schedules.dart';
import 'package:preconnect/pages/custom_sections/schedules_shared.dart';
import 'package:preconnect/pages/notifications.dart';
import 'package:preconnect/pages/settings.dart';
import 'package:preconnect/pages/wifi_printer.dart';
import 'package:preconnect/libsync/libsync_page.dart';
import 'package:preconnect/pages/dspace_browser.dart';
import 'package:preconnect/pages/materials.dart';
import 'package:preconnect/pages/whats_new.dart';
import 'package:preconnect/pages/wishlist.dart';
import 'package:share_plus/share_plus.dart';
import 'package:preconnect/pages/home_tab.dart';
import 'package:preconnect/tools/native_shell.dart';
import 'package:preconnect/pages/home_sections/announcement_slider.dart';
import 'package:preconnect/pages/home_sections/exam_countdown.dart';
import 'package:preconnect/pages/home_sections/student_overview.dart';
import 'package:preconnect/features/schedule/application/today_widget.dart';
import 'package:preconnect/features/schedule/application/session_resolver.dart';
import 'package:preconnect/pages/shared_widgets/map_shared.dart';
import 'package:preconnect/pages/shared_widgets/exam_filter.dart';
import 'package:preconnect/model/section_info.dart' as section;
import 'package:preconnect/model/custom_schedule.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/network_assist.dart';
import 'package:preconnect/tools/cached_image.dart';
import 'package:preconnect/tools/quiet_controller.dart';
import 'package:preconnect/api/repository_cache.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'package:preconnect/tools/wifi_http.dart';
import 'package:preconnect/tools/string_utils.dart';
import 'package:preconnect/tools/exam_visibility.dart';
import 'package:preconnect/tools/last_screen.dart';
import 'package:preconnect/tools/holiday.dart';
import 'package:preconnect/tools/ramadan.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/pages/shared_widgets/online_guard.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:preconnect/tools/time_utils.dart';
import 'package:preconnect/pages/shared_widgets/permission_helper.dart';
import 'package:preconnect/pages/shared_widgets/entry_card.dart';
import 'package:preconnect/pages/shared_widgets/exam_card.dart';
import 'package:preconnect/pages/chat_pages.dart';

part 'home_sections/dashboard_data.dart';
part 'home_sections/dashboard_view.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.initialTab = HomeTab.dashboard});

  final HomeTab initialTab;

  static final StreamController<HomeTab> _shortcutTabController =
      StreamController<HomeTab>.broadcast();
  static HomeTab? _pendingShortcutTab;

  static void requestShortcutTab(HomeTab tab) {
    _pendingShortcutTab = tab;
    _shortcutTabController.add(tab);
  }

  static HomeTab? takePendingShortcutTab() {
    final pending = _pendingShortcutTab;
    _pendingShortcutTab = null;
    return pending;
  }

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  HomeTab selectedTab = HomeTab.dashboard;
  StreamSubscription<HomeTab>? _shortcutTabSubscription;
  late final Map<HomeTab, Widget> _cachedPages = {
    HomeTab.settings: const SettingsPage(),
    HomeTab.notifications: const NotificationsPage(),
    HomeTab.dashboard: _HomeDashboard(onNavigate: _setTab),
    HomeTab.bus: const BusPage(),
    HomeTab.freeLabs: const FreeLabsPage(),
    HomeTab.calendar: const CalendarPage(),
    HomeTab.profile: const StudentProfile(),
    HomeTab.studentSchedule: const ClassSchedulePage(),
    HomeTab.examSchedule: const ExamSchedule(),
    HomeTab.seatStatus: const SeatStatusPage(),
    HomeTab.degreeProgress: const DegreeProgressPage(),
    HomeTab.alarms: const AlarmPage(),
    HomeTab.friendSchedule: const FriendSchedulePage(),
    HomeTab.campusPrinter: const CampusPrinterPage(),
    HomeTab.devs: const DevsPage(),
    HomeTab.personalSchedules: const CustomSchedulesPage(),
    HomeTab.libSync: const LibSyncPage(),
    HomeTab.dspace: const DSpaceBrowserPage(),
    HomeTab.materials: const MaterialsPage(),
    HomeTab.wishlist: const WishlistPage(),
    HomeTab.chat: const ChatPageLoader(),
  };
  late final List<HomeTab> _tabOrder = [
    HomeTab.dashboard,
    ...HomeTab.values.where((tab) => tab != HomeTab.dashboard),
  ];
  late final AnimationController _swipe = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..addListener(_onSwipeMoved);
  bool _swipingNested = false;
  double _nestedDrag = 0;
  final Set<HomeTab> _builtTabs = {HomeTab.dashboard};

  @override
  void initState() {
    super.initState();
    selectedTab = widget.initialTab;
    final pendingShortcutTab = HomePage.takePendingShortcutTab();
    if (pendingShortcutTab != null) {
      selectedTab = pendingShortcutTab;
      _builtTabs.add(pendingShortcutTab);
    } else {
      _builtTabs.add(selectedTab);
    }
    HomeTabRegistry.setActive(selectedTab);
    HomeTabRegistry.activeTab.addListener(_onRegistryTabChanged);
    _shortcutTabSubscription = HomePage._shortcutTabController.stream.listen((
      tab,
    ) {
      if (!mounted) return;
      _setTab(tab);
    });
    unawaited(_persistSelectedTab(selectedTab));
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onGlobalPointer);
    _prebuildTimer = Timer(const Duration(seconds: 2), _prebuildNext);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => LastScreen.instance.restore(),
    );
    if (kIsWeb) return;
    unawaited(QuietModeController.instance.refresh());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await AppPermissionHelper.checkAndRequestOnStartup(context);
      if (!mounted) return;
      final shown = await WhatsNew.showAfterUpdate(context);
      if (!shown) await InAppReviewPrompt.requestAfterThreeDays();
    });
  }

  static const _prebuildTabs = [
    HomeTab.studentSchedule,
    HomeTab.examSchedule,
    HomeTab.profile,
  ];

  Timer? _prebuildTimer;
  DateTime _lastPointerAt = DateTime.fromMillisecondsSinceEpoch(0);

  void _onGlobalPointer(PointerEvent event) {
    _lastPointerAt = DateTime.now();
  }

  void _prebuildNext() {
    if (!mounted) return;
    if (DateTime.now().difference(_lastPointerAt) <
        const Duration(milliseconds: 1500)) {
      _prebuildTimer = Timer(const Duration(milliseconds: 700), _prebuildNext);
      return;
    }
    final next = _prebuildTabs
        .where((tab) => !_builtTabs.contains(tab))
        .firstOrNull;
    if (next == null) return;
    final binding = SchedulerBinding.instance;
    if (selectedTab != HomeTab.dashboard ||
        binding.hasScheduledFrame ||
        binding.schedulerPhase != SchedulerPhase.idle) {
      _prebuildTimer = Timer(const Duration(milliseconds: 700), _prebuildNext);
      return;
    }
    setState(() => _builtTabs.add(next));
    _prebuildTimer = Timer(const Duration(milliseconds: 500), _prebuildNext);
  }

  @override
  void dispose() {
    _swipe.dispose();
    _prebuildTimer?.cancel();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onGlobalPointer);
    _shortcutTabSubscription?.cancel();
    HomeTabRegistry.activeTab.removeListener(_onRegistryTabChanged);
    super.dispose();
  }

  void _onRegistryTabChanged() {
    if (!context.mounted) return;
    final requestedTab = HomeTabRegistry.activeTab.value;
    if (requestedTab == selectedTab) return;
    _setTab(requestedTab);
  }

  void _setTab(HomeTab tab) {
    if (selectedTab == tab) {
      HomeTabRegistry.setActive(tab);
      unawaited(_persistSelectedTab(tab));
      return;
    }
    final shouldJumpClass = tab == HomeTab.studentSchedule;
    final shouldJumpExam = tab == HomeTab.examSchedule;
    LastScreen.instance.forget();
    NativeShell.clear();
    _swipe.value = 0;
    setState(() {
      selectedTab = tab;
    });
    HomeTabRegistry.setActive(tab);
    unawaited(_persistSelectedTab(tab));
    if (tab == HomeTab.dashboard) {
      RefreshBus.instance.notify(reason: 'home_tab');
    }
    if (shouldJumpClass || shouldJumpExam) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || selectedTab != tab) return;
        if (shouldJumpClass) {
          ClassSchedulePage.requestJump();
        } else if (shouldJumpExam) {
          ExamSchedule.requestJump();
        }
      });
    }
  }

  Future<void> _persistSelectedTab(HomeTab tab) async {
    try {
      await RepositoryCache.instance.writeString(StorageKeys.homeTab, tab.name);
    } catch (_) {}
  }

  double get _width => MediaQuery.sizeOf(context).width;

  void _onSwipeMoved() {
    NativeShell.slide(_swipe.value * _width);
  }

  void _onSwipeStart(DragStartDetails details) {
    _swipingNested = HomeTabRegistry.isNested(selectedTab);
    _nestedDrag = 0;
  }

  void _onSwipeUpdate(DragUpdateDetails details) {
    if (_swipingNested) {
      _nestedDrag += details.delta.dx;
    } else {
      _swipe.value += details.delta.dx / _width;
    }
  }

  Future<void> _onSwipeEnd(DragEndDetails details) async {
    final speed = details.velocity.pixelsPerSecond.dx / _width;
    final moved = _swipingNested ? _nestedDrag / _width : _swipe.value;
    final goesBack = speed.abs() > 1 ? speed > 0 : moved > 0.5;
    if (_swipingNested) {
      if (goesBack) _handleBack();
      return;
    }
    if (!goesBack) {
      await _swipe.animateTo(0, curve: Curves.easeOutCubic);
      return;
    }
    await _swipe.animateTo(1, curve: Curves.easeOutCubic);
    if (mounted) _setTab(HomeTab.dashboard);
  }

  Widget _tabView(HomeTab tab) {
    final shown = tab == selectedTab;
    final isHome = tab == HomeTab.dashboard;
    if (shown) _builtTabs.add(tab);
    final child = _builtTabs.contains(tab)
        ? RepaintBoundary(
            child: LastScreen.instance.keepScroll(tab.name, _cachedPages[tab]!),
          )
        : const SizedBox.shrink();
    return AnimatedBuilder(
      animation: _swipe,
      child: child,
      builder: (context, child) {
        final moved = _swipe.value;
        return Offstage(
          offstage: !shown && !(isHome && moved > 0),
          child: TickerMode(
            enabled: shown,
            child: FractionalTranslation(
              translation: Offset(
                moved == 0
                    ? 0
                    : shown
                    ? moved
                    : (moved - 1) * 0.3,
                0,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  boxShadow: shown && moved > 0
                      ? const [
                          BoxShadow(color: Color(0x33000000), blurRadius: 18),
                        ]
                      : null,
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }

  void _handleBack() {
    if (selectedTab == HomeTab.dashboard) return;
    if (HomeTabRegistry.handleBack(selectedTab)) return;
    _setTab(HomeTab.dashboard);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: selectedTab == HomeTab.dashboard,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && selectedTab != HomeTab.dashboard) {
          _handleBack();
        }
      },
      child: Scaffold(
        body: AppBackScope(
          canGoBack: selectedTab != HomeTab.dashboard,
          onBack: _handleBack,
          child: Stack(
            fit: StackFit.expand,
            children: [
              for (final tab in _tabOrder) _tabView(tab),
              if (appCupertino && selectedTab != HomeTab.dashboard)
                Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 20,
                    height: double.infinity,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragStart: _onSwipeStart,
                      onHorizontalDragUpdate: _onSwipeUpdate,
                      onHorizontalDragEnd: _onSwipeEnd,
                      onHorizontalDragCancel: () => _swipe.animateTo(0),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.name,
    required this.photoUrl,
    required this.showNotificationsIcon,
    required this.onOpenNotifications,
    required this.onProfileTap,
  });

  final String name;
  final String? photoUrl;
  final bool showNotificationsIcon;
  final VoidCallback onOpenNotifications;
  final VoidCallback onProfileTap;

  @override
  Widget build(BuildContext context) {
    if (photoUrl != null && photoUrl!.isNotEmpty) {
      CachedImage.precache(context, photoUrl!);
    }
    final textSecondary = AppPalette.textSecondary(context);
    final textPrimary = AppPalette.textPrimary(context);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onProfileTap,
              borderRadius: BorderRadius.circular(14),
              child: Row(
                children: [
                  if (photoUrl != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: CachedImage(
                        url: photoUrl!,
                        fit: BoxFit.cover,
                        width: 42,
                        height: 42,
                        filterQuality: FilterQuality.low,
                        placeholder: const SizedBox.shrink(),
                        error: const SizedBox.shrink(),
                      ),
                    ),
                    const Gap(12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Welcome Back',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                        const Gap(2),
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (showNotificationsIcon)
            AppNotificationsIconButton(onTap: onOpenNotifications),
        ],
      ),
    );
  }
}

typedef _ScheduleTile = AppScheduleTile;

class _RamadanHeroTime extends StatelessWidget {
  const _RamadanHeroTime({
    required this.label,
    required this.value,
    this.alignRight = false,
  });

  final String label;
  final String value;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    final icon = label.toLowerCase() == 'sehri'
        ? Icons.nightlight_round
        : Icons.wb_sunny_outlined;
    return Column(
      crossAxisAlignment: alignRight
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: 14, color: AppPalette.textSecondary(context)),
            const Gap(5),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppPalette.textSecondary(context),
              ),
            ),
          ],
        ),
        const Gap(2),
        Text(
          value,
          textAlign: alignRight ? TextAlign.right : TextAlign.left,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: AppPalette.textPrimary(context),
            height: 1.0,
          ),
        ),
      ],
    );
  }
}

class _RamadanTopCountdown extends StatefulWidget {
  const _RamadanTopCountdown({
    required this.ramadanDay,
    required this.targetLabel,
    required this.targetTime,
  });

  final int? ramadanDay;
  final String targetLabel;
  final String? targetTime;

  @override
  State<_RamadanTopCountdown> createState() => _RamadanTopCountdownState();
}

class _RamadanTopCountdownState extends State<_RamadanTopCountdown> {
  final Stream<int> _ticker =
      Stream<int>.periodic(
        const Duration(seconds: 1),
        (tick) => tick,
      ).asBroadcastStream(
        onListen: (subscription) => subscription.resume(),
        onCancel: (subscription) => subscription.pause(),
      );

  @override
  Widget build(BuildContext context) {
    final targetTime = widget.targetTime;
    final ramadanDay = widget.ramadanDay;
    final targetLabel = widget.targetLabel;
    if (targetTime == null || targetTime.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      width: double.infinity,
      child: StreamBuilder<int>(
        stream: _ticker,
        builder: (context, snapshot) {
          final now = DateTime.now();
          final remaining = _nextDailyAt(targetTime, now)?.difference(now);
          if (remaining == null) return const SizedBox.shrink();
          return Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$targetLabel • ${AppTime.format(targetTime)}',
                      style: TextStyle(
                        color: AppPalette.textSecondary(context),
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Gap(2),
                    Text(
                      ramadanDay == null
                          ? 'Ramadan'
                          : 'Ramadan Day $ramadanDay',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.textPrimary(context),
                      ),
                    ),
                  ],
                ),
              ),
              const Gap(8),
              CountdownDigital(showSeconds: true, remaining: remaining),
            ],
          );
        },
      ),
    );
  }
}

DateTime? _nextDailyAt(String? time, DateTime now) {
  final parsed = AppTime.parseTime(time);
  if (parsed == null) return null;
  final target = DateTime(
    now.year,
    now.month,
    now.day,
    parsed.hour,
    parsed.minute,
  );
  return target.isAfter(now) ? target : target.add(const Duration(days: 1));
}

class _HomeData {
  _HomeData({
    required this.profile,
    required this.entries,
    required this.photoUrl,
    required this.sections,
    required this.examOverrides,
    required this.personalSchedules,
    required this.isRamadan,
    required this.ramadan,
    required this.holiday,
    required this.cardVisibility,
    this.scheduleJson,
    this.advisingInfo,
    this.extraSections = const <section.Section>[],
  });

  final List<section.Section> extraSections;
  final Map<String, String?>? profile;
  final List<_ScheduleEntry> entries;
  final String? photoUrl;
  final List<section.Section> sections;
  final Map<String, ExamScheduleOverride> examOverrides;
  final List<CustomSchedule> personalSchedules;
  final bool isRamadan;
  final RamadanStatus ramadan;
  final HolidayStatus holiday;
  final HomeCardVisibility cardVisibility;
  final String? scheduleJson;
  final Map<String, String?>? advisingInfo;

  bool get hasProfileIdentity {
    final profileData = profile;
    if (profileData == null) return false;
    final studentId = (profileData['studentId'] ?? '').trim();
    final fullName = (profileData['fullName'] ?? '').trim();
    return studentId.isNotEmpty && fullName.isNotEmpty;
  }

  _HomeData copyWith({
    HomeCardVisibility? cardVisibility,
    Map<String, String?>? advisingInfo,
  }) {
    return _HomeData(
      profile: profile,
      entries: entries,
      photoUrl: photoUrl,
      sections: sections,
      examOverrides: examOverrides,
      personalSchedules: personalSchedules,
      isRamadan: isRamadan,
      ramadan: ramadan,
      holiday: holiday,
      cardVisibility: cardVisibility ?? this.cardVisibility,
      scheduleJson: scheduleJson,
      advisingInfo: advisingInfo ?? this.advisingInfo,
      extraSections: extraSections,
    );
  }

  bool sameContentAs(_HomeData other) {
    if (identical(this, other)) return true;
    try {
      return jsonEncode(_signature()) == jsonEncode(other._signature());
    } catch (_) {
      return false;
    }
  }

  Map<String, dynamic> _signature() => <String, dynamic>{
    ...toCacheJson(),
    'ramadanFull': ramadan.toCacheJson(),
    'examOverridesFull': examOverrides.map(
      (key, value) => MapEntry(key, value.toJson()),
    ),
  };

  Map<String, dynamic> toCacheJson() {
    return <String, dynamic>{
      'profile': profile,
      'photoUrl': photoUrl,
      'scheduleJson': scheduleJson,
      'extraSections': extraSections.map((item) => item.toJson()).toList(),
      'personalSchedules': personalSchedules
          .map((item) => item.toJson())
          .toList(),
      'isRamadan': isRamadan,
      'ramadan': {
        'isRamadan': ramadan.isRamadan,
        'sehriEndsAt': ramadan.sehriEndsAt,
        'iftarAt': ramadan.iftarAt,
      },
      'holiday': holiday.toCacheJson(),
      'cardVisibility': {
        'showQuickAccessSection': cardVisibility.showQuickAccessSection,
        'showRamadanCard': cardVisibility.showRamadanCard,
        'showTodaySchedule': cardVisibility.showTodaySchedule,
        'showExamCountdownCard': cardVisibility.showExamCountdownCard,
        'showDecorations': cardVisibility.showDecorations,
        'showCampusMapContacts': cardVisibility.showCampusMapContacts,
        'showNotificationsIcon': cardVisibility.showNotificationsIcon,
        'showAnnouncements': cardVisibility.showAnnouncements,
        'showFundingSection': cardVisibility.showFundingSection,
      },
      'sections': scheduleJson,
      'examOverrides': examOverrides.map(
        (key, value) => MapEntry(key, <String, dynamic>{
          'midDate': value.midDate,
          'midStartTime': value.midStartTime,
          'midEndTime': value.midEndTime,
          'midRoomNumber': value.midRoomNumber,
          'finalDate': value.finalDate,
          'finalStartTime': value.finalStartTime,
          'finalEndTime': value.finalEndTime,
          'finalRoomNumber': value.finalRoomNumber,
        }),
      ),
      'advisingInfo': advisingInfo,
    };
  }

  static _HomeData? fromCache(Map<String, dynamic> json) {
    final profileJson = json['profile'];
    final profile = profileJson is Map
        ? profileJson.map((key, value) => MapEntry('$key', value?.toString()))
        : null;
    final scheduleJson = json['scheduleJson']?.toString();
    final sections = section.parseSectionsFromScheduleJson(scheduleJson);
    final extraJson = json['extraSections'];
    final extraSections = extraJson is List
        ? extraJson
              .whereType<Map>()
              .map(
                (item) =>
                    section.Section.fromJson(Map<String, dynamic>.from(item)),
              )
              .toList(growable: false)
        : const <section.Section>[];
    final personalSchedulesJson = json['personalSchedules'];
    final personalSchedules = personalSchedulesJson is List
        ? personalSchedulesJson
              .whereType<Map>()
              .map(
                (item) =>
                    CustomSchedule.fromJson(Map<String, dynamic>.from(item)),
              )
              .toList(growable: false)
        : const <CustomSchedule>[];
    final ramadanJson = json['ramadan'];
    final ramadan = ramadanJson is Map
        ? RamadanStatus(
            isRamadan: ramadanJson['isRamadan'] == true,
            sehriEndsAt: ramadanJson['sehriEndsAt']?.toString(),
            iftarAt: ramadanJson['iftarAt']?.toString(),
          )
        : const RamadanStatus(isRamadan: false);
    final holidayJson = json['holiday'];
    final holiday = holidayJson is Map
        ? HolidayStatus.fromCache(holidayJson)
        : HolidayStatus.empty;
    final visibilityJson = json['cardVisibility'];
    final cardVisibility = visibilityJson is Map
        ? HomeCardVisibility(
            showQuickAccessSection:
                visibilityJson['showQuickAccessSection'] == true,
            showRamadanCard: visibilityJson['showRamadanCard'] == true,
            showDecorations: visibilityJson['showDecorations'] == true,
            showTodaySchedule: visibilityJson['showTodaySchedule'] == true,
            showExamCountdownCard:
                visibilityJson['showExamCountdownCard'] == true,
            showCampusMapContacts:
                visibilityJson['showCampusMapContacts'] == true,
            showNotificationsIcon:
                visibilityJson['showNotificationsIcon'] == true,
            showAnnouncements: visibilityJson['showAnnouncements'] != false,
            showFundingSection: visibilityJson['showFundingSection'] == true,
          )
        : HomeCardPreferences.defaults;
    final overridesJson = json['examOverrides'];
    final examOverrides = <String, ExamScheduleOverride>{};
    if (overridesJson is Map) {
      for (final entry in overridesJson.entries) {
        final raw = entry.value;
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        examOverrides[entry.key.toString()] = ExamScheduleOverride(
          midDate: map['midDate']?.toString(),
          midStartTime: map['midStartTime']?.toString(),
          midEndTime: map['midEndTime']?.toString(),
          midRoomNumber: map['midRoomNumber']?.toString(),
          finalDate: map['finalDate']?.toString(),
          finalStartTime: map['finalStartTime']?.toString(),
          finalEndTime: map['finalEndTime']?.toString(),
          finalRoomNumber: map['finalRoomNumber']?.toString(),
        );
      }
    }
    final entries = _ScheduleEntry.buildEntries(
      sections: [...sections, ...extraSections],
      overrides: examOverrides,
      isRamadan: ramadan.isRamadan,
    );
    final advisingJson = json['advisingInfo'];
    final advisingInfo = advisingJson is Map
        ? advisingJson.map((key, value) => MapEntry('$key', value?.toString()))
        : null;
    final data = _HomeData(
      profile: profile,
      entries: entries,
      photoUrl: json['photoUrl']?.toString(),
      sections: sections,
      examOverrides: examOverrides,
      personalSchedules: personalSchedules,
      isRamadan: ramadan.isRamadan,
      ramadan: ramadan,
      holiday: holiday,
      cardVisibility: cardVisibility,
      scheduleJson: scheduleJson,
      advisingInfo: advisingInfo,
      extraSections: extraSections,
    );
    return data.hasProfileIdentity ? data : null;
  }
}

class _CountdownCardData {
  _CountdownCardData({
    required this.title,
    required this.targetDateTime,
    required this.tab,
    this.subtitle,
  });

  final String title;
  final DateTime targetDateTime;
  final HomeTab tab;
  final String? subtitle;
}

class _TodayExamEntry {
  _TodayExamEntry({
    required this.dateTime,
    required this.courseCode,
    required this.type,
    required this.sectionName,
    required this.faculties,
    required this.startTime,
    required this.endTime,
    required this.room,
  });

  final DateTime dateTime;
  final String courseCode;
  final String type;
  final String sectionName;
  final String faculties;
  final String? startTime;
  final String? endTime;
  final String? room;
}

class _ScheduleEntry {
  const _ScheduleEntry({
    required this.day,
    required this.startTime,
    required this.endTime,
    required this.courseCode,
    required this.sectionName,
    required this.roomNumber,
    required this.faculties,
    this.courseType,
    this.startDate,
    this.endDate,
  });

  final String day;
  final String startTime;
  final String endTime;
  final String courseCode;
  final String sectionName;
  final String? roomNumber;
  final String? faculties;
  final String? courseType;
  final String? startDate;
  final String? endDate;

  static List<_ScheduleEntry> buildEntries({
    required List<section.Section> sections,
    required Map<String, ExamScheduleOverride> overrides,
    required bool isRamadan,
  }) {
    final entries = <_ScheduleEntry>[];
    final seen = <String>{};
    for (final s in sections) {
      if (CourseSectionExamFilter.isFinishedAfterFinalExam(
        section: s,
        overrides: overrides,
      )) {
        continue;
      }
      for (final cs in s.sectionSchedule.classSchedules) {
        final adjusted = RamadanTiming.adjustRange(
          cs.startTime,
          cs.endTime,
          isRamadan: isRamadan,
        );
        final key =
            '${s.courseCode}|${s.sectionName}|${cs.day}|${adjusted.startTime}|${adjusted.endTime}|${s.roomNumber}';
        if (!seen.add(key)) continue;
        entries.add(
          _ScheduleEntry(
            day: cs.day,
            startTime: adjusted.startTime,
            endTime: adjusted.endTime,
            courseCode: s.courseCode,
            sectionName: s.sectionName,
            roomNumber: s.roomNumber,
            faculties: s.faculties,
            courseType: s.courseType,
            startDate: s.sectionSchedule.classStartDate,
            endDate: s.sectionSchedule.classEndDate,
          ),
        );
      }
    }
    return entries;
  }
}
