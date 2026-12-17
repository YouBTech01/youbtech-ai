import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../core/utilities/files.dart';
import '../../features/state/app_providers.dart';
import '../../models/chat.dart';
import '../../widgets/common.dart';
import '../chat/chat_sidebar.dart' show formatBytes;

class PrivacySheet extends ConsumerWidget {
  const PrivacySheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget danger(IconData icon, String label, String message, Future<void> Function() run) =>
        ActionTile(icon, label, () async {
          if (await confirmSheet(context, '$label?', message, label)) {
            await run();
            if (context.mounted) toast(context, 'Done');
          }
        }, destructive: true);

    return SheetScaffold(title: 'Privacy & Data', expand: true, children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: context.theme.colors.muted, borderRadius: BorderRadius.circular(10)),
        child: Text(
          'Deleting local data does not delete content already sent to an AI provider. Each provider keeps it '
          'according to its own policy.',
          style: context.theme.typography.body.sm,
        ),
      ),
      const SettingSwitch('memoryEnabled', 'Local memory'),
      const SettingSwitch('temporaryDefault', 'Start new chats as temporary',
          description: 'Temporary chats are not saved and send no memory or profile.'),
      const Muted('To exclude one chat from memory or personalization, use its three-dot menu.'),
      const SectionTitle('Delete'),
      danger(FLucideIcons.messageSquare, 'Delete all chats', 'Every saved conversation and its attachments will be deleted.',
          () => ref.read(chatProvider).deleteAll()),
      danger(FLucideIcons.brain, 'Clear saved memories', 'Every memory will be deleted.',
          () async => ref.read(settingsProvider).clearMemories()),
      danger(FLucideIcons.paperclip, 'Clear attachments', 'Stored images (including generated ones), PDFs and media will be removed from all chats.',
          () => ref.read(chatProvider).clearAttachments()),
      danger(FLucideIcons.key, 'Remove provider credentials', 'All API keys will be erased from this device.',
          () => ref.read(providersProvider).removeAllCredentials()),
      danger(FLucideIcons.eraser, 'Clear cached models', 'Model catalogs will be downloaded again when needed.',
          () => ref.read(providersProvider).clearCatalogs()),
    ]);
  }
}

class StorageSheet extends ConsumerStatefulWidget {
  const StorageSheet({super.key});
  @override
  ConsumerState<StorageSheet> createState() => _StorageSheetState();
}

class _StorageSheetState extends ConsumerState<StorageSheet> {
  Map<String, int>? _usage;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    final store = ref.read(storeProvider);
    final usage = {'Chats': 0, 'Generated images': 0, 'Attachments': 0, 'Workspace projects': 0, 'Model cache': 0, 'Settings and memory': 0};
    for (final key in await store.keys()) {
      final group = key.startsWith('chat')
          ? 'Chats'
          : key.startsWith('att_${Attachment.generatedPrefix}')
              ? 'Generated images'
              : key.startsWith('att_')
              ? 'Attachments'
              : key.startsWith('project_')
                  ? 'Workspace projects'
                  : key.startsWith('catalog_')
                      ? 'Model cache'
                      : 'Settings and memory';
      usage[group] = usage[group]! + await store.sizeOf(key);
    }
    if (mounted) setState(() => _usage = usage);
  }

  Future<void> _run(Future<String?> Function() task) async {
    try {
      final message = await task();
      if (message != null && mounted) toast(context, message);
    } catch (e) {
      if (mounted) toast(context, 'Failed: $e');
    }
    await _measure();
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(chatProvider);
    final usage = _usage;
    return SheetScaffold(title: 'Storage Management', expand: true, children: [
      if (usage == null)
        const Center(child: FCircularProgress())
      else ...[
        for (final e in usage.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [Expanded(child: Muted(e.key)), Muted(formatBytes(e.value))]),
          ),
        Row(children: [
          Expanded(child: Text('Total', style: context.theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600))),
          Text(formatBytes(usage.values.fold(0, (a, b) => a + b)), style: context.theme.typography.body.sm),
        ]),
      ],
      const SectionTitle('Backup'),
      ActionTile(FLucideIcons.archive, 'Export all data (ZIP)', () => _run(() async {
            final ok = await saveBytes('youbtech_backup.zip', await createBackup(ref.read(storeProvider)));
            return ok ? 'Backup saved. It does not include API keys.' : null;
          })),
      ActionTile(FLucideIcons.upload, 'Import backup', () async {
        if (!await confirmSheet(context, 'Import backup?',
            'Settings, profile, memories and projects in the backup replace the current ones. Chats are merged. '
                'Provider settings and keys are not changed.', 'Choose file')) {
          return;
        }
        await _run(() async {
          final picked = await pickOneFile(['zip']);
          if (picked == null) return null;
          await chat.stop();
          await restoreBackup(ref.read(storeProvider), picked.$2);
          await ref.read(settingsProvider).load();
          await ref.read(providersProvider).load();
          await chat.load();
          await ref.read(workspaceProvider).load();
          return 'Backup restored';
        });
      }),
      ActionTile(FLucideIcons.download, 'Export conversations (JSON)', () => _run(() async {
            return await saveText('conversations.json', await chat.exportAllJson()) ? 'Exported' : null;
          })),
      ActionTile(FLucideIcons.fileUp, 'Import conversations', () => _run(() async {
            final picked = await pickOneFile(['json']);
            if (picked == null) return null;
            return 'Imported ${await chat.importJson(utf8.decode(picked.$2))} chats';
          })),
      const SectionTitle('Folders'),
      ActionTile(FLucideIcons.folderPlus, 'New folder', () async {
        final name = await promptSheet(context, 'New folder', hint: 'Folder name');
        if (name != null) await chat.addFolder(name);
      }),
      for (final folder in chat.folders)
        ActionTile(FLucideIcons.folder, folder, null,
            trailing: IconBtn(FLucideIcons.trash2, 'Delete folder', () => chat.removeFolder(folder))),
      const SectionTitle('Cache'),
      ActionTile(FLucideIcons.eraser, 'Clear model cache', () => _run(() async {
            await ref.read(providersProvider).clearCatalogs();
            return 'Cache cleared';
          })),
    ]);
  }
}
