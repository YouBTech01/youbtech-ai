import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../core/utilities/documents.dart';
import '../../core/utilities/files.dart';
import '../../features/state/app_providers.dart';
import '../../models/chat.dart';
import '../../widgets/common.dart';

ProviderContainer appOf(BuildContext context) => ProviderScope.containerOf(context, listen: false);

/// Three-dot sheet for the current conversation and for sidebar entries.
Future<void> showChatActions(BuildContext context, ChatMeta meta) async {
  final app = appOf(context);
  final chat = app.read(chatProvider);
  final isCurrent = meta.id == chat.current.id;
  final saved = chat.isSaved(meta.id);
  final empty = isCurrent && chat.current.messages.isEmpty;
  final action = await showAppSheet<String>(context, (sheet) {
    Widget tile(String id, IconData icon, String label, {bool enabled = true, bool destructive = false, String? sub}) =>
        ActionTile(icon, label, enabled ? () => Navigator.pop(sheet, id) : null,
            destructive: destructive, subtitle: sub);
    return SheetScaffold(title: meta.title, children: [
      if (isCurrent && !saved && !meta.temporary && !empty) tile('save', FLucideIcons.save, 'Save conversation'),
      tile('rename', FLucideIcons.pencil, 'Rename'),
      tile('share', FLucideIcons.share2, 'Share', enabled: !empty),
      tile('export', FLucideIcons.download, 'Export', enabled: !empty),
      tile('pin', meta.pinned ? FLucideIcons.pinOff : FLucideIcons.pin, meta.pinned ? 'Unpin' : 'Pin',
          enabled: saved),
      tile('folder', FLucideIcons.folder, 'Move to folder', enabled: saved, sub: meta.folder),
      tile('archive', FLucideIcons.archive, meta.archived ? 'Unarchive' : 'Archive', enabled: saved),
      if (isCurrent) ...[
        tile('temporary', FLucideIcons.ghost, meta.temporary ? 'Leave temporary chat' : 'Temporary chat'),
        tile('memory', FLucideIcons.brain, meta.excludeFromMemory ? 'Include in memory' : 'Exclude from memory',
            enabled: !meta.temporary),
        tile('persona', FLucideIcons.user,
            meta.personalizationOff ? 'Turn personalization on' : 'Turn personalization off',
            enabled: !meta.temporary),
        tile('info', FLucideIcons.info, 'Conversation information'),
        tile('clear', FLucideIcons.eraser, 'Clear current chat', enabled: !empty, destructive: true),
      ],
      tile('delete', FLucideIcons.trash2, 'Delete conversation', enabled: saved || !empty, destructive: true),
    ]);
  });
  if (action == null || !context.mounted) return;

  switch (action) {
    case 'save':
      await chat.persist(chat.current, force: true);
      chat.setNotice(null);
    case 'rename':
      final title = await promptSheet(context, 'Rename conversation', initial: meta.title);
      if (title != null) await chat.rename(meta, title);
    case 'share':
      final target = isCurrent ? chat.current : await chat.loadChat(meta.id);
      if (target == null) return;
      final shared = await shareText(chatToMarkdown(target), subject: meta.title);
      if (!shared && context.mounted) toast(context, 'Copied to clipboard');
    case 'export':
      await exportChat(context, meta);
    case 'pin':
      meta.pinned = !meta.pinned;
      await chat.updateMeta(meta);
    case 'folder':
      await _moveToFolder(context, meta);
    case 'archive':
      meta.archived = !meta.archived;
      await chat.updateMeta(meta);
      if (meta.archived && isCurrent) chat.newChat();
    case 'temporary':
      if (empty) {
        meta.temporary = !meta.temporary;
        await chat.updateMeta(meta);
      } else {
        chat.newChat(temporary: !meta.temporary);
      }
    case 'memory':
      meta.excludeFromMemory = !meta.excludeFromMemory;
      await chat.updateMeta(meta);
    case 'persona':
      meta.personalizationOff = !meta.personalizationOff;
      await chat.updateMeta(meta);
    case 'info':
      await _showInfo(context, chat.current);
    case 'clear':
      if (await confirmSheet(context, 'Clear this chat?', 'All messages in this conversation will be deleted.', 'Clear')) {
        await chat.clearCurrent();
      }
    case 'delete':
      if (await confirmSheet(context, 'Delete conversation?',
          'This removes it from this device. Content already sent to an AI provider is not deleted there.', 'Delete')) {
        await chat.delete(meta.id);
      }
  }
}

