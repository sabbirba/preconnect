import 'package:html/dom.dart' as dom;
import 'package:preconnect/api/api_config.dart';
import 'package:preconnect/pages/notifications_sections/body_blocks.dart';
import 'package:preconnect/pages/notifications_sections/flat_table.dart';
import 'package:preconnect/tools/html_text.dart';
import 'package:preconnect/tools/url_utils.dart';

final _spaces = RegExp(r'\s+');
final _linkOrEmail = RegExp(
  r'''(?:https?://|www\.)[^\s<>"।]+|(?<![\w.+-])[\w.+-]+@[\w-]+(?:\.[\w-]+)+''',
  caseSensitive: false,
);
final _linkTail = RegExp(r'''[\]},;.!?'"”’]+$''');
final _notWord = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);
final _chevrons = RegExp(r'^[<>‹›❮❯]+$');
final _publishLabel = RegExp(r'^publish\s+date\s*:?$', caseSensitive: false);
final _publishDate = RegExp(
  r'^([a-z]+,\s*)?[a-z]{3,9}\s+\d{1,2}(st|nd|rd|th)?,?\s+\d{4}(\s*-\s*\d{1,2}:\d{2})?$',
  caseSensitive: false,
);
final _linksLabel = RegExp(
  r'^embedded\s+page\s+links\s*:?$',
  caseSensitive: false,
);
final _url = RegExp(r'^(https?://|www\.)\w\S*$', caseSensitive: false);
final _listItem = RegExp(
  r'^(?:•\s*|[-*]\s+|\*(?=[^*]+$)|(\d{1,2}[.)])\s+)(.*)$',
);
final _sentenceEnd = RegExp(r'[.!?:]$');
final _noSpaceBefore = RegExp(r'^[,.;:!?)\]’”]');
final _fontWeight = RegExp(r'font-weight:\s*(\w+)');
final _heavy = RegExp(r'^(bold|bolder|[6-9]00)$');
final _italicStyle = RegExp(r'font-style:\s*italic');
final _decoration = RegExp(r'text-decoration[\w-]*:([^;]*)');
final _listStyle = RegExp(r'(lower|upper)-(alpha|latin|roman)');
final _digits = RegExp(r'^\d+$');

const _linkSchemes = <String>{'http', 'https', 'mailto', 'tel'};
const _superscripts = '⁰¹²³⁴⁵⁶⁷⁸⁹';
const _subscripts = '₀₁₂₃₄₅₆₇₈₉';

String _comparable(String value) =>
    value.toLowerCase().replaceAll(_notWord, ' ').trim();

List<BodyBlock> parseNotificationBody(
  String raw, {
  String title = '',
  bool keepLines = false,
}) {
  final fragment = parseHtmlText(raw);
  final blocks = fragment.querySelector('*') == null
      ? _parsePlain(fragment.text ?? '', _comparable(title), keepLines)
      : (_HtmlReader(
          keepLines: !hasHtmlLayout(fragment),
        )..read(fragment)).finish();
  if (blocks.firstOrNull case final TextBlock first
      when title.isNotEmpty && _comparable(first.text) == _comparable(title)) {
    blocks.removeAt(0);
  }
  return blocks;
}

List<TextRun> _styledRuns(String text, [TextRun style = const TextRun('')]) {
  final runs = <TextRun>[];
  var start = 0;
  for (final match in starredText.allMatches(text)) {
    runs
      ..addAll(_linkify(text.substring(start, match.start), style))
      ..addAll(_linkify(match[2]!, style.copyWith(bold: true)));
    start = match.end;
  }
  return runs..addAll(_linkify(text.substring(start), style));
}

List<TextRun> _linkify(String text, TextRun style) {
  final runs = <TextRun>[];
  void add(String value, [String? link]) {
    if (value.isNotEmpty) runs.add(style.copyWith(text: value, link: link));
  }

  var start = 0;
  if (style.link == null) {
    for (final match in _linkOrEmail.allMatches(text)) {
      final value = _trimLink(match[0]!);
      final isUrl = _url.hasMatch(value);
      if (!isUrl && !value.contains('@')) continue;
      add(text.substring(start, match.start));
      add(value, isUrl ? value : 'mailto:$value');
      start = match.start + value.length;
    }
  }
  add(text.substring(start));
  return runs;
}

