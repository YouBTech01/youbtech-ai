import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../core/utilities/files.dart';
import '../../features/state/app_providers.dart';
import '../../models/memory.dart';
import '../../widgets/common.dart';

class MemorySheet extends ConsumerStatefulWidget {
  const MemorySheet({super.key});
  @override
  ConsumerState<MemorySheet> createState() => _MemorySheetState();
}

class _MemorySheetState extends ConsumerState<MemorySheet> {
  String _query = '';

  Future<void> _actions(Memory m) async {
    final s = ref.read(settingsProvider);
    final action = await showAppSheet<String>(
      context,
      (sheet) => SheetScaffold(title: 'Memory', subtitle: m.text, children: [
        ActionTile(FLucideIcons.pencil, 'Edit', () => Navigator.pop(sheet, 'edit')),
        ActionTile(FLucideIcons.pin, m.always ? 'Send only when relevant' : 'Always send', () => Navigator.pop(sheet, 'always')),
        ActionTile(m.enabled ? FLucideIcons.eyeOff : FLucideIcons.eye, m.enabled ? 'Disable' : 'Enable',
            () => Navigator.pop(sheet, 'toggle')),
        ActionTile(FLucideIcons.trash2, 'Delete', () => Navigator.pop(sheet, 'delete'), destructive: true),
      ]),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'edit':
        final text = await promptSheet(context, 'Edit memory', initial: m.text, lines: 3);
        if (text != null && text.trim().isNotEmpty) {
          m.text = text.trim();
          s.updateMemory(m);
        }
      case 'always':
        m.always = !m.always;
        s.updateMemory(m);
      case 'toggle':
        m.enabled = !m.enabled;
        s.updateMemory(m);
      case 'delete':
        s.deleteMemory(m);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final list = s.memories.where((m) => m.text.toLowerCase().contains(_query.toLowerCase())).toList();
    return SheetScaffold(
      title: 'Memory',
      subtitle: 'Saved locally. Only relevant entries are sent, within the budget below.',
      expand: true,
      children: [
        const SettingSwitch('memoryEnabled', 'Enable memory'),
        const SettingSwitch('memoryUse', 'Allow AI to use saved memories'),
        const SettingSwitch('memorySuggest', 'Suggest memories from my messages',
            description: 'Detected on this device from phrases like "my name is" or "remember that".'),
        const SettingSwitch('memoryAsk', 'Ask before saving'),
        SettingSlider('memoryBudget', 'Memory budget per request (characters)', 300, 6000, step: 100),
        const SectionTitle('Saved memories'),
        ActionTile(FLucideIcons.plus, 'Add memory', () async {
          final text = await promptSheet(context, 'Add memory', hint: 'Something the AI should remember', lines: 3);
          if (text != null) s.addMemory(text);
        }),
        if (s.memories.length > 3) Field(hint: 'Search memories', onChanged: (v) => setState(() => _query = v)),
        if (list.isEmpty) const Muted('No memories to show.'),
        for (final m in list)
          ActionTile(m.always ? FLucideIcons.pin : FLucideIcons.brain, m.text, () => _actions(m),
              subtitle: m.enabled ? (m.always ? 'Always sent' : 'Sent when relevant') : 'Disabled',
              trailing: const Icon(FLucideIcons.ellipsis, size: 18)),
        const SectionTitle('Data'),
        ActionTile(FLucideIcons.download, 'Export memories', () async {
          await saveText('memories.json',
              const JsonEncoder.withIndent('  ').convert({'memories': [for (final m in s.memories) m.toJson()]}));
        }),
        ActionTile(FLucideIcons.upload, 'Import memories', () async {
          try {
            final picked = await pickOneFile(['json']);
            if (picked == null) return;
            final added = s.importMemories(jsonDecode(utf8.decode(picked.$2)));
            if (context.mounted) toast(context, 'Imported $added memories');
          } catch (e) {
            if (context.mounted) toast(context, 'Import failed: $e');
          }
        }),
        ActionTile(FLucideIcons.trash2, 'Clear all memories', () async {
          if (await confirmSheet(context, 'Clear all memories?', 'Every saved memory will be deleted.', 'Clear all')) {
            s.clearMemories();
          }
        }, destructive: true),
      ],
    );
  }
}
