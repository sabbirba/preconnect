import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/api/advising_service.dart';
import 'package:preconnect/api/seat_status.dart';
import 'package:preconnect/api/seat_stream.dart';

SeatStatusDetailsResponse _section(int id, int capacity, int consumed) =>
    SeatStatusDetailsResponse.fromJson({
      'sectionId': id,
      'courseCode': 'CSE110',
      'sectionName': '1',
      'capacity': capacity,
      'consumedSeat': consumed,
    });

void main() {
  test('a pushed seat change updates the section and wakes the helper', () {
    final details = {101: _section(101, 30, 30), 202: _section(202, 40, 12)};
    final touched = applySeatCounts(
      details,
      const [SeatCount(sectionId: 101, consumed: 29)],
      {101},
    );
    expect(touched, isTrue);
    expect(details[101]!.remainingSeats, 1);
    expect(details[202]!.consumedSeat, 12);
  });

  test('a capacity raise is applied with the seat count', () {
    final details = {101: _section(101, 30, 30)};
    applySeatCounts(
      details,
      const [SeatCount(sectionId: 101, consumed: 30, capacity: 35)],
      {101},
    );
    expect(details[101]!.capacity, 35);
    expect(details[101]!.remainingSeats, 5);
  });

  test('changes to other sections update data without waking the helper', () {
    final details = {101: _section(101, 30, 30), 202: _section(202, 40, 12)};
    final touched = applySeatCounts(
      details,
      const [
        SeatCount(sectionId: 202, consumed: 13),
        SeatCount(sectionId: 999, consumed: 1),
      ],
      {101},
    );
    expect(touched, isFalse);
    expect(details[202]!.consumedSeat, 13);
    expect(details.containsKey(999), isFalse);
  });

  test('a reconnect snapshot keeps the known capacity', () {
    final details = {101: _section(101, 30, 30)};
    final touched = applySeatCounts(
      details,
      parseSeatEvent('seat-snapshot', '{"101":28,"202":5}'),
      {101},
    );
    expect(touched, isTrue);
    expect(details[101]!.capacity, 30);
    expect(details[101]!.remainingSeats, 2);
  });
}
