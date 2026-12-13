import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/tools/parallel.dart';

class _Failure implements Exception {
  const _Failure(this.message);
  final String message;
}

void main() {
  test('all runs futures together and keeps their types', () async {
    final started = <String>[];
    Future<T> later<T>(String name, T value) async {
      started.add(name);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      return value;
    }

    final watch = Stopwatch()..start();
    final (a, b, c) = await (
      later('a', 1),
      later('b', 'two'),
      later<bool?>('c', null),
    ).all;
    expect((a, b, c), (1, 'two', null));
    expect(started, ['a', 'b', 'c']);
    expect(watch.elapsedMilliseconds, lessThan(110));
  });

  test('all rethrows the original error instead of wrapping it', () async {
    Future<int> fail() async => throw const _Failure('Sign in to use chat.');
    await expectLater(
      (Future.value(1), fail()).all,
      throwsA(
        isA<_Failure>().having(
          (e) => e.message,
          'message',
          'Sign in to use chat.',
        ),
      ),
    );
    await expectLater(
      (fail(), Future.value(2), Future.value(3), Future.value(4)).all,
      throwsA(isA<_Failure>()),
    );
  });

  test('runInParallel limits concurrency and finishes every item', () async {
    var running = 0;
    var peak = 0;
    final done = <int>[];
    await runInParallel(List.generate(10, (i) => i), 3, (i) async {
      running++;
      peak = peak > running ? peak : running;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      running--;
      done.add(i);
    });
    expect(peak, 3);
    expect(done..sort(), List.generate(10, (i) => i));
  });
}
