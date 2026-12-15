import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rawang_melodies/data/local/entity/entities.dart';

class CommunityChatScreen extends StatefulWidget {
  final List<ChatMessageEntity> messages;
  final String senderName;
  final bool isActive;
  final void Function(String senderName, String messageText) onSendMessage;
  final Future<void> Function() onLoadMore;

  const CommunityChatScreen({
    super.key,
    required this.messages,
    required this.senderName,
    required this.isActive,
    required this.onSendMessage,
    required this.onLoadMore,
  });

  @override
  State<CommunityChatScreen> createState() => _CommunityChatScreenState();
}

class _CommunityChatScreenState extends State<CommunityChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  late int _lastMessageCount;
  String? _lastMessageId;

  @override
  void initState() {
    super.initState();
    _lastMessageCount = widget.messages.length;
    _lastMessageId = widget.messages.isEmpty ? null : widget.messages.last.id;
    _scrollToBottom(animate: false);
  }

  @override
  void didUpdateWidget(covariant CommunityChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    final currentCount = widget.messages.length;
    final currentLastId = widget.messages.isEmpty
        ? null
        : widget.messages.last.id;
    final hasNewLatestMessage =
        currentCount > _lastMessageCount &&
        currentLastId != null &&
        currentLastId != _lastMessageId;
    final becameActive = widget.isActive && !oldWidget.isActive;

    if (becameActive) {
      _scrollToBottom(animate: false);
    } else if (widget.isActive && hasNewLatestMessage) {
      _scrollToBottom();
    }

    _lastMessageCount = currentCount;
    _lastMessageId = currentLastId;
  }

  void _scrollToBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;

      final target = _scrollController.position.maxScrollExtent;
      if (!animate) {
        _scrollController.jumpTo(target);
        return;
      }

      _scrollController
          .animateTo(
            target,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          )
          .whenComplete(() {
            if (!mounted || !_scrollController.hasClients) return;

            final latestTarget = _scrollController.position.maxScrollExtent;
            if ((_scrollController.offset - latestTarget).abs() > 1) {
              _scrollController.jumpTo(latestTarget);
            }
          });
    });
  }

  String _formatTimestamp(int timestamp) {
    return DateFormat(
      'HH:mm, MMM d',
    ).format(DateTime.fromMillisecondsSinceEpoch(timestamp));
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      children: [
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              ClipOval(
                child: Image.asset(
                  'assets/images/rvwang.png',
                  width: 50,
                  height: 50,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Rawang Community Chat",
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    "Dvmv́nrà",
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.colorScheme.onSurface.withOpacity(0.7),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onLoadMore,
            child: ListView.separated(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: widget.messages.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final msg = widget.messages[index];
                final isUser =
                    msg.senderName.toLowerCase() ==
                    widget.senderName.toLowerCase();

                return Column(
                  crossAxisAlignment: isUser
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Text(
                        "${msg.senderName} • ${_formatTimestamp(msg.timestamp)}",
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Container(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width * 0.85,
                      ),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isUser
                            ? theme.colorScheme.primary
                            : theme.colorScheme.surfaceVariant,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(16),
                          topRight: const Radius.circular(16),
                          bottomLeft: Radius.circular(isUser ? 16 : 4),
                          bottomRight: Radius.circular(isUser ? 4 : 16),
                        ),
                      ),
                      child: Text(
                        msg.message,
                        style: TextStyle(
                          fontSize: 14,
                          color: isUser
                              ? theme.colorScheme.onPrimary
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
          ).copyWith(bottom: 90),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      decoration: InputDecoration(
                        hintText: "Type message to Rawang people...",
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        filled: true,
                        fillColor: theme.colorScheme.surfaceVariant,
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _sendMessage,
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.send,
                        color: theme.colorScheme.onPrimary,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _sendMessage() {
    final message = _messageController.text.trim();
    if (message.isEmpty) return;

    widget.onSendMessage(widget.senderName, message);
    _messageController.clear();
  }
}
