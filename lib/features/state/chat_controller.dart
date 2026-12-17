import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../core/networking/http_transport.dart';
import '../../core/storage/json_store.dart';
import '../../models/ai_model.dart';
import '../../models/chat.dart';
import '../../providers/provider_interface.dart';
import '../image_generation/generated_image.dart';
import '../local_memory/memory_engine.dart';
import 'providers_controller.dart';
import 'settings_controller.dart';

/// Prompt presets offered under "AI Tools".
const aiTools = <(String, String)>[
  ('Summarize', 'Summarize what the user sends as short bullet points.'),
  ('Translate', 'Translate what the user sends. Ask for the target language if it is unclear.'),
  ('Proofread', 'Correct grammar and clarity in the user\'s text and list the notable changes.'),
  ('Explain code', 'Explain the code the user sends, then point out bugs and risks.'),
  ('Brainstorm', 'Brainstorm varied, concrete ideas for the user\'s topic and challenge weak assumptions.'),
  ('Web page builder', 'Build what the user describes as index.html, style.css and script.js code blocks.'),
];

class ChatController extends ChangeNotifier {
  ChatController(this.store, this.settings, this.providers, {this.providerFactory});

  final JsonStore store;
  final SettingsController settings;
  final ProvidersController providers;

  /// Replaced in tests.
  final AIProvider Function(String providerId)? providerFactory;

  final List<ChatMeta> metas = [];
  final List<String> folders = [];
  final Map<String, Chat> _cache = {};
  late Chat current = Chat(meta: ChatMeta());

  final List<Attachment> pending = [];
  String? memorySuggestion;
  String? notice;
  (String, String)? tool;

  void setTool((String, String)? value) {
    tool = value;
    notifyListeners();
  }

  String? generatingChatId;
  String? generatingMessageId;
  AIProvider? _active;
  bool _stopRequested = false;
  Completer<void>? _stopSignal;
  Timer? _paint;

  /// Called when a reply finishes, for automatic playback.
  void Function(ChatMessage reply)? onReplyDone;

  bool get busy => generatingChatId != null;
  bool get generatingHere => generatingChatId == current.id;

  Future<void> load() async {
    final index = await store.read('chat_index');
    metas
      ..clear()
      ..addAll([for (final x in (index is List ? index : const [])) ChatMeta.fromJson(Map<String, dynamic>.from(x as Map))]);
    final f = await store.read('folders');
    folders
      ..clear()
      ..addAll(f is List ? f.cast<String>() : const []);
    _cache.clear();
    pending.clear();
    current = _blank(temporary: settings.flag('temporaryDefault'));
    notifyListeners();
  }

  Chat _blank({bool temporary = false}) => Chat(meta: ChatMeta(temporary: temporary));

  bool isSaved(String id) => metas.any((m) => m.id == id);
  bool _shouldPersist(Chat c) => !c.meta.temporary && (settings.flag('autoSave') || isSaved(c.id));

  Future<void> _saveIndex() => store.write('chat_index', [for (final m in metas) m.toJson()]);

  Future<void> persist(Chat chat, {bool force = false}) async {
    if (chat.meta.temporary || (!force && !_shouldPersist(chat))) return;
    if (!isSaved(chat.id)) metas.add(chat.meta);
    _cache[chat.id] = chat;
    try {
      for (final m in chat.messages) {
        for (final a in m.attachments) {
          if (a.bytes != null && await store.sizeOf('att_${a.id}') == 0) {
            await store.write('att_${a.id}', {'b64': base64Encode(a.bytes!)});
          }
        }
      }
      await store.write('chat_${chat.id}', [for (final m in chat.messages) m.toJson()]);
      await _saveIndex();
    } catch (e) {
      notice = 'Could not save this chat: $e';
      notifyListeners();
    }
  }

  Future<Chat?> loadChat(String id) async {
    final cached = _cache[id];
    if (cached != null) return cached;
    final meta = metas.where((m) => m.id == id).firstOrNull;
    if (meta == null) return null;
    final raw = await store.read('chat_$id');
    return _cache[id] ??= Chat(meta: meta, messages: [
      for (final x in (raw is List ? raw : const [])) ChatMessage.fromJson(Map<String, dynamic>.from(x as Map)),
    ]);
  }

