import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../features/state/app_providers.dart';
import '../../models/provider_config.dart';
import '../../widgets/common.dart';
import '../chat/chat_actions.dart';
import '../chat/model_selector_sheet.dart';

class ProviderSettingsSheet extends ConsumerStatefulWidget {
  const ProviderSettingsSheet({super.key});
  @override
  ConsumerState<ProviderSettingsSheet> createState() => _ProviderSettingsSheetState();
}

class _ProviderSettingsSheetState extends ConsumerState<ProviderSettingsSheet> {
  String? _expanded;

  Future<void> _addCustom() async {
    var name = '', url = '';
    var trust = false;
    String? error;
    final id = await showAppSheet<String>(
      context,
      (sheet) => StatefulBuilder(
        builder: (sheet, update) => SheetScaffold(
            title: 'Custom provider',
            subtitle: 'Any OpenAI-compatible API.',
            children: [
              Field(label: 'Provider name', onChanged: (v) => name = v),
              Field(label: 'API base URL', hint: 'https://api.example.com/v1', onChanged: (v) => url = v),
              SwitchRow('Trust local endpoint', trust, (v) => update(() => trust = v),
                  description: 'Allows http for localhost or the Android emulator host only.'),
              if (error != null) Text(error!, style: TextStyle(color: sheet.theme.colors.destructive)),
              const SizedBox(height: 8),
              FButton(
                onPress: () async {
                  final problem = name.trim().isEmpty ? 'Enter a name.' : validateBaseUrl(url, trustLocal: trust);
                  if (problem != null) return update(() => error = problem);
                  final c = await ref.read(providersProvider).addCustom(name.trim(), url.trim(), trustLocal: trust);
                  if (sheet.mounted) Navigator.pop(sheet, c.id);
                },
                child: const Text('Add provider'),
              ),
            ]),
      ),
    );
    if (id != null && mounted) setState(() => _expanded = id);
  }

  @override
  Widget build(BuildContext context) {
    final providers = ref.watch(providersProvider);
    return SheetScaffold(
      title: 'AI Providers',
      subtitle: 'Each provider bills and rate-limits your own account.',
      expand: true,
      children: [
        if (kIsWeb)
          const Muted('In a browser, API keys cannot be fully protected. Use your own keys with spending limits, '
              'on a device you trust. Some providers also block direct browser requests.'),
        for (final c in providers.configs) ...[
          const SizedBox(height: 8),
          FTile(
            title: Text(c.name),
            subtitle: Text(!c.enabled
                ? 'Disabled'
                : c.lastError != null
                    ? 'Error'
                    : c.verified
                        ? 'Connected'
                        : providers.hasKey(c.id)
                            ? 'Key added · not tested'
                            : 'Not configured'),
            details: Text('${providers.catalogs[c.id]?.length ?? 0} models'),
            suffix: Icon(_expanded == c.id ? FLucideIcons.chevronUp : FLucideIcons.chevronDown),
            onPress: () => setState(() => _expanded = _expanded == c.id ? null : c.id),
          ),
          if (_expanded == c.id) _ProviderPanel(key: ValueKey(c.id), config: c),
        ],
        const SizedBox(height: 12),
        FButton(variant: .outline, onPress: _addCustom, prefix: const Icon(FLucideIcons.plus), child: const Flexible(child: Text('Add custom provider', overflow: TextOverflow.ellipsis))),
      ],
    );
  }
}

class _ProviderPanel extends ConsumerStatefulWidget {
  const _ProviderPanel({super.key, required this.config});
  final ProviderConfig config;
  @override
  ConsumerState<_ProviderPanel> createState() => _ProviderPanelState();
}

class _ProviderPanelState extends ConsumerState<_ProviderPanel> {
  final _key = TextEditingController();
  late final c = widget.config;
  late var _url = c.baseUrl;
  late var _headers = ref.read(providersProvider).headersFor(c.id);
  String? _error;
  bool _testing = false;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _saved() => ref.read(providersProvider).update(c);

  Future<void> _saveUrl() async {
    final problem = validateBaseUrl(_url, trustLocal: c.trustLocal);
    if (problem != null) return setState(() => _error = problem);
    final providers = ref.read(providersProvider);
    final moved = Uri.parse(_url.trim()).host != Uri.parse(c.baseUrl).host;
    // A saved key must not silently follow the endpoint to another host.
    if (moved && providers.hasKey(c.id)) await providers.setKey(c.id, '');
    c.baseUrl = _url.trim();
    setState(() => _error = moved ? 'Base URL saved. Enter the API key for this host again.' : null);
    _saved();
  }

  Future<void> _test() async {
    setState(() => _testing = true);
    final providers = ref.read(providersProvider);
    if (_key.text.trim().isNotEmpty) {
      await providers.setKey(c.id, _key.text);
      _key.clear();
    }
    await providers.testConnection(c.id);
    if (mounted) setState(() => _testing = false);
  }

