/// In-memory, per-key login throttling for a single API process.
class LoginRateLimiter {
  LoginRateLimiter({
    this.maxAttempts = 5,
    this.window = const Duration(minutes: 5),
    this.lockout = const Duration(minutes: 15),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final int maxAttempts;
  final Duration window;
  final Duration lockout;
  final DateTime Function() _now;
  final Map<String, _Attempts> _attempts = {};

  int retryAfterSeconds(String key) {
    final attempt = _attempts[key];
    if (attempt == null) return 0;
    final now = _now();
    if (attempt.lockedUntil != null) {
      final remaining = attempt.lockedUntil!.difference(now);
      if (remaining.isNegative || remaining == Duration.zero) {
        _attempts.remove(key);
        return 0;
      }
      return _ceilSeconds(remaining);
    }
    if (now.difference(attempt.windowStartedAt) >= window) {
      _attempts.remove(key);
    }
    return 0;
  }

  int recordFailure(String key) {
    final now = _now();
    final previous = _attempts[key];
    final attempt =
        previous == null || now.difference(previous.windowStartedAt) >= window
            ? _Attempts(now)
            : previous;
    attempt.count++;
    if (attempt.count >= maxAttempts) {
      attempt.lockedUntil = now.add(lockout);
    }
    _attempts[key] = attempt;
    return retryAfterSeconds(key);
  }

  void recordSuccess(String key) => _attempts.remove(key);

  void clear() => _attempts.clear();

  static int _ceilSeconds(Duration duration) =>
      (duration.inMilliseconds / 1000).ceil();
}

class _Attempts {
  _Attempts(this.windowStartedAt);

  final DateTime windowStartedAt;
  int count = 0;
  DateTime? lockedUntil;
}