  Future<void> loadBytes(Attachment a) async {
    if (a.bytes != null || a.text != null) return;
    final raw = await store.read('att_${a.id}');
    if (raw is Map) a.bytes = base64Decode(raw['b64'] as String);
  }

  void _switched() {
    tool = null;
    pending.clear();
    memorySuggestion = null;
    notice = null;
    notifyListeners();
  }

  void newChat({bool? temporary}) {
    current = _blank(temporary: temporary ?? settings.flag('temporaryDefault'));
    final def = settings.str('defaultModel');
    if (def.isNotEmpty) providers.select(def);
    _switched();
  }

  Future<void> open(String id) async {
    if (id == current.id) return;
    final chat = await loadChat(id);
    if (chat == null) return;
    current = chat;
    _switched();
  }

  void setDraft(String text) {
    current.meta.draft = text;
  }

  Future<void> saveDraft() async {
    if (settings.flag('rememberDraft') && isSaved(current.id)) await _saveIndex();
  }

  void addAttachment(Attachment a) {
    pending.add(a);
    notifyListeners();
  }

  void removeAttachment(Attachment a) {
    pending.remove(a);
    notifyListeners();
  }

  void setNotice(String? text) {
    notice = text;
    notifyListeners();
  }

  void resolveSuggestion(bool save) {
    if (save && memorySuggestion != null) settings.addMemory(memorySuggestion!);
    memorySuggestion = null;
    notifyListeners();
  }

  // ---- conversation management -------------------------------------------

  Future<void> updateMeta(ChatMeta meta) async {
    notifyListeners();
    if (isSaved(meta.id)) await _saveIndex();
  }

  Future<void> rename(ChatMeta meta, String title) async {
    if (title.trim().isEmpty) return;
    meta.title = title.trim();
    await updateMeta(meta);
  }

  Future<void> addFolder(String name) async {
    if (name.trim().isEmpty || folders.contains(name.trim())) return;
    folders.add(name.trim());
    notifyListeners();
    await store.write('folders', folders);
  }

  Future<void> removeFolder(String name) async {
    folders.remove(name);
    for (final m in metas.where((m) => m.folder == name)) {
      m.folder = null;
    }
    notifyListeners();
    await store.write('folders', folders);
    await _saveIndex();
  }

  Future<void> _deleteAttachments(Iterable<ChatMessage> messages) async {
    for (final m in messages) {
      for (final a in m.attachments) {
        await store.delete('att_${a.id}');
      }
    }
  }

  Future<void> delete(String id) async {
    if (generatingChatId == id) await stop();
    final chat = id == current.id ? current : await loadChat(id);
    if (chat != null) await _deleteAttachments(chat.messages);
    metas.removeWhere((m) => m.id == id);
    _cache.remove(id);
    await store.delete('chat_$id');
    await _saveIndex();
    if (id == current.id) {
      newChat();
    } else {
      notifyListeners();
    }
  }

  Future<void> deleteAll() async {
    await stop();
    for (final key in await store.keys()) {
      if (key.startsWith('chat_') || key.startsWith('att_')) await store.delete(key);
    }
    metas.clear();
    _cache.clear();
    await _saveIndex();
    newChat();
  }

  Future<void> clearAttachments() async {
    for (final key in await store.keys()) {
      if (key.startsWith('att_')) await store.delete(key);
    }
    for (final chat in _cache.values) {
      for (final m in chat.messages) {
        for (final a in m.attachments) {
          a.bytes = null;
        }
        m.attachments.removeWhere((a) => a.text == null);
      }
    }
    for (final meta in metas) {
      final chat = await loadChat(meta.id);
      if (chat == null) continue;
      for (final m in chat.messages) {
        m.attachments.removeWhere((a) => a.text == null);
      }
      await persist(chat, force: true);
    }
    notifyListeners();
  }

  Future<void> clearCurrent() async {
    if (generatingHere) await stop();
    await _deleteAttachments(current.messages);
    current.messages.clear();
    notifyListeners();
    if (isSaved(current.id)) await persist(current, force: true);
  }

