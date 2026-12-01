import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/debounced_writer.dart';

void main() {
  testWidgets('coalesces bursts, serializes writes and flushes final value', (
    tester,
  ) async {
    final values = <int>[];
    final first = Completer<void>();
    final last = Completer<void>();
    var active = 0, peak = 0;
    final writer = DebouncedWriter<int>((value) async {
      active++;
      if (active > peak) peak = active;
      values.add(value);
      if (value == 99) await first.future;
      if (value == 101) await last.future;
      active--;
    }, onError: (e, st) => fail('$e'));
    for (var i = 0; i < 100; i++) {
      writer.add(i);
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(values, [99]);
    writer.add(100);
    writer.add(101);
    var closed = false;
    final closing = writer.close().then((_) => closed = true);
    first.complete();
    await tester.pump();
    expect(values, [99, 101]);
    expect(peak, 1);
    expect(closed, isFalse, reason: 'close must await the final write');
    last.complete();
    await closing;
    expect(closed, isTrue);
  });

  testWidgets('a waiting timer respects the debounce of a newer value', (
    tester,
  ) async {
    final writes = <int>[];
    final first = Completer<void>();
    const delay = Duration(milliseconds: 100);
    final writer = DebouncedWriter<int>(
      (value) async {
        writes.add(value);
        if (value == 1) await first.future;
      },
      delay: delay,
      onError: (error, _) => fail('$error'),
    );
    writer.add(1);
    await tester.pump(delay);
    writer.add(2);
    await tester.pump(delay);
    writer.add(3);
    first.complete();
    await tester.pump();
    expect(writes, [1]);
    await tester.pump(const Duration(milliseconds: 99));
    expect(writes, [1]);
    await tester.pump(const Duration(milliseconds: 1));
    expect(writes, [1, 3]);
    await writer.close();
  });
}