String _trimLink(String link) {
  final value = link.replaceFirst(_linkTail, '');
  return value.endsWith(')') &&
          ')'.allMatches(value).length > '('.allMatches(value).length
      ? _trimLink(value.substring(0, value.length - 1))
      : value;
}

class _HtmlReader {
  _HtmlReader({this.keepLines = false});

  final bool keepLines;
  final _blocks = <BodyBlock>[];
  final _runs = <TextRun>[];
  String? _marker;
  int _depth = 0;
  bool _heading = false;

  List<BodyBlock> finish() {
    _flush();
    return _blocks;
  }

  void _flush() {
    while (_runs.isNotEmpty) {
      final last = _runs.removeLast();
      final text = last.text.trimRight();
      if (text.isEmpty) continue;
      _runs.add(last.copyWith(text: text));
      break;
    }
    if (_runs.isEmpty) return;
    _blocks.add(
      TextBlock(
        List.of(_runs),
        heading: _heading,
        marker: _marker,
        indent: _depth,
      ),
    );
    _runs.clear();
    _marker = null;
  }

  void read(dom.Node parent, [TextRun style = const TextRun('')]) {
    for (final node in parent.nodes) {
      _node(node, style);
    }
  }

  void _node(dom.Node node, TextRun style) {
    if (node is dom.Element) {
      _element(node, style);
    } else if (node is dom.Text) {
      final lines = keepLines ? node.data.split('\n') : [node.data];
      for (final (index, line) in lines.indexed) {
        if (index > 0) _lineBreak();
        _text(line, style);
      }
    }
  }

  void _lineBreak() {
    if (_runs.isNotEmpty) _runs.add(const TextRun('\n'));
  }

  void _text(String data, TextRun style) {
    var text = data.replaceAll(_spaces, ' ');
    final previous = _runs.lastOrNull?.text;
    if (previous == null || previous.endsWith(' ') || previous.endsWith('\n')) {
      text = text.trimLeft();
    }
    if (text.isNotEmpty) _runs.addAll(_styledRuns(text, style));
  }

  void _element(dom.Element element, TextRun parentStyle) {
    final tag = element.localName ?? '';
    if (hiddenHtmlTags.contains(tag)) return;
    final style = _inherit(element, parentStyle);
    switch (tag) {
      case 'br':
        _lineBreak();
      case 'img':
        _image(element, style);
      case 'table':
        _flush();
        _table(element, style);
      case 'ul' || 'ol':
        _list(element, style);
      case 'sup' || 'sub' when _digits.hasMatch(element.text):
        final digits = tag == 'sup' ? _superscripts : _subscripts;
        _text(
          element.text.replaceAllMapped(
            RegExp(r'\d'),
            (match) => digits[int.parse(match[0]!)],
          ),
          style,
        );
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        _flush();
        _heading = true;
        read(element, style);
        _flush();
        _heading = false;
      case _ when htmlBlockTags.contains(tag):
        _flush();
        read(element, style);
        _flush();
      default:
        read(element, style);
    }
  }

  static TextRun _inherit(dom.Element element, TextRun style) {
    final tag = element.localName;
    final css = element.attributes['style']?.toLowerCase() ?? '';
    final weight = _fontWeight.firstMatch(css)?[1];
    final decoration = _decoration
        .allMatches(css)
        .map((match) => match[1])
        .join(' ');
    return TextRun(
      '',
      bold: weight == null
          ? style.bold || const {'b', 'strong', 'th'}.contains(tag)
          : _heavy.hasMatch(weight),
      italic:
          style.italic ||
          const {'i', 'em'}.contains(tag) ||
          _italicStyle.hasMatch(css),
      underline:
          style.underline ||
          const {'u', 'ins'}.contains(tag) ||
          decoration.contains('underline'),
      strike:
          style.strike ||
          const {'s', 'del', 'strike'}.contains(tag) ||
          decoration.contains('line-through'),
      link: tag == 'a' ? _resolveLink(element) ?? style.link : style.link,
    );
  }

  static String? _resolveLink(dom.Element element) {
    final href = element.attributes['href']?.trim() ?? '';
    if (href.isEmpty || href.startsWith('#')) return null;
    final uri = Uri.tryParse(href.startsWith('www.') ? 'https://$href' : href);
    if (uri == null) return null;
    final link = Uri.parse(ApiConfig.connectOrigin).resolveUri(uri);
    return _linkSchemes.contains(link.scheme) ? '$link' : null;
  }

