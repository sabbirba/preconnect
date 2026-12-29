import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/notifications_sections/body_blocks.dart';
import 'package:preconnect/pages/ui_kit.dart';

class BodyTable extends StatelessWidget {
  const BodyTable({super.key, required this.table, required this.spanFor});

  final TableBlock table;
  final InlineSpan Function(
    List<TextRun> runs,
    TextStyle style, {
    bool onPrimary,
  })
  spanFor;

  static const double _maxColumnWidth = 220;
  static const double _maxColumnShare = 0.52;
  static const EdgeInsets _padding = EdgeInsets.symmetric(
    horizontal: 10,
    vertical: 9,
  );

  @override
  Widget build(BuildContext context) {
    final border = AppPalette.borderFor(
      Theme.of(context).brightness == Brightness.dark,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final cells = _place(context);
        final columns = _columnWidths(cells, constraints.maxWidth);
        final rows = _rowHeights(cells, columns);
        final width = _sum(columns);
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14)),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const ClampingScrollPhysics(),
            child: SizedBox(
              width: width,
              height: _sum(rows),
              child: Stack(
                children: [
                  for (final cell in cells)
                    Positioned(
                      left: _sum(columns.take(cell.column)),
                      top: _sum(rows.take(cell.row)),
                      width: _sum(columns.getRange(cell.column, cell.right)),
                      height: _sum(rows.getRange(cell.row, cell.bottom)),
                      child: Container(
                        padding: _padding,
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          color: cell.row < table.headerRows
                              ? AppPalette.primary
                              : (cell.row - table.headerRows).isOdd
                              ? AppPalette.card(context)
                              : null,
                          border: Border(
                            bottom: cell.bottom == rows.length
                                ? BorderSide.none
                                : BorderSide(
                                    color: cell.row < table.headerRows
                                        ? Colors.white24
                                        : border,
                                  ),
                          ),
                        ),
                        child: Text.rich(cell.span),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static double _sum(Iterable<double> values) =>
      values.fold(0, (total, value) => total + value);

  List<_PlacedCell> _place(BuildContext context) {
    final defaults = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final taken = <(int, int)>{};
    final cells = <_PlacedCell>[];
    for (final (row, data) in table.rows.indexed) {
      var column = 0;
      for (final cell in data) {
        while (taken.contains((row, column))) {
          column++;
        }
        final bottom = math.min(row + cell.rowSpan, table.rows.length);
        final right = column + cell.colSpan;
        for (var r = row; r < bottom; r++) {
          for (var c = column; c < right; c++) {
            taken.add((r, c));
          }
        }
        final header = row < table.headerRows;
        final span = spanFor(
          cell.runs,
          defaults.merge(
            TextStyle(
              color: header ? Colors.white : AppPalette.textPrimary(context),
              fontSize: 13,
              height: 1.4,
              fontWeight: header ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          onPrimary: header,
        );
        cells.add(
          _PlacedCell(
            row,
            column,
            bottom,
            right,
            span,
            TextPainter(
              text: span,
              textDirection: direction,
              textScaler: scaler,
            ),
          ),
        );
        column = right;
      }
    }
    return cells;
  }

  static List<double> _columnWidths(List<_PlacedCell> cells, double available) {
    final widths = List<double>.filled(
      cells.fold(0, (count, cell) => math.max(count, cell.right)),
      0,
    );
    cells.toList()
      ..sort((a, b) => (a.right - a.column).compareTo(b.right - b.column))
      ..forEach((cell) {
        cell.painter.layout();
        final natural =
            math.min(
              cell.painter.width.ceilToDouble() + 1,
              math.min(_maxColumnWidth, available * _maxColumnShare),
            ) +
            _padding.horizontal;
        _grow(widths, cell.column, cell.right, natural);
      });
    _grow(widths, 0, widths.length, available);
    return widths;
  }

  static List<double> _rowHeights(
    List<_PlacedCell> cells,
    List<double> columns,
  ) {
    final heights = List<double>.filled(
      cells.fold(0, (count, cell) => math.max(count, cell.bottom)),
      0,
    );
    cells.toList()
      ..sort((a, b) => (a.bottom - a.row).compareTo(b.bottom - b.row))
      ..forEach((cell) {
        cell.painter.layout(
          maxWidth:
              _sum(columns.getRange(cell.column, cell.right)) -
              _padding.horizontal,
        );
        _grow(
          heights,
          cell.row,
          cell.bottom,
          cell.painter.height.ceilToDouble() + _padding.vertical + 1,
        );
        cell.painter.dispose();
      });
    return heights;
  }

  static void _grow(List<double> sizes, int start, int end, double target) {
    final missing = target - _sum(sizes.getRange(start, end));
    if (missing <= 0) return;
    final all = [for (var i = start; i < end; i++) i];
    final used = all.where((index) => sizes[index] > 0).toList();
    final shared = used.isEmpty ? all : used;
    for (final index in shared) {
      sizes[index] += missing / shared.length;
    }
  }
}

class _PlacedCell {
  const _PlacedCell(
    this.row,
    this.column,
    this.bottom,
    this.right,
    this.span,
    this.painter,
  );

  final int row;
  final int column;
  final int bottom;
  final int right;
  final InlineSpan span;
  final TextPainter painter;
}
