part of 'package:preconnect/pages/home.dart';

extension _HomeDashboardView on _HomeDashboardState {
  Widget _buildHomeDashboardView(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgTop = isDark ? Colors.black : _HomeDashboardState._bgTop;
    final bgBottom = isDark ? Colors.black : _HomeDashboardState._bgBottom;

    return ValueListenableBuilder(
      valueListenable: HomeCardPreferences.decorationNotifier,
      builder: (context, decorationsEnabled, child) {
        final baseColor = Theme.of(context).scaffoldBackgroundColor;
        return Container(
          decoration: decorationsEnabled
              ? BoxDecoration(
                  color: baseColor,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [bgTop, bgBottom],
                  ),
                )
              : BoxDecoration(color: baseColor),
          child: SafeArea(
            top: !AppGlass.enabled,
            bottom: !AppGlass.enabled,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (decorationsEnabled)
                  Positioned.fill(
                    child: SafeArea(
                      bottom: false,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: pageDecorations(context),
                      ),
                    ),
                  ),
                Positioned.fill(child: AppUnderHeader(child: _content())),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _dayArrow(
    BuildContext context,
    IconData icon, {
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkResponse(
      onTap: enabled ? onTap : null,
      radius: 16,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: AppIcon(
          icon,
          size: 18,
          color: enabled
              ? AppPalette.textPrimary(context)
              : AppPalette.textSecondary(context).withValues(alpha: 0.4),
        ),
      ),
    );
  }

  Widget _content() {
    return FutureBuilder<_HomeData>(
      future: _future,
      builder: (context, snapshot) {
        final data = _latestData ?? snapshot.data;
        final isLoading =
            snapshot.connectionState == ConnectionState.waiting && data == null;
        if (isLoading) {
          return AppRefreshScroll(
            onRefresh: _handleRefresh,
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
            child: _HomeDashboardLoadingShell(
              onOpenSupport: () => showFundingSupportSheet(),
              onOpenSettings: () => widget.onNavigate(HomeTab.settings),
            ),
          );
        }

        final profile = data?.profile ?? const <String, String?>{};
        final photoUrl = data?.photoUrl;
        if (photoUrl != null && photoUrl.isNotEmpty) {
          CachedImage.precache(context, photoUrl);
        }
        final cardVisibility =
            data?.cardVisibility ?? HomeCardPreferences.defaults;
        final fullName = (profile['fullName'] ?? '').trim();
        final isOverviewLoading = data == null;
        final isTopBarLoading = data == null;
        final isTodayScheduleLoading =
            cardVisibility.showTodaySchedule && data == null;
        final ramadan = data?.ramadan ?? const RamadanStatus(isRamadan: false);
        final isRamadan = ramadan.isRamadan;
        final nextCountdownTarget = _nextRamadanTarget(
          sehri: ramadan.sehriEndsAt,
          iftar: ramadan.iftarAt,
        );
        final derived = _deriveDashboardValues(data);
        final now = DateTime.now();
        final schedule = _dayOffset == 0
            ? derived.today
            : _scheduleOn(
                data,
                DateTime(now.year, now.month, now.day + _dayOffset),
              );
        final today = schedule.weekday;
        final isExamWeekActive = schedule.isExamWeek;
        final todayScheduleStatus = schedule.status;
        final nextCountdown = derived.nextCountdown;
        final todayExams = schedule.exams;
        final visibleEntries = schedule.classes;
        return AppRefreshScroll(
          onRefresh: _handleRefresh,
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isTopBarLoading)
                const Shimmer(child: _HomeTopBarLoadingSkeleton())
              else
                _TopBar(
                  name: fullName,
                  photoUrl: photoUrl,
                  showNotificationsIcon: cardVisibility.showNotificationsIcon,
                  onOpenNotifications: () =>
                      widget.onNavigate(HomeTab.notifications),
                  onProfileTap: () => widget.onNavigate(HomeTab.profile),
                ),
              const Gap(12),
              StudentOverviewCard(
                studentId: profile['studentId'] ?? '',
                shortCode: profile['shortCode'] ?? '',
                department: profile['departmentName'] ?? '',
                currentSemester: profile['currentSemester'] ?? '',
                currentSessionSemesterId:
                    profile['currentSessionSemesterId'] ?? '',
                onOpenSupport: () => showFundingSupportSheet(),
                onOpenSettings: () => widget.onNavigate(HomeTab.settings),
                isLoading: isOverviewLoading,
                showSupportButton: cardVisibility.showFundingSection,
                countdown:
                    !cardVisibility.showExamCountdownCard ||
                        nextCountdown == null
                    ? null
                    : InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => widget.onNavigate(nextCountdown.tab),
                        child: ExamCountdownCard(
                          title: nextCountdown.title,
                          targetDateTime: nextCountdown.targetDateTime,
                          subtitle: nextCountdown.subtitle,
                        ),
                      ),
              ),
              const Gap(12),
              if (isTodayScheduleLoading) ...[
                const Shimmer(child: _TodayScheduleLoadingSkeleton()),
              ] else if (cardVisibility.showTodaySchedule) ...[
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => widget.onNavigate(
                            (todayExams.isNotEmpty || isExamWeekActive)
                                ? HomeTab.examSchedule
                                : HomeTab.studentSchedule,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: AppSectionTitle(
                              title: dayHeading(_dayOffset, today),
                            ),
                          ),
                        ),
                      ),
                      _dayArrow(
                        context,
                        Icons.chevron_left_rounded,
                        enabled: _canDayBack,
                        onTap: () => _changeDayOffset(-1),
                      ),
                      Text(
                        AppTime.formatDayMonth(schedule.day),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AppPalette.textPrimary(context),
                        ),
                      ),
                      _dayArrow(
                        context,
                        Icons.chevron_right_rounded,
                        enabled: _canDayForward,
                        onTap: () => _changeDayOffset(1),
                      ),
                    ],
                  ),
                ),
                const Gap(12),
                if (todayExams.isNotEmpty)
                  ...todayExams.map(
                    (exam) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: InkWell(
                        onTap: () => widget.onNavigate(HomeTab.examSchedule),
                        child: AppCard(
                          isHighlighted:
                              _dayOffset == 0 &&
                              AppTime.isCurrentOrNextSlot(
                                exam.startTime,
                                exam.endTime,
                                todayExams.map(
                                  (item) => (item.startTime, item.endTime),
                                ),
                              ),
                          highlightColor: ExamCard.typeColor(
                            isFinal: exam.type == 'Final',
                          ),
                          child: EntryRow(
                            sectionName: exam.sectionName,
                            badgeColor: ExamCard.typeColor(
                              isFinal: exam.type == 'Final',
                            ),
                            title: exam.courseCode,
                            detail: exam.type,
                            time: formatTimeRange(exam.startTime, exam.endTime),
                            room: exam.room ?? '',
                            faculty: exam.faculties,
                            singleLine: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (todayExams.isEmpty && visibleEntries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: InkWell(
                      onTap: () => widget.onNavigate(
                        isExamWeekActive
                            ? HomeTab.examSchedule
                            : HomeTab.studentSchedule,
                      ),
                      child: _ScheduleTile(
                        title: todayScheduleStatus.title,
                        subtitle: todayScheduleStatus.subtitle,
                        badge: todayScheduleStatus.badge,
                        color: _HomeDashboardState._primary,
                      ),
                    ),
                  )
                else if (visibleEntries.isNotEmpty)
                  ...visibleEntries.map(
                    (entry) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: InkWell(
                        onTap: () => widget.onNavigate(HomeTab.studentSchedule),
                        child: AppCard(
                          isHighlighted:
                              _dayOffset == 0 &&
                              AppTime.isCurrentOrNextSlot(
                                entry.startTime,
                                entry.endTime,
                                visibleEntries.map(
                                  (item) => (item.startTime, item.endTime),
                                ),
                              ),
                          child: EntryRow(
                            sectionName: entry.sectionName,
                            badgeColor: _HomeDashboardState._primary,
                            title: entry.courseCode,
                            detail: titleCaseWords(entry.courseType ?? ''),
                            time: formatTimeRange(
                              entry.startTime,
                              entry.endTime,
                            ),
                            room: entry.roomNumber ?? '',
                            faculty: entry.faculties,
                            singleLine: true,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
              if (cardVisibility.showRamadanCard && isRamadan)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppCard(
                    backgroundColor: Colors.transparent,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (nextCountdownTarget != null) ...[
                          _RamadanTopCountdown(
                            ramadanDay: ramadan.ramadanDay,
                            targetLabel: nextCountdownTarget,
                            targetTime: nextCountdownTarget == 'Sehri'
                                ? ramadan.sehriEndsAt
                                : ramadan.iftarAt,
                          ),
                          Divider(
                            height: 14,
                            thickness: 1,
                            color: AppPalette.textSecondary(context).withValues(
                              alpha:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? 0.20
                                  : 0.12,
                            ),
                          ),
                        ],
                        if (ramadan.sehriEndsAt != null ||
                            ramadan.iftarAt != null) ...[
                          Row(
                            children: [
                              if (ramadan.sehriEndsAt != null)
                                Expanded(
                                  child: _RamadanHeroTime(
                                    label: 'Sehri',
                                    value: AppTime.format(ramadan.sehriEndsAt),
                                  ),
                                ),
                              if (ramadan.sehriEndsAt != null &&
                                  ramadan.iftarAt != null)
                                const Gap(12),
                              if (ramadan.iftarAt != null)
                                Expanded(
                                  child: _RamadanHeroTime(
                                    label: 'Iftar',
                                    value: AppTime.format(ramadan.iftarAt),
                                    alignRight: true,
                                  ),
                                ),
                            ],
                          ),
                          const Gap(2),
                        ],
                      ],
                    ),
                  ),
                ),
              if (cardVisibility.showAnnouncements) const AnnouncementSlider(),
              if (cardVisibility.showQuickAccessSection) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Expanded(
                      child: AppSectionTitle(title: 'Quick Access'),
                    ),
                    const AppGlassIconButton(
                      icon: Icons.star_border_rounded,
                      tooltip: 'Rate',
                      onTap: InAppReviewPrompt.rate,
                    ),
                    const Gap(8),
                    AppGlassIconButton(
                      icon: Icons.list_alt_rounded,
                      tooltip: 'What\'s New',
                      onTap: () => WhatsNew.show(context),
                    ),
                    const Gap(8),
                    AppGlassIconButton(
                      icon: Icons.share_outlined,
                      tooltip: 'Share',
                      onTap: () => SharePlus.instance.share(
                        ShareParams(
                          text:
                              'PreConnect • Prepare. Connect. Succeed.\n\n'
                              '${ApiConfig.storeLinksText}',
                          subject: 'PreConnect • Prepare. Connect. Succeed.',
                        ),
                      ),
                    ),
                  ],
                ),
                const Gap(12),
                QuickAccessGrid(
                  items: defaultQuickAccessItems(onTap: widget.onNavigate),
                ),
              ],
              const Gap(12),
              if (data == null)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: _CampusMapLoadingSkeleton(),
                ),
              if (cardVisibility.showCampusMapContacts) ...[
                ActionBannerCard(
                  icon: Icons.location_on_rounded,
                  title: 'Campus Map & Contacts',
                  subtitle: 'Location and emergency contacts',
                  iconColor: AppPalette.primary,
                  onTap: () => showCampusMapBottomSheet(context),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _HomeDashboardLoadingShell extends StatelessWidget {
  const _HomeDashboardLoadingShell({
    required this.onOpenSupport,
    required this.onOpenSettings,
  });

  final Future<void> Function() onOpenSupport;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final showSupport = HomeCardPreferences.loadSync().showFundingSection;
    return Shimmer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _HomeTopBarLoadingSkeleton(),
          const Gap(12),
          StudentOverviewCard(
            studentId: '',
            shortCode: '',
            department: '',
            currentSemester: '',
            currentSessionSemesterId: '',
            onOpenSupport: onOpenSupport,
            onOpenSettings: onOpenSettings,
            isLoading: true,
            showSupportButton: showSupport,
          ),
          const Gap(12),
          const _TodayScheduleLoadingSkeleton(),
          const _QuickAccessLoadingSkeleton(),
          const Gap(12),
          const _CampusMapLoadingSkeleton(),
        ],
      ),
    );
  }
}

