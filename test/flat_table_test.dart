import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/pages/notifications_sections/body_blocks.dart';
import 'package:preconnect/pages/notifications_sections/flat_table.dart';

const _allPrograms =
    'ARC, CSE, CS, EEE, ECE, MIC, BIO, BBA, APE, PHY, MAT, ANT, ECO, ENG, LLB, AELS, BDM';
const _slotLabels = ['Day', 'Date', 'Start', 'End'];
const _notice =
    '*Students are authorized to login during their designated time slots only.';

List<String> _row(String cells) => cells.split('|');

final _wishlist = [
  'Credits',
  'Program',
  'Wishlist',
  'From',
  'To',
  ..._slotLabels,
  ..._row('115|209|$_allPrograms|Day 1|Wed|11-Nov|9:00 AM|10:30 AM'),
  ..._row('102|114.5|$_allPrograms|Day 1|Wed|11-Nov|11:00 AM|12:45 PM'),
  ..._row('0|13.5|CSE, CS, EEE, ECE|Day 2|Thu|12-Nov|5:00 PM|6:45 PM'),
];

List<String> _phase(String name, List<String> rows) => [
  'Credits',
  'Program',
  name,
  '$name (Repeat)',
  'From',
  'To',
  ..._slotLabels,
  ..._slotLabels,
  for (final row in rows) ..._row(row),
];

List<String> _texts(TableBlock table) => [
  for (final row in table.rows)
    for (final cell in row) cell.text,
];

void _expectGrid(TableBlock table, int columns) {
  expect(table.headerRows, 2);
  expect(table.rows.first.fold(0, (sum, cell) => sum + cell.colSpan), columns);
  expect(table.rows[1].length + 2, columns);
  for (final row in table.rows.skip(2)) {
    expect(row, hasLength(columns));
  }
}

void main() {
  test('rebuilds a table with one group', () {
    final result = rebuildFlatTable([_notice, ..._wishlist])!;

    expect(result.before, [_notice]);
    expect(result.after, isEmpty);
    expect(_texts(result.table), _wishlist);
    expect(result.table.rows, hasLength(5));
    _expectGrid(result.table, 8);
    expect(result.table.rows[2][2].text, _allPrograms);
    expect(result.table.rows[4][2].text, 'CSE, CS, EEE, ECE');
  });

  test('rebuilds both phases with their repeat', () {
    final tables = {
      'Pre-Registration Phase-1': [
        '111|209|$_allPrograms|Day 1|Sun|20-Dec|9:00 AM|10:30 AM|Tue|22-Dec|9:00 AM|10:30 AM',
        '100|110.5|$_allPrograms|Day 1|Sun|20-Dec|11:00 AM|12:30 PM|Tue|22-Dec|11:00 AM|12:30 PM',
      ],
      'Pre-Registration Phase-2': [
        '111|209|$_allPrograms|Day 1|Mon|28-Dec|9:00 AM|10:30 AM|Wed|30-Dec|9:00 AM|10:30 AM',
        '51|60.5|$_allPrograms|Day 2|Tue|29-Dec|9:00 AM|10:30 AM|Thu|31-Dec|9:00 AM|10:30 AM',
      ],
    };
    for (final MapEntry(key: name, value: rows) in tables.entries) {
      final lines = _phase(name, rows);
      final table = rebuildFlatTable(lines)!.table;

      expect(_texts(table), lines);
      _expectGrid(table, 12);
      expect(
        [
          for (final cell in table.rows.first)
            (cell.text, cell.colSpan, cell.rowSpan),
        ],
        [
          ('Credits', 2, 1),
          ('Program', 2, 2),
          (name, 4, 1),
          ('$name (Repeat)', 4, 1),
        ],
      );
    }
  });

  test('keeps the text after the table', () {
    const after = ['Office of the Registrar', 'BRAC University'];
    final result = rebuildFlatTable([_notice, ..._wishlist, ...after])!;

    expect(result.before, [_notice]);
    expect(_texts(result.table), _wishlist);
    expect(result.after, after);
  });

  test('leaves ordinary text alone', () {
    expect(rebuildFlatTable(const []), isNull);
    expect(
      rebuildFlatTable(const [
        'Exam schedule',
        'PDF',
        'BIL schedule',
        'ENG091',
        'ENG101',
        'CHN101',
      ]),
      isNull,
    );
    expect(
      rebuildFlatTable(const [
        'Stipend and Duration',
        '• Monthly stipend: BDT 20,000',
        '• Duration: 12 months (Conditionally Extendable)',
        'Application Deadline:',
        '24th  December 2026',
      ]),
      isNull,
    );
  });

  test('leaves a table with a broken row alone', () {
    for (var index = 9; index < _wishlist.length; index++) {
      expect(
        rebuildFlatTable([..._wishlist]..removeAt(index)),
        isNull,
        reason: 'without line $index',
      );
    }
    expect(rebuildFlatTable(_wishlist.sublist(0, 9)), isNull);
    expect(rebuildFlatTable(_wishlist.sublist(1)), isNull);
  });
}