  void _image(dom.Element element, TextRun style) {
    final src = element.attributes['src']?.trim() ?? '';
    final url = src.startsWith('data:image/')
        ? src
        : src.startsWith('cid:')
        ? null
        : normalizeImageUrl(src);
    if (url == null) {
      _text(element.attributes['alt'] ?? '', style);
      return;
    }
    _flush();
    _blocks.add(ImageBlock(url, link: style.link));
  }

  void _list(dom.Element list, TextRun style) {
    _flush();
    _depth++;
    final step = list.attributes.containsKey('reversed') ? -1 : 1;
    var number =
        int.tryParse(list.attributes['start'] ?? '') ??
        (step == 1
            ? 1
            : list.children.where((item) => item.localName == 'li').length);
    for (final item in list.nodes) {
      if (item is dom.Element && item.localName == 'li') {
        number = int.tryParse(item.attributes['value'] ?? '') ?? number;
        _marker = list.localName == 'ol' ? '${_number(list, number)}.' : '•';
        number += step;
        read(item, _inherit(item, style));
      } else {
        _node(item, style);
      }
      _flush();
      _marker = null;
    }
    _depth--;
  }

  static String _number(dom.Element list, int number) {
    final css = _listStyle.firstMatch(
      list.attributes['style']?.toLowerCase() ?? '',
    );
    final type = css == null
        ? list.attributes['type']
        : switch ((css[1], css[2])) {
            ('lower', 'roman') => 'i',
            ('upper', 'roman') => 'I',
            ('lower', _) => 'a',
            _ => 'A',
          };
    final text = switch (type?.toLowerCase()) {
      'a' when number > 0 && number <= 26 => String.fromCharCode(96 + number),
      'i' when number > 0 && number < 40 =>
        'x' * (number ~/ 10) +
            const [
              '',
              'i',
              'ii',
              'iii',
              'iv',
              'v',
              'vi',
              'vii',
              'viii',
              'ix',
            ][number % 10],
      _ => '$number',
    };
    return type == 'A' || type == 'I' ? text.toUpperCase() : text;
  }

  void _table(dom.Element table, TextRun style) {
    for (final caption in table.children.where(
      (child) => child.localName == 'caption',
    )) {
      _element(caption, style);
    }
    final rows = _rowsOf(table);
    if (rows.every((row) => row.children.length <= 1)) {
      for (final cell in rows.expand((row) => row.children)) {
        read(cell, _inherit(cell, style));
        _flush();
      }
      return;
    }
    final images = <ImageBlock>[];
    final headerRows = rows
        .takeWhile(
          (row) =>
              row.parent?.localName == 'thead' ||
              row.children.isNotEmpty &&
                  row.children.every((cell) => cell.localName == 'th'),
        )
        .length;
    _blocks
      ..add(
        TableBlock([
          for (final row in rows)
            [for (final cell in row.children) _cell(cell, style, images)],
        ], headerRows: headerRows),
      )
      ..addAll(images);
  }

  static List<dom.Element> _rowsOf(dom.Element table) => [
    for (final child in table.children)
      if (child.localName == 'tr')
        child
      else
        ...child.children.where((row) => row.localName == 'tr'),
  ];

  static TableCellData _cell(
    dom.Element cell,
    TextRun style,
    List<ImageBlock> images,
  ) {
    final reader = _HtmlReader()..read(cell, _inherit(cell, style));
    final runs = <TextRun>[];
    void separate(String separator) {
      if (runs.isNotEmpty) runs.add(TextRun(separator));
    }

    for (final block in reader.finish()) {
      switch (block) {
        case TextBlock(:final marker, runs: final blockRuns):
          separate('\n');
          if (marker != null) runs.add(TextRun('$marker '));
          runs.addAll(blockRuns);
        case TableBlock(:final rows):
          for (final row in rows) {
            for (final (index, inner) in row.indexed) {
              separate(index == 0 ? '\n' : ' • ');
              runs.addAll(inner.runs);
            }
          }
        case ImageBlock():
          images.add(block);
      }
    }
    int span(String name) =>
        (int.tryParse(cell.attributes[name] ?? '') ?? 1).clamp(0, 100);
    final rowSpan = span('rowspan');
    return TableCellData(
      runs,
      colSpan: span('colspan').clamp(1, 100),
      rowSpan: rowSpan == 0 ? 100 : rowSpan,
    );
  }
}

