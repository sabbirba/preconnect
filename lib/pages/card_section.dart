import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/shared_widgets/bracu_logo.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/cached_image.dart';
import 'package:preconnect/tools/token_storage.dart';

class CardSection extends StatelessWidget {
  const CardSection({super.key, required this.profile, required this.photoUrl});

  final Map<String, String?>? profile;
  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: HomeCardPreferences.cardStudentIdNotifier,
      builder: (context, savedId, _) =>
          MediaQuery.withNoTextScaling(child: _buildCard(context, savedId)),
    );
  }

  Widget _buildCard(BuildContext context, String? savedId) {
    final profile = this.profile ?? {};
    final fullName = (profile['fullName'] ?? '').trim();
    final accountId = (profile['studentId'] ?? '').trim();
    final studentId = savedId ?? accountId;
    final enrolledSession = int.tryParse(
      (profile['enrolledSessionSemesterId'] ?? '').trim(),
    );
    final bloodGroup = (profile['bloodGroup'] ?? '').trim();
    final displayName = fullName.isNotEmpty ? fullName : 'BRACU Student';
    final displayStudentId = studentId.isNotEmpty ? studentId : '';
    final displayBloodGroup = bloodGroup.isNotEmpty ? bloodGroup : '--';
    final shortCode = (profile['shortCode'] ?? '').trim();
    final validity = enrolledSession == null
        ? ''
        : '${switch (enrolledSession % 10) {
            2 => 'Jun',
            3 => 'Oct',
            _ => 'Feb',
          }} ${(enrolledSession ~/ 10) + 5}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Gap(4),
        RepaintBoundary(
          child: Stack(
            children: [
              Positioned.fill(
                child: Row(
                  children: [
                    Expanded(child: _NewCardShadow()),
                    Gap(10),
                    Expanded(child: _NewCardShadow()),
                  ],
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _NewCardFront(
                      displayName: displayName,
                      shortCode: shortCode,
                      displayStudentId: displayStudentId,
                      displayBloodGroup: displayBloodGroup,
                      validation: validity,
                      photoUrl: photoUrl,
                      onEditStudentId: () => _editStudentId(
                        context,
                        saved: savedId,
                        accountId: accountId,
                      ),
                    ),
                  ),
                  const Gap(10),
                  Expanded(
                    child: _NewCardBack(displayStudentId: displayStudentId),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

List<BoxShadow> _cardShadow(bool dark) => [
  if (!dark)
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.08),
      blurRadius: 3,
      offset: const Offset(0, 1),
    ),
  BoxShadow(
    color: Colors.black.withValues(alpha: dark ? 0.45 : 0.14),
    blurRadius: dark ? 22 : 16,
    offset: Offset(0, dark ? 10 : 6),
  ),
];

class _NewCardShadow extends StatelessWidget {
  const _NewCardShadow();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(constraints.maxWidth * 0.059),
          boxShadow: _cardShadow(
            Theme.of(context).brightness == Brightness.dark,
          ),
        ),
      ),
    );
  }
}

const double _newCardWidth = 270;
const double _newCardHeight = 428;
const _newCardPhotoRect = Rect.fromLTWH(156, 18, 104, 154);
const Color _newCardInk = Color(0xFF040707);
const Color _newCardBlue = Color(0xFF273992);
const Color _newCardGrey = Color(0xFF999999);
const Color _newCardPaper = Color(0xFFFFFFFF);

TextStyle _newCardText(double size) => TextStyle(
  color: _newCardInk,
  fontSize: size,
  fontFamily: 'Verdana',
  fontFamilyFallback: const ['DejaVu Sans'],
  fontWeight: FontWeight.w400,
  height: 1.2,
);

class _NewCardShell extends StatelessWidget {
  const _NewCardShell({
    required this.back,
    required this.children,
    this.under = const [],
    this.window,
  });

