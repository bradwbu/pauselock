/// Bounded fixed-window request throttling for a single API process.
class RequestRateLimiter {
  RequestRateLimiter({
    required this.maxAttempts,
    required this.window,
    this.maxEntries = 10000,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    if (maxAttempts < 1 || maxEntries < 1) {
      throw ArgumentError('Limits must be positive');
    }
  }

  final int maxAttempts;
  final Duration window;
  final int maxEntries;
  final DateTime Function() _now;
  final Map<String, _Window> _windows = {};

  /// Returns zero when allowed, otherwise seconds until the window resets.
  int consume(String key) {
    _pruneIfNeeded();
    final now = _now();
    final previous = _windows[key];
    if (previous == null || !now.isBefore(previous.resetAt)) {
      _windows[key] = _Window(now.add(window), 1);
      return maxAttempts == 1 ? _secondsUntil(now.add(window), now) : 0;
    }
    if (previous.count >= maxAttempts) {
      return _secondsUntil(previous.resetAt, now);
    }
    if (previous.count >= maxAttempts) {
      return _secondsUntil(previous.resetAt, now);
    }
    previous.count++;
    return 0;
  }

  int retryAfterSeconds(String key) {
    final previous = _windows[key];
    if (previous == null) return 0;
    final now = _now();
    if (previous.count < maxAttempts || !now.isBefore(previous.resetAt)) {
      return 0;
    }
    return _secondsUntil(previous.resetAt, now);
  }

  void clear() => _windows.clear();

  void _pruneIfNeeded() {
    if (_windows.length < maxEntries) return;
    final now = _now();
    _windows.removeWhere((_, value) => !now.isBefore(value.resetAt));
    if (_windows.length >= maxEntries) {
      final oldest = _windows.entries.reduce(
        (a, b) => a.value.resetAt.isBefore(b.value.resetAt) ? a : b,
      );
      _windows.remove(oldest.key);
    }
  }

  static int _secondsUntil(DateTime resetAt, DateTime now) =>
      (resetAt.difference(now).inMilliseconds / 1000).ceil().clamp(1, 1 << 31);
}

class _Window {
  _Window(this.resetAt, this.count);

  final DateTime resetAt;
  int count;
}
