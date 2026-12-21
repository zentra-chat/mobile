import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/messages/message_feed.dart';
import '../data/messages/message_ops.dart';
import '../data/models/index.dart';
import 'api_provider.dart';
import 'auth_provider.dart';
import 'message_feed_notifier.dart';
import 'selection_providers.dart';

export 'selection_providers.dart';

/// Loading and error state for the direct message conversation list.
class DmConversationsState {
  final List<DMConversation> conversations;
  final bool isLoading;
  final String? error;

  const DmConversationsState({
    this.conversations = const [],
    this.isLoading = true,
    this.error,
  });

  static const Object _unset = Object();

  DmConversationsState copyWith({
    List<DMConversation>? conversations,
    bool? isLoading,
    Object? error = _unset,
  }) {
    return DmConversationsState(
      conversations: conversations ?? this.conversations,
      isLoading: isLoading ?? this.isLoading,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }
}

/// Direct message conversations, newest activity first. The list stays live
/// through the gateway so a new message updates the preview and the unread
/// badge without a refetch.
class DmConversationsNotifier extends Notifier<DmConversationsState> {
  bool _disposed = false;
  int _generation = 0;

  @override
  DmConversationsState build() {
    ref.watch(sessionScopeProvider);
    _disposed = false;
    _load(initial: true);
    final subscription = ref
        .read(websocketProvider)
        .events
        .listen(_handleEvent);
    ref.onDispose(() {
      _disposed = true;
      _generation++;
      subscription.cancel();
    });
    return const DmConversationsState();
  }

  Future<void> _load({bool initial = false}) async {
    final generation = ++_generation;
    if (!initial) state = state.copyWith(isLoading: true, error: null);
    try {
      final conversations = await ref
          .read(apiClientProvider)
          .getDmConversations();
      if (_disposed || generation != _generation) return;
      state = DmConversationsState(
        conversations: conversations,
        isLoading: false,
      );
    } catch (e) {
      debugPrint('Failed to load DM conversations: $e');
      if (_disposed || generation != _generation) return;
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to load conversations',
      );
    }
  }

  Future<void> refresh() => _load();

  void _handleEvent(WebSocketEvent event) {
    try {
      final selfId = ref.read(authProvider).session?.user.id ?? '';
      switch (event.type) {
        case WebSocketEventType.dmMessageCreate:
          final message = mapDmMessage(RawDmMessage.fromJson(event.data));
          _applyMessage(message, selfId: selfId, isNew: true);
        case WebSocketEventType.dmMessageUpdate:
          final message = mapDmMessage(RawDmMessage.fromJson(event.data));
          _applyMessage(message, selfId: selfId, isNew: false);
        case WebSocketEventType.dmMessageDelete:
          final data = DmMessageDeleteEvent.fromJson(event.data);
          final conversations = state.conversations;
          final index = conversations.indexWhere(
            (c) => c.id == data.conversationId,
          );
          if (index == -1) return;
          final next = [...conversations];
          next[index] = next[index].copyWith(
            lastMessage: next[index].lastMessage?.id == data.messageId
                ? null
                : next[index].lastMessage,
          );
          state = state.copyWith(conversations: next);
        default:
          return;
      }
    } catch (e) {
      debugPrint('Failed to handle DM event ${event.type}: $e');
    }
  }

  void _applyMessage(
    Message message, {
    required String selfId,
    required bool isNew,
  }) {
    final conversations = state.conversations;
    final index = conversations.indexWhere((c) => c.id == message.channelId);
    final isOpen = ref.read(selectedConversationIdProvider) == message.channelId;
    final isMine = message.authorId == selfId;

    if (index == -1) {
      // A conversation opened on another device, or a DM from someone new.
      unawaited(_reloadAfterUnknownConversation(message.channelId));
      return;
    }

    final existing = conversations[index];
    // Only a new message raises the unread count; an edit does not.
    final unread = !isNew || isOpen || isMine
        ? existing.unreadCount
        : existing.unreadCount + 1;
    final next = [...conversations];
    next[index] = existing.copyWith(
      lastMessage: message,
      unreadCount: unread,
    );
    next.sort((a, b) {
      final aTime = a.lastMessage?.createdAt ?? a.updatedAt;
      final bTime = b.lastMessage?.createdAt ?? b.updatedAt;
      return bTime.compareTo(aTime);
    });
    state = state.copyWith(conversations: next);
  }

