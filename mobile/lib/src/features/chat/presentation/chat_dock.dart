import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/theme/gawago_colors.dart';
import '../../../shared/utils/display_formatters.dart';
import '../../../shared/widgets/authenticated_shell.dart';
import '../data/chat_models.dart';
import '../data/chat_repository.dart';

const _maxMessageLength = 2000;

/// The household and worker chat, as the website's ChatWidget: a round
/// button in the bottom-right corner of every signed-in screen, with the
/// unread count, that opens a panel docked at the bottom -- the person and
/// job, the hires to choose from, the messages and the message box. It
/// replaced the Messages page, which the website doesn't have.
///
/// A household or worker home screen [attach]es it while it is open; it
/// sits above the app's navigator (see [ChatDockHost]), so it stays on the
/// pages opened from there, and hides while a dialog or menu is open.
class ChatDock {
  ChatDock._();

  /// 'household' or 'worker' while one of their home screens is open.
  static final ValueNotifier<String?> role = ValueNotifier<String?>(null);

  /// Bumped for each sign-in, so a new user starts with a clean dock.
  static int _session = 0;
  static Object? _owner;

  static void attach(Object owner, String accountRole) {
    _owner = owner;
    _session++;
    final session = _session;
    // Not during the build that called this.
    scheduleMicrotask(() {
      if (identical(_owner, owner) && _session == session) {
        role.value = '$accountRole#$session';
      }
    });
  }

  static void detach(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    scheduleMicrotask(() {
      if (_owner == null) role.value = null;
    });
  }

  static int _popupCount = 0;

  /// Dialogs, menus and sheets open above the screen.
  static final ValueNotifier<int> popups = ValueNotifier<int>(0);

  /// Counts the dialogs, menus and sheets: the dock hides behind them.
  static final NavigatorObserver observer = _PopupObserver();

  static void _changePopups(int delta) {
    _popupCount = math.max(0, _popupCount + delta);
    scheduleMicrotask(() => popups.value = _popupCount);
  }
}

class _PopupObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) ChatDock._changePopups(1);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) ChatDock._changePopups(-1);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) ChatDock._changePopups(-1);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute is PopupRoute) ChatDock._changePopups(-1);
    if (newRoute is PopupRoute) ChatDock._changePopups(1);
  }
}

