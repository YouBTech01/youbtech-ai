import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import '../../core/utilities/documents.dart';
import '../../core/utilities/files.dart';
import '../../features/state/app_providers.dart';
import '../../models/chat.dart';
import '../../widgets/common.dart';
import 'chat_actions.dart';
import 'image_actions.dart';
import 'model_selector_sheet.dart';

/// Asks before an action would discard later turns.
Future<bool> _confirmDrop(BuildContext context, ChatMessage last) async {
  final messages = appOf(context).read(chatProvider).current.messages;
  if (messages.indexOf(last) >= messages.length - 1) return true;
  return confirmSheet(context, 'Replace later messages?',
      'Messages after this point will be removed. Use "Branch conversation" to keep them.', 'Replace');
}

Future<void> regenerateAfterConfirm(BuildContext context, ChatMessage reply, {String? modelKey}) async {
  final chat = appOf(context).read(chatProvider);
  if (await _confirmDrop(context, reply)) await chat.regenerateReply(reply, modelKey: modelKey);
}

/// The long-press sheet. Returns true when text selection should start.
Future<bool> showMessageActions(BuildContext context, ChatMessage m) async {
  final app = appOf(context);
  final chat = app.read(chatProvider);
  final isLast = chat.current.messages.lastOrNull == m;
  final blocks = m.isUser ? const <CodeFence>[] : codeBlocks(m.content);
  final action = await showAppSheet<String>(context, (sheet) {
    Widget tile(String id, IconData icon, String label, {bool enabled = true, bool destructive = false}) =>
        ActionTile(icon, label, enabled ? () => Navigator.pop(sheet, id) : null, destructive: destructive);
    final idle = !chat.busy;
    return SheetScaffold(
      title: m.isUser ? 'Your message' : 'Response',
      subtitle: m.content.replaceAll('\n', ' ').characters.take(70).toString(),
      children: m.isUser
          ? [
              tile('copy', FLucideIcons.copy, 'Copy message'),
              tile('select', FLucideIcons.textCursor, 'Select text'),
              tile('edit', FLucideIcons.pencil, 'Edit message', enabled: idle),
              tile('resend', FLucideIcons.send, 'Resend message', enabled: idle),
              tile('regenerate', FLucideIcons.refreshCw, 'Regenerate response from this prompt', enabled: idle),
              tile('branch', FLucideIcons.gitBranch, 'Branch conversation', enabled: idle),
              tile('other', FLucideIcons.shuffle, 'Send to another model', enabled: idle),
              tile('delete', FLucideIcons.trash2, 'Delete message', enabled: idle, destructive: true),
            ]
          : [
              if (m.attachments.isNotEmpty) ...[
                tile('saveImage', FLucideIcons.download, 'Save image'),
                tile('editImage', FLucideIcons.imagePlus, 'Edit this image'),
              ],
              tile('copy', FLucideIcons.copy, 'Copy entire response', enabled: m.content.isNotEmpty),
              tile('select', FLucideIcons.textCursor, 'Select text and copy part of it', enabled: m.content.isNotEmpty),
              tile('regen', FLucideIcons.refreshCw, 'Regenerate response', enabled: idle),
              tile('continue', FLucideIcons.arrowRight, 'Continue generating', enabled: idle && isLast && m.attachments.isEmpty),
              tile('speak', FLucideIcons.volume2, 'Read aloud', enabled: m.content.isNotEmpty),
              tile('share', FLucideIcons.share2, 'Share response', enabled: m.content.isNotEmpty),
              tile('favorite', FLucideIcons.star, m.favorite ? 'Remove from favorites' : 'Save to favorites'),
              tile('document', FLucideIcons.fileText, 'Convert to document', enabled: m.content.isNotEmpty),
              tile('code', FLucideIcons.fileCode, 'Export code', enabled: blocks.isNotEmpty),
              tile('retry', FLucideIcons.shuffle, 'Retry with another model', enabled: idle),
              tile('branch', FLucideIcons.gitBranch, 'Branch conversation', enabled: idle),
              tile('report', FLucideIcons.flag, m.reported ? 'Remove report mark' : 'Report response'),
              tile('delete', FLucideIcons.trash2, 'Delete message', enabled: idle, destructive: true),
            ],
    );
  });
  if (action == null || !context.mounted) return false;

  switch (action) {
    case 'select':
      return true;
    case 'saveImage':
      await saveImage(context, m.attachments.last);
    case 'editImage':
      await reuseImage(context, m.attachments.last);
    case 'copy':
      await copyText(m.content);
      if (context.mounted) toast(context, 'Copied');
    case 'edit':
      final text = await promptSheet(context, 'Edit message', initial: m.content, lines: 5, action: 'Save and resend');
      if (text != null && text.trim().isNotEmpty && context.mounted && await _confirmDrop(context, m)) {
        await chat.editAndResend(m, text);
      }
    case 'resend':
      await chat.resend(m);
    case 'regenerate':
      if (await _confirmDrop(context, m)) await chat.regenerateFrom(m);
    case 'other':
      final key = await pickModel(context);
      if (key != null) {
        await chat.branch(m);
        await chat.regenerateFrom(chat.current.messages.last, modelKey: key);
      }
    case 'retry':
      final key = await pickModel(context);
      if (key != null && context.mounted) await regenerateAfterConfirm(context, m, modelKey: key);
    case 'regen':
      await regenerateAfterConfirm(context, m);
    case 'continue':
      await chat.continueReply(m);
    case 'branch':
      await chat.branch(m);
    case 'delete':
      if (await confirmSheet(context, 'Delete message?', 'It will be removed from this device.', 'Delete')) {
        await chat.deleteMessage(m);
      }
    case 'speak':
      await app.read(voiceProvider).speak(m.id, m.content);
    case 'share':
      if (!await shareText(m.content) && context.mounted) toast(context, 'Copied to clipboard');
    case 'favorite':
      await chat.flag(m, favorite: !m.favorite);
    case 'report':
      await chat.flag(m, reported: !m.reported);
      if (context.mounted && m.reported) {
        toast(context, 'Marked on this device only. Nothing was sent to the provider.');
      }
    case 'document':
      await _toDocument(context, m);
    case 'code':
      if (blocks.length == 1) {
        await saveText(fileNameFor(blocks.first.language), blocks.first.code);
      } else {
        final files = <String, String>{};
        for (final (i, b) in blocks.indexed) {
          final name = fileNameFor(b.language);
          files[files.containsKey(name) ? fileNameFor(b.language, i + 1) : name] = b.code;
        }
        await saveBytes('code.zip', zipFiles(files));
      }
  }
  return false;
}

Future<void> _toDocument(BuildContext context, ChatMessage m) async {
  final format = await showAppSheet<String>(
    context,
    (sheet) => SheetScaffold(title: 'Convert to document', children: [
      ActionTile(FLucideIcons.fileType, 'Word document (.docx)', () => Navigator.pop(sheet, 'docx')),
      ActionTile(FLucideIcons.fileText, 'Markdown (.md)', () => Navigator.pop(sheet, 'md')),
    ]),
  );
  if (format == 'docx') await saveBytes('response.docx', buildDocx(m.content));
  if (format == 'md') await saveText('response.md', m.content);
}
