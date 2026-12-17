import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youbtech_ai/core/storage/json_store.dart';
import 'package:youbtech_ai/core/storage/secrets.dart';
import 'package:youbtech_ai/core/utilities/documents.dart';
import 'package:youbtech_ai/features/image_generation/generated_image.dart';
import 'package:youbtech_ai/features/state/chat_controller.dart';
import 'package:youbtech_ai/features/state/providers_controller.dart';
import 'package:youbtech_ai/features/state/settings_controller.dart';
import 'package:youbtech_ai/models/ai_model.dart';
import 'package:youbtech_ai/models/chat.dart';
import 'package:youbtech_ai/models/provider_config.dart';
import 'package:youbtech_ai/providers/openai_compatible.dart';
import 'package:youbtech_ai/providers/provider_interface.dart';
import 'package:youbtech_ai/providers/registry.dart';

final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10, 1, 2, 3]);
final b64 = base64Encode(png);

ProviderConfig config(String id) => ProviderConfig.builtIns().firstWhere((c) => c.id == id);

/// Records requests and answers each with [respond].
class Server {
  Server(this.respond);
  final http.Response Function(http.BaseRequest) respond;
  final requests = <http.Request>[];
  late final client = MockClient((request) async {
    requests.add(request);
    return respond(request);
  });
  Map<String, dynamic> get body => jsonDecode(requests.last.body) as Map<String, dynamic>;
}

http.Response json(Object value, [int status = 200]) =>
    http.Response(jsonEncode(value), status, headers: {'content-type': 'application/json'});

Attachment picture() => attachmentFromBytes('in.png', png);

Future<List<AIResponseChunk>> generate(String id, Server server,
        {List<Attachment> inputs = const [], String? aspect = '3:2'}) =>
    createProvider(config(id), 'k', client: server.client)
        .generateImages(
            modelId: 'm', prompt: 'A fox', inputs: inputs, aspectRatio: aspect, options: const AIRequestOptions())
        .toList();

