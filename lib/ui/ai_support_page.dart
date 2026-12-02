import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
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
  final List<Map<String, dynamic>> _messages = [
    {
      'role': 'assistant',
      'content': "Hi! I'm Void Assistant. Tell me what isn't working, and I'll check the app's available connection diagnostics before suggesting a fix.",
    },
  ];
  bool _sending = false;
  final _picker = ImagePicker();
  Uint8List? _selectedImage;
  String? _selectedImageMime;
  static const int _maxImageBytes = 4 * 1024 * 1024;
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

  Future<void> _pickImage() async {
    if (_sending || _limited) return;
    try {
      final file = await _picker.pickImage(source: ImageSource.gallery, maxWidth: 2048, maxHeight: 2048, imageQuality: 82);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > _maxImageBytes) { _showMessage('Image is too large. Choose an image under 4 MB.'); return; }
      final mime = file.mimeType ?? (file.name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg');
      if (!['image/jpeg', 'image/png', 'image/webp'].contains(mime)) { _showMessage('Choose a JPG, PNG, or WebP image.'); return; }
      if (!mounted) return;
      setState(() { _selectedImage = bytes; _selectedImageMime = mime; });
    } catch (error) { _showMessage('Could not open the image: $error'); }
  }

  Future<void> _send() async {
    final message = _input.text.trim();
    final image = _selectedImage;
    final imageMime = _selectedImageMime;
    if ((message.isEmpty && image == null) || _sending || _limited) return;
    if (message.length > 2000) {
      _showMessage('Please keep your message under 2,000 characters.');
      return;
    }

    setState(() {
      _sending = true;
      _messages.add({'role': 'user', 'content': message, if (image != null) 'imageBytes': image});
      _input.clear();
      _selectedImage = null;
      _selectedImageMime = null;
    });
    _scrollToBottom();

    try {
      final state = AppScope.of(context);
      final history = _messages.length > 1 ? _messages.take(_messages.length - 1).map((item) => {'role': item['role'], 'content': item['content']}).toList() : <Map<String, dynamic>>[];
      final response = await _auth.aiRequest({
        'message': message.isEmpty ? 'Please analyze the attached image for VOIDCORE support.' : message,
        if (image != null) 'imageBase64': base64Encode(image),
        if (image != null) 'imageMimeType': imageMime,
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
              Text('Void Assistant', style: TextStyle(fontSize: 16)),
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
                text: (item['content'] ?? '').toString(),
                imageBytes: item['imageBytes'] is Uint8List ? item['imageBytes'] as Uint8List : null,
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
        if (_selectedImage != null) Container(margin: const EdgeInsets.fromLTRB(14, 4, 14, 0), padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(14)), child: Row(children: [ClipRRect(borderRadius: BorderRadius.circular(9), child: Image.memory(_selectedImage!, width: 58, height: 58, fit: BoxFit.cover)), const SizedBox(width: 10), const Expanded(child: Text('Image attached')), IconButton(onPressed: _sending ? null : () => setState(() { _selectedImage = null; _selectedImageMime = null; }), icon: const Icon(Symbols.close_rounded))])),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              IconButton(tooltip: 'Attach image', onPressed: _sending || _limited ? null : _pickImage, icon: const Icon(Symbols.add_photo_alternate_rounded)),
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
  final Uint8List? imageBytes;
  const _MessageBubble({required this.text, required this.isUser, this.onReconnect, this.imageBytes});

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
            if (imageBytes != null) ...[ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(imageBytes!, width: 220, fit: BoxFit.cover)), if (text.isNotEmpty) const SizedBox(height: 8)],
            if (text.isNotEmpty) SelectableText(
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

class _TypingIndicator extends StatefulWidget {
  const _TypingIndicator();

  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator>
    with SingleTickerProviderStateMixin {
  static const _labels = [
    'Thinking.',
    'Thinking..',
    'Thinking...',
    'Thinking..',
    'Thinking.',
  ];

  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14, right: 42),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(19),
            topRight: Radius.circular(19),
            bottomLeft: Radius.circular(5),
            bottomRight: Radius.circular(19),
          ),
          border: Border.all(
            color: scheme.primary.withValues(alpha: .16),
          ),
          boxShadow: [
            BoxShadow(
              color: scheme.primary.withValues(alpha: .07),
              blurRadius: 18,
              spreadRadius: 1,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: scheme.primary.withValues(alpha: .12),
              ),
              child: Icon(
                Symbols.auto_awesome_rounded,
                size: 17,
                color: scheme.primary,
              ),
            ),
            const SizedBox(width: 10),
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final index = (_controller.value * _labels.length)
                    .floor()
                    .clamp(0, _labels.length - 1);
                final label = _labels[index];
                return AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, .18),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: Text(
                    label,
                    key: ValueKey(label),
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .2,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(width: 9),
            ...List.generate(3, (index) {
              return AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final phase = (_controller.value * 2 * math.pi) +
                      (index * 2 * math.pi / 3);
                  final pulse = (math.sin(phase) + 1) / 2;
                  return Container(
                    width: 5 + pulse * 2,
                    height: 5 + pulse * 2,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scheme.primary.withValues(
                        alpha: .35 + pulse * .65,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: scheme.primary.withValues(
                            alpha: .12 + pulse * .24,
                          ),
                          blurRadius: 5 + pulse * 4,
                        ),
                      ],
                    ),
                  );
                },
              );
            }),
          ],
        ),
      ),
    );
  }
}
