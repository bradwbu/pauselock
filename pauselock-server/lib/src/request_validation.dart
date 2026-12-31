import 'dart:io';

import 'api_exception.dart';

String requireString(
  Map<String, dynamic> body,
  String name, {
  int minLength = 1,
  required int maxLength,
  Pattern? pattern,
}) {
  final value = body[name];
  if (value is! String) {
    throw ApiException(HttpStatus.badRequest, '$name must be a string');
  }
  final trimmed = value.trim();
  if (trimmed.length < minLength || value.length > maxLength) {
    throw ApiException(
      HttpStatus.badRequest,
      '$name must contain $minLength-$maxLength characters',
    );
  }
  if (pattern != null && !RegExp(pattern as String).hasMatch(trimmed)) {
    throw ApiException(HttpStatus.badRequest, '$name has an invalid format');
  }
  return trimmed;
}

String? optionalString(
  Map<String, dynamic> body,
  String name, {
  required int maxLength,
  Pattern? pattern,
}) {
  if (!body.containsKey(name) || body[name] == null) return null;
  return requireString(body, name, maxLength: maxLength, pattern: pattern);
}

String requireEmail(Map<String, dynamic> body, String name) {
  final email = requireString(body, name, maxLength: 254).toLowerCase();
  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
    throw ApiException(HttpStatus.badRequest, 'Invalid email address');
  }
  return email;
}

String requireUsername(Map<String, dynamic> body, String name) => requireString(
      body,
      name,
      maxLength: 32,
      pattern: r'^[A-Za-z0-9_.-]+$',
    );

int queryLimit(Map<String, String> query, {int fallback = 20, int max = 100}) {
  final value = query['limit'];
  if (value == null || value.isEmpty) return fallback;
  final parsed = int.tryParse(value);
  if (parsed == null || parsed < 1 || parsed > max) {
    throw ApiException(
        HttpStatus.badRequest, 'limit must be between 1 and $max');
  }
  return parsed;
}

String? querySearch(Map<String, String> query, [String name = 'query']) {
  final value = query[name];
  if (value == null || value.trim().isEmpty) return null;
  if (value.length > 100) {
    throw ApiException(HttpStatus.badRequest, '$name is too long');
  }
  return value.trim();
}

String? querySort(Map<String, String> query, Set<String> allowed) {
  final value = query['sortBy'];
  if (value == null || value.isEmpty) return null;
  if (!allowed.contains(value)) {
    throw const ApiException(HttpStatus.badRequest, 'Invalid sortBy value');
  }
  return value;
}

bool queryBoolean(Map<String, String> query, String name) {
  final value = query[name];
  if (value == null || value.isEmpty) return false;
  if (value == 'true') return true;
  if (value == 'false') return false;
  throw ApiException(HttpStatus.badRequest, '$name must be true or false');
}
