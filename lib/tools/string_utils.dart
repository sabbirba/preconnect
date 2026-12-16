import 'package:intl/intl.dart';

String formatCredit(double value) {
  if (value % 1 == 0) return value.toStringAsFixed(0);
  return value.toStringAsFixed(1);
}

int compareNaturalText(String a, String b) {
  return _compareNatural(a.trim().toLowerCase(), b.trim().toLowerCase());
}

int _compareNatural(String a, String b) {
  int i = 0, j = 0;
  while (i < a.length && j < b.length) {
    final ca = a[i], cb = b[j];
    final da = ca.codeUnitAt(0), db = cb.codeUnitAt(0);
    final aIsDigit = da >= 48 && da <= 57;
    final bIsDigit = db >= 48 && db <= 57;
    if (aIsDigit && bIsDigit) {
      int numA = 0, numB = 0;
      while (i < a.length &&
          a[i].codeUnitAt(0) >= 48 &&
          a[i].codeUnitAt(0) <= 57) {
        numA = numA * 10 + (a[i].codeUnitAt(0) - 48);
        i++;
      }
      while (j < b.length &&
          b[j].codeUnitAt(0) >= 48 &&
          b[j].codeUnitAt(0) <= 57) {
        numB = numB * 10 + (b[j].codeUnitAt(0) - 48);
        j++;
      }
      if (numA != numB) return numA.compareTo(numB);
    } else {
      final cmp = ca.compareTo(cb);
      if (cmp != 0) return cmp;
      i++;
      j++;
    }
  }
  return a.length.compareTo(b.length);
}

class ExamSorting {
  static int typeRank(String type) {
    final normalized = type.trim().toLowerCase();
    if (normalized == 'midterm' || normalized == 'mid') return 0;
    if (normalized == 'final') return 1;
    return 2;
  }

  static int compareExamEntries(
    (String, DateTime?, String, String) a,
    (String, DateTime?, String, String) b,
  ) {
    final typeCmp = typeRank(a.$1).compareTo(typeRank(b.$1));
    if (typeCmp != 0) return typeCmp;
    final dateTimeCmp = _compareNullableDateTimesByDateThenTime(a.$2, b.$2);
    if (dateTimeCmp != 0) return dateTimeCmp;
    final courseCmp = compareNaturalText(a.$3, b.$3);
    if (courseCmp != 0) return courseCmp;
    return compareNaturalText(a.$4, b.$4);
  }

  static int _compareNullableDateTimesByDateThenTime(DateTime? a, DateTime? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;

    final dateCmp = DateTime(
      a.year,
      a.month,
      a.day,
    ).compareTo(DateTime(b.year, b.month, b.day));
    if (dateCmp != 0) return dateCmp;
    return a.compareTo(b);
  }
}

String roomForDay(String roomStr, String day) {
  final raw = roomStr.trim();
  if (raw.isEmpty) return '';
  if (!raw.contains(';') && !raw.contains(':')) {
    return raw;
  }

  final dayUpper = day.toUpperCase();
  final abbr = switch (dayUpper) {
    final s when s.startsWith('MON') => 'MON',
    final s when s.startsWith('TUE') => 'TUE',
    final s when s.startsWith('WED') => 'WED',
    final s when s.startsWith('THU') => 'THU',
    final s when s.startsWith('FRI') => 'FRI',
    final s when s.startsWith('SAT') => 'SAT',
    final s when s.startsWith('SUN') => 'SUN',
    _ => '',
  };

  if (abbr.isEmpty) return raw;

  final parts = raw.split(';');
  for (final part in parts) {
    final trimmedPart = part.trim();
    if (trimmedPart.toUpperCase().contains(abbr)) {
      final colonIndex = trimmedPart.lastIndexOf(':');
      if (colonIndex != -1) {
        return trimmedPart.substring(colonIndex + 1).trim();
      }
    }
  }

  return '';
}

String roomsForDays(String roomStr, Iterable<String> days) {
  final rooms = <String>[];
  for (final day in days) {
    final room = roomForDay(roomStr, day);
    if (room.isNotEmpty && !rooms.contains(room)) rooms.add(room);
  }
  return rooms.isEmpty ? roomStr.trim() : rooms.join(', ');
}

enum FileKind { pdf, postScript, jpeg, png }

