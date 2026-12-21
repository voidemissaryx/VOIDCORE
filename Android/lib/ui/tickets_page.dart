import 'dart:ui' as ui;
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/ticket_service.dart';
import '../services/voidcore_auth.dart';
import '../widgets/account_avatar.dart';

class TicketInboxPage extends StatefulWidget {
  const TicketInboxPage({super.key, this.admin = false, this.showAppBar = true});
  final bool admin;
  final bool showAppBar;
  @override
  State<TicketInboxPage> createState() => _TicketInboxPageState();
}

class _TicketInboxPageState extends State<TicketInboxPage> {
  final _service = TicketService();
  final _search = TextEditingController();
  List<Map<String, dynamic>> _tickets = [];
  bool _loading = true;
  String _status = 'all';
  String _priority = 'all';
  bool _unassignedOnly = false;
  String? _error;
  Timer? _refreshTimer;

  @override
  void initState() { super.initState(); _load(); _refreshTimer = Timer.periodic(const Duration(seconds: 3), (_) => _load(silent: true)); }
  @override
  void dispose() { _refreshTimer?.cancel(); _search.dispose(); super.dispose(); }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() { _loading = true; _error = null; });
    try {
      final values = await _service.list(
        admin: widget.admin,
        status: widget.admin && _status != 'all' ? _status : null,
        priority: widget.admin && _priority != 'all' ? _priority : null,
        unassigned: widget.admin && _unassignedOnly,
      );
      if (mounted) setState(() { _tickets = values; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; });
    }
  }

  Future<void> _manageTicket(Map<String, dynamic> ticket, String action) async {
    final id = ticket['id'].toString();
    try {
      if (action == 'close') {
        await _service.updateTicket(id, {'status': 'closed'});
      } else if (action == 'rename') {
        final controller = TextEditingController(text: ticket['subject']?.toString() ?? '');
        final subject = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
          title: const Text('Rename ticket'),
          content: TextField(controller: controller, autofocus: true, maxLength: 120),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Save')),
          ],
        ));
        controller.dispose();
        if (subject == null) return;
        if (subject.length < 3) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Subject must be at least 3 characters.')));
          return;
        }
        await _service.updateTicket(id, {'subject': subject});
      } else if (action == 'delete') {
        final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
          title: const Text('Delete ticket?'),
          content: const Text('This ticket and its attachments will be removed from the support list.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
          ],
        ));
        if (confirmed != true) return;
        await _service.deleteTicket(id);
      }
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final filtered = _tickets.where((t) {
      final q = _search.text.trim().toLowerCase();
      return q.isEmpty || [t['subject'], t['ticket_number'], t['username']].any((v) => '$v'.toLowerCase().contains(q));
    }).toList();
    return Scaffold(
      appBar: widget.admin || !widget.showAppBar ? null : AppBar(title: const Text('Support Tickets'), actions: [IconButton(onPressed: _load, icon: const Icon(Symbols.refresh_rounded))]),
      floatingActionButton: widget.admin ? null : FloatingActionButton.extended(
        onPressed: () async {
          final created = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const CreateTicketPage()));
          if (created == true) _load();
        },
        icon: const Icon(Symbols.add_rounded), label: const Text('New Ticket'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Column(children: [
          if (widget.admin) Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(children: [
              Expanded(child: _MetricCard(label: 'TOTAL', value: '${_tickets.length}', icon: Symbols.confirmation_number_rounded)),
              const SizedBox(width: 8),
              Expanded(child: _MetricCard(label: 'OPEN', value: '${_tickets.where((t) => t['status'] == 'open').length}', icon: Symbols.mark_email_unread_rounded)),
              const SizedBox(width: 8),
              Expanded(child: _MetricCard(label: 'IN PROGRESS', value: '${_tickets.where((t) => t['status'] == 'in_progress').length}', icon: Symbols.pending_actions_rounded)),
              const SizedBox(width: 8),
              Expanded(child: _MetricCard(label: 'URGENT', value: '${_tickets.where((t) => t['priority'] == 'urgent').length}', icon: Symbols.priority_high_rounded)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search tickets...', prefixIcon: const Icon(Symbols.search_rounded),
                suffixIcon: _search.text.isEmpty ? null : IconButton(onPressed: () { _search.clear(); setState(() {}); }, icon: const Icon(Symbols.close_rounded)),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
          if (widget.admin) Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(child: DropdownButtonFormField<String>(
                value: _status, isExpanded: true, decoration: const InputDecoration(labelText: 'Status', isDense: true),
                items: const [DropdownMenuItem(value: 'all', child: Text('All statuses')), DropdownMenuItem(value: 'open', child: Text('Open')), DropdownMenuItem(value: 'in_progress', child: Text('In progress')), DropdownMenuItem(value: 'answered', child: Text('Answered')), DropdownMenuItem(value: 'closed', child: Text('Closed'))],
                onChanged: (v) { setState(() => _status = v ?? 'all'); _load(); },
              )),
              const SizedBox(width: 12),
              Expanded(child: DropdownButtonFormField<String>(
                value: _priority, isExpanded: true, decoration: const InputDecoration(labelText: 'Priority', isDense: true),
                items: const [DropdownMenuItem(value: 'all', child: Text('All priorities')), DropdownMenuItem(value: 'low', child: Text('Low')), DropdownMenuItem(value: 'normal', child: Text('Normal')), DropdownMenuItem(value: 'high', child: Text('High')), DropdownMenuItem(value: 'urgent', child: Text('Urgent'))],
                onChanged: (v) { setState(() => _priority = v ?? 'all'); _load(); },
              )),
            ]),
          ),
          if (widget.admin) Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6), child: FilterChip(label: const Text('Unassigned only'), selected: _unassignedOnly, onSelected: (v) { setState(() => _unassignedOnly = v); _load(); }))),
          const SizedBox(height: 8),
          Expanded(child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
              ? _ErrorState(message: _error!, onRetry: _load)
              : filtered.isEmpty
                ? _EmptyTickets(admin: widget.admin)
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final ticket = filtered[index];
                      return _TicketCard(ticket: ticket, admin: widget.admin, onAction: widget.admin ? (action) => _manageTicket(ticket, action) : null, onTap: () async {
                        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => TicketChatPage(ticket: ticket, admin: widget.admin)));
                        _load();
                      });
                    },
                  )),
        ]),
      ),
    );
  }
}

class CreateTicketPage extends StatefulWidget {
  const CreateTicketPage({super.key});
  @override
  State<CreateTicketPage> createState() => _CreateTicketPageState();
}

class _CreateTicketPageState extends State<CreateTicketPage> {
  final _subject = TextEditingController();
  final _description = TextEditingController();
  String _category = 'General';
  String _priority = 'normal';
  bool _saving = false;
  final _service = TicketService();

  static const _categories = <(String, String, IconData)>[
    ('General', 'General help', Symbols.help_center_rounded),
    ('Account', 'Login & profile', Symbols.account_circle_rounded),
    ('Payment', 'Billing & plans', Symbols.credit_card_rounded),
    ('Connection', 'VPN connection', Symbols.wifi_rounded),
    ('Bug report', 'Report a problem', Symbols.bug_report_rounded),
    ('Feature request', 'Suggest an idea', Symbols.lightbulb_rounded),
    ('Other', 'Something else', Symbols.more_horiz_rounded),
  ];

  @override
  void dispose() {
    _subject.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_subject.text.trim().length < 3 || _description.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add a subject and describe your issue to continue.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await _service.create(
        subject: _subject.text.trim(),
        category: _category,
        priority: _priority,
        description: _description.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _sectionLabel(String title, String subtitle) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      const SizedBox(height: 3),
      Text(subtitle, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
    ]),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fieldDecoration = InputDecoration(
      filled: true,
      fillColor: scheme.surface.withOpacity(.58),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: scheme.outlineVariant.withOpacity(.35))),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: scheme.outlineVariant.withOpacity(.35))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: scheme.primary.withOpacity(.8), width: 1.5)),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Create Ticket'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton(
              tooltip: 'Ticket help',
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                backgroundColor: scheme.surface.withOpacity(.96),
                shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
                builder: (ctx) => const SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(22, 8, 22, 28),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Before you send', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      SizedBox(height: 10),
                      Text('Choose the closest category, add a clear subject, and include steps or details that help our team understand the issue.'),
                    ]),
                  ),
                ),
              ),
              icon: const Icon(Icons.info_outline_rounded),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
        children: [
          _TicketGlassPanel(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 48, height: 48,
                decoration: BoxDecoration(
                  color: scheme.primary.withOpacity(.14),
                  borderRadius: BorderRadius.circular(17),
                ),
                child: Icon(Symbols.support_agent_rounded, color: scheme.primary, size: 27),
              ),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Let’s get this sorted.', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text('Tell us what’s going on. Our support team will take it from here.',
                  style: TextStyle(color: scheme.onSurfaceVariant, height: 1.35)),
              ])),
            ]),
          ),
          const SizedBox(height: 22),
          _sectionLabel('What do you need help with?', 'Select the category that best matches your issue.'),
          Wrap(
            spacing: 9,
            runSpacing: 9,
            children: _categories.map((item) {
              final selected = _category == item.$1;
              return ChoiceChip(
                selected: selected,
                showCheckmark: false,
                avatar: Icon(item.$3, size: 18, color: selected ? scheme.onPrimary : scheme.onSurfaceVariant),
                label: Text(item.$1),
                onSelected: (_) => setState(() => _category = item.$1),
                selectedColor: scheme.primary,
                backgroundColor: scheme.surface.withOpacity(.62),
                side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant.withOpacity(.45)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                labelStyle: TextStyle(color: selected ? scheme.onPrimary : scheme.onSurface, fontWeight: FontWeight.w700),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 9),
              );
            }).toList(),
          ),
          const SizedBox(height: 22),
          _TicketGlassPanel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _sectionLabel('Ticket details', 'A clear description helps us solve it faster.'),
              TextField(
                controller: _subject,
                maxLength: 120,
                textCapitalization: TextCapitalization.sentences,
                decoration: fieldDecoration.copyWith(
                  labelText: 'Subject',
                  hintText: 'e.g. Unable to connect',
                  prefixIcon: const Icon(Symbols.short_text_rounded),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 15),
              Text('Priority', style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onSurface)),
              const SizedBox(height: 9),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ('low', 'Low', Symbols.keyboard_arrow_down_rounded),
                ('normal', 'Normal', Symbols.remove_rounded),
                ('high', 'High', Symbols.keyboard_arrow_up_rounded),
                ('urgent', 'Urgent', Symbols.priority_high_rounded),
              ].map((item) {
                final selected = _priority == item.$1;
                return ChoiceChip(
                  selected: selected,
                  showCheckmark: false,
                  avatar: Icon(item.$3, size: 17, color: selected ? scheme.onPrimary : scheme.onSurfaceVariant),
                  label: Text(item.$2),
                  onSelected: (_) => setState(() => _priority = item.$1),
                  selectedColor: scheme.primary,
                  backgroundColor: scheme.surface.withOpacity(.62),
                  side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant.withOpacity(.45)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  labelStyle: TextStyle(color: selected ? scheme.onPrimary : scheme.onSurface, fontWeight: FontWeight.w700),
                );
              }).toList()),
              const SizedBox(height: 17),
              TextField(
                controller: _description,
                minLines: 5,
                maxLines: 9,
                maxLength: 10000,
                textCapitalization: TextCapitalization.sentences,
                decoration: fieldDecoration.copyWith(
                  labelText: 'Description',
                  hintText: 'Explain what happened, what you expected, and any useful details...',
                  alignLabelWithHint: true,
                  prefixIcon: const Padding(padding: EdgeInsets.only(bottom: 88), child: Icon(Symbols.notes_rounded)),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _saving ? null : _create,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
              elevation: 0,
            ),
            icon: _saving
              ? const SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Symbols.send_rounded),
            label: Text(_saving ? 'Creating ticket...' : 'Submit ticket', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 10),
          Center(child: Text('You can reply to our team from your ticket inbox.',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant))),
        ],
      ),
    );
  }
}