/// Puts the chat dock over [child] (the app's navigator) while a household
/// or worker is signed in. Used as MaterialApp.builder.
class ChatDockHost extends StatelessWidget {
  const ChatDockHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        ValueListenableBuilder<String?>(
          valueListenable: ChatDock.role,
          builder: (context, value, _) {
            if (value == null) return const SizedBox.shrink();
            final role = value.split('#').first;
            return Positioned.fill(
              child: ValueListenableBuilder<int>(
                valueListenable: ChatDock.popups,
                builder: (context, popups, dock) => Visibility(
                  visible: popups == 0,
                  maintainState: true,
                  child: dock!,
                ),
                // The dock's own overlay gives its message box somewhere to
                // show the text selection handles, as it sits above the
                // navigator's.
                child: Overlay(
                  key: ValueKey(value),
                  initialEntries: [
                    OverlayEntry(
                      builder: (_) => Theme(
                        data: authenticatedTheme(),
                        child: Material(
                          type: MaterialType.transparency,
                          child: GawaGoChatDock(role: role),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

// The web's chat colours (main.css, .gawago-chat-*).
const _ink = Color(0xFF1A2A1E);
const _muted = Color(0xFF667268);
const _line = Color(0xFFE4DCCD);
const _darkGreen = Color(0xFF0F2D1F);
const _noteInk = Color(0xFF4A5E4F);

TextStyle _text(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = _ink,
  double height = 1.5,
  double letterSpacing = 0,
}) => TextStyle(
  fontFamily: GawaGoColors.fontBody,
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height,
  leadingDistribution: TextLeadingDistribution.even,
  letterSpacing: letterSpacing,
);

class GawaGoChatDock extends StatefulWidget {
  const GawaGoChatDock({
    super.key,
    required this.role,
    this.repository = const ChatRepository(),
    this.messagePoll = const Duration(seconds: 4),
    this.listPoll = const Duration(seconds: 30),
  });

  /// 'household' or 'worker': only changes the empty-state wording.
  final String role;
  final ChatRepository repository;
  final Duration messagePoll;
  final Duration listPoll;

  @override
  State<GawaGoChatDock> createState() => GawaGoChatDockState();
}

class GawaGoChatDockState extends State<GawaGoChatDock>
    with WidgetsBindingObserver {
  bool _collapsed = true;
  List<ChatConversation> _conversations = const [];
  bool _loaded = false;
  int? _activeId;
  final Map<int, List<ChatMessage>> _messages = {};
  final _draft = TextEditingController();
  final _scroll = ScrollController();
  String _loadError = '';
  Timer? _listTimer;
  Timer? _messageTimer;
  int? _pollingId;
  bool _messageInFlight = false;
  int _localSeq = 0;

  /// Only the newest list request may write: an older one landing late put
  /// back an unread count that had just been read (the web's refreshSeq).
  int _refreshSeq = 0;

  /// The app is in the background: no polling until it's back.
  bool _paused = false;

  ChatRepository get _repository => widget.repository;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _listTimer = Timer.periodic(widget.listPoll, (_) {
      if (!_paused) _refresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final paused = state != AppLifecycleState.resumed;
    if (_paused && !paused) {
      // Back in the app: catch up at once.
      _refresh();
      final id = _pollingId;
      if (id != null) _tick(id);
    }
    _paused = paused;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _listTimer?.cancel();
    _messageTimer?.cancel();
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  ChatConversation? get _active =>
      _conversations.where((c) => c.id == _activeId).firstOrNull;

  int get _unreadTotal =>
      _conversations.fold(0, (total, c) => total + c.unreadCount);

  Future<void> _refresh() async {
    final seq = ++_refreshSeq;
    try {
      final next = await _repository.getConversations();
      if (!mounted || seq != _refreshSeq) return;
      setState(() {
        _conversations = next;
        _loaded = true;
        if (!next.any((c) => c.id == _activeId)) {
          _activeId = next.firstOrNull?.id;
        }
      });
      _syncMessagePolling();
    } catch (_) {
      if (mounted && seq == _refreshSeq) setState(() => _loaded = true);
    }
  }

  void _open() {
    setState(() => _collapsed = false);
    _refresh();
    _syncMessagePolling();
    _scrollToEnd();
  }

  void _close() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _collapsed = true);
    _syncMessagePolling();
  }

  void _select(int id) {
    if (id == _activeId) return;
    setState(() => _activeId = id);
    _syncMessagePolling();
    _scrollToEnd();
  }

  /// Polls the open thread every few seconds, and nothing while closed.
  void _syncMessagePolling() {
    final target = _collapsed ? null : _activeId;
    if (target == _pollingId) return;
    _messageTimer?.cancel();
    _pollingId = target;
    if (target == null) return;
    _tick(target);
    _messageTimer = Timer.periodic(widget.messagePoll, (_) {
      if (!_paused) _tick(target);
    });
  }

  static int? _lastSentId(List<ChatMessage>? messages) {
    var last = 0;
    for (final message in messages ?? const <ChatMessage>[]) {
      if (message.status == ChatMessageStatus.sent && message.id > last) {
        last = message.id;
      }
    }
    return last == 0 ? null : last;
  }

  /// Server messages keyed by id -- a poll and a send response that return
  /// the same message never duplicate it -- followed by local unsent ones.
  static List<ChatMessage> _merge(
    List<ChatMessage> existing,
    List<ChatMessage> incoming,
  ) {
    final byId = <int, ChatMessage>{};
    final local = <ChatMessage>[];
    for (final message in existing) {
      if (message.status == ChatMessageStatus.sent) {
        byId[message.id] = message;
      } else {
        local.add(message);
      }
    }
    for (final message in incoming) {
      byId[message.id] = message;
    }
    final sent = byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    return [...sent, ...local];
  }

  Future<void> _tick(int id) async {
    if (_messageInFlight) return;
    _messageInFlight = true;
    try {
      final existing = _messages[id];
      final incoming = await _repository.getMessages(
        id,
        afterId: _lastSentId(existing),
      );
      if (!mounted) return;
      final grew = existing == null || incoming.isNotEmpty;
      setState(() {
        _loadError = '';
        _messages[id] = _merge(_messages[id] ?? const [], incoming);
        _conversations = [
          for (final c in _conversations)
            c.id == id
                ? c.copyWith(
                    unreadCount: 0,
                    lastMessage: incoming.isNotEmpty ? incoming.last : null,
                  )
                : c,
        ];
      });
      if (grew && id == _activeId) _scrollToEnd();
      if (incoming.any((message) => !message.isMine && !message.isRead)) {
        // The list fetched meanwhile still counts them unread.
        unawaited(
          _repository
              .markRead(id)
              .then((_) => _refresh())
              .catchError((Object _) {}),
        );
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.type == ApiErrorType.forbidden) {
        // The hire ended: the list drops it.
        _refresh();
      } else {
        setState(() => _loadError = "Can't reach the server. Retrying…");
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadError = "Can't reach the server. Retrying…");
      }
    } finally {
      _messageInFlight = false;
    }
  }

  void _send() {
    final active = _active;
    final content = _draft.text.trim();
    if (active == null || content.isEmpty || active.readOnly) return;
    final clientId = 'local-${_localSeq++}';
    setState(() {
      _messages[active.id] = [
        ...?_messages[active.id],
        ChatMessage(
          id: 0,
          clientId: clientId,
          content: content,
          isMine: true,
          createdAt: DateTime.now().toUtc().toIso8601String(),
          status: ChatMessageStatus.sending,
          senderName: 'You',
        ),
      ];
    });
    _draft.clear();
    _scrollToEnd();
    _deliver(active.id, clientId, content);
  }

  Future<void> _deliver(int id, String clientId, String content) async {
    _updateLocal(
      id,
      clientId,
      (m) => m.copyWith(status: ChatMessageStatus.sending, error: ''),
    );
    try {
      final saved = await _repository.sendMessage(id, content);
      if (!mounted) return;
      setState(() {
        _messages[id] = _merge(
          (_messages[id] ?? const [])
              .where((m) => m.clientId != clientId)
              .toList(),
          [saved],
        );
        _conversations = [
          for (final c in _conversations)
            c.id == id ? c.copyWith(lastMessage: saved) : c,
        ];
      });
    } catch (error) {
      if (!mounted) return;
      _updateLocal(
        id,
        clientId,
        (m) => m.copyWith(
          status: ChatMessageStatus.failed,
          error: friendlyApiError(error),
        ),
      );
      if (error is ApiException && error.type == ApiErrorType.forbidden) {
        _refresh();
      }
    }
  }

  void _updateLocal(
    int id,
    String clientId,
    ChatMessage Function(ChatMessage) update,
  ) {
    setState(() {
      _messages[id] = [
        for (final message in _messages[id] ?? const <ChatMessage>[])
          message.clientId == clientId ? update(message) : message,
      ];
    });
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // 12 px from the corner, as on the web, above the keyboard and the
    // phone's own bottom bar.
    final double bottom =
        12.0 + math.max(media.viewInsets.bottom, media.viewPadding.bottom);
    if (_collapsed) {
      return Stack(
        children: [Positioned(right: 12, bottom: bottom, child: _fab())],
      );
    }
    // Below the top bar, so the panel never covers the menu button.
    final maxHeight = math.max(
      160.0,
      media.size.height - bottom - media.viewPadding.top - 56 - 12,
    );
    return Stack(
      children: [
        Positioned(
          left: 12,
          right: 12,
          bottom: bottom,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: _panel(),
          ),
        ),
      ],
    );
  }

  Widget _fab() {
    final unread = _unreadTotal;
    // Its own node: merged into the screen's, a screen reader framed the
    // whole page as the button.
    return Semantics(
      container: true,
      button: true,
      onTap: _open,
      label: unread > 0
          ? 'Open chat, $unread unread message${unread > 1 ? 's' : ''}'
          : 'Open chat',
      excludeSemantics: true,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          DecoratedBox(
            decoration: const BoxDecoration(
              color: GawaGoColors.sidebar,
              shape: BoxShape.circle,
              // The web's 0 14px 30px rgba(31, 42, 25, 0.32).
              boxShadow: [
                BoxShadow(
                  color: Color(0x521F2A19),
                  blurRadius: 25.1,
                  offset: Offset(0, 14),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey('chat-fab'),
                customBorder: const CircleBorder(),
                onTap: _open,
                child: const SizedBox(
                  width: 60,
                  height: 60,
                  child: Icon(
                    Icons.chat_outlined,
                    size: 28,
                    color: GawaGoColors.primary,
                  ),
                ),
              ),
            ),
          ),
          if (unread > 0)
            Positioned(
              top: -4,
              right: -4,
              child: IgnorePointer(
                child: Container(
                  constraints: const BoxConstraints(minWidth: 22),
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5484D),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: Text(
                    unread > 9 ? '9+' : '$unread',
                    style: _text(
                      11.52,
                      weight: FontWeight.w800,
                      color: Colors.white,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _panel() {
    final active = _active;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xF7FFFDFA),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xF0E0D8CC)),
        // The web's 0 24px 56px rgba(15, 45, 31, 0.2).
        boxShadow: const [
          BoxShadow(
            color: Color(0x330F2D1F),
            blurRadius: 47.6,
            offset: Offset(0, 24),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(active),
          if (_conversations.isEmpty)
            _empty()
          else ...[
            _conversationList(),
            Flexible(child: _thread(active)),
            _composer(active),
          ],
        ],
      ),
    );
  }

  Widget _header(ChatConversation? active) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF8F4EA), Colors.white],
        ),
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          if (active != null) ...[
            _ChatAvatar(
              name: active.otherPartyName,
              photoUrl: active.otherPartyPhotoUrl,
              size: 44,
              fontSize: 16,
              colors: const [_darkGreen, Color(0xFF4CAF74)],
              ring: true,
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  active?.otherPartyName ?? 'Messages',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _text(16, weight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  active == null
                      ? 'No active hires'
                      : '${active.jobTitle} • ${active.statusLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _text(12.48, color: _muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Tooltip(
            message: 'Minimize chat',
            child: Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: _line),
              ),
              child: InkWell(
                key: const ValueKey('chat-minimize'),
                borderRadius: BorderRadius.circular(12),
                onTap: _close,
                child: const SizedBox(
                  width: 38,
                  height: 38,
                  child: Icon(Icons.expand_more, size: 24, color: _darkGreen),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Column(
        children: [
          const Icon(
            Icons.forum_outlined,
            size: 35.2,
            color: Color(0xFF1A4A2E),
          ),
          const SizedBox(height: 10),
          Text(
            !_loaded
                ? 'Loading conversations…'
                : widget.role == 'household'
                ? 'Chat becomes available once you hire a worker.'
                : 'Chat becomes available once you get hired.',
            textAlign: TextAlign.center,
            style: _text(14.4, color: _noteInk),
          ),
        ],
      ),
    );
  }

  /// One card per hire, side by side and scrolled sideways on a phone, as
  /// the web lays them out (at least 180 px each).
  Widget _conversationList() {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: const BoxDecoration(
        color: Color(0xEBF7F4EE),
        border: Border(bottom: BorderSide(color: Color(0xFFEEE5D8))),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = _conversations.length;
          final width = math.max(
            180.0,
            (constraints.maxWidth - 8 * (count - 1)) / count,
          );
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < count; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  SizedBox(
                    width: width,
                    child: _conversationItem(_conversations[i]),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _conversationItem(ChatConversation conversation) {
    final active = conversation.id == _activeId;
    final unread = conversation.unreadCount;
    final last = conversation.lastMessage;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _select(conversation.id),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: active ? const Color(0xF2E8F5E9) : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: active ? const Color(0x334CAF74) : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              _ChatAvatar(
                name: conversation.otherPartyName,
                photoUrl: conversation.otherPartyPhotoUrl,
                size: 38,
                fontSize: 13.6,
                colors: const [Color(0xFF1A4A2E), Color(0xFF4CAF74)],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            conversation.otherPartyName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _text(14.08, weight: FontWeight.w700),
                          ),
                        ),
                        if (unread > 0 && !active) ...[
                          const SizedBox(width: 6),
                          Container(
                            constraints: const BoxConstraints(minWidth: 18),
                            height: 18,
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xFF1A4A2E),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              unread > 9 ? '9+' : '$unread',
                              semanticsLabel: '$unread unread',
                              style: _text(
                                11.2,
                                weight: FontWeight.w700,
                                color: Colors.white,
                                height: 1,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      conversation.jobTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(
                        12.48,
                        weight: FontWeight.w600,
                        color: const Color(0xFF2F5A3D),
                      ),
                    ),
                    if (last != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        '${last.isMine ? 'You: ' : ''}${last.content}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _text(12.48, color: _muted),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _thread(ChatConversation? active) {
    final messages = active == null ? null : _messages[active.id];
    final Widget content;
    if (messages == null || messages.isEmpty) {
      content = Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          messages == null
              ? 'Loading messages…'
              : active!.readOnly
              ? 'No messages were sent for this job.'
              : 'No messages yet. Send ${active.otherPartyName} a message '
                    'about ${active.jobTitle}.',
          textAlign: TextAlign.center,
          style: _text(14.4, color: _noteInk),
        ),
      );
    } else {
      content = ListView.builder(
        controller: _scroll,
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        itemCount: messages.length,
        itemBuilder: (context, index) {
          final message = messages[index];
          final day = chatDayLabel(parseBackendDateTime(message.createdAt));
          final showDay =
              day.isNotEmpty &&
              (index == 0 ||
                  day !=
                      chatDayLabel(
                        parseBackendDateTime(messages[index - 1].createdAt),
                      ));
          return Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showDay) ...[
                  _DayDivider(label: day),
                  const SizedBox(height: 12),
                ],
                _Bubble(
                  message: message,
                  onRetry:
                      message.status == ChatMessageStatus.failed &&
                          message.clientId != null
                      ? () => _deliver(
                          active!.id,
                          message.clientId!,
                          message.content,
                        )
                      : null,
                ),
              ],
            ),
          );
        },
      );
    }
    return ConstrainedBox(
      // The web keeps the messages to 300 px on a phone.
      constraints: const BoxConstraints(maxHeight: 300),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xCCF8F5EE), Color(0xF5FFFFFF)],
          ),
        ),
        child: content,
      ),
    );
  }

  Widget _composer(ChatConversation? active) {
    final readOnly = active?.readOnly ?? false;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: const BoxDecoration(
        color: Color(0xF5FFFFFF),
        border: Border(top: BorderSide(color: Color(0xDBE4DCCD))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_loadError.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _loadError,
                style: _text(12.8, color: const Color(0xFF9A3412)),
              ),
            ),
          if (readOnly)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF1ECE0),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'This job is finished, so the chat is read only.',
                textAlign: TextAlign.center,
                style: _text(13, color: const Color(0xFF5D6450)),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: Container(
                    constraints: const BoxConstraints(
                      minHeight: 50,
                      maxHeight: 120,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFDFA),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _line),
                    ),
                    child: TextField(
                      key: const ValueKey('chat-draft'),
                      controller: _draft,
                      maxLength: _maxMessageLength,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      style: _text(16, height: 1.4),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        counterText: '',
                        hintText: active == null
                            ? 'Type a message...'
                            : 'Message ${active.otherPartyName}...',
                        hintStyle: _text(
                          16,
                          height: 1.4,
                          color: const Color(0xFF757575),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _draft,
                  builder: (context, value, _) {
                    final enabled = value.text.trim().isNotEmpty;
                    return Opacity(
                      // The web fades a disabled Send to 55%.
                      opacity: enabled ? 1 : 0.55,
                      child: Material(
                        color: _darkGreen,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: const BorderSide(color: _line),
                        ),
                        child: InkWell(
                          key: const ValueKey('chat-send'),
                          borderRadius: BorderRadius.circular(14),
                          onTap: enabled ? _send : null,
                          child: Container(
                            height: 50,
                            padding: const EdgeInsets.symmetric(horizontal: 17),
                            alignment: Alignment.center,
                            child: Text(
                              'Send',
                              style: _text(
                                13.12,
                                weight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Initials (or the photo) on the web's green gradient.
class _ChatAvatar extends StatelessWidget {
  const _ChatAvatar({
    required this.name,
    required this.photoUrl,
    required this.size,
    required this.fontSize,
    required this.colors,
    this.ring = false,
  });

  final String name;
  final String photoUrl;
  final double size;
  final double fontSize;
  final List<Color> colors;

  /// The header's white ring and soft shadow.
  final bool ring;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        border: ring
            ? Border.all(color: const Color(0xF2FFFFFF), width: 2)
            : null,
        boxShadow: ring
            ? const [
                BoxShadow(
                  color: Color(0x2E0F2D1F),
                  blurRadius: 25.1,
                  offset: Offset(0, 14),
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: photoUrl.isEmpty
          ? Text(
              initials.isEmpty ? 'U' : initials,
              style: _text(
                fontSize,
                weight: FontWeight.w800,
                color: Colors.white,
              ),
            )
          : Image.network(
              photoUrl,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Text(
                initials.isEmpty ? 'U' : initials,
                style: _text(
                  fontSize,
                  weight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
    );
  }
}

/// "Today", "Yesterday" or a date between two rules.
class _DayDivider extends StatelessWidget {
  const _DayDivider({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          const Expanded(
            child: SizedBox(height: 1, child: ColoredBox(color: _line)),
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: _text(
              11.84,
              weight: FontWeight.w700,
              color: _muted,
              letterSpacing: 0.47,
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: SizedBox(height: 1, child: ColoredBox(color: _line)),
          ),
        ],
      ),
    );
  }
}

/// One message: dark green on the right for yours, light on the left for
/// theirs, with the time (or Sending… / Not sent and Retry) under it.
class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, this.onRetry});

  final ChatMessage message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final mine = message.isMine;
    final failed = message.status == ChatMessageStatus.failed;
    final foreground = mine ? Colors.white : _ink;
    final sentAt = parseBackendDateTime(message.createdAt);
    final meta = switch (message.status) {
      ChatMessageStatus.sending => 'Sending…',
      ChatMessageStatus.failed => 'Not sent',
      ChatMessageStatus.sent => sentAt == null ? '' : formatClockTime(sentAt),
    };
    const tail = Radius.circular(6);
    const round = Radius.circular(18);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: 0.84,
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Opacity(
            opacity: message.status == ChatMessageStatus.sending ? 0.7 : 1,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: mine ? 15 : 16,
                vertical: mine ? 13 : 14,
              ),
              decoration: BoxDecoration(
                color: failed
                    ? const Color(0xFF7A1F1A)
                    : mine
                    ? null
                    : const Color(0xFFF7F5EF),
                gradient: mine && !failed
                    ? const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [_darkGreen, Color(0xFF1A4A2E)],
                      )
                    : null,
                border: mine ? null : Border.all(color: _line),
                borderRadius: BorderRadius.only(
                  topLeft: round,
                  topRight: round,
                  bottomLeft: mine ? round : tail,
                  bottomRight: mine ? tail : round,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0F0F2D1F),
                    blurRadius: 18.2,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: mine
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    widthFactor: 1,
                    child: Text(
                      message.content,
                      style: _text(14.72, color: foreground),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    meta,
                    style: _text(
                      12.48,
                      color: mine ? const Color(0xC7FFFFFF) : _muted,
                    ),
                  ),
                  if (onRetry != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              message.error,
                              style: _text(12.48, color: Colors.white),
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton(
                            onPressed: onRetry,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Color(0xB3FFFFFF)),
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 2,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              textStyle: _text(12.48, weight: FontWeight.w600),
                            ),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
