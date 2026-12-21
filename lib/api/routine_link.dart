import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:preconnect/api/api_config.dart';

class RoutineLink {
  const RoutineLink._(this.term, this.ids);
  final int term;
  final List<int> ids;
  static RoutineLink parse(String input) {
    final match = RegExp(
      r'^https://preconnect\.app/planner/#routine=(\d{5})((?:\.[1-9]\d{0,9}){1,10})$',
    ).firstMatch(input.trim());
    if (match == null) {
      throw const FormatException('Paste a PreConnect planner link.');
    }
    final ids = match[2]!.substring(1).split('.').map(int.parse).toList();
    if (ids.toSet().length != ids.length) {
      throw const FormatException('Repeated section.');
    }
    return RoutineLink._(int.parse(match[1]!), List.unmodifiable(ids));
  }

  Future<String> review() async {
    final response = await http
        .post(
          Uri.parse('${ApiConfig.realtimeApiBase}/v1/planner/validate_routine'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'term': term.toString(), 'selected': ids}),
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw StateError('Schedule unavailable');
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    if (result['valid'] != true || result['term'] != term.toString()) {
      throw const FormatException(
        'Check the semester, seats and conflicts in the web planner.',
      );
    }
    final rows = result['sections'] as List;
    if (rows.length != ids.length) {
      throw const FormatException('Incomplete routine.');
    }
    return [
      for (final s in rows)
        '${s['course']} – ${s['section']} · ${s['faculty']}\n${[for (final b in s['blocks']) "${b['kind']} · ${b['day']} ${b['start']}–${b['end']}"].join('\n')}',
    ].join('\n\n');
  }
}
