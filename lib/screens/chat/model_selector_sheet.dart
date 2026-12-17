import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../features/state/app_providers.dart';
import '../../features/state/providers_controller.dart';
import '../../models/ai_model.dart';
import '../../widgets/common.dart';
import 'chat_actions.dart';
import 'chat_header.dart';

enum PriceTab { all, free, paid, unknown, favorites, recent }

const capabilityFilters = <String>['Text', 'Vision', 'Coding', 'Reasoning', 'Image generation', 'Audio', 'Long context'];
const sortOptions = <String>['Most used', 'Latest', 'Lowest price', 'Highest context', 'Alphabetical'];

bool _matches(AIModel m, String capability) => switch (capability) {
      'Text' => !m.generatesImages,
      'Vision' => m.supportsVision == true,
      'Coding' => m.namedForCoding,
      'Reasoning' => m.supportsReasoning == true,
      'Image generation' => m.generatesImages,
      'Audio' => m.supportsAudio == true,
      _ => m.longContext,
    };

List<AIModel> filterModels(
  List<AIModel> models, {
  String query = '',
  String? providerId,
  PriceTab tab = PriceTab.all,
  Set<String> capabilities = const {},
  String sort = 'Most used',
  Set<String> favorites = const {},
  List<String> recents = const [],
  Map<String, int> usage = const {},
  String Function(String id)? providerName,
}) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final list = [
    for (final m in models)
      if ((providerId == null || m.providerId == providerId) &&
          switch (tab) {
            PriceTab.all => true,
            PriceTab.free => m.pricingStatus == 'free',
            PriceTab.paid => m.pricingStatus == 'paid',
            PriceTab.unknown => m.pricingStatus == 'unknown',
            PriceTab.favorites => favorites.contains(m.key),
            PriceTab.recent => recents.contains(m.key),
          } &&
          capabilities.every((c) => _matches(m, c)) &&
          words.every('${m.name} ${m.id} ${providerName?.call(m.providerId) ?? m.providerId}'.toLowerCase().contains))
        m,
  ];
  int byName(AIModel a, AIModel b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());
  double price(AIModel m) => m.inputPrice == null ? double.infinity : m.inputPrice! + (m.outputPrice ?? 0);
  list.sort((a, b) {
    if (tab == PriceTab.recent) return recents.indexOf(a.key).compareTo(recents.indexOf(b.key));
    final order = switch (sort) {
      'Latest' => (b.created ?? 0).compareTo(a.created ?? 0),
      'Lowest price' => price(a).compareTo(price(b)),
      'Highest context' => (b.contextLength ?? 0).compareTo(a.contextLength ?? 0),
      'Alphabetical' => 0,
      _ => (usage[b.key] ?? 0).compareTo(usage[a.key] ?? 0),
    };
    return order != 0 ? order : byName(a, b);
  });
  return list;
}

/// Returns the chosen model key without changing the current selection.
Future<String?> pickModel(BuildContext context, {String? current, String? capability}) => showAppSheet<String>(
      context,
      (_) => ModelSelectorSheet(current: current, capability: capability),
      ratio: 0.94,
    );

Future<void> chooseModel(BuildContext context, {String? capability}) async {
  final providers = appOf(context).read(providersProvider);
  final key = await pickModel(context, current: providers.selectedKey, capability: capability);
  if (key != null) providers.select(key);
}

class ModelSelectorSheet extends ConsumerStatefulWidget {
  const ModelSelectorSheet({super.key, this.current, this.capability});
  final String? current;

  /// A capability filter that starts switched on.
  final String? capability;
  @override
  ConsumerState<ModelSelectorSheet> createState() => _ModelSelectorSheetState();
}

