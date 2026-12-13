import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/tools/http/http_utils.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoActivityIndicator, CupertinoSliverRefreshControl;
import 'package:gap/gap.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:preconnect/api/notification.dart';
import 'package:preconnect/api/grade_sheet.dart';
import 'package:preconnect/api/funding.dart';
import 'package:preconnect/tools/app_paths.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/cached_image.dart';
import 'package:preconnect/tools/cdn_cache.dart';
import 'package:preconnect/tools/file_open.dart';
import 'package:preconnect/tools/token_storage.dart';
import 'package:preconnect/tools/refresh_bus.dart';
import 'package:preconnect/tools/holiday.dart';
import 'package:preconnect/tools/time_utils.dart';
import 'package:preconnect/tools/web_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import 'package:preconnect/pages/home_tab.dart';
import 'package:preconnect/tools/native_shell.dart';
import 'package:preconnect/tools/app_navigator.dart';
import 'package:preconnect/tools/app_icons.dart';
import 'package:preconnect/pages/shared_widgets/session_selector.dart';
import 'package:preconnect/tools/string_utils.dart';

export 'package:preconnect/tools/web_shared.dart';

part 'shared_widgets/ui_core.dart';
part 'shared_widgets/ui_icons.dart';
part 'shared_widgets/ui_dialogs.dart';
part 'shared_widgets/ui_selects.dart';
part 'shared_widgets/ui_refresh.dart';
part 'shared_widgets/ui_chrome.dart';
part 'shared_widgets/ui_launchers.dart';
part 'shared_widgets/quick_access.dart';
part 'shared_widgets/section_list.dart';

String formatDate(String? input) {
  return AppTime.formatDate(input);
}

String formatTime(String? input) {
  return AppTime.format(input);
}

String formatTimeRange(String? start, String? end) {
  return AppTime.range(start, end);
}

String formatLongDate(DateTime date) {
  return AppTime.formatLongDate(date.toLocal());
}

String formatRelativeDayLabel(
  DateTime date, {
  bool includeYesterday = false,
  bool includeTomorrow = false,
  String? unknownLabel,
  String Function(DateTime date)? fallback,
}) {
  final localDate = date.toLocal();
  if (unknownLabel != null && localDate.year == 1970) return unknownLabel;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final target = DateTime(localDate.year, localDate.month, localDate.day);
  if (target == today) return 'Today';
  if (includeYesterday && target == today.subtract(const Duration(days: 1))) {
    return 'Yesterday';
  }
  if (includeTomorrow && target == today.add(const Duration(days: 1))) {
    return 'Tomorrow';
  }
  return fallback?.call(localDate) ?? DateFormat('EEEE').format(date);
}

String formatDateTimeLabel(DateTime dateTime, {String separator = ' • '}) {
  final localDateTime = dateTime.toLocal();
  final date = formatLongDate(localDateTime);
  return '$date$separator${AppTime.formatDateTime(localDateTime)}';
}

String formatDateTimeRange(DateTime start, DateTime end) {
  final startLocal = start.toLocal();
  final endLocal = end.toLocal();
  final sameDay =
      startLocal.year == endLocal.year &&
      startLocal.month == endLocal.month &&
      startLocal.day == endLocal.day;

  final startLabel = formatDateTimeLabel(start);
  if (sameDay) {
    return '$startLabel – ${AppTime.formatDateTime(endLocal)}';
  } else {
    return '$startLabel – ${formatDateTimeLabel(end)}';
  }
}

Future<void> copyToClipboard(
  String text, [
  String message = 'Copied to clipboard',
]) async {
  final value = text.trim();
  if (value.isEmpty) return;
  await Clipboard.setData(ClipboardData(text: value));
  showAppBanner(message);
}

Future<void> toggleCoursePin(
  String scope,
  Set<String> pins,
  String code,
  VoidCallback changed,
) async {
  final key = code.trim().toUpperCase();
  if (key.isEmpty) return;
  final pinned = pins.add(key);
  if (!pinned) pins.remove(key);
  changed();
  await CoursePinStore.save(scope, pins);
  showAppBanner(pinned ? '$key pinned to top' : '$key unpinned');
}

class CopyableCode extends StatelessWidget {
  const CopyableCode(this.code, {super.key});

  final String code;