class _TicketGlassPanel extends StatelessWidget {
  const _TicketGlassPanel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: scheme.surface.withOpacity(.64),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: scheme.outlineVariant.withOpacity(.38)),
            boxShadow: [
              BoxShadow(color: scheme.shadow.withOpacity(.06), blurRadius: 24, offset: const Offset(0, 8)),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class _VoiceMessagePlayer extends StatefulWidget {
  const _VoiceMessagePlayer({required this.file, required this.own, required this.resolveUrl});
  final Map<String, dynamic> file;
  final bool own;
  final Future<Uri> Function() resolveUrl;
  @override State<_VoiceMessagePlayer> createState() => _VoiceMessagePlayerState();
}
class _VoiceMessagePlayerState extends State<_VoiceMessagePlayer> {
  late final AudioPlayer _audio = AudioPlayer();
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<void>? _completeSub;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _loading = false;
  @override void initState() {
    super.initState();
    final recorded = (widget.file['duration_ms'] as num?)?.toInt() ?? 0;
    if (recorded > 0) _duration = Duration(milliseconds: recorded);
    _positionSub = _audio.onPositionChanged.listen((v) { if (mounted) setState(() => _position = v); });
    _durationSub = _audio.onDurationChanged.listen((v) { if (mounted) setState(() => _duration = v); });
    _stateSub = _audio.onPlayerStateChanged.listen((v) {
      if (mounted) setState(() => _playing = v == PlayerState.playing);
    });
    _completeSub = _audio.onPlayerComplete.listen((_) { if (mounted) setState(() { _playing = false; _position = _duration; }); });
  }
  Future<void> _toggle() async {
    if (_loading) return;
    if (_playing) { await _audio.pause(); return; }
    if (_position > Duration.zero && _position < _duration) { await _audio.resume(); return; }
    setState(() => _loading = true);
    try {
      final uri = await widget.resolveUrl();
      await _audio.play(UrlSource(uri.toString()));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not play voice message: $e')));
    } finally { if (mounted) setState(() => _loading = false); }
  }
  String _clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '${h.toString().padLeft(2, '0')}:$m:$s' : '$m:$s';
  }
  @override void dispose() {
    _positionSub?.cancel(); _durationSub?.cancel(); _stateSub?.cancel(); _completeSub?.cancel(); _audio.dispose(); super.dispose();
  }
  @override Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = widget.own ? scheme.onPrimary : scheme.onSurface;
    final totalMs = _duration.inMilliseconds;
    final currentMs = _position.inMilliseconds.clamp(0, totalMs > 0 ? totalMs : 0);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: _loading ? null : _toggle,
          icon: _loading
            ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: foreground))
            : Icon(_playing ? Symbols.pause_circle_filled_rounded : Icons.play_circle_filled_rounded, color: foreground, size: 30),
        ),
        SizedBox(width: 190, child: Column(mainAxisSize: MainAxisSize.min, children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5), overlayShape: const RoundSliderOverlayShape(overlayRadius: 10)),
            child: Slider(
              min: 0, max: totalMs > 0 ? totalMs.toDouble() : 1,
              value: totalMs > 0 ? currentMs.toDouble() : 0,
              onChanged: totalMs <= 0 ? null : (v) => setState(() => _position = Duration(milliseconds: v.round())),
              onChangeEnd: totalMs <= 0 ? null : (v) => _audio.seek(Duration(milliseconds: v.round())),
              activeColor: foreground, inactiveColor: foreground.withValues(alpha: .25),
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(_clock(_position), style: TextStyle(fontSize: 10, color: foreground.withValues(alpha: .8))),
            Text(_clock(_duration), style: TextStyle(fontSize: 10, color: foreground.withValues(alpha: .8))),
          ]),
        ])),
      ]),
    );
  }
}

class _PulsingSendButton extends StatefulWidget {
  const _PulsingSendButton({required this.onPressed});
  final VoidCallback onPressed;
  @override State<_PulsingSendButton> createState() => _PulsingSendButtonState();
}
class _PulsingSendButtonState extends State<_PulsingSendButton> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 850))..repeat(reverse: true);
  @override void dispose() { _pulse.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => ScaleTransition(
    scale: Tween<double>(begin: .92, end: 1.08).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
    child: IconButton.filled(tooltip: 'Send voice message', onPressed: widget.onPressed,
      style: IconButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.primary, foregroundColor: Theme.of(context).colorScheme.onPrimary),
      icon: const Icon(Symbols.send_rounded)),
  );
}

class TicketChatPage extends StatefulWidget {
  const TicketChatPage({super.key, required this.ticket, this.admin = false});
  final Map<String, dynamic> ticket;
  final bool admin;
  @override
  State<TicketChatPage> createState() => _TicketChatPageState();
}

class _TicketChatPageState extends State<TicketChatPage> {
  final _service = TicketService();
  final _auth = VoidcoreAuthService();
  final _composer = TextEditingController();
  final _composerFocus = FocusNode();
  final _scroll = ScrollController();
  final _recorder = AudioRecorder();
  final _player = AudioPlayer();
  List<Map<String, dynamic>> _messages = [];
  List<Map<String, dynamic>> _notes = [];
  List<Map<String, dynamic>> _pending = [];
  Map<String, dynamic>? _ticket;
  String? _userId;
  bool _loading = true;
  bool _sending = false;
  Map<String, dynamic>? _optimisticMessage;
  Map<String, dynamic>? _replyTo;
  String? _editingMessageId;
  bool _recording = false;
  bool _recordingLocked = false;
  bool _recordingPaused = false;
  bool _cancelRecordingGesture = false;
  Offset? _recordingOrigin;
  final Stopwatch _recordingWatch = Stopwatch();
  Timer? _recordingTicker;
  Duration _recordingElapsed = Duration.zero;
  bool _emojiOpen = false;
  bool _showScrollToBottom = false;
  static const _emojiGroups = <String, List<String>>{
    'Smileys': ['😀','😃','😄','😁','😆','😅','😂','🤣','😊','😇','🙂','🙃','😉','😍','🥰','😘','😎','🤔','😭','😢','😡','🥳','🤯','💀'],
    'Gestures': ['👋','🤚','✋','👌','🤌','🤏','✌️','🤞','🤟','🤘','🤙','👈','👉','👍','👎','👏','🙌','🙏','💪','🫶'],
    'Animals': ['🐶','🐱','🐭','🐹','🐰','🦊','🐻','🐼','🐨','🐯','🦁','🐸','🐵','🐧','🐦','🦄','🐝','🦋'],
    'Food': ['🍎','🍉','🍇','🍓','🍒','🍑','🥭','🍍','🥑','🍕','🍔','🍟','🌮','🍿','🍩','🍪','🍰','☕'],
    'Activities': ['⚽','🏀','🏈','🎮','🎯','🎸','🎧','🏆','🎲','🚀','🔥','⚡','✨','🎉','🎊'],
    'Travel': ['🚗','🚕','🚌','🚓','✈️','🚀','🚲','🏠','🌍','🌙','☀️','⭐'],
    'Objects': ['💻','📱','⌨️','🖥️','💡','📷','🔒','🔑','💎','📌','📎','✉️'],
    'Symbols': ['❤️','🧡','💛','💚','💙','💜','🖤','🤍','💯','✅','❌','⚠️','❓','❗'],
  };
  bool _hasLoadedMessages = false;
  Timer? _refreshTimer;
  String? _error;

  @override
  void initState() {
    super.initState();
    _composer.addListener(_composerChanged);
    _scroll.addListener(_scrollChanged);
    _ticket = Map<String, dynamic>.from(widget.ticket);
    _load();
    _refreshTimer = Timer.periodic(const Duration(seconds: 2), (_) => _load(silent: true));
  }
  void _composerChanged() { if (mounted) setState(() {}); }

  void _scrollChanged() {
    if (!_scroll.hasClients || !mounted) return;
    final show = _scroll.position.maxScrollExtent - _scroll.position.pixels > 140;
    if (show != _showScrollToBottom) setState(() => _showScrollToBottom = show);
  }

