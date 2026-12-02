import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/voidcore_auth.dart';
import '../state/app_state.dart';

class AiSupportPage extends StatefulWidget {
  const AiSupportPage({super.key});

  @override
  State<AiSupportPage> createState() => _AiSupportPageState();
}

class _AiSupportPageState extends State<AiSupportPage> {
  final _auth = VoidcoreAuthService();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<Map<String, String>> _messages = [
    {
      'role': 'assistant',
      'content': "Hi! I'm VOIDCORE AI Support. Tell me what isn't working, and I'll check the app's available connection diagnostics before suggesting a fix.",
    },
  ];
  bool _sending = false;
  bool _limited = false;
  int? _usedMessages;
  int? _messageLimit;

  @override
  void initState() {
    super.initState();
    _loadQuotaStatus();
  }

  Future<void> _loadQuotaStatus() async {
    try {
      final response = await _auth.aiRequest({'action': 'status'});
      final usage = response['usage'];
      if (!mounted || usage is! Map) return;
      final used = usage['used'];
      final limit = usage['limit'];
      setState(() {
        if (used is num) _usedMessages = used.toInt();
        if (limit is num) _messageLimit = limit.toInt();
        _limited = usage['allowed'] == false;
      });
    } catch (_) {
      // The chat will show a sign-in or service error when the user sends a message.
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Map<String, dynamic> _diagnostics(AppState state) {
    final rawError = (state.error ?? state.v2rayError ?? '').toLowerCase();
    final errorType = rawError.isEmpty
        ? 'none'
        : rawError.contains('timeout') || rawError.contains('timed out')
            ? 'timeout'
            : rawError.contains('dns')
                ? 'dns'
                : rawError.contains('network') || rawError.contains('socket')
                    ? 'network'
                    : rawError.contains('permission') || rawError.contains('vpn')
                        ? 'vpn_permission_or_tunnel'
                        : 'other';
    return {
      'vpnStatus': state.status.name,
      'connectionMode': state.mode.name,
      'isBusy': state.isBusy,
      'hasWorker': state.worker != null,
      'needsReconnect': state.needsReconnect,
      'pingMs': state.pingMs,
      'hasConnectionError': state.error != null,
      'connectionErrorType': errorType,
      'v2rayStatus': state.activeV2rayId == null
          ? (state.v2rayConnecting ? 'connecting' : 'inactive')
          : (state.v2rayConnecting ? 'connecting' : 'active'),
      'hasV2rayError': state.v2rayError != null,
    };
  }

  Future<void> _send() async {
    final message = _input.text.trim();
    if (message.isEmpty || _sending || _limited) return;
    if (message.length > 2000) {
      _showMessage('Please keep your message under 2,000 characters.');
      return;
    }

    setState(() {
      _sending = true;
      _messages.add({'role': 'user', 'content': message});
      _input.clear();
    });
    _scrollToBottom();

    try {
      final state = AppScope.of(context);
      final history = _messages.length > 1
          ? _messages.take(_messages.length - 1).toList()
          : <Map<String, String>>[];
      final response = await _auth.aiRequest({
        'message': message,
        'history': history,
        'diagnostics': _diagnostics(state),
      });
      final usage = response['usage'];
      if (usage is Map) {
        final used = usage['used'];
        final limit = usage['limit'];
        if (used is num) _usedMessages = used.toInt();
        if (limit is num) _messageLimit = limit.toInt();
        if (used is num && limit is num && used.toInt() >= limit.toInt()) {
          _limited = true;
        }
      }
      if (mounted) {
        setState(() {
          _messages.add({
            'role': 'assistant',
            'content': (response['reply'] ?? 'I could not prepare a response.').toString(),
            'action': (response['action'] ?? 'none').toString(),
          });
          _sending = false;
        });
      }
    } catch (error) {
      if (!mounted) return;
      final limited = error is VoidcoreAiException &&
          error.code == 'AI_LIMIT_REACHED';
      final messageText = error.toString().replaceFirst('Exception: ', '');
      setState(() {
        _limited = limited;
        final usage = error is VoidcoreAiException ? error.usage : null;
        final used = usage?['used'];
        final limit = usage?['limit'];
        if (used is num) _usedMessages = used.toInt();
        if (limit is num) _messageLimit = limit.toInt();
        _messages.add({
          'role': 'assistant',
          'content': limited
              ? "You're Limited. Your five initial Free messages have been used or your three-day access window has expired. This allowance never renews. Ask the VOIDCORE administrator about Premium access."
              : messageText,
        });
        _sending = false;
      });
    }
    _scrollToBottom();
  }

  Future<void> _confirmReconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reconnect VOIDCORE?'),
        content: const Text('This will restart the current VPN connection to apply the pending settings. Your connection may briefly be interrupted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reconnect'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final state = AppScope.of(context);
    try {
      await state.reconnect();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(state.error == null
              ? 'Reconnect request completed.'
              : 'Reconnect needs attention: ${state.error}')),
        );
      }
    } catch (error) {
      if (mounted) _showMessage('Could not reconnect: $error');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(Symbols.support_agent_rounded,
                color: scheme.onPrimaryContainer, size: 21),
          ),
          const SizedBox(width: 10),
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('VOIDCORE AI', style: TextStyle(fontSize: 16)),
              Text('Technical Support',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.normal)),
            ],
          ),
        ]),
      ),
      body: Column(children: [
        if (_usedMessages != null && !_limited)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(children: [
              Icon(Symbols.auto_awesome_rounded,
                  size: 15, color: scheme.primary),
              const SizedBox(width: 7),
              Text(
                'Free messages: $_usedMessages / ${_messageLimit ?? 5}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ]),
          ),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
            itemCount: _messages.length + (_sending ? 1 : 0),
            itemBuilder: (context, index) {
              if (_sending && index == _messages.length) {
                return const _TypingIndicator();
              }
              final item = _messages[index];
              final isUser = item['role'] == 'user';
              return _MessageBubble(
                text: item['content'] ?? '',
                isUser: isUser,
                onReconnect: item['action'] == 'reconnect' ? _confirmReconnect : null,
              );
            },
          ),
        ),
        if (_limited)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.errorContainer.withValues(alpha: .55),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: scheme.error.withValues(alpha: .25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("You're Limited",
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    )),
                const SizedBox(height: 4),
                Text(
                  'Your Free AI access does not renew. Premium access must be granted by a VOIDCORE administrator.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 2000,
                  enabled: !_sending && !_limited,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: _limited ? 'AI access unavailable' : 'Describe your problem…',
                    counterText: '',
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 13,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 48,
                height: 48,
                child: FilledButton(
                  onPressed: _sending || _limited ? null : _send,
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    shape: const CircleBorder(),
                  ),
                  child: _sending
                      ? const SizedBox(
                          width: 19,
                          height: 19,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Symbols.send_rounded),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final String text;
  final bool isUser;
  final VoidCallback? onReconnect;
  const _MessageBubble({required this.text, required this.isUser, this.onReconnect});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .84,
        ),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        decoration: BoxDecoration(
          color: isUser ? scheme.primary : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isUser ? 18 : 5),
            bottomRight: Radius.circular(isUser ? 5 : 18),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(
              text,
              style: TextStyle(
                color: isUser ? scheme.onPrimary : scheme.onSurface,
                height: 1.45,
              ),
            ),
            if (onReconnect != null) ...[
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: onReconnect,
                icon: const Icon(Symbols.sync_rounded, size: 18),
                label: const Text('Reconnect to apply changes'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TypingIndicator extends StatelessWidget {
  const _TypingIndicator();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(18),
        ),
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: scheme.primary,
          ),
        ),
      ),
    );
  }
}