  @override
  Widget build(BuildContext context) {
    void copy() => copyToClipboard(code);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: copy,
          child: Text(
            code,
            style: TextStyle(
              color: AppPalette.textPrimary(context),
              fontWeight: FontWeight.w700,
              fontSize: 15,
              letterSpacing: 0.2,
            ),
          ),
        ),
        const Gap(4),
        GestureDetector(
          onTap: copy,
          child: AppIcon(
            Icons.copy_rounded,
            size: 15,
            color: AppPalette.textSecondary(context),
          ),
        ),
      ],
    );
  }
}

class ImageCarousel extends StatefulWidget {
  const ImageCarousel({
    super.key,
    required this.imageUrls,
    this.aspectRatio = 16 / 9,
    this.borderRadius = 14,
    this.imageFit = BoxFit.cover,
    this.cacheKeys = const <String>[],
  });

  final List<String> imageUrls;
  final double aspectRatio;
  final double borderRadius;
  final BoxFit imageFit;
  final List<String> cacheKeys;

  @override
  State<ImageCarousel> createState() => _ImageCarouselState();
}

class _ImageCarouselState extends State<ImageCarousel> {
  late final PageController _controller;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    final count = widget.imageUrls.length;
    final initialPage = count > 0 ? (5000 ~/ count) * count : 0;
    _controller = PageController(initialPage: initialPage);
    _index = initialPage;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _key(int index) =>
      index < widget.cacheKeys.length ? widget.cacheKeys[index] : null;

