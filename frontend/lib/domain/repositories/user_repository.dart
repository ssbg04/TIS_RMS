import 'dart:io';
import 'package:dio/dio.dart';
import '../../core/network/api_constants.dart';
import '../entities/system_user.dart';

class UserRepository {
  final Dio _dio = ApiConstants.createDio();
  Future<Options> _getAuthOptions() async {
    final token = await ApiConstants.getAuthToken();
    return Options(headers: {'Authorization': 'Bearer $token'});
  }

  Future<List<SystemUser>> getUsers() async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.get('/users', options: options);
      return (response.data as List)
          .map((u) => SystemUser.fromJson(u))
          .toList();
    } on DioException catch (e) {
      throw Exception(e.response?.data['message'] ?? 'Failed to fetch users.');
    }
  }

  /// Creates a user and returns the temporary plaintext password (shown once only).
  Future<String> createUser({
    required String username,
    String? password, // optional — backend auto-generates if omitted
    required String firstName,
    String? middleName,
    required String lastName,
    String? extension,
    required String role,
    String? email,
    String? phone,
  }) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.post(
        '/users',
        options: options,
        data: {
          'username': username,
          if (password != null && password.isNotEmpty) 'password': password,
          'firstName': firstName,
          'middleName': middleName,
          'lastName': lastName,
          'extension': extension,
          'role': role,
          'email': email,
          'phone': phone,
        },
      );
      final tempPass = response.data['temporaryPassword'];
      if (tempPass == null) {
        throw Exception('No temporary password in response.');
      }
      return tempPass as String;
    } on DioException catch (e) {
      throw Exception(e.response?.data['message'] ?? 'Failed to create user.');
    }
  }

  Future<void> updateUser({
    required int id,
    required String firstName,
    String? middleName,
    required String lastName,
    String? extension,
    required String role,
    String? email,
    String? phone,
  }) async {
    try {
      final options = await _getAuthOptions();
      await _dio.put(
        '/users/$id',
        options: options,
        data: {
          'firstName': firstName,
          'middleName': middleName,
          'lastName': lastName,
          'extension': extension,
          'role': role,
          'email': email,
          'phone': phone,
        },
      );
    } on DioException catch (e) {
      throw Exception(e.response?.data['message'] ?? 'Failed to update user.');
    }
  }

  Future<String> resetPassword(
    int id, {
    required String adminPassword,
    int expirationMinutes = 15,
  }) async {
    try {
      final options = await _getAuthOptions();
      final res = await _dio.put(
        '/users/$id/reset-password',
        options: options,
        data: {
          'adminPassword': adminPassword,
          'expirationMinutes': expirationMinutes,
        },
      );
      return res.data['message'] ?? 'Password reset link sent successfully.';
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Failed to reset password.',
      );
    }
  }

  Future<Map<String, dynamic>> remindTeachers() async {
    try {
      final options = await _getAuthOptions();
      final res = await _dio.post('/users/remind-teachers', options: options);
      return (res.data as Map).cast<String, dynamic>();
    } on DioException catch (e) {
      throw Exception(
        e.response?.data?['message'] ?? 'Failed to send teacher reminders.',
      );
    }
  }

  Future<Map<String, dynamic>> validateEmail(String email) async {
    try {
      final options = await _getAuthOptions();
      final res = await _dio.post(
        '/users/validate-email',
        options: options,
        data: {'email': email},
      );
      return (res.data as Map).cast<String, dynamic>();
    } on DioException catch (e) {
      throw Exception(
        e.response?.data?['message'] ??
            e.response?.data?['reason'] ??
            'Failed to validate email address.',
      );
    }
  }

  Future<void> deleteUser(
    int id, {
    required String reason,
    required String password,
  }) async {
    try {
      final options = await _getAuthOptions();

      // ✅ Send the reason and password in the request body
      await _dio.delete(
        '/users/$id',
        options: options,
        data: {'reason': reason, 'password': password},
      );
    } on DioException catch (e) {
      throw Exception(e.response?.data['message'] ?? 'Failed to delete user.');
    }
  }

  Future<bool> toggleStatus(int id) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.put('/users/$id/status', options: options);
      return (response.data['is_active'] as int) == 1;
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['message'] ?? 'Failed to update user status.',
      );
    }
  }

  String? _extractAvatarUrl(dynamic data) {
    if (data is Map) {
      return (data['avatar_url'] ?? data['avatarUrl']) as String?;
    }
    return null;
  }

  Future<String?> updateUserAvatarFile(int userId, File file) async {
    try {
      final options = await _getAuthOptions();
      final fileName = file.path.split(RegExp(r'[/\\]')).last;
      final formData = FormData.fromMap({
        'avatar': await MultipartFile.fromFile(file.path, filename: fileName),
      });
      final response = await _dio.post(
        '/users/$userId/avatar',
        data: formData,
        options: options.copyWith(contentType: Headers.multipartFormDataContentType),
      );
      return _extractAvatarUrl(response.data);
    } on DioException catch (e) {
      throw Exception(
        ApiConstants.extractErrorMessage(e, 'Failed to upload user avatar.'),
      );
    }
  }

  Future<String?> setUserAvatarPreset(int userId, String presetId) async {
    try {
      final options = await _getAuthOptions();
      final response = await _dio.post(
        '/users/$userId/avatar',
        data: {'preset': presetId},
        options: options,
      );
      return _extractAvatarUrl(response.data);
    } on DioException catch (e) {
      throw Exception(
        ApiConstants.extractErrorMessage(e, 'Failed to set user avatar preset.'),
      );
    }
  }

  Future<void> removeUserAvatar(int userId) async {
    try {
      final options = await _getAuthOptions();
      await _dio.post(
        '/users/$userId/avatar',
        data: {'remove': true},
        options: options,
      );
    } on DioException catch (e) {
      throw Exception(
        ApiConstants.extractErrorMessage(e, 'Failed to remove user avatar.'),
      );
    }
  }
}
