import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../features/state/app_providers.dart';
import '../../widgets/brand.dart';
import '../../widgets/common.dart';
import 'chat_composer.dart';
import 'chat_header.dart';
import 'chat_sidebar.dart';
import 'code_workspace.dart';
import 'message_bubble.dart';
import 'model_selector_sheet.dart';

const _desktopWidth = 900.0;
const _mobileWidth = 600.0;

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});
  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  bool? _sidebarOpen;

  /// Keeps the message list (and its scroll position) when the layout changes.
  final _conversation = GlobalKey();
  bool _offline = false;
  StreamSubscription<List<ConnectivityResult>>? _network;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(providersProvider).refreshAll(onlyStale: true));
    _watchNetwork();
  }

  Future<void> _watchNetwork() async {
    void update(List<ConnectivityResult> r) {
      final offline = r.every((x) => x == ConnectivityResult.none);
      if (mounted && offline != _offline) setState(() => _offline = offline);
    }

    try {
      final connectivity = Connectivity();
      update(await connectivity.checkConnectivity());
      _network = connectivity.onConnectivityChanged.listen(update);
    } catch (_) {
      // Network state is informational only.
    }
  }

  @override
  void dispose() {
    _network?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _openDrawer() {
    final right = ref.read(settingsProvider).flag('sidebarRight');
    showFSheet<void>(
      context: context,
      side: right ? FLayout.rtl : FLayout.ltr,
      mainAxisMaxRatio: null,
      builder: (sheet) => SizedBox(
        width: (MediaQuery.sizeOf(sheet).width * .86).clamp(240, 340),
        child: SafeArea(child: ChatSidebar(host: context, close: () => Navigator.pop(sheet))),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final workspace = ref.watch(workspaceProvider);
    final theme = context.theme;
    return PopScope(
      canPop: workspace.open == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) workspace.show(null);
      },
      child: ColoredBox(
        color: theme.colors.background,
        child: SafeArea(
          child: LayoutBuilder(builder: (context, box) {
            final mobile = box.maxWidth < _mobileWidth;
            final desktop = box.maxWidth >= _desktopWidth;
            final showSidebar = !mobile && (_sidebarOpen ?? desktop) && !(workspace.open != null && workspace.fullScreen);
            final width = mobile ? 0.0 : settings.num_('sidebarWidth').clamp(220.0, box.maxWidth * .45);
            final right = settings.flag('sidebarRight');
            final sidebar = AnimatedContainer(
              duration: settings.motion('animSidebar'),
              curve: Curves.easeOutCubic,
              width: showSidebar ? width : 0,
              child: ClipRect(
                child: OverflowBox(
                  minWidth: width,
                  maxWidth: width,
                  alignment: right ? Alignment.centerLeft : Alignment.centerRight,
                  child: showSidebar
                      ? ChatSidebar(host: context, close: null, collapse: () => setState(() => _sidebarOpen = false))
                      : const SizedBox(),
                ),
              ),
            );
            final handle = !showSidebar
                ? const SizedBox()
                : MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragUpdate: (d) => settings.set(
                          'sidebarWidth', (width + (right ? -d.delta.dx : d.delta.dx)).clamp(220.0, 420.0).toDouble()),
                      child: SizedBox(width: 6, child: Center(child: Container(width: 1, color: theme.colors.border))),
                    ),
                  );

            final conversation = Column(key: _conversation, children: [
              ChatHeader(
                onMenu: mobile ? _openDrawer : () => setState(() => _sidebarOpen = !showSidebar),
              ),
              if (_offline) const _Banner(FLucideIcons.wifiOff, 'Offline. Showing data saved on this device.'),
              const Expanded(child: MessageList()),
              const ChatComposer(),
            ]);

            Widget main = conversation;
            if (workspace.open != null) {
              final panel = CodeWorkspace(key: ValueKey(workspace.open!.id), project: workspace.open!);
              final split = desktop && settings.flag('splitView') && !workspace.fullScreen;
              main = split
                  ? Row(children: [
                      Expanded(flex: 4, child: conversation),
                      Container(width: 1, color: theme.colors.border),
                      Expanded(flex: 5, child: panel),
                    ])
                  // The conversation stays mounted behind the workspace.
                  : Stack(fit: StackFit.expand, children: [
                      Offstage(child: conversation),
                      Positioned.fill(child: panel),
                    ]);
            }

            final parts = [sidebar, handle, Expanded(child: main)];
            return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: right ? parts.reversed.toList() : parts);
          }),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner(this.icon, this.text);
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        color: context.theme.colors.muted,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(children: [Icon(icon, size: 14), const SizedBox(width: 8), Expanded(child: Muted(text))]),
      );
}