  @override
  Widget build(BuildContext context) {
    if (widget.imageUrls.isEmpty) {
      return const SizedBox.shrink();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: AspectRatio(
        aspectRatio: widget.aspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.imageUrls.length == 1)
              CachedImage(
                url: widget.imageUrls.first,
                cacheKey: _key(0),
                fit: widget.imageFit,
                placeholder: const SizedBox.shrink(),
                error: const _ImageErrorFallback(),
              )
            else
              PageView.builder(
                controller: _controller,
                onPageChanged: (value) {
                  if (!mounted) return;
                  setState(() {
                    _index = value;
                  });
                },
                itemBuilder: (context, idx) {
                  final imageIndex = idx % widget.imageUrls.length;
                  return CachedImage(
                    url: widget.imageUrls[imageIndex],
                    cacheKey: _key(imageIndex),
                    fit: widget.imageFit,
                    placeholder: const SizedBox.shrink(),
                    error: const _ImageErrorFallback(),
                  );
                },
              ),
            if (widget.imageUrls.length >= 2)
              Positioned(
                left: 0,
                right: 0,
                bottom: 10,
                child: Center(
                  child: Text(
                    '${(_index % widget.imageUrls.length) + 1}/${widget.imageUrls.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      shadows: [
                        Shadow(
                          color: Colors.black54,
                          blurRadius: 6,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ImageErrorFallback extends StatelessWidget {
  const _ImageErrorFallback();

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

DateTime? _lastBannerAt;
String? _lastBannerMessage;
OverlayEntry? _bannerEntry;

void showAppBanner(String message) {
  if (kIsWeb) return;
  final trimmed = message.trim();
  if (trimmed.isEmpty) return;
  final now = DateTime.now();
  if (_lastBannerMessage == trimmed &&
      _lastBannerAt != null &&
      now.difference(_lastBannerAt!) < const Duration(milliseconds: 1200)) {
    return;
  }
  _lastBannerMessage = trimmed;
  _lastBannerAt = now;
  if (NativeShell.enabled) {
    NativeShell.toast(trimmed);
    return;
  }
  final overlay = AppNavigator.key.currentState?.overlay;
  if (overlay == null) return;
  _bannerEntry?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _TopBanner(
      key: UniqueKey(),
      message: trimmed,
      onDone: () {
        if (!identical(_bannerEntry, entry)) return;
        _bannerEntry = null;
        entry.remove();
      },
    ),
  );
  _bannerEntry = entry;
  overlay.insert(entry);
}

class _TopBanner extends StatefulWidget {
  const _TopBanner({super.key, required this.message, required this.onDone});

  final String message;
  final VoidCallback onDone;

  @override
  State<_TopBanner> createState() => _TopBannerState();
}

class _TopBannerState extends State<_TopBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    reverseDuration: const Duration(milliseconds: 240),
  )..forward();
  Timer? _timer;
  double _drag = 0;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 3), _close);
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    _timer?.cancel();
    await _controller.reverse();
    widget.onDone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final slide = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );
    return Positioned(
      top: top + 6,
      left: 12,
      right: 12,
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: AnimatedBuilder(
            animation: slide,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, (slide.value - 1) * (top + 90) + _drag),
              child: child,
            ),
            child: GestureDetector(
              onVerticalDragStart: (_) => _timer?.cancel(),
              onVerticalDragUpdate: (details) => setState(() {
                final next = _drag + details.delta.dy;
                _drag = next > 0 ? next * 0.2 : next;
              }),
              onVerticalDragEnd: (details) {
                if (_drag < -20 || details.velocity.pixelsPerSecond.dy < -400) {
                  _close();
                  return;
                }
                setState(() => _drag = 0);
                _schedule();
              },
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(26),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: dark
                            ? const Color(0xCC2C2C2E)
                            : const Color(0xE6F2F2F7),
                        borderRadius: BorderRadius.circular(26),
                        border: Border.all(
                          color: (dark ? Colors.white : Colors.black)
                              .withValues(alpha: 0.08),
                        ),
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: Semantics(
                          liveRegion: true,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 6, 6, 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    widget.message,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                      color: dark ? Colors.white : Colors.black,
                                    ),
                                  ),
                                ),
                                const Gap(8),
                                TextButton(
                                  onPressed: _close,
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppPalette.primary,
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    minimumSize: const Size(44, 44),
                                  ),
                                  child: const Text(
                                    'Close',
                                    style: TextStyle(
                                      fontSize: 15,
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
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool> requireLocalAuth(String action) async {
  final lock = AppLockService();
  if (await lock.unlockSensitive('Authenticate to $action')) return true;
  if (!await lock.hasDeviceLock()) {
    showAppBanner('Set a screen lock to $action.');
  }
  return false;
}

Future<void> openGradeSheet(BuildContext context) async {
  if (!await requireLocalAuth('open Grade Sheet') || !context.mounted) return;
  try {
    if (kIsWeb) {
      final bytes = await GradeSheetService().fetchGradeSheetBytes();
      if (!context.mounted) return;
      if (bytes == null || bytes.isEmpty) {
        showAppBanner('Could not fetch the latest grade sheet');
        return;
      }
      final fileName = await GradeSheetService().gradeSheetFileName();
      await openPdfInBrowser(bytes: bytes, fileName: '$fileName.pdf');
      return;
    }

    final gradeSheet = await GradeSheetService().fetchGradeSheet();
    if (!context.mounted) return;
    if (gradeSheet == null) {
      showAppBanner('Could not fetch the latest grade sheet');
      return;
    }
    final opened = await NativeFile.open(gradeSheet.file.path);
    if (opened) return;
    showAppBanner('No app found to open this PDF.');
  } on PlatformException catch (error) {
    final message = switch (error.code) {
      'NO_APP_FOUND' => 'No app found to open this PDF.',
      'FILE_NOT_FOUND' => 'The PDF file was not found.',
      _ => error.message ?? 'Could not open the PDF.',
    };
    showAppBanner(message);
  } catch (_) {
    showAppBanner('Could not open the PDF.');
  }
}

class ActionBannerCard extends StatelessWidget {
  const ActionBannerCard({
    super.key,
    this.icon,
    this.iconWidget,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.iconColor = AppPalette.primary,
    this.showTrailingIcon = true,
    this.showBorder = true,
    this.centered = false,
    this.trailing,
  });

  final IconData? icon;
  final Widget? iconWidget;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Color iconColor;
  final bool showTrailingIcon;
  final bool showBorder;
  final bool centered;

  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final secondary = AppPalette.textSecondary(context);
    Widget label(String text, double size, FontWeight weight, Color color) =>
        Text(
          text,
          style: TextStyle(fontSize: size, fontWeight: weight, color: color),
        );
    final texts = Column(
      mainAxisSize: centered ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        label(
          title,
          centered ? 12 : 15,
          FontWeight.w600,
          AppPalette.textPrimary(context),
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          Gap(centered ? 1 : 2),
          label(subtitle!, centered ? 10 : 11, FontWeight.w500, secondary),
        ],
      ],
    );

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: centered ? 12 : 14,
          vertical: 12,
        ),
        decoration: AppGlass.decorate(
          context,
          BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(18),
            border: showBorder
                ? Border.all(
                    color: secondary.withValues(
                      alpha: Theme.of(context).brightness == Brightness.dark
                          ? 0.22
                          : 0.16,
                    ),
                  )
                : null,
          ),
        ),
        child: Row(
          mainAxisAlignment: centered
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: centered
              ? [
                  if (iconWidget != null)
                    iconWidget!
                  else if (icon != null)
                    AppIcon(icon, color: iconColor, size: 22),
                  const Gap(10),
                  Flexible(child: texts),
                ]
              : [
                  if (iconWidget != null) ...[
                    iconWidget!,
                    const Gap(12),
                  ] else if (icon != null) ...[
                    AppIcon(icon, color: iconColor, size: 30),
                    const Gap(12),
                  ],
                  Expanded(child: texts),
                  if (trailing != null)
                    trailing!
                  else if (showTrailingIcon)
                    AppIcon(Icons.chevron_right, color: secondary),
                ],
        ),
      ),
    );
  }
}

