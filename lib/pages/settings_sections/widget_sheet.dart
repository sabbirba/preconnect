import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/tools/parallel.dart';
import 'package:preconnect/tools/time_utils.dart';
import 'package:gap/gap.dart';
import 'package:preconnect/features/schedule/application/today_widget.dart';
import 'package:preconnect/pages/home.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/tools/string_utils.dart';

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
  bool _clear = false;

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
    final (supported, needsExact, clear, current) = await (
      TodayWidget.isPinWidgetSupported(),
      TodayWidget.needsExactUpdates(),
      TodayWidget.isClear(),
      TodayWidget.loadCurrent(),
    ).all;
    var data = current;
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
        _clear = clear;
        _widgetData = data;
        _isLoading = false;
      });
    }
  }

  Future<void> _pinWidget() async {
    final success = await TodayWidget.requestPinWidget();
    if (!mounted) return;
    if (success) {
      showAppBanner('Home screen widget prompt opened.');
    } else {
      showAppBanner('Automatic pinning not supported on this launcher.');
    }
  }

  Future<void> _setClear(bool value) async {
    setState(() => _clear = value);
    await TodayWidget.setClear(value);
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
    showAppBanner('Widget schedule synced.');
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
        _buildPreviewCard(textPrimary, textSecondary),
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
        if (isAndroid) ...[
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Transparent Background',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                    const Gap(2),
                    Text(
                      'Show the widget on your wallpaper with white text',
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                  ],
                ),
              ),
              const Gap(12),
              Switch.adaptive(
                value: _clear,
                onChanged: _isLoading ? null : _setClear,
                activeThumbColor: AppGlass.enabled ? null : AppPalette.primary,
                activeTrackColor: AppGlass.enabled ? AppPalette.primary : null,
              ),
            ],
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
        ...instructionSteps(
          context,
          isAndroid
              ? const [
                  (
                    'Touch & Hold Home Screen',
                    'Long press any empty area on your home screen.',
                  ),
                  ('Select Widgets', 'Tap Widgets from the popup menu.'),
                  (
                    'Choose PreConnect',
                    'Scroll to PreConnect and drag Today\'s Schedule to your home screen.',
                  ),
                ]
              : const [
                  (
                    'Touch & Hold Home Screen',
                    'Long press an empty area on your home screen until apps jiggle.',
                  ),
                  (
                    'Tap the (+) Plus Button',
                    'Tap the + button in the top corner of your screen.',
                  ),
                  (
                    'Add PreConnect Widget',
                    'Search for PreConnect, select your preferred size, and tap Add Widget.',
                  ),
                ],
          compact: true,
          gap: 10,
        ),
      ],
    );
  }

  Widget _buildPreviewCard(Color textPrimary, Color textSecondary) {
    final now = DateTime.now();
    final title = dayHeading(0, AppTime.weekdayName(now));
    final dateText = _widgetData?.date.isNotEmpty == true
        ? _widgetData!.date
        : AppTime.formatDayMonth(now);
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
}