  /// Copies the conversation up to and including [upTo] into a new chat.
  Future<Chat> branch(ChatMessage upTo) async {
    final source = current;
    final end = source.messages.indexOf(upTo) + 1;
    final copies = <ChatMessage>[];
    for (final m in source.messages.take(end)) {
      final copy = ChatMessage.fromJson(m.toJson()..['id'] = newId())..attachments.clear();
      for (final a in m.attachments) {
        await loadBytes(a);
        copy.attachments.add(a.copy());
      }
      copies.add(copy);
    }
    final chat = Chat(
      meta: ChatMeta(
          title: '${source.meta.title} (branch)',
          temporary: source.meta.temporary,
          folder: source.meta.folder,
          excludeFromMemory: source.meta.excludeFromMemory,
          personalizationOff: source.meta.personalizationOff),
      messages: copies,
    );
    current = chat;
    _cache[chat.id] = chat;
    _switched();
    await persist(chat);
    return chat;
  }

  /// Attaches a copy of [a] to the next message, to edit or discuss it.
  Future<bool> attachAgain(Attachment a) async {
    await loadBytes(a);
    if (a.bytes == null && a.text == null) return false;
    addAttachment(a.copy());
    return true;
  }

  Future<void> removeFromMessage(ChatMessage m, Attachment a) async {
    m.attachments.remove(a);
    await store.delete('att_${a.id}');
    notifyListeners();
    await persist(current);
  }

  Future<void> deleteMessage(ChatMessage m) async {
    if (generatingHere) await stop();
    current.messages.remove(m);
    await _deleteAttachments([m]);
    notifyListeners();
    await persist(current);
  }

  Future<void> flag(ChatMessage m, {bool? favorite, bool? reported}) async {
    if (favorite != null) m.favorite = favorite;
    if (reported != null) m.reported = reported;
    notifyListeners();
    await persist(current, force: favorite == true);
  }

  /// Titles first, then message text.
  Future<List<ChatMeta>> search(String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return metas;
    final hits = <ChatMeta>[];
    for (final meta in List.of(metas)) {
      if (meta.title.toLowerCase().contains(q) ||
          ((await loadChat(meta.id))?.messages.any((m) => m.content.toLowerCase().contains(q)) ?? false)) {
        hits.add(meta);
      }
    }
    return hits;
  }

  Future<List<(ChatMeta, ChatMessage)>> collect(bool Function(ChatMessage) test) async {
    final found = <(ChatMeta, ChatMessage)>[];
    for (final meta in List.of(metas)) {
      for (final m in (await loadChat(meta.id))?.messages ?? const <ChatMessage>[]) {
        if (test(m)) found.add((meta, m));
      }
    }
    return found;
  }

  Future<String> exportAllJson() async => const JsonEncoder.withIndent('  ').convert({
        'app': 'youbtech_ai',
        'chats': [
          for (final meta in metas)
            {'meta': meta.toJson(), 'messages': [for (final m in (await loadChat(meta.id))!.messages) m.toJson()]},
        ],
      });

  Future<int> importJson(String text) async {
    final json = jsonDecode(text);
    final list = json is Map ? (json['chats'] ?? (json['meta'] != null ? [json] : null)) : null;
    if (list is! List) throw const FormatException('This is not a chat export.');
    // Parse everything first so a bad file imports nothing.
    final chats = [
      for (final x in list)
        Chat(
          meta: ChatMeta.fromJson(Map<String, dynamic>.from((x as Map)['meta'] as Map)..['id'] = newId()),
          messages: [for (final m in x['messages'] as List) ChatMessage.fromJson(Map<String, dynamic>.from(m as Map))],
        ),
    ];
    for (final chat in chats) {
      // Binary attachments are not part of a JSON chat export.
      for (final m in chat.messages) {
        m.attachments.removeWhere((a) => a.text == null);
      }
      await persist(chat, force: true);
    }
    notifyListeners();
    return chats.length;
  }

  // ---- generation ---------------------------------------------------------

  String? get _modelProblem {
    final model = providers.selected;
    if (model == null) return 'Select a model first (tap the model name at the top).';
    return null;
  }

