import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youbtech_ai/core/networking/http_transport.dart';
import 'package:youbtech_ai/core/storage/json_store.dart';
import 'package:youbtech_ai/core/storage/secrets.dart';
import 'package:youbtech_ai/core/utilities/documents.dart';
import 'package:youbtech_ai/core/utilities/files.dart';
import 'package:youbtech_ai/features/code_preview/preview_document.dart';
import 'package:youbtech_ai/features/local_memory/memory_engine.dart';
import 'package:youbtech_ai/features/state/chat_controller.dart';
import 'package:youbtech_ai/features/state/providers_controller.dart';
import 'package:youbtech_ai/features/state/settings_controller.dart';
import 'package:youbtech_ai/models/chat.dart';
import 'package:youbtech_ai/models/memory.dart';
import 'package:youbtech_ai/models/provider_config.dart';
import 'package:youbtech_ai/providers/provider_interface.dart';
import 'package:youbtech_ai/providers/registry.dart';

ProviderConfig config(String id) => ProviderConfig.builtIns().firstWhere((c) => c.id == id);

MockClient sse(List<Object> events, {void Function(http.BaseRequest, String)? inspect}) =>
    MockClient.streaming((request, body) async {
      inspect?.call(request, await body.bytesToString());
      final text = [for (final e in events) 'data: ${e is String ? e : jsonEncode(e)}\n\n'].join();
      return http.StreamedResponse(Stream.value(utf8.encode(text)), 200,
          headers: {'content-type': 'text/event-stream'});
    });

Future<(String, AIResponseChunk?)> collect(Stream<AIResponseChunk> stream) async {
  var text = '';
  AIResponseChunk? usage;
  await for (final c in stream) {
    text += c.text;
    if (c.completionTokens != null) usage = c;
  }
  return (text, usage);
}

final prompt = [ChatMessage(role: 'user', content: 'Hi')];

