import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../core/utilities/files.dart';
import '../../features/state/app_providers.dart';
import '../../models/memory.dart';
import '../../widgets/common.dart';
import 'memory_sheet.dart';

class PersonalizationSheet extends ConsumerStatefulWidget {
  const PersonalizationSheet({super.key});
  @override
  ConsumerState<PersonalizationSheet> createState() => _PersonalizationSheetState();
}

class _PersonalizationSheetState extends ConsumerState<PersonalizationSheet> {
  /// Bumped to rebuild the text fields after a clear or import.
  int _revision = 0;
  bool _showProfile = false;
  final _role = TextEditingController();

  @override
  void initState() {
    super.initState();
    _role.text = ref.read(settingsProvider).str('aiRole');
  }

  @override
  void dispose() {
    _role.dispose();
    super.dispose();
  }

  Future<void> _export(String name, Object data) async {
    if (await saveText(name, const JsonEncoder.withIndent('  ').convert(data)) && mounted) toast(context, 'Exported $name');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    return SheetScaffold(
      title: 'Personalization',
      subtitle: 'Stored on this device. Relevant parts are added to your requests; models are not retrained.',
      expand: true,
      children: [
        ActionTile(FLucideIcons.brain, 'Memory', () => showAppSheet<void>(context, (_) => const MemorySheet()),
            subtitle: '${s.memories.length} saved · ${s.flag('memoryEnabled') ? 'on' : 'off'}',
            trailing: const Icon(FLucideIcons.chevronRight, size: 18)),
        ActionTile(FLucideIcons.contactRound, 'Personal profile', () => setState(() => _showProfile = !_showProfile),
            subtitle: 'All fields optional. Filled fields are shared with the AI provider.',
            trailing: Icon(_showProfile ? FLucideIcons.chevronUp : FLucideIcons.chevronDown, size: 18)),
        if (_showProfile)
          for (final field in profileFields.entries)
            Field(
              key: ValueKey('${field.key}$_revision'),
              label: field.value,
              initial: s.profile[field.key] ?? '',
              lines: field.key == 'additional' ? 3 : 1,
              onChanged: (v) => s.setProfile(field.key, v),
            ),
        const SectionTitle('AI role'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final role in rolePresets)
            SmallButton(role, () {
              final next = s.str('aiRole') == role ? '' : role;
              _role.text = next;
              s.set('aiRole', next);
            }, variant: s.str('aiRole') == role ? FButtonVariant.primary : FButtonVariant.outline),
        ]),
        Field(controller: _role, hint: 'Or describe a custom role', onChanged: (v) => s.set('aiRole', v)),
        const SectionTitle('Custom instructions'),
        SettingText('aboutUser', 'What should AI know about you?',
            key: ValueKey('about$_revision'), hint: 'Experience, interests, preferred technologies', lines: 3),
        SettingText('responseStyle', 'How should AI respond?',
            key: ValueKey('style$_revision'), hint: 'Answer in Hindi, give practical code, challenge weak assumptions', lines: 3),
        const SectionTitle('Response controls'),
        const SettingChoice('length', 'Response length', ['Default', 'Short', 'Medium', 'Detailed']),
        const SettingChoice('depth', 'Technical depth', ['Default', 'Beginner', 'Intermediate', 'Expert']),
        const SettingChoice('tone', 'Tone', ['Default', 'Formal', 'Casual']),
        const SettingText('responseLanguage', 'Response language', hint: 'for example Hindi'),
        const SettingSwitch('withExamples', 'Explain with examples'),
        const SettingSwitch('includeCode', 'Include code where useful'),
        const SettingSwitch('concise', 'Avoid unnecessary explanations'),
        const SettingText('codingLanguages', 'Preferred coding languages'),
        const SettingText('designPreferences', 'UI design preferences'),
        const SectionTitle('Profile data'),
        ActionTile(FLucideIcons.download, 'Export profile', () => _export('profile.json', {'profile': s.profile})),
        ActionTile(FLucideIcons.ghost, 'Start a temporary chat without personalization', () {
          ref.read(chatProvider).newChat(temporary: true);
          Navigator.of(context).popUntil((r) => r.settings.name == '/chat' || r.isFirst);
        }),
        ActionTile(FLucideIcons.eraser, 'Clear profile', () async {
          if (await confirmSheet(context, 'Clear profile?', 'All profile fields will be erased.', 'Clear')) {
            s.clearProfile();
            setState(() => _revision++);
          }
        }, destructive: true),
      ],
    );
  }
}