class MessageList extends ConsumerStatefulWidget {
  const MessageList({super.key});
  @override
  ConsumerState<MessageList> createState() => _MessageListState();
}

class _MessageListState extends ConsumerState<MessageList> {
  final _scroll = ScrollController();
  final _offsets = <String, double>{};
  String? _chatId;
  int _count = 0;

  /// True while the view follows new output. Scrolling up releases it.
  bool _stick = true;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _toBottom({int frames = 3}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || !_stick) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
      // Lazy lists refine their extent over a few frames.
      if (frames > 1) _toBottom(frames: frames - 1);
    });
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    final atBottom = n.metrics.maxScrollExtent - n.metrics.pixels < 48;
    var stick = _stick;
    if (n is ScrollUpdateNotification && (n.scrollDelta ?? 0) < 0 && !atBottom) stick = false;
    if (atBottom) stick = true;
    if (stick != _stick) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _stick = stick);
      });
      _stick = stick;
    }
    if (_chatId != null) _offsets[_chatId!] = n.metrics.pixels;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(chatProvider);
    final settings = ref.watch(settingsProvider);
    final messages = chat.current.messages;
    if (_chatId != chat.current.id) {
      _chatId = chat.current.id;
      _count = messages.length;
      final saved = settings.flag('preserveScroll') ? _offsets[_chatId] : null;
      _stick = saved == null;
      if (saved == null) {
        _toBottom();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scroll.hasClients) _scroll.jumpTo(saved.clamp(0, _scroll.position.maxScrollExtent));
        });
      }
    } else if (messages.length > _count) {
      _count = messages.length;
      _stick = true;
      _toBottom();
    } else {
      _count = messages.length;
      if (_stick && chat.generatingHere && settings.flag('autoScroll')) _toBottom(frames: 1);
    }

    if (messages.isEmpty) return const _EmptyState();
    return Stack(children: [
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: ListView.builder(
          key: ValueKey(chat.current.id),
          controller: _scroll,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          itemCount: messages.length,
          itemBuilder: (context, i) => Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: settings.num_('chatWidth')),
              child: MessageBubble(
                key: ValueKey(messages[i].id),
                message: messages[i],
                streaming: chat.generatingMessageId == messages[i].id,
              ),
            ),
          ),
        ),
      ),
      if (!_stick)
        Positioned(
          bottom: 8,
          left: 0,
          right: 0,
          child: Center(
            child: IconBtn(FLucideIcons.arrowDown, 'Scroll to latest', () {
              setState(() => _stick = true);
              _toBottom();
            }, variant: FButtonVariant.outline),
          ),
        ),
    ]);
  }
}

class _EmptyState extends ConsumerWidget {
  const _EmptyState();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.watch(chatProvider);
    final providers = ref.watch(providersProvider);
    final model = providers.selected;
    final connected = providers.configs.any(providers.ready);
    final temporary = chat.current.meta.temporary;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const BrandMark(size: 56),
          const SizedBox(height: 16),
          Text(temporary ? 'Temporary chat' : 'How can I help?',
              style: context.theme.typography.body.xl.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Muted(
              temporary
                  ? 'Not saved, and no memory or profile is sent.'
                  : (model == null ? 'Choose a model to begin.' : '${model.name} is ready.'),
              align: TextAlign.center),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
            if (!connected)
              SmallButton('Add a provider key', () => Navigator.pushNamed(context, '/settings'),
                  icon: FLucideIcons.keyRound, variant: FButtonVariant.primary),
            if (model == null) SmallButton('Select model', () => chooseModel(context), icon: FLucideIcons.cpu),
          ]),
        ]),
      ),
    );
  }
}
