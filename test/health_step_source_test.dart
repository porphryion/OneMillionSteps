import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_million_steps/steps/health_step_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(HealthStepSource.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  int ms(DateTime t) => t.millisecondsSinceEpoch;

  /// Answers like the native side: Health day buckets and the pedometer's
  /// count for today (null: no pedometer access). A thrown error is raised.
  List<MethodCall> answer({Object? health = const [], Object? pedometer}) {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      final reply = switch (call.method) {
        'dailySteps' => health,
        'pedometerToday' => pedometer,
        _ => null,
      };
      if (reply is Exception) throw reply;
      return reply;
    });
    return calls;
  }

  test('turns HealthKit day buckets into totals per local day', () async {
    final calls = answer(
      health: [
        {'start': ms(DateTime(2026, 11, 24)), 'steps': 4210},
        {'start': ms(DateTime(2026, 11, 25)), 'steps': 12},
      ],
    );

    final since = DateTime(2026, 11, 24, 18, 30);
    final totals = await HealthStepSource().dailyTotalsSince(since);

    expect(calls.map((c) => c.method), ['dailySteps', 'pedometerToday']);
    for (final call in calls) {
      expect(call.arguments, {'since': ms(since)});
    }
    expect(totals, {'2026-11-24': 4210, '2026-11-25': 12});
  });

  test('takes the pedometer for today when Health is behind', () async {
    answer(
      health: [
        {'start': ms(DateTime(2026, 12, 10)), 'steps': 9000},
        {'start': ms(DateTime(2026, 12, 11)), 'steps': 1200},
      ],
      pedometer: {'start': ms(DateTime(2026, 12, 11)), 'steps': 1475},
    );

    final totals = await HealthStepSource().dailyTotalsSince(DateTime(2026));

    expect(totals, {'2026-12-10': 9000, '2026-12-11': 1475});
  });

  test('keeps Health for today when it has more (an Apple Watch)', () async {
    answer(
      health: [
        {'start': ms(DateTime(2026, 12, 11)), 'steps': 3000},
      ],
      pedometer: {'start': ms(DateTime(2026, 12, 11)), 'steps': 2100},
    );

    final totals = await HealthStepSource().dailyTotalsSince(DateTime(2026));

    expect(totals, {'2026-12-11': 3000});
  });

  test('counts today from the pedometer before Health has any', () async {
    answer(pedometer: {'start': ms(DateTime(2026, 12, 11)), 'steps': 35});

    final totals = await HealthStepSource().dailyTotalsSince(DateTime(2026));

    expect(totals, {'2026-12-11': 35});
  });

  test('counts nothing new while Health cannot be read', () async {
    answer(
      health: PlatformException(code: 'query_failed', message: 'locked'),
    );

    expect(await HealthStepSource().dailyTotalsSince(DateTime(2026)), isEmpty);
  });

  test('still counts Health steps when the pedometer fails', () async {
    answer(
      health: [
        {'start': ms(DateTime(2026, 12, 11)), 'steps': 800},
      ],
      pedometer: PlatformException(code: 'query_failed'),
    );

    final totals = await HealthStepSource().dailyTotalsSince(DateTime(2026));

    expect(totals, {'2026-12-11': 800});
  });

  test('asking for access does not throw without Health', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'unavailable');
    });

    await HealthStepSource().authorize();
  });

  test('reports new steps while someone listens', () async {
    final calls = answer();
    final source = HealthStepSource();

    var changes = 0;
    final sub = source.changes.listen((_) => changes++);
    await pumpEventQueue();
    expect(calls.map((c) => c.method), ['startLiveSteps']);

    // The native side says new steps were taken, twice.
    for (var i = 0; i < 2; i++) {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('stepsChanged')),
        (_) {},
      );
    }
    await pumpEventQueue();
    expect(changes, 2);

    await sub.cancel();
    await pumpEventQueue();
    expect(calls.map((c) => c.method), ['startLiveSteps', 'stopLiveSteps']);
  });

  test('live updates do not throw without a pedometer', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw MissingPluginException();
    });

    final sub = HealthStepSource().changes.listen((_) {});
    await pumpEventQueue();
    await sub.cancel();
  });
}
