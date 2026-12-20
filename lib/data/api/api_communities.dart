import '../models/index.dart';
import 'api_client_base.dart';

extension CommunityApi on ApiClient {
  Future<List<Community>> getMyCommunities() async {
    final data = await requestGet<dynamic>(
      '/communities',
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<List<Community>>.fromJson(
      data as Map<String, dynamic>,
      (json) => (json as List<dynamic>)
          .map((item) => Community.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
    return wrapped.data;
  }

  // Members and roles feed mention rendering and author name colours.

  Future<List<CommunityMember>> getCommunityMembers(
    String communityId, {
    int limit = 100,
  }) async {
    final data = await requestGet<dynamic>(
      '/communities/$communityId/members',
      query: {'page': '1', 'pageSize': limit.toString()},
      fromJsonT: (json) => json,
    );
    final paginated = PaginatedResponse<CommunityMember>.fromJson(
      data as Map<String, dynamic>,
      (json) => CommunityMember.fromJson(json as Map<String, dynamic>),
    );
    return paginated.data;
  }

  Future<List<Role>> getRoles(String communityId) async {
    final data = await requestGet<dynamic>(
      '/communities/$communityId/roles',
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<List<Role>>.fromJson(
      data as Map<String, dynamic>,
      (json) => (json as List<dynamic>)
          .map((item) => Role.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
    return wrapped.data;
  }

  // Channels

  Future<List<Channel>> getChannels(String communityId) async {
    final data = await requestGet<dynamic>(
      '/channels/communities/$communityId/channels',
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<List<Channel>>.fromJson(
      data as Map<String, dynamic>,
      (json) => (json as List<dynamic>)
          .map((item) => Channel.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
    return wrapped.data;
  }

  Future<Channel> createChannel(
    String communityId, {
    required String name,
    String type = 'text',
    String? topic,
    String? categoryId,
    bool isNsfw = false,
    int slowmodeSeconds = 0,
    Map<String, dynamic> metadata = const {},
  }) async {
    final body = <String, dynamic>{
      'name': name,
      'type': type,
      'topic': topic,
      'categoryId': categoryId,
      'isNsfw': isNsfw,
      'slowmodeSeconds': slowmodeSeconds,
      'metadata': metadata,
    };
    final data = await requestPost<dynamic>(
      '/channels/communities/$communityId/channels',
      body: body,
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<Channel>.fromJson(
      data as Map<String, dynamic>,
      (json) => Channel.fromJson(json as Map<String, dynamic>),
    );
    return wrapped.data;
  }

  Future<Channel> updateChannel(
    String channelId, {
    String? name,
    String? categoryId,
  }) async {
    final body = <String, dynamic>{
      'name': ?name,
      'categoryId': ?categoryId,
    };
    final data = await requestPatch<dynamic>(
      '/channels/$channelId',
      body: body,
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<Channel>.fromJson(
      data as Map<String, dynamic>,
      (json) => Channel.fromJson(json as Map<String, dynamic>),
    );
    return wrapped.data;
  }

  // Categories (channel folders)

  Future<List<ChannelCategory>> getCategories(String communityId) async {
    final data = await requestGet<dynamic>(
      '/channels/communities/$communityId/categories',
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<List<ChannelCategory>>.fromJson(
      data as Map<String, dynamic>,
      (json) => (json as List<dynamic>)
          .map((item) => ChannelCategory.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
    return wrapped.data;
  }

  Future<ChannelCategory> createCategory(
    String communityId,
    String name,
  ) async {
    final data = await requestPost<dynamic>(
      '/channels/communities/$communityId/categories',
      body: {'name': name},
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<ChannelCategory>.fromJson(
      data as Map<String, dynamic>,
      (json) => ChannelCategory.fromJson(json as Map<String, dynamic>),
    );
    return wrapped.data;
  }

  Future<ChannelCategory> updateCategory(
    String categoryId,
    String name,
  ) async {
    final data = await requestPatch<dynamic>(
      '/channels/categories/$categoryId',
      body: {'name': name},
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<ChannelCategory>.fromJson(
      data as Map<String, dynamic>,
      (json) => ChannelCategory.fromJson(json as Map<String, dynamic>),
    );
    return wrapped.data;
  }

  Future<void> deleteCategory(String categoryId) async {
    await requestDelete<dynamic>(
      '/channels/categories/$categoryId',
      fromJsonT: (json) => json,
    );
  }

  Future<UnreadCounts> getChannelUnreadCounts(String communityId) async {
    final data = await requestGet<dynamic>(
      '/channels/communities/$communityId/unread',
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<UnreadCounts>.fromJson(
      data as Map<String, dynamic>,
      (json) => UnreadCounts.fromJson(json as Map<String, dynamic>),
    );
    return wrapped.data;
  }
}