Future<void> showFundingSupportSheet() async {
  await openExternalUrl(
    ApiConfig.fundingUrl,
    failureMessage: 'Unable to open funding link.',
  );
}

class CountdownDigital extends StatelessWidget {
  const CountdownDigital({
    super.key,
    required this.remaining,
    this.showSeconds = false,
  });

  final Duration remaining;
  final bool showSeconds;

  @override
  Widget build(BuildContext context) {
    final units = showSeconds ? _clockUnits() : _calendarUnits();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < units.length; i++) ...[
          AppStatCell(
            value: units[i].value,
            label: units[i].label,
            width: showSeconds ? 52 : 48,
          ),
          if (i != units.length - 1) const Gap(8),
        ],
      ],
    );
  }

  List<({String value, String label})> _calendarUnits() {
    final totalMinutes = remaining.inMinutes;
    final safeMinutes = totalMinutes < 0 ? 0 : totalMinutes;
    final days = safeMinutes ~/ 1440;
    final hours = (safeMinutes ~/ 60) % 24;
    final minutes = safeMinutes % 60;
    return [
      if (days > 0) (value: days.toString(), label: 'Days'),
      if (hours > 0) (value: hours.toString().padLeft(2, '0'), label: 'Hours'),
      (value: minutes.toString().padLeft(2, '0'), label: 'Minutes'),
    ];
  }

  List<({String value, String label})> _clockUnits() {
    final totalSeconds = remaining.inSeconds;
    final safeSeconds = totalSeconds < 0 ? 0 : totalSeconds;
    return [
      (value: (safeSeconds ~/ 3600).toString().padLeft(2, '0'), label: 'Hours'),
      (
        value: ((safeSeconds ~/ 60) % 60).toString().padLeft(2, '0'),
        label: 'Minutes',
      ),
      (value: (safeSeconds % 60).toString().padLeft(2, '0'), label: 'Seconds'),
    ];
  }
}

class AppStatCell extends StatelessWidget {
  const AppStatCell({
    super.key,
    required this.value,
    required this.label,
    this.width,
    this.dotScale,
  });

  final String value;
  final String label;
  final double? width;
  final double? dotScale;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dotScale != null)
            DotMatrixText(
              value,
              scale: dotScale!,
              color: AppPalette.textPrimary(context),
            )
          else
            Text(
              value,
              style: TextStyle(
                color: AppPalette.textPrimary(context),
                fontWeight: FontWeight.w700,
                fontSize: 14,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          Gap(dotScale != null ? 4 : 2),
          Text(
            label,
            style: TextStyle(
              color: AppPalette.textSecondary(context),
              fontWeight: FontWeight.w600,
              fontSize: dotScale != null ? 12 : 10,
            ),
          ),
        ],
      ),
    );
  }
}

