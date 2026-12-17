import 'dart:math' as math;
import 'dart:ui';

import 'package:preconnect/api/github_json.dart';

List<Offset> _points(List<dynamic> values) => [
  for (var i = 0; i < values.length; i += 2)
    Offset((values[i] as num).toDouble(), (values[i + 1] as num).toDouble()),
];

Path _shape(List<dynamic> area) {
  final points = _points(area);
  return points.length == 2
      ? (Path()..addRect(Rect.fromPoints(points.first, points.last)))
      : (Path()..addPolygon(points, true));
}

class CampusRoom {
  CampusRoom.fromJson(Map<dynamic, dynamic> json)
    : type = json['type'] as String,
      name = json['name'] as String? ?? '',
      code = json['code'] as String? ?? '',
      _label = json['label'] as String?,
      _at = json['at'] as List<dynamic>? ?? const [],
      doors = _points(json['doors'] as List<dynamic>? ?? const []),
      shape = _shape(json['area'] as List<dynamic>);

  final String type;
  final String name;
  final String code;
  final String? _label;
  final List<dynamic> _at;
  final List<Offset> doors;
  final Path shape;
  late final Rect bounds = shape.getBounds();

  String get title => code.isEmpty ? name : code;
  String get number => code.isEmpty ? '' : code.substring(0, 6);
  String get block => code.isEmpty ? '' : code[2];
  String get label => _label ?? (code.isEmpty ? name : code.substring(2));
  bool get hasLabel => _at.isNotEmpty;
  bool get isTurned => _at.length > 3;
  String? get gender => switch (name.split(RegExp("[' ]")).first) {
    'Male' when !name.startsWith('Male and') => 'male',
    'Boys' => 'male',
    'Female' || 'Girls' => 'female',
    _ => null,
  };
  double get labelSize => (_at[2] as num).toDouble();
  Offset get labelCenter =>
      Offset((_at[0] as num).toDouble(), (_at[1] as num).toDouble());
  bool get isWalkway =>
      const {'social', 'lobby', 'info', 'park', 'food'}.contains(type);
  bool get isSouthLobby => type == 'lobby' && name.startsWith('South');
  bool get isPlace =>
      name.isNotEmpty && !const {'void', 'social', 'pillar'}.contains(type);

  bool matches(String query) =>
      '$code$name'.toLowerCase().replaceAll(_gaps, '').contains(query);

  static final RegExp _gaps = RegExp(r'[\s-]');

  static String searchKey(String query) =>
      query.toLowerCase().replaceAll(_gaps, '');
}

typedef FloorRoute = ({
  String start,
  bool fromLift,
  List<Offset> points,
  int metres,
});

typedef RouteStep = ({int turn, int metres});

