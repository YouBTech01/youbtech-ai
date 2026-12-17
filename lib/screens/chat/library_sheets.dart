import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../core/utilities/documents.dart';
import '../../core/utilities/files.dart';
import '../../features/state/app_providers.dart';
import '../../features/state/chat_controller.dart';
import '../../features/state/workspace_controller.dart';
import '../../models/chat.dart';
import '../../widgets/common.dart';
import 'chat_actions.dart';
import 'model_selector_sheet.dart';

Future<void> _messageList(BuildContext context, String title, String emptyText, bool Function(ChatMessage) test,
    String Function(ChatMessage) describe, {List<Widget> header = const []}) async {
  final chat = appOf(context).read(chatProvider);
  final found = await chat.collect(test);
  if (!context.mounted) return;
  await showAppSheet<void>(
    context,
    (sheet) => SheetScaffold(title: title, children: [
      ...header,
      if (found.isEmpty) Muted(emptyText),
      for (final (meta, message) in found)
        ActionTile(
          FLucideIcons.messageSquare,
          describe(message),
          () {
            Navigator.pop(sheet);
            appOf(context).read(workspaceProvider).show(null);
            chat.open(meta.id);
          },
          subtitle: meta.title,
          trailing: IconBtn(FLucideIcons.copy, 'Copy', () {
            copyText(message.content);
            toast(sheet, 'Copied');
          }),
        ),
    ]),
  );
}

Future<void> showFavorites(BuildContext context) {
  final providers = appOf(context).read(providersProvider);
  return _messageList(
    context,
    'Favorites',
    'No saved responses yet. Long-press a response and choose "Save to favorites".',
    (m) => m.favorite,
    (m) => m.content.replaceAll('\n', ' '),
    header: [
      if (providers.favorites.isNotEmpty) ...[
        const SectionTitle('Favorite models'),
        for (final key in providers.favorites)
          if (providers.model(key) case final model?)
            Builder(
              builder: (sheet) => ActionTile(FLucideIcons.cpu, model.name, () {
                providers.select(key);
                Navigator.pop(sheet);
              }, subtitle: providers.config(model.providerId)?.name),
            ),
      ],
      const SectionTitle('Saved responses'),
    ],
  );
}

Future<void> showLibrary(BuildContext context) => _messageList(
      context,
      'Library',
      'Attached files and generated images in saved chats appear here.',
      (m) => m.attachments.isNotEmpty,
      (m) => m.attachments.map((a) => a.name).join(', '),
    );

Future<void> showAiTools(BuildContext context) async {
  final chat = appOf(context).read(chatProvider);
  await showAppSheet<void>(
    context,
    (sheet) => SheetScaffold(title: 'AI tools', subtitle: 'Tools for the current conversation.', children: [
      ActionTile(FLucideIcons.image, 'Create image', () {
        Navigator.pop(sheet);
        chat.setTool(null);
        chooseModel(context, capability: 'Image generation');
      }, subtitle: 'Pick an image model, then describe the picture.'),
      for (final tool in aiTools)
        ActionTile(FLucideIcons.wrench, tool.$1, () {
          chat.setTool(tool);
          Navigator.pop(sheet);
        }, subtitle: tool.$2, selected: chat.tool == tool),
    ]),
  );
}

Future<void> showProjects(BuildContext context) async {
  final app = appOf(context);
  await showAppSheet<void>(
    context,
    (sheet) => Consumer(builder: (sheet, ref, _) {
      final workspace = ref.watch(workspaceProvider);
      void open(Project p) {
        Navigator.pop(sheet);
        app.read(workspaceProvider).show(p);
      }

      return SheetScaffold(title: 'Workspace', subtitle: 'Code projects stored on this device.', children: [
        ActionTile(FLucideIcons.filePlus, 'New project', () async {
          final name = await promptSheet(sheet, 'New project', hint: 'Project name');
          if (name == null || name.trim().isEmpty || !sheet.mounted) return;
          final project = Project.starter(name.trim());
          await workspace.save(project);
          if (sheet.mounted) open(project);
        }),
        ActionTile(FLucideIcons.upload, 'Import ZIP', () async {
          try {
            final picked = await pickOneFile(['zip']);
            if (picked == null) return;
            final files = unzipTextFiles(picked.$2);
            if (files.isEmpty) throw const FormatException('No text files found in this ZIP.');
            final project = Project(name: picked.$1.replaceAll('.zip', ''), files: files);
            await workspace.save(project);
            if (sheet.mounted) open(project);
          } catch (e) {
            if (sheet.mounted) toast(sheet, 'Import failed: $e');
          }
        }),
        const SectionTitle('Projects'),
        if (workspace.projects.isEmpty) const Muted('No projects yet.'),
        for (final p in workspace.projects)
          ActionTile(
            FLucideIcons.folderCode,
            p.name,
            () => open(p),
            subtitle: '${p.files.length} file${p.files.length == 1 ? '' : 's'} · ${formatTime(p.updatedAt)}',
            trailing: IconBtn(FLucideIcons.trash2, 'Delete project', () async {
              if (await confirmSheet(sheet, 'Delete "${p.name}"?', 'The project files will be removed.', 'Delete')) {
                await workspace.delete(p);
              }
            }),
          ),
      ]);
    }),
  );
}