List<BodyBlock> _parsePlain(String source, String heading, bool keepLines) {
  final lines = <String>[];
  final links = <String>[];
  var titleSeen = heading.isEmpty;
  var afterPublishLabel = false;
  var inLinks = false;
  for (final rawLine in source.split('\n')) {
    final line = rawLine.replaceAll(_spaces, ' ').trim();
    if (line.isEmpty) {
      lines.add('');
      continue;
    }
    if (_chevrons.hasMatch(line)) continue;
    if (!titleSeen) {
      titleSeen = true;
      if (_comparable(line) == heading) continue;
    }
    if (_publishLabel.hasMatch(line)) {
      afterPublishLabel = true;
      continue;
    }
    if (afterPublishLabel) {
      afterPublishLabel = false;
      if (_publishDate.hasMatch(line)) continue;
    }
    if (_linksLabel.hasMatch(line)) {
      inLinks = true;
      continue;
    }
    if (inLinks && _url.hasMatch(line)) {
      links.add(line);
      continue;
    }
    inLinks = false;
    lines.add(line);
  }

  final blocks = <BodyBlock>[];
  var rest = lines;
  while (true) {
    final flat = rebuildFlatTable([
      for (final line in rest)
        if (line.isNotEmpty) line,
    ]);
    if (flat == null) break;
    blocks
      ..addAll(_paragraphs(_take(rest, flat.before.length), links, keepLines))
      ..add(flat.table);
    rest = _take(rest.reversed, flat.after.length).reversed.toList();
  }
  return [
    ...blocks,
    ..._paragraphs(rest, links, keepLines),
    if (links.isNotEmpty) const TextBlock([TextRun('Links')], heading: true),
    for (final link in links)
      TextBlock(
        [TextRun(_linkLabel(link), link: link)],
        marker: '•',
        indent: 1,
      ),
  ];
}

List<String> _take(Iterable<String> lines, int count) {
  var left = count;
  return lines.takeWhile((line) => line.isEmpty || left-- > 0).toList();
}

List<TextBlock> _paragraphs(
  List<String> lines,
  List<String> links,
  bool keepLines,
) {
  final blocks = <TextBlock>[];
  var text = '';
  String? marker;
  String? lastFile;

  bool names(String line, String link) {
    final name = _comparable(line);
    return name.length >= 5 && _comparable(_linkLabel(link)).startsWith(name);
  }

  String? takeLink() {
    final isPdf = _comparable(text) == 'pdf';
    if (isPdf && lastFile != null) return lastFile;
    final link = links
        .where(
          (link) => isPdf
              ? _isPdf(link) && !lines.any((line) => names(line, link))
              : names(text, link),
        )
        .firstOrNull;
    links.remove(link);
    return link;
  }

  void flush() {
    if (text.isEmpty) return;
    final link = takeLink();
    lastFile = link != null && _isPdf(link) ? link : null;
    blocks.add(
      TextBlock(
        link == null ? _styledRuns(text) : [TextRun(text, link: link)],
        marker: marker,
        indent: marker == null ? 0 : 1,
      ),
    );
    text = '';
    marker = null;
  }

  for (final line in lines) {
    final item = _listItem.firstMatch(line);
    if (line.isEmpty ||
        item != null ||
        !keepLines && _sentenceEnd.hasMatch(text)) {
      flush();
    }
    if (item != null) {
      marker = item[1] ?? '•';
      text = item[2]!;
    } else if (text.isEmpty) {
      text = line;
    } else if (keepLines) {
      text += '\n$line';
    } else {
      text += _noSpaceBefore.hasMatch(line) ? line : ' $line';
    }
  }
  flush();
  return blocks;
}

bool _isPdf(String link) => _linkLabel(link).toLowerCase().endsWith('.pdf');

String _linkLabel(String link) {
  try {
    final uri = Uri.parse(link);
    final file = uri.pathSegments.lastOrNull ?? '';
    return file.contains('.') ? file : '${uri.host}${uri.path}';
  } on FormatException {
    return link;
  }
}
