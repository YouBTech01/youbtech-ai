import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import '../../core/routing/routes.dart';
import '../../widgets/common.dart';
import 'advanced_settings_sheet.dart';
import 'appearance_sheet.dart';
import 'chat_settings_sheet.dart';
import 'personalization_sheet.dart';
import 'privacy_sheet.dart';
import 'provider_settings_sheet.dart';

final _sections = <(IconData, String, String, WidgetBuilder)>[
  (FLucideIcons.user, 'Personalization', 'Memory, role and personal details', (_) => const PersonalizationSheet()),
  (FLucideIcons.plug, 'AI Providers', 'OpenRouter, OpenAI, Gemini and more', (_) => const ProviderSettingsSheet()),
  (FLucideIcons.cpu, 'Model Preferences', 'Default model and model behavior', (_) => const ModelPreferencesSheet()),
  (FLucideIcons.palette, 'Appearance', 'Themes, colors, fonts and layout', (_) => const AppearanceSheet()),
  (FLucideIcons.messageSquare, 'Chat Preferences', 'Composer and conversation settings', (_) => const ChatSettingsSheet()),
  (FLucideIcons.audioLines, 'Voice & Audio', 'Speech input and output', (_) => const VoiceSheet()),
  (FLucideIcons.shield, 'Privacy & Data', 'Local storage and memory controls', (_) => const PrivacySheet()),
  (FLucideIcons.hardDrive, 'Storage Management', 'Chats, attachments and exports', (_) => const StorageSheet()),
  (FLucideIcons.slidersHorizontal, 'Advanced Settings', 'Streaming, API and performance', (_) => const AdvancedSettingsSheet()),
  (FLucideIcons.info, 'About', 'Version and application information', (_) => const AboutSheet()),
];

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ColoredBox(
      color: theme.colors.background,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconBtn(FLucideIcons.arrowLeft, 'Back to chat', () {
                  Navigator.canPop(context)
                      ? Navigator.pop(context)
                      : Navigator.pushReplacementNamed(context, Routes.chat);
                }),
              ),
              const SizedBox(height: 8),
              Text('Settings', style: theme.typography.body.xl2.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              const Muted('Customize your You B Tech AI experience.'),
              const SizedBox(height: 20),
              for (final (icon, title, description, builder) in _sections)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FTile(
                    prefix: Icon(icon),
                    title: Text(title),
                    subtitle: Text(description),
                    suffix: const Icon(FLucideIcons.chevronRight),
                    onPress: () => showAppSheet<void>(context, builder, ratio: 0.92),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
