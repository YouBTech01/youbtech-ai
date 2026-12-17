import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/storage/json_store.dart';
import '../../core/storage/secrets.dart';
import '../../models/ai_model.dart';
import '../../models/chat.dart' show newId;
import '../../models/provider_config.dart';
import '../../providers/provider_interface.dart';
import '../../providers/registry.dart';

const catalogStaleAfter = Duration(minutes: 5);

class ProvidersController extends ChangeNotifier {
  ProvidersController(this.store, this.secrets);
  final JsonStore store;
  final Secrets secrets;

  final List<ProviderConfig> configs = [];
  final Map<String, List<AIModel>> catalogs = {};
  final Map<String, String> _keys = {};
  final Map<String, Map<String, String>> _headers = {};
  final Set<String> favorites = {};
  final List<String> recents = [];
  final Map<String, int> usage = {};
  final Set<String> refreshing = {};
  String? selectedKey;

  Future<void> load() async {
    final saved = await store.read('providers');
    final byId = {for (final c in ProviderConfig.builtIns()) c.id: c};
    if (saved is List) {
      for (final x in saved) {
        final c = ProviderConfig.fromJson(Map<String, dynamic>.from(x as Map));
        byId[c.id] = c;
      }
    }
    configs
      ..clear()
      ..addAll(byId.values);
    for (final c in configs) {
      final key = await secrets.read('key_${c.id}');
      if (key != null) _keys[c.id] = key;
      final headers = await secrets.read('headers_${c.id}');
      if (headers != null) _headers[c.id] = Map<String, String>.from(jsonDecode(headers) as Map);
      final catalog = await store.read('catalog_${c.id}');
      if (catalog is List) {
        catalogs[c.id] = [for (final m in catalog) AIModel.fromJson(Map<String, dynamic>.from(m as Map))];
      }
    }
    final state = await store.read('models');
    if (state is Map) {
      favorites.addAll((state['favorites'] as List? ?? []).cast<String>());
      recents.addAll((state['recents'] as List? ?? []).cast<String>());
      usage.addAll((state['usage'] as Map? ?? {}).map((k, v) => MapEntry('$k', v as int)));
      selectedKey = state['selected'] as String?;
    }
    notifyListeners();
  }

  Future<void> _saveConfigs() => store.write('providers', [for (final c in configs) c.toJson()]);

  Future<void> _saveModelState() => store.write(
      'models', {'favorites': favorites.toList(), 'recents': recents, 'usage': usage, 'selected': selectedKey});

  ProviderConfig? config(String? id) => configs.where((c) => c.id == id).firstOrNull;
  bool hasKey(String id) => (_keys[id] ?? '').isNotEmpty;
  Map<String, String> headersFor(String id) => _headers[id] ?? const {};

  /// A provider can be used for chatting once it has a key. Custom endpoints
  /// may be keyless (local servers).
  bool ready(ProviderConfig c) => c.enabled && (hasKey(c.id) || c.custom);

  /// The OpenRouter catalog is public, so it can be browsed before adding a key.
  bool canFetch(ProviderConfig c) => c.enabled && (ready(c) || c.id == 'openrouter');

  List<AIModel> get models => [
        for (final c in configs)
          if (c.enabled) ...?catalogs[c.id],
      ];

  AIModel? model(String? key) {
    if (key == null || !key.contains('::')) return null;
    final provider = key.substring(0, key.indexOf('::'));
    final found = catalogs[provider]?.where((m) => m.key == key).firstOrNull;
    if (found != null) return found;
    if (config(provider) == null) return null;
    final id = key.substring(provider.length + 2);
    return AIModel(id: id, name: id, providerId: provider);
  }

  AIModel? get selected => model(selectedKey);

  void select(String key) {
    selectedKey = key;
    recents
      ..remove(key)
      ..insert(0, key);
    if (recents.length > 20) recents.removeLast();
    notifyListeners();
    _saveModelState();
  }

  void countUse(String key) {
    usage[key] = (usage[key] ?? 0) + 1;
    _saveModelState();
  }

  void toggleFavorite(String key) {
    favorites.contains(key) ? favorites.remove(key) : favorites.add(key);
    notifyListeners();
    _saveModelState();
  }

  AIProvider create(String providerId) {
    final c = config(providerId)!;
    return createProvider(c, _keys[providerId] ?? '', customHeaders: headersFor(providerId));
  }

  /// Refreshes one catalog. The cached copy is kept when the request fails.
  Future<void> refresh(String id) async {
    final c = config(id);
    if (c == null || !canFetch(c) || !refreshing.add(id)) return;
    notifyListeners();
    try {
      final models = await create(id).fetchModels();
      catalogs[id] = models;
      c
        ..lastError = null
        ..lastFetched = DateTime.now();
      await store.write('catalog_$id', [for (final m in models) m.toJson()]);
    } catch (e) {
      c.lastError = '$e';
    } finally {
      refreshing.remove(id);
      notifyListeners();
      await _saveConfigs();
    }
  }

  Future<void> refreshAll({bool onlyStale = false}) => Future.wait([
        for (final c in configs)
          if (canFetch(c) &&
              (!onlyStale || c.lastFetched == null || DateTime.now().difference(c.lastFetched!) > catalogStaleAfter))
            refresh(c.id),
      ]);

  Future<void> testConnection(String id) async {
    final c = config(id)!;
    try {
      await create(id).testConnection();
      c
        ..verified = true
        ..lastError = null;
      notifyListeners();
      await refresh(id);
    } catch (e) {
      c
        ..verified = false
        ..lastError = '$e';
      notifyListeners();
      await _saveConfigs();
    }
  }

  Future<void> setKey(String id, String key) async {
    config(id)!
      ..verified = false
      ..lastError = null;
    if (key.trim().isEmpty) {
      _keys.remove(id);
      await secrets.delete('key_$id');
    } else {
      _keys[id] = key.trim();
      await secrets.write('key_$id', key.trim());
    }
    notifyListeners();
    await _saveConfigs();
  }

  Future<void> setHeaders(String id, Map<String, String> headers) async {
    _headers[id] = headers;
    await secrets.write('headers_$id', jsonEncode(headers));
    notifyListeners();
  }

  Future<void> update(ProviderConfig c) async {
    notifyListeners();
    await _saveConfigs();
  }

  Future<ProviderConfig> addCustom(String name, String baseUrl, {bool trustLocal = false}) async {
    final c = ProviderConfig(
        id: 'custom_${newId().substring(0, 8)}', name: name, baseUrl: baseUrl, custom: true, trustLocal: trustLocal);
    configs.add(c);
    notifyListeners();
    await _saveConfigs();
    return c;
  }

  Future<void> removeCustom(String id) async {
    configs.removeWhere((c) => c.id == id && c.custom);
    catalogs.remove(id);
    _keys.remove(id);
    _headers.remove(id);
    if (selectedKey?.startsWith('$id::') ?? false) selectedKey = null;
    await secrets.delete('key_$id');
    await secrets.delete('headers_$id');
    await store.delete('catalog_$id');
    notifyListeners();
    await _saveConfigs();
  }

  Future<void> removeAllCredentials() async {
    for (final c in configs) {
      await secrets.delete('key_${c.id}');
      await secrets.delete('headers_${c.id}');
      c.verified = false;
    }
    _keys.clear();
    _headers.clear();
    notifyListeners();
    await _saveConfigs();
  }

  Future<void> clearCatalogs() async {
    catalogs.clear();
    for (final c in configs) {
      c.lastFetched = null;
      await store.delete('catalog_${c.id}');
    }
    notifyListeners();
    await _saveConfigs();
  }
}