const Map<String, List<int>> _dotGlyphs = {
  '0': [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
  '1': [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E],
  '2': [0x0E, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1F],
  '3': [0x1F, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0E],
  '4': [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02],
  '5': [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E],
  '6': [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E],
  '7': [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08],
  '8': [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E],
  '9': [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C],
  ',': [0x00, 0x00, 0x00, 0x00, 0x0C, 0x04, 0x08],
};

const double _dotPitch = 1.9;
const double _dotRowPitch = 2.4;
const double _dotRadius = 0.8;

class DotMatrixText extends StatelessWidget {
  const DotMatrixText(
    this.text, {
    super.key,
    required this.color,
    this.scale = 1,
    this.advance = 11,
  });

  final String text;
  final Color color;
  final double scale;
  final double advance;

  @override
  Widget build(BuildContext context) {
    final span = text
        .split('')
        .fold<double>(
          0,
          (sum, char) => sum + _dotAdvanceFor(char, advance, true),
        );
    final last = text.isEmpty
        ? 0
        : _dotAdvanceFor(text[text.length - 1], advance, true);
    return SizedBox(
      width: (span - last + 4 * _dotPitch + 2 * _dotRadius) * scale,
      height: (_dotRowPitch * 6 + 2 * _dotRadius) * scale,
      child: CustomPaint(
        painter: DotMatrixPainter(
          text,
          color: color,
          advance: advance,
          scale: scale,
          inset: _dotRadius,
          tightPunctuation: true,
        ),
      ),
    );
  }
}

class DotMatrixPainter extends CustomPainter {
  const DotMatrixPainter(
    this.text, {
    required this.color,
    this.advance = 12,
    this.scale = 1,
    this.inset = 2,
    this.tightPunctuation = false,
  });

  final String text;
  final Color color;
  final double advance;
  final double scale;
  final double inset;
  final bool tightPunctuation;

  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = color;
    final top = (size.height - _dotRowPitch * 6 * scale) / 2;
    var cursor = inset;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      final rows = _dotGlyphs[char];
      final left = cursor * scale;
      cursor += _dotAdvanceFor(char, advance, tightPunctuation);
      if (rows == null) continue;
      for (var row = 0; row < rows.length; row++) {
        for (var col = 0; col < 5; col++) {
          if (rows[row] & (0x10 >> col) == 0) continue;
          canvas.drawCircle(
            Offset(
              left + col * _dotPitch * scale,
              top + row * _dotRowPitch * scale,
            ),
            _dotRadius * scale,
            dot,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(DotMatrixPainter oldDelegate) =>
      oldDelegate.text != text ||
      oldDelegate.color != color ||
      oldDelegate.advance != advance ||
      oldDelegate.scale != scale ||
      oldDelegate.inset != inset ||
      oldDelegate.tightPunctuation != tightPunctuation;
}

double _dotAdvanceFor(String char, double advance, bool tight) {
  if (tight && char == ',') return advance - 2;
  return advance;
}

String normalizeWeekday(String? day) {
  if (day == null) return '';
  final trimmed = day.trim();
  if (trimmed.isEmpty) return '';
  return trimmed.toUpperCase();
}

String formatWeekdayTitle(String? day) {
  final lower = day?.trim().toLowerCase() ?? '';
  return lower.isEmpty ? '' : lower[0].toUpperCase() + lower.substring(1);
}

String formatSemesterTitle(String? raw) {
  if (raw == null) return '';
  final cleaned = raw.trim();
  if (cleaned.isEmpty || cleaned == 'N/A' || cleaned == '-') return '';
  final normalized = cleaned.replaceAll(RegExp(r'[_-]+'), ' ');
  final parts = normalized.split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  final titled = parts
      .map((part) {
        if (RegExp(r'^\d+$').hasMatch(part)) return part;
        final lower = part.toLowerCase();
        return lower[0].toUpperCase() + lower.substring(1);
      })
      .join(' ');
  return titled;
}

String formatSemesterFromSessionIdInt(int semesterSessionId) {
  final year = semesterSessionId ~/ 10;
  final code = semesterSessionId % 10;
  final label = switch (code) {
    1 => 'Spring',
    2 => 'Summer',
    3 => 'Fall',
    _ => 'Session',
  };
  return '$label $year';
}

String formatSemesterFromSessionId(String raw) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty || cleaned == 'N/A' || cleaned == '-') return '';
  final value = int.tryParse(cleaned);
  if (value == null) return formatSemesterTitle(cleaned);
  return formatSemesterFromSessionIdInt(value);
}

const String kPreConnectDiscordUrl = 'https://discord.gg/HwrgeFrvaz';
const String kPreConnectRepositoryUrl =
    'https://github.com/sabbirba/preconnect';
const String kPreConnectMaterialsIssueUrl =
    '$kPreConnectRepositoryUrl/issues/new?template=materials.yml';
const String kPreConnectEmail = 'mail@preconnect.app';

class PreConnectDiscordIcon extends StatelessWidget {
  const PreConnectDiscordIcon({super.key, this.size = 30, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return AppIcon(
      Icons.discord,
      size: size,
      color: color ?? const Color.fromRGBO(88, 101, 242, 1),
    );
  }
}

class PreConnectGitHubIcon extends StatelessWidget {
  const PreConnectGitHubIcon({super.key, this.size = 24.0, this.color});
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: CustomPaint(
        size: Size.square(size),
        painter: _GitHubLogoPainter(color: color ?? AppPalette.primary),
      ),
    );
  }
}

class _GitHubLogoPainter extends CustomPainter {
  _GitHubLogoPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final scale = size.width / 24.0;
    canvas.scale(scale, scale);

    final path = Path()
      ..moveTo(12.0, 0.0)
      ..cubicTo(5.373, 0.0, 0.0, 5.373, 0.0, 12.0)
      ..cubicTo(0.0, 17.302, 3.438, 21.8, 8.207, 23.387)
      ..cubicTo(8.806, 23.498, 9.0, 23.126, 9.0, 22.81)
      ..cubicTo(9.0, 22.5, 8.988, 21.5, 8.982, 20.25)
      ..cubicTo(5.644, 20.976, 4.949, 18.834, 4.949, 18.834)
      ..cubicTo(4.403, 17.447, 3.616, 17.078, 3.616, 17.078)
      ..cubicTo(2.527, 16.333, 3.699, 16.349, 3.699, 16.349)
      ..cubicTo(4.904, 16.433, 5.538, 17.586, 5.538, 17.586)
      ..cubicTo(6.608, 19.42, 8.345, 18.89, 9.03, 18.583)
      ..cubicTo(9.137, 17.808, 9.448, 17.278, 9.792, 16.979)
      ..cubicTo(7.127, 16.674, 4.325, 15.645, 4.325, 11.048)
      ..cubicTo(4.325, 9.737, 4.794, 8.667, 5.561, 7.827)
      ..cubicTo(5.437, 7.524, 5.026, 6.303, 5.678, 4.651)
      ..cubicTo(5.678, 4.651, 6.686, 4.329, 8.979, 5.881)
      ..cubicTo(9.936, 5.615, 10.962, 5.482, 11.982, 5.477)
      ..cubicTo(13.002, 5.482, 14.029, 5.615, 14.988, 5.881)
      ..cubicTo(17.279, 4.329, 18.285, 4.651, 18.285, 4.651)
      ..cubicTo(18.938, 6.303, 18.527, 7.524, 18.403, 7.827)
      ..cubicTo(19.173, 8.667, 19.638, 9.737, 19.638, 11.048)
      ..cubicTo(19.638, 15.657, 16.831, 16.672, 14.159, 16.969)
      ..cubicTo(14.589, 17.341, 14.982, 18.071, 14.982, 19.191)
      ..cubicTo(14.982, 20.793, 14.968, 22.09, 14.968, 22.81)
      ..cubicTo(14.968, 23.129, 15.16, 23.504, 15.769, 23.386)
      ..cubicTo(20.535, 21.796, 23.969, 17.299, 23.969, 11.999)
      ..cubicTo(24.0, 5.373, 18.627, 0.0, 12.0, 0.0)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _GitHubLogoPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

class EmailLink extends StatelessWidget {
  const EmailLink({super.key});

  @override
  Widget build(BuildContext context) {
    return _SponsorActionChip(
      iconWidget: const AppIcon(
        Icons.mail_outline_rounded,
        size: 18,
        color: AppPalette.primary,
      ),
      label: 'Email',
      onTap: () => openMailComposer(
        kPreConnectEmail,
        failureMessage: 'Unable to open email client.',
      ),
    );
  }
}

class _FundingPromoContent {
  const _FundingPromoContent({
    required this.title,
    required this.body,
    required this.url,
  });

  final String title;
  final String body;
  final String url;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    'body': body,
    'url': url,
  };

  static _FundingPromoContent? fromDecoded(dynamic decoded) {
    if (decoded is! Map) return null;
    final json = decoded.cast<String, dynamic>();
    final title = '${json['title'] ?? ''}'.trim();
    final body = '${json['body'] ?? ''}'.trim();
    final url = '${json['url'] ?? ''}'.trim();
    if (title.isEmpty || body.isEmpty || url.isEmpty) return null;
    return _FundingPromoContent(title: title, body: body, url: url);
  }
}

const String _fundingPromoUrl =
    'https://raw.githubusercontent.com/sabbirba/preconnect/main/funding_promo.json';
const String _fundingPromoCacheKey = 'funding_promo_content_v1';

Future<_FundingPromoContent?> _loadFundingPromoContent() {
  return CdnJsonCache.load<_FundingPromoContent>(
    url: _fundingPromoUrl,
    cacheKey: _fundingPromoCacheKey,
    decode: _FundingPromoContent.fromDecoded,
  );
}

class FundingShareButton extends StatelessWidget {
  const FundingShareButton({super.key});

  @override
  Widget build(BuildContext context) {
    return AppGlassIconButton(
      tooltip: 'Share',
      icon: Icons.share_outlined,
      onTap: () => SharePlus.instance.share(
        ShareParams(
          uri: Uri.parse(ApiConfig.fundingUrl),
          subject: 'Support PreConnect',
        ),
      ),
    );
  }
}

List<ContributionItem> groupedSupporters(List<ContributionItem> items) {
  const anonymous = 'Anonymous';
  final grouped = <String, ContributionItem>{};
  for (final item in items) {
    if (item.amount <= 0) continue;
    final name = item.name.trim();
    final key = isNamedSupporter(name) ? name : anonymous;
    final existing = grouped[key];
    grouped[key] = existing == null
        ? ContributionItem(
            name: key,
            picture: key == anonymous ? null : item.picture,
            amount: item.amount,
            ts: item.ts,
          )
        : ContributionItem(
            name: key,
            picture: existing.picture ?? item.picture,
            amount: existing.amount + item.amount,
            ts: existing.ts > item.ts ? existing.ts : item.ts,
          );
  }
  return grouped.values.toList()..sort((a, b) {
    final cmp = b.amount.compareTo(a.amount);
    return cmp != 0 ? cmp : b.ts.compareTo(a.ts);
  });
}

int supporterCount(FundingStatus status) {
  if (status.contributorsCount > 0) return status.contributorsCount;
  final named = <String>{};
  var anonymous = 0;
  for (final item in status.contributions) {
    final name = item.name.trim();
    if (isNamedSupporter(name)) {
      named.add(name);
    } else {
      anonymous++;
    }
  }
  return named.length + anonymous;
}

bool isNamedSupporter(String name) {
  final value = name.trim();
  return value.isNotEmpty && value.toLowerCase() != 'anonymous';
}

class FundingTap extends StatelessWidget {
  const FundingTap({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => showFundingSupportSheet(),
        child: child,
      ),
    );
  }
}