  final bool back;
  final List<Widget> under;
  final List<Widget> children;
  final Rect? window;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final dark = Theme.of(context).brightness == Brightness.dark;
        return Container(
          width: width,
          height: width * _newCardHeight / _newCardWidth,
          foregroundDecoration: dark
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(width * 0.059),
                  border: Border.all(
                    color: Colors.black.withValues(alpha: 0.1),
                    width: 0.6,
                  ),
                ),
          child: FittedBox(
            child: SizedBox(
              width: _newCardWidth,
              height: _newCardHeight,
              child: Stack(
                children: [
                  ...under,
                  Positioned.fill(
                    child: IgnorePointer(
                      child: _NewCardArt(
                        back: back,
                        window: window,
                        scale: width / _newCardWidth * dpr * 2,
                      ),
                    ),
                  ),
                  ...children,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NewCardArt extends StatefulWidget {
  const _NewCardArt({required this.back, required this.scale, this.window});

  final bool back;
  final double scale;
  final Rect? window;

  @override
  State<_NewCardArt> createState() => _NewCardArtState();
}

class _NewCardArtState extends State<_NewCardArt> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _render();
  }

  @override
  void didUpdateWidget(_NewCardArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.back != widget.back ||
        oldWidget.scale != widget.scale ||
        oldWidget.window != widget.window) {
      _render();
    }
  }

  void _render() {
    final scale = widget.scale;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    _paintNewCard(
      canvas,
      const Size(_newCardWidth, _newCardHeight),
      back: widget.back,
      window: widget.window,
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (_newCardWidth * scale).ceil(),
      (_newCardHeight * scale).ceil(),
    );
    picture.dispose();
    _image?.dispose();
    _image = image;
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RawImage(
      image: _image,
      width: _newCardWidth,
      height: _newCardHeight,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
    );
  }
}

class _NewCardFront extends StatelessWidget {
  const _NewCardFront({
    required this.displayName,
    required this.shortCode,
    required this.displayStudentId,
    required this.displayBloodGroup,
    required this.validation,
    required this.photoUrl,
    this.onEditStudentId,
  });

  final String displayName;
  final String shortCode;
  final String displayStudentId;
  final String displayBloodGroup;
  final String validation;
  final String? photoUrl;
  final VoidCallback? onEditStudentId;

  @override
  Widget build(BuildContext context) {
    final photoUrl = this.photoUrl;
    final role = _newCardText(12.6);
    return _NewCardShell(
      back: false,
      window: _newCardPhotoRect,
      under: [
        Positioned.fromRect(
          rect: _newCardPhotoRect,
          child: ColoredBox(
            color: _newCardPaper,
            child: photoUrl == null || photoUrl.isEmpty
                ? const SizedBox.shrink()
                : _CardPhoto(photoUrl),
          ),
        ),
      ],
      children: [
        const Positioned(
          left: 23.5,
          top: 42,
          child: BracuLogo(width: 86, height: 86),
        ),
        Positioned(
          left: 40,
          right: 11,
          top: 219,
          child: Text(
            displayName.toUpperCase(),
            textAlign: TextAlign.right,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _newCardText(14.6),
          ),
        ),
        Positioned(
          right: 11,
          top: 287,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('STUDENT', style: role),
              if (shortCode.isNotEmpty) ...[
                const Gap(7),
                Text(shortCode.toUpperCase(), style: role),
              ],
            ],
          ),
        ),
        Positioned(
          left: 68,
          right: 14,
          top: 357,
          child: Column(
            children: [
              _NewCardRow(
                label: 'ID No.',
                value: displayStudentId,
                onTap: onEditStudentId,
              ),
              _NewCardRow(label: 'Validity', value: validation),
              _NewCardRow(label: 'Blood Group', value: displayBloodGroup),
            ],
          ),
        ),
      ],
    );
  }
}

class _NewCardRow extends StatelessWidget {
  const _NewCardRow({required this.label, required this.value, this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = _newCardText(12.3).copyWith(letterSpacing: -0.15);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: 18.75,
        child: Row(
          children: [
            SizedBox(width: 89, child: Text(label, style: style)),
            Text(':', style: style),
            Expanded(
              child: Text(value, textAlign: TextAlign.right, style: style),
            ),
          ],
        ),
      ),
    );
  }
}

