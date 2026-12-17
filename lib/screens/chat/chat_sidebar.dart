import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../core/routing/routes.dart';
import '../../features/state/app_providers.dart';
import '../../models/chat.dart';
import '../../widgets/brand.dart';
import '../../widgets/common.dart';
import 'chat_actions.dart';
import 'library_sheets.dart';
import 'model_selector_sheet.dart';

/// Section title for a conversation's last activity.
String historyGroup(DateTime updated, DateTime now) {
  final days = DateTime.utc(now.year, now.month, now.day)
      .difference(DateTime.utc(updated.year, updated.month, updated.day))
      .inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  return days <= 7 ? 'Previous 7 days' : 'Older';
}

class ChatSidebar extends ConsumerStatefulWidget {
  const ChatSidebar({super.key, required this.host, required this.close, this.collapse});

  /// The chat screen's context, which outlives the mobile drawer.
  final BuildContext host;
  final VoidCallback? close;
  final VoidCallback? collapse;

  @override
  ConsumerState<ChatSidebar> createState() => _ChatSidebarState();
}

class _ChatSidebarState extends ConsumerState<ChatSidebar> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  List<ChatMeta>? _results;
  bool _archived = false;
  String? _folder;
  int _query = 0;
  int? _bytes;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    final store = ref.read(storeProvider);
    var total = 0;
    for (final key in await store.keys()) {
      total += await store.sizeOf(key);
    }
    if (mounted) setState(() => _bytes = total);
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _find(String text) async {
    final id = ++_query;
    final results = text.trim().isEmpty ? null : await ref.read(chatProvider).search(text);
    if (mounted && id == _query) setState(() => _results = results);
  }

  void _go(Future<void> Function(BuildContext host) action) {
    widget.close?.call();
    action(widget.host);
  }

  void _newChat() {
    ref.read(workspaceProvider).show(null);
    ref.read(chatProvider).newChat();
    widget.close?.call();
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(chatProvider);
    final providers = ref.watch(providersProvider);
    final theme = context.theme;
    final list = (_results ?? chat.metas)
        .where((m) => _results != null || (m.archived == _archived && (_folder == null || m.folder == _folder)))
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final now = DateTime.now();
    final groups = <String, List<ChatMeta>>{};
    for (final m in list) {
      groups.putIfAbsent(m.pinned ? 'Pinned' : historyGroup(m.updatedAt, now), () => []).add(m);
    }
    final order = ['Pinned', 'Today', 'Yesterday', 'Previous 7 days', 'Older'];
    final ready = providers.configs.where(providers.ready).toList();
    final current = providers.config(providers.selected?.providerId);

    return ColoredBox(
      color: theme.colors.background,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
          child: Row(children: [
            const BrandMark(size: 28),
            const SizedBox(width: 10),
            Expanded(
                child: Text('You B Tech AI',
                    maxLines: 1, style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w700))),
            IconBtn(FLucideIcons.panelLeftClose, 'Collapse sidebar', widget.close ?? widget.collapse),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: FButton(onPress: _newChat, prefix: const Icon(FLucideIcons.plus), child: const Text('New chat')),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
          child: FTextField(
            control: .managed(controller: _search, onChange: (v) => _find(v.text)),
            focusNode: _searchFocus,
            hint: 'Search conversations',
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.symmetric(horizontal: 8), children: [
            ActionTile(FLucideIcons.search, 'Search chats', _searchFocus.requestFocus),
            ActionTile(FLucideIcons.compass, 'Explore models', () => _go((c) => chooseModel(c))),
            ActionTile(FLucideIcons.library, 'Library', () => _go(showLibrary)),
            ActionTile(FLucideIcons.wrench, 'AI tools', () => _go(showAiTools)),
            ActionTile(FLucideIcons.star, 'Favorites', () => _go(showFavorites)),
            ActionTile(FLucideIcons.layoutGrid, 'Workspace', () => _go(showProjects)),
            if (_results == null) ...[
              const SizedBox(height: 8),
              Pills<String?>(
                scroll: true,
                values: [null, ...chat.folders],
                selected: _folder,
                label: (f) => f ?? 'All chats',
                onSelect: (f) => setState(() => _folder = f),
              ),
            ],
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Muted(
                    _results != null ? 'No matching conversations.' : (_archived ? 'Nothing archived.' : 'No saved chats yet.'),
                    align: TextAlign.center),
              ),
            for (final title in order)
              if (groups[title] != null) ...[
                Padding(padding: const EdgeInsets.only(left: 10), child: SectionTitle(title)),
                for (final meta in groups[title]!)
                  Row(children: [
                    Expanded(
                      child: ActionTile(
                        meta.pinned ? FLucideIcons.pin : FLucideIcons.messageSquare,
                        meta.title,
                        () {
                          ref.read(workspaceProvider).show(null);
                          chat.open(meta.id);
                          widget.close?.call();
                        },
                        selected: meta.id == chat.current.id,
                      ),
                    ),
                    IconBtn(FLucideIcons.ellipsis, 'Chat actions', () => showChatActions(context, meta)),
                  ]),
              ],
            if (_results == null)
              ActionTile(_archived ? FLucideIcons.arrowLeft : FLucideIcons.archive,
                  _archived ? 'Back to chats' : 'Archived chats', () => setState(() => _archived = !_archived)),
          ]),
        ),
        Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: theme.colors.border))),
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ActionTile(FLucideIcons.settings, 'Settings', () => _go((c) => Navigator.pushNamed(c, Routes.settings))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Muted(current != null && providers.ready(current)
                  ? '${current.name}: ${current.lastError != null ? 'last request failed' : (providers.hasKey(current.id) ? 'key added' : 'no key needed')}'
                  : '${ready.length} provider${ready.length == 1 ? '' : 's'} configured'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Muted('${chat.metas.length} chat${chat.metas.length == 1 ? '' : 's'} · ${_bytes == null ? '…' : formatBytes(_bytes!)} on this device'),
            ),
          ]),
        ),
      ]),
    );
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