class _ModelSelectorSheetState extends ConsumerState<ModelSelectorSheet> {
  String _query = '';
  String? _provider;
  PriceTab _tab = PriceTab.all;
  late final _capabilities = <String>{?widget.capability};
  String _sort = 'Most used';
  late bool _showFilters = widget.capability != null;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // Cached catalogs show immediately; fresh ones replace them as they arrive.
    WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(providersProvider).refreshAll());
    _poll = Timer.periodic(catalogStaleAfter, (_) => ref.read(providersProvider).refreshAll());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final providers = ref.watch(providersProvider);
    final enabled = providers.configs.where((c) => c.enabled && (providers.canFetch(c) || providers.catalogs[c.id] != null));
    final list = filterModels(
      providers.models,
      query: _query,
      providerId: _provider,
      tab: _tab,
      capabilities: _capabilities,
      sort: _sort,
      favorites: providers.favorites,
      recents: providers.recents,
      usage: providers.usage,
      providerName: (id) => providers.config(id)?.name ?? id,
    );
    final errors = [
      for (final c in enabled)
        if (c.lastError != null && (_provider == null || _provider == c.id)) '${c.name}: ${c.lastError}',
    ];
    return SheetScaffold(
      title: 'Select AI model',
      subtitle: '${list.length} of ${providers.models.length} models',
      expand: true,
      actions: [
        if (providers.refreshing.isNotEmpty) const Padding(padding: EdgeInsets.all(8), child: FCircularProgress()),
        IconBtn(FLucideIcons.slidersHorizontal, 'Filters and sorting',
            () => setState(() => _showFilters = !_showFilters)),
        IconBtn(FLucideIcons.refreshCw, 'Refresh catalog', providers.refreshAll),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Field(hint: 'Search by model or provider', onChanged: (v) => setState(() => _query = v)),
            Pills<String?>(
              scroll: true,
              values: [null, for (final c in enabled) c.id],
              selected: _provider,
              label: (id) => id == null ? 'All providers' : providers.config(id)!.name,
              onSelect: (id) => setState(() => _provider = id),
            ),
            const SizedBox(height: 6),
            Pills<PriceTab>(
              scroll: true,
              values: PriceTab.values,
              selected: _tab,
              label: (t) => '${t.name[0].toUpperCase()}${t.name.substring(1)}',
              onSelect: (t) => setState(() => _tab = t),
            ),
            if (_showFilters) ...[
              const SectionTitle('Capabilities'),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final c in capabilityFilters)
                  SmallButton(c, () => setState(() => _capabilities.contains(c) ? _capabilities.remove(c) : _capabilities.add(c)),
                      variant: _capabilities.contains(c) ? FButtonVariant.primary : FButtonVariant.outline),
              ]),
              const Muted('Only models whose catalog reports a capability match. "Coding" matches model names, '
                  'as does "Image generation" when a catalog does not say.'),
              const SectionTitle('Sort'),
              Pills<String>(values: sortOptions, selected: _sort, onSelect: (v) => setState(() => _sort = v)),
            ],
            const SizedBox(height: 8),
          ]),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            itemCount: list.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final e in errors)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text('$e (showing the cached catalog)',
                          style: context.theme.typography.body.xs.copyWith(color: context.theme.colors.destructive)),
                    ),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Muted(
                          providers.models.isEmpty
                              ? 'No models yet. Add a provider key in Settings → AI Providers, then refresh.'
                              : 'No models match these filters.',
                          align: TextAlign.center),
                    ),
                ]);
              }
              return _ModelCard(model: list[i - 1], selected: list[i - 1].key == widget.current);
            },
          ),
        ),
      ]),
    );
  }
}

String _price(double? v) => v == null ? 'Unknown' : (v == 0 ? '\$0' : '\$${v < 0.1 ? v.toStringAsFixed(3) : v.toStringAsFixed(2)}');

String _context(int? v) => v == null ? 'Unknown' : (v >= 1000000 ? '${(v / 1000000).toStringAsFixed(1)}M' : '${(v / 1000).round()}K');

class _ModelCard extends ConsumerWidget {
  const _ModelCard({required this.model, required this.selected});
  final AIModel model;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final providers = ref.watch(providersProvider);
    final theme = context.theme;
    final config = providers.config(model.providerId);
    final favorite = providers.favorites.contains(model.key);
    final capabilities = [
      if (model.supportsVision == true) 'Vision',
      if (model.supportsReasoning == true) 'Reasoning',
      if (model.supportsTools == true) 'Tools',
      if (model.supportsAudio == true) 'Audio',
      if (model.supportsVideo == true) 'Video',
      if (model.generatesImages) 'Image output',
      if (model.longContext) 'Long context',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: FTappable(
        onPress: () => Navigator.pop(context, model.key),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 10),
          decoration: BoxDecoration(
            color: theme.colors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? theme.colors.primary : theme.colors.border, width: selected ? 2 : 1),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(
                      child: Text(model.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600))),
                  const SizedBox(width: 8),
                  PricingBadge(model),
                ]),
                Muted('${config?.name ?? model.providerId}${config != null && !providers.ready(config) ? ' · needs API key' : ''}'),
                Muted('In ${_price(model.inputPrice)} · Out ${_price(model.outputPrice)} per 1M · '
                    'Context ${_context(model.contextLength)}'),
                if (capabilities.isNotEmpty) Muted(capabilities.join(' · ')),
              ]),
            ),
            IconBtn(favorite ? FLucideIcons.heartOff : FLucideIcons.heart, favorite ? 'Remove favorite' : 'Add favorite',
                () => providers.toggleFavorite(model.key),
                variant: favorite ? FButtonVariant.secondary : FButtonVariant.ghost),
          ]),
        ),
      ),
    );
  }
}
