import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/repositories/notification_repository.dart';
import '../../domain/entities/notification_model.dart';
import '../../core/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:math' as math;

final notificationRepositoryProvider = Provider<NotificationRepository>((ref) {
  return NotificationRepository();
});

final notificationsProvider =
    AsyncNotifierProvider<NotificationNotifier, List<NotificationModel>>(() {
      return NotificationNotifier();
    });

class NotificationNotifier extends AsyncNotifier<List<NotificationModel>> {
  Timer? _pollingTimer;
  Set<int>? _knownIds;
  bool _isRefreshing = false;

  @override
  FutureOr<List<NotificationModel>> build() async {
    // Start polling while app is open (slower interval on Web to avoid main-thread jank)
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(
      kIsWeb ? const Duration(seconds: 45) : const Duration(seconds: 10),
      (_) {
        refreshNotifications();
      },
    );

    // Clean up on dispose
    ref.onDispose(() {
      _pollingTimer?.cancel();
    });

    final repo = ref.read(notificationRepositoryProvider);
    final list = await repo.getNotifications();

    // Seed known IDs on initial load without re-popping banners for past items
    _knownIds = list.map((e) => e.id).toSet();

    // Keep SharedPreferences last_seen_notification_id in sync for mobile background sync
    if (list.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      final highestId = list.map((e) => e.id).reduce(math.max);
      await prefs.setInt('last_seen_notification_id', highestId);
    }

    return list;
  }

  Future<void> refreshNotifications() async {
    if (_isRefreshing) return;
    _isRefreshing = true;
    try {
      final repo = ref.read(notificationRepositoryProvider);
      final list = await repo.getNotifications();

      if (_knownIds == null) {
        // First fetch arrived before build() finished seeding
        _knownIds = list.map((e) => e.id).toSet();
      } else if (list.isNotEmpty) {
        final newNotes = list
            .where((e) => !e.isRead && !_knownIds!.contains(e.id))
            .toList();

        // Mark all fetched IDs as known immediately so overlapping polls never duplicate
        _knownIds!.addAll(list.map((e) => e.id));

        if (newNotes.isNotEmpty) {
          for (final note in newNotes) {
            await NotificationService().showNotification(
              id: note.id,
              title: note.title,
              body: note.message,
            );
          }
        }
      }

      if (list.isNotEmpty) {
        final prefs = await SharedPreferences.getInstance();
        final highestId = list.map((e) => e.id).reduce(math.max);
        await prefs.setInt('last_seen_notification_id', highestId);
      }

      state = AsyncData(list);
    } catch (e, st) {
      state = AsyncError(e, st);
    } finally {
      _isRefreshing = false;
    }
  }

  Future<void> markAllAsRead() async {
    try {
      final repo = ref.read(notificationRepositoryProvider);
      await repo.markAllAsRead();

      if (state.hasValue) {
        final updatedList = state.value!
            .map(
              (n) => NotificationModel(
                id: n.id,
                userId: n.userId,
                title: n.title,
                message: n.message,
                isRead: true,
                createdAt: n.createdAt,
              ),
            )
            .toList();
        state = AsyncData(updatedList);
      }
    } catch (e) {
      // Keep original state on failure
    }
  }

  Future<void> markAsRead(int id) async {
    try {
      final repo = ref.read(notificationRepositoryProvider);
      await repo.markAsRead(id);

      if (state.hasValue) {
        final updatedList = state.value!
            .map(
              (n) => n.id == id
                  ? NotificationModel(
                      id: n.id,
                      userId: n.userId,
                      title: n.title,
                      message: n.message,
                      isRead: true,
                      createdAt: n.createdAt,
                    )
                  : n,
            )
            .toList();
        state = AsyncData(updatedList);
      }
    } catch (e) {
      // Keep original state on failure
    }
  }

  Future<void> clearNotifications() async {
    try {
      final repo = ref.read(notificationRepositoryProvider);
      await repo.clearNotifications();
      // Clear local state immediately
      state = const AsyncData([]);
    } catch (e) {
      // Keep original state on failure
    }
  }

  Future<void> deleteNotification(int id) async {
    try {
      final repo = ref.read(notificationRepositoryProvider);

      // Optimistically remove from state
      if (state.hasValue) {
        final updatedList = state.value!.where((n) => n.id != id).toList();
        state = AsyncData(updatedList);
      }

      await repo.deleteNotification(id);
    } catch (e) {
      // Refresh to restore original state if delete fails
      refreshNotifications();
    }
  }
}
