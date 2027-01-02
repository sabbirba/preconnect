import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/shared_widgets/qr_card.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/app_paths.dart';
import 'package:share_plus/share_plus.dart';

Future<void> _shareFile(
  List<int> bytes, {
  required String fileName,
  required String subject,
  String? text,
  Rect? origin,
}) async {
  final file = File('${(await AppPaths.temporaryDirectory()).path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path)],
      text: text,
      subject: subject,
      sharePositionOrigin: origin,
    ),
  );
}

Future<void> shareCodeFile(
  BuildContext context, {
  required String code,
  required String fileName,
  required String subject,
  String? text,
}) => kIsWeb
    ? shareTextOrFile(text: code, subject: subject, fileName: fileName)
    : _shareFile(
        utf8.encode(code),
        fileName: fileName,
        subject: subject,
        text: text,
        origin: globalRect(context),
      );

Future<Uint8List> qrPicture(String code) async {
  const size = 1440;
  const quiet = 4;
  final bars = Barcode.qrCode(
    errorCorrectLevel: BarcodeQRCorrectionLevel.low,
  ).make(code, width: 1, height: 1).whereType<BarcodeBar>().toList();
  final modules = (1 / bars.first.height).round();
  final module = size ~/ (modules + quiet * 2);
  final margin = (size - module * modules) ~/ 2;
  double pixel(double fraction) =>
      (margin + (fraction * modules).round() * module).toDouble();
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(Colors.white, BlendMode.src);
  final paint = Paint()..color = Colors.black;
  for (final bar in bars.where((bar) => bar.black)) {
    canvas.drawRect(
      Rect.fromLTRB(
        pixel(bar.left),
        pixel(bar.top),
        pixel(bar.right),
        pixel(bar.bottom),
      ),
      paint,
    );
  }
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

class CodeShareView extends StatelessWidget {
  const CodeShareView({
    super.key,
    required this.code,
    required this.name,
    required this.subject,
    this.text,
    this.showsQr = true,
    this.showsFile,
  });

  final String code;
  final String name;
  final String subject;
  final String? text;
  final bool showsQr;
  final bool? showsFile;

  Future<void> _shareQr(Rect? origin) async {
    try {
      final bytes = await qrPicture(code);
      final fileName = '$name.png';
      if (kIsWeb) {
        await openImageInBrowser(bytes: bytes, fileName: fileName);
        showAppBanner('Shared.');
        return;
      }
      await _shareFile(
        bytes,
        fileName: fileName,
        subject: subject,
        text: text,
        origin: origin,
      );
    } catch (_) {
      showAppBanner('Could not share the QR code.');
    }
  }

  Future<void> _shareCode(BuildContext context) async {
    try {
      await shareCodeFile(
        context,
        code: code,
        fileName: '$name.txt',
        subject: subject,
        text: text,
      );
    } catch (_) {
      showAppBanner('Could not share the file.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showsQr) ...[QrCard(data: code), const Gap(16)],
        CopyCodeButton(code: code),
        const Gap(12),
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: AppActionButton(
                onPressed: () => _shareQr(globalRect(context)),
                label: 'Share via QR',
                icon: Icons.qr_code_scanner,
              ),
            ),
            if (showsFile ?? !showsQr)
              Expanded(
                child: AppActionButton(
                  onPressed: () => _shareCode(context),
                  label: 'Share File',
                  icon: Icons.ios_share_rounded,
                ),
              ),
          ],
        ),
      ],
    );
  }
}
