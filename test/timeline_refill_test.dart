import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:extera_next/pages/chat/timeline_refill.dart';

class _History {
  int loads = 0;
  int swaps = 0;
  bool busy = false;
  bool more = true;
  bool progress = true;
  bool fail = false;
  Completer<void>? gate;
  final events = <String>[];

  late final refill = TimelineRefill(
    load: load,
    isLoading: () => busy,
    contains: events.contains,
    oldestId: () => events.lastOrNull,
    canLoad: () => more,
    onComplete: () => swaps++,
  );

  Future<void> load() async {
    loads++;
    if (fail) throw StateError('history unavailable');
    await gate?.future;
    if (progress) events.add('$loads');
  }
}

void main() {
  test('freezes until the target is loaded across pages', () async {
    final h = _History()..gate = Completer();
    h.refill.start('3');
    await Future<void>.delayed(Duration.zero);
    expect(h.refill.active, isTrue);
    expect(h.swaps, 0);
    h.gate!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(h.loads, 3);
    expect(h.swaps, 1);
    expect(h.refill.active, isFalse);
  });

  for (final (reason, count) in [
    ('cap', 5),
    ('no progress', 1),
    ('exhaustion', 0),
    ('error', 1),
  ]) {
    test('unfreezes on $reason', () async {
      final h = _History()
        ..more = reason != 'exhaustion'
        ..progress = reason != 'no progress'
        ..fail = reason == 'error';
      h.refill.start('10');
      await Future<void>.delayed(Duration.zero);
      expect(h.loads, count);
      expect(h.swaps, 1);
      expect(h.refill.active, isFalse);
    });
  }

  testWidgets('waits for existing history and rechecks target', (tester) async {
    final h = _History()..busy = true;
    h.refill.start('1');
    await tester.pump(const Duration(milliseconds: 100));
    expect(h.loads, 0);
    expect(h.refill.active, isTrue);
    h.events.add('1');
    h.busy = false;
    await tester.pump(const Duration(milliseconds: 100));
    expect(h.loads, 0);
    expect(h.swaps, 1);
  });

  testWidgets('timeout ignores a late page', (tester) async {
    final h = _History()..gate = Completer();
    h.refill.start('3');
    await tester.pump(const Duration(seconds: 15));
    expect(h.refill.active, isFalse);
    expect(h.swaps, 1);
    h.gate!.complete();
    await tester.pump();
    expect(h.loads, 1);
    expect(h.swaps, 1);
  });

  test('a second sync retries even after a stalled page', () async {
    final h = _History()
      ..gate = Completer()
      ..progress = false;
    h.refill.start('1');
    await Future<void>.delayed(Duration.zero);
    h.refill.start('1');
    h.gate!.complete();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(h.loads, 2);
    expect(h.swaps, 1);
  });

  test('cancel isolates the next run and dispose prevents restarts', () async {
    final h = _History()..gate = Completer();
    h.refill.start('3');
    await Future<void>.delayed(Duration.zero);
    h.refill.cancel();
    expect(h.refill.active, isFalse);
    h.refill.start('2');
    h.gate!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(h.swaps, 1);
    h.refill.start('3');
    h.refill.dispose();
    h.refill.start('4');
    await Future<void>.delayed(Duration.zero);
    expect(h.refill.active, isFalse);
    expect(h.loads, 2);
    expect(h.swaps, 1);
  });
}
