import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/tools/time_utils.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/features/schedule/application/today_widget.dart';
import 'package:preconnect/pages/home.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/refresh_bus.dart';

class WidgetSetupSheet extends StatefulWidget {
  const WidgetSetupSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showAppBottomSheet<void>(
      context,
      title: 'Home Screen Widget',
      initialChildSize: 0.72,
      builder: (sheetContext, textPrimary, textSecondary) {
        return const WidgetSetupSheet();
      },
    );
  }

  @override
  State<WidgetSetupSheet> createState() => _WidgetSetupSheetState();
}

class _WidgetSetupSheetState extends State<WidgetSetupSheet> {
  bool _isPinSupported = false;
  bool _needsExactUpdates = false;
  late final AppLifecycleListener _lifecycle;
  bool _isSyncing = false;
  TodayWidgetData? _widgetData;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshExactUpdates);
    _initData();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refreshExactUpdates() async {
    final needed = await TodayWidget.needsExactUpdates();
    if (mounted) setState(() => _needsExactUpdates = needed);
  }

  Future<void> _initData() async {
    final supported = await TodayWidget.isPinWidgetSupported();
    final needsExact = await TodayWidget.needsExactUpdates();
    var data = await TodayWidget.loadCurrent();
    if (data == null || (data.title.isEmpty && data.items.isEmpty)) {
      try {
        await syncTodayWidgetInBackground(forceRefresh: true);
        data = await TodayWidget.loadCurrent();
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _isPinSupported = supported;
        _needsExactUpdates = needsExact;
        _widgetData = data;
        _isLoading = false;
      });
    }
  }

  Future<void> _pinWidget() async {
    final success = await TodayWidget.requestPinWidget();
    if (!mounted) return;
    if (success) {
      showAppSnackBar(context, 'Home screen widget prompt opened.');
    } else {
      showAppSnackBar(
        context,
        'Automatic pinning not supported on this launcher.',
      );
    }
  }

  Future<void> _syncWidget() async {
    setState(() => _isSyncing = true);
    try {
      await syncTodayWidgetInBackground(forceRefresh: true);
    } catch (_) {}
    RefreshBus.instance.notify(reason: 'cache_cleared');
    final data = await TodayWidget.loadCurrent();
    if (!mounted) return;
    setState(() {
      _widgetData = data;
      _isSyncing = false;
    });
    showAppSnackBar(context, 'Widget schedule synced.');
  }

  @override
  Widget build(BuildContext context) {
    final dragController = bottomSheetScrollController(context);
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;

    return ListView(
      controller: dragController,
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _buildPreviewCard(context, textPrimary, textSecondary),
        const Gap(16),
        if (isAndroid && _isPinSupported) ...[
          AppActionButton(
            onPressed: _pinWidget,
            label: 'Add to Home Screen',
            icon: Icons.add_to_home_screen_rounded,
            outlined: false,
            backgroundColor: AppPalette.primary,
            foregroundColor: Colors.white,
          ),
          const Gap(12),
        ],
        if (isAndroid && _needsExactUpdates) ...[
          AppActionButton(
            onPressed: TodayWidget.allowExactUpdates,
            label: 'Allow On-Time Updates',
            icon: Icons.alarm_on_rounded,
            outlined: true,
          ),
          const Gap(12),
        ],
        Row(
          children: [
            Expanded(
              child: AppActionButton(
                onPressed: _isSyncing ? null : _syncWidget,
                isLoading: _isSyncing,
                label: 'Sync Widget Data',
                icon: Icons.sync_rounded,
                outlined: true,
              ),
            ),
          ],
        ),
        const Gap(16),
        Text(
          'How to Add Manually',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: textPrimary,
          ),
        ),
        const Gap(10),
        if (isAndroid) ...[
          _buildInstructionStep(
            context,
            step: '1',
            title: 'Touch & Hold Home Screen',
            body: 'Long press any empty area on your home screen.',
          ),
          const Gap(10),
          _buildInstructionStep(
            context,
            step: '2',
            title: 'Select Widgets',
            body: 'Tap Widgets from the popup menu.',
          ),
          const Gap(10),
          _buildInstructionStep(
            context,
            step: '3',
            title: 'Choose PreConnect',
            body:
                'Scroll to PreConnect and drag Today\'s Schedule to your home screen.',
          ),
        ] else ...[
          _buildInstructionStep(
            context,
            step: '1',
            title: 'Touch & Hold Home Screen',
            body:
                'Long press an empty area on your home screen until apps jiggle.',
          ),
          const Gap(10),
          _buildInstructionStep(
            context,
            step: '2',
            title: 'Tap the (+) Plus Button',
            body: 'Tap the + button in the top corner of your screen.',
          ),
          const Gap(10),
          _buildInstructionStep(
            context,
            step: '3',
            title: 'Add PreConnect Widget',
            body:
                'Search for PreConnect, select your preferred size, and tap Add Widget.',
          ),
        ],
      ],
    );
  }

  Widget _buildPreviewCard(
    BuildContext context,
    Color textPrimary,
    Color textSecondary,
  ) {
    final now = DateTime.now();
    final title = _widgetData?.title.isNotEmpty == true
        ? _widgetData!.title
        : 'Today is ${AppTime.weekdayName(now)}';
    final dateText = _widgetData?.date.isNotEmpty == true
        ? _widgetData!.date
        : AppTime.formatLongDate(now);
    final items = _widgetData?.items ?? const <TodayItem>[];
    const emptyStatus = AppTodayScheduleStatus.noClasses();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Gap(8),
            if (dateText.isNotEmpty)
              Text(
                dateText,
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        const Gap(12),
        if (_isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(child: AppSpinner(size: 22, strokeWidth: 2.4)),
          )
        else if (items.isEmpty)
          AppScheduleTile(
            badge: emptyStatus.badge,
            title: emptyStatus.title,
            subtitle: emptyStatus.subtitle,
            color: AppPalette.primary,
          )
        else
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Gap(12),
            AppScheduleTile(
              badge: items[i].badge,
              title: items[i].title,
              subtitle: items[i].subtitle,
              trailing: items[i].trailing,
              trailingSub: items[i].trailingSub,
              color: AppPalette.primary,
            ),
          ],
      ],
    );
  }

  Widget _buildInstructionStep(
    BuildContext context, {
    required String step,
    required String title,
    required String body,
  }) {
    final textPrimary = AppPalette.textPrimary(context);
    final textSecondary = AppPalette.textSecondary(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppPalette.primary.withValues(alpha: 0.6),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            step,
            style: const TextStyle(
              color: AppPalette.primary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const Gap(10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Gap(2),
              Text(
                body,
                style: TextStyle(
                  color: textSecondary,
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
