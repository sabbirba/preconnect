import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter_flip_card/flutter_flip_card.dart';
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
    final degreeName = (profile['program'] ?? '').trim();
    final accountId = (profile['studentId'] ?? '').trim();
    final studentId = savedId ?? accountId;
    final enrolledSession = int.tryParse(
      (profile['enrolledSessionSemesterId'] ?? '').trim(),
    );
    final validation = enrolledSession == null
        ? ''
        : '31-12-${(enrolledSession ~/ 10) + 5}';
    final bloodGroup = (profile['bloodGroup'] ?? '').trim();
    final photoUrl = this.photoUrl;
    final displayName = fullName.isNotEmpty ? fullName : 'BRACU Student';
    final displayProgram = degreeName.isNotEmpty ? degreeName : '';
    final displayStudentId = studentId.isNotEmpty ? studentId : '';
    final displayBloodGroup = bloodGroup.isNotEmpty ? bloodGroup : '--';
    final shortCode = (profile['shortCode'] ?? '').trim();
    void editStudentId() =>
        _editStudentId(context, saved: savedId, accountId: accountId);
    final newValidity = enrolledSession == null
        ? ''
        : '${switch (enrolledSession % 10) {
            2 => 'Jun',
            3 => 'Oct',
            _ => 'Feb',
          }} ${(enrolledSession ~/ 10) + 5}';

    return ValueListenableBuilder<bool>(
      valueListenable: HomeCardPreferences.newIdCardNotifier,
      builder: (context, useNew, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Gap(4),
          RepaintBoundary(
            child: useNew
                ? Stack(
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
                              validation: newValidity,
                              photoUrl: photoUrl,
                              onEditStudentId: editStudentId,
                            ),
                          ),
                          const Gap(10),
                          Expanded(
                            child: _NewCardBack(
                              displayStudentId: displayStudentId,
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                : GestureFlipCard(
                    animationDuration: const Duration(milliseconds: 300),
                    axis: FlipAxis.vertical,
                    frontWidget: _CardFront(
                      displayName: displayName,
                      displayProgram: displayProgram,
                      displayStudentId: displayStudentId,
                      displayBloodGroup: displayBloodGroup,
                      validation: validation,
                      photoUrl: photoUrl,
                      onEditStudentId: editStudentId,
                    ),
                    backWidget: _CardBack(displayStudentId: displayStudentId),
                  ),
          ),
        ],
      ),
    );
  }
}

class _CardFront extends StatelessWidget {
  const _CardFront({
    required this.displayName,
    required this.displayProgram,
    required this.displayStudentId,
    required this.displayBloodGroup,
    required this.validation,
    required this.photoUrl,
    this.onEditStudentId,
  });

