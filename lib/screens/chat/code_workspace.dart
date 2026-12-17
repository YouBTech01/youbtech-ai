import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart' show TextField, InputDecoration;

import '../../core/utilities/documents.dart';
import '../../core/utilities/files.dart';
import '../../features/code_preview/highlighting.dart';
import '../../features/code_preview/preview.dart';
import '../../features/code_preview/preview_document.dart';
import '../../features/state/app_providers.dart';
import '../../features/state/workspace_controller.dart';
import '../../widgets/common.dart';

enum _Pane { editor, preview, console }

/// The code workspace shown inside the chat screen.
class CodeWorkspace extends ConsumerStatefulWidget {
  const CodeWorkspace({super.key, required this.project});
  final Project project;
  @override
  ConsumerState<CodeWorkspace> createState() => _CodeWorkspaceState();
}

class _CodeWorkspaceState extends ConsumerState<CodeWorkspace> {
  late String _file = widget.project.files.containsKey('index.html') ? 'index.html' : widget.project.files.keys.first;
  late final _code = CodeController(text: widget.project.files[_file], language: languageOfFile(_file));
  _Pane _pane = _Pane.editor;
  int _run = 0;
  final _console = <String>[];
  Timer? _save;
  late final WorkspaceController _workspace = ref.read(workspaceProvider);

  Project get project => widget.project;

  @override
  void dispose() {
    // Flush a pending save; unsaved projects that were never edited are dropped.
    if (_save?.isActive ?? false) {
      _save!.cancel();
      scheduleMicrotask(() => _workspace.save(project));
    }
    _code.dispose();
    super.dispose();
  }