  /// Returns false when nothing was sent.
  Future<bool> send(String text) async {
    if (busy) {
      setNotice('Wait for the current response to finish, or stop it.');
      return false;
    }
    if (text.trim().isEmpty && pending.isEmpty) return false;
    if (_modelProblem != null) {
      setNotice(_modelProblem);
      return false;
    }
    final chat = current;
    final message = ChatMessage(role: 'user', content: text.trim(), attachments: List.of(pending));
    pending.clear();
    notice = null;
    chat.meta.draft = '';
    if (chat.messages.isEmpty && settings.flag('autoTitle') && chat.meta.title == 'New chat') {
      final source = message.content.isNotEmpty ? message.content : message.attachments.first.name;
      final line = source.split('\n').first;
      chat.meta.title = line.length > 48 ? '${line.substring(0, 48)}…' : line;
    }
    chat.messages.add(message);
    _suggest(chat, message.content);
    await _reply(chat, providers.selectedKey!);
    return true;
  }

  void _suggest(Chat chat, String text) {
    if (chat.meta.temporary || chat.meta.excludeFromMemory || chat.meta.personalizationOff) return;
    if (!settings.flag('memoryEnabled') || !settings.flag('memorySuggest')) return;
    final found = suggestMemory(text, settings.memories);
    if (found == null) return;
    if (settings.flag('memoryAsk')) {
      memorySuggestion = found;
    } else {
      settings.addMemory(found);
      notice = 'Saved to memory: $found';
    }
  }

  /// Drops everything after [prompt] and generates a new answer to it.
  Future<void> regenerateFrom(ChatMessage prompt, {String? modelKey}) async {
    final key = modelKey ?? providers.selectedKey;
    if (busy || key == null) return setNotice(busy ? 'A response is already being generated.' : _modelProblem);
    final chat = current;
    final index = chat.messages.indexOf(prompt);
    if (index < 0) return;
    final dropped = chat.messages.sublist(index + 1);
    chat.messages.removeRange(index + 1, chat.messages.length);
    await _deleteAttachments(dropped);
    await _reply(chat, key);
  }

  Future<void> regenerateReply(ChatMessage reply, {String? modelKey}) async {
    final index = current.messages.indexOf(reply);
    final prompt = current.messages.take(index < 0 ? 0 : index).where((m) => m.isUser).lastOrNull;
    if (prompt != null) await regenerateFrom(prompt, modelKey: modelKey);
  }

  Future<void> editAndResend(ChatMessage prompt, String text) async {
    if (busy) return setNotice('A response is already being generated.');
    prompt.content = text.trim();
    await regenerateFrom(prompt);
  }

  Future<void> resend(ChatMessage prompt) async {
    if (busy) return setNotice('A response is already being generated.');
    for (final a in prompt.attachments) {
      await loadBytes(a);
    }
    pending
      ..clear()
      ..addAll([for (final a in prompt.attachments) a.copy()]);
    await send(prompt.content);
  }

  Future<void> continueReply(ChatMessage reply) async {
    final key = providers.selectedKey;
    if (busy || key == null || current.messages.lastOrNull != reply) return;
    await _generate(current, reply, key, continuing: true);
  }

  Future<void> _reply(Chat chat, String modelKey) async {
    final reply = ChatMessage(role: 'assistant');
    chat.messages.add(reply);
    await _generate(chat, reply, modelKey);
  }

  Map<String, dynamic> _extraParams(AIModel model) {
    final extra = <String, dynamic>{};
    final raw = settings.str('extraParams').trim();
    if (raw.isNotEmpty) {
      final json = jsonDecode(raw);
      if (json is! Map) throw ApiException('Custom model parameters must be a JSON object.', status: 400);
      final forModel = json[model.id];
      extra.addAll(Map<String, dynamic>.from(forModel is Map ? forModel : (json['*'] as Map? ?? {})));
    }
    if (model.providerId == 'openrouter') {
      final routing = <String, dynamic>{
        if (settings.str('orSort') != 'Default') 'sort': settings.str('orSort').toLowerCase(),
        if (!settings.flag('orAllowFallbacks')) 'allow_fallbacks': false,
        if (settings.flag('orDenyData')) 'data_collection': 'deny',
      };
      if (routing.isNotEmpty) extra['provider'] = routing;
    }
    return extra;
  }