const List<String> _newCardBackLines = [
  'Unauthorized',
  'virtual ID card for',
  'personal reference only.',
  'For the physical card,',
  'contact:',
  '',
  'BRAC University',
  'Kha 224, Pragati Sarani,',
  'Merul Badda, Dhaka 1212,',
  'Bangladesh',
  'Tel : +88 09638464646',
];

class _NewCardBackLine extends StatelessWidget {
  const _NewCardBackLine({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 12.72,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text, maxLines: 1, softWrap: false, style: style),
        ),
      ),
    );
  }
}

class _NewCardBack extends StatelessWidget {
  const _NewCardBack({required this.displayStudentId});

  final String displayStudentId;

  @override
  Widget build(BuildContext context) {
    final style = const TextStyle(
      color: _newCardInk,
      fontSize: 9.0,
      fontWeight: FontWeight.w500,
      height: 1,
    );
    return _NewCardShell(
      back: true,
      children: [
        const Positioned(
          left: 0,
          right: 0,
          top: 28,
          child: Center(child: BracuLogo(width: 115, height: 115)),
        ),
        Positioned(
          left: 15,
          top: 170,
          width: 24,
          height: _dotNumberAdvance * 20,
          child: ValueListenableBuilder<int?>(
            valueListenable: HomeCardPreferences.cardNumberNotifier,
            builder: (context, saved, _) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _editCardNumber(
                context,
                saved,
                _generatedCardNumber(displayStudentId),
              ),
              child: RotatedBox(
                quarterTurns: 1,
                child: CustomPaint(
                  painter: DotMatrixPainter(
                    _cardNumberText(
                      saved ?? _generatedCardNumber(displayStudentId),
                    ),
                    color: _newCardInk,
                    advance: _dotNumberAdvance,
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 24,
          right: 24,
          top: 212,
          child: Column(
            children: [
              for (final line in _newCardBackLines)
                _NewCardBackLine(text: line, style: style),
              GestureDetector(
                onTap: () => openMailComposer('idcard@bracu.ac.bd'),
                child: _NewCardBackLine(
                  text: 'Email: idcard@bracu.ac.bd',
                  style: style,
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 75.5,
          top: 377,
          width: 119,
          height: 33,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _showBarcode(context, displayStudentId),
            child: BarcodeWidget(
              barcode: Barcode.code128(),
              data: displayStudentId,
              drawText: false,
              color: _newCardInk,
            ),
          ),
        ),
      ],
    );
  }
}

void _showBarcode(BuildContext context, String studentId) {
  showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.25),
    builder: (dialogContext) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                height: 110,
                child: BarcodeWidget(
                  barcode: Barcode.code128(),
                  data: studentId,
                  drawText: false,
                  color: Colors.black,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
            const Gap(32),
            AppActionButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              label: 'Close',
              outlined: false,
              backgroundColor: const Color(0xFFF1F1F4),
              foregroundColor: Colors.black,
            ),
          ],
        ),
      ),
    ),
  );
}

const double _dotNumberAdvance = 12.0;
const int _cardNumberMax = 0xFFFFFF;

int _generatedCardNumber(String studentId) {
  var hash = 7;
  for (final unit in studentId.codeUnits) {
    hash = (hash * 31 + unit) % 16777213;
  }
  return (hash * 2654435 + 1013904) % (_cardNumberMax + 1);
}

String _cardNumberText(int value) {
  final group = (value >> 16).toString().padLeft(3, '0');
  final card = (value & 0xFFFF).toString().padLeft(5, '0');
  return '${value.toString().padLeft(10, '0')} $group,$card';
}

int? _parseCardNumber(String text) {
  final digits = text.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty || digits.length > 10 && digits.length != 18) return null;
  final value = int.parse(
    digits.length == 18 ? digits.substring(0, 10) : digits,
  );
  if (value > _cardNumberMax) return null;
  if (digits.length == 18) {
    final group = int.parse(digits.substring(10, 13));
    final card = int.parse(digits.substring(13));
    if (group << 16 | card != value) return null;
  }
  return value;
}

