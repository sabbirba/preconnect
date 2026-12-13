import 'dart:math' as math;

Future<void> runInParallel<T>(
  List<T> items,
  int limit,
  Future<void> Function(T item) task,
) async {
  var next = 0;
  Future<void> worker() async {
    while (next < items.length) {
      await task(items[next++]);
    }
  }

  await Future.wait(<Future<void>>[
    for (var i = 0; i < math.min(limit, items.length); i++) worker(),
  ]);
}

extension Parallel2<A, B> on (Future<A>, Future<B>) {
  Future<(A, B)> get all async {
    final r = await Future.wait<Object?>([$1, $2]);
    return (r[0] as A, r[1] as B);
  }
}

extension Parallel3<A, B, C> on (Future<A>, Future<B>, Future<C>) {
  Future<(A, B, C)> get all async {
    final r = await Future.wait<Object?>([$1, $2, $3]);
    return (r[0] as A, r[1] as B, r[2] as C);
  }
}

extension Parallel4<A, B, C, D>
    on (Future<A>, Future<B>, Future<C>, Future<D>) {
  Future<(A, B, C, D)> get all async {
    final r = await Future.wait<Object?>([$1, $2, $3, $4]);
    return (r[0] as A, r[1] as B, r[2] as C, r[3] as D);
  }
}

extension Parallel5<A, B, C, D, E>
    on (Future<A>, Future<B>, Future<C>, Future<D>, Future<E>) {
  Future<(A, B, C, D, E)> get all async {
    final r = await Future.wait<Object?>([$1, $2, $3, $4, $5]);
    return (r[0] as A, r[1] as B, r[2] as C, r[3] as D, r[4] as E);
  }
}
