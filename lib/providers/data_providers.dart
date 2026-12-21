import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/messages/message_feed.dart';
import '../data/messages/message_ops.dart';
import '../data/models/index.dart';
import '../data/storage/community_cache.dart';
import 'api_provider.dart';
import 'message_feed_notifier.dart';

export 'selection_providers.dart';

final communityCacheProvider = Provider<CommunityCache>(
  (ref) => FileCommunityCache(),
);

// Shows the last known list from disk right away, then refreshes it from the
// API in the background. Without the disk copy the server rail stays empty for
// a whole round trip on every launch.
class CommunitiesNotifier extends AsyncNotifier<List<Community>> {
  @override
  Future<List<Community>> build() async {
    final scope = ref.watch(sessionScopeProvider);
    final cache = ref.read(communityCacheProvider);
    final cached = await cache.load(scope);
    if (cached != null) {
      unawaited(_refresh(scope, cache));
      return cached;
    }
    final fresh = await _fetch();
    await cache.save(scope, fresh);
    return fresh;
  }

  Future<List<Community>> _fetch() {
    return ref.read(apiClientProvider).getMyCommunities();
  }

  Future<void> _refresh(String scope, CommunityCache cache) async {
    try {
      final fresh = await _fetch();
      await cache.save(scope, fresh);
      if (!ref.mounted) return;
      state = AsyncData(fresh);
    } catch (e) {
      // The cached list stays on screen; the next launch retries.
      debugPrint('Failed to refresh communities: $e');
    }
  }
}

final communitiesProvider =
    AsyncNotifierProvider.autoDispose<CommunitiesNotifier, List<Community>>(
      CommunitiesNotifier.new,
    );

final channelsProvider =
    FutureProvider.autoDispose.family<List<Channel>, String>((
      ref,
      communityId,
    ) async {
      ref.watch(sessionScopeProvider);
      final api = ref.watch(apiClientProvider);
      return api.getChannels(communityId);
    });

// Categories are the folder headers that channels are grouped under in the
// channel list. Fetched alongside channels whenever the list is shown.
final categoriesProvider =
    FutureProvider.autoDispose.family<List<ChannelCategory>, String>((
      ref,
      communityId,
    ) async {
      ref.watch(sessionScopeProvider);
      final api = ref.watch(apiClientProvider);
      return api.getCategories(communityId);
    });

// Per channel unread and mention counts for a community. Drives the unread
// dots in the channel sidebar and the badges on the server rail. Invalidated
// whenever a channel is opened or a message arrives.
final channelUnreadProvider =
    FutureProvider.autoDispose.family<UnreadCounts, String>((
      ref,
      communityId,
    ) async {
      ref.watch(sessionScopeProvider);
      final api = ref.watch(apiClientProvider);
      return api.getChannelUnreadCounts(communityId);
    });

// Live message list for a channel: seeded from REST history, then fed by
// gateway events. One notifier per channel, so switching channels starts a
// fresh subscription and drops the previous one.
class ChannelMessagesNotifier extends MessageFeedNotifier {
  ChannelMessagesNotifier(this.channelId);

  final String channelId;

  @override
  String get streamId => channelId;

  @override
  Future<List<Message>> fetchHistory({String? before}) {
    return ref
        .read(apiClientProvider)
        .getMessages(channelId, limit: kMessagePageSize, before: before);
  }

  @override
  Future<Message> sendRequest(
    String content, {
    String? replyToId,
    List<String>? attachments,
  }) {
    return ref
        .read(apiClientProvider)
        .sendMessage(
          channelId,
          SendMessageRequest(
            content: content,
            replyToId: replyToId,
            attachments: attachments,
          ),
        );
  }

  @override
  Future<Message> editRequest(String messageId, String content) {
    return ref.read(apiClientProvider).editMessage(messageId, content);
  }

  @override
  Future<void> deleteRequest(String messageId) {
    return ref.read(apiClientProvider).deleteMessage(messageId);
  }

  @override
  Future<void> addReactionRequest(String messageId, String emoji) {
    return ref.read(apiClientProvider).addReaction(messageId, emoji);
  }

  @override
  Future<void> removeReactionRequest(String messageId, String emoji) {
    return ref.read(apiClientProvider).removeReaction(messageId, emoji);
  }

  @override
  void handleEvent(WebSocketEvent event) {
    switch (event.type) {
      case WebSocketEventType.messageCreate:
        final message = Message.fromJson(event.data);
        if (message.channelId != channelId) return;
        if (state.messages.any((m) => m.id == message.id)) return;
        setMessages([...state.messages, message]);
      case WebSocketEventType.messageUpdate:
        final message = Message.fromJson(event.data);
        if (message.channelId != channelId) return;
        setMessages(replaceMessage(state.messages, message));
      case WebSocketEventType.messageDelete:
        final data = ChannelMessageDeleteEvent.fromJson(event.data);
        if (data.channelId != channelId) return;
        setMessages(
          state.messages.where((m) => m.id != data.messageId).toList(),
        );
      case WebSocketEventType.reactionAdd:
        final data = ChannelReactionEvent.fromJson(event.data);
        if (data.channelId != channelId) return;
        setMessages(
          updateReaction(
            state.messages,
            messageId: data.messageId,
            emoji: data.emoji,
            userId: data.userId,
            added: true,
            currentUserId: selfId,
          ),
        );
      case WebSocketEventType.reactionRemove:
        final data = ChannelReactionEvent.fromJson(event.data);
        if (data.channelId != channelId) return;
        setMessages(
          updateReaction(
            state.messages,
            messageId: data.messageId,
            emoji: data.emoji,
            userId: data.userId,
            added: false,
            currentUserId: selfId,
          ),
        );
      default:
        return;
    }
  }

  Future<void> setPinned(String messageId, bool pinned) async {
    await ref.read(apiClientProvider).setPinned(messageId, pinned);
    final index = state.messages.indexWhere((m) => m.id == messageId);
    if (index == -1) return;
    final next = [...state.messages];
    next[index] = next[index].copyWith(isPinned: pinned);
    setMessages(next);
  }
}

final channelMessagesProvider = NotifierProvider.autoDispose
    .family<ChannelMessagesNotifier, MessageFeedState, String>(
      ChannelMessagesNotifier.new,
    );
