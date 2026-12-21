import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/messages/message_feed.dart';
import '../data/messages/message_ops.dart';
import '../data/models/index.dart';
import 'api_provider.dart';
import 'auth_provider.dart';

/// Shared live message list for channels and direct messages. Concrete
/// notifiers only supply transport and event decoding; loading, paging,
/// optimistic mutations and error state live here.
abstract class MessageFeedNotifier extends Notifier<MessageFeedState> {
  String get streamId;
  Future<List<Message>> fetchHistory({String? before});
  Future<Message> sendRequest(
    String content, {
    String? replyToId,
    List<String>? attachments,
  });
  Future<Message> editRequest(String messageId, String content);
  Future<void> deleteRequest(String messageId);
  Future<void> addReactionRequest(String messageId, String emoji);
  Future<void> removeReactionRequest(String messageId, String emoji);
  void handleEvent(WebSocketEvent event);

  Future<void>? _firstPage;
  bool _disposed = false;
  int _generation = 0;

  String get selfId => ref.read(authProvider).session?.user.id ?? '';

  @override
  MessageFeedState build() {
    ref.watch(sessionScopeProvider);
    _disposed = false;
    final generation = ++_generation;
    final socket = ref.read(websocketProvider);
    // Only the disposed check belongs here. Comparing against the captured
    // generation would drop every event after retry() bumps it, since the
    // subscription itself is not rebuilt.
    final subscription = socket.events.listen((event) {
      if (_disposed) return;
      try {
        handleEvent(event);
      } catch (e) {
        debugPrint('Failed to handle ${event.type} for $streamId: $e');
      }
    });
    socket.subscribe(streamId);
    ref.onDispose(() {
      _disposed = true;
      subscription.cancel();
      socket.unsubscribe(streamId);
    });
    _firstPage = _loadFirstPage(generation);
    return const MessageFeedState();
  }

  bool _isStale(int generation) => _disposed || generation != _generation;

  Future<void> _loadFirstPage(int generation) async {
    try {
      final page = await fetchHistory();
      if (_isStale(generation)) return;
      state = state.copyWith(
        messages: appendOlder(state.messages, page),
        isLoading: false,
        hasMore: page.length >= kMessagePageSize,
        error: null,
      );
    } catch (e) {
      debugPrint('Failed to load messages for $streamId: $e');
      if (_isStale(generation)) return;
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to load messages',
      );
    }
  }

  Future<void> retry() async {
    if (_disposed || state.isLoading) return;
    final generation = ++_generation;
    state = state.copyWith(isLoading: true, error: null);
    _firstPage = _loadFirstPage(generation);
    await _firstPage;
  }

  /// Pages in older messages using the oldest loaded message as the cursor.
  Future<void> loadOlder() async {
    // Paging before the first page lands would page from the wrong cursor.
    final generation = _generation;
    await _firstPage;
    if (_isStale(generation) ||
        state.isLoadingOlder ||
        !state.hasMore ||
        state.messages.isEmpty) {
      return;
    }
    state = state.copyWith(isLoadingOlder: true, error: null);
    try {
      final older = await fetchHistory(before: state.messages.first.id);
      if (_isStale(generation)) return;
      state = state.copyWith(
        messages: appendOlder(state.messages, older),
        hasMore: older.length >= kMessagePageSize,
        isLoadingOlder: false,
      );
    } catch (e) {
      debugPrint('Failed to load older messages for $streamId: $e');
      if (_isStale(generation)) return;
      state = state.copyWith(
        isLoadingOlder: false,
        error: 'Failed to load older messages',
      );
    }
  }

  Future<void> send(
    String content, {
    String? replyToId,
    List<String>? attachments,
  }) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty && (attachments == null || attachments.isEmpty)) {
      return;
    }
    final generation = _generation;
    final message = await sendRequest(
      trimmed,
      replyToId: replyToId,
      attachments: attachments,
    );
    if (_isStale(generation)) return;
    state = state.copyWith(
      messages: normaliseOrder([...state.messages, message]),
    );
  }

  Future<void> edit(String messageId, String content) async {
    final generation = _generation;
    final updated = await editRequest(messageId, content.trim());
    if (_isStale(generation)) return;
    state = state.copyWith(
      messages: replaceMessage(state.messages, updated),
    );
  }

  Future<void> delete(String messageId) async {
    final generation = _generation;
    await deleteRequest(messageId);
    if (_isStale(generation)) return;
    state = state.copyWith(
      messages: state.messages.where((m) => m.id != messageId).toList(),
    );
  }

  Future<void> toggleReaction(
    String messageId,
    String emoji,
    bool reacted,
  ) async {
    final generation = _generation;
    final currentUserId = selfId;
    state = state.copyWith(
      messages: toggleReactionLocally(
        state.messages,
        messageId: messageId,
        emoji: emoji,
        currentUserId: currentUserId,
      ),
    );
    try {
      if (reacted) {
        await removeReactionRequest(messageId, emoji);
      } else {
        await addReactionRequest(messageId, emoji);
      }
    } catch (e) {
      debugPrint('Failed to toggle reaction $emoji on $messageId: $e');
      if (_isStale(generation)) rethrow;
      // Drop the optimistic change so the bar matches the server again.
      state = state.copyWith(
        messages: updateReaction(
          state.messages,
          messageId: messageId,
          emoji: emoji,
          userId: currentUserId,
          added: !reacted,
          currentUserId: currentUserId,
        ),
      );
      rethrow;
    }
  }

  void setMessages(List<Message> messages) {
    if (_disposed) return;
    state = state.copyWith(messages: messages);
  }
}
