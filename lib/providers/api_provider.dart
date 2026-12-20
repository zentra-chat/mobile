import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/api/api_client.dart';
import '../data/storage/token_storage.dart';
import '../data/ws/websocket_client.dart';
import 'auth_provider.dart';
import 'instance_provider.dart';

export '../data/api/api_client.dart';

final tokenStorageProvider = Provider<TokenStorage>((ref) => SecureTokenStorage());

/// Identity of the signed-in session and the backend it points at. Data
/// providers watch this so logout and instance switches dispose cached state.
final sessionScopeProvider = Provider<String>((ref) {
  final instanceId = ref.watch(activeInstanceIdProvider) ?? '';
  final userId = ref.watch(
    authProvider.select((state) => state.session?.user.id),
  ) ?? '';
  return '$instanceId:$userId';
});

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    getBaseUrl: () => ref.read(instanceProvider).apiBaseUrl,
    getAccessToken: () => ref.read(authProvider).session?.accessToken,
    onUnauthorized: () => ref.read(authProvider.notifier).refreshSession(),
  );
});

final websocketProvider = Provider<WebSocketClient>((ref) {
  return WebSocketClient(
    getWsUrl: () => ref.read(instanceProvider).wsUrl,
    getAccessToken: () => ref.read(authProvider).session?.accessToken,
  );
});
