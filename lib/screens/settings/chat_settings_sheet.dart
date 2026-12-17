import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../features/state/app_providers.dart';
import '../../widgets/common.dart';

class ChatSettingsSheet extends StatelessWidget {
  const ChatSettingsSheet({super.key});

  @override
  Widget build(BuildContext context) => const SheetScaffold(title: 'Chat Preferences', expand: true, children: [
        SectionTitle('Conversation'),
        SettingSwitch('autoTitle', 'Create chat titles automatically', description: 'From your first message.'),
        SettingSwitch('autoSave', 'Save chats automatically'),
        SettingSwitch('temporaryDefault', 'Start new chats as temporary'),
        SettingSwitch('autoScroll', 'Auto-scroll while streaming'),
        SettingSwitch('preserveScroll', 'Remember scroll position per chat'),
        SettingSwitch('timestamps', 'Show timestamps'),
        SettingSwitch('modelLabel', 'Show model names'),
        SettingSwitch('showTokens', 'Show token usage'),
        SettingSwitch('showCost', 'Show estimated cost'),
        SectionTitle('Composer'),
        SettingSwitch('enterToSend', 'Enter to send', description: 'Desktop and web. Shift + Enter adds a new line.'),
        SettingSwitch('rememberDraft', 'Remember drafts'),
        SettingSwitch('voiceInput', 'Voice input button'),
        SettingSwitch('attachmentPreviews', 'Attachment previews'),
        SettingSwitch('compressImages', 'Compress images'),
        SectionTitle('Responses'),
        SettingSwitch('markdown', 'Render Markdown'),
        SettingSwitch('highlight', 'Syntax highlighting'),
        SettingSwitch('ttsAuto', 'Read responses aloud automatically'),
        SettingSwitch('showMeta', 'Show generation details'),
      ]);
}

class VoiceSheet extends ConsumerStatefulWidget {
  const VoiceSheet({super.key});
  @override
  ConsumerState<VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends ConsumerState<VoiceSheet> {
  List<Map<String, String>>? _voices;
  String? _status;

  Future<void> _loadVoices() async {
    try {
      final voices = await ref.read(voiceProvider).voices();
      if (mounted) setState(() => _voices = voices);
    } catch (e) {
      if (mounted) setState(() => _status = 'Voices are unavailable: $e');
    }
  }

  Future<void> _checkMicrophone() async {
    final voice = ref.read(voiceProvider);
    try {
      final error = await voice.startListening((_) {});
      if (error == null) await voice.stopListening();
      if (mounted) setState(() => _status = error ?? 'Microphone and speech recognition are ready.');
    } catch (e) {
      if (mounted) setState(() => _status = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final voice = ref.watch(voiceProvider);
    final selected = s.str('ttsVoice');
    final language = s.str('audioLanguage').trim().toLowerCase();
    final voices = _voices?.where((v) => language.isEmpty || v['locale']!.toLowerCase().startsWith(language)).toList();
    return SheetScaffold(title: 'Voice & Audio', expand: true, children: [
      const SettingSwitch('voiceInput', 'Speech to text'),
      ActionTile(FLucideIcons.mic, 'Check microphone permission', _checkMicrophone, subtitle: _status),
      const SettingText('audioLanguage', 'Audio language code', hint: 'for example en-US or hi-IN'),
      const SettingSwitch('ttsAuto', 'Play responses automatically'),
      const SettingSwitch('stopOnSwitch', 'Stop audio when switching chats'),
      const SettingSlider('ttsRate', 'Speaking speed', 0.1, 1, step: 0.05),
      Wrap(spacing: 8, children: [
        SmallButton('Play sample', () => voice.speak('sample', 'This is how responses will sound.'), icon: FLucideIcons.play),
        SmallButton('Stop audio', voice.speakingId == null ? null : voice.stopSpeaking, icon: FLucideIcons.square),
      ]),
      const SectionTitle('Voice'),
      ActionTile(FLucideIcons.audioLines, 'System default', () => s.set('ttsVoice', ''), selected: selected.isEmpty),
      if (_voices == null) ActionTile(FLucideIcons.list, 'Show available voices', _loadVoices),
      for (final v in (voices ?? const <Map<String, String>>[]).take(60))
        ActionTile(FLucideIcons.user, v['name']!, () => s.set('ttsVoice', '${v['name']}|${v['locale']}'),
            subtitle: v['locale'], selected: selected == '${v['name']}|${v['locale']}'),
    ]);
  }
}
