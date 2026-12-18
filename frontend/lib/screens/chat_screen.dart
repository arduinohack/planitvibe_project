import 'package:flutter/material.dart';

import '../presence/plan_presence.dart';
import '../widgets/logout_action.dart';
import '../utils/activity_time.dart';
import '../utils/clock_format.dart';

class ChatScreen extends StatefulWidget {
  final String planId;
  final bool canSend;
  final bool guest;
  final bool unavailable;
  final PlanPresenceConnection connection;
  final String? currentUserId;
  final String timeFormat;
  final String timeZone;

  const ChatScreen({
    super.key,
    required this.planId,
    required this.canSend,
    required this.connection,
    this.guest = false,
    this.unavailable = false,
    this.currentUserId,
    this.timeFormat = '24',
    this.timeZone = '',
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final List<PlanChatMessage> _messages = [];
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _messageController.addListener(_onDraftChanged);
    if (widget.unavailable) return;
    widget.connection.watchChat(
      onHistory: _applyHistory,
      onMessage: _appendMessage,
    );
    widget.connection.loadChat(widget.planId);
  }

  @override
  void dispose() {
    widget.connection.unwatchChat();
    _messageController.removeListener(_onDraftChanged);
    _messageController.dispose();
    super.dispose();
  }

  void _onDraftChanged() {
    if (mounted) setState(() {});
  }

  void _applyHistory(String planId, List<PlanChatMessage> messages) {
    if (!mounted) return;
    if (planId.isNotEmpty && planId != widget.planId) return;
    final incoming = [
      for (final message in messages)
        if (message.planId == widget.planId) message,
    ];
    final ids = incoming.map((message) => message.id).toSet();
    final extras = [
      for (final message in _messages)
        if (!ids.contains(message.id)) message,
    ];
    setState(() {
      _messages
        ..clear()
        ..addAll(incoming)
        ..addAll(extras);
    });
  }

  void _appendMessage(PlanChatMessage message) {
    if (!mounted || message.planId != widget.planId) return;
    if (_messages.any((row) => row.id == message.id)) return;
    setState(() => _messages.add(message));
  }

  void _send() {
    final text = _messageController.text.trim();
    if (!widget.canSend || text.isEmpty || _sending) return;
    setState(() => _sending = true);
    widget.connection.sendMessage(widget.planId, text, onResult: (ok) {
      if (!mounted) return;
      setState(() => _sending = false);
      if (ok) {
        _messageController.clear();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not send that message.')),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.unavailable) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Chat'),
          actions: const [LogoutAction()],
        ),
        body: const Center(child: Text('Chat is not available.')),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final draft = _messageController.text.trim();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chat'),
        actions: const [LogoutAction()],
      ),
      body: Column(
        children: [
          Expanded(
            child: _messages.isEmpty
                ? const Center(child: Text('No messages yet.'))
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final message = _messages[_messages.length - 1 - index];
                      final mine = widget.currentUserId != null &&
                          message.userId == widget.currentUserId;
                      return _ChatBubble(
                        message: message,
                        mine: mine,
                        scheme: scheme,
                        timeFormat: widget.timeFormat,
                        timeZone: widget.timeZone,
                      );
                    },
                  ),
          ),
          if (widget.canSend)
            Material(
              color: scheme.surface,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _messageController,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 2000,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          buildCounter: (
                            context, {
                            required currentLength,
                            required isFocused,
                            maxLength,
                          }) =>
                              null,
                          decoration: const InputDecoration(
                            hintText: 'Message the plan',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: draft.isEmpty || _sending ? null : _send,
                        child: const Text('Send'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (widget.guest)
            const SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Text('Guests can read this chat.'),
              ),
            ),
        ],
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  final PlanChatMessage message;
  final bool mine;
  final ColorScheme scheme;
  final String timeFormat;
  final String timeZone;

  const _ChatBubble({
    required this.message,
    required this.mine,
    required this.scheme,
    required this.timeFormat,
    required this.timeZone,
  });

  @override
  Widget build(BuildContext context) {
    final time = message.createdAt;
    final clock = time == null
        ? ''
        : _chatClock(time, timeFormat: timeFormat, timeZone: timeZone);
    final background = mine ? scheme.primary : scheme.surfaceContainerHighest;
    final foreground = mine ? scheme.onPrimary : scheme.onSurface;
    final muted = mine ? scheme.onPrimary.withValues(alpha: 0.8) : scheme.onSurfaceVariant;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message.name,
              style: TextStyle(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(message.text, style: TextStyle(color: foreground)),
            if (clock.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                clock,
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _chatClock(
  DateTime time, {
  required String timeFormat,
  required String timeZone,
}) {
  final zone = timeZone.trim();
  if (zone.isEmpty) {
    final local = time.toLocal();
    return formatClock(local.hour, local.minute, timeFormat);
  }
  final clock = clockInZone(time, zone);
  return formatClock(clock.hour, clock.minute, timeFormat);
}