  Future<void> _generate(Chat chat, ChatMessage reply, String modelKey, {bool continuing = false}) async {
    generatingChatId = chat.id;
    generatingMessageId = reply.id;
    _stopRequested = false;
    _stopSignal = Completer<void>();
    reply
      ..error = null
      ..finishReason = null;
    chat.meta.updatedAt = DateTime.now();
    notifyListeners();
    await persist(chat);

    var key = modelKey;
    var attempt = 0;
    var usedFallback = false;
    final before = (reply.content.length, reply.attachments.length);
    try {
      while (!_stopRequested) {
        final model = providers.model(key);
        try {
          if (model == null) throw ApiException('That model is no longer available.', status: 400);
          reply
            ..providerId = model.providerId
            ..modelId = model.id;
          await _stream(chat, reply, model, continuing);
          providers.countUse(model.key);
          break;
        } catch (e) {
          if (_stopRequested) break;
          final error = e is ApiException ? e : ApiException('$e', status: 400);
          final untouched = (reply.content.length, reply.attachments.length) == before;
          // An image request that timed out may still have been billed, so only
          // an explicit rate limit is repeated, and never on another model.
          final images = model?.generatesImages ?? false;
          final mayRetry = error.retryable &&
              (!images || error.status == 429) &&
              (error.status != 429 || settings.flag('retryRateLimit'));
          if (untouched && mayRetry && attempt < settings.num_('retries')) {
            attempt++;
            await Future.any([Future<void>.delayed(Duration(seconds: 1 << attempt)), _stopSignal!.future]);
            continue;
          }
          final fallback = settings.str('fallbackModel');
          if (untouched && !images && !usedFallback && fallback.isNotEmpty && fallback != key) {
            usedFallback = true;
            attempt = 0;
            notice = 'Switched to the fallback model after: $error';
            key = fallback;
            continue;
          }
          reply.error = '$error';
          break;
        }
      }
    } finally {
      if (_stopRequested) reply.finishReason = 'stopped';
      _paint?.cancel();
      _paint = null;
      _active = null;
      generatingChatId = null;
      generatingMessageId = null;
      chat.meta.updatedAt = DateTime.now();
      notifyListeners();
      // The chat may have been deleted while the reply was streaming.
      if (chat.id == current.id || isSaved(chat.id)) await persist(chat);
      if (reply.error == null && !_stopRequested && chat.id == current.id) onReplyDone?.call(reply);
    }
  }