  void _scrollToBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
  }

  void _toggleEmojiKeyboard() {
    if (_emojiOpen) {
      setState(() => _emojiOpen = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _composerFocus.requestFocus();
      });
    } else {
      _composerFocus.unfocus();
      FocusScope.of(context).unfocus();
      setState(() => _emojiOpen = true);
    }
  }

  void _insertEmoji(String emoji) {
    final value = _composer.value;
    final text = value.text;
    final start = value.selection.start < 0 ? text.length : value.selection.start;
    final end = value.selection.end < 0 ? text.length : value.selection.end;
    final next = text.replaceRange(start, end, emoji);
    _composer.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: start + emoji.length));
  }

  @override
  void dispose() { _refreshTimer?.cancel(); _recordingTicker?.cancel(); _composer.removeListener(_composerChanged); _scroll.removeListener(_scrollChanged); _composer.dispose(); _composerFocus.dispose(); _scroll.dispose(); _recorder.dispose(); _player.dispose(); super.dispose(); }

  Future<void> _load({bool silent = false}) async {
    try {
      final user = await _auth.currentUser();
      final data = await _service.messages('${_ticket!['id']}');
      if (!mounted) return;
      final nextMessages = (data['messages'] as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      final optimistic = _optimisticMessage;
      if (_sending && optimistic != null) {
        nextMessages.removeWhere((m) => m['id'] == optimistic['id']);
        nextMessages.add(optimistic);
      }
      setState(() {
        _userId = user?['id']?.toString();
        _ticket = Map<String, dynamic>.from(data['ticket'] as Map);
        _messages = nextMessages;
        _hasLoadedMessages = true;
        _notes = (data['notes'] as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _loading = false; _error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) { if (_scroll.hasClients && !silent) _scroll.jumpTo(_scroll.position.maxScrollExtent); });
    } catch (e) { if (mounted) setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; }); }
  }

  Future<void> _pickFiles() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;

      final selectedFiles = <Map<String, dynamic>>[];
      for (final file in files) {
        final bytes = await file.readAsBytes();
        selectedFiles.add({
          'name': file.name,
          'mime': _mimeFor(file.name),
          'size': bytes.length,
          'bytes': bytes,
        });
      }

      if (selectedFiles.isNotEmpty && mounted) {
        setState(() => _pending.addAll(selectedFiles));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not select files: $e')),
        );
      }
    }
  }

  String _mimeFor(String name) {
    final ext = name.split('.').last.toLowerCase();
    const map = {'jpg':'image/jpeg','jpeg':'image/jpeg','png':'image/png','webp':'image/webp','gif':'image/gif','mp4':'video/mp4','mov':'video/quicktime','mp3':'audio/mpeg','m4a':'audio/mp4','aac':'audio/aac','ogg':'audio/ogg','wav':'audio/wav','pdf':'application/pdf','txt':'text/plain','zip':'application/zip','doc':'application/msword','docx':'application/vnd.openxmlformats-officedocument.wordprocessingml.document','xls':'application/vnd.ms-excel','xlsx':'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'};
    return map[ext] ?? 'application/octet-stream';
  }

  Future<void> _startRecording(LongPressStartDetails details) async {
    if (_recording || _sending || _editingMessageId != null) return;
    if (!await _recorder.hasPermission()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Microphone permission is required.')));
      return;
    }
    final path = '${Directory.systemTemp.path}/voidcore-ticket-${DateTime.now().millisecondsSinceEpoch}.m4a';
    try {
      await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 96000, sampleRate: 44100), path: path);
      if (!mounted) return;
      _recordingWatch..reset()..start();
      _recordingOrigin = details.globalPosition;
      _recordingTicker?.cancel();
      _recordingTicker = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (mounted && !_recordingPaused) setState(() => _recordingElapsed = _recordingWatch.elapsed);
      });
      setState(() { _recording = true; _recordingLocked = false; _recordingPaused = false; _cancelRecordingGesture = false; _recordingElapsed = Duration.zero; _emojiOpen = false; });
      _composerFocus.unfocus();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not start recording: $e')));
    }
  }
  void _moveRecording(LongPressMoveUpdateDetails details) {
    if (!_recording || _recordingLocked || _recordingOrigin == null) return;
    final dx = details.globalPosition.dx - _recordingOrigin!.dx;
    final dy = details.globalPosition.dy - _recordingOrigin!.dy;
    if (dy < -75) setState(() { _recordingLocked = true; _cancelRecordingGesture = false; });
    else { final cancel = dx < -75; if (cancel != _cancelRecordingGesture) setState(() => _cancelRecordingGesture = cancel); }
  }
  Future<void> _endRecordingGesture() async {
    if (!_recording || _recordingLocked) return;
    await _finishRecording(cancel: _cancelRecordingGesture);
  }
  Future<void> _toggleRecordingPause() async {
    if (!_recording) return;
    try {
      if (_recordingPaused) { await _recorder.resume(); _recordingWatch.start(); }
      else { await _recorder.pause(); _recordingWatch.stop(); }
      if (mounted) setState(() => _recordingPaused = !_recordingPaused);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not change recording state: $e')));
    }
  }
  Future<void> _finishRecording({required bool cancel}) async {
    if (!_recording) return;
    _recordingTicker?.cancel(); _recordingWatch.stop();
    final durationMs = _recordingWatch.elapsedMilliseconds;
    String? path;
    try { path = await _recorder.stop(); } catch (_) {}
    if (mounted) setState(() { _recording = false; _recordingLocked = false; _recordingPaused = false; _cancelRecordingGesture = false; _recordingOrigin = null; _recordingElapsed = Duration.zero; });
    if (path == null) return;
    final file = File(path);
    if (cancel) { try { await file.delete(); } catch (_) {} return; }
    try {
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() => _pending.add({'name': 'Voice message.m4a', 'mime': 'audio/mp4', 'size': bytes.length, 'bytes': bytes, 'duration_ms': durationMs}));
      try { await file.delete(); } catch (_) {}
      await _send();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not prepare voice message: $e')));
    }
  }
  String _recordingClock(Duration value) {
    final tenths = (value.inMilliseconds % 1000) ~/ 100;
    if (value.inMinutes == 0) {
      return '${value.inSeconds}.$tenths';
    }
    return '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}.$tenths';
  }
  Widget _recordingBar(ColorScheme scheme) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
    child: Row(children: [
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_recordingPaused ? 'Paused' : 'Recording', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant)),
        Text(_recordingClock(_recordingElapsed), style: TextStyle(fontFeatures: const [ui.FontFeature.tabularFigures()], color: scheme.onSurface, fontSize: 15, fontWeight: FontWeight.w700)),
      ]),
      const SizedBox(width: 12),
      if (_recordingLocked)
        const Spacer()
      else
        Expanded(child: Center(child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          child: Row(
            key: ValueKey(_cancelRecordingGesture),
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Symbols.keyboard_arrow_left_rounded, size: 20, color: _cancelRecordingGesture ? Colors.red : scheme.onSurfaceVariant),
              const SizedBox(width: 3),
              Text('Slide to cancel', style: TextStyle(fontWeight: FontWeight.w600, color: _cancelRecordingGesture ? Colors.red : scheme.onSurfaceVariant)),
            ],
          ),
        ))),
      if (_recordingLocked) ...[
        IconButton.filledTonal(
          tooltip: _recordingPaused ? 'Resume recording' : 'Pause recording',
          onPressed: _toggleRecordingPause,
          icon: Icon(_recordingPaused ? Symbols.play_arrow_rounded : Symbols.pause_rounded),
        ),
        const SizedBox(width: 8),
        _PulsingSendButton(onPressed: () => _finishRecording(cancel: false)),
      ],
    ]),
  );

  Future<void> _send() async {
    if (_sending) return;
    final body = _composer.text.trim();
    if (_editingMessageId != null) {
      if (body.isEmpty) return;
      final id = _editingMessageId!;
      setState(() => _sending = true);
      try {
        await _service.updateMessage('${_ticket!['id']}', id, body);
        if (mounted) setState(() { _editingMessageId = null; _composer.clear(); });
        await _load();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      } finally { if (mounted) setState(() => _sending = false); }
      return;
    }
    if (body.isEmpty && _pending.isEmpty) return;
    final pendingFiles = List<Map<String, dynamic>>.from(_pending);
    final replyTarget = _replyTo;
    final optimisticId = 'pending-${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _sending = true;
      _optimisticMessage = {'id': optimisticId, 'sender_id': _userId, 'body': body, 'created_at': DateTime.now().toUtc().toIso8601String(), 'attachments': <Map<String, dynamic>>[], 'local_pending': true};
      _messages = [..._messages, _optimisticMessage!];
      _composer.clear(); _pending.clear(); _replyTo = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
    try {
      final attachments = <Map<String, dynamic>>[];
      for (final file in pendingFiles) {
        attachments.add(await _service.upload('${_ticket!['id']}', file['name'].toString(), file['mime'].toString(), file['bytes'] as Uint8List, durationMs: (file['duration_ms'] as num?)?.toInt()));
      }
      await _service.reply('${_ticket!['id']}', body, attachments, replyToId: replyTarget?['id']?.toString());
      if (mounted) setState(() => _optimisticMessage = null);
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() {
          _messages.removeWhere((m) => m['id'] == optimisticId); _optimisticMessage = null;
          _composer.text = body; _pending = pendingFiles; _replyTo = replyTarget;
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    } finally { if (mounted) setState(() => _sending = false); }
  }

  Future<void> _openMedia(Map<String, dynamic> file) async {
    final mime = file['mime']?.toString() ?? '';
    final uri = await _service.downloadUrl('${_ticket!['id']}', file['path'].toString());
    if (!mounted) return;
    if (mime.startsWith('image/')) {
      await showDialog<void>(
        context: context,
        barrierColor: Colors.black,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.black,
          insetPadding: EdgeInsets.zero,
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 5,
                  child: Center(
                    child: Image.network(
                      uri.toString(),
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(
                        Symbols.broken_image_rounded,
                        color: Colors.white,
                        size: 48,
                      ),
                      loadingBuilder: (context, child, progress) => progress == null
                          ? child
                          : const Center(child: CircularProgressIndicator()),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: SafeArea(
                  child: IconButton.filledTonal(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Symbols.close_rounded),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } else if (mime.startsWith('video/')) {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open this video.')),
        );
      }
    }
  }

  Future<void> _attachmentAction(Map<String, dynamic> message, int index, Map<String, dynamic> file) async {
    final own = message['sender_id'] == _userId;
    final canManage = widget.admin || own;
    final action = await showModalBottomSheet<String>(context: context, builder: (ctx) => SafeArea(child: Wrap(children: [
      ListTile(leading: const Icon(Symbols.download_rounded), title: const Text('Open / Download'), onTap: () => Navigator.pop(ctx, 'download')),
      if (canManage) ListTile(leading: const Icon(Symbols.edit_rounded), title: const Text('Rename'), onTap: () => Navigator.pop(ctx, 'rename')),
      if (canManage) ListTile(leading: const Icon(Symbols.delete_outline_rounded, color: Colors.red), title: const Text('Delete attachment'), onTap: () => Navigator.pop(ctx, 'delete')),
    ])));
    if (action == 'download') {
      final uri = await _service.downloadUrl('${_ticket!['id']}', file['path'].toString());
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (action == 'delete') {
      await _service.deleteAttachment('${_ticket!['id']}', message['id'].toString(), index);
      await _load();
    } else if (action == 'rename') {
      final controller = TextEditingController(text: file['name'].toString());
      final name = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(title: const Text('Rename attachment'), content: TextField(controller: controller, autofocus: true), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Save'))]));
      controller.dispose();
      if (name != null && name.isNotEmpty) {
        await _service.renameAttachment('${_ticket!['id']}', message['id'].toString(), index, name);
        _load();
      }
    }
  }

  final Set<String> _selectedMessageIds = <String>{};

  bool _canManageMessage(Map<String, dynamic> message) =>
      widget.admin || message['sender_id'] == _userId;

  void _toggleMessageSelection(Map<String, dynamic> message) {
    final id = message['id']?.toString();
    if (id == null || id.startsWith('pending-')) return;
    setState(() {
      if (!_selectedMessageIds.add(id)) _selectedMessageIds.remove(id);
    });
  }

  void _clearMessageSelection() {
    if (_selectedMessageIds.isEmpty) return;
    setState(() => _selectedMessageIds.clear());
  }

  Future<void> _replyToMessage(Map<String, dynamic> message) async {
    _clearMessageSelection();
    setState(() => _replyTo = Map<String, dynamic>.from(message));
    _composerFocus.requestFocus();
  }

  Future<void> _editMessage(Map<String, dynamic> message) async {
    if (message['sender_id'] != _userId || message['local_pending'] == true) return;
    _clearMessageSelection();
    setState(() {
      _replyTo = null;
      _editingMessageId = message['id'].toString();
      _composer.text = message['body']?.toString() ?? '';
      _composer.selection = TextSelection.collapsed(offset: _composer.text.length);
      _emojiOpen = false;
    });
    _composerFocus.requestFocus();
  }

  void _cancelEdit() {
    setState(() { _editingMessageId = null; _composer.clear(); });
  }

  Future<void> _deleteMessageFromMenu(Map<String, dynamic> message) async {
    final own = message['sender_id'] == _userId;
    bool alsoForEveryone = own;
    final recipientName = widget.admin
        ? (_ticket?['username']?.toString() ?? 'user')
        : 'support';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) => AlertDialog(
        title: const Text('Delete message?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('This message will be removed from your chat.'),
          if (own) CheckboxListTile(
            contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
            value: alsoForEveryone,
            title: Text('Also delete for $recipientName'),
            onChanged: (v) => setDialogState(() => alsoForEveryone = v ?? false),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), style: FilledButton.styleFrom(backgroundColor: Colors.red), child: const Text('Delete')),
        ],
      )),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _service.deleteMessage('${_ticket!['id']}', message['id'].toString(), forEveryone: own && alsoForEveryone);
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  Future<void> _showMessageActions(Map<String, dynamic> message) async {
    if (message['local_pending'] == true) return;
    final own = message['sender_id'] == _userId;
    final action = await showModalBottomSheet<String>(
      context: context, showDragHandle: true,
      builder: (ctx) => SafeArea(child: Wrap(children: [
        ListTile(leading: const Icon(Symbols.reply_rounded), title: const Text('Reply'), onTap: () => Navigator.pop(ctx, 'reply')),
        if (own) ListTile(leading: const Icon(Symbols.edit_rounded), title: const Text('Edit'), onTap: () => Navigator.pop(ctx, 'edit')),
        ListTile(leading: const Icon(Symbols.delete_outline_rounded, color: Colors.red), title: const Text('Delete'), onTap: () => Navigator.pop(ctx, 'delete')),
        ListTile(leading: const Icon(Symbols.content_copy_rounded), title: const Text('Copy'), onTap: () => Navigator.pop(ctx, 'copy')),
      ])),
    );
    if (!mounted || action == null) return;
    if (action == 'reply') await _replyToMessage(message);
    if (action == 'edit') await _editMessage(message);
    if (action == 'delete') await _deleteMessageFromMenu(message);
    if (action == 'copy') {
      final text = message['body']?.toString() ?? '';
      if (text.isNotEmpty) await Clipboard.setData(ClipboardData(text: text));
    }
  }

  Future<void> _deleteSelectedMessages() async {
    final ids = _selectedMessageIds.toList();
    if (ids.isEmpty) return;
    final selectedMessages = _messages.where((m) => ids.contains(m['id']?.toString())).toList();
    final allOwn = selectedMessages.isNotEmpty &&
        selectedMessages.every((m) => m['sender_id'] == _userId);
    bool alsoForEveryone = allOwn;
    final recipientName = widget.admin
        ? (_ticket?['username']?.toString() ?? 'user')
        : 'support';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) => AlertDialog(
        title: Text('Delete ${ids.length} message${ids.length == 1 ? '' : 's'}?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Selected messages will be removed from your chat.'),
          if (allOwn) CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: alsoForEveryone,
            title: Text('Also delete for $recipientName'),
            onChanged: (v) => setDialogState(() => alsoForEveryone = v ?? false),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      )),
    );
    if (confirmed != true || !mounted) return;
    try {
      for (final id in ids) {
        await _service.deleteMessage(
          '${_ticket!['id']}',
          id,
          forEveryone: allOwn && alsoForEveryone,
        );
      }
      _clearMessageSelection();
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      await _load();
    }
  }

  Future<void> _messageMenu(Map<String, dynamic> message) async {
    if (_selectedMessageIds.isNotEmpty) {
      _toggleMessageSelection(message);
      return;
    }
    _toggleMessageSelection(message);
  }

  Future<void> _messageToolbarAction(String action) async {
    if (_selectedMessageIds.isEmpty) return;
    if (action == 'delete') {
      await _deleteSelectedMessages();
      return;
    }
    if (_selectedMessageIds.length != 1) return;
    final id = _selectedMessageIds.first;
    Map<String, dynamic>? message;
    for (final item in _messages) {
      if (item['id'].toString() == id) { message = item; break; }
    }
    if (message == null) { _clearMessageSelection(); return; }
    if (action == 'reply') {
      await _replyToMessage(message);
    } else if (action == 'edit') {
      await _editMessage(message);
    } else if (action == 'copy') {
      final text = message['body']?.toString() ?? '';
      if (text.isNotEmpty) await Clipboard.setData(ClipboardData(text: text));
    }
  }

  Future<void> _handleTicketAction(String choice) async {
    try {
      if (choice == 'close') await _service.updateTicket('${_ticket!['id']}', {'status': 'closed'});
      else if (choice.startsWith('status:')) await _service.updateTicket('${_ticket!['id']}', {'status': choice.substring(7)});
      else if (choice.startsWith('priority:')) await _service.updateTicket('${_ticket!['id']}', {'priority': choice.substring(9)});
      else if (choice == 'assign') await _service.updateTicket('${_ticket!['id']}', {'assignedTo': _userId});
      else if (choice == 'note') {
        final c = TextEditingController();
        final note = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
          title: const Text('Internal note'), content: TextField(controller: c, minLines: 3, maxLines: 6),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add note'))],
        ));
        c.dispose();
        if (note != null && note.isNotEmpty) await _service.addInternalNote('${_ticket!['id']}', note);
      } else if (choice == 'rename') {
        final c = TextEditingController(text: _ticket!['subject'].toString());
        final subject = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
          title: const Text('Rename ticket'), content: TextField(controller: c, maxLength: 120),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save'))],
        ));
        c.dispose();
        if (subject != null && subject.length >= 3) await _service.updateTicket('${_ticket!['id']}', {'subject': subject});
      } else if (choice == 'delete') {
        final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
          title: const Text('Delete ticket?'), content: const Text('This ticket will be removed from your ticket list.'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete'))],
        ));
        if (ok == true) { await _service.deleteTicket('${_ticket!['id']}'); if (mounted) Navigator.pop(context); return; }
      }
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  List<PopupMenuEntry<String>> _ticketMenuItems() => [
    if (widget.admin) ...[
      const PopupMenuItem(value: 'status:open', child: Text('Set status: Open')),
      const PopupMenuItem(value: 'status:in_progress', child: Text('Set status: In progress')),
      const PopupMenuItem(value: 'status:answered', child: Text('Set status: Answered')),
      const PopupMenuItem(value: 'status:closed', child: Text('Set status: Closed')),
      const PopupMenuDivider(),
      const PopupMenuItem(value: 'priority:low', child: Text('Priority: Low')),
      const PopupMenuItem(value: 'priority:normal', child: Text('Priority: Normal')),
      const PopupMenuItem(value: 'priority:high', child: Text('Priority: High')),
      const PopupMenuItem(value: 'priority:urgent', child: Text('Priority: Urgent')),
      const PopupMenuDivider(),
      const PopupMenuItem(value: 'assign', child: Text('Assign to me')),
      const PopupMenuItem(value: 'note', child: Text('Add internal note')),
    ] else if (_ticket!['status'] != 'closed')
      const PopupMenuItem(value: 'close', child: Text('Close ticket')),
    const PopupMenuDivider(),
    const PopupMenuItem(value: 'rename', child: Text('Rename ticket')),
    const PopupMenuItem(value: 'delete', child: Text('Delete ticket')),
  ];

  @override
  Widget build(BuildContext context) {
    final ticket = _ticket!;
    final scheme = Theme.of(context).colorScheme;
    final incomingBubbleColor = scheme.brightness == Brightness.dark
        ? const Color(0xFF34363B)
        : const Color(0xFFE5E7EB);
    final incomingTextColor = scheme.brightness == Brightness.dark
        ? Colors.white
        : const Color(0xFF202124);
    return Scaffold(
      appBar: AppBar(
        leading: _selectedMessageIds.isNotEmpty
            ? IconButton(style: IconButton.styleFrom(shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero)), tooltip: 'Cancel selection', onPressed: _clearMessageSelection, icon: const Icon(Symbols.close_rounded))
            : null,
        title: _selectedMessageIds.isNotEmpty
            ? Text('${_selectedMessageIds.length} selected')
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(ticket['subject']?.toString() ?? 'Ticket', maxLines: 1, overflow: TextOverflow.ellipsis),
                Text('Ticket #${ticket['ticket_number']}', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
              ]),
        actions: _selectedMessageIds.isNotEmpty
            ? [
                if (_selectedMessageIds.length == 1) ...[
                  IconButton(style: IconButton.styleFrom(shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero)), tooltip: 'Reply', onPressed: () => _messageToolbarAction('reply'), icon: const Icon(Symbols.reply_rounded)),
                  IconButton(style: IconButton.styleFrom(shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero)), tooltip: 'Copy', onPressed: () => _messageToolbarAction('copy'), icon: const Icon(Symbols.content_copy_rounded)),
                  if (_messages.any((m) => m['id'].toString() == _selectedMessageIds.first && m['sender_id'] == _userId))
                    IconButton(style: IconButton.styleFrom(shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero)), tooltip: 'Edit', onPressed: () => _messageToolbarAction('edit'), icon: const Icon(Symbols.edit_rounded)),
                ],
                if (_selectedMessageIds.isNotEmpty)
                  IconButton(style: IconButton.styleFrom(shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero)), tooltip: 'Delete', onPressed: _deleteSelectedMessages, icon: const Icon(Symbols.delete_outline_rounded)),
              ]
            : [
                PopupMenuButton<String>(
                  tooltip: 'Ticket options',
                  icon: const Icon(Symbols.more_vert_rounded),
                  onSelected: _handleTicketAction,
                  itemBuilder: (_) => _ticketMenuItems(),
                ),
              ],
      ),
      body: Column(children: [
        Container(
          width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: scheme.surfaceContainerLow,
          child: Row(children: [
            _StatusPill(value: ticket['status']?.toString() ?? 'open'),
            const SizedBox(width: 8), _PriorityPill(value: ticket['priority']?.toString() ?? 'normal'),
            const Spacer(), if (ticket['assigned_to'] != null) Text('Assigned: ${ticket['assignee'] ?? 'Staff'}', style: Theme.of(context).textTheme.labelSmall),
          ]),
        ),
        if (widget.admin && _notes.isNotEmpty) Container(
          constraints: const BoxConstraints(maxHeight: 112),
          width: double.infinity,
          color: Colors.amber.withValues(alpha: .10),
          child: ListView.builder(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7), itemCount: _notes.length, itemBuilder: (context, i) => Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text('INTERNAL NOTE  •  ${_notes[i]['body']}', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurface)),
          )),
        ),
        Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : _error != null ? _ErrorState(message: _error!, onRetry: _load) : ListView.builder(
          controller: _scroll, padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
          itemCount: _messages.length,
          itemBuilder: (context, i) {
            final message = _messages[i];
            final own = message['sender_id'] == _userId;
            final sender = message['sender'] is Map ? Map<String, dynamic>.from(message['sender']) : <String, dynamic>{};
            final senderTag = sender['tag'] is Map ? Map<String, dynamic>.from(sender['tag'] as Map) : <String, dynamic>{};
            final senderTagHex = senderTag['color']?.toString() ?? '';
            final senderTagColor = RegExp(r'^#[0-9A-Fa-f]{6}
                alignment: own ? Alignment.centerRight : Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .82),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: own ? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [scheme.primary, Color.lerp(scheme.primary, scheme.tertiary, .28)!]) : null,
                      color: own ? null : incomingBubbleColor,
                      border: own ? null : Border.all(color: scheme.outlineVariant.withValues(alpha: .45)),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: scheme.brightness == Brightness.dark ? .12 : .045), blurRadius: 12, offset: const Offset(0, 4))],
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(18), topRight: const Radius.circular(18),
                        bottomLeft: Radius.circular(own ? 18 : 4), bottomRight: Radius.circular(own ? 4 : 18),
                      ),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (!own) Row(mainAxisSize: MainAxisSize.min, children: [
                        AccountAvatar(
                          name: (sender['username'] ?? 'VOIDCORE User').toString(),
                          photoUrl: sender['avatar_url']?.toString(),
                          radius: 11,
                          backgroundColor: scheme.primary.withValues(alpha: .16),
                          foregroundColor: scheme.primary,
                        ),
                        const SizedBox(width: 7),
                        Flexible(child: Text((sender['username'] ?? 'VOIDCORE User').toString(), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: incomingTextColor))),
                        if (senderTag['name'] != null && senderTag['name'].toString().trim().isNotEmpty && senderTagColor != null) ...[
                          const SizedBox(width: 7),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: senderTagColor.withValues(alpha: .16),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: senderTagColor.withValues(alpha: .42), width: .7),
                            ),
                            child: Text(
                              senderTag['name'].toString().toUpperCase(),
                              style: TextStyle(color: senderTagColor, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .35),
                            ),
                          ),
                        ],
                        if (sender['badge'] != null) ...[
                          const SizedBox(width: 7),
                          Text(sender['badge'].toString(), style: const TextStyle(color: Colors.red, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .7)),
                        ],
                      ]),
                      if (message['reply_to_id'] != null) ...[
                        Builder(builder: (context) {
                          Map<String, dynamic>? parent;
                          for (final candidate in _messages) {
                            if (candidate['id'].toString() == message['reply_to_id'].toString()) {
                              parent = candidate;
                              break;
                            }
                          }
                          final parentSender = parent?['sender'] is Map ? (parent!['sender'] as Map)['username']?.toString() : null;
                          return Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 7, bottom: 2),
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                            decoration: BoxDecoration(
                              color: (own ? scheme.onPrimary : scheme.primary).withValues(alpha: .10),
                              border: Border(left: BorderSide(color: own ? scheme.onPrimary : scheme.primary, width: 3)),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(parentSender ?? 'Reply', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: own ? scheme.onPrimary : scheme.primary)),
                              Text(parent == null ? 'Original message unavailable' : ((parent['body']?.toString().isNotEmpty == true) ? parent['body'].toString() : 'Attachment'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: own ? scheme.onPrimary : incomingTextColor)),
                            ]),
                          );
                        }),
                      ],
                      if ((message['body'] ?? '').toString().isNotEmpty) Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(message['body'].toString(), style: TextStyle(color: own ? scheme.onPrimary : incomingTextColor, height: 1.35)),
                      ),
                      for (var j = 0; j < attachments.length; j++)
                        if ((attachments[j]['mime']?.toString() ?? '').startsWith('audio/'))
                          _VoiceMessagePlayer(
                            file: attachments[j], own: own,
                            resolveUrl: () => _service.downloadUrl('${ticket['id']}', attachments[j]['path'].toString()),
                          )
                        else
                          _AttachmentTile(
                            file: attachments[j], own: own,
                            onTap: () => _attachmentAction(message, j, attachments[j]),
                            onOpenMedia: () => _openMedia(attachments[j]),
                            resolveUrl: () => _service.downloadUrl('${ticket['id']}', attachments[j]['path'].toString()),
                            onPlay: () async {
                              final uri = await _service.downloadUrl('${ticket['id']}', attachments[j]['path'].toString());
                              await _player.stop(); await _player.play(UrlSource(uri.toString()));
                            },
                          ),
                      const SizedBox(height: 4),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(_time(message['created_at']), style: TextStyle(fontSize: 10, color: own ? scheme.onPrimary.withValues(alpha: .72) : incomingTextColor.withValues(alpha: .65))),
                        if (message['edited_at'] != null) ...[
                          const SizedBox(width: 5),
                          Text('edited', style: TextStyle(fontSize: 10, color: own ? scheme.onPrimary.withValues(alpha: .72) : incomingTextColor.withValues(alpha: .65))),
                        ],
                        if (own) ...[
                          const SizedBox(width: 5),
                          Icon(message['local_pending'] == true
                              ? Symbols.schedule_rounded
                              : (message['read_by_other'] == true ? Symbols.done_all_rounded : Symbols.done_rounded),
                            size: 13,
                            color: scheme.onPrimary.withValues(alpha: .78)),
                        ],
                      ],)
                    ]),
                  ),
                ),
              );
            final selected = _selectedMessageIds.contains(message['id']?.toString());
            return GestureDetector(
              key: ValueKey(message['id']),
              onLongPress: () => _messageMenu(message),
              onTap: _selectedMessageIds.isNotEmpty ? () => _toggleMessageSelection(message) : () => _showMessageActions(message),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                decoration: BoxDecoration(
                  color: selected ? scheme.primary.withValues(alpha: .14) : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  border: selected ? Border.all(color: scheme.primary, width: 1.5) : null,
                ),
                padding: selected ? const EdgeInsets.symmetric(vertical: 3) : EdgeInsets.zero,
                child: Row(
                  children: [
                    if (_selectedMessageIds.isNotEmpty && !own)
                      _MessageSelectionControl(selected: selected, color: scheme.primary, onTap: () => _toggleMessageSelection(message)),
                    Expanded(
                      child: message['local_pending'] == true
                        ? TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: 1),
                            duration: const Duration(milliseconds: 320),
                            curve: Curves.easeOutCubic,
                            builder: (context, value, child) => Opacity(
                              opacity: value,
                              child: Transform.translate(
                                offset: Offset(18 * (1 - value), 14 * (1 - value)),
                                child: child,
                              ),
                            ),
                            child: bubble,
                          )
                        : bubble,
                    ),
                    if (_selectedMessageIds.isNotEmpty && own)
                      _MessageSelectionControl(selected: selected, color: scheme.primary, onTap: () => _toggleMessageSelection(message)),
                  ],
                ),
                ),
            );
          },
        )),
        if (_editingMessageId != null) Container(
          width: double.infinity, margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: scheme.primary.withValues(alpha: .10), borderRadius: BorderRadius.circular(12), border: Border(left: BorderSide(color: scheme.primary, width: 3))),
          child: Row(children: [Icon(Symbols.edit_rounded, color: scheme.primary, size: 18), const SizedBox(width: 8), const Expanded(child: Text('Editing message', style: TextStyle(fontWeight: FontWeight.w800))), IconButton(onPressed: _cancelEdit, icon: const Icon(Symbols.close_rounded))]),
        ),
        if (_replyTo != null && _editingMessageId == null) Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(12),
            border: Border(left: BorderSide(color: scheme.primary, width: 3)),
          ),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Replying to ${(_replyTo!['sender'] is Map ? (_replyTo!['sender'] as Map)['username'] : null) ?? (_replyTo!['sender_id'] == _userId ? 'You' : 'Support')}', style: TextStyle(fontWeight: FontWeight.w800, color: scheme.primary, fontSize: 12)),
              Text((_replyTo!['body']?.toString().isNotEmpty == true) ? _replyTo!['body'].toString() : 'Attachment', maxLines: 1, overflow: TextOverflow.ellipsis),
            ])),
            IconButton(tooltip: 'Cancel reply', onPressed: () => setState(() => _replyTo = null), icon: const Icon(Symbols.close_rounded)),
          ]),
        ),
        if (_pending.isNotEmpty) SizedBox(height: 80, child: ListView(
          scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          children: [for (var i=0;i<_pending.length;i++) Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InputChip(label: SizedBox(width: 110, child: Text(_pending[i]['name'].toString(), overflow: TextOverflow.ellipsis)), onDeleted: () => setState(() => _pending.removeAt(i))),
          )],
        )),
        if (ticket['status'] != 'closed') SafeArea(top: false, child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: _emojiOpen ? Container(
                height: 252, width: double.infinity,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                color: scheme.surfaceContainer,
                child: DefaultTabController(
                  length: _emojiGroups.length,
                  child: Column(children: [
                    Row(children: [
                      const Expanded(child: Text('Emoji', style: TextStyle(fontWeight: FontWeight.w800))),
                      Text('VOIDCORE', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                    ]),
                    const SizedBox(height: 8),
                    Expanded(child: Column(children: [
                      TabBar(
                        isScrollable: true, tabAlignment: TabAlignment.start,
                        labelColor: scheme.primary, unselectedLabelColor: scheme.onSurfaceVariant,
                        indicatorColor: scheme.primary, dividerColor: Colors.transparent,
                        tabs: _emojiGroups.keys.map((name) => Tab(text: name)).toList(),
                      ),
                      Expanded(
                        child: TabBarView(
                          children: _emojiGroups.values.map((items) {
                            return GridView.builder(
                              padding: const EdgeInsets.only(top: 8),
                              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 8,
                                mainAxisSpacing: 2,
                                crossAxisSpacing: 2,
                              ),
                              itemCount: items.length,
                              itemBuilder: (context, index) => InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _insertEmoji(items[index]),
                                child: Center(
                                  child: Text(items[index], style: const TextStyle(fontSize: 25)),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ])),
                  ]),
                ),
              ) : const SizedBox.shrink(),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: _showScrollToBottom
                  ? Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 18, bottom: 5),
                        child: IconButton.filledTonal(
                          tooltip: 'Scroll to latest',
                          onPressed: _scrollToBottom,
                          icon: const Icon(Symbols.keyboard_arrow_down_rounded),
                        ),
                      ),
                    )
                  : const SizedBox(height: 0),
            ),
            if (_recording)
              _recordingBar(scheme)
            else
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: .34),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: scheme.outlineVariant.withValues(alpha: .28)),
                    ),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                IconButton(
                  tooltip: _emojiOpen ? 'Show keyboard' : 'Show emoji',
                  onPressed: _toggleEmojiKeyboard,
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    reverseDuration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutBack,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => RotationTransition(
                      turns: Tween<double>(begin: .22, end: 0).animate(animation),
                      child: ScaleTransition(
                        scale: Tween<double>(begin: .65, end: 1).animate(animation),
                        child: FadeTransition(opacity: animation, child: child),
                      ),
                    ),
                    child: Icon(
                      _emojiOpen ? Symbols.keyboard_rounded : Symbols.emoji_emotions_rounded,
                      key: ValueKey(_emojiOpen ? 'keyboard-toggle-icon' : 'emoji-toggle-icon'),
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(child: TextField(
                  controller: _composer, focusNode: _composerFocus, minLines: 1, maxLines: 5,
                  onTap: () { if (_emojiOpen) setState(() => _emojiOpen = false); },
                  decoration: InputDecoration(
                    hintText: _recording ? 'Recording voice message...' : ('Message'),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  ),
                )),
                IconButton(
                  tooltip: 'Attach files',
                  onPressed: _sending || _editingMessageId != null ? null : _pickFiles,
                  icon: const Icon(Symbols.attach_file_rounded),
                ),
                const SizedBox(width: 2),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 230),
                  reverseDuration: const Duration(milliseconds: 180),
                  transitionBuilder: (child, animation) => RotationTransition(
                    turns: Tween<double>(begin: .18, end: 0).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutBack)),
                    child: ScaleTransition(scale: animation, child: FadeTransition(opacity: animation, child: child)),
                  ),
                  child: _recording
                    ? IconButton.filled(key: const ValueKey('stop-recording'), onPressed: _sending ? null : () => _finishRecording(cancel: false),
                        style: IconButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white), icon: const Icon(Symbols.stop_rounded))
                    : (_composer.text.trim().isNotEmpty || _pending.isNotEmpty)
                      ? IconButton.filled(key: const ValueKey('send-message'), onPressed: _sending ? null : _send,
                          style: IconButton.styleFrom(backgroundColor: scheme.primary, foregroundColor: scheme.onPrimary), icon: Icon(_editingMessageId != null ? Symbols.check_rounded : Symbols.send_rounded))
                      : GestureDetector(
                          key: const ValueKey('voice-message'),
                          onLongPressStart: _startRecording,
                          onLongPressMoveUpdate: _moveRecording,
                          onLongPressEnd: (_) => _endRecordingGesture(),
                          child: Tooltip(message: 'Hold to record a voice message', child: Container(width: 48, height: 48,
                            decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
                            child: Icon(Symbols.mic_rounded, color: scheme.onPrimary))),
                        ),
                ),
              ]),
                ),
              ),
            ),
            ),
        if (ticket['status'] == 'closed') Padding(padding: const EdgeInsets.all(16), child: Text('This ticket is closed.', style: TextStyle(color: scheme.onSurfaceVariant))),
      ]),
    );
  }
}

