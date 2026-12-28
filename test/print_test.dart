import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:preconnect/tools/photo_print.dart';
import 'package:preconnect/tools/print_compose.dart';
import 'package:preconnect/tools/http/http_utils.dart';
import 'package:preconnect/tools/print_layout.dart';
import 'package:preconnect/tools/print_options.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/interface.dart';

String _pjl({
  String pagesPerSheet = '1-in-1',
  String fittingMode = 'Fit on Paper',
  String duplexMode = 'OFF',
  String booklet = 'Off',
  bool layoutBaked = false,
}) {
  return HttpUtils.pjlPrefix(
    jobName: 'job',
    copies: 1,
    duplexMode: duplexMode,
    collateMode: 'OFF',
    isPostScript: false,
    pagesPerSheet: pagesPerSheet,
    fittingMode: fittingMode,
    staple: 'Off',
    punch: 'Off',
    jobOffset: 'Off',
    slipSheet: 'Off',
    booklet: booklet,
    layoutBaked: layoutBaked,
  );
}

const _fitPaper = PrintComposeOptions(
  pagesPerSheet: '1-in-1',
  fittingMode: 'Fit on Paper',
  booklet: false,
  pageRange: '',
);

class _InkedPages extends PrintingPlatform {
  _InkedPages(this.sizes);

  final List<Size> sizes;

  @override
  Future<PrintingInfo> info() async => const PrintingInfo(canRaster: true);

