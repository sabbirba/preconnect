import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/seat_status.dart';
import 'package:preconnect/api/seat_stream.dart';
import 'package:preconnect/model/section_change.dart';
import 'package:preconnect/model/seat_timetable.dart';
import 'package:preconnect/pages/shared_widgets/routine_sheet.dart';
import 'package:preconnect/pages/shared_widgets/seat_card.dart';
import 'package:preconnect/pages/shared_widgets/seat_filters.dart';

bool matchesAvailable(int remaining) {
  return matchesSeatFilters(
    availableOnly: true,
    remaining: remaining,
    mode: '',
    hasLabSection: false,
    theorySchedules: const [],
    labSchedules: const [],
    day: '',
    time: const SeatTimetable(startTime: '', endTime: ''),
  );
}

void main() {
  test('available filter keeps only sections with open seats', () {
    expect(matchesAvailable(-2), isFalse);
    expect(matchesAvailable(0), isFalse);
    expect(matchesAvailable(1), isTrue);
  });

  test('update sort cycles normal, latest, oldest like the web', () {
    expect(nextSeatUpdateSort(''), 'Latest');
    expect(nextSeatUpdateSort('Latest'), 'Oldest');
    expect(nextSeatUpdateSort('Oldest'), '');
  });

  test('seat trend reads the feed trend before the delta', () {
    expect(seatTrendOf('UP', -3), 'up');
    expect(seatTrendOf(null, 2), 'up');
    expect(seatTrendOf('flat', -1), 'down');
    expect(seatTrendOf(null, 0), '');
  });

  test('seat updated text matches the web wording', () {
    final now = DateTime(2026, 11, 8, 12);
    String ago(Duration elapsed) => seatUpdatedAgo(now.subtract(elapsed), now);
    expect(ago(Duration.zero), '1 second ago');
    expect(ago(const Duration(seconds: 42)), '42 seconds ago');
    expect(ago(const Duration(minutes: 1)), '1 minute ago');
    expect(ago(const Duration(hours: 3)), '3 hours ago');
    expect(ago(const Duration(hours: 2, minutes: 5)), '2 hours 5 minutes ago');
    expect(ago(const Duration(days: 2, hours: 1)), '2 days 1 hour ago');
  });

  test('planner schedule dates start from today', () {
    final sunday = DateTime(2026, 11, 8, 15);
    expect(nextDateForWeekday('SUNDAY', sunday), DateTime(2026, 11, 8));
    expect(nextDateForWeekday('TUESDAY', sunday), DateTime(2026, 11, 10));
    expect(nextDateForWeekday('SATURDAY', sunday), DateTime(2026, 11, 14));
  });

  test('section keeps update time and trend through a round trip', () {
    final parsed = SeatStatusDetailsResponse.fromJson({
      'sectionId': 1,
      'lastUpdatedAt': '2026-10-18T07:19:11.374Z',
      'seatDelta': 1,
      'seatTrend': 'up',
    });
    final again = SeatStatusDetailsResponse.fromJson(parsed.toJson());
    expect(
      again.lastUpdatedAt?.toUtc(),
      DateTime.utc(2026, 10, 18, 7, 19, 11, 374),
    );
    expect(again.seatDelta, 1);
    expect(SeatCardData.fromDetails(again).seatTrend, 'up');
  });

  SectionChange changeOf(List<(String, String, String)> changes) =>
      SectionChange.tryParse({
        'at': '2026-12-27T06:47:26.000Z',
        'changes': [
          for (final (field, from, to) in changes)
            {'field': field, 'from': from, 'to': to},
        ],
      })!;

  List<String> texts(List<(String, String, String)> changes) => [
    for (final (:name, :from, :to) in changeOf(changes).describe())
      '$name: $from > $to',
  ];

  test('section changes read like the web', () {
    expect(
      texts([
        ('class', 'TUESDAY 18:30-21:30', 'MONDAY 18:30-21:30'),
        ('lab', 'MONDAY 08:00-10:50', 'MONDAY 14:00-16:50'),
        ('mid', '2027-03-20 10:00-12:00', '2027-04-17 10:00-12:00'),
        ('final', '2027-05-08 10:00-12:00', '2027-05-08 14:00-16:00'),
        ('room', '08B-07C', '09C-16T'),
        ('teacher', 'TBA', 'MSAH'),
        ('labTeacher', 'ABC', ''),
        ('capacity', '40', '30'),
      ]),
      [
        'Class: Tuesday > Monday',
        'Lab: 8:00 AM - 10:50 AM > 2:00 PM - 4:50 PM',
        'Mid: Mar 20 > Apr 17',
        'Final: 10:00 AM - 12:00 PM > 2:00 PM - 4:00 PM',
        'Room: 08B-07C > 09C-16T',
        'Faculty: TBA > MSAH',
        'Lab faculty: ABC > None',
        'Seats: 40 > 30',
      ],
    );
    expect(
      texts([
        (
          'class',
          'SUNDAY 11:00-12:20; TUESDAY 11:00-12:20',
          'SUNDAY 11:00-12:20; THURSDAY 14:00-15:20',
        ),
      ]),
      ['Class: Tuesday 11:00 AM - 12:20 PM > Thursday 2:00 PM - 3:20 PM'],
    );
    expect(texts([('class', '', 'FRIDAY 09:00-12:50')]), [
      'Class: None > Friday 9:00 AM - 12:50 PM',
    ]);
  });

  test('bad section changes are ignored', () {
    expect(SectionChange.tryParse(null), isNull);
    expect(SectionChange.tryParse({'at': 'x', 'changes': []}), isNull);
    expect(
      SectionChange.tryParse({
        'at': '2026-12-27T06:47:26.000Z',
        'changes': [
          {'field': 'other', 'from': 'A', 'to': 'B'},
          {'field': 'room', 'from': 1, 'to': 'B'},
        ],
      }),
      isNull,
    );
  });

  SeatCardData cardOf(
    int id,
    String updatedAt, {
    String? trend,
    Object? change,
  }) => SeatCardData.fromDetails(
    SeatStatusDetailsResponse.fromJson(
      SeatStatusDetailsResponse.fromJson({
        'sectionId': id,
        'courseCode': 'CSE428',
        'capacity': 38,
        'consumedSeat': 5,
        'lastUpdatedAt': updatedAt,
        'seatTrend': trend,
        'detailChange': change,
      }).toJson(),
    ),
  );
  final moved = changeOf([
    ('lab', 'MONDAY 14:00-16:50', 'WEDNESDAY 14:00-16:50'),
    ('labRoom', '09B-10L', '12D-27L'),
  ]).toJson();

  test('the newest update names the card and orders the list', () {
    final changed = cardOf(1, '2026-12-24T00:00:00Z', change: moved);
    final booked = cardOf(2, '2026-12-28T00:00:00Z', change: moved);
    final added = cardOf(3, '2026-12-26T00:00:00Z', trend: 'flat');
    expect(changed.updateLabel, 'Lab time changed');
    expect(booked.updateLabel, 'Seat updated');
    expect(added.updateLabel, 'Section added');
    expect(added.copyWith(seatTrend: 'up').updateLabel, 'Seat updated');
    expect(
      changed.copyWith(lastUpdatedAt: DateTime.utc(2026, 12, 29)).updateLabel,
      'Seat updated',
    );
    final cards = [added, changed, booked];
    sortSeatCardsByUpdate(cards, latest: true);
    expect(cards.map((card) => card.sectionId), [2, 1, 3]);
  });

  test('counts sent on connect never look like a new update', () {
    final saved = cardOf(1, '2026-12-20T00:00:00Z', trend: 'up');
    final fresh = cardOf(1, '2026-12-24T00:00:00Z', change: moved);
    final now = DateTime.utc(2026, 12, 28);
    const count = SeatCount(sectionId: 1, consumed: 9, isSnapshot: true);
    final connected = saved.withCount(count, now);
    expect(connected.remaining, 29);
    expect(connected.lastUpdatedAt, saved.lastUpdatedAt);
    expect(connected.seatTrend, 'up');

    final loaded = fresh.withLiveSeats(connected);
    expect(loaded.consumed, 9);
    expect(loaded.updateLabel, 'Lab time changed');
    final smaller = fresh.copyWith(total: 30).withLiveSeats(connected);
    expect((smaller.total, smaller.remaining), (30, 21));

    const booking = SeatCount(sectionId: 1, consumed: 10);
    final booked = fresh.withLiveSeats(loaded.withCount(booking, now));
    expect(booked.updatedAt, now);
    expect(booked.updateLabel, 'Seat updated');
    expect(booked.seatTrend, 'down');
  });

  testWidgets('a live card shows the change and an archived one does not', (
    tester,
  ) async {
    Future<void> show(VoidCallback? onPlanTap) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 800),
            textScaler: TextScaler.linear(1.6),
          ),
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: SingleChildScrollView(
                  child: SeatCard(
                    item: cardOf(1, '2026-12-24T00:00:00Z', change: moved),
                    onPlanTap: onPlanTap,
                    onPinTap: onPlanTap,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await show(() {});
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Lab time changed'), findsOneWidget);
    expect(find.text('Lab Monday → Wednesday'), findsOneWidget);
    expect(find.text('Lab room 09B-10L → 12D-27L'), findsOneWidget);
    await show(null);
    expect(find.textContaining('changed'), findsNothing);
    expect(find.textContaining('→'), findsNothing);
  });
}