class _MessageSelectionControl extends StatelessWidget {
  const _MessageSelectionControl({
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 34,
    child: Center(
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? color : Colors.transparent,
            border: Border.all(
              color: selected ? color : Theme.of(context).colorScheme.outline,
              width: 1.7,
            ),
          ),
          child: selected
              ? const Icon(Icons.check, size: 15, color: Colors.white)
              : null,
        ),
      ),
    ),
  );
}

class AdminTicketsPage extends StatelessWidget {
  const AdminTicketsPage({super.key});
  @override
  Widget build(BuildContext context) => const TicketInboxPage(admin: true);
}

class _TicketCard extends StatelessWidget {
  const _TicketCard({required this.ticket, required this.admin, required this.onTap, this.onAction});
  final Map<String, dynamic> ticket;
  final bool admin;
  final VoidCallback onTap;
  final ValueChanged<String>? onAction;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero, elevation: 0, color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .65))),
      child: InkWell(borderRadius: BorderRadius.circular(18), onTap: onTap, child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('#${ticket['ticket_number']}', style: theme.textTheme.labelMedium?.copyWith(color: scheme.primary, fontWeight: FontWeight.w800)),
            if (admin && ((ticket['unread_count'] as num?)?.toInt() ?? 0) > 0) ...[
              const SizedBox(width: 8),
              Container(
                constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Text(
                  ((ticket['unread_count'] as num?)?.toInt() ?? 0) > 99
                      ? '99+'
                      : '${(ticket['unread_count'] as num?)?.toInt() ?? 0}',
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800),
                ),
              ),
            ],
            const Spacer(),
            _StatusPill(value: ticket['status']?.toString() ?? 'open'),
            if (admin && onAction != null) PopupMenuButton<String>(
              tooltip: 'Manage ticket',
              icon: Icon(Symbols.more_vert_rounded, color: scheme.onSurfaceVariant, size: 20),
              onSelected: onAction,
              itemBuilder: (_) => [
                if (ticket['status'] != 'closed') const PopupMenuItem(value: 'close', child: Text('Close ticket')),
                const PopupMenuItem(value: 'rename', child: Text('Rename ticket')),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'delete', child: Text('Delete ticket')),
              ],
            ),
          ]),
          const SizedBox(height: 10),
          Text(ticket['subject']?.toString() ?? 'Untitled ticket', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          if (admin) Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Row(children: [
              AccountAvatar(
                name: (ticket['username'] ?? 'user').toString(),
                photoUrl: ticket['avatar_url']?.toString(),
                radius: 13,
              ),
              const SizedBox(width: 7),
              Text('@${ticket['username'] ?? 'user'}', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            ]),
          ),
          const SizedBox(height: 10),
          _LatestMessagePreview(message: ticket['latest_message'] is Map
              ? Map<String, dynamic>.from(ticket['latest_message'] as Map)
              : null),
          const SizedBox(height: 12),
          Row(children: [
            _PriorityPill(value: ticket['priority']?.toString() ?? 'normal'),
            const Spacer(),
            Text(_time(ticket['updated_at']), style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(width: 5), Icon(Symbols.chevron_right_rounded, size: 18, color: scheme.onSurfaceVariant),
          ]),
        ]),
      )),
    );
  }
}

