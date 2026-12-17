import 'package:flutter/foundation.dart';

import '../../core/storage/json_store.dart';
import '../../models/memory.dart';

/// Default value of every preference. The type of the default is the type of
/// the setting.
const settingDefaults = <String, Object>{
  // appearance
  'themeMode': 'System',
  'accent': 0, // 0 = black and white
  'accent2': 0,
  'customBg': 0,
  'customSurface': 0,
  'customText': 0,
  'customBorder': 0,
  'userBubble': 0,
  'assistantStyle': 'Plain',
  'radius': 16.0,
  'spacing': 14.0,
  'chatWidth': 780.0,
  'avatars': true,
  'timestamps': false,
  'modelLabel': true,
  'separators': false,
  'fontFamily': 'Inter',
  'fontScale': 1.0,
  'lineHeight': 1.5,
  'headingScale': 1.0,
  'codeFont': 'monospace',
  'codeSize': 13.0,
  'fontWeight': 'Regular',
  'compact': false,
  'sidebarWidth': 284.0,
  'sidebarRight': false,
  'composerLines': 6.0,
  'messageAlign': 'Split',
  'splitView': true,
  'animations': true,
  'animMessage': true,
  'animTyping': true,
  'animSidebar': true,
  'animSheets': true,
  'animPages': true,
  'animSpeed': 1.0,
  'reduceMotion': false,
  // chat
  'autoTitle': true,
  'autoSave': true,
  'temporaryDefault': false,
  'autoScroll': true,
  'preserveScroll': true,
  'imageShape': 'Auto',
  'showTokens': false,
  'showCost': false,
  'enterToSend': true,
  'rememberDraft': true,
  'voiceInput': true,
  'attachmentPreviews': true,
  'compressImages': true,
  'customTemperature': false,
  'temperature': 0.7,
  'maxTokens': 0.0, // 0 = provider default
  'streaming': true,
  'markdown': true,
  'highlight': true,
  'showMeta': false,
  // model & requests
  'defaultModel': '',
  'defaultProvider': 'openrouter',
  'fallbackModel': '',
  'systemPrompt': '',
  'contextBudget': 24000.0,
  'requestTimeout': 60.0,
  'streamTimeout': 90.0,
  'retries': 1.0,
  'retryRateLimit': true,
  'orSort': 'Default',
  'orAllowFallbacks': true,
  'orDenyData': false,
  'orAttribution': false,
  'extraParams': '',
  // personalisation
  'aiRole': '',
  'aboutUser': '',
  'responseStyle': '',
  'length': 'Default',
  'depth': 'Default',
  'tone': 'Default',
  'responseLanguage': '',
  'withExamples': false,
  'includeCode': false,
  'concise': false,
  'codingLanguages': '',
  'designPreferences': '',
  'memoryEnabled': true,
  'memoryUse': true,
  'memorySuggest': true,
  'memoryAsk': true,
  'memoryBudget': 1500.0,
  // voice
  'ttsVoice': '',
  'ttsRate': 0.5,
  'ttsAuto': false,
  'audioLanguage': '',
  'stopOnSwitch': true,
};

class SettingsController extends ChangeNotifier {
  SettingsController(this.store);
  final JsonStore store;

  final Map<String, Object> _values = {};
  final Map<String, String> profile = {};
  final List<Memory> memories = [];
  bool loaded = false;

  Future<void> load() async {
    final saved = await store.read('settings');
    _values.clear();
    if (saved is Map) {
      for (final e in saved.entries) {
        final def = settingDefaults[e.key];
        if (def == null) continue;
        final v = e.value;
        if (def is double && v is num) {
          _values['${e.key}'] = v.toDouble();
        } else if (v.runtimeType == def.runtimeType) {
          _values['${e.key}'] = v as Object;
        }
      }
    }
    final p = await store.read('profile');
    profile
      ..clear()
      ..addAll(p is Map ? p.map((k, v) => MapEntry('$k', '$v')) : {});
    final m = await store.read('memories');
    memories
      ..clear()
      ..addAll([for (final x in (m is List ? m : const [])) Memory.fromJson(Map<String, dynamic>.from(x as Map))]);
    loaded = true;
    notifyListeners();
  }

  T _get<T>(String key) => (_values[key] ?? settingDefaults[key]!) as T;
  bool flag(String key) => _get<bool>(key);
  double num_(String key) => _get<double>(key);
  int integer(String key) => _get<int>(key);
  String str(String key) => _get<String>(key);

  void set(String key, Object value) {
    assert(settingDefaults.containsKey(key), 'unknown setting $key');
    _values[key] = value;
    notifyListeners();
    store.write('settings', _values);
  }

  void reset(Iterable<String> keys) {
    keys.forEach(_values.remove);
    notifyListeners();
    store.write('settings', _values);
  }

  /// Whether motion is allowed for one animation category.
  bool animate(String category) => flag('animations') && !flag('reduceMotion') && flag(category);

  Duration motion(String category, [int millis = 220]) =>
      animate(category) ? Duration(milliseconds: (millis / num_('animSpeed')).round()) : Duration.zero;

  void setProfile(String key, String value) {
    value.trim().isEmpty ? profile.remove(key) : profile[key] = value;
    notifyListeners();
    store.write('profile', profile);
  }

  void clearProfile() {
    profile.clear();
    notifyListeners();
    store.write('profile', profile);
  }

  Future<void> _saveMemories() {
    notifyListeners();
    return store.write('memories', [for (final m in memories) m.toJson()]);
  }

  void addMemory(String text, {bool always = false}) {
    if (text.trim().isEmpty) return;
    memories.insert(0, Memory(text: text.trim(), always: always));
    _saveMemories();
  }

  void updateMemory(Memory m) => _saveMemories();

  void deleteMemory(Memory m) {
    memories.remove(m);
    _saveMemories();
  }

  void clearMemories() {
    memories.clear();
    _saveMemories();
  }

  int importMemories(Object? json) {
    final list = json is Map ? json['memories'] : json;
    if (list is! List) throw const FormatException('No memories found in this file.');
    final known = {for (final m in memories) m.text};
    var added = 0;
    for (final x in list) {
      final text = x is String ? x : (x is Map ? x['text'] : null);
      if (text is String && text.trim().isNotEmpty && known.add(text.trim())) {
        memories.add(Memory(text: text.trim()));
        added++;
      }
    }
    _saveMemories();
    return added;
  }
}