  @override
  Stream<PdfRaster> raster(
    Uint8List document,
    List<int>? pages,
    double dpi,
  ) async* {
    for (final index in pages ?? List.generate(sizes.length, (i) => i)) {
      final width = (sizes[index].width * dpi / 72).round();
      final height = (sizes[index].height * dpi / 72).round();
      final pixels = Uint32List(width * height)
        ..fillRange(0, width * height, 0xFF000000);
      yield PdfRaster(width, height, pixels.buffer.asUint8List());
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _usePages(List<Size> sizes) {
  final original = PrintingPlatform.instance;
  PrintingPlatform.instance = _InkedPages(sizes);
  addTearDown(() => PrintingPlatform.instance = original);
}

List<img.Image> _sheetImages(Uint8List pdf) {
  return [
    for (var i = 0; i + 2 < pdf.length; i++)
      if (pdf[i] == 0xFF && pdf[i + 1] == 0xD8 && pdf[i + 2] == 0xFF)
        img.decodeJpg(Uint8List.sublistView(pdf, i))!,
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('finishing and separation buttons', () {
    test('finishing cycles staple left and right, then 2 and 3 holes', () {
      var state = const PrintFinishing('Off', 'Off');
      final labels = <String>[];
      for (var i = 0; i < 5; i++) {
        labels.add(PrintFinishing.label(state.staple, state.punch));
        state = PrintFinishing.after(state.staple, state.punch);
      }
      expect(labels, [
        'Finishing Off',
        'Staple Left',
        'Staple Right',
        'Punch 2 Holes',
        'Punch 3 Holes',
      ]);
      expect((state.staple, state.punch), ('Off', 'Off'));
    });

    test('a saved staple and punch pair resets to off on the next tap', () {
      final next = PrintFinishing.after('Left Corner', '2 Holes');
      expect((next.staple, next.punch), ('Off', 'Off'));
      expect(
        PrintFinishing.label('Left Corner', '2 Holes'),
        'Staple Left + Punch 2 Holes',
      );
    });

    test('separation reaches every offset and slip sheet combination', () {
      var state = const PrintSeparation(false, false);
      final seen = <String>[];
      for (var i = 0; i < 4; i++) {
        seen.add(PrintSeparation.label(state.offset, state.slip));
        state = PrintSeparation.after(state.offset, state.slip);
      }
      expect(seen, ['Separate Off', 'Offset', 'Slip Sheet', 'Offset + Slip']);
      expect((state.offset, state.slip), (false, false));
    });
  });

  group('parsePageRange', () {
    test('empty selects every page', () {
      expect(PrintLayout.parsePageRange('', 3), [0, 1, 2]);
    });

    test('ranges and singles are zero based and clipped to the total', () {
      expect(PrintLayout.parsePageRange('1-2, 5, 8-12', 9), [0, 1, 4, 7, 8]);
    });

    test('invalid input returns null', () {
      expect(PrintLayout.parsePageRange('a', 5), isNull);
      expect(PrintLayout.parsePageRange('3-1', 5), isNull);
      expect(PrintLayout.parsePageRange('1,,2', 5), isNull);
      expect(PrintLayout.parsePageRange('0-2', 5), isNull);
    });
  });

  group('planSheets', () {
    test('groups pages per sheet and pads the last sheet', () {
      expect(PrintLayout.planSheets(5, 4), [
        [0, 1, 2, 3],
        [4, null, null, null],
      ]);
    });

    test('booklet orders pages for folding', () {
      expect(PrintLayout.planSheets(8, 2, booklet: true), [
        [7, 0],
        [1, 6],
        [5, 2],
        [3, 4],
      ]);
    });

    test('booklet pads missing pages with blanks', () {
      expect(PrintLayout.planSheets(5, 2, booklet: true), [
        [null, 0],
        [1, null],
        [null, 2],
        [3, 4],
      ]);
    });
  });

  group('placement', () {
    test('landscape slide is rotated on a full A4 portrait sheet', () {
      final cells = PrintLayout.cellsFor(1, margin: 0, booklet: false);
      final placement = PrintLayout.place(960, 540, cells.single);
      expect(placement.rotate, isTrue);
      expect(placement.scale, closeTo(PrintLayout.a4Height / 960, 0.001));
    });

    test('portrait A4 page stays upright at full size', () {
      final cells = PrintLayout.cellsFor(1, margin: 0, booklet: false);
      final placement = PrintLayout.place(
        PrintLayout.a4Width,
        PrintLayout.a4Height,
        cells.single,
      );
      expect(placement.rotate, isFalse);
      expect(placement.scale, closeTo(1, 0.001));
    });

    test('landscape slides stay upright when stacked 2-in-1', () {
      final cells = PrintLayout.cellsFor(2, margin: 0, booklet: false);
      expect(cells, hasLength(2));
      expect(PrintLayout.place(960, 540, cells.first).rotate, isFalse);
    });

    test('portrait pages turn to fill stacked 2-in-1 cells', () {
      final cells = PrintLayout.cellsFor(2, margin: 0, booklet: false);
      expect(PrintLayout.place(595, 842, cells.first).rotate, isTrue);
    });

    test('4-in-1 uses a 2x2 grid inside the sheet', () {
      final cells = PrintLayout.cellsFor(4, margin: 0, booklet: false);
      expect(cells, hasLength(4));
      expect(cells[1].left, greaterThan(cells[0].left));
      expect(cells[2].top, greaterThan(cells[0].top));
      for (final cell in cells) {
        expect(cell.left + cell.width, lessThanOrEqualTo(PrintLayout.a4Width));
        expect(cell.top + cell.height, lessThanOrEqualTo(PrintLayout.a4Height));
      }
    });

    test('printable margin shrinks the cell', () {
      final full = PrintLayout.cellsFor(1, margin: 0, booklet: false).single;
      final inset = PrintLayout.cellsFor(
        1,
        margin: PrintLayout.marginFor('Fit on Printable Area'),
        booklet: false,
      ).single;
      expect(inset.width, lessThan(full.width));
    });
  });

  group('pass through and sizing', () {
    test('pages close to A4 are sent as they are', () {
      expect(PrintLayout.matchesSheet(595, 842), isTrue);
      expect(PrintLayout.matchesSheet(612, 792), isTrue);
      expect(PrintLayout.matchesSheet(612, 862), isTrue);
    });

    test('smaller, larger and landscape pages are resized by the app', () {
      expect(PrintLayout.matchesSheet(432, 718), isFalse);
      expect(PrintLayout.matchesSheet(468, 790), isFalse);
      expect(PrintLayout.matchesSheet(420, 595), isFalse);
      expect(PrintLayout.matchesSheet(1116, 1668), isFalse);
      expect(PrintLayout.matchesSheet(842, 595), isFalse);
    });

    for (final (name, size) in [
      ('A4', const Size(595, 842)),
      ('Letter', const Size(612, 792)),
    ]) {
      test('$name PDF keeps its original bytes', () async {
        _usePages([size, size]);
        expect(await PrintComposer.compose(Uint8List(0), _fitPaper), isNull);
      });
    }

    for (final (name, size) in [
      ('small journal', const Size(432, 718)),
      ('large scan', const Size(1116, 1668)),
    ]) {
      test('$name pages fill the A4 sheet and stay centred', () async {
        _usePages([const Size(612, 862), size]);
        final composed = await PrintComposer.compose(Uint8List(0), _fitPaper);
        final sheets = _sheetImages(composed!.bytes);
        expect(sheets, hasLength(2));
        final sheet = sheets.last;
        var left = sheet.width;
        var right = 0;
        for (var x = 0; x < sheet.width; x++) {
          if (sheet.getPixel(x, sheet.height ~/ 2).r < 128) {
            if (x < left) left = x;
            right = x;
          }
        }
        final expected =
            size.width *
            PrintLayout.a4Height /
            size.height /
            PrintLayout.a4Width;
        expect((right - left) / sheet.width, closeTo(expected, 0.01));
        expect((left + right) / 2, closeTo(sheet.width / 2, 3));
        expect(sheet.getPixel(sheet.width ~/ 2, 3).r, lessThan(128));
        expect(
          sheet.getPixel(sheet.width ~/ 2, sheet.height - 4).r,
          lessThan(128),
        );
      });
    }

    test('large jobs use smaller sheets', () {
      expect(PrintLayout.sheetDpiFor(10), 200);
      expect(PrintLayout.sheetDpiFor(41), 170);
      expect(PrintLayout.sheetDpiFor(150), 150);
      expect(PrintLayout.jpegQualityFor(40), 85);
      expect(PrintLayout.jpegQualityFor(41), 75);
    });
  });

  group('image printing', () {
    Uint8List png(int width, int height, {bool alpha = false}) {
      final image = img.Image(
        width: width,
        height: height,
        numChannels: alpha ? 4 : 3,
      );
      img.fill(
        image,
        color: alpha ? img.ColorRgba8(255, 0, 0, 0) : img.ColorRgb8(0, 0, 255),
      );
      return Uint8List.fromList(img.encodePng(image));
    }

    test('landscape photo is turned upright and flattened to RGB', () async {
      final jpeg = (await printablePhoto(png(400, 300))).jpeg;
      final decoded = img.decodeJpg(jpeg)!;
      expect(decoded.height, greaterThan(decoded.width));
    });

    test('transparent pixels turn white instead of black', () async {
      final decoded = img.decodeJpg(
        (await printablePhoto(png(200, 300, alpha: true))).jpeg,
      )!;
      final pixel = decoded.getPixel(100, 150);
      expect(pixel.r, greaterThan(240));
      expect(pixel.g, greaterThan(240));
      expect(pixel.b, greaterThan(240));
    });

    test('unreadable image fails with a print error', () async {
      await expectLater(
        printablePhoto(Uint8List.fromList(utf8.encode('nope'))),
        throwsA(isA<PrintComposeException>()),
      );
    });

    test('image becomes a one page PDF', () async {
      final pdf = await PrintComposer.imagePdf(png(300, 400));
      final text = latin1.decode(pdf, allowInvalid: true);
      expect(text.startsWith('%PDF'), isTrue);
      expect(RegExp(r'/Type\s*/Page\b').allMatches(text).length, 1);
    });
  });

  group('pjlPrefix', () {
    test('printer layout keeps NUP request when the app did not compose', () {
      final text = _pjl(pagesPerSheet: '4-in-1');
      expect(text, contains('@PJL SET NUP = 4'));
      expect(text, contains('@PJL SET ZOOM = FIT'));
    });

    test('composed layout turns printer NUP and scaling off', () {
      final text = _pjl(pagesPerSheet: '4-in-1', layoutBaked: true);
      expect(text, contains('@PJL SET NUP = OFF'));
      expect(text, contains('@PJL SET MULTIPAGE = OFF'));
      expect(text, isNot(contains('ZOOM = FIT')));
      expect(text, isNot(contains('FITTOPAGESIZE = ON')));
    });

    test(
      'composed booklet forces short edge duplex without printer booklet',
      () {
        final text = _pjl(booklet: 'On', layoutBaked: true);
        expect(text, contains('@PJL SET DUPLEX = ON'));
        expect(text, contains('@PJL SET BINDING = SHORTEDGE'));
        expect(text, isNot(contains('MULTIPAGE = BOOKLET')));
      },
    );

    test('composed 4-in-1 duplex binds on the long edge', () {
      final text = _pjl(
        pagesPerSheet: '4-in-1',
        duplexMode: 'ON',
        layoutBaked: true,
      );
      expect(text, contains('@PJL SET BINDING = LONGEDGE'));
    });
  });
}
