/// Deterministic clock port allowing pure domain evaluation and tests to
/// control wall-clock time without reading system state directly.
abstract interface class Clock {
  /// Returns the current instant in UTC.
  DateTime nowUtc();
}

/// Production clock backed by [DateTime.now].
final class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime nowUtc() => DateTime.now().toUtc();
}

/// Mutable test clock for deterministic unit and lookahead simulations.
final class FakeClock implements Clock {
  FakeClock(DateTime initialUtc)
      : assert(initialUtc.isUtc, 'FakeClock requires a UTC DateTime'),
        _currentUtc = initialUtc.toUtc();

  DateTime _currentUtc;

  @override
  DateTime nowUtc() => _currentUtc;

  /// Moves the fake clock forward (or backward) by [delta].
  void advance(Duration delta) {
    _currentUtc = _currentUtc.add(delta);
  }

  /// Sets the fake clock to an explicit UTC instant.
  void setNowUtc(DateTime utc) {
    assert(utc.isUtc, 'FakeClock requires a UTC DateTime');
    _currentUtc = utc.toUtc();
  }
}