class _LatestMessagePreview extends StatelessWidget {
  const _LatestMessagePreview({required this.message});
  final Map<String, dynamic>? message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final body = message?['body']?.toString().trim() ?? '';
    final attachments = message?['attachments'];
    final files = attachments is List
        ? attachments.whereType<Map>().toList()
        : <Map>[];
    final hasAttachments = files.isNotEmpty;
    final fileNames = files
        .map((file) => file['name']?.toString().trim() ?? '')
        .where((name) => name.isNotEmpty)
        .toList();
    final fileLabel = fileNames.isEmpty
        ? 'Attachment'
        : fileNames.length == 1
            ? fileNames.first
            : '${fileNames.first} +${fileNames.length - 1}';
    final preview = body.isNotEmpty
        ? (hasAttachments ? '$body · $fileLabel' : body)
        : hasAttachments
            ? fileLabel
            : 'No messages yet';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        Icon(
          hasAttachments && body.isEmpty
              ? Symbols.attach_file_rounded
              : Symbols.chat_bubble_outline_rounded,
          size: 16,
          color: scheme.onSurfaceVariant,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            preview,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: message == null ? scheme.onSurfaceVariant : scheme.onSurface,
            ),
          ),
        ),
        if (message?['created_at'] != null) ...[
          const SizedBox(width: 8),
          Text(
            _time(message?['created_at']),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ]),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, required this.value, required this.icon});
  final String label, value; final IconData icon;
  @override
  Widget build(BuildContext context) => Card(elevation: 0, child: Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
    const SizedBox(height: 5), Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
    Text(label, style: Theme.of(context).textTheme.labelSmall),
  ])));
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.value});
  final String value;
  @override
  Widget build(BuildContext context) {
    final color = switch(value) {'open' => Colors.blue, 'in_progress' => Colors.orange, 'answered' => Colors.green, 'closed' => Colors.grey, _ => Colors.grey};
    final label = value.replaceAll('_', ' ').toUpperCase();
    return Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(30)), child: Text(label, style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .35)));
  }
}