class _SupporterAvatar extends StatelessWidget {
  const _SupporterAvatar({required this.item, required this.size});

  final ContributionItem item;
  final double size;

  @override
  Widget build(BuildContext context) {
    final picture = item.picture;
    if (picture != null && picture.startsWith('http')) {
      return ClipOval(
        child: CachedImage(
          url: picture,
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
      ),
      child: AppIcon(
        Icons.person_rounded,
        size: size * 0.52,
        color: AppPalette.textPrimary(context),
      ),
    );
  }
}

class SupportersGrid extends StatefulWidget {
  const SupportersGrid({super.key});

  @override
  State<SupportersGrid> createState() => _SupportersGridState();
}

class _SupportersGridState extends State<SupportersGrid>
    with FundingStatusListener<SupportersGrid> {
  static const int _initial = 6;
  int _visible = _initial;

  @override
  Widget build(BuildContext context) {
    final status = fundingStatus;
    final items = groupedSupporters(
      status?.contributions ?? const <ContributionItem>[],
    );
    if (status == null || items.isEmpty) return const SizedBox.shrink();
    final shown = math.min(_visible, items.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _SupportersHeader(status: status),
        const Gap(8),
        PeopleGrid(
          tiles: [
            for (final item in items.take(shown))
              (
                avatar: (size) => _SupporterAvatar(item: item, size: size),
                name: item.name,
                detail: '৳${formatAmount(item.amount)}',
                onTap: () => showFundingSupportSheet(),
              ),
          ],
        ),
        buildStepButtons(
          shown: shown,
          total: items.length,
          initial: _initial,
          onChanged: (value) => setState(() => _visible = value),
          padding: const EdgeInsets.only(top: 8),
        ),
      ],
    );
  }
}

