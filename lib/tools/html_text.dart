import 'package:html/dom.dart';
import 'package:html/parser.dart';

const Set<String> htmlBlockTags = <String>{
  'address',
  'article',
  'aside',
  'blockquote',
  'caption',
  'center',
  'dd',
  'details',
  'div',
  'dl',
  'dt',
  'fieldset',
  'figcaption',
  'figure',
  'footer',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'header',
  'hr',
  'legend',
  'li',
  'main',
  'nav',
  'ol',
  'p',
  'pre',
  'section',
  'table',
  'tr',
  'ul',
};

const Set<String> _inlineTags = <String>{
  'a',
  'abbr',
  'area',
  'audio',
  'b',
  'bdi',
  'bdo',
  'big',
  'body',
  'br',
  'button',
  'canvas',
  'cite',
  'code',
  'col',
  'colgroup',
  'data',
  'del',
  'dfn',
  'em',
  'embed',
  'font',
  'form',
  'head',
  'html',
  'i',
  'iframe',
  'img',
  'input',
  'ins',
  'kbd',
  'label',
  'link',
  'map',
  'mark',
  'meta',
  'meter',
  'nobr',
  'noscript',
  'object',
  'option',
  'output',
  'param',
  'path',
  'picture',
  'progress',
  'q',
  'rp',
  'rt',
  'ruby',
  's',
  'samp',
  'script',
  'select',
  'small',
  'source',
  'span',
  'strike',
  'strong',
  'style',
  'sub',
  'summary',
  'sup',
  'svg',
  'tbody',
  'td',
  'template',
  'textarea',
  'tfoot',
  'th',
  'thead',
  'time',
  'title',
  'tt',
  'u',
  'var',
  'video',
  'wbr',
};

const Set<String> hiddenHtmlTags = <String>{
  'noscript',
  'script',
  'style',
  'template',
  'title',
};

final _drupalStyleRegex = RegExp(
  r'<!--/\*-->\s*<!\[CDATA\[.*?<!\]\]>\*/',
  dotAll: true,
);
final _knownTag = '(?:${[...htmlBlockTags, ..._inlineTags].join('|')})';
final _literalAngleRegex = RegExp(
  '<(?!/?(?:$_knownTag|[a-z][\\w-]*:[\\w-]+)'
  r'''(?:\s(?:"[^"]*"|'[^']*'|[^<>"'])*)?/?>|!--|!\[|!doctype|\?xml)''',
  caseSensitive: false,
);
final _cutTagRegex = RegExp(
  '<$_knownTag\\s[^<>]*=[^<>]*\$',
  caseSensitive: false,
);
final _literalAmpersandRegex = RegExp(
  r'&(?!(?:#\d+|#x[\da-f]+|[a-z][a-z\d]*);|(?:nbsp|amp|quot)\b)',
  caseSensitive: false,
);
final starredText = RegExp(
  r'(?<![^\s(“‘])(\*{1,2})(?=[\p{L}\p{N}“‘])([^*\n]*[^*\s])\1'
  r'(?![^\s.,;:!?)”’।])',
  unicode: true,
);
final _spaceRegex = RegExp(r'\s+');

DocumentFragment parseHtmlText(String raw) => parseFragment(
  raw
      .replaceAll(_drupalStyleRegex, '')
      .replaceAll(_cutTagRegex, '')
      .replaceAll(_literalAmpersandRegex, '&amp;')
      .replaceAll(_literalAngleRegex, '&lt;'),
);

bool hasHtmlLayout(DocumentFragment fragment) => fragment
    .querySelectorAll('*')
    .any((e) => e.localName == 'br' || htmlBlockTags.contains(e.localName));

String htmlToPlainText(String raw) {
  final fragment = parseHtmlText(raw);
  final hasLayout = hasHtmlLayout(fragment);
  final output = StringBuffer();

  void visit(Node node) {
    if (node is Text) {
      output.write(
        hasLayout ? node.data.replaceAll(_spaceRegex, ' ') : node.data,
      );
      return;
    }
    if (node is! Element && node is! DocumentFragment) return;
    final tag = node is Element ? node.localName : null;
    if (hiddenHtmlTags.contains(tag)) return;
    final isBlock = htmlBlockTags.contains(tag);
    if (isBlock || tag == 'br') output.write('\n');
    if (tag == 'li') output.write('• ');
    node.nodes.forEach(visit);
    if (isBlock) output.write('\n');
    if (tag == 'td' || tag == 'th') output.write(' ');
  }

  visit(fragment);
  return output
      .toString()
      .replaceAllMapped(starredText, (match) => match[2]!)
      .split('\n')
      .map((line) => line.replaceAll(_spaceRegex, ' ').trim())
      .where((line) => line.isNotEmpty)
      .join('\n');
}

bool isUserWrittenNotification(Object? type) =>
    type == 'chat_message' || type == 'lost_found';