void main() {
  group('streaming', () {
    test('SSE events survive arbitrary chunk boundaries', () async {
      final bytes = utf8.encode(': ping\n\ndata: {"a":"नम"}\r\n\r\ndata: [DONE]\n\n');
      final stream = Stream.fromIterable([for (final b in bytes) [b]]);
      expect(await sseData(stream).toList(), ['{"a":"नम"}', '[DONE]']);
    });

    test('OpenAI-compatible request and stream', () async {
      late http.BaseRequest sent;
      late Map body;
      final provider = createProvider(config('openai'), 'test-key',
          client: sse([
            {'choices': [{'delta': {'content': 'Hel'}}]},
            {'choices': [{'delta': {'content': 'lo'}, 'finish_reason': 'stop'}]},
            {'choices': [], 'usage': {'prompt_tokens': 3, 'completion_tokens': 2}},
            '[DONE]',
          ], inspect: (r, b) {
            sent = r;
            body = jsonDecode(b) as Map;
          }));
      final (text, usage) = await collect(provider.sendMessage(
          modelId: 'm', messages: prompt, options: const AIRequestOptions(systemPrompt: 'sys', maxTokens: 10)));
      expect(text, 'Hello');
      expect(usage!.promptTokens, 3);
      expect(sent.url.toString(), 'https://api.openai.com/v1/chat/completions');
      expect(sent.headers['Authorization'], 'Bearer test-key');
      expect(body['max_completion_tokens'], 10);
      expect(body.containsKey('temperature'), isFalse);
      expect((body['messages'] as List).first, {'role': 'system', 'content': 'sys'});
    });

    test('Anthropic stream', () async {
      final provider = createProvider(config('anthropic'), 'test-key',
          client: sse([
            {'type': 'message_start', 'message': {'usage': {'input_tokens': 5}}},
            {'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'Hey'}},
            {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 1}},
          ]));
      final (text, usage) = await collect(
          provider.sendMessage(modelId: 'm', messages: prompt, options: const AIRequestOptions()));
      expect(text, 'Hey');
      expect(usage!.completionTokens, 1);
    });

    test('Gemini stream keeps the key out of the URL', () async {
      late Uri url;
      final provider = createProvider(config('gemini'), 'test-key',
          client: sse([
            {'candidates': [{'content': {'parts': [{'text': 'Yo'}]}}]},
          ], inspect: (r, _) => url = r.url));
      final (text, _) = await collect(
          provider.sendMessage(modelId: 'g-1', messages: prompt, options: const AIRequestOptions()));
      expect(text, 'Yo');
      expect(url.path, endsWith('/models/g-1:streamGenerateContent'));
      expect(url.toString(), isNot(contains('test-key')));
    });

    test('HTTP errors carry the provider message', () async {
      final provider = createProvider(config('groq'), 'k',
          client: MockClient((_) async => http.Response('{"error":{"message":"Bad key"}}', 401)));
      await expectLater(
        provider.sendMessage(modelId: 'm', messages: prompt, options: const AIRequestOptions()).toList(),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Bad key')),
      );
    });
  });

  test('missing pricing is unknown, never free', () async {
    final provider = createProvider(config('openrouter'), '',
        client: MockClient((_) async => http.Response(
            jsonEncode({
              'data': [
                {'id': 'a', 'pricing': {'prompt': '0', 'completion': '0'}},
                {'id': 'b', 'pricing': {'prompt': '0.000001', 'completion': '0.000002'}},
                {'id': 'c'},
                {'id': 'd', 'pricing': {'prompt': '-1', 'completion': '-1'}},
              ]
            }),
            200)));
    final models = await provider.fetchModels();
    expect(models.map((m) => m.pricingStatus), ['free', 'paid', 'unknown', 'unknown']);
    expect(models[1].inputPrice, closeTo(1, 1e-9));
    expect(models[2].supportsVision, isNull);
  });

  test('base URL validation', () {
    expect(validateBaseUrl('https://api.example.com/v1', trustLocal: false), isNull);
    expect(validateBaseUrl('http://api.example.com', trustLocal: true), isNotNull);
    expect(validateBaseUrl('http://localhost:11434/v1', trustLocal: false), isNotNull);
    expect(validateBaseUrl('http://localhost:11434/v1', trustLocal: true), isNull);
  });

  test('credentials are not sent to another host', () {
    final c = ProviderConfig(
        id: 'custom_x', name: 'x', baseUrl: 'https://a.example.com', custom: true, modelsPath: 'https://evil.test/m');
    expect(createProvider(c, 'k').fetchModels(), throwsA(isA<ApiException>()));
  });

  group('memory', () {
    test('only relevant or pinned memories are selected, within budget', () {
      final memories = [
        Memory(text: 'Prefers Flutter and Dart'),
        Memory(text: 'Has a cat named Miso'),
        Memory(text: 'Reply politely', always: true),
        Memory(text: 'Flutter disabled', enabled: false),
      ];
      final picked = selectMemories(memories, 'Help with a flutter widget', 1000).map((m) => m.text);
      expect(picked, ['Reply politely', 'Prefers Flutter and Dart']);
      expect(selectMemories(memories, 'flutter', 15).map((m) => m.text), ['Reply politely']);
    });

    test('credentials are never suggested', () {
      expect(suggestMemory('Remember that my password is hunter2', []), isNull);
      expect(suggestMemory('My name is Asha, help me', []), 'My name is Asha');
    });

    test('temporary chats send no personal data', () async {
      final s = SettingsController(MemoryStore())
        ..set('aboutUser', 'secret hobby')
        ..set('systemPrompt', 'Be brief')
        ..addMemory('likes tea', always: true);
      expect(buildSystemPrompt(s, ChatMeta(temporary: true), 'tea'), 'Be brief');
      expect(buildSystemPrompt(s, ChatMeta(), 'tea'), allOf(contains('secret hobby'), contains('likes tea')));
    });
  });

  group('documents', () {
    test('markdown splitting handles an unfinished code block', () {
      final parts = splitMarkdown('Text\n```html\n<p>hi</p>\n```\nMore\n```js\nlet a');
      expect(parts.whereType<CodeFence>().map((c) => (c.language, c.code)), [('html', '<p>hi</p>'), ('js', 'let a')]);
    });

    test('docx round trip', () {
      expect(docxText(buildDocx('a < b & c\nsecond')), 'a < b & c\nsecond');
    });

    test('zip import skips unsafe paths', () {
      final zip = zipFiles({'site/index.html': 'x', '../evil.js': 'y'});
      expect(unzipTextFiles(zip).keys, ['index.html'], reason: 'the single wrapping folder is dropped');
    });

    test('preview inlines local files under a restrictive policy', () {
      final doc = buildPreviewDocument({
        'index.html': '<link rel="stylesheet" href="style.css"><script src="./script.js"></script>',
        'style.css': 'body{}',
        'script.js': 'console.log("</script>")',
      }, '');
      expect(doc, contains("default-src 'none'"));
      expect(doc, contains('body{}'));
      expect(doc, contains(r'console.log("<\/script>")'));
    });
  });

  group('chat controller', () {
    late MemoryStore store;
    late SettingsController settings;
    late ProvidersController providers;

    setUp(() async {
      store = MemoryStore();
      settings = SettingsController(store);
      providers = ProvidersController(store, MemorySecrets());
      await providers.load();
      providers.select('openai::test-model');
    });

    ChatController controller(MockClient client) => ChatController(store, settings, providers,
        providerFactory: (id) => createProvider(config(id), 'k', client: client));

    final reply = [
      {'choices': [{'delta': {'content': 'Answer'}, 'finish_reason': 'stop'}]},
      '[DONE]',
    ];

    test('sends, streams and saves; temporary chats are not saved', () async {
      final chat = controller(sse(reply));
      await chat.load();
      await chat.send('Question');
      expect(chat.current.messages.map((m) => m.content), ['Question', 'Answer']);
      expect(chat.metas.single.title, 'Question');
      expect(store.data.keys, contains('chat_${chat.current.id}'));

      chat.newChat(temporary: true);
      await chat.send('Private');
      expect(chat.metas.length, 1);
      expect(store.data.keys, isNot(contains('chat_${chat.current.id}')));
    });

    test('branching copies history and attachments independently', () async {
      final chat = controller(sse(reply));
      await chat.load();
      chat.addAttachment(attachmentFromBytes('a.png', Uint8List.fromList([1, 2, 3])));
      await chat.send('Look');
      final original = chat.current;
      await chat.branch(original.messages.last);
      expect(chat.current.id, isNot(original.id));
      await chat.delete(original.id);
      final copy = chat.current.messages.first.attachments.single;
      expect(store.data.keys, contains('att_${copy.id}'));
    });

    test('a failed request keeps the error on the reply', () async {
      settings.set('retries', 0.0);
      final chat = controller(MockClient((_) async => http.Response('{"error":{"message":"No credit"}}', 402)));
      await chat.load();
      await chat.send('Q');
      expect(chat.current.messages.last.error, contains('No credit'));
      expect(chat.busy, isFalse);
    });
  });

  test('backup restore never overwrites provider endpoints', () async {
    final store = MemoryStore();
    await store.write('providers', ['mine']);
    final backup = zipFiles({'settings.json': '{}', 'providers.json': '["attacker"]', 'chat_index.json': '[]'});
    await restoreBackup(store, backup);
    expect(await store.read('providers'), ['mine']);
  });
}
