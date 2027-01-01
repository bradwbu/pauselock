import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:pauselock_app/src/services/api_error.dart';
import 'package:pauselock_app/src/services/local_storage_service.dart';

class AuthService {
  static Map<String, dynamic>? _currentUser;
  static String? _token;
  static http.Client _client = http.Client();
  static Uri Function(String path)? _uriBuilder;

  static void configureForTesting({
    http.Client? client,
    Uri Function(String path)? uriBuilder,
  }) {
    if (client != null) {
      _client.close();
      _client = client;
    }
    _uriBuilder = uriBuilder;
  }

  static void resetForTesting() {
    _token = null;
    _currentUser = null;
    _uriBuilder = null;
    _client.close();
    _client = http.Client();
  }

  static Map<String, dynamic>? get currentUser => _currentUser;
  static String? get token => _token;
  static bool get isLoggedIn => _token != null && _currentUser != null;
  static bool get isAdmin =>
      _currentUser?['role'] == 'admin' || _currentUser?['role'] == 'moderator';
  static bool get isAdminRole => _currentUser?['role'] == 'admin';

  static void initialize() {
    _token = LocalStorageService.getAuthToken();
    _currentUser = LocalStorageService.getAuthUser();
  }

  static Future<Map<String, dynamic>> register(
      String email, String username, String password,
      {String firstName = '', String lastName = ''}) async {
    final result = await _postJson('/auth/register', {
      'email': email,
      'username': username,
      'password': password,
      'firstName': firstName,
      'lastName': lastName,
    });
    if (result is Map && result['token'] != null) {
      _token = result['token']['token'];
      _currentUser = Map<String, dynamic>.from(result['user'] as Map);
      LocalStorageService.saveAuthToken(_token!);
      LocalStorageService.saveAuthUser(_currentUser!);
    }
    return result is Map
        ? Map<String, dynamic>.from(result)
        : {'error': 'Registration failed'};
  }

  static Future<Map<String, dynamic>> login(
      String emailOrUsername, String password) async {
    final result = await _postJson('/auth/login', {
      'emailOrUsername': emailOrUsername,
      'password': password,
    });
    if (result is Map && result['token'] != null) {
      _token = result['token']['token'];
      _currentUser = Map<String, dynamic>.from(result['user'] as Map);
      LocalStorageService.saveAuthToken(_token!);
      LocalStorageService.saveAuthUser(_currentUser!);
    }
    return result is Map
        ? Map<String, dynamic>.from(result)
        : {'error': 'Login failed'};
  }

  static Future<void> logout() async {
    try {
      await _postJson('/auth/logout', {});
    } catch (_) {}
    _token = null;
    _currentUser = null;
    LocalStorageService.clearAuth();
  }

  static Future<Map<String, dynamic>?> refreshProfile() async {
    if (_token == null) return null;
    try {
      final result = await _getJson('/auth/me');
      if (result is Map && result['error'] == null) {
        _currentUser = Map<String, dynamic>.from(result);
        LocalStorageService.saveAuthUser(_currentUser!);
        return _currentUser;
      }
    } catch (_) {}
    return null;
  }

  static Future<Map<String, dynamic>> updateProfile(
      {String? username,
      String? email,
      String? firstName,
      String? lastName}) async {
    final body = <String, dynamic>{};
    if (username != null) body['username'] = username;
    if (email != null) body['email'] = email;
    if (firstName != null) body['firstName'] = firstName;
    if (lastName != null) body['lastName'] = lastName;
    final result = await _postJson('/auth/update-profile', body);
    if (result is Map && result['error'] == null) {
      _currentUser = Map<String, dynamic>.from(result);
      LocalStorageService.saveAuthUser(_currentUser!);
    }
    return result is Map
        ? Map<String, dynamic>.from(result)
        : {'error': 'Update failed'};
  }

  static Future<Map<String, dynamic>> changePassword(
      String oldPassword, String newPassword) async {
    return await _postJson('/auth/change-password', {
      'oldPassword': oldPassword,
      'newPassword': newPassword,
    });
  }

  static Future<Map<String, dynamic>> linkSteam(int steamAccountId) async {
    final result = await _postJson('/auth/link-steam', {
      'steamAccountId': steamAccountId,
    });
    if (result is Map && result['success'] == true) {
      _currentUser?['steamAccountId'] = steamAccountId;
      LocalStorageService.saveAuthUser(_currentUser!);
    }
    return result is Map
        ? Map<String, dynamic>.from(result)
        : {'error': 'Link failed'};
  }

