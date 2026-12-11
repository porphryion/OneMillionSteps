import '../game/economy.dart';

/// Where real steps come from. The game only trusts what this reports.
abstract class StepSource {
  /// Recorded step totals per local day ("yyyy-mm-dd"), counting only steps
  /// taken at or after [since]. Implementations must exclude hand-typed steps.
  Future<Map<String, int>> dailyTotalsSince(DateTime since);

  /// Fires when new steps are ready to read, so the game can count them while
  /// the player watches. Listening starts the updates, cancelling stops them.
  /// A source that cannot tell never fires; the game also syncs on a timer.
  Stream<void> get changes;
}

/// Development stand-in until Health Connect / Apple Health are wired up.
/// Steps are added by hand from a debug button.
class FakeStepSource implements StepSource {
  FakeStepSource({
    DateTime Function()? clock,
    Map<String, int>? initial,
    this.onChanged,
  }) : _clock = clock ?? DateTime.now,
       _totals = {...?initial};

  final DateTime Function() _clock;
  final Map<String, int> _totals;

  /// Called with all totals after every change, so they can be persisted.
  final void Function(Map<String, int> totals)? onChanged;

  void addSteps(int steps, {DateTime? at}) {
    final key = dayKey(at ?? _clock());
    _totals[key] = (_totals[key] ?? 0) + steps;
    onChanged?.call(Map.of(_totals));
  }

  @override
  Future<Map<String, int>> dailyTotalsSince(DateTime since) async =>
      Map.of(_totals);

  /// The debug buttons sync right after adding steps.
  @override
  Stream<void> get changes => const Stream.empty();
}
