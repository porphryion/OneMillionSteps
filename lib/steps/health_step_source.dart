import 'dart:async';

import 'package:flutter/services.dart';

import '../game/economy.dart';
import 'step_source.dart';

/// Real steps from Apple Health on iOS, kept live by the iPhone's pedometer.
///
/// The native side lives in `ios/Runner/AppDelegate.swift` (HealthSteps).
///
/// Health is the record: it sums the step count per local day, so steps from
/// an iPhone and an Apple Watch are not counted twice, and it leaves out steps
/// that were typed in by hand. But the iPhone writes its steps to Health in
/// batches, often minutes late. So for today the pedometer (Core Motion) is
/// read too, which has the iPhone's steps within seconds, and the larger of
/// the two counts. Pedometer steps cannot be typed in by hand.
///
/// While someone listens to [changes], the pedometer reports every new step,
/// so the count goes up while the player walks with the app open.
class HealthStepSource implements StepSource {
  HealthStepSource({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName) {
    _changes = StreamController<void>.broadcast(
      onListen: _startLive,
      onCancel: _stopLive,
    );
  }

  static const channelName = 'onemillionsteps/health_steps';

  final MethodChannel _channel;
  late final StreamController<void> _changes;

  /// Asks for read access to the step count, then for Motion & Fitness access
  /// for the pedometer. iOS shows each request only the first time, and never
  /// says whether Health access was granted: without it, Health just returns
  /// no steps.
  Future<void> authorize() async {
    try {
      await _channel.invokeMethod<bool>('authorize');
    } on PlatformException {
      // No Health on this device (an iPad, for example). No steps will come.
    } on MissingPluginException {
      // Not running on iOS.
    }
  }

  @override
  Future<Map<String, int>> dailyTotalsSince(DateTime since) async {
    final totals = await _healthTotals(since);
    final today = await _pedometerToday(since);
    if (today != null && today.value > (totals[today.key] ?? 0)) {
      totals[today.key] = today.value;
    }
    return totals;
  }

  @override
  Stream<void> get changes => _changes.stream;

  Future<Map<String, int>> _healthTotals(DateTime since) async {
    try {
      final days = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'dailySteps',
        {'since': since.millisecondsSinceEpoch},
      );
      return {
        for (final day in days ?? const <Map<Object?, Object?>>[])
          _dayOf(day): (day['steps']! as num).toInt(),
      };
    } on PlatformException {
      // Health data cannot be read while the phone is locked. Nothing new is
      // counted now; the next sync picks the steps up.
      return {};
    } on MissingPluginException {
      return {};
    }
  }

  /// The iPhone's own steps today, from [since] on. Null without Motion &
  /// Fitness access or a pedometer.
  Future<MapEntry<String, int>?> _pedometerToday(DateTime since) async {
    try {
      final day = await _channel.invokeMapMethod<Object?, Object?>(
        'pedometerToday',
        {'since': since.millisecondsSinceEpoch},
      );
      if (day == null) return null;
      return MapEntry(_dayOf(day), (day['steps']! as num).toInt());
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// The local day of a native {"start": ms of its midnight, ...} entry.
  static String _dayOf(Map<Object?, Object?> day) => dayKey(
    DateTime.fromMillisecondsSinceEpoch((day['start']! as num).toInt()),
  );

  Future<void> _startLive() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stepsChanged') _changes.add(null);
    });
    await _call('startLiveSteps');
  }

  Future<void> _stopLive() async {
    _channel.setMethodCallHandler(null);
    await _call('stopLiveSteps');
  }

  /// Calls [method] where a failure only means there are no live updates.
  Future<void> _call(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } on PlatformException {
      // No pedometer: steps still come from the timer and on resume.
    } on MissingPluginException {
      // Not running on iOS.
    }
  }
}
