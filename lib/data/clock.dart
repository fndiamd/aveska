/// Source of "now", replaceable in tests and in sample-data mode.
abstract class Clock {
  const Clock();

  DateTime now();
}

class SystemClock extends Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now().toUtc();
}

/// Starts at [start] and then moves with real time, so sample data recorded
/// at a fixed moment still looks recent.
class ShiftedClock extends Clock {
  ShiftedClock(DateTime start) : _offset = start.difference(DateTime.now());

  final Duration _offset;

  @override
  DateTime now() => DateTime.now().add(_offset).toUtc();
}

/// Always returns [value]. For tests.
class FixedClock extends Clock {
  const FixedClock(this.value);

  final DateTime value;

  @override
  DateTime now() => value;
}