  void _edited(String text) {
    if (project.files[_file] == text) return;
    project.files[_file] = text;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 800), () => _workspace.save(project));
  }

  void _select(String name) => setState(() {
        _file = name;
        _code.language = languageOfFile(name);
        _code.text = project.files[name]!;
      });

  void _start() => setState(() {
        _console.clear();
        _run++;
        _pane = _Pane.preview;
      });

  Future<void> _newFile({String? rename}) async {
    final name = (await promptSheet(context, rename == null ? 'Add file' : 'Rename file',
            initial: rename ?? '', hint: 'for example about.html'))
        ?.trim();
    if (name == null || name.isEmpty || !mounted) return;
    if (project.files.containsKey(name) || name.contains('..') || name.startsWith('/')) {
      return toast(context, 'Choose a different file name.');
    }
    project.files[name] = rename == null ? '' : project.files.remove(rename)!;
    await _workspace.save(project);
    if (mounted) _select(name);
  }

  Future<void> _menu() async {
    final action = await showAppSheet<String>(context, (sheet) {
      Widget tile(String id, IconData icon, String label, {bool enabled = true, bool destructive = false}) =>
          ActionTile(icon, label, enabled ? () => Navigator.pop(sheet, id) : null, destructive: destructive);
      return SheetScaffold(title: project.name, children: [
        tile('save', FLucideIcons.save, 'Save project'),
        tile('rename', FLucideIcons.pencil, 'Rename project'),
        tile('add', FLucideIcons.filePlus, 'Add file'),
        tile('renameFile', FLucideIcons.filePen, 'Rename $_file'),
        tile('copy', FLucideIcons.copy, 'Copy $_file'),
        tile('download', FLucideIcons.download, 'Download $_file'),
        tile('export', FLucideIcons.archive, 'Export project as ZIP'),
        tile('import', FLucideIcons.upload, 'Import ZIP into this project'),
        tile('reset', FLucideIcons.rotateCcw, 'Reset to the original code', destructive: true),
        tile('deleteFile', FLucideIcons.fileX, 'Delete $_file', enabled: project.files.length > 1, destructive: true),
      ]);
    });
    if (action == null || !mounted) return;
    switch (action) {
      case 'save':
        await _workspace.save(project);
        if (mounted) toast(context, 'Project saved');
      case 'rename':
        final name = await promptSheet(context, 'Rename project', initial: project.name);
        if (name != null && name.trim().isNotEmpty) {
          project.name = name.trim();
          await _workspace.save(project);
        }
      case 'add':
        await _newFile();
      case 'renameFile':
        await _newFile(rename: _file);
      case 'copy':
        await copyText(_code.text);
      case 'download':
        await saveText(_file.split('/').last, _code.text);
      case 'export':
        await saveBytes('${safeFileName(project.name)}.zip', zipFiles(project.files));
      case 'import':
        try {
          final picked = await pickOneFile(['zip']);
          if (picked == null || !mounted) return;
          final files = unzipTextFiles(picked.$2);
          if (files.isEmpty) throw const FormatException('No text files found in this ZIP.');
          project.files.addAll(files);
          await _workspace.save(project);
          if (mounted) _select(files.keys.first);
        } catch (e) {
          if (mounted) toast(context, 'Import failed: $e');
        }
      case 'reset':
        if (await confirmSheet(context, 'Reset project?', 'Your edits will be replaced with the original code.', 'Reset')) {
          project.files
            ..clear()
            ..addAll(project.original);
          await _workspace.save(project);
          if (mounted) _select(project.files.keys.first);
        }
      case 'deleteFile':
        if (await confirmSheet(context, 'Delete $_file?', 'The file will be removed from this project.', 'Delete')) {
          project.files.remove(_file);
          await _workspace.save(project);
          if (mounted) _select(project.files.keys.first);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final workspace = ref.watch(workspaceProvider);
    final theme = context.theme;
    final runnable = isPreviewable(project.files);
    _code
      ..dark = theme.colors.brightness == Brightness.dark
      ..enabled = s.flag('highlight');

    final editor = Container(
      color: theme.colors.card,
      padding: const EdgeInsets.all(10),
      child: TextField(
        controller: _code,
        onChanged: _edited,
        expands: true,
        maxLines: null,
        minLines: null,
        autocorrect: false,
        enableSuggestions: false,
        textAlignVertical: TextAlignVertical.top,
        cursorColor: theme.colors.foreground,
        style: TextStyle(
            fontFamily: s.str('codeFont'), fontSize: s.num_('codeSize'), height: 1.45, color: theme.colors.foreground),
        decoration: const InputDecoration.collapsed(hintText: 'Write code here'),
      ),
    );

    final preview = _run == 0
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Muted(
                  runnable
                      ? 'Press Run to start the preview in an isolated sandbox.'
                      : 'Only HTML, CSS and JavaScript can be run. Other languages can be edited and downloaded.',
                  align: TextAlign.center),
            ),
          )
        : CodePreview(
            files: Map.of(project.files),
            run: _run,
            onConsole: (line) {
              if (!mounted) return;
              setState(() {
                _console.add(line.length > 2000 ? line.substring(0, 2000) : line);
                if (_console.length > 200) _console.removeAt(0);
              });
            },
          );

    final console = Container(
      color: theme.colors.muted,
      width: double.infinity,
      child: _console.isEmpty
          ? const Padding(padding: EdgeInsets.all(10), child: Muted('Console output and errors appear here.'))
          : ListView(padding: const EdgeInsets.all(10), children: [
              for (final line in _console)
                Text(line,
                    style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: line.startsWith('error') ? theme.colors.destructive : theme.colors.foreground)),
            ]),
    );

    return ColoredBox(
      color: theme.colors.background,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
          child: Row(spacing: 4, children: [
            IconBtn(FLucideIcons.x, 'Close workspace', () => workspace.show(null)),
            Expanded(
              child: Text(project.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w600)),
            ),
            SmallButton('Run', runnable ? _start : null, icon: FLucideIcons.play, variant: FButtonVariant.primary),
            IconBtn(workspace.fullScreen ? FLucideIcons.minimize2 : FLucideIcons.maximize2,
                workspace.fullScreen ? 'Exit full screen' : 'Full screen', workspace.toggleFullScreen),
            IconBtn(FLucideIcons.ellipsisVertical, 'Project actions', _menu),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Pills<String>(scroll: true, values: project.files.keys.toList(), selected: _file, onSelect: _select),
          ),
        ),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            if (box.maxWidth >= 760) {
              return Column(children: [
                Expanded(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: editor),
                    Container(width: 1, color: theme.colors.border),
                    Expanded(child: preview),
                  ]),
                ),
                Container(height: 1, color: theme.colors.border),
                SizedBox(height: 120, child: console),
              ]);
            }
            return Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Pills<_Pane>(
                    values: _Pane.values,
                    selected: _pane,
                    label: (p) => switch (p) {
                      _Pane.editor => 'Editor',
                      _Pane.preview => 'Preview',
                      _Pane.console => 'Console (${_console.length})',
                    },
                    onSelect: (p) => setState(() => _pane = p),
                  ),
                ),
              ),
              // The preview stays alive while other panes are shown.
              Expanded(child: IndexedStack(index: _pane.index, sizing: StackFit.expand, children: [editor, preview, console])),
            ]);
          }),
        ),
      ]),
    );
  }
}
