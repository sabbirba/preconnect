import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/notifications_sections/body_blocks.dart';
import 'package:preconnect/pages/notifications_sections/body_parser.dart';
import 'package:preconnect/pages/notifications_sections/body_view.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/html_text.dart';

List<String> _texts(List<BodyBlock> blocks) => [
  for (final block in blocks)
    if (block is TextBlock)
      '${block.marker == null ? '' : '${block.marker} '}${block.text}',
];

const _scheduleHtml = '''
<table><thead>
<tr><th colspan="2">Credits</th><th rowspan="2" colspan="2">Program</th><th colspan="4">Phase-2</th></tr>
<tr><th>From</th><th>To</th><th>Day</th><th>Date</th><th>Start</th><th>End</th></tr>
</thead><tbody>
<tr><td>111</td><td>209</td><td>ARC, CSE, CS, EEE, ECE, MIC, BIO, BBA, APE, PHY, MAT, ANT, ECO, ENG, LLB, AELS, BDM</td><td><b>Day 1</b></td><td>Mon</td><td>28-Dec</td><td>9:00 AM</td><td>10:30 AM</td></tr>
<tr><td>100</td><td>110.5</td><td>CSE, CS</td><td><b>Day 1</b></td><td>Mon</td><td>28-Dec</td><td>11:00 AM</td><td>12:30 PM</td></tr>
</tbody></table>''';