  final String displayName;
  final String displayProgram;
  final String displayStudentId;
  final String displayBloodGroup;
  final String validation;
  final String? photoUrl;
  final VoidCallback? onEditStudentId;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: _CardFrame(
        color: Colors.white,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Row(
                children: [
                  const BracuLogo(width: 34, height: 34),
                  const Gap(8),
                  const Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        'BRAC University',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 21,
                          color: Colors.black,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(
              color: Colors.black26,
              thickness: 0.8,
              height: 0,
              indent: 0,
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 138),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: Colors.transparent),
                    child: const RotatedBox(
                      quarterTurns: 3,
                      child: Text(
                        'STUDENT',
                        style: TextStyle(
                          color: Colors.black,
                          fontSize: 18,
                          letterSpacing: 1.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      decoration: const BoxDecoration(color: Color(0xFF7BB3D3)),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          const Opacity(
                            opacity: 0.06,
                            child: BracuLogo(width: 136, height: 136),
                          ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                flex: 6,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      displayName,
                                      style: const TextStyle(
                                        color: Colors.black,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const Gap(2),
                                    Text(
                                      displayProgram,
                                      style: const TextStyle(
                                        color: Colors.black,
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const Gap(8),
                                    _CardInfoRow(
                                      label: 'Student ID',
                                      value: displayStudentId,
                                      enableCopy: false,
                                      onTap: onEditStudentId,
                                    ),
                                    const Gap(5),
                                    _CardInfoRow(
                                      label: 'Blood Group',
                                      value: displayBloodGroup,
                                    ),
                                    const Gap(5),
                                    _CardInfoRow(
                                      label: 'Validity',
                                      value: validation,
                                    ),
                                  ],
                                ),
                              ),
                              const Gap(12),
                              SizedBox(
                                width: 90,
                                height: 106,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: photoUrl == null || photoUrl!.isEmpty
                                      ? const SizedBox.expand()
                                      : CachedImage(
                                          url: photoUrl!,
                                          width: 90,
                                          height: 106,
                                          fit: BoxFit.cover,
                                          alignment: Alignment.center,
                                          placeholder: const ColoredBox(
                                            color: Colors.white,
                                          ),
                                          error: const SizedBox.expand(),
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CardBack extends StatelessWidget {
  const _CardBack({required this.displayStudentId});

  final String displayStudentId;

  @override
  Widget build(BuildContext context) {
    return _CardFrame(
      color: const Color(0xFF67ADD8),
      width: double.infinity,
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Opacity(
            opacity: 0.1,
            child: BracuLogo(width: 150, height: 130),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(48, 24, 2, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Unauthorized Virtual ID card of BRACU.\nDo not accept this card as a valid ID card.',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: Colors.black,
                  ),
                ),
                const Gap(16),
                const Text(
                  'Contact:',
                  style: TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.w700,
                    color: Colors.black,
                  ),
                ),
                const Gap(2),
                const Text(
                  'BRAC University\n'
                  'Kha 224 Bir Uttam Rafiqul Islam Ave,\n'
                  'Merul Badda, Dhaka 1212, Bangladesh',
                  style: TextStyle(
                    color: Colors.black,
                    fontSize: 7,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Gap(2),
                const Text(
                  'Tel : +8809638464646 ext. 1653',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    color: Colors.black,
                  ),
                ),
                InkWell(
                  onTap: () => openMailComposer('idcard@bracu.ac.bd'),
                  borderRadius: BorderRadius.circular(4),
                  child: const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Text(
                      'Email : idcard@bracu.ac.bd',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                        color: Colors.black,
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    const Expanded(flex: 4, child: Text('')),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: BarcodeWidget(
                        barcode: Barcode.code128(),
                        data: displayStudentId,
                        width: 100,
                        height: 10,
                        drawText: false,
                        backgroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
                Container(width: 80, height: 1, color: const Color(0xFF1E1E1E)),
                const Text(
                  'Authorized Signature',
                  style: TextStyle(
                    fontSize: 7,
                    fontWeight: FontWeight.w600,
                    color: Colors.black,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CardInfoRow extends StatelessWidget {
  const _CardInfoRow({
    required this.label,
    required this.value,
    this.enableCopy = false,
    this.onTap,
  });

  final String label;
  final String value;
  final bool enableCopy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const textStyle = TextStyle(
      color: Colors.black,
      fontSize: 9,
      fontWeight: FontWeight.w700,
    );
    final onTap =
        this.onTap ?? (enableCopy ? () => copyToClipboard(value) : null);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Row(
        children: [
          SizedBox(width: 74, child: Text(label, style: textStyle)),
          const Text(':', style: textStyle),
          const Gap(8),
          Expanded(child: Text(value, style: textStyle)),
        ],
      ),
    );
  }
}

class _CardFrame extends StatelessWidget {
  const _CardFrame({required this.color, required this.child, this.width});

  final Color color;
  final Widget child;
  final double? width;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(16));
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: _cardShadow(dark),
      ),
      foregroundDecoration: AppGlass.sheen(context, radius),
      child: ClipRRect(
        borderRadius: radius,
        child: Container(color: color, width: width, child: child),
      ),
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
              borderRadius: 12,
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
      initial: (saved ?? generated).toString().padLeft(10, '0'),
      hint: generated.toString().padLeft(10, '0'),
      maxLength: 10,
      textPrimary: textPrimary,
    ),
  );
  if (result == null) return;
  if (result.isEmpty) {
    await HomeCardPreferences.setCardNumber(null);
    return;
  }
  final value = int.tryParse(result);
  if (value == null || value > _cardNumberMax) {
    showAppBanner('Enter the number printed on your card');
    return;
  }
  await HomeCardPreferences.setCardNumber(value == generated ? null : value);
}

final RegExp _studentIdPattern = RegExp(r'^\d{8}$');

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
      maxLength: 8,
      textPrimary: textPrimary,
    ),
  );
  if (result == null) return;
  if (result.isEmpty || result == accountId) {
    if (accountId.isEmpty && result.isEmpty) {
      showAppBanner('Enter your 8 digit student ID');
      return;
    }
    await HomeCardPreferences.setCardStudentId(null);
    return;
  }
  if (!_studentIdPattern.hasMatch(result)) {
    showAppBanner('Enter your 8 digit student ID');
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
  });

  final String initial;
  final String hint;
  final int maxLength;
  final Color textPrimary;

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
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(widget.maxLength),
            ],
            onSubmitted: (_) => _submit(),
            style: TextStyle(color: widget.textPrimary),
            decoration: appInputDecoration(
              context,
              hintText: widget.hint.isEmpty ? null : widget.hint,
              borderRadius: 14,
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
                child: AppActionButton(
                  onPressed: _submit,
                  label: 'Save',
                  outlined: false,
                  backgroundColor: AppPalette.primary,
                  foregroundColor: Colors.white,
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
      if (darkest < 180 || tint > 24 || mismatch > 20) return null;
      final scale = [for (final v in bg) (255 / v).clamp(1.0, 1.3)];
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
