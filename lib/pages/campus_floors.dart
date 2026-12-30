import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:gap/gap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/model/campus_floor.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/tools/live_position.dart';
import 'package:preconnect/tools/drafts.dart';
import 'package:preconnect/tools/last_screen.dart';

const bool campusFloorsEnabled = false;

final RegExp _roomCode = RegExp(r'\b(0[7-9]|1[0-2])[A-H]-\d\d[A-Z]\b');

VoidCallback? roomMapAction(BuildContext context, String? room) {
  if (!campusFloorsEnabled) return null;
  final code = _roomCode.stringMatch(room ?? '');
  return code == null ? null : () => openCampusFloors(context, room: code);
}

AppMenuItem? roomMapItem(BuildContext context, String? room) =>
    switch (roomMapAction(context, room)) {
      final open? => AppMenuItem(
        label: 'Show on Map',
        icon: Icons.location_on_rounded,
        onSelected: open,
      ),
      null => null,
    };

void openCampusFloors(BuildContext context, {String? room}) {
  final navigator = Navigator.of(context)
    ..popUntil((route) => route is! PopupRoute);
  unawaited(
    LastScreen.open<void>(
      navigator.context,
      room == null ? 'map' : 'map:$room',
      CampusFloorsPage(room: room),
    ),
  );
}

enum _MapFilter {
  all('All'),
  rooms('Rooms', {'class'}),
  labs('Labs', {'lab'}),
  theaters('Theaters and Halls', {'theater', 'hall'}),
  offices('Offices', {'office'}),
  library('Library', {'library'}),
  prayer('Prayer Rooms', {'prayer'}),
  food('Food and Shops', {'food', 'shop'}),
  medical('Medical Centre', {'medical'}),
  lounges('Lounges', {'lounge'}),
  male('Male Washrooms', {'male', 'toilet'}),
  female('Female Washrooms', {'female', 'toilet'}),
  accessible('Accessible Washrooms', {'accessible'}),
  lifts('Lifts and Stairs', {'lift', 'escalator', 'stair', 'open'}),
  parking('Parking', {'park', 'ramp'}),
  entrances('Entrances', {'entrance', 'info'});

  const _MapFilter(this.label, [this.types = const {}]);

  final String label;
  final Set<String> types;

  bool shows(CampusRoom room) => types.isEmpty || types.contains(room.type);
}

class CampusFloorsPage extends StatefulWidget {
  const CampusFloorsPage({super.key, this.room});

  final String? room;

  @override
  State<CampusFloorsPage> createState() => _CampusFloorsPageState();
}