class _PriorityPill extends StatelessWidget {
  const _PriorityPill({required this.value});
  final String value;
  @override
  Widget build(BuildContext context) {
    final color = switch(value) {'urgent' => Colors.red, 'high' => Colors.deepOrange, 'normal' => Colors.blueGrey, _ => Colors.grey};
    return Row(mainAxisSize: MainAxisSize.min, children: [Icon(Symbols.flag_rounded, size: 14, color: color), const SizedBox(width: 4), Text(value.toUpperCase(), style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800))]);
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({required this.file, required this.own, required this.onTap, required this.onOpenMedia, required this.onPlay, required this.resolveUrl});
  final Map<String, dynamic> file; final bool own; final VoidCallback onTap, onOpenMedia, onPlay; final Future<Uri> Function() resolveUrl;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mime = file['mime']?.toString() ?? '';
    final isAudio = mime.startsWith('audio/');
    final isImage = mime.startsWith('image/');
    final isVideo = mime.startsWith('video/');
    return Padding(padding: const EdgeInsets.only(top: 9), child: Material(
      color: own ? scheme.onPrimary.withValues(alpha: .12) : scheme.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(onTap: isAudio ? onPlay : (isImage || isVideo) ? onOpenMedia : onTap, onLongPress: onTap, borderRadius: BorderRadius.circular(12), child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (isImage) ClipRRect(borderRadius: BorderRadius.circular(9), child: FutureBuilder<Uri>(
            future: resolveUrl(),
            builder: (context, snapshot) => snapshot.hasData
              ? Image.network(snapshot.data.toString(), width: 220, height: 150, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(width: 220, height: 70, child: Center(child: Icon(Symbols.broken_image_rounded))))
              : snapshot.hasError
                ? const SizedBox(width: 220, height: 70, child: Center(child: Icon(Symbols.broken_image_rounded)))
                : const SizedBox(width: 220, height: 70, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
          )),
          if (isVideo) Row(children: [Icon(Symbols.play_circle_rounded, color: own ? scheme.onPrimary : scheme.primary), const SizedBox(width: 8), Text('Video attachment', style: TextStyle(color: own ? scheme.onPrimary : scheme.onSurface))]),
          if (!isImage && !isVideo) Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(isAudio ? Symbols.play_circle_rounded : Symbols.insert_drive_file_rounded, color: own ? scheme.onPrimary : scheme.primary),
            const SizedBox(width: 8),
            Flexible(child: Text(file['name']?.toString() ?? 'Attachment', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: own ? scheme.onPrimary : scheme.onSurface, fontWeight: FontWeight.w600))),
          ]),
          if (isImage || isVideo) Padding(padding: const EdgeInsets.only(top: 5), child: Text(file['name']?.toString() ?? 'Attachment', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: own ? scheme.onPrimary : scheme.onSurface, fontWeight: FontWeight.w600))),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text(_size(file['size']), style: TextStyle(color: own ? scheme.onPrimary.withValues(alpha: .7) : scheme.onSurfaceVariant, fontSize: 10)),
            const SizedBox(width: 6), Icon(Symbols.more_vert_rounded, size: 16, color: own ? scheme.onPrimary : scheme.onSurfaceVariant),
          ]),
        ]),
      )),
    ));
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.icon, required this.title});
  final IconData icon; final String title;
  @override
  Widget build(BuildContext context) => Row(children: [Icon(icon, color: Theme.of(context).colorScheme.primary, size: 28), const SizedBox(width: 10), Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))]);
}

class _EmptyTickets extends StatelessWidget {
  const _EmptyTickets({required this.admin}); final bool admin;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(30), child: Column(mainAxisSize: MainAxisSize.min, children: [
    Icon(Symbols.support_agent_rounded, size: 54, color: Theme.of(context).colorScheme.primary.withValues(alpha: .65)),
    const SizedBox(height: 12), Text(admin ? 'No tickets found' : 'No support tickets yet', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
    const SizedBox(height: 5), Text(admin ? 'New requests will appear here.' : 'Create a ticket and our team will help you.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
  ])));
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message; final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
    const Icon(Symbols.cloud_off_rounded, size: 42), const SizedBox(height: 10), Text(message, textAlign: TextAlign.center), const SizedBox(height: 12), OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Symbols.refresh_rounded), label: const Text('Try again')),
  ])));
}