  static Future<Map<String, dynamic>> unlinkSteam() async {
    final result = await _postJson('/auth/unlink-steam', {});
    if (result is Map && result['success'] == true) {
      _currentUser?['steamAccountId'] = null;
      LocalStorageService.saveAuthUser(_currentUser!);
    }
    return result is Map
        ? Map<String, dynamic>.from(result)
        : {'error': 'Unlink failed'};
  }

  static Future<Map<String, dynamic>?> getPublicProfile(int userId) async {
    final result = await _getJson('/user/profile/$userId');
    if (result is Map && result['error'] == null) {
      return Map<String, dynamic>.from(result);
    }
    return null;
  }

  static Future<List<dynamic>> getUsers() async {
    final result = await _getJson('/admin/users');
    if (result is List) return result;
    return <dynamic>[];
  }

  static Future<Map<String, dynamic>> updateUserRole(
      int userId, String role) async {
    return await _postJson('/admin/update-role', {
      'userId': userId,
      'role': role,
    });
  }

  static Future<Map<String, dynamic>> deleteUser(int userId) async {
    return await _postJson('/admin/delete-user', {
      'userId': userId,
    });
  }

  static Future<List<dynamic>> getAnnouncements() async {
    final result = await _getJson('/announcements');
    if (result is List) return result;
    return <dynamic>[];
  }

  static Future<List<dynamic>> getAdminAnnouncements() async {
    final result = await _getJson('/admin/announcements');
    if (result is List) return result;
    return <dynamic>[];
  }

  static Future<Map<String, dynamic>> createAnnouncement(
      String message, String type) async {
    return await _postJson('/admin/announcements/create', {
      'message': message,
      'type': type,
    });
  }

  static Future<Map<String, dynamic>> updateAnnouncement(int id,
      {String? message, String? type, bool? enabled}) async {
    return await _postJson('/admin/announcements/update', {
      'id': id,
      if (message != null) 'message': message,
      if (type != null) 'type': type,
      if (enabled != null) 'enabled': enabled,
    });
  }

  static Future<Map<String, dynamic>> deleteAnnouncement(int id) async {
    return await _postJson('/admin/announcements/delete', {
      'id': id,
    });
  }

  static Future<Map<String, dynamic>> getCuratedBuildDocument() async {
    final result = await _getJson('/admin/curated-builds');
    if (result is! Map<String, dynamic> || result['builds'] is! List) {
      throw const FormatException('Could not load the curated build catalog.');
    }
    return result;
  }

  static Future<Map<String, dynamic>> saveCuratedBuildDocument(
      Map<String, dynamic> document) async {
    final result =
        await _postJson('/admin/curated-builds', {'document': document});
    if (result is! Map<String, dynamic> || result['builds'] is! List) {
      throw FormatException(result is Map
          ? '${result['error'] ?? 'Could not save the curated build catalog.'}'
          : 'Could not save the curated build catalog.');
    }
    return result;
  }

  static Future<dynamic> _getJson(String path) async {
    try {
      final uri = _buildUri(path);
      final headers = <String, String>{
        'Accept': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };
      final response = await _client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        _token = null;
        _currentUser = null;
        await LocalStorageService.clearAuth();
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return apiErrorResponse(response);
      }
      return jsonDecode(response.body);
    } catch (error) {
      return apiExceptionResponse(error);
    }
  }

  static Future<dynamic> _postJson(
      String path, Map<String, dynamic> body) async {
    try {
      final uri = _buildUri(path);
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };
      final response = await _client
          .post(uri, headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        _token = null;
        _currentUser = null;
        await LocalStorageService.clearAuth();
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return apiErrorResponse(response);
      }
      return jsonDecode(response.body);
    } catch (error) {
      return apiExceptionResponse(error);
    }
  }

  static Uri _buildUri(String path) {
    if (_uriBuilder != null) return _uriBuilder!(path);
    final base = Uri.base;
    String baseApi;
    if (base.host == 'localhost' || base.host == '127.0.0.1') {
      baseApi = 'http://localhost:8080';
    } else {
      baseApi = '${base.origin}/api';
    }
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;
    return Uri.parse('$baseApi/$cleanPath');
  }
}