Future<void> _moveToFolder(BuildContext context, ChatMeta meta) async {
  final chat = appOf(context).read(chatProvider);
  const create = '\u0000new';
  final picked = await showAppSheet<String>(
    context,
    (sheet) => SheetScaffold(title: 'Move to folder', children: [
      ActionTile(FLucideIcons.x, 'No folder', () => Navigator.pop(sheet, ''), selected: meta.folder == null),
      for (final f in chat.folders)
        ActionTile(FLucideIcons.folder, f, () => Navigator.pop(sheet, f), selected: meta.folder == f),
      ActionTile(FLucideIcons.folderPlus, 'New folder', () => Navigator.pop(sheet, create)),
    ]),
  );
  if (picked == null || !context.mounted) return;
  var folder = picked;
  if (picked == create) {
    final name = (await promptSheet(context, 'New folder', hint: 'Folder name'))?.trim();
    if (name == null || name.isEmpty) return;
    await chat.addFolder(name);
    folder = name;
  }
  meta.folder = folder.isEmpty ? null : folder;
  await chat.updateMeta(meta);
}

Future<void> exportChat(BuildContext context, ChatMeta meta) async {
  final chat = appOf(context).read(chatProvider);
  final target = meta.id == chat.current.id ? chat.current : await chat.loadChat(meta.id);
  if (target == null || !context.mounted) return;
  final format = await showAppSheet<String>(
    context,
    (sheet) => SheetScaffold(title: 'Export conversation', children: [
      ActionTile(FLucideIcons.fileText, 'Markdown (.md)', () => Navigator.pop(sheet, 'md')),
      ActionTile(FLucideIcons.fileType, 'Word document (.docx)', () => Navigator.pop(sheet, 'docx')),
      ActionTile(FLucideIcons.fileCode, 'JSON (can be imported again)', () => Navigator.pop(sheet, 'json')),
    ]),
  );
  if (format == null) return;
  final name = '${safeFileName(meta.title)}.$format';
  final done = switch (format) {
    'md' => await saveText(name, chatToMarkdown(target)),
    'docx' => await saveBytes(name, buildDocx(chatToMarkdown(target))),
    _ => await saveText(
        name,
        const JsonEncoder.withIndent('  ')
            .convert({'meta': meta.toJson(), 'messages': [for (final m in target.messages) m.toJson()]})),
  };
  if (done && context.mounted) toast(context, 'Exported $name');
}

Future<void> _showInfo(BuildContext context, Chat chat) {
  var input = 0, output = 0;
  var cost = 0.0;
  var priced = false;
  for (final m in chat.messages) {
    input += m.promptTokens ?? 0;
    output += m.completionTokens ?? 0;
    if (m.cost != null) {
      cost += m.cost!;
      priced = true;
    }
  }
  final models = {for (final m in chat.messages) ?m.modelId};
  final rows = <(String, String)>[
    ('Created', formatTime(chat.meta.createdAt)),
    ('Last activity', formatTime(chat.meta.updatedAt)),
    ('Messages', '${chat.messages.length}'),
    ('Models used', models.isEmpty ? 'None yet' : models.join(', ')),
    ('Tokens (input / output)', input + output == 0 ? 'Not reported' : '$input / $output'),
    ('Estimated cost', priced ? '\$${cost.toStringAsFixed(5)}' : 'Unknown'),
    ('Stored', chat.meta.temporary ? 'Not saved (temporary)' : 'On this device'),
  ];
  return showAppSheet<void>(
    context,
    (context) => SheetScaffold(title: 'Conversation information', children: [
      for (final (label, value) in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Muted(label)),
            Expanded(child: Text(value, style: context.theme.typography.body.sm)),
          ]),
        ),
    ]),
  );
}

String formatTime(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}