String _time(dynamic value) {
  final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (date == null) return '';
  final now = DateTime.now();
  if (date.year == now.year && date.month == now.month && date.day == now.day) return '${date.hour.toString().padLeft(2,'0')}:${date.minute.toString().padLeft(2,'0')}';
  return '${date.month}/${date.day}';
}
String _size(dynamic value) {
  final n = (value as num?)?.toDouble() ?? 0;
  if (n < 1024) return '${n.toInt()} B';
  if (n < 1024*1024) return '${(n/1024).toStringAsFixed(1)} KB';
  return '${(n/1024/1024).toStringAsFixed(1)} MB';
}
).hasMatch(senderTagHex)
                ? Color(int.parse(senderTagHex.substring(1), radix: 16) | 0xFF000000)
                : null;
            final attachments = (message['attachments'] as List? ?? [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            final bubble = Align(
                alignment: own ? Alignment.centerRight : Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .82),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: own ? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [scheme.primary, Color.lerp(scheme.primary, scheme.tertiary, .28)!]) : null,
                      color: own ? null : incomingBubbleColor,
                      border: own ? null : Border.all(color: scheme.outlineVariant.withValues(alpha: .45)),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: scheme.brightness == Brightness.dark ? .12 : .045), blurRadius: 12, offset: const Offset(0, 4))],
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(18), topRight: const Radius.circular(18),
                        bottomLeft: Radius.circular(own ? 18 : 4), bottomRight: Radius.circular(own ? 4 : 18),
                      ),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (!own) Row(mainAxisSize: MainAxisSize.min, children: [
                        AccountAvatar(
                          name: (sender['username'] ?? 'VOIDCORE User').toString(),
                          photoUrl: sender['avatar_url']?.toString(),
                          radius: 11,
                          backgroundColor: scheme.primary.withValues(alpha: .16),
                          foregroundColor: scheme.primary,
                        ),
                        const SizedBox(width: 7),
                        Flexible(child: Text((sender['username'] ?? 'VOIDCORE User').toString(), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: incomingTextColor))),
                        if (senderTag['name'] != null && senderTag['name'].toString().trim().isNotEmpty && senderTagColor != null) ...[
                          const SizedBox(width: 7),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: senderTagColor.withValues(alpha: .16),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: senderTagColor.withValues(alpha: .42), width: .7),
                            ),
                            child: Text(
                              senderTag['name'].toString().toUpperCase(),
                              style: TextStyle(color: senderTagColor, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .35),
                            ),
                          ),
                        ],
                        if (sender['badge'] != null) ...[
                          const SizedBox(width: 7),
                          Text(sender['badge'].toString(), style: const TextStyle(color: Colors.red, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .7)),
                        ],
                      ]),
                      if (message['reply_to_id'] != null) ...[
                        Builder(builder: (context) {
                          Map<String, dynamic>? parent;
                          for (final candidate in _messages) {
                            if (candidate['id'].toString() == message['reply_to_id'].toString()) {
                              parent = candidate;
                              break;
                            }
                          }
                          final parentSender = parent?['sender'] is Map ? (parent!['sender'] as Map)['username']?.toString() : null;
                          return Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 7, bottom: 2),
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                            decoration: BoxDecoration(
                              color: (own ? scheme.onPrimary : scheme.primary).withValues(alpha: .10),
                              border: Border(left: BorderSide(color: own ? scheme.onPrimary : scheme.primary, width: 3)),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(parentSender ?? 'Reply', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: own ? scheme.onPrimary : scheme.primary)),
                              Text(parent == null ? 'Original message unavailable' : ((parent['body']?.toString().isNotEmpty == true) ? parent['body'].toString() : 'Attachment'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: own ? scheme.onPrimary : incomingTextColor)),
                            ]),
                          );
                        }),
                      ],
                      if ((message['body'] ?? '').toString().isNotEmpty) Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(message['body'].toString(), style: TextStyle(color: own ? scheme.onPrimary : incomingTextColor, height: 1.35)),
                      ),
                      for (var j = 0; j < attachments.length; j++)
                        if ((attachments[j]['mime']?.toString() ?? '').startsWith('audio/'))
                          _VoiceMessagePlayer(
                            file: attachments[j], own: own,
                            resolveUrl: () => _service.downloadUrl('${ticket['id']}', attachments[j]['path'].toString()),
                          )
                        else
                          _AttachmentTile(
                            file: attachments[j], own: own,
                            onTap: () => _attachmentAction(message, j, attachments[j]),
                            onOpenMedia: () => _openMedia(attachments[j]),
                            resolveUrl: () => _service.downloadUrl('${ticket['id']}', attachments[j]['path'].toString()),
                            onPlay: () async {
                              final uri = await _service.downloadUrl('${ticket['id']}', attachments[j]['path'].toString());
                              await _player.stop(); await _player.play(UrlSource(uri.toString()));
                            },
                          ),
                      const SizedBox(height: 4),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(_time(message['created_at']), style: TextStyle(fontSize: 10, color: own ? scheme.onPrimary.withValues(alpha: .72) : incomingTextColor.withValues(alpha: .65))),
                        if (message['edited_at'] != null) ...[
                          const SizedBox(width: 5),
                          Text('edited', style: TextStyle(fontSize: 10, color: own ? scheme.onPrimary.withValues(alpha: .72) : incomingTextColor.withValues(alpha: .65))),
                        ],
                        if (own) ...[
                          const SizedBox(width: 5),
                          Icon(message['local_pending'] == true
                              ? Symbols.schedule_rounded
                              : (message['read_by_other'] == true ? Symbols.done_all_rounded : Symbols.done_rounded),
                            size: 13,
                            color: scheme.onPrimary.withValues(alpha: .78)),
                        ],
                      ],)
                    ]),
                  ),
                ),
              );
            final selected = _selectedMessageIds.contains(message['id']?.toString());
            return GestureDetector(
              key: ValueKey(message['id']),
              onLongPress: () => _messageMenu(message),
              onTap: _selectedMessageIds.isNotEmpty ? () => _toggleMessageSelection(message) : () => _showMessageActions(message),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                decoration: BoxDecoration(
                  color: selected ? scheme.primary.withValues(alpha: .14) : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  border: selected ? Border.all(color: scheme.primary, width: 1.5) : null,
                ),
                padding: selected ? const EdgeInsets.symmetric(vertical: 3) : EdgeInsets.zero,
                child: Row(
                  children: [
                    if (_selectedMessageIds.isNotEmpty && !own)
                      _MessageSelectionControl(selected: selected, color: scheme.primary, onTap: () => _toggleMessageSelection(message)),
                    Expanded(
                      child: message['local_pending'] == true
                        ? TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: 1),
                            duration: const Duration(milliseconds: 320),
                            curve: Curves.easeOutCubic,
                            builder: (context, value, child) => Opacity(
                              opacity: value,
                              child: Transform.translate(
                                offset: Offset(18 * (1 - value), 14 * (1 - value)),
                                child: child,
                              ),
                            ),
                            child: bubble,
                          )
                        : bubble,
                    ),
                    if (_selectedMessageIds.isNotEmpty && own)
                      _MessageSelectionControl(selected: selected, color: scheme.primary, onTap: () => _toggleMessageSelection(message)),
                  ],
                ),
                ),
            );
          },
        )),
        if (_editingMessageId != null) Container(
          width: double.infinity, margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: scheme.primary.withValues(alpha: .10), borderRadius: BorderRadius.circular(12), border: Border(left: BorderSide(color: scheme.primary, width: 3))),
          child: Row(children: [Icon(Symbols.edit_rounded, color: scheme.primary, size: 18), const SizedBox(width: 8), const Expanded(child: Text('Editing message', style: TextStyle(fontWeight: FontWeight.w800))), IconButton(onPressed: _cancelEdit, icon: const Icon(Symbols.close_rounded))]),
        ),
        if (_replyTo != null && _editingMessageId == null) Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(12),
            border: Border(left: BorderSide(color: scheme.primary, width: 3)),
          ),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Replying to ${(_replyTo!['sender'] is Map ? (_replyTo!['sender'] as Map)['username'] : null) ?? (_replyTo!['sender_id'] == _userId ? 'You' : 'Support')}', style: TextStyle(fontWeight: FontWeight.w800, color: scheme.primary, fontSize: 12)),
              Text((_replyTo!['body']?.toString().isNotEmpty == true) ? _replyTo!['body'].toString() : 'Attachment', maxLines: 1, overflow: TextOverflow.ellipsis),
            ])),
            IconButton(tooltip: 'Cancel reply', onPressed: () => setState(() => _replyTo = null), icon: const Icon(Symbols.close_rounded)),
          ]),
        ),
        if (_pending.isNotEmpty) SizedBox(height: 80, child: ListView(
          scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          children: [for (var i=0;i<_pending.length;i++) Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InputChip(label: SizedBox(width: 110, child: Text(_pending[i]['name'].toString(), overflow: TextOverflow.ellipsis)), onDeleted: () => setState(() => _pending.removeAt(i))),
          )],
        )),
        if (ticket['status'] != 'closed') SafeArea(top: false, child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: _emojiOpen ? Container(
                height: 252, width: double.infinity,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                color: scheme.surfaceContainer,
                child: DefaultTabController(
                  length: _emojiGroups.length,
                  child: Column(children: [
                    Row(children: [
                      const Expanded(child: Text('Emoji', style: TextStyle(fontWeight: FontWeight.w800))),
                      Text('VOIDCORE', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                    ]),
                    const SizedBox(height: 8),
                    Expanded(child: Column(children: [
                      TabBar(
                        isScrollable: true, tabAlignment: TabAlignment.start,
                        labelColor: scheme.primary, unselectedLabelColor: scheme.onSurfaceVariant,
                        indicatorColor: scheme.primary, dividerColor: Colors.transparent,
                        tabs: _emojiGroups.keys.map((name) => Tab(text: name)).toList(),
                      ),
                      Expanded(
                        child: TabBarView(
                          children: _emojiGroups.values.map((items) {
                            return GridView.builder(
                              padding: const EdgeInsets.only(top: 8),
                              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 8,
                                mainAxisSpacing: 2,
                                crossAxisSpacing: 2,
                              ),
                              itemCount: items.length,
                              itemBuilder: (context, index) => InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _insertEmoji(items[index]),
                                child: Center(
                                  child: Text(items[index], style: const TextStyle(fontSize: 25)),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ])),
                  ]),
                ),
              ) : const SizedBox.shrink(),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: _showScrollToBottom
                  ? Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 18, bottom: 5),
                        child: IconButton.filledTonal(
                          tooltip: 'Scroll to latest',
                          onPressed: _scrollToBottom,
                          icon: const Icon(Symbols.keyboard_arrow_down_rounded),
                        ),
                      ),
                    )
                  : const SizedBox(height: 0),
            ),
            if (_recording)
              _recordingBar(scheme)
            else
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: .34),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: scheme.outlineVariant.withValues(alpha: .28)),
                    ),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                IconButton(
                  tooltip: _emojiOpen ? 'Show keyboard' : 'Show emoji',
                  onPressed: _toggleEmojiKeyboard,
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    reverseDuration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutBack,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => RotationTransition(
                      turns: Tween<double>(begin: .22, end: 0).animate(animation),
                      child: ScaleTransition(
                        scale: Tween<double>(begin: .65, end: 1).animate(animation),
                        child: FadeTransition(opacity: animation, child: child),
                      ),
                    ),
                    child: Icon(
                      _emojiOpen ? Symbols.keyboard_rounded : Symbols.emoji_emotions_rounded,
                      key: ValueKey(_emojiOpen ? 'keyboard-toggle-icon' : 'emoji-toggle-icon'),
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(child: TextField(
                  controller: _composer, focusNode: _composerFocus, minLines: 1, maxLines: 5,
                  onTap: () { if (_emojiOpen) setState(() => _emojiOpen = false); },
                  decoration: InputDecoration(
                    hintText: _recording ? 'Recording voice message...' : ('Message'),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  ),
                )),
                IconButton(
                  tooltip: 'Attach files',
                  onPressed: _sending || _editingMessageId != null ? null : _pickFiles,
                  icon: const Icon(Symbols.attach_file_rounded),
                ),
                const SizedBox(width: 2),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 230),
                  reverseDuration: const Duration(milliseconds: 180),
                  transitionBuilder: (child, animation) => RotationTransition(
                    turns: Tween<double>(begin: .18, end: 0).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutBack)),
                    child: ScaleTransition(scale: animation, child: FadeTransition(opacity: animation, child: child)),
                  ),
                  child: _recording
                    ? IconButton.filled(key: const ValueKey('stop-recording'), onPressed: _sending ? null : _toggleRecording,
                        style: IconButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white), icon: const Icon(Symbols.stop_rounded))
                    : (_composer.text.trim().isNotEmpty || _pending.isNotEmpty)
                      ? IconButton.filled(key: const ValueKey('send-message'), onPressed: _sending ? null : _send,
                          style: IconButton.styleFrom(backgroundColor: scheme.primary, foregroundColor: scheme.onPrimary), icon: Icon(_editingMessageId != null ? Symbols.check_rounded : Symbols.send_rounded))
                      : GestureDetector(
                          key: const ValueKey('voice-message'),
                          onLongPressStart: _startRecording,
                          onLongPressMoveUpdate: _moveRecording,
                          onLongPressEnd: (_) => _endRecordingGesture(),
                          child: Tooltip(message: 'Hold to record a voice message', child: Container(width: 48, height: 48,
                            decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
                            child: Icon(Symbols.mic_rounded, color: scheme.onPrimary))),
                        ),
                ),
              ]),
                ),
              ),
            ),
        if (ticket['status'] == 'closed') Padding(padding: const EdgeInsets.all(16), child: Text('This ticket is closed.', style: TextStyle(color: scheme.onSurfaceVariant))),
      ]),
    );
  }
}