class _HomeTopBarLoadingSkeleton extends StatelessWidget {
  const _HomeTopBarLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        ShimmerContainer(
          width: 42,
          height: 42,
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        Gap(12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShimmerContainer(width: 92, height: 10),
              Gap(8),
              ShimmerContainer(width: 148, height: 18),
            ],
          ),
        ),
        Gap(12),
        ShimmerContainer(
          width: 44,
          height: 44,
          borderRadius: BorderRadius.all(Radius.circular(999)),
        ),
      ],
    );
  }
}

class _ActionBannerLoadingSkeleton extends StatelessWidget {
  const _ActionBannerLoadingSkeleton({required this.showTrailingIcon});

  final bool showTrailingIcon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textWidth =
              constraints.maxWidth - 30 - 12 - (showTrailingIcon ? 36 : 0);
          final safeTextWidth = textWidth < 0 ? 0.0 : textWidth;
          final titleWidth = safeTextWidth * 0.58;
          final subtitleWidth = safeTextWidth * 0.82;
          return Row(
            children: [
              const ShimmerContainer(
                width: 30,
                height: 30,
                borderRadius: BorderRadius.all(Radius.circular(10)),
              ),
              const Gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ShimmerContainer(width: titleWidth, height: 15),
                    const Gap(5),
                    ShimmerContainer(width: subtitleWidth, height: 11),
                  ],
                ),
              ),
              if (showTrailingIcon) ...[
                const Gap(12),
                const ShimmerContainer(
                  width: 24,
                  height: 24,
                  borderRadius: BorderRadius.all(Radius.circular(8)),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _TodayScheduleLoadingSkeleton extends StatelessWidget {
  const _TodayScheduleLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: ShimmerContainer(width: 140, height: 18)),
              Gap(16),
              ShimmerContainer(width: 116, height: 18),
            ],
          ),
          Gap(12),
          _ScheduleTileLoadingSkeleton(),
        ],
      ),
    );
  }
}