mixin FundingStatusListener<T extends StatefulWidget> on State<T> {
  FundingStatus? get fundingStatus =>
      FundingService.updates.value ?? FundingService.cached;

  @override
  void initState() {
    super.initState();
    FundingService.updates.addListener(_onFundingChanged);
    unawaited(FundingService.fetchStatus());
  }

  @override
  void dispose() {
    FundingService.updates.removeListener(_onFundingChanged);
    super.dispose();
  }

  void _onFundingChanged() {
    if (mounted) setState(() {});
  }
}

class _SupportersHeader extends StatelessWidget {
  const _SupportersHeader({required this.status});

  final FundingStatus status;

  @override
  Widget build(BuildContext context) {
    final count = supporterCount(status);
    return FundingTap(
      child: Row(
        children: [
          Expanded(
            child: AppSectionTitle(title: countLabel(count, 'Supporter')),
          ),
          AppSectionTitle(
            title: '৳${formatAmount(status.totalRaised)} Raised',
            color: AppPalette.primary,
          ),
          const Gap(8),
          const FundingShareButton(),
        ],
      ),
    );
  }
}

typedef PeopleTile = ({
  Widget Function(double size) avatar,
  String name,
  String detail,
  VoidCallback onTap,
});

class PeopleGrid extends StatelessWidget {
  const PeopleGrid({super.key, required this.tiles});