void main() {
  group('image requests', () {
    final data = {
      'data': [
        {'b64_json': b64}
      ],
      'usage': {'prompt_tokens': 3, 'completion_tokens': 4, 'cost': 0.02},
    };

    test('OpenRouter uses the images endpoint with an aspect ratio and references', () async {
      final server = Server((_) => json(data));
      final chunk = (await generate('openrouter', server, inputs: [picture()])).single;
      expect(server.requests.single.url.path, '/api/v1/images');
      expect(server.body['aspect_ratio'], '3:2');
      expect((server.body['input_references'] as List).single['image_url']['url'], startsWith('data:image/png;base64,'));
      expect(chunk.images.single.mime, 'image/png');
      expect(chunk.cost, 0.02);
    });

    test('OpenAI sends a pixel size and refuses edits', () async {
      final server = Server((_) => json(data));
      await generate('openai', server);
      expect(server.requests.single.url.path, '/v1/images/generations');
      expect(server.body['size'], '1536x1024');
      expect(server.body.containsKey('aspect_ratio'), isFalse);
      await expectLater(generate('openai', server, inputs: [picture()]), throwsA(anything));
      expect(server.requests.length, 1);
    });

    test('xAI asks for base64 and edits one image', () async {
      final server = Server((_) => json(data));
      await generate('xai', server, aspect: null);
      expect(server.body['response_format'], 'b64_json');
      expect(server.body.containsKey('aspect_ratio'), isFalse);
      await generate('xai', server, inputs: [picture()]);
      expect(server.requests.last.url.path, '/v1/images/edits');
      expect(server.body['image']['url'], startsWith('data:'));
    });

    test('Gemini uses interactions without server-side storage', () async {
      final server = Server((_) => json({
            'status': 'completed',
            'steps': [
              {
                'type': 'model_output',
                'content': [
                  {'type': 'image', 'mime_type': 'image/png', 'data': b64}
                ]
              }
            ],
          }));
      final chunk = (await generate('gemini', server)).single;
      expect(server.requests.single.url.path, endsWith('/interactions'));
      expect(server.body['store'], false);
      expect(server.body['response_format'], {'type': 'image', 'aspect_ratio': '3:2'});
      expect(chunk.images.single.bytes, png);
    });

    test('result links are fetched without credentials and must be HTTPS', () async {
      final server = Server((r) => r.url.host == 'files.example.com'
          ? http.Response.bytes(png, 200)
          : json({
              'data': [
                {'url': 'https://files.example.com/a.png'}
              ]
            }));
      expect((await generate('openrouter', server)).single.images.single.bytes, png);
      expect(server.requests.last.headers.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')));
      await expectLater(downloadImage('http://files.example.com/a.png'), throwsA(anything));
    });

    test('providers without image support say so', () async {
      final server = Server((_) => json(data));
      await expectLater(generate('anthropic', server), throwsA(anything));
      await expectLater(generate('groq', server), throwsA(anything));
      expect(server.requests, isEmpty);
    });

    test('image models are recognised from the catalog, then by name', () {
      AIModel model(String id, [bool? reported]) =>
          AIModel(id: id, name: id, providerId: 'p', supportsImageGeneration: reported);
      expect(model('gpt-image-2').generatesImages, isTrue);
      expect(model('grok-imagine-image-2.0').generatesImages, isTrue);
      expect(model('gemini-nano-banana-2.1').generatesImages, isTrue);
      expect(model('gpt-6').generatesImages, isFalse);
      expect(model('vendor/painter', true).generatesImages, isTrue);
      expect(model('vendor/some-image-reader', false).generatesImages, isFalse);
      expect(model('openrouter/auto', true).generatesImages, isFalse);
      final merged = OpenAICompatibleProvider.withImageModels([
        model('chat')
      ], {
        'data': [
          {'id': 'flux'},
          {'id': 'chat'}
        ]
      }, config('openrouter'));
      expect(merged.map((m) => m.id), ['chat', 'flux']);
      expect(merged.last.generatesImages, isTrue);
      expect(merged.last.pricingStatus, 'unknown');
    });
  });

  group('image chats', () {
    late MemoryStore store;
    late SettingsController settings;
    late ProvidersController providers;

    setUp(() async {
      store = MemoryStore();
      settings = SettingsController(store);
      providers = ProvidersController(store, MemorySecrets());
      await providers.load();
      providers.catalogs['openai'] = const [
        AIModel(id: 'gpt-image-2', name: 'Image', providerId: 'openai'),
        AIModel(id: 'talk', name: 'Talk', providerId: 'openai'),
      ];
      providers.select('openai::gpt-image-2');
    });

    ChatController controller(Server server) => ChatController(store, settings, providers,
        providerFactory: (id) => createProvider(config(id), 'k', client: server.client));

    test('stores the image, and later text requests do not send it back', () async {
      final server = Server((r) => r.url.path.endsWith('/images/generations')
          ? json({
              'data': [
                {'b64_json': b64}
              ]
            })
          : json({
              'choices': [
                {
                  'message': {'content': 'Nice'}
                }
              ]
            }));
      settings.set('streaming', false);
      final chat = controller(server);
      await chat.load();
      await chat.send('A fox');
      final reply = chat.current.messages.last;
      expect(reply.error, isNull);
      expect(reply.attachments.single.generated, isTrue);
      expect(store.data.keys, contains('att_${reply.attachments.single.id}'));
      expect(server.body.keys, unorderedEquals(['model', 'prompt']));

      providers.select('openai::talk');
      await chat.send('Thoughts?');
      expect(jsonEncode(server.body), contains('[Generated an image]'));
      expect(jsonEncode(server.body), isNot(contains(b64)));

      await chat.branch(reply);
      final copy = chat.current.messages.last.attachments.single;
      expect(copy.id, isNot(reply.attachments.single.id));
      expect(copy.generated, isTrue);

      await chat.removeFromMessage(chat.current.messages.last, copy);
      expect(store.data.keys, isNot(contains('att_${copy.id}')));
    });

    test('a server failure is not repeated or sent to a fallback model', () async {
      final server = Server((_) => json({
            'error': {'message': 'Boom'}
          }, 500));
      settings.set('retries', 2.0);
      settings.set('fallbackModel', 'openai::talk');
      final chat = controller(server);
      await chat.load();
      await chat.send('A fox');
      expect(server.requests.length, 1);
      expect(chat.current.messages.last.error, contains('Boom'));
    });

    test('an empty result is reported', () async {
      final chat = controller(Server((_) => json({'data': []})));
      await chat.load();
      await chat.send('A fox');
      expect(chat.current.messages.last.error, contains('no image'));
    });
  });
}