  Future<void> _reloadAfterUnknownConversation(String conversationId) async {
    final before = state.conversations.length;
    await _load();
    if (state.conversations.length == before) {
      debugPrint('Unknown DM conversation $conversationId could not be loaded');
    }
  }

  void markRead(String conversationId) {
    final conversations = state.conversations;
    final index = conversations.indexWhere((c) => c.id == conversationId);
    if (index == -1 || conversations[index].unreadCount == 0) return;
    final next = [...conversations];
    next[index] = next[index].copyWith(unreadCount: 0);
    state = state.copyWith(conversations: next);
  }

  Future<DMConversation> openWith(User user) async {
    final generation = _generation;
    final conversation = await ref
        .read(apiClientProvider)
        .createDmConversation(user.id);
    if (_disposed || generation != _generation) return conversation;
    if (!state.conversations.any((c) => c.id == conversation.id)) {
      state = state.copyWith(
        conversations: [conversation, ...state.conversations],
      );
    }
    return conversation;
  }
}

final dmConversationsProvider = NotifierProvider.autoDispose<
  DmConversationsNotifier,
  DmConversationsState
>(DmConversationsNotifier.new);

/// Live message list for a direct message conversation.
class DmMessagesNotifier extends MessageFeedNotifier {
  DmMessagesNotifier(this.conversationId);

  final String conversationId;

  @override
  String get streamId => conversationId;

  @override
  Future<List<Message>> fetchHistory({String? before}) {
    return ref
        .read(apiClientProvider)
        .getDmMessages(
          conversationId,
          limit: kMessagePageSize,
          before: before,
        );
  }

  @override
  Future<Message> sendRequest(
    String content, {
    String? replyToId,
    List<String>? attachments,
  }) {
    return ref
        .read(apiClientProvider)
        .sendDmMessage(
          conversationId,
          content,
          replyToId: replyToId,
          attachments: attachments,
        );
  }

  @override
  Future<Message> editRequest(String messageId, String content) {
    return ref.read(apiClientProvider).editDmMessage(messageId, content);
  }

  @override
  Future<void> deleteRequest(String messageId) {
    return ref.read(apiClientProvider).deleteDmMessage(messageId);
  }

  @override
  Future<void> addReactionRequest(String messageId, String emoji) {
    return ref.read(apiClientProvider).addDmReaction(messageId, emoji);
  }

  @override
  Future<void> removeReactionRequest(String messageId, String emoji) {
    return ref.read(apiClientProvider).removeDmReaction(messageId, emoji);
  }

  @override
  void handleEvent(WebSocketEvent event) {
    switch (event.type) {
      case WebSocketEventType.dmMessageCreate:
        final message = mapDmMessage(RawDmMessage.fromJson(event.data));
        if (message.channelId != conversationId) return;
        if (state.messages.any((m) => m.id == message.id)) return;
        setMessages([...state.messages, message]);
      case WebSocketEventType.dmMessageUpdate:
        final message = mapDmMessage(RawDmMessage.fromJson(event.data));
        if (message.channelId != conversationId) return;
        setMessages(replaceMessage(state.messages, message));
      case WebSocketEventType.dmMessageDelete:
        final data = DmMessageDeleteEvent.fromJson(event.data);
        if (data.conversationId != conversationId) return;
        setMessages(
          state.messages.where((m) => m.id != data.messageId).toList(),
        );
      case WebSocketEventType.dmReactionAdd:
        final data = DmReactionEvent.fromJson(event.data);
        if (data.conversationId != conversationId) return;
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
      case WebSocketEventType.dmReactionRemove:
        final data = DmReactionEvent.fromJson(event.data);
        if (data.conversationId != conversationId) return;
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
}

final dmMessagesProvider = NotifierProvider.autoDispose
    .family<DmMessagesNotifier, MessageFeedState, String>(
      DmMessagesNotifier.new,
    );
