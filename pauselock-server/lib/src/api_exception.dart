import 'dart:io';

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message, {this.retryAfterSeconds});

  final int statusCode;
  final String message;
  final int? retryAfterSeconds;

  Map<String, dynamic> toJson() => {
        'error': message,
        if (retryAfterSeconds != null) 'retryAfter': retryAfterSeconds,
      };

  @override
  String toString() => 'ApiException($statusCode, $message)';

  static ApiException unauthenticated() =>
      const ApiException(HttpStatus.unauthorized, 'Not authenticated');

  static ApiException forbidden([String message = 'Admin access required']) =>
      ApiException(HttpStatus.forbidden, message);

  static ApiException postRequired() =>
      const ApiException(HttpStatus.methodNotAllowed, 'POST required');
}
