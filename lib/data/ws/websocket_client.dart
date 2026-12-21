import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/index.dart';

// Real-time gateway client for the websocket.
class WebSocketClient {
  WebSocketClient({
    required this._getWsUrl,
    required this._getAccessToken,
  });

  final String Function() _getWsUrl;
  final String? Function() _getAccessToken;
  final Random _random = Random();

  WebSocketChannel? _channel;
  final StreamController<WebSocketEvent> _eventController =
      StreamController<WebSocketEvent>.broadcast();

  Stream<WebSocketEvent> get events => _eventController.stream;

  static const int _reconnectDelayMs = 1000;
  static const int _maxReconnectDelayMs = 30000;
  static const int _maxBackoffShift = 6;
  static const Duration _heartbeatInterval = Duration(seconds: 30);
  static const Duration _heartbeatTimeout = Duration(seconds: 10);

  int _reconnectAttempts = 0;
  bool _isConnecting = false;
  bool _intentionalClose = false;
  bool _connected = false;
  Timer? _heartbeat;
  Timer? _heartbeatAckTimeout;
  Timer? _reconnectTimer;
  final Set<String> _activeSubscriptions = {};
  final Map<String, int> _subRefCounts = {};
  final List<String> _messageQueue = [];
  final Set<String> _unmodelledEvents = {};

  void connect() {
    final token = _getAccessToken();
    final url = _getWsUrl();
    if (_channel != null || _isConnecting || token == null || token.isEmpty) {
      return;
    }

    _isConnecting = true;
    _intentionalClose = false;

    final uri = Uri.parse(url);
    final channel = WebSocketChannel.connect(uri, protocols: ['zentra', token]);
    _channel = channel;

    channel.stream.listen(
      _onData,
      onError: (_) {
        if (identical(_channel, channel)) _scheduleReconnect();
      },
      onDone: () => _onDone(channel),
      cancelOnError: false,
    );

    channel.ready.then((_) {
      // The socket may have been replaced or closed while connecting.
      if (!identical(_channel, channel)) return;
      _isConnecting = false;
      _connected = true;
      _reconnectAttempts = 0;
      _startHeartbeat();
      _flushQueue();
      for (final channelId in _activeSubscriptions) {
        _sendRaw({
          'type': 'SUBSCRIBE',
          'data': {'channelId': channelId},
        });
      }
    }).catchError((_) {
      if (!identical(_channel, channel)) return;
      // Drop the failed handle, or the reconnect below would bail out on it.
      _channel = null;
      _connected = false;
      _isConnecting = false;
      _scheduleReconnect();
    });
  }

  void _onData(dynamic message) {
    final text = message.toString();
    for (final part in text.split('\n')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      try {
        final json = jsonDecode(trimmed) as Map<String, dynamic>;
        if (json['type'] == 'HEARTBEAT_ACK') {
          _clearHeartbeatAckTimeout();
          continue;
        }
        final event = WebSocketEvent.fromJson(json);
        if (event != null) {
          _eventController.add(event);
        } else {
          _logUnmodelledEvent(json['type']);
        }
      } catch (error) {
        debugPrint('WebSocketClient: dropped unparsable frame: $error');
      }
    }
  }

  /// Reports each unmodelled event name once, so protocol drift stays visible
  /// without a line per heartbeat ack.
  void _logUnmodelledEvent(Object? type) {
    final name = '$type';
    if (_unmodelledEvents.add(name)) {
      debugPrint('WebSocketClient: ignoring unhandled event $name');
    }
  }

  void _onDone(WebSocketChannel channel) {
    // A newer connection may already have replaced this one, for example
    // after logout and login in quick succession. Its state must survive the
    // old socket finishing its close.
    if (!identical(_channel, channel)) return;
    _connected = false;
    _stopHeartbeat();
    // Clear the channel handle so a later connect() can open a fresh socket
    // instead of bailing out on the stale (now-closed) one.
    _channel = null;
    _isConnecting = false;
    _messageQueue.clear();
    if (!_intentionalClose && channel.closeCode != 1000) {
      _scheduleReconnect();
    }
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _clearHeartbeatAckTimeout();
    _heartbeat = Timer.periodic(_heartbeatInterval, (_) {
      send({'type': 'HEARTBEAT', 'data': {}});
      _expectHeartbeatAck();
    });
  }

  /// A socket can look open while the network is gone, so a missing
  /// HEARTBEAT_ACK is treated as a dead connection and reopened.
  void _expectHeartbeatAck() {
    _clearHeartbeatAckTimeout();
    _heartbeatAckTimeout = Timer(_heartbeatTimeout, _handleHeartbeatTimeout);
  }

  void _clearHeartbeatAckTimeout() {
    _heartbeatAckTimeout?.cancel();
    _heartbeatAckTimeout = null;
  }

  void _handleHeartbeatTimeout() {
    _heartbeatAckTimeout = null;
    final channel = _channel;
    if (channel == null) return;
    debugPrint('WebSocketClient: heartbeat timed out, reconnecting');
    _channel = null;
    _connected = false;
    _isConnecting = false;
    _stopHeartbeat();
    _messageQueue.clear();
    channel.sink.close();
    _scheduleReconnect();
  }

  void _stopHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _clearHeartbeatAckTimeout();
  }

  void _scheduleReconnect() {
    if (_intentionalClose) return;
    final shift = min(_reconnectAttempts, _maxBackoffShift);
    final baseDelay = min(_reconnectDelayMs * (1 << shift), _maxReconnectDelayMs);
    final jitter = _random.nextInt(max(baseDelay ~/ 2, 1));
    final delay = baseDelay + jitter;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(milliseconds: delay), () {
      _reconnectAttempts++;
      connect();
    });
  }

  void _flushQueue() {
    while (_messageQueue.isNotEmpty) {
      final frame = _messageQueue.removeAt(0);
      if (_connected) _channel?.sink.add(frame);
    }
  }

  void _sendRaw(Map<String, dynamic> message) {
    final frame = jsonEncode(message);
    if (_connected) {
      _channel?.sink.add(frame);
    } else {
      _messageQueue.add(frame);
    }
  }

  void send(Map<String, dynamic> message) => _sendRaw(message);

  void subscribe(String channelId) {
    final current = _subRefCounts[channelId] ?? 0;
    _subRefCounts[channelId] = current + 1;
    if (current == 0) {
      _activeSubscriptions.add(channelId);
      _sendRaw({'type': 'SUBSCRIBE', 'data': {'channelId': channelId}});
    }
  }

  void unsubscribe(String channelId) {
    final current = _subRefCounts[channelId] ?? 0;
    if (current <= 1) {
      _subRefCounts.remove(channelId);
      _activeSubscriptions.remove(channelId);
      _sendRaw({'type': 'UNSUBSCRIBE', 'data': {'channelId': channelId}});
      return;
    }
    _subRefCounts[channelId] = current - 1;
  }

  void sendTyping(String channelId) {
    _sendRaw({'type': 'TYPING_START', 'data': {'channelId': channelId}});
  }

  void updatePresence(String status) {
    if (!_connected) return;
    _channel?.sink.add(jsonEncode({
      'type': 'PRESENCE_UPDATE',
      'data': {'status': status},
    }));
  }

  void disconnect() {
    _intentionalClose = true;
    _stopHeartbeat();
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempts = 0;
    _isConnecting = false;
    if (_connected) {
      updatePresence('offline');
    }
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      channel.sink.close(1000, 'User disconnected');
    }
    _connected = false;
    _messageQueue.clear();
    _activeSubscriptions.clear();
    _subRefCounts.clear();
  }

  bool get isConnected => _connected;
}
