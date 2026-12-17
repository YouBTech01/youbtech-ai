import 'dart:convert';

import '../core/networking/http_transport.dart';
import '../features/image_generation/generated_image.dart';
import '../models/ai_model.dart';
import '../models/chat.dart';
import 'provider_interface.dart';

class GeminiProvider extends AIProvider {
  GeminiProvider(super.config, super.apiKey, {super.customHeaders, super.client});

  @override
  Map<String, String> get authHeaders => {'x-goog-api-key': apiKey};

  @override
  Future<List<AIModel>> fetchModels() async {
    final models = <AIModel>[];
    String? token;
    do {
      final json = await get('/models', {'pageSize': '1000', 'pageToken': ?token}) as Map<String, dynamic>;
      for (final m in (json['models'] as List? ?? []).whereType<Map>()) {
        final id = (m['name'] as String).replaceFirst('models/', '');
        if (!(m['supportedGenerationMethods'] as List? ?? []).contains('generateContent') &&
            !isImageModelName(id)) {
          continue;
        }
        models.add(AIModel(
          id: id,
          name: m['displayName'] as String? ?? id,
          providerId: providerId,
          contextLength: m['inputTokenLimit'] as int?,
          maxOutputTokens: m['outputTokenLimit'] as int?,
          supportsReasoning: m['thinking'] as bool?,
          lastUpdated: DateTime.now(),
        ));
      }
      token = json['nextPageToken'] as String?;
    } while (token != null);
    return models;
  }

  Map<String, dynamic> buildBody(List<ChatMessage> messages, AIRequestOptions o) => {
        if (o.systemPrompt.isNotEmpty)
          'systemInstruction': {
            'parts': [
              {'text': o.systemPrompt}
            ]
          },
        'contents': [
          for (final m in usable(messages))
            {
              'role': m.isUser ? 'user' : 'model',
              'parts': [
                for (final a in m.attachments)
                  if (a.text != null)
                    {'text': attachmentAsText(a)}
                  else if (a.bytes != null && a.kind != AttachmentKind.other)
                    {
                      'inlineData': {'mimeType': a.mime, 'data': base64Encode(a.bytes!)}
                    }
                  else
                    unsupportedAttachment(a, config.name),
                if (m.content.isNotEmpty) {'text': m.content},
              ],
            },
        ],
        'generationConfig': {
          'temperature': ?o.temperature,
          'maxOutputTokens': ?o.maxTokens,
        },
        ...o.extra,
      };

  @override
  Stream<AIResponseChunk> sendMessage({
    required String modelId,
    required List<ChatMessage> messages,
    required AIRequestOptions options,
  }) async* {
    final stream = options.stream && config.streaming;
    final uri = url('/models/$modelId:${stream ? 'streamGenerateContent' : 'generateContent'}',
        stream ? {'alt': 'sse'} : null);
    await for (final e in post(uri, buildBody(messages, options), options, stream: stream)) {
      yield parseEvent(e);
    }
  }

  /// Images use the Interactions API. `store: false` asks Google not to keep
  /// the exchange for later retrieval.
  Map<String, dynamic> buildImageBody(String modelId, String prompt, List<Attachment> inputs, String? aspect) => {
        'model': modelId,
        'input': [
          {'type': 'text', 'text': prompt},
          for (final a in inputs) {'type': 'image', 'mime_type': a.mime, 'data': base64Encode(a.bytes!)},
        ],
        'response_format': {'type': 'image', 'aspect_ratio': ?aspect},
        'store': false,
      };

  @override
  Stream<AIResponseChunk> generateImages({
    required String modelId,
    required String prompt,
    required List<Attachment> inputs,
    String? aspectRatio,
    required AIRequestOptions options,
  }) async* {
    final (text, images) = imagePrompt(prompt, inputs, config.name);
    final request = AIRequestOptions(
      requestTimeout: options.requestTimeout,
      streamTimeout: options.streamTimeout,
      headers: {'Api-Revision': '2026-05-20', ...options.headers},
    );
    final body = {...buildImageBody(modelId, text, images, aspectRatio), ...options.extra};
    await for (final e in post(url('/interactions'), body, request, stream: false)) {
      yield parseInteraction(e);
    }
  }

  static AIResponseChunk parseInteraction(Map<String, dynamic> e) {
    if (e['error'] != null) throw ApiException(errorMessage(jsonEncode(e)), status: 400);
    final blocks = [
      for (final step in (e['steps'] as List? ?? []).whereType<Map>())
        if (step['type'] == 'model_output') ...(step['content'] as List? ?? []).whereType<Map>(),
    ];
    AIImage image(Map b) => decodeImage(b['data'] as String, b['mime_type'] as String?);
    var images = [
      for (final b in blocks)
        if (b['type'] == 'image' && b['data'] is String) image(b),
    ];
    final last = e['output_image'];
    if (images.isEmpty && last is Map && last['data'] is String) images = [image(last)];
    final status = e['status'] as String?;
    if (images.isEmpty && status != null && status != 'completed') {
      throw ApiException('Gemini did not finish the image ($status).', status: 400);
    }
    return AIResponseChunk(
      images: images,
      text: blocks.where((b) => b['type'] == 'text').map((b) => b['text'] as String? ?? '').join(),
    );
  }

  static AIResponseChunk parseEvent(Map<String, dynamic> e) {
    final block = (e['promptFeedback'] as Map?)?['blockReason'];
    if (block != null) throw ApiException('Gemini blocked this prompt ($block).', status: 400);
    final candidates = e['candidates'] as List?;
    final c = candidates == null || candidates.isEmpty ? null : candidates.first as Map;
    final parts = ((c?['content'] as Map?)?['parts'] as List? ?? []).whereType<Map>();
    final usage = e['usageMetadata'] as Map?;
    return AIResponseChunk(
      text: parts.where((p) => p['thought'] != true).map((p) => p['text'] as String? ?? '').join(),
      reasoning: parts.where((p) => p['thought'] == true).map((p) => p['text'] as String? ?? '').join(),
      promptTokens: usage?['promptTokenCount'] as int?,
      completionTokens: usage?['candidatesTokenCount'] as int?,
      finishReason: c?['finishReason'] as String?,
    );
  }
}