  Future<void> _stream(Chat chat, ChatMessage reply, AIModel model, bool continuing) async {
    final config = providers.config(model.providerId)!;
    if (providerFactory == null && !providers.ready(config)) {
      throw ApiException(
          config.enabled
              ? 'Add your ${config.name} API key in Settings → AI Providers.'
              : '${config.name} is disabled in Settings → AI Providers.',
          status: 401);
    }
    if (model.generatesImages) return _generateImages(chat, reply, model);
    final upTo = chat.messages.indexOf(reply);
    final history = chat.messages.sublist(0, continuing ? upTo + 1 : upTo);
    // Replies are never sent back as files; a note stands in for their images.
    for (var i = 0; i < history.length; i++) {
      final m = history[i];
      if (m.isUser || m.attachments.isEmpty) continue;
      history[i] = ChatMessage(role: m.role, content: m.content.isEmpty ? '[Generated an image]' : m.content);
    }
    if (continuing) {
      history.add(ChatMessage(role: 'user', content: 'Continue exactly where you stopped, without repeating anything.'));
    }
    final query = history.where((m) => m.isUser).lastOrNull?.content ?? '';
    final system = [buildSystemPrompt(settings, chat.meta, query), ?tool?.$2].where((s) => s.isNotEmpty).join('\n\n');
    final context = trimContext(history, settings.num_('contextBudget').round(), reservedChars: system.length);
    for (final m in context) {
      for (final a in m.attachments) {
        await loadBytes(a);
      }
    }
    final maxTokens = settings.num_('maxTokens').round();
    final options = AIRequestOptions(
      systemPrompt: system,
      temperature: settings.flag('customTemperature') ? settings.num_('temperature') : null,
      maxTokens: maxTokens > 0 ? maxTokens : null,
      stream: settings.flag('streaming'),
      requestTimeout: Duration(seconds: settings.num_('requestTimeout').round()),
      streamTimeout: Duration(seconds: settings.num_('streamTimeout').round()),
      extra: _extraParams(model),
      headers: model.providerId == 'openrouter' && settings.flag('orAttribution')
          ? const {'X-Title': 'You B Tech AI'}
          : const {},
    );
    if (_stopRequested) return;
    final provider = _active = providerFactory?.call(model.providerId) ?? providers.create(model.providerId);
    int? promptTokens, completionTokens;
    double? cost;
    await for (final chunk in provider.sendMessage(modelId: model.id, messages: context, options: options)) {
      if (_stopRequested) break;
      reply.content += chunk.text;
      reply.reasoning += chunk.reasoning;
      promptTokens = chunk.promptTokens ?? promptTokens;
      completionTokens = chunk.completionTokens ?? completionTokens;
      cost = chunk.cost ?? cost;
      reply.finishReason = chunk.finishReason ?? reply.finishReason;
      // Coalesce repaints so fast streams stay smooth.
      _paint ??= Timer(const Duration(milliseconds: 40), () {
        _paint = null;
        notifyListeners();
      });
    }
    reply
      ..promptTokens = promptTokens
      ..completionTokens = completionTokens
      ..cost = cost ??
          (promptTokens == null || completionTokens == null ? null : model.costFor(promptTokens, completionTokens));
    if (!_stopRequested && reply.content.isEmpty) {
      throw ApiException(
          'The model returned no text${reply.finishReason == null ? '' : ' (${reply.finishReason})'}.',
          status: 400);
    }
  }

  /// Sends only the latest prompt and its attachments: no history, memory or
  /// instructions.
  Future<void> _generateImages(Chat chat, ChatMessage reply, AIModel model) async {
    final prompt = chat.messages.take(chat.messages.indexOf(reply)).where((m) => m.isUser).lastOrNull;
    if (prompt == null) throw ApiException('Describe the image you want.', status: 400);
    for (final a in prompt.attachments) {
      await loadBytes(a);
    }
    final longest = Duration(seconds: max(300, settings.num_('requestTimeout').round()));
    final options = AIRequestOptions(
      requestTimeout: longest,
      streamTimeout: longest,
      extra: _extraParams(model),
      headers: model.providerId == 'openrouter' && settings.flag('orAttribution')
          ? const {'X-Title': 'You B Tech AI'}
          : const {},
    );
    notifyListeners();
    if (_stopRequested) return;
    final provider = _active = providerFactory?.call(model.providerId) ?? providers.create(model.providerId);
    await for (final chunk in provider.generateImages(
      modelId: model.id,
      prompt: prompt.content,
      inputs: prompt.attachments,
      aspectRatio: aspectRatioFor(settings.str('imageShape')),
      options: options,
    )) {
      if (_stopRequested) break;
      reply
        ..content += chunk.text
        ..promptTokens = chunk.promptTokens
        ..completionTokens = chunk.completionTokens
        // Token prices do not describe image output, so only a reported cost is shown.
        ..cost = chunk.cost;
      for (final image in chunk.images) {
        reply.attachments.add(Attachment(
          id: '${Attachment.generatedPrefix}${newId()}',
          name: 'image-${reply.attachments.length + 1}.${image.extension}',
          mime: image.mime,
          size: image.bytes.length,
          kind: image.displayable ? AttachmentKind.image : AttachmentKind.other,
          bytes: image.bytes,
        ));
      }
      notifyListeners();
    }
    if (!_stopRequested && reply.attachments.isEmpty) {
      final said = reply.content.trim();
      throw ApiException(
          said.isEmpty ? 'The model returned no image.' : 'The model returned no image, only the text above.',
          status: 400);
    }
  }

  Future<void> stop() async {
    if (!busy) return;
    _stopRequested = true;
    if (_stopSignal?.isCompleted == false) _stopSignal!.complete();
    await _active?.cancelGeneration();
  }

  @override
  void dispose() {
    _paint?.cancel();
    super.dispose();
  }
}
