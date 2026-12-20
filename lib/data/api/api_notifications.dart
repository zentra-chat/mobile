import '../models/index.dart';
import 'api_client_base.dart';

extension NotificationApi on ApiClient {
  Future<List<Notification>> getNotifications({
    int page = 1,
    int limit = 50,
  }) async {
    final data = await requestGet<dynamic>(
      '/notifications',
      query: {'page': '$page', 'limit': '$limit'},
      fromJsonT: (json) => json,
    );
    final paginated = PaginatedResponse<Notification>.fromJson(
      data as Map<String, dynamic>,
      (json) => Notification.fromJson(json as Map<String, dynamic>),
    );
    return paginated.data;
  }

  Future<void> markNotificationRead(String id) async {
    await requestPost<dynamic>(
      '/notifications/$id/read',
      fromJsonT: (json) => json,
    );
  }

  Future<void> markAllNotificationsRead() async {
    await requestPost<dynamic>(
      '/notifications/read-all',
      fromJsonT: (json) => json,
    );
  }

  Future<void> deleteNotification(String id) async {
    await requestDelete<dynamic>(
      '/notifications/$id',
      fromJsonT: (json) => json,
    );
  }

  // Push devices

  /// Registers this device so the gateway can deliver notifications while the
  /// app is closed. Safe to call repeatedly, the gateway upserts on token.
  Future<void> registerPushDevice({
    required String platform,
    required String token,
  }) async {
    await requestPost<dynamic>(
      '/push/devices',
      body: {'platform': platform, 'token': token},
      fromJsonT: (json) => json,
    );
  }

  /// Removes a device token, called on logout so the next account signed in on
  /// a shared device receives its own notifications.
  Future<void> unregisterPushDevice(String token) async {
    await requestDelete<dynamic>(
      '/push/devices',
      query: {'token': token},
      fromJsonT: (json) => json,
    );
  }
}