class CampusFloor {
  CampusFloor.fromJson(Map<dynamic, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      rooms = [
        for (final room in json['rooms'] as List<dynamic>)
          CampusRoom.fromJson(room as Map),
      ],
      plate = Path() {
    for (final part in json['plate'] as List<dynamic>) {
      plate.addPath(_shape(part as List<dynamic>), Offset.zero);
    }
  }

  static final GithubJson<List<CampusFloor>> source = GithubJson(
    'campus_floors.json',
    (json) => [
      for (final floor in json as List<dynamic>)
        CampusFloor.fromJson(floor as Map),
    ],
  );

  static const double _step = 9;
  static const double _metresPerUnit = 9 / 95.4;
  static const double _liftLatitude = 23.773144;
  static const double _liftLongitude = 90.424744;
  static const double _turn = 2.96;
  static const double _metresPerDegree = 111000;

  final String id;
  final String name;
  final Path plate;
  final List<CampusRoom> rooms;
  late final Rect bounds = rooms.fold(
    plate.getBounds(),
    (area, room) => area.expandToInclude(room.bounds),
  );

  bool get hasSouthLobby => rooms.any((room) => room.isSouthLobby);

  CampusRoom liftLobby({required bool isSouth}) => rooms.firstWhere(
    (room) => room.type == 'lobby' && room.isSouthLobby == isSouth,
  );

  Rect signAreaOf(CampusRoom room) {
    final area = room.bounds;
    if (room.gender == null) return area;
    final inner = rooms
        .where((other) => other.type == 'accessible')
        .map((other) => other.bounds)
        .where(area.overlaps)
        .firstOrNull;
    if (inner == null) return area;
    return inner.top - area.top > area.bottom - inner.bottom
        ? Rect.fromLTRB(area.left, area.top, area.right, inner.top)
        : Rect.fromLTRB(area.left, inner.bottom, area.right, area.bottom);
  }

  CampusRoom? placeAt(Offset point) {
    final room = rooms.reversed
        .where((room) => room.type != 'pillar' && room.shape.contains(point))
        .firstOrNull;
    return room?.isPlace ?? false ? room : null;
  }

  static double unitsOf(double metres) => metres / _metresPerUnit;

  static double angleOf(double heading) => (heading - _turn) * math.pi / 180;

  Offset? pointAt(double latitude, double longitude) {
    final lift = rooms.where((room) => room.name == 'Lift PL1').firstOrNull;
    if (lift == null) return null;
    final north = (latitude - _liftLatitude) * _metresPerDegree;
    final east =
        (longitude - _liftLongitude) *
        _metresPerDegree *
        math.cos(_liftLatitude * math.pi / 180);
    final turn = _turn * math.pi / 180;
    return lift.bounds.center +
        Offset(
              east * math.cos(turn) - north * math.sin(turn),
              -(east * math.sin(turn) + north * math.cos(turn)),
            ) /
            _metresPerUnit;
  }

  static List<RouteStep> stepsOf(FloorRoute route) {
    final legs = <Offset>[];
    for (var i = 1; i < route.points.length; i++) {
      final move = route.points[i] - route.points[i - 1];
      final leg = move.dx.abs() > move.dy.abs()
          ? Offset(move.dx, 0)
          : Offset(0, move.dy);
      if (leg.distance < 1) continue;
      final last = legs.lastOrNull;
      if (last != null && last.direction == leg.direction) {
        legs.last = last + leg;
      } else {
        legs.add(leg);
      }
    }
    final door = legs.last;
    legs.removeWhere(
      (leg) => leg.distance * _metresPerUnit < 1.5 && !identical(leg, door),
    );
    final steps = <RouteStep>[];
    for (final (index, leg) in legs.indexed) {
      final metres = math.max(1, (leg.distance * _metresPerUnit).round());
      final before = index == 0 ? leg : legs[index - 1];
      final cross = before.dx * leg.dy - before.dy * leg.dx;
      if (index > 0 && cross == 0) {
        steps.last = (
          turn: steps.last.turn,
          metres: steps.last.metres + metres,
        );
      } else {
        steps.add((turn: cross.sign.toInt(), metres: metres));
      }
    }
    return steps;
  }

  FloorRoute? routeTo(CampusRoom room, {Offset? at, bool northOnly = false}) {
    final goals = room.type == 'lobby' && at != null
        ? [room.bounds.center]
        : room.doors;
    if (goals.isEmpty) return null;
    final area = plate.getBounds().inflate(_step);
    final columns = (area.width / _step).ceil() + 1;
    final rows = (area.height / _step).ceil() + 1;
    Offset pointOf(int cell) =>
        area.topLeft +
        Offset((cell % columns) * _step, (cell ~/ columns) * _step);
    int cellAt(Offset point) =>
        (point.dy - area.top) ~/ _step * columns +
        (point.dx - area.left) ~/ _step;
    final open = List.generate(
      columns * rows,
      (cell) => plate.contains(pointOf(cell)),
    );
    for (final other in rooms) {
      if (other.type == 'pillar') continue;
      final first = cellAt(other.bounds.topLeft);
      final last = cellAt(other.bounds.bottomRight);
      for (var cell = first; cell <= last; cell++) {
        if (cell % columns < first % columns) continue;
        if (cell % columns > last % columns) continue;
        if (other.shape.contains(pointOf(cell))) open[cell] = other.isWalkway;
      }
    }
    final moves = [1, -1, columns, -columns];
    final around = [
      ...moves,
      columns + 1,
      columns - 1,
      1 - columns,
      -columns - 1,
    ];
    final lobbies = rooms.where(
      (room) => room.type == 'lobby' && !(northOnly && room.isSouthLobby),
    );
    final connected = {
      for (final lobby in rooms.where((room) => room.type == 'lobby'))
        cellAt(lobby.bounds.center),
    };
    final ahead = at == null ? const <int>[] : connected.toList();
    while (ahead.isNotEmpty) {
      final cell = ahead.removeLast();
      for (final move in moves) {
        if (open[cell + move] && connected.add(cell + move)) {
          ahead.add(cell + move);
        }
      }
    }
    final nearest = at == null
        ? null
        : connected.reduce(
            (a, b) => (pointOf(a) - at).distance <= (pointOf(b) - at).distance
                ? a
                : b,
          );
    final starts = nearest == null
        ? [for (final lobby in lobbies) cellAt(lobby.bounds.center)]
        : [nearest];
    final waves = <List<(int, int)>>[
      [
        for (final cell in starts)
          for (var way = 0; way < 4; way++) (cell * 4 + way, -1),
      ],
    ];
    final previous = <int, int>{};
    for (var cost = 0; cost < waves.length; cost++) {
      for (final (state, before) in waves[cost]) {
        if (previous.containsKey(state)) continue;
        previous[state] = before;
        final cell = state ~/ 4;
        final door = goals
            .where((door) => (door - pointOf(cell)).distance < _step * 2)
            .firstOrNull;
        if (door != null) {
          final points = <Offset>[door, Offset(pointOf(cell).dx, door.dy)];
          for (var step = state; step != -1; step = previous[step]!) {
            points.add(pointOf(step ~/ 4));
          }
          final metres = points.length * _step * _metresPerUnit;
          return (
            start: at != null
                ? 'you'
                : lobbies
                      .firstWhere((lobby) => lobby.bounds.contains(points.last))
                      .name,
            fromLift: at == null,
            metres: (metres / 5).ceil() * 5,
            points: points.reversed.toList(),
          );
        }
        for (final (way, move) in moves.indexed) {
          final next = cell + move;
          if (!open[next]) continue;
          final tight = around.any((side) => !open[next + side]);
          final price = cost + (tight ? 3 : 1) + (way == state % 4 ? 0 : 8);
          while (waves.length <= price) {
            waves.add([]);
          }
          waves[price].add((next * 4 + way, state));
        }
      }
    }
    return null;
  }
}