  @override
  Widget build(BuildContext context) {
    final providers = ref.watch(providersProvider);
    final settings = ref.watch(settingsProvider);
    final theme = context.theme;
    final hasKey = providers.hasKey(c.id);
    final isDefault = settings.str('defaultProvider') == c.id;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: theme.colors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SwitchRow('Enabled', c.enabled, (v) {
          c.enabled = v;
          _saved();
        }),
        Field(controller: _key, obscure: true, label: hasKey ? 'Change API key' : 'API key',
            hint: hasKey ? '•••••••••••••••• (saved)' : 'Paste your key'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          SmallButton('Save key', () async {
            if (_key.text.trim().isEmpty) return;
            await providers.setKey(c.id, _key.text);
            _key.clear();
            await providers.refresh(c.id);
          }, variant: FButtonVariant.primary),
          SmallButton(_testing ? 'Testing…' : 'Test connection', _testing ? null : _test),
          SmallButton('Refresh models', providers.canFetch(c) ? () => providers.refresh(c.id) : null),
          SmallButton('View catalog', () async {
            final key = await pickModel(context, current: providers.selectedKey);
            if (key != null) providers.select(key);
          }),
          if (hasKey)
            SmallButton('Remove key', () async {
              if (await confirmSheet(context, 'Remove API key?', 'The ${c.name} key will be erased from this device.', 'Remove')) {
                await providers.setKey(c.id, '');
              }
            }, variant: FButtonVariant.destructive),
        ]),
        const SizedBox(height: 8),
        if (c.verified) const Muted('Connection verified.'),
        if (c.lastFetched != null) Muted('Catalog updated ${formatTime(c.lastFetched!)}'),
        if (c.lastError != null)
          Text(c.lastError!, style: theme.typography.body.sm.copyWith(color: theme.colors.destructive)),
        Field(label: 'Default model ID', initial: c.defaultModel, onChanged: (v) {
          c.defaultModel = v.trim();
          _saved();
        }),
        SmallButton(isDefault ? 'Default provider' : 'Set as default provider', () {
          settings.set('defaultProvider', c.id);
          if (c.defaultModel.isNotEmpty) {
            settings.set('defaultModel', '${c.id}::${c.defaultModel}');
            providers.select('${c.id}::${c.defaultModel}');
          } else {
            toast(context, 'Enter a default model ID to start new chats with this provider.');
          }
        }, icon: isDefault ? FLucideIcons.check : null),
        Field(label: 'Base URL', initial: c.baseUrl, onChanged: (v) => _url = v),
        if (c.custom)
          SwitchRow('Trust local endpoint', c.trustLocal, (v) {
            c.trustLocal = v;
            _saved();
          }),
        if (_error != null) Text(_error!, style: theme.typography.body.sm.copyWith(color: theme.colors.destructive)),
        SmallButton('Save base URL', _saveUrl),
        SwitchRow('Streaming', c.streaming, (v) {
          c.streaming = v;
          _saved();
        }),
        Field(label: 'Request timeout (seconds)', initial: '${c.timeoutSeconds}', keyboard: TextInputType.number, onChanged: (v) {
          final n = int.tryParse(v);
          if (n != null && n >= 5 && n <= 600) {
            c.timeoutSeconds = n;
            _saved();
          }
        }),
        if (c.custom) ...[
          Field(label: 'Chat completions endpoint', initial: c.chatPath, onChanged: (v) {
            c.chatPath = v.trim();
            _saved();
          }),
          Field(label: 'Model listing endpoint', initial: c.modelsPath, onChanged: (v) {
            c.modelsPath = v.trim();
            _saved();
          }),
          Field(label: 'Custom headers (JSON)', initial: _headers.isEmpty ? '' : jsonEncode(_headers), hint: '{"X-Header": "value"}',
              onChanged: (v) {
            try {
              _headers = v.trim().isEmpty ? {} : Map<String, String>.from(jsonDecode(v) as Map);
              providers.setHeaders(c.id, _headers);
              if (_error != null) setState(() => _error = null);
            } catch (_) {
              setState(() => _error = 'Headers must be a JSON object of text values.');
            }
          }),
          Field(label: 'Input price, USD per 1M (blank = unknown)', initial: c.inputPrice?.toString() ?? '',
              keyboard: TextInputType.number, onChanged: (v) {
            c.inputPrice = double.tryParse(v);
            _saved();
          }),
          Field(label: 'Output price, USD per 1M', initial: c.outputPrice?.toString() ?? '', keyboard: TextInputType.number,
              onChanged: (v) {
            c.outputPrice = double.tryParse(v);
            _saved();
          }),
          const SizedBox(height: 8),
          SmallButton('Delete provider', () async {
            if (await confirmSheet(context, 'Delete ${c.name}?', 'Its settings, key and cached models will be removed.', 'Delete')) {
              await providers.removeCustom(c.id);
            }
          }, variant: FButtonVariant.destructive),
        ],
      ]),
    );
  }
}
