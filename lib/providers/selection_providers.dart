import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_provider.dart';

/// Selected ids are cleared whenever the account or active instance changes,
/// so a previous account's stream never survives into the next session.
class SelectionNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(sessionScopeProvider);
    return null;
  }

  void set(String? value) => state = value;
}

final selectedCommunityIdProvider =
    NotifierProvider<SelectionNotifier, String?>(SelectionNotifier.new);
final selectedChannelIdProvider =
    NotifierProvider<SelectionNotifier, String?>(SelectionNotifier.new);

/// A message the channel view should scroll to once it is loaded. Set when
/// jumping in from a notification, mirroring the web client's pending store.
final pendingMessageIdProvider =
    NotifierProvider<SelectionNotifier, String?>(SelectionNotifier.new);

/// The direct message conversation currently open, if any.
final selectedConversationIdProvider =
    NotifierProvider<SelectionNotifier, String?>(SelectionNotifier.new);
