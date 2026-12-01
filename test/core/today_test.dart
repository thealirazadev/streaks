import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaks/core/today.dart';

void main() {
  ProviderContainer containerAt(DateTime Function() now) {
    final container = ProviderContainer(
      overrides: [clockProvider.overrideWithValue(now)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('starts on the local day the clock reports', () {
    final container = containerAt(() => DateTime(2026, 7, 16, 9, 30));

    expect(container.read(todayKeyProvider), 20260716);
  });

  test('refresh moves to the new day once the date has changed', () {
    var now = DateTime(2026, 7, 16, 23, 59);
    final container = containerAt(() => now);
    final seen = <int>[];
    container.listen(todayKeyProvider, (_, next) => seen.add(next));
    expect(container.read(todayKeyProvider), 20260716);

    now = DateTime(2026, 7, 17, 7);
    container.read(todayKeyProvider.notifier).refresh();

    expect(container.read(todayKeyProvider), 20260717);
    expect(seen, [20260717]);
  });

  test('refresh on the same day does not notify listeners', () {
    var now = DateTime(2026, 7, 16, 8);
    final container = containerAt(() => now);
    final seen = <int>[];
    container.listen(todayKeyProvider, (_, next) => seen.add(next));
    container.read(todayKeyProvider);

    now = DateTime(2026, 7, 16, 22);
    container.read(todayKeyProvider.notifier).refresh();

    expect(seen, isEmpty);
  });

  // testWidgets runs in a fake-async zone, so pump() moves the rollover
  // timer forward without waiting in real time. Each of these tests disposes
  // its container before returning, because the binding fails a test that
  // ends with a timer still pending, and tear-downs run after that check.
  testWidgets('rolls over at local midnight with no refresh call', (
    tester,
  ) async {
    var now = DateTime(2026, 7, 16, 23, 59, 30);
    final container = containerAt(() => now);
    expect(container.read(todayKeyProvider), 20260716);

    now = DateTime(2026, 7, 16, 23, 59, 59);
    await tester.pump(const Duration(seconds: 29));
    expect(container.read(todayKeyProvider), 20260716);

    now = DateTime(2026, 7, 17, 0, 0, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(container.read(todayKeyProvider), 20260717);
    container.dispose();
  });

  testWidgets('keeps rolling over on following nights', (tester) async {
    var now = DateTime(2026, 12, 31, 23);
    final container = containerAt(() => now);
    expect(container.read(todayKeyProvider), 20261231);

    now = DateTime(2027, 1, 1);
    await tester.pump(const Duration(hours: 1));
    expect(container.read(todayKeyProvider), 20270101);

    now = DateTime(2027, 1, 2);
    await tester.pump(const Duration(hours: 24));
    expect(container.read(todayKeyProvider), 20270102);
    container.dispose();
  });

  testWidgets('a timer that fires early waits for the real midnight', (
    tester,
  ) async {
    var now = DateTime(2026, 7, 16, 23, 0);
    final container = containerAt(() => now);
    container.read(todayKeyProvider);

    // The clock lags the timer: when the hour is up it still reads 23:59:58.
    now = DateTime(2026, 7, 16, 23, 59, 58);
    await tester.pump(const Duration(hours: 1));
    expect(container.read(todayKeyProvider), 20260716);

    now = DateTime(2026, 7, 17, 0, 0, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(container.read(todayKeyProvider), 20260717);
    container.dispose();
  });
}