class _ScheduleTileLoadingSkeleton extends StatelessWidget {
  const _ScheduleTileLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth;
          return Row(
            children: [
              const ShimmerContainer(
                width: 40,
                height: 40,
                borderRadius: BorderRadius.all(Radius.circular(12)),
              ),
              const Gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ShimmerContainer(width: maxWidth * 0.46, height: 14),
                    const Gap(6),
                    ShimmerContainer(width: maxWidth * 0.58, height: 11),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _QuickAccessLoadingSkeleton extends StatelessWidget {
  const _QuickAccessLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Expanded(child: ShimmerContainer(width: 128, height: 20)),
            Gap(16),
            ShimmerContainer(width: 68, height: 18),
            Gap(12),
            ShimmerContainer(width: 74, height: 18),
          ],
        ),
        const Gap(12),
        LayoutBuilder(
          builder: (context, constraints) {
            final layout = quickAccessGridLayout(constraints.maxWidth);
            return Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                runAlignment: WrapAlignment.center,
                spacing: layout.spacing,
                runSpacing: layout.spacing,
                children: List<Widget>.generate(
                  8,
                  (_) =>
                      _QuickAccessItemLoadingSkeleton(width: layout.itemWidth),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _QuickAccessItemLoadingSkeleton extends StatelessWidget {
  const _QuickAccessItemLoadingSkeleton({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    final itemWidth = width - 18;
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const ShimmerContainer(
              width: 38,
              height: 38,
              borderRadius: BorderRadius.all(Radius.circular(12)),
            ),
            const Gap(12),
            ShimmerContainer(width: itemWidth * 0.76, height: 14),
            const Gap(2),
            ShimmerContainer(width: itemWidth * 0.62, height: 11),
          ],
        ),
      ),
    );
  }
}

class _CampusMapLoadingSkeleton extends StatelessWidget {
  const _CampusMapLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return const _ActionBannerLoadingSkeleton(showTrailingIcon: true);
  }
}