FileKind? fileKindOf(List<int> bytes) {
  bool at(int offset, List<int> magic) =>
      bytes.length >= offset + magic.length &&
      Iterable<int>.generate(
        magic.length,
      ).every((i) => bytes[offset + i] == magic[i]);
  if (at(0, const [0x25, 0x21])) return FileKind.postScript;
  if (at(0, const [0xFF, 0xD8, 0xFF])) return FileKind.jpeg;
  if (at(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
    return FileKind.png;
  }
  bool within(String text, int from, int to) {
    for (var offset = from.clamp(0, to); offset + text.length <= to; offset++) {
      if (at(offset, text.codeUnits)) return true;
    }
    return false;
  }

  return within('%PDF-', 0, 1024) &&
          within('%%EOF', bytes.length - 1024, bytes.length)
      ? FileKind.pdf
      : null;
}

String formatFileSize(int bytes) {
  if (bytes <= 0) return '0 KB';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
  return '${(kb / 1024).toStringAsFixed(1)} MB';
}

String formatAmount(num amount) {
  return NumberFormat.decimalPattern('en_IN').format(amount.round());
}

String titleCaseWords(String value) {
  final cleaned = value
      .replaceAll(RegExp(r'[^a-z0-9]+', caseSensitive: false), ' ')
      .trim();
  if (cleaned.isEmpty) return '';
  return cleaned
      .split(RegExp(r'\s+'))
      .map((part) {
        if (part.isEmpty) return part;
        return part[0].toUpperCase() + part.substring(1).toLowerCase();
      })
      .join(' ');
}

const Set<String> _minorTitleWords = {
  'a',
  'an',
  'and',
  'as',
  'at',
  'but',
  'by',
  'for',
  'from',
  'in',
  'into',
  'nor',
  'of',
  'on',
  'or',
  'the',
  'to',
  'via',
  'with',
};

final RegExp _titleWord = RegExp(r"[A-Za-z][A-Za-z']*");
final RegExp _romanNumeral = RegExp(r'^[ivx]+$');

bool _isBracketAcronym(String text, Match match) {
  final token = match[0]!;
  return token.length <= 4 &&
      token == token.toUpperCase() &&
      match.start > 0 &&
      match.end < text.length &&
      text[match.start - 1] == '(' &&
      text[match.end] == ')';
}

String titleCaseText(String value) {
  var isFirst = true;
  final text = value.trim();
  return text.replaceAllMapped(_titleWord, (match) {
    final lower = match[0]!.toLowerCase();
    final first = isFirst;
    isFirst = false;
    if (_isBracketAcronym(text, match)) return match[0]!;
    if (_romanNumeral.hasMatch(lower)) return lower.toUpperCase();
    if (!first && _minorTitleWords.contains(lower)) return lower;
    return lower[0].toUpperCase() + lower.substring(1);
  });
}

final RegExp _displayToken = RegExp(r"[A-Za-z0-9']+");
final RegExp _hasDigit = RegExp(r'\d');
final RegExp _cappedMinorWord = RegExp(
  r'(?<= )(?:An|And|As|At|But|By|For|From|In|Into|Nor|Of|On|Or|The|To|Via|With)(?= )',
);

String displayTitle(String value) {
  final text = value.trim();
  if (text.isEmpty) return text;
  if (text != text.toUpperCase()) {
    return text.replaceAllMapped(_cappedMinorWord, (m) => m[0]!.toLowerCase());
  }
  if (text == text.toLowerCase()) return text;
  var isFirst = true;
  return text.replaceAllMapped(_displayToken, (match) {
    final token = match[0]!;
    final first = isFirst;
    isFirst = false;
    if (_hasDigit.hasMatch(token)) return token;
    if (_isBracketAcronym(text, match)) return token;
    final lower = token.toLowerCase();
    if (_romanNumeral.hasMatch(lower)) return token;
    if (!first && _minorTitleWords.contains(lower)) return lower;
    return lower[0].toUpperCase() + lower.substring(1);
  });
}

String dayHeading(int offset, String weekday) => switch (offset) {
  -1 => 'Yesterday was $weekday',
  0 => 'Today is $weekday',
  1 => 'Tomorrow is $weekday',
  _ => weekday,
};

final RegExp _errorPrefix = RegExp(
  r'^(?:\w*(?:Exception|Error)|Error|Bad state)(?: \([^)]*\))?:\s*',
);
final RegExp _connectionError = RegExp(
  'socket|host lookup|failed to fetch|clientexception|connection|timed? ?out',
  caseSensitive: false,
);

String errorText(Object? error) {
  var text = '${error ?? ''}'.trim();
  if (_connectionError.hasMatch(text)) {
    return 'Could not connect. Check your internet connection.';
  }
  while (_errorPrefix.hasMatch(text)) {
    text = text.replaceFirst(_errorPrefix, '');
  }
  if (text.isEmpty || text.length > 160 || text.contains(RegExp('[{<]|://'))) {
    return 'Something went wrong. Try again.';
  }
  return withFullStop(text);
}

List<dynamic>? jsonListOf(
  Object? decoded, [
  List<String> keys = const ['sections', 'courses', 'data'],
]) {
  if (decoded is List) return decoded;
  if (decoded is! Map) return null;
  for (final key in keys) {
    if (decoded[key] case final List<dynamic> list) return list;
  }
  return null;
}

String withFullStop(String text) =>
    RegExp(r'[\w)"”]$').hasMatch(text) ? '$text.' : text;

String countLabel(int count, String singular, [String? plural]) =>
    '${formatAmount(count)} ${count == 1 ? singular : plural ?? '${singular}s'}';

String creditLabel(num credit) =>
    '${formatCredit(credit.toDouble())} ${credit == 1 ? 'Credit' : 'Credits'}';

const List<String> _ordinalWords = [
  'First',
  'Second',
  'Third',
  'Fourth',
  'Fifth',
  'Sixth',
  'Seventh',
  'Eighth',
  'Ninth',
  'Tenth',
  'Eleventh',
  'Twelfth',
  'Thirteenth',
  'Fourteenth',
  'Fifteenth',
  'Sixteenth',
  'Seventeenth',
  'Eighteenth',
  'Nineteenth',
  'Twentieth',
];

String ordinalWord(int value) => value >= 1 && value <= _ordinalWords.length
    ? _ordinalWords[value - 1]
    : 'Higher';
