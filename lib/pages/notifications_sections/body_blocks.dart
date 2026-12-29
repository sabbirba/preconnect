class TextRun {
  const TextRun(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.link,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;
  final String? link;

  TextRun copyWith({String? text, bool? bold, String? link}) => TextRun(
    text ?? this.text,
    bold: bold ?? this.bold,
    italic: italic,
    underline: underline,
    strike: strike,
    link: link ?? this.link,
  );
}

class TableCellData {
  const TableCellData(this.runs, {this.colSpan = 1, this.rowSpan = 1});

  final List<TextRun> runs;
  final int colSpan;
  final int rowSpan;

  String get text => runs.map((run) => run.text).join();
}

sealed class BodyBlock {
  const BodyBlock();
}

class TextBlock extends BodyBlock {
  const TextBlock(
    this.runs, {
    this.heading = false,
    this.marker,
    this.indent = 0,
  });

  final List<TextRun> runs;
  final bool heading;
  final String? marker;
  final int indent;

  String get text => runs.map((run) => run.text).join();
}

class TableBlock extends BodyBlock {
  const TableBlock(this.rows, {this.headerRows = 0});

  final List<List<TableCellData>> rows;
  final int headerRows;
}

class ImageBlock extends BodyBlock {
  const ImageBlock(this.url, {this.link});

  final String url;
  final String? link;
}
