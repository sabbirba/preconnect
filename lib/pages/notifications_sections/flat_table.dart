import 'package:preconnect/pages/notifications_sections/body_blocks.dart';

const _rangeHeader = ['from', 'to'];
const _slotHeader = ['day', 'date', 'start', 'end'];

final _credit = RegExp(r'^\d+(\.\d+)?$');
final _programs = RegExp(r'^[A-Za-z][\w.&/(), -]*$');
final _dayNumber = RegExp(r'^Day\s*-?\s*\d+$', caseSensitive: false);
final _weekday = RegExp(
  r'^(sun|mon|tue|wed|thu|fri|sat)[a-z]*$',
  caseSensitive: false,
);
final _date = RegExp(r'^\d{1,2}[-\s][A-Za-z]{3,9}([-\s,]+\d{2,4})?$');
final _time = RegExp(r'^\d{1,2}[:.]\d{2}\s*[AP]\.?M\.?$', caseSensitive: false);

final _rowStart = [_credit, _credit, _programs, _dayNumber];
final _slot = [_weekday, _date, _time, _time];

({List<String> before, TableBlock table, List<String> after})? rebuildFlatTable(
  List<String> lines,
) {
  final header = [for (final line in lines) line.toLowerCase()];
  bool headerAt(int index, List<String> labels) =>
      index + labels.length <= lines.length &&
      labels.indexed.every((label) => header[index + label.$1] == label.$2);

  final from = Iterable<int>.generate(lines.length)
      .where(
        (index) => headerAt(index, const [..._rangeHeader, ..._slotHeader]),
      )
      .firstOrNull;
  if (from == null) return null;

  var next = from + _rangeHeader.length;
  var groups = 0;
  while (headerAt(next, _slotHeader)) {
    groups++;
    next += _slotHeader.length;
  }

  final top = from - groups - 2;
  if (top < 0 || header[top] != 'credits') return null;

  final pattern = [
    ..._rowStart,
    for (var group = 0; group < groups; group++) ..._slot,
  ];
  TableCellData cell(String text, {int colSpan = 1, int rowSpan = 1}) =>
      TableCellData([TextRun(text)], colSpan: colSpan, rowSpan: rowSpan);

  final rows = <List<TableCellData>>[
    [
      cell(lines[top], colSpan: 2),
      cell(lines[top + 1], colSpan: 2, rowSpan: 2),
      for (final label in lines.sublist(top + 2, from))
        cell(label, colSpan: _slotHeader.length),
    ],
    [for (final label in lines.sublist(from, next)) cell(label)],
  ];
  while (next + pattern.length <= lines.length &&
      pattern.indexed.every(
        (check) => check.$2.hasMatch(lines[next + check.$1]),
      )) {
    rows.add([
      for (final (index, check) in pattern.indexed)
        TableCellData([
          TextRun(lines[next + index], bold: check == _dayNumber),
        ]),
    ]);
    next += pattern.length;
  }

  final after = lines.sublist(next);
  final strayCells = after
      .take(pattern.length)
      .where(
        (line) =>
            pattern.any((check) => check != _programs && check.hasMatch(line)),
      )
      .length;
  if (rows.length == 2 || strayCells > 2) return null;

  return (
    before: lines.sublist(0, top),
    table: TableBlock(rows, headerRows: 2),
    after: after,
  );
}