class _CardNumberFormatter extends TextInputFormatter {
  const _CardNumberFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final kept = digits.length > 18 ? digits.substring(0, 18) : digits;
    final text = StringBuffer();
    for (var i = 0; i < kept.length; i++) {
      if (i == 10) text.write(' ');
      if (i == 13) text.write(',');
      text.write(kept[i]);
    }
    return TextEditingValue(
      text: text.toString(),
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

Future<void> _editCardNumber(
  BuildContext context,
  int? saved,
  int generated,
) async {
  final result = await showAppBottomSheet<String>(
    context,
    title: 'Card Number',
    draggable: false,
    isScrollControlled: true,
    fitContent: true,
    builder: (sheetContext, textPrimary, textSecondary) => _CardFieldSheet(
      initial: _cardNumberText(saved ?? generated),
      hint: _cardNumberText(generated),
      maxLength: 20,
      textPrimary: textPrimary,
      formatter: const _CardNumberFormatter(),
    ),
  );
  if (result == null) return;
  if (result.isEmpty) {
    await HomeCardPreferences.setCardNumber(null);
    return;
  }
  final value = _parseCardNumber(result);
  if (value == null) {
    showAppBanner('Enter the number printed on your card.');
    return;
  }
  await HomeCardPreferences.setCardNumber(value == generated ? null : value);
}

final RegExp _studentIdPattern = RegExp(r'^(\d{8}|\d{10})$');

Future<void> _editStudentId(
  BuildContext context, {
  required String? saved,
  required String accountId,
}) async {
  final result = await showAppBottomSheet<String>(
    context,
    title: 'Student ID',
    draggable: false,
    isScrollControlled: true,
    fitContent: true,
    builder: (sheetContext, textPrimary, textSecondary) => _CardFieldSheet(
      initial: saved ?? accountId,
      hint: accountId,
      maxLength: 10,
      textPrimary: textPrimary,
    ),
  );
  if (result == null) return;
  if (result.isEmpty || result == accountId) {
    if (accountId.isEmpty && result.isEmpty) {
      showAppBanner('Enter your 8-digit or 10-digit student ID.');
      return;
    }
    await HomeCardPreferences.setCardStudentId(null);
    return;
  }
  if (!_studentIdPattern.hasMatch(result)) {
    showAppBanner('Enter your 8-digit or 10-digit student ID.');
    return;
  }
  await HomeCardPreferences.setCardStudentId(result);
}

class _CardFieldSheet extends StatefulWidget {
  const _CardFieldSheet({
    required this.initial,
    required this.hint,
    required this.maxLength,
    required this.textPrimary,
    this.formatter,
  });

  final String initial;
  final String hint;
  final int maxLength;
  final Color textPrimary;
  final TextInputFormatter? formatter;

  @override
  State<_CardFieldSheet> createState() => _CardFieldSheetState();
}

class _CardFieldSheetState extends State<_CardFieldSheet> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom + 12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [
              if (widget.formatter case final formatter?)
                formatter
              else ...[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(widget.maxLength),
              ],
            ],
            onSubmitted: (_) => _submit(),
            style: TextStyle(color: widget.textPrimary),
            decoration: appInputDecoration(
              context,
              hintText: widget.hint.isEmpty ? null : widget.hint,
            ),
          ),
          const Gap(12),
          Row(
            children: [
              Expanded(
                child: AppActionButton(
                  onPressed: () => Navigator.pop(context),
                  label: 'Cancel',
                  outlined: true,
                ),
              ),
              const Gap(12),
              Expanded(
                child: AppActionButton.filled(
                  onPressed: _submit,
                  label: 'Save',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

void _paintNewCard(
  Canvas canvas,
  Size size, {
  required bool back,
  Rect? window,
}) {
  final w = size.width;
  final h = size.height;
  final card = RRect.fromRectAndRadius(
    Offset.zero & size,
    Radius.circular(w * 0.059),
  );
  final paper = Path()..addRRect(card);
  canvas.drawPath(
    window == null
        ? paper
        : Path.combine(
            PathOperation.difference,
            paper,
            Path()..addRect(window.deflate(1)),
          ),
    Paint()..color = _newCardPaper,
  );
  canvas.clipRRect(card);
  canvas.save();
  if (back) {
    canvas.translate(w, 0);
    canvas.scale(-1, 1);
  }
  canvas.drawPath(
    Path()
      ..moveTo(w * -0.0519, h * 0.5643)
      ..cubicTo(
        w * 0.316,
        h * 0.4003,
        w * 0.684,
        h * 0.3878,
        w * 1.0519,
        h * 0.44,
      ),
    Paint()
      ..color = _newCardBlue
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * 0.0652,
  );
  const stripes = [
    (_newCardBlue, 0.0),
    (_newCardInk, 0.053),
    (_newCardGrey, 0.103),
  ];
  final end = w * 0.195;
  canvas.clipRect(Rect.fromLTWH(0, 0, end, h));
  for (final (color, offset) in stripes) {
    final y = h * (0.871 + offset);
    canvas.drawPath(
      Path()
        ..moveTo(-4, y + h * 0.04)
        ..quadraticBezierTo(w * 0.07, y, end + 2, y - h * 0.004),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = h * 0.024,
    );
  }
  canvas.restore();
}

class _CardPhoto extends StatefulWidget {
  const _CardPhoto(this.url);

  final String url;

  @override
  State<_CardPhoto> createState() => _CardPhotoState();
}

class _CardPhotoState extends State<_CardPhoto> {
  static final Map<String, ColorFilter?> _filters = {};
  ColorFilter? _filter;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_CardPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _load();
  }

  void _load() {
    final url = widget.url;
    _filter = _filters[url];
    if (_filters.containsKey(url)) return;
    unawaited(
      _whitePoint(url).then((filter) {
        _filters[url] = filter;
        if (mounted && url == widget.url) setState(() => _filter = filter);
      }),
    );
  }

  static Future<ColorFilter?> _whitePoint(String url) async {
    if (kIsWeb) return null;
    try {
      final file = await ProfileImageCache.instance.getProfileImage(url);
      if (file == null) return null;
      final codec = await ui.instantiateImageCodec(
        await file.readAsBytes(),
        targetWidth: 48,
      );
      final image = (await codec.getNextFrame()).image;
      final width = image.width;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      codec.dispose();
      if (data == null) return null;
      List<double> corner(int x0) {
        final sum = [0.0, 0.0, 0.0];
        for (var y = 0; y < 4; y++) {
          for (var x = x0; x < x0 + 4; x++) {
            for (var c = 0; c < 3; c++) {
              sum[c] += data.getUint8((y * width + x) * 4 + c);
            }
          }
        }
        return [for (final v in sum) v / 16];
      }

      final left = corner(0);
      final right = corner(width - 4);
      final bg = [for (var c = 0; c < 3; c++) (left[c] + right[c]) / 2];
      final darkest = bg.reduce(math.min);
      final tint = bg.reduce(math.max) - darkest;
      final mismatch = [
        for (var c = 0; c < 3; c++) (left[c] - right[c]).abs(),
      ].reduce(math.max);
      if (darkest < 225 || tint > 16 || mismatch > 12) return null;
      final scale = [for (final v in bg) 255 / v];
      return ColorFilter.matrix([
        ...[scale[0], 0, 0, 0, 0],
        ...[0, scale[1], 0, 0, 0],
        ...[0, 0, scale[2], 0, 0],
        ...[0, 0, 0, 1, 0],
      ]);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = CachedImage(
      url: widget.url,
      width: 104,
      height: 154,
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      placeholder: const ColoredBox(color: _newCardPaper),
      error: const SizedBox.shrink(),
    );
    final filter = _filter;
    return filter == null
        ? photo
        : ColorFiltered(colorFilter: filter, child: photo);
  }
}
