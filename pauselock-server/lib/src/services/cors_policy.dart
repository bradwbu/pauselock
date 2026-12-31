class CorsPolicy {
  CorsPolicy({
    Set<String> allowedOrigins = const {'https://pauselock.pro'},
    this.allowLocalDevelopment = true,
    this.allowAnyOrigin = false,
  }) : allowedOrigins = Set.unmodifiable(allowedOrigins);

  factory CorsPolicy.fromEnvironment(Map<String, String> environment) {
    final configured = (environment['PAUSELOCK_ALLOWED_ORIGINS'] ?? '')
        .split(',')
        .map((origin) => origin.trim())
        .where((origin) => origin.isNotEmpty)
        .toSet();
    return CorsPolicy(
      allowedOrigins: configured.isEmpty
          ? const {'https://pauselock.pro'}
          : configured.map(_validateOrigin).toSet(),
      allowLocalDevelopment: environment['PAUSELOCK_ENV'] != 'production',
      allowAnyOrigin: configured.contains('*'),
    );
  }

  final Set<String> allowedOrigins;
  final bool allowLocalDevelopment;
  final bool allowAnyOrigin;

  bool isAllowed(String? origin) {
    if (origin == null || origin.isEmpty) return true;
    if (allowAnyOrigin) return true;
    if (allowedOrigins.contains(origin)) return true;
    if (!allowLocalDevelopment) return false;
    final uri = Uri.tryParse(origin);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        (uri.host == 'localhost' || uri.host == '127.0.0.1') &&
        uri.path.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        uri.userInfo.isEmpty;
  }

  String? allowOriginHeader(String? origin) {
    if (origin == null || origin.isEmpty || !isAllowed(origin)) return null;
    return allowAnyOrigin ? '*' : origin;
  }

  static String _validateOrigin(String origin) {
    if (origin == '*') return origin;
    final uri = Uri.tryParse(origin);
    if (uri == null ||
        !(uri.scheme == 'https' ||
            (uri.scheme == 'http' &&
                (uri.host == 'localhost' || uri.host == '127.0.0.1'))) ||
        uri.path.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty) {
      throw FormatException('Invalid CORS origin: $origin');
    }
    return origin;
  }
}
