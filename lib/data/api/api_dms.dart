import '../models/index.dart';
import 'api_client_base.dart';

extension DmApi on ApiClient {
  Future<List<DMConversation>> getDmConversations() async {
    final data = await requestGet<dynamic>(
      '/dms/conversations',
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<List<RawDmConversation>>.fromJson(
      data as Map<String, dynamic>,
      (json) => (json as List<dynamic>)
          .map((item) => RawDmConversation.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
    return wrapped.data.map(mapDmConversation).toList();
  }

  Future<DMConversation> createDmConversation(String userId) async {
    final data = await requestPost<dynamic>(
      '/dms/conversations',
      body: {'userId': userId},
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<RawDmConversation>.fromJson(
      data as Map<String, dynamic>,
      (json) => RawDmConversation.fromJson(json as Map<String, dynamic>),
    );
    return mapDmConversation(wrapped.data);
  }

  Future<List<Message>> getDmMessages(
    String conversationId, {
    int? limit,
    String? before,
    String? after,
  }) async {
    final query = <String, dynamic>{};
    if (limit != null) query['limit'] = limit.toString();
    if (before != null) query['before'] = before;
    if (after != null) query['after'] = after;

    final data = await requestGet<dynamic>(
      '/dms/conversations/$conversationId/messages',
      query: query,
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<List<RawDmMessage>>.fromJson(
      data as Map<String, dynamic>,
      (json) => (json as List<dynamic>)
          .map((item) => RawDmMessage.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
    return wrapped.data.map(mapDmMessage).toList();
  }

  Future<Message> sendDmMessage(
    String conversationId,
    String content, {
    String? replyToId,
    List<String>? attachments,
  }) async {
    final body = <String, dynamic>{'content': content};
    if (replyToId != null) body['replyToId'] = replyToId;
    if (attachments != null) body['attachments'] = attachments;
    final data = await requestPost<dynamic>(
      '/dms/conversations/$conversationId/messages',
      body: body,
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<RawDmMessage>.fromJson(
      data as Map<String, dynamic>,
      (json) => RawDmMessage.fromJson(json as Map<String, dynamic>),
    );
    return mapDmMessage(wrapped.data);
  }

  Future<void> markDmRead(String conversationId) async {
    await requestPost<dynamic>(
      '/dms/conversations/$conversationId/read',
      fromJsonT: (json) => json,
    );
  }

  Future<Message> editDmMessage(String messageId, String content) async {
    final data = await requestPatch<dynamic>(
      '/dms/messages/$messageId',
      body: {'content': content},
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<RawDmMessage>.fromJson(
      data as Map<String, dynamic>,
      (json) => RawDmMessage.fromJson(json as Map<String, dynamic>),
    );
    return mapDmMessage(wrapped.data);
  }

  Future<void> deleteDmMessage(String messageId) async {
    await requestDelete<dynamic>(
      '/dms/messages/$messageId',
      fromJsonT: (json) => json,
    );
  }

  Future<void> addDmReaction(String messageId, String emoji) async {
    await requestPost<dynamic>(
      '/dms/messages/$messageId/reactions',
      body: {'emoji': emoji},
      fromJsonT: (json) => json,
    );
  }

  Future<void> removeDmReaction(String messageId, String emoji) async {
    await requestDelete<dynamic>(
      '/dms/messages/$messageId/reactions/${Uri.encodeComponent(emoji)}',
      fromJsonT: (json) => json,
    );
  }
}