class _CampusFloorsPageState extends State<CampusFloorsPage> {
  final TextEditingController _search = TextEditingController();
  final TransformationController _view = TransformationController();
  Size? _framedSize;
  List<CampusFloor> _floors = const [];
  CampusFloor? _floor;
  CampusFloor? _goal;
  CampusFloor? _here;
  CampusRoom? _room;
  CampusRoom? _lift;
  FloorRoute? _route;
  FloorRoute? _next;
  _MapFilter _filter =
      Drafts.instance.choice('map.filter', _MapFilter.values) ?? _MapFilter.all;
  StreamSubscription<LivePosition>? _watch;
  final ValueNotifier<LivePosition?> _live = ValueNotifier(null);
  bool _follows = false;
  Offset? _routedFrom;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    unawaited(_load());
  }

  @override
  void dispose() {
    _search.dispose();
    _view.dispose();
    unawaited(_watch?.cancel());
    _live.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await CampusFloor.source.loadBundled();
    unawaited(CampusFloor.source.refresh());
    if (!mounted) return;
    _floors = CampusFloor.source.latest ?? CampusFloor.source.bundled!;
    final code = widget.room;
    final floor = _floors.firstWhere(
      (floor) =>
          floor.id ==
          (code == null
              ? Drafts.instance.read('map.floor')
              : '${int.parse(code.substring(0, 2))}'),
      orElse: () => _floors.firstWhere(
        (floor) => floor.id == 'G',
        orElse: () => _floors.first,
      ),
    );
    _show(
      floor,
      code == null
          ? null
          : floor.rooms
                .where((room) => room.number == code.substring(0, 6))
                .firstOrNull,
    );
  }

  void _show(CampusFloor floor, [CampusRoom? room]) {
    if (widget.room == null) Drafts.instance.write('map.floor', floor.id);
    setState(() {
      _goal = floor;
      _room = room;
      _plan();
      _framedSize = null;
      _search.clear();
    });
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _plan() {
    final goal = _goal!;
    final room = _room;
    final here = _here;
    _floor = goal;
    _lift = null;
    _next = null;
    _routedFrom = null;
    _route = null;
    if (room == null) return;
    if (here == null || here == goal) {
      _route = _routeTo(goal, room);
      return;
    }
    final next = goal.routeTo(
      room,
      northOnly: !here.hasSouthLobby || !goal.hasSouthLobby,
    );
    final lift = here.liftLobby(
      isSouth: next?.start.startsWith('South') ?? false,
    );
    _floor = here;
    _lift = lift;
    _next = next;
    _route = _routeTo(here, lift);
  }

  double get _cardSpace => switch ((_room, _lift)) {
    (null, _) => 0,
    (_, null) => 136,
    _ => 206,
  };

  void _frame(Size size, double bottom) {
    if (!mounted) return;
    final target = switch ((_lift ?? _room, _route)) {
      (final room?, final route?) => route.points.fold(
        room.bounds,
        (area, point) =>
            area.expandToInclude(Rect.fromCircle(center: point, radius: 30)),
      ),
      (final room?, null) => room.bounds,
      _ => _floor!.bounds,
    };
    final free = Rect.fromLTRB(
      14,
      14,
      size.width - 66,
      size.height - bottom - _cardSpace,
    );
    final scale = math.min(
      math.min(free.width / target.width, free.height / target.height),
      0.7,
    );
    final corner = free.center - target.center * scale;
    _view.value = Matrix4.identity()
      ..translateByDouble(corner.dx, corner.dy, 0, 1)
      ..scaleByDouble(scale, scale, scale, 1);
    if (_follows) _turnMap();
  }

  Offset? _livePoint() => switch ((_here, _live.value)) {
    (
      final here?,
      (:final latitude?, :final longitude?, accuracy: _, heading: _),
    ) =>
      switch (here.pointAt(latitude, longitude)) {
        final point?
            when here.bounds.inflate(CampusFloor.unitsOf(60)).contains(point) =>
          point,
        _ => null,
      },
    _ => null,
  };

  FloorRoute? _routeTo(CampusFloor floor, CampusRoom room) {
    final isAccurate = (_live.value?.accuracy ?? 99) <= 12;
    _routedFrom = isAccurate && floor == _here ? _livePoint() : null;
    return floor.routeTo(room, at: _routedFrom);
  }

  Future<void> _toggleLive() async {
    final watch = _watch;
    if (watch == null) {
      final here = await _askFloor();
      if (here == null || !mounted) return;
      _watch = LivePositionSource.watch().listen(_onPosition);
      return _arrive(here);
    }
    if (!_follows) {
      if (_floor != _here) _show(_here!);
      setState(() => _follows = true);
      return _turnMap();
    }
    setState(() {
      _follows = false;
      _watch = null;
      _here = null;
      _live.value = null;
      _framedSize = null;
      _plan();
    });
    await watch.cancel();
  }

  Future<CampusFloor?> _askFloor() => showAppBottomSheet<CampusFloor>(
    context,
    title: 'Which Floor Are You On?',
    draggable: false,
    fitContent: true,
    builder: (sheetContext, textPrimary, _) => GridView.count(
      padding: const EdgeInsets.only(top: 6),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 4,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.6,
      children: [
        for (final floor in _floors)
          Semantics(
            button: true,
            label: floor.name,
            excludeSemantics: true,
            child: Material(
              key: ValueKey('here-${floor.id}'),
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(kControlRadius),
                onTap: () => Navigator.of(sheetContext).pop(floor),
                child: Ink(
                  decoration: AppGlass.decorate(
                    sheetContext,
                    BoxDecoration(
                      color: AppPalette.card(sheetContext),
                      borderRadius: BorderRadius.circular(kControlRadius),
                      border: Border.all(
                        color: textPrimary.withValues(alpha: 0.18),
                      ),
                    ),
                  ),
                  child: Center(
                    child: Text(
                      floor.id,
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  void _arrive(CampusFloor here) {
    final shown = _floor;
    setState(() {
      _here = here;
      _follows = true;
      if (_room == null) _goal = here;
      _plan();
      if (_room != null || _floor != shown) _framedSize = null;
    });
  }

  void _onPosition(LivePosition position) {
    final isFirst = _live.value?.latitude == null && position.latitude != null;
    _live.value = position;
    final point = _livePoint();
    if (isFirst && point == null) {
      showAppBanner('You are not on campus right now.');
    }
    final from = _routedFrom;
    if (_room != null &&
        point != null &&
        position.accuracy <= 12 &&
        (from == null || (from - point).distance > CampusFloor.unitsOf(4))) {
      setState(_plan);
    }
    if (_follows) _turnMap();
  }

  void _turnMap() {
    final size = _framedSize;
    if (size == null) return;
    final middle = Offset((size.width - 52) / 2, size.height * 0.5);
    final focus =
        (_floor == _here ? _livePoint() : null) ?? _view.toScene(middle);
    final scale = _view.value.getMaxScaleOnAxis();
    final heading = _live.value?.heading;
    _view.value = Matrix4.identity()
      ..translateByDouble(middle.dx, middle.dy, 0, 1)
      ..rotateZ(heading == null ? 0 : -CampusFloor.angleOf(heading))
      ..scaleByDouble(scale, scale, scale, 1)
      ..translateByDouble(-focus.dx, -focus.dy, 0, 1);
  }

  void _setFilter(_MapFilter filter) {
    _filter = filter;
    Drafts.instance.write('map.filter', filter.name);
    _show(
      [_floor!, ..._floors].firstWhere(
        (floor) => floor.rooms.any(filter.shows),
        orElse: () => _floor!,
      ),
    );
  }

  String _detail(CampusRoom room, [CampusFloor? floor]) => [
    if (room.code.isNotEmpty) room.name,
    ?floor?.name,
    if (room.block.isNotEmpty) 'Block ${room.block}',
  ].join(' • ');

  @override
  Widget build(BuildContext context) {
    final floor = _floor;
    final query = CampusRoom.searchKey(_search.text);
    return AppPageScaffold(
      title: 'Campus Map',
      subtitle: floor?.name ?? '',
      actions: [
        if (floor != null)
          AppSelectDropdownChip<_MapFilter>(
            title: 'Choose Filter',
            label: _filter.label,
            selectedValue: _filter,
            options: [
              for (final filter in _MapFilter.values)
                AppSelectOption<_MapFilter>(value: filter, label: filter.label),
            ],
            onSelected: _setFilter,
          ),
      ],
      body: floor == null
          ? const Center(child: AppLoading())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                  child: AppSearchField(
                    controller: _search,
                    query: _search.text,
                  ),
                ),
                if (query.isEmpty)
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final size = constraints.biggest;
                        if (size != _framedSize) {
                          _framedSize = size;
                          final bottom = AppGlass.sheetBottom(context);
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => _frame(size, bottom),
                          );
                        }
                        return _map(context, floor);
                      },
                    ),
                  )
                else
                  Expanded(child: _results(query)),
              ],
            ),
    );
  }

  Widget _results(String query) {
    final found = [
      for (final floor in _floors)
        for (final room in floor.rooms)
          if (room.isPlace && room.matches(query)) (floor, room),
    ];
    if (found.isEmpty) {
      return AppEmptyState(
        icon: Icons.location_on_rounded,
        message: 'No matching rooms found for "${_search.text.trim()}".',
      );
    }
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(14, 0, 14, AppGlass.sheetBottom(context)),
      itemCount: found.length,
      itemBuilder: (context, index) {
        final (floor, room) = found[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => _show(floor, room),
            child: AppCard(child: _title(room, _detail(room, floor))),
          ),
        );
      },
    );
  }

  Widget _title(CampusRoom room, String detail) => Text.rich(
    TextSpan(
      text: room.title,
      children: [
        TextSpan(
          text: '  $detail',
          style: TextStyle(
            color: AppPalette.textSecondary(context),
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    ),
    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
  );

  Widget _steps(FloorRoute route) => Wrap(
    spacing: 10,
    children: [
      for (final step in CampusFloor.stepsOf(route))
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              const [
                Icons.turn_left_rounded,
                Icons.straight_rounded,
                Icons.turn_right_rounded,
              ][step.turn + 1],
              size: 18,
              color: AppPalette.warning,
            ),
            const Gap(2),
            Text(
              '${step.metres} m',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ],
        ),
    ],
  );

  Widget _map(BuildContext context, CampusFloor floor) {
    final room = _room;
    final route = _route;
    final bottom = AppGlass.sheetBottom(context);
    final extent = floor.bounds.bottomRight;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hasBlocks = floor.rooms.any((room) => room.block.isNotEmpty);
    return Stack(
      children: [
        Positioned.fill(
          child: InteractiveViewer(
            transformationController: _view,
            constrained: false,
            boundaryMargin: const EdgeInsets.all(double.infinity),
            onInteractionStart: (_) => _follows = false,
            minScale: 0.12,
            maxScale: 3,
            child: GestureDetector(
              onTapUp: (details) {
                final place = floor.placeAt(details.localPosition);
                if (place != null) _show(floor, place);
              },
              child: ValueListenableBuilder<Matrix4>(
                valueListenable: _view,
                builder: (context, view, _) => CustomPaint(
                  size: Size(extent.dx + 30, extent.dy + 30),
                  painter: _FloorPainter(
                    floor: floor,
                    detail: switch (view.getMaxScaleOnAxis()) {
                      < 0.3 when hasBlocks => _Detail.blocks,
                      < 0.9 => _Detail.rooms,
                      _ => _Detail.all,
                    },
                    dark: dark,
                    style: DefaultTextStyle.of(context).style,
                    selected: _lift ?? room,
                    route: route,
                    filter: _filter,
                    quarter:
                        (math.atan2(view.entry(0, 1), view.entry(0, 0)) /
                                (math.pi / 2))
                            .round(),
                  ),
                  foregroundPainter: floor == _here
                      ? _LivePainter(floor, _live, _view)
                      : null,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          right: 14,
          bottom: _cardSpace + bottom,
          child: Align(alignment: Alignment.topRight, child: _picker(floor)),
        ),
        if (LivePositionSource.supported)
          Positioned(
            left: 14,
            bottom: _cardSpace + bottom,
            child: ValueListenableBuilder<LivePosition?>(
              valueListenable: _live,
              builder: (context, live, _) => AppGlassIconButton(
                tooltip: 'Compass',
                size: 48,
                icon: _watch == null ? Icons.near_me_outlined : null,
                onTap: () => unawaited(_toggleLive()),
                child: _watch == null
                    ? null
                    : Transform.rotate(
                        angle: -(live?.heading ?? 0) * math.pi / 180,
                        child: const AppIcon(
                          Icons.navigation_rounded,
                          color: AppPalette.danger,
                        ),
                      ),
              ),
            ),
          ),
        if (room != null)
          Positioned(
            left: 14,
            right: 14,
            bottom: bottom,
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _title(
                          room,
                          room.code.isEmpty ? _goal!.name : _detail(room),
                        ),
                      ),
                      const Gap(8),
                      AppSheetIconButton(
                        icon: Icons.close_rounded,
                        tooltip: 'Close',
                        onPressed: () => _show(floor),
                      ),
                    ],
                  ),
                  if (_guide() case final guide?) ...[
                    const Gap(2),
                    Text(
                      guide,
                      style: TextStyle(
                        color: AppPalette.textSecondary(context),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  if (route != null) ...[const Gap(6), _steps(route)],
                  if (_lift != null) ...[
                    const Gap(10),
                    AppActionButton.filled(
                      label: "I'm on ${_goal!.name}",
                      onPressed: () => _arrive(_goal!),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  String? _guide() {
    final route = _route;
    final lift = _lift;
    if (lift == null) {
      return route == null
          ? null
          : 'About ${route.metres} m from ${route.start}';
    }
    return [
      if (route != null) 'About ${route.metres} m to ${lift.name}',
      '${route == null ? 'Go to ${lift.name} and take' : 'take'} '
          'the lift to ${_goal!.name}',
      if (_next case final next?) 'then about ${next.metres} m',
    ].join(', ');
  }

  Widget _picker(CampusFloor selected) => AppCard(
    padding: const EdgeInsets.all(4),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final floor in _floors.reversed)
            InkWell(
              onTap: () => _show(floor),
              borderRadius: BorderRadius.circular(kControlRadius),
              child: Container(
                width: 40,
                height: 34,
                alignment: Alignment.center,
                decoration: floor == selected
                    ? BoxDecoration(
                        color: AppPalette.primary,
                        borderRadius: BorderRadius.circular(kControlRadius),
                      )
                    : null,
                child: Text(
                  floor.id,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: floor == selected ? Colors.white : null,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

enum _Detail { blocks, rooms, all }

class _FloorPainter extends CustomPainter {
  _FloorPainter({
    required this.floor,
    required this.detail,
    required this.dark,
    required this.style,
    required this.selected,
    required this.route,
    required this.filter,
    required this.quarter,
  });

  static const Color _grey = Color(0xFF7D8796);
  static const Map<String, IconData> _icons = {
    'toilet': Icons.wc_rounded,
    'male': Icons.man_rounded,
    'female': Icons.woman_rounded,
    'accessible': Icons.accessible_rounded,
    'stair': Icons.stairs_rounded,
    'open': Icons.stairs_rounded,
    'escalator': Icons.escalator_rounded,
    'park': Icons.local_parking_rounded,
  };
  static const Map<String, Color> _colors = {
    'class': AppPalette.primary,
    'lab': AppPalette.accent,
    'theater': AppPalette.warning,
    'hall': AppPalette.warning,
    'office': Color(0xFF7C5CDB),
    'library': AppPalette.favorite,
    'prayer': Color(0xFF1B8A6B),
    'food': AppPalette.favorite,
    'shop': AppPalette.favorite,
    'medical': AppPalette.danger,
    'lounge': Color(0xFF7C5CDB),
    'info': AppPalette.favorite,
    'toilet': Color(0xFF1FA2C4),
    'male': Color(0xFF1FA2C4),
    'female': Color(0xFFD6478F),
    'accessible': Color(0xFF4F63D2),
    'water': AppPalette.info,
    'plant': Color(0xFF5DAE4B),
    'lobby': AppPalette.primary,
    'entrance': AppPalette.danger,
  };

  final CampusFloor floor;
  final _Detail detail;
  final bool dark;
  final TextStyle style;
  final CampusRoom? selected;
  final FloorRoute? route;
  final _MapFilter filter;
  final int quarter;

  Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width;

  void _text(
    Canvas canvas,
    String text,
    Offset center,
    double size,
    Color color, {
    IconData? icon,
    bool isTurned = false,
    double height = double.infinity,
    Size box = Size.infinite,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(
          fontFamily: icon?.fontFamily,
          package: icon?.fontPackage,
          color: color,
          fontSize: size,
          height: 1.15,
          fontWeight: icon == null ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    final turned = isTurned && quarter.isEven;
    final space = quarter.isEven ? box : box.flipped;
    final fit = [
      1.0,
      (quarter.isEven ? double.infinity : height) / painter.width,
      space.width / painter.width,
      space.height / painter.height,
    ].reduce(math.min);
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate((quarter - (turned ? 1 : 0)) * math.pi / 2)
      ..scale(fit);
    painter
      ..paint(canvas, Offset(-painter.width / 2, -painter.height / 2))
      ..dispose();
    canvas.restore();
  }

  static (Rect, Rect) _split(Rect area) {
    final isWide = area.width > area.height * 1.2;
    final edge = isWide
        ? Offset(area.left + area.width * 0.25, area.bottom)
        : Offset(area.right, area.top + area.height * 0.46);
    return (
      Rect.fromPoints(area.topLeft, edge),
      isWide
          ? Rect.fromPoints(Offset(edge.dx, area.top), area.bottomRight)
          : Rect.fromPoints(Offset(area.left, edge.dy), area.bottomRight),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final surface = AppPalette.surfaceFor(dark);
    final page = dark ? Colors.black : Colors.white;
    final ink = dark ? Colors.white : Colors.black;
    canvas
      ..drawPath(floor.plate, _stroke(_grey, 6))
      ..drawPath(floor.plate, Paint()..color = surface);
    final blocks = <String, Rect>{};
    for (final room in floor.rooms) {
      final base = _colors[room.type] ?? _grey;
      final faded = room != selected && !filter.shows(room);
      final solid =
          room == selected ||
          (!faded && const {'lift', 'entrance'}.contains(room.type));
      final color = room.type == 'lift' || room == selected
          ? AppPalette.primary
          : base;
      final fill = switch (room.type) {
        _ when solid => color,
        'void' => page,
        'social' => Color.lerp(surface, page, 0.6)!,
        _ => Color.alphaBlend(
          base.withValues(
            alpha:
                (faded
                    ? 0.05
                    : filter == _MapFilter.all
                    ? 0.2
                    : 0.35) *
                (dark ? 1.7 : 1),
          ),
          page,
        ),
      };
      canvas
        ..drawPath(room.shape, Paint()..color = fill)
        ..drawPath(
          room.shape,
          _stroke(
            color.withValues(
              alpha: faded || const {'void', 'social'}.contains(room.type)
                  ? 0.25
                  : 0.8,
            ),
            1.6,
          ),
        );
      if (room.block.isNotEmpty) {
        blocks.update(
          room.block,
          (area) => area.expandToInclude(room.bounds),
          ifAbsent: () => room.bounds,
        );
      }
      if (faded) continue;
      final labelColor = room.type == 'entrance'
          ? AppPalette.danger
          : solid
          ? Colors.white
          : Color.lerp(base, ink, 0.35)!;
      final icon = room.type == 'lobby' && detail == _Detail.blocks
          ? Icons.elevator_rounded
          : _icons[room.type];
      final gender = room.gender;
      final hasSignAndLabel =
          gender != null && icon == null && detail != _Detail.blocks;
      final sign = icon ?? _icons[gender];
      final (signArea, labelArea) = hasSignAndLabel
          ? _split(room.bounds)
          : (floor.signAreaOf(room), room.bounds);
      if (sign != null) {
        _text(
          canvas,
          String.fromCharCode(sign.codePoint),
          signArea.center,
          math.min(
            hasSignAndLabel
                ? signArea.height * 0.95
                : signArea.shortestSide * (gender == null ? 0.6 : 0.95),
            60,
          ),
          gender == null || solid
              ? labelColor
              : Color.lerp(_colors[gender], ink, 0.35)!,
          icon: sign,
        );
      }
      if (detail == _Detail.blocks) continue;
      for (final door in room.doors) {
        canvas.drawLine(
          door.translate(0, -6),
          door.translate(0, 6),
          _stroke(surface, 5),
        );
      }
      if (icon != null ||
          !room.hasLabel ||
          room.name == route?.start ||
          (room == selected && room.type == 'lobby' && route != null) ||
          (detail == _Detail.rooms &&
              const {'service', 'void', 'social'}.contains(room.type))) {
        continue;
      }
      _text(
        canvas,
        room.label,
        hasSignAndLabel ? labelArea.center : room.labelCenter,
        room.labelSize,
        labelColor,
        isTurned: room.isTurned,
        height: room.bounds.height - 6,
        box: hasSignAndLabel ? labelArea.deflate(4).size : Size.infinite,
      );
    }
    if (detail == _Detail.blocks) {
      for (final MapEntry(key: block, value: area) in blocks.entries) {
        final center = Offset(area.center.dx, area.top + 45);
        canvas.drawCircle(center, 36, Paint()..color = AppPalette.primary);
        _text(canvas, block, center, 42, Colors.white);
      }
    }
    if (route case final route?) {
      final line = Path()..addPolygon(route.points, false);
      canvas
        ..drawPath(line, _stroke(page, 15))
        ..drawPath(line, _stroke(AppPalette.warning, 9))
        ..drawCircle(route.points.last, 12, Paint()..color = page)
        ..drawCircle(route.points.last, 9, Paint()..color = AppPalette.warning);
      final lift = route.fromLift
          ? route.points.first
          : selected?.type == 'lobby'
          ? route.points.last
          : null;
      if (lift == null) return;
      canvas
        ..drawCircle(lift, 27, Paint()..color = page)
        ..drawCircle(lift, 24, Paint()..color = AppPalette.warning);
      _text(
        canvas,
        String.fromCharCode(Icons.elevator_rounded.codePoint),
        lift,
        34,
        Colors.white,
        icon: Icons.elevator_rounded,
      );
    }
  }

  @override
  bool shouldRepaint(_FloorPainter old) =>
      old.floor != floor ||
      old.detail != detail ||
      old.dark != dark ||
      old.selected != selected ||
      old.route != route ||
      old.filter != filter ||
      old.quarter != quarter;
}

class _LivePainter extends CustomPainter {
  _LivePainter(this.floor, this.live, this.view)
    : super(repaint: Listenable.merge([live, view]));

  final CampusFloor floor;
  final ValueListenable<LivePosition?> live;
  final TransformationController view;

  @override
  void paint(Canvas canvas, Size size) {
    final position = live.value;
    if (position?.latitude == null) return;
    final point = floor.pointAt(position!.latitude!, position.longitude!);
    if (point == null) return;
    final unit = 1 / view.value.getMaxScaleOnAxis();
    final blue = Paint()..color = AppPalette.info;
    canvas.drawCircle(
      point,
      CampusFloor.unitsOf(position.accuracy),
      Paint()..color = AppPalette.info.withValues(alpha: 0.14),
    );
    if (position.heading case final heading?) {
      canvas.drawArc(
        Rect.fromCircle(center: point, radius: 44 * unit),
        CampusFloor.angleOf(heading) - math.pi / 2 - 0.5,
        1,
        true,
        Paint()..color = AppPalette.info.withValues(alpha: 0.4),
      );
    }
    canvas
      ..drawCircle(point, 11 * unit, Paint()..color = Colors.white)
      ..drawCircle(point, 8 * unit, blue);
  }

  @override
  bool shouldRepaint(_LivePainter old) => old.floor != floor;
}
