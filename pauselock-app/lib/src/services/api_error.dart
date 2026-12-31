import 'dart:convert';

import 'package:http/http.dart' as http;

/// Converts transport and API failures into safe user-facing error maps.
Map<String, dynamic> apiErrorResponse(http.Response response) {
  if (response.statusCode == 401) {
    return {
      'error': 'Session expired. Please log in again.',
      'auth_error': true,
      'statusCode': response.statusCode,
    };
  }
  String message;
  try {
    final body = jsonDecode(response.body);
    message = body is Map && body['error'] is String
        ? body['error'] as String
        : 'The server returned an unexpected response.';
  } on FormatException {
    message = 'The server returned an unexpected response.';
  }
  return {
    'error': message,
    'statusCode': response.statusCode,
    if (response.statusCode == 429)
      'retryAfter': int.tryParse(response.headers['Retry-After'] ?? ''),
  };
}

Map<String, dynamic> apiExceptionResponse(Object error) => {
      'error':
          'Unable to connect to Pauselock. Check your connection and try again.',
      'network_error': true,
    };
