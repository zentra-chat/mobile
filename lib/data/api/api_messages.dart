import '../models/index.dart';
import 'api_client_base.dart';

extension MessageApi on ApiClient {
  Future<List<Message>> getMessages(
    String channelId, {
    int? limit,
    String? before,
    String? after,
  }) async {
    final query = <String, dynamic>{};
    if (limit != null) query['limit'] = limit.toString();
    if (before != null) query['before'] = before;
    if (after != null) query['after'] = after;

    final data = await requestGet<dynamic>(
      '/messages/channels/$channelId/messages',
      query: query,
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<List<Message>>.fromJson(
      data as Map<String, dynamic>,
      (json) => (json as List<dynamic>)
          .map((item) => Message.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
    return wrapped.data;
  }

  Future<Message> sendMessage(String channelId, SendMessageRequest request) async {
    final data = await requestPost<dynamic>(
      '/messages/channels/$channelId/messages',
      body: request.toJson(),
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<Message>.fromJson(
      data as Map<String, dynamic>,
      (json) => Message.fromJson(json as Map<String, dynamic>),
    );
    return wrapped.data;
  }

  Future<Message> editMessage(String messageId, String content) async {
    final data = await requestPatch<dynamic>(
      '/messages/$messageId',
      body: {'content': content},
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<Message>.fromJson(
      data as Map<String, dynamic>,
      (json) => Message.fromJson(json as Map<String, dynamic>),
    );
    return wrapped.data;
  }

  Future<void> deleteMessage(String messageId) async {
    await requestDelete<dynamic>(
      '/messages/$messageId',
      fromJsonT: (json) => json,
    );
  }

  Future<void> setPinned(String messageId, bool pinned) async {
    if (pinned) {
      await requestPost<dynamic>(
        '/messages/$messageId/pin',
        fromJsonT: (json) => json,
      );
    } else {
      await requestDelete<dynamic>(
        '/messages/$messageId/pin',
        fromJsonT: (json) => json,
      );
    }
  }

  // Reactions

  Future<void> addReaction(String messageId, String emoji) async {
    await requestPost<dynamic>(
      '/messages/$messageId/reactions',
      body: {'emoji': emoji},
      fromJsonT: (json) => json,
    );
  }

  Future<void> removeReaction(String messageId, String emoji) async {
    await requestDelete<dynamic>(
      '/messages/$messageId/reactions/${Uri.encodeComponent(emoji)}',
      fromJsonT: (json) => json,
    );
  }

  Future<void> markChannelRead(String channelId) async {
    await requestPost<dynamic>(
      '/channels/$channelId/read',
      fromJsonT: (json) => json,
    );
  }
}