  final List<PeopleTile> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 10.0;
        final width = constraints.maxWidth;
        final columns = math.max(1, (width + spacing) ~/ (104 + spacing));
        final tileWidth = (width - spacing * (columns - 1)) / columns;
        final avatarSize = (tileWidth * 0.44).clamp(50.0, 64.0);
        final detailStyle = TextStyle(
          color: AppPalette.textSecondary(context),
          fontSize: 11,
          height: 1.1,
        );
        return Wrap(
          spacing: spacing,
          runSpacing: 4,
          children: [
            for (final tile in tiles)
              SizedBox(
                width: tileWidth,
                child: InkWell(
                  onTap: tile.onTap,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 4,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        tile.avatar(avatarSize),
                        const Gap(5),
                        _peopleName(tile.name),
                        const Gap(2),
                        Text(
                          tile.detail,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          style: detailStyle,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

Widget _peopleName(String name) {
  final singleWord = !name.contains(' ');
  final text = Text(
    name,
    maxLines: singleWord ? 1 : 2,
    softWrap: !singleWord,
    overflow: singleWord ? null : TextOverflow.ellipsis,
    textAlign: TextAlign.center,
    style: const TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      height: 1.1,
    ),
  );
  return singleWord ? FittedBox(fit: BoxFit.scaleDown, child: text) : text;
}

const String _kPreConnectWhatsAppUrl =
    'https://api.whatsapp.com/send?phone=8801865493144&text=Hi%20PreConnect%2C%20I%20want%20to%20support%20the%20app.';

class FundingSupportContent extends StatefulWidget {
  const FundingSupportContent({super.key});

  @override
  State<FundingSupportContent> createState() => _FundingSupportContentState();
}

class _FundingSupportContentState extends State<FundingSupportContent> {
  @override
  void initState() {
    super.initState();
    unawaited(_loadFundingPromoContent());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AppCard(
          child: ListenableBuilder(
            listenable: CdnJsonCache.revision,
            builder: (context, _) => Text(
              CdnJsonCache.peek<_FundingPromoContent>(
                    _fundingPromoCacheKey,
                  )?.body ??
                  'Your support helps cover server costs, ongoing development, and app releases so PreConnect can stay reliable.',
              style: TextStyle(
                color: AppPalette.textSecondary(context),
                fontSize: 13,
                fontWeight: FontWeight.w400,
                height: 1.45,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        const Gap(16),
        AppChipRow(
          children: [
            _SponsorActionChip(
              iconWidget: const AppIcon(
                Icons.volunteer_activism_rounded,
                size: 18,
                color: AppPalette.primary,
              ),
              label: 'Support Us',
              onTap: () => showFundingSupportSheet(),
            ),
            _SponsorActionChip(
              iconWidget: const AppIcon(
                Icons.chat_rounded,
                size: 18,
                color: AppPalette.primary,
              ),
              label: 'WhatsApp',
              onTap: () => openExternalUrl(
                _kPreConnectWhatsAppUrl,
                failureMessage: 'Unable to open WhatsApp.',
              ),
            ),
          ],
        ),
        const Gap(8),
        AppChipRow(
          children: [
            const EmailLink(),
            _SponsorActionChip(
              iconWidget: const PreConnectDiscordIcon(
                size: 18,
                color: AppPalette.primary,
              ),
              label: 'Discord',
              onTap: () => openExternalUrl(
                kPreConnectDiscordUrl,
                failureMessage: 'Unable to open Discord.',
              ),
            ),
            _SponsorActionChip(
              iconWidget: const PreConnectGitHubIcon(
                size: 18,
                color: AppPalette.primary,
              ),
              label: 'GitHub',
              onTap: () => openExternalUrl(kPreConnectRepositoryUrl),
            ),
          ],
        ),
      ],
    );
  }
}

class _SponsorActionChip extends StatelessWidget {
  const _SponsorActionChip({
    this.iconWidget,
    required this.label,
    required this.onTap,
  });

  final Widget? iconWidget;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (iconWidget != null) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: AppGlass.decorate(
            context,
            BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: AppPalette.textSecondary(
                  context,
                ).withValues(alpha: 0.18),
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              iconWidget!,
              const Gap(8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppPalette.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return AppActionButton(
      onPressed: onTap,
      label: label,
      borderRadius: 999,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      iconWidget: iconWidget,
    );
  }
}
