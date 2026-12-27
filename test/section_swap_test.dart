import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/tools/semester.dart';
import 'package:preconnect/api/seat_status.dart';
import 'package:preconnect/model/chat.dart';
import 'package:preconnect/model/section_info.dart' show ClassSchedule;
import 'package:preconnect/pages/section_swap.dart';
import 'package:preconnect/pages/shared_widgets/entry_card.dart';
import 'package:preconnect/pages/shared_widgets/seat_card.dart';

SeatCardData seat(int id, String course, String section, String faculty) =>
    SeatCardData.fromDetails(
      SeatStatusDetailsResponse.fromJson({
        'sectionId': id,
        'courseCode': course,
        'sectionName': section,
        'faculties': faculty,
        'roomNumber': '09A-0${id}L',
        'capacity': 40,
        'consumedSeat': 30,
        'sectionSchedule': {
          'classSchedules': [
            {'day': 'SUNDAY', 'startTime': '08:00:00', 'endTime': '09:20:00'},
            {'day': 'TUESDAY', 'startTime': '08:00:00', 'endTime': '09:20:00'},
          ],
        },
      }),
    );

void main() {
  final seats = [
    seat(1, 'CSE230', '01', 'ABC'),
    seat(2, 'CSE230', '02', 'XYZ'),
    seat(3, 'CSE230', '03', 'ABC'),
    seat(4, 'CSE220', '01', 'QRS'),
    seat(5, 'MAT120', '05', 'ABC'),
  ];

  List<int> ids(String query, {Set<int> excluded = const {1}}) => [
    for (final card in swapWantCandidates(
      seats: seats,
      offerCourse: 'cse230',
      excluded: excluded,
      query: query,
    ))
      card.sectionId,
  ];

  test('an empty search lists the other sections of the offered course', () {
    expect(ids(''), [2, 3]);
    expect(ids('', excluded: {1, 3}), [2]);
  });

  test('a search reaches every current section, offered course first', () {
    expect(ids('cse220'), [4]);
    expect(ids('abc'), [3, 5]);
    expect(ids('cse230-02'), [2]);
    expect(ids('cse230 03'), [3]);
    expect(ids('nothing'), isEmpty);
  });

  List<int> offerIds(String query, {Set<int> excluded = const {}}) => [
    for (final card in swapOfferCandidates(
      seats: seats,
      excluded: excluded,
      query: query,
    ))
      card.sectionId,
  ];

  test('picking another section needs a search', () {
    expect(offerIds(''), isEmpty);
    expect(offerIds('   '), isEmpty);
  });

  test('picking another section skips enrolled ones', () {
    expect(offerIds('cse230'), [1, 2, 3]);
    expect(offerIds('cse230', excluded: {2}), [1, 3]);
    expect(offerIds('mat120-05'), [5]);
  });

  test('a swap post reads its confirmed flag', () {
    Map<String, dynamic> json([Object? confirmed]) => {
      'id': 'p1',
      'sectionId': 4,
      'courseCode': 'CSE220',
      'status': 'open',
      'confirmed': ?confirmed,
    };
    expect(SwapPost.fromJson(json()).confirmed, isTrue);
    expect(SwapPost.fromJson(json(true)).confirmed, isTrue);
    expect(SwapPost.fromJson(json(false)).confirmed, isFalse);
  });

  test('a semester maps to its archive key', () {
    expect(semesterKeyFor(20263), 'fall-26');
    expect(semesterKeyFor(20271), 'spring-27');
    expect(semesterKeyFor(20252), 'summer-25');
    expect(semesterKeyFor(0), isNull);
    expect(semesterKeyFor(20264), isNull);
  });

  test('every semester shows a two-digit year', () {
    expect(formatSemesterFromSessionIdInt(20271), 'Spring 27');
    expect(formatSemesterFromSessionId('20263'), 'Fall 26');
    expect(formatSemesterTitle('fall-26'), 'Fall 26');
    expect(formatSemesterTitle('SPRING_2026'), 'Spring 26');
    expect(formatSemesterTitle('N/A'), '');
    expect(formatSemesterTitle(null), '');
  });

  testWidgets('the schedule card shows seats out of capacity and a tick', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScheduleEntryCard(
            sectionName: '02',
            courseCode: 'CSE230',
            schedule: const ClassSchedule(
              day: 'SUNDAY',
              startTime: '08:00:00',
              endTime: '09:20:00',
            ),
            isRamadan: false,
            consumedSeat: 37,
            capacity: 38,
            weekdays: const ['SUN', 'TUE'],
            highlighted: true,
            onTap: () => taps++,
            trailing: const Icon(Icons.check_circle_rounded),
          ),
        ),
      ),
    );
    expect(find.textContaining('(37/38)'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.check_circle_rounded));
    expect(taps, 1);
  });
}
