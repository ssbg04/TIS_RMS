import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/repositories/user_repository.dart';
import '../../domain/entities/system_user.dart';

final userRepositoryProvider = Provider<UserRepository>(
  (ref) => UserRepository(),
);

final usersProvider = AsyncNotifierProvider<UsersNotifier, List<SystemUser>>(
  () {
    return UsersNotifier();
  },
);

final userSearchQueryProvider = StateProvider<String>((ref) => '');

class UsersNotifier extends AsyncNotifier<List<SystemUser>> {
  @override
  Future<List<SystemUser>> build() async {
    return await ref.read(userRepositoryProvider).getUsers();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(userRepositoryProvider).getUsers(),
    );
  }

  /// Returns the generated temporary password to display once.
  Future<String> createUser({
    required String username,
    String? password,
    required String firstName,
    String? middleName,
    required String lastName,
    String? extension,
    required String role,
    String? email,
    String? phone,
  }) async {
    try {
      final tempPassword = await ref
          .read(userRepositoryProvider)
          .createUser(
            username: username,
            password: password,
            firstName: firstName,
            middleName: middleName,
            lastName: lastName,
            extension: extension,
            role: role,
            email: email,
            phone: phone,
          );
      await refresh();
      return tempPassword;
    } catch (e) {
      rethrow;
    }
  }

  Future<bool> updateUser({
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
      await ref
          .read(userRepositoryProvider)
          .updateUser(
            id: id,
            firstName: firstName,
            middleName: middleName,
            lastName: lastName,
            extension: extension,
            role: role,
            email: email,
            phone: phone,
          );
      await refresh();
      return true;
    } catch (e) {
      rethrow;
    }
  }

  Future<String> resetPassword(
    int id, {
    required String adminPassword,
    int expirationMinutes = 15,
  }) async {
    try {
      final message = await ref
          .read(userRepositoryProvider)
          .resetPassword(
            id,
            adminPassword: adminPassword,
            expirationMinutes: expirationMinutes,
          );
      return message;
    } catch (e) {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> remindTeachers() async {
    try {
      final res = await ref.read(userRepositoryProvider).remindTeachers();
      return res;
    } catch (e) {
      rethrow;
    }
  }

  Future<Map<String, dynamic>> validateEmail(String email) async {
    try {
      final res = await ref.read(userRepositoryProvider).validateEmail(email);
      return res;
    } catch (e) {
      rethrow;
    }
  }

  Future<bool> deleteUser(
    int id, {
    required String reason,
    required String password,
  }) async {
    try {
      // ✅ Pass the reason and password down to the repository!
      await ref
          .read(userRepositoryProvider)
          .deleteUser(id, reason: reason, password: password);

      await refresh();
      return true;
    } catch (e) {
      rethrow;
    }
  }

  /// Toggles is_active for a user. Returns the new active state.
  Future<bool> toggleStatus(int id) async {
    try {
      final newActive =
          await ref.read(userRepositoryProvider).toggleStatus(id);
      await refresh();
      return newActive;
    } catch (e) {
      rethrow;
    }
  }

  void _updateCachedUserAvatar(
    int userId, {
    String? avatarUrl,
    bool clearAvatar = false,
  }) {
    final current = state.valueOrNull;
    if (current == null) {
      ref.invalidateSelf();
      return;
    }
    state = AsyncValue.data([
      for (final user in current)
        if (user.id == userId)
          user.copyWith(avatarUrl: avatarUrl, clearAvatar: clearAvatar)
        else
          user,
    ]);
  }

  Future<String?> updateUserAvatarFile(int userId, File file) async {
    final avatarUrl = await ref
        .read(userRepositoryProvider)
        .updateUserAvatarFile(userId, file);
    _updateCachedUserAvatar(
      userId,
      avatarUrl: avatarUrl,
      clearAvatar: avatarUrl == null || avatarUrl.isEmpty,
    );
    return avatarUrl;
  }

  Future<String?> setUserAvatarPreset(int userId, String presetId) async {
    final avatarUrl = await ref
        .read(userRepositoryProvider)
        .setUserAvatarPreset(userId, presetId);
    final effectiveUrl = avatarUrl ?? presetId;
    _updateCachedUserAvatar(userId, avatarUrl: effectiveUrl);
    return effectiveUrl;
  }

  Future<void> removeUserAvatar(int userId) async {
    await ref.read(userRepositoryProvider).removeUserAvatar(userId);
    _updateCachedUserAvatar(userId, clearAvatar: true);
  }
}