void main() {
  group('HTML bodies', () {
    test('keep inline styles, links and line breaks', () {
      final block =
          parseNotificationBody(
                '<p>Pay <b>BDT&nbsp;500</b> by <i>Sunday</i><br/>at '
                '<a href="/pay">Connect</a> or <u>desk</u> &amp; bank</p>',
              ).single
              as TextBlock;
      expect(block.text, 'Pay BDT 500 by Sunday\nat Connect or desk & bank');
      TextRun run(String text) =>
          block.runs.firstWhere((run) => run.text == text);
      expect(run('BDT 500').bold, isTrue);
      expect(run('Sunday').italic, isTrue);
      expect(run('desk').underline, isTrue);
      expect(run('Connect').link, 'https://connect.bracu.ac.bd/pay');
    });

    test('keep nested and numbered lists', () {
      final blocks = parseNotificationBody(
        '<ol start="3"><li>One<ul><li>Inner</li></ul></li><li>Two</li></ol>',
      );
      expect(_texts(blocks), ['3. One', '• Inner', '4. Two']);
      expect(blocks.cast<TextBlock>().map((block) => block.indent), [1, 2, 1]);
    });

    test('keep headings and images, drop styles and a repeated title', () {
      final blocks = parseNotificationBody(
        '<style>td{}</style><h2>Fee Notice</h2><h3>Dates</h3>'
        '<p><img src="https://example.com/a.png"></p>'
        '<script>x()</script><p>Done</p>',
        title: 'Fee notice',
      );
      expect((blocks[0] as TextBlock).text, 'Dates');
      expect((blocks[0] as TextBlock).heading, isTrue);
      expect((blocks[1] as ImageBlock).url, 'https://example.com/a.png');
      expect(_texts(blocks), ['Dates', 'Done']);
    });

    test('keep every table cell with its spans', () {
      final table = parseNotificationBody(_scheduleHtml).single as TableBlock;
      expect(table.headerRows, 2);
      expect(table.rows[0].map((cell) => (cell.colSpan, cell.rowSpan)), [
        (2, 1),
        (2, 2),
        (4, 1),
      ]);
      expect(table.rows[2].map((cell) => cell.text).toList(), [
        '111',
        '209',
        'ARC, CSE, CS, EEE, ECE, MIC, BIO, BBA, APE, PHY, MAT, ANT, ECO, ENG, LLB, AELS, BDM',
        'Day 1',
        'Mon',
        '28-Dec',
        '9:00 AM',
        '10:30 AM',
      ]);
    });

    test('single column tables are only layout', () {
      expect(
        _texts(
          parseNotificationBody(
            '<table><tr><td><p>A</p><p>B</p></td></tr></table>',
          ),
        ),
        ['A', 'B'],
      );
    });

    test('line breaks survive when only inline tags are used', () {
      expect(_texts(parseNotificationBody('Dear <b>all</b>,\nRoom changed.')), [
        'Dear all,\nRoom changed.',
      ]);
    });
  });

  group('Plain text bodies', () {
    test('drop page furniture and keep codes exact', () {
      final blocks = parseNotificationBody(
        '\nRS71 Camp\n\nPublish Date:\n\nSunday, December 20, 2026 - 16:15\n\n'
        '❮\n\n❯\n\nExcept\nRS71\n. Students need ENG091.\n\n'
        '• First\n• Second, see\nthe desk\n\n1. Bring ID',
        title: 'RS71 Camp',
      );
      expect(_texts(blocks), [
        'Except RS71. Students need ENG091.',
        '• First',
        '• Second, see the desk',
        '1. Bring ID',
      ]);
    });

    test('stars mean bold, and one leading star is a bullet', () {
      final blocks = parseNotificationBody(
        '**Fee:** pay *today*, 2 * 3 * 4 and a*b*c\n\n*Students only.\n\n'
        '*Note* carry ID',
      ).cast<TextBlock>();
      expect(_texts(blocks), [
        'Fee: pay today, 2 * 3 * 4 and a*b*c',
        '• Students only.',
        'Note carry ID',
      ]);
      expect(
        [
          for (final block in blocks)
            for (final run in block.runs)
              if (run.bold) run.text,
        ],
        ['Fee:', 'today', 'Note'],
      );
      final html = parseNotificationBody('<p>Room <i>*UB2*</i></p>');
      expect((html.single as TextBlock).runs.last.bold, isTrue);
      expect(htmlToPlainText('**Fee** due *today*'), 'Fee due today');
    });

    test('link file names in place and list the rest', () {
      final blocks = parseNotificationBody(
        'PDF\n\nENG091\n\nMail exam@bracu.ac.bd or visit https://bracu.ac.bd.\n\n'
        'Embedded Page Links:\nhttps://bracu.ac.bd/f/Mid%20Term.pdf\n'
        'https://bracu.ac.bd/f/ENG091.pdf\nhttps://bracu.ac.bd/form/',
      ).cast<TextBlock>();
      expect(
        blocks[0].runs.single.link,
        'https://bracu.ac.bd/f/Mid%20Term.pdf',
      );
      expect(blocks[1].runs.single.link, 'https://bracu.ac.bd/f/ENG091.pdf');
      expect(blocks[2].runs.map((run) => run.link), [
        null,
        'mailto:exam@bracu.ac.bd',
        null,
        'https://bracu.ac.bd',
        null,
      ]);
      expect(_texts(blocks.sublist(3)), ['Links', '• bracu.ac.bd/form/']);
    });

    test('rebuild a flattened schedule between its paragraphs', () {
      final blocks = parseNotificationBody(
        'Log in on time.\n\n<!--/*--><![CDATA[/* ><!--*/\n<!--td {a: b;}-->\n'
        '/*--><!]]>*/\n\nCredits\n\nProgram\n\nWishlist\n\nFrom\n\nTo\n\nDay\n\n'
        'Date\n\nStart\n\nEnd\n\n115\n\n209\n\nCSE & CS, B.Sc. (EEE)\n\nDay 1\n\nWed\n\n'
        '11-Nov\n\n9:00 AM\n\n10:30 AM\n\nThank you.',
      );
      expect(blocks, hasLength(3));
      expect((blocks[0] as TextBlock).text, 'Log in on time.');
      final rows = (blocks[1] as TableBlock).rows;
      expect(rows, hasLength(3));
      expect(rows.last[2].text, 'CSE & CS, B.Sc. (EEE)');
      expect(rows.last[3].runs.single.bold, isTrue);
      expect((blocks[2] as TextBlock).text, 'Thank you.');
    });
  });

  group('Unusual input', () {
    List<TextRun> runs(String raw) => [
      for (final block in parseNotificationBody(raw))
        if (block is TextBlock) ...block.runs,
    ];
    Map<String, String?> links(String raw) => {
      for (final run in runs(raw))
        if (run.link != null) run.text: run.link,
    };

    test('a badly encoded link does not break the sheet', () {
      const link = 'https://bracu.ac.bd/f/%E9.pdf';
      expect(links('A.\n\nEmbedded Page Links:\n$link'), {link: link});
    });

    test('each PDF line opens the file named above it', () {
      final blocks = parseNotificationBody(
        'Exam schedule\n\nPDF\n\nBIL schedule\n\nPDF\n\nEmbedded Page Links:\n'
        'https://a.b/Exam%20schedule.pdf\nhttps://a.b/BIL%20schedule.pdf',
      ).cast<TextBlock>();
      expect(blocks.map((block) => block.runs.single.link), [
        'https://a.b/Exam%20schedule.pdf',
        'https://a.b/Exam%20schedule.pdf',
        'https://a.b/BIL%20schedule.pdf',
        'https://a.b/BIL%20schedule.pdf',
      ]);
    });

    test('Word markup and cut off tags are never shown', () {
      expect(
        htmlToPlainText(
          '<p><![if !supportLists]>1.<![endif]> <st1:place w:st="on">Dhaka'
          '</st1:place><?xml:namespace prefix = o ns = "urn:x" /> '
          '<label>UB2</label><img alt="a<b" src="x"></p><a href="https://x',
        ),
        '1. Dhaka UB2',
      );
      expect(htmlToPlainText('if a <b and c'), 'if a <b and c');
      expect(htmlToPlainText('A&nbsp&amp B'), 'A & B');
    });

    test('stars that are not emphasis stay', () {
      for (final text in [
        'Marked (*) need a lab. Marked (*) are closed.',
        'https://x.y/*/b/* now',
        '"*" and "*"',
        'A 5* hotel and a 3* hotel',
      ]) {
        expect(runs(text).map((run) => run.text).join(), text);
        expect(htmlToPlainText(text), text);
      }
    });

    test('style follows the source', () {
      final pasted = runs(
        '<b style="font-weight:normal"><p><span style="font-weight:400">Hi '
        '</span><span style="font-weight:700">all</span></p></b>',
      );
      expect(pasted.map((run) => run.bold), [false, true]);
      final due = runs('<p>Due <s>20 Dec</s> 22 Dec, 10<sup>2</sup></p>');
      expect(due.where((run) => run.strike).single.text, '20 Dec');
      expect(due.map((run) => run.text).join(), 'Due 20 Dec 22 Dec, 10²');
    });

    test('lists keep loose text and their own numbering', () {
      List<String> list(String raw) => _texts(parseNotificationBody(raw));
      expect(list('<ul>Bring:<li>ID</li></ul>'), ['Bring:', '• ID']);
      expect(list('<ol type="a"><li>x<li>y</ol>'), ['a. x', 'b. y']);
      expect(list('<ol type="I"><li>x<li value="9">y</ol>'), ['I. x', 'IX. y']);
      expect(list('<ol reversed><li>x<li>y</ol>'), ['2. x', '1. y']);
    });

    test('tables survive a signature and can repeat', () {
      const table =
          'Credits\nProgram\nWishlist\nFrom\nTo\nDay\nDate\nStart\nEnd\n115\n'
          '209\nCSE\nDay 1\nWed\n11-Nov\n9:00 AM\n10:30 AM\n';
      expect(
        parseNotificationBody(
          '${table}Repeat:\n${table}Registrar\n20 December 2026',
        ).whereType<TableBlock>(),
        hasLength(2),
      );
    });

    test('links survive tables, images, phones and Bangla stops', () {
      expect(
        links(
          '<a href="https://pay.bd/x"><table><tr><td>Pay</td></tr></table></a>'
          '<table><tr><td>A</td><td>B</td></tr></table>'
          '<a href="TEL:+8801">Call</a> <a href="javascript:x()">Bad</a>',
        ),
        {'Pay': 'https://pay.bd/x', 'Call': 'tel:+8801'},
      );
      final image =
          parseNotificationBody(
                '<a href="https://a.b/"><img src="https://a.b/i.png"></a>',
              ).single
              as ImageBlock;
      expect(image.link, 'https://a.b/');
      expect(links('https://bracu.ac.bd। ধন্যবাদ').keys, [
        'https://bracu.ac.bd',
      ]);
      expect(links('(see https://x.y/A_(B))').keys, ['https://x.y/A_(B)']);
    });

    test('only the first line repeating the title is dropped', () {
      expect(
        _texts(
          parseNotificationBody(
            'Holiday\n\n16 Dec\n\nHoliday\n\nPublish Date:\n\n'
            'December 16, 2026 is a holiday.',
            title: 'Holiday',
          ),
        ),
        ['16 Dec', 'Holiday', 'December 16, 2026 is a holiday.'],
      );
    });

    test('Connect text keeps its lines', () {
      expect(
        _texts(
          parseNotificationBody(
            'Time: 10 AM\nRoom: UB2\n•\nID',
            keepLines: true,
          ),
        ),
        ['Time: 10 AM\nRoom: UB2', '• ID'],
      );
    });

    test('an empty table row keeps the columns in place', () {
      final table =
          parseNotificationBody(
                '<table><tr><td rowspan="2">A</td><td>B</td></tr><tr></tr>'
                '<tr><td>C</td><td>D</td></tr></table>',
              ).single
              as TableBlock;
      expect(table.rows.map((row) => row.length), [2, 0, 2]);
      expect(table.headerRows, 0);
    });

    test('very long text stays fast', () {
      final watch = Stopwatch()..start();
      parseNotificationBody('a' * 20000);
      expect(watch.elapsedMilliseconds, lessThan(1000));
    });
  });

  testWidgets('links are visible in dark mode', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Scaffold(
          body: NotificationBodyView(
            blocks: parseNotificationBody('<a href="https://x.y">site</a>'),
          ),
        ),
      ),
    );
    Color? color;
    tester.widget<RichText>(find.byType(RichText)).text.visitChildren((span) {
      if (span is TextSpan && span.text == 'site') color = span.style?.color;
      return true;
    });
    expect(color, AppPalette.primary);
  });

  for (final brightness in Brightness.values) {
    testWidgets('a wide table scrolls sideways in ${brightness.name}', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: ListView(
              children: [
                NotificationBodyView(
                  blocks: parseNotificationBody(_scheduleHtml),
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final scroll = tester.state<ScrollableState>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.right,
        ),
      );
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      Rect cell(String text) => tester.getRect(
        find
            .ancestor(
              of: find.text(text, findRichText: true).first,
              matching: find.byType(Container),
            )
            .first,
      );
      expect(cell('Credits').left, cell('From').left);
      expect(cell('Credits').right, moreOrLessEquals(cell('To').right));
      expect(cell('Program').bottom, moreOrLessEquals(cell('From').bottom));
      expect(cell('Phase-2').left, moreOrLessEquals(cell('Mon').left));
      expect(cell('Phase-2').right, moreOrLessEquals(cell('10:30 AM').right));
    });
  }

  testWidgets('an image fills the width without cropping', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NotificationBodyView(
            blocks: parseNotificationBody(
              '<p><img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="></p>',
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(Image)).width, 800);
    expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.fitWidth);
  });

  testWidgets('photos that fail to load leave no empty box', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: ImageCarousel(
            imageUrls: ['data:image/png,x', 'data:image/png,y'],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ImageCarousel)), Size.zero);
    expect(tester.takeException(), isNull);
  });

  testWidgets('links can be tapped', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NotificationBodyView(
            blocks: parseNotificationBody('<p>See https://bracu.ac.bd</p>'),
          ),
        ),
      ),
    );
    final recognizers = <GestureRecognizer>[];
    tester.widget<RichText>(find.byType(RichText)).text.visitChildren((span) {
      if (span case TextSpan(:final recognizer?)) recognizers.add(recognizer);
      return true;
    });
    expect(recognizers.single, isA<TapGestureRecognizer>());
  });
}
