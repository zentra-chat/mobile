import '../models/message.dart';

/// Load, paging and error state for a live message list. Kept in the notifier
/// so the UI rebuilds on every transition instead of reading private fields.
class MessageFeedState {
  final List<Message> messages;
  final bool isLoading;
  final bool isLoadingOlder;
  final bool hasMore;
  final String? error;

  const MessageFeedState({
    this.messages = const [],
    this.isLoading = true,
    this.isLoadingOlder = false,
    this.hasMore = true,
    this.error,
  });

  static const Object _unset = Object();

  MessageFeedState copyWith({
    List<Message>? messages,
    bool? isLoading,
    bool? isLoadingOlder,
    bool? hasMore,
    Object? error = _unset,
  }) {
    return MessageFeedState(
      messages: messages ?? this.messages,
      isLoading: isLoading ?? this.isLoading,
      isLoadingOlder: isLoadingOlder ?? this.isLoadingOlder,
      hasMore: hasMore ?? this.hasMore,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }
}
