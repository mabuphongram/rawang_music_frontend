import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:rawang_melodies/data/remote/api_service.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';

class ChatViewModel extends ChangeNotifier {
  static const String _lastSeenKey = 'rawang_chat_last_seen_at';

  List<ChatMessageEntity> messages = [];
  bool isLoading = false;
  bool isLoadingMore = false;
  bool hasMoreMessages = true;
  IO.Socket? socket;

  SharedPreferences? _prefs;
  int? _lastSeenAt;
  bool _chatVisible = false;

  ChatViewModel() {
    _initialize();
    _initSocket();
  }

  Future<void> _initialize() async {
    _prefs = await SharedPreferences.getInstance();
    final stored = _prefs?.getInt(_lastSeenKey);
    _lastSeenAt = (stored != null && stored > 0) ? stored : null;
    await loadInitialMessages();
  }

  int _latestTimestamp() {
    if (messages.isEmpty) return DateTime.now().millisecondsSinceEpoch;
    return messages.fold<int>(
      0,
      (latest, message) =>
          message.timestamp > latest ? message.timestamp : latest,
    );
  }

  void _persistLastSeen() {
    final value = _lastSeenAt;
    if (value == null) return;
    _prefs?.setInt(_lastSeenKey, value);
  }

  void _syncSeenState() {
    final latest = _latestTimestamp();
    final lastSeen = _lastSeenAt;
    if (lastSeen == null) {
      _lastSeenAt = latest;
      _persistLastSeen();
      return;
    }
    if (_chatVisible && latest > lastSeen) {
      _lastSeenAt = latest;
      _persistLastSeen();
    }
  }

  void setChatVisible(bool visible) {
    _chatVisible = visible;
    if (visible) markChatSeen();
  }

  void markChatSeen() {
    final latest = _latestTimestamp();
    final lastSeen = _lastSeenAt ?? 0;
    _lastSeenAt = latest > lastSeen ? latest : lastSeen;
    if (_lastSeenAt == 0) {
      _lastSeenAt = DateTime.now().millisecondsSinceEpoch;
    }
    _persistLastSeen();
    notifyListeners();
  }

  int unreadCountFor(String senderName) {
    final lastSeen = _lastSeenAt;
    if (lastSeen == null) return 0;
    final normalizedSender = senderName.trim().toLowerCase();
    return messages.where((message) {
      if (message.timestamp <= lastSeen || message.isUser) return false;
      if (normalizedSender.isNotEmpty &&
          message.senderName.trim().toLowerCase() == normalizedSender) {
        return false;
      }
      return true;
    }).length;
  }

  void _initSocket() {
    final socketUrl = ApiService.socketBaseUrl;
    socket = IO.io(socketUrl, <String, dynamic>{
      'transports': ['websocket'],
      'autoConnect': true,
    });

    socket?.connect();

    socket?.onConnect((_) {
      print('Connected to Socket.IO server for chat');
    });

    socket?.on('new_message', (data) {
      if (data != null) {
        final newMessage = ChatMessageEntity.fromMap(data);

        // Ensure no duplicates by ID before adding
        final exists = messages.any((msg) => msg.id == newMessage.id);
        if (!exists) {
          messages = [...messages, newMessage];
          _syncSeenState();
          notifyListeners();
        }
      }
    });

    socket?.onDisconnect((_) {
      print('Disconnected from Socket.IO server');
    });
  }

  @override
  void dispose() {
    socket?.disconnect();
    socket?.dispose();
    super.dispose();
  }

  Future<void> loadInitialMessages() async {
    isLoading = true;
    notifyListeners();

    messages = await ApiService.fetchChatMessages(limit: 20);
    hasMoreMessages = messages.length == 20;
    _syncSeenState();

    isLoading = false;
    notifyListeners();
  }

  Future<void> loadMoreMessages() async {
    if (isLoadingMore || !hasMoreMessages || messages.isEmpty) return;

    isLoadingMore = true;
    notifyListeners();

    final beforeTimestamp = messages.first.timestamp;
    final olderMessages = await ApiService.fetchChatMessages(
      beforeTimestamp: beforeTimestamp,
      limit: 20,
    );

    if (olderMessages.isNotEmpty) {
      messages = [...olderMessages, ...messages];
      hasMoreMessages = olderMessages.length == 20;
    } else {
      hasMoreMessages = false;
    }

    isLoadingMore = false;
    notifyListeners();
  }

  Future<void> sendMessage(String senderName, String messageText) async {
    if (messageText.trim().isEmpty) return;

    final newMessage = ChatMessageEntity(
      id: "msg_user_${DateTime.now().millisecondsSinceEpoch}",
      senderName: senderName.isEmpty ? "User" : senderName,
      message: messageText,
      isUser: false,
    );

    final success = await ApiService.createChatMessage(newMessage);
    if (!success) {
      print('Failed to send message.');
    }
  }
}