class _MessageSelectionControl extends StatelessWidget {
  const _MessageSelectionControl({
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 34,
    child: Center(
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? color : Colors.transparent,
            border: Border.all(
              color: selected ? color : Theme.of(context).colorScheme.outline,
              width: 1.7,
            ),
          ),
          child: selected
              ? const Icon(Icons.check, size: 15, color: Colors.white)
              : null,
        ),
      ),
    ),
  );
}

class AdminTicketsPage extends StatelessWidget {
  const AdminTicketsPage({super.key});
  @override
  Widget build(BuildContext context) => const TicketInboxPage(admin: true);
}

class _TicketCard extends StatelessWidget {
  const _TicketCard({required this.ticket, required this.admin, required this.onTap, this.onAction});
  final Map<String, dynamic> ticket;
  final bool admin;
  final VoidCallback onTap;
  final ValueChanged<String>? onAction;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero, elevation: 0, color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .65))),
      child: InkWell(borderRadius: BorderRadius.circular(18), onTap: onTap, child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('#${ticket['ticket_number']}', style: theme.textTheme.labelMedium?.copyWith(color: scheme.primary, fontWeight: FontWeight.w800)),
            if (admin && ((ticket['unread_count'] as num?)?.toInt() ?? 0) > 0) ...[
              const SizedBox(width: 8),
              Container(
                constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Text(
                  ((ticket['unread_count'] as num?)?.toInt() ?? 0) > 99
                      ? '99+'
                      : '${(ticket['unread_count'] as num?)?.toInt() ?? 0}',
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800),
                ),
              ),
            ],
            const Spacer(),
            _StatusPill(value: ticket['status']?.toString() ?? 'open'),
            if (admin && onAction != null) PopupMenuButton<String>(
              tooltip: 'Manage ticket',
              icon: Icon(Symbols.more_vert_rounded, color: scheme.onSurfaceVariant, size: 20),
              onSelected: onAction,
              itemBuilder: (_) => [
                if (ticket['status'] != 'closed') const PopupMenuItem(value: 'close', child: Text('Close ticket')),
                const PopupMenuItem(value: 'rename', child: Text('Rename ticket')),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'delete', child: Text('Delete ticket')),
              ],
            ),
          ]),
          const SizedBox(height: 10),
          Text(ticket['subject']?.toString() ?? 'Untitled ticket', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          if (admin) Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Row(children: [
              AccountAvatar(
                name: (ticket['username'] ?? 'user').toString(),
                photoUrl: ticket['avatar_url']?.toString(),
                radius: 13,
              ),
              const SizedBox(width: 7),
              Text('@${ticket['username'] ?? 'user'}', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            ]),
          ),
          const SizedBox(height: 10),
          _LatestMessagePreview(message: ticket['latest_message'] is Map
              ? Map<String, dynamic>.from(ticket['latest_message'] as Map)
              : null),
          const SizedBox(height: 12),
          Row(children: [
            _PriorityPill(value: ticket['priority']?.toString() ?? 'normal'),
            const Spacer(),
            Text(_time(ticket['updated_at']), style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(width: 5), Icon(Symbols.chevron_right_rounded, size: 18, color: scheme.onSurfaceVariant),
          ]),
        ]),
      )),
    );
  }
}

class _LatestMessagePreview extends StatelessWidget {
  const _LatestMessagePreview({required this.message});
  final Map<String, dynamic>? message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final body = message?['body']?.toString().trim() ?? '';
    final attachments = message?['attachments'];
    final files = attachments is List
        ? attachments.whereType<Map>().toList()
        : <Map>[];
    final hasAttachments = files.isNotEmpty;
    final fileNames = files
        .map((file) => file['name']?.toString().trim() ?? '')
        .where((name) => name.isNotEmpty)
        .toList();
    final fileLabel = fileNames.isEmpty
        ? 'Attachment'
        : fileNames.length == 1
            ? fileNames.first
            : '${fileNames.first} +${fileNames.length - 1}';
    final preview = body.isNotEmpty
        ? (hasAttachments ? '$body · $fileLabel' : body)
        : hasAttachments
            ? fileLabel
            : 'No messages yet';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        Icon(
          hasAttachments && body.isEmpty
              ? Symbols.attach_file_rounded
              : Symbols.chat_bubble_outline_rounded,
          size: 16,
          color: scheme.onSurfaceVariant,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            preview,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: message == null ? scheme.onSurfaceVariant : scheme.onSurface,
            ),
          ),
        ),
        if (message?['created_at'] != null) ...[
          const SizedBox(width: 8),
          Text(
            _time(message?['created_at']),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ]),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, required this.value, required this.icon});
  final String label, value; final IconData icon;
  @override
  Widget build(BuildContext context) => Card(elevation: 0, child: Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
    const SizedBox(height: 5), Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
    Text(label, style: Theme.of(context).textTheme.labelSmall),
  ])));
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.value});
  final String value;
  @override
  Widget build(BuildContext context) {
    final color = switch(value) {'open' => Colors.blue, 'in_progress' => Colors.orange, 'answered' => Colors.green, 'closed' => Colors.grey, _ => Colors.grey};
    final label = value.replaceAll('_', ' ').toUpperCase();
    return Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(30)), child: Text(label, style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .35)));
  }
}

class _PriorityPill extends StatelessWidget {
  const _PriorityPill({required this.value});
  final String value;
  @override
  Widget build(BuildContext context) {
    final color = switch(value) {'urgent' => Colors.red, 'high' => Colors.deepOrange, 'normal' => Colors.blueGrey, _ => Colors.grey};
    return Row(mainAxisSize: MainAxisSize.min, children: [Icon(Symbols.flag_rounded, size: 14, color: color), const SizedBox(width: 4), Text(value.toUpperCase(), style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800))]);
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({required this.file, required this.own, required this.onTap, required this.onOpenMedia, required this.onPlay, required this.resolveUrl});
  final Map<String, dynamic> file; final bool own; final VoidCallback onTap, onOpenMedia, onPlay; final Future<Uri> Function() resolveUrl;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mime = file['mime']?.toString() ?? '';
    final isAudio = mime.startsWith('audio/');
    final isImage = mime.startsWith('image/');
    final isVideo = mime.startsWith('video/');
    return Padding(padding: const EdgeInsets.only(top: 9), child: Material(
      color: own ? scheme.onPrimary.withValues(alpha: .12) : scheme.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(onTap: isAudio ? onPlay : (isImage || isVideo) ? onOpenMedia : onTap, onLongPress: onTap, borderRadius: BorderRadius.circular(12), child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (isImage) ClipRRect(borderRadius: BorderRadius.circular(9), child: FutureBuilder<Uri>(
            future: resolveUrl(),
            builder: (context, snapshot) => snapshot.hasData
              ? Image.network(snapshot.data.toString(), width: 220, height: 150, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(width: 220, height: 70, child: Center(child: Icon(Symbols.broken_image_rounded))))
              : snapshot.hasError
                ? const SizedBox(width: 220, height: 70, child: Center(child: Icon(Symbols.broken_image_rounded)))
                : const SizedBox(width: 220, height: 70, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
          )),
          if (isVideo) Row(children: [Icon(Symbols.play_circle_rounded, color: own ? scheme.onPrimary : scheme.primary), const SizedBox(width: 8), Text('Video attachment', style: TextStyle(color: own ? scheme.onPrimary : scheme.onSurface))]),
          if (!isImage && !isVideo) Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(isAudio ? Symbols.play_circle_rounded : Symbols.insert_drive_file_rounded, color: own ? scheme.onPrimary : scheme.primary),
            const SizedBox(width: 8),
            Flexible(child: Text(file['name']?.toString() ?? 'Attachment', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: own ? scheme.onPrimary : scheme.onSurface, fontWeight: FontWeight.w600))),
          ]),
          if (isImage || isVideo) Padding(padding: const EdgeInsets.only(top: 5), child: Text(file['name']?.toString() ?? 'Attachment', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: own ? scheme.onPrimary : scheme.onSurface, fontWeight: FontWeight.w600))),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text(_size(file['size']), style: TextStyle(color: own ? scheme.onPrimary.withValues(alpha: .7) : scheme.onSurfaceVariant, fontSize: 10)),
            const SizedBox(width: 6), Icon(Symbols.more_vert_rounded, size: 16, color: own ? scheme.onPrimary : scheme.onSurfaceVariant),
          ]),
        ]),
      )),
    ));
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.icon, required this.title});
  final IconData icon; final String title;
  @override
  Widget build(BuildContext context) => Row(children: [Icon(icon, color: Theme.of(context).colorScheme.primary, size: 28), const SizedBox(width: 10), Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))]);
}

class _EmptyTickets extends StatelessWidget {
  const _EmptyTickets({required this.admin}); final bool admin;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(30), child: Column(mainAxisSize: MainAxisSize.min, children: [
    Icon(Symbols.support_agent_rounded, size: 54, color: Theme.of(context).colorScheme.primary.withValues(alpha: .65)),
    const SizedBox(height: 12), Text(admin ? 'No tickets found' : 'No support tickets yet', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
    const SizedBox(height: 5), Text(admin ? 'New requests will appear here.' : 'Create a ticket and our team will help you.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
  ])));
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message; final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
    const Icon(Symbols.cloud_off_rounded, size: 42), const SizedBox(height: 10), Text(message, textAlign: TextAlign.center), const SizedBox(height: 12), OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Symbols.refresh_rounded), label: const Text('Try again')),
  ])));
}

String _time(dynamic value) {
  final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (date == null) return '';
  final now = DateTime.now();
  if (date.year == now.year && date.month == now.month && date.day == now.day) return '${date.hour.toString().padLeft(2,'0')}:${date.minute.toString().padLeft(2,'0')}';
  return '${date.month}/${date.day}';
}
String _size(dynamic value) {
  final n = (value as num?)?.toDouble() ?? 0;
  if (n < 1024) return '${n.toInt()} B';
  if (n < 1024*1024) return '${(n/1024).toStringAsFixed(1)} KB';
  return '${(n/1024/1024).toStringAsFixed(1)} MB';
}
