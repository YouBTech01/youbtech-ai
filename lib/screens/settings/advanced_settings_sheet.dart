import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../features/state/app_providers.dart';
import '../../widgets/common.dart';
import '../chat/model_selector_sheet.dart';
import '../splash/splash_screen.dart' show appVersion;

class ModelPreferencesSheet extends ConsumerWidget {
  const ModelPreferencesSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final providers = ref.watch(providersProvider);
    Widget picker(String setting, String label, String empty) {
      final model = providers.model(s.str(setting));
      return ActionTile(FLucideIcons.cpu, label, () async {
        final key = await pickModel(context, current: s.str(setting));
        if (key != null) s.set(setting, key);
      },
          subtitle: model == null ? empty : '${model.name} · ${providers.config(model.providerId)?.name}',
          trailing: model == null ? null : IconBtn(FLucideIcons.x, 'Clear', () => s.set(setting, '')));
    }

    final openRouter = providers.config('openrouter')!;
    return SheetScaffold(title: 'Model Preferences', expand: true, children: [
      picker('defaultModel', 'Default model for new chats', 'Keep the last selected model'),
      picker('fallbackModel', 'Fallback model', 'None. Used when a request fails before any text arrives.'),
      ActionTile(FLucideIcons.plug, 'Default provider', null,
          subtitle: '${providers.config(s.str('defaultProvider'))?.name ?? 'None'} (change it under AI Providers)'),
      const SettingText('systemPrompt', 'Custom system instructions', hint: 'Sent with every request', lines: 4),
      const SettingSwitch('customTemperature', 'Set temperature',
          description: 'Off uses each model\'s default. Some models reject this parameter.'),
      if (s.flag('customTemperature')) const SettingSlider('temperature', 'Temperature', 0, 2, step: 0.05),
      const SettingSlider('maxTokens', 'Maximum output tokens', 0, 32000, step: 500, format: _tokens),
      if (openRouter.enabled) ...[
        const SectionTitle('OpenRouter routing'),
        const SettingChoice('orSort', 'Prefer providers by', ['Default', 'Price', 'Throughput', 'Latency']),
        const SettingSwitch('orAllowFallbacks', 'Allow provider fallbacks'),
        const SettingSwitch('orDenyData', 'Only providers that do not collect data'),
        const SettingSwitch('orAttribution', 'Send app title header', description: 'Identifies this app to OpenRouter.'),
      ],
    ]);
  }
}

String _tokens(double v) => v == 0 ? 'Provider default' : '${v.round()}';

class AdvancedSettingsSheet extends ConsumerStatefulWidget {
  const AdvancedSettingsSheet({super.key});
  @override
  ConsumerState<AdvancedSettingsSheet> createState() => _AdvancedState();
}

class _AdvancedState extends ConsumerState<AdvancedSettingsSheet> {
  String? _error;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    return SheetScaffold(title: 'Advanced Settings', expand: true, children: [
      const SettingSwitch('streaming', 'Stream responses'),
      const SettingSlider('contextBudget', 'Context budget (approx. tokens)', 2000, 200000, step: 1000),
      const Muted('When a conversation exceeds the budget, the oldest messages are left out of the request.'),
      const SettingSlider('requestTimeout', 'Request timeout (seconds)', 10, 300, step: 5),
      const SettingSlider('streamTimeout', 'Streaming idle timeout (seconds)', 15, 600, step: 5),
      const SettingSlider('retries', 'Retry attempts', 0, 5),
      const SettingSwitch('retryRateLimit', 'Retry when rate limited'),
      Field(
        label: 'Model-specific parameters (JSON)',
        hint: '{"model-id": {"top_p": 0.9}, "*": {}}',
        initial: s.str('extraParams'),
        lines: 4,
        onChanged: (v) {
          var error = '';
          if (v.trim().isNotEmpty) {
            try {
              if (jsonDecode(v) is! Map) error = 'Must be a JSON object.';
            } on FormatException {
              error = 'Not valid JSON yet.';
            }
          }
          if (error.isEmpty) s.set('extraParams', v);
          setState(() => _error = error.isEmpty ? null : '$error Changes are saved once valid.');
        },
      ),
      if (_error != null) Muted(_error!),
    ]);
  }
}

class AboutSheet extends StatelessWidget {
  const AboutSheet({super.key});

  @override
  Widget build(BuildContext context) => SheetScaffold(title: 'About', children: [
        Text('You B Tech AI $appVersion',
            style: context.theme.typography.body.md.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        const Muted('A local-first, multi-provider AI assistant. No account and no app server: chats, memories and '
            'settings stay on this device, and requests go directly to the providers you configure.'),
        const SizedBox(height: 8),
        const Muted('AI responses can be wrong. Free models can still be rate limited.'),
      ]);
}
