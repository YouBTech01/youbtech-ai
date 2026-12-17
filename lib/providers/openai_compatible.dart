import 'dart:convert';

import '../core/networking/http_transport.dart';
import '../features/image_generation/generated_image.dart';
import '../models/ai_model.dart';
import '../models/chat.dart';
import '../models/provider_config.dart';
import 'provider_interface.dart';

/// OpenAI, OpenRouter, Groq, DeepSeek, Mistral, xAI, Cohere (compatibility
/// API) and user-defined OpenAI-compatible endpoints.
class OpenAICompatibleProvider extends AIProvider {
  OpenAICompatibleProvider(super.config, super.apiKey, {super.customHeaders, super.client});

  bool get isOpenRouter => providerId == 'openrouter';

  @override
  Map<String, String> get authHeaders => {if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey'};

  @override
  Future<List<AIModel>> fetchModels() async {
    if (config.style == ApiStyle.cohere) {
      final json = await getJson(Uri.parse('https://api.cohere.com/v1/models?page_size=1000&endpoint=chat'), authHeaders,
          client: client);
      return parseCohereModels(json as Map<String, dynamic>, providerId);
    }
    final models = parseModels(await get(config.modelsPath), config);
    // Image models are listed separately by these providers.
    final extra = isOpenRouter ? '/images/models' : (providerId == 'xai' ? '/image-generation-models' : null);
    if (extra == null) return models;
    try {
      return withImageModels(models, await get(extra), config);
    } catch (_) {
      return models; // The chat catalog is still usable without it.
    }
  }

  static List<AIModel> withImageModels(List<AIModel> models, Object? json, ProviderConfig config) {
    final known = {for (final m in models) m.id};
    return [
      ...models,
      for (final m in parseModels(json, config))
        if (!known.contains(m.id)) AIModel.fromJson(m.toJson()..['image'] = true),
    ];
  }

  Map<String, dynamic> buildImageBody(
      String modelId, String prompt, List<Attachment> inputs, String? aspect, AIRequestOptions o) {
    Map<String, dynamic> reference(Attachment a) => {
          'type': 'image_url',
          'image_url': {'url': 'data:${a.mime};base64,${base64Encode(a.bytes!)}'},
        };
    return {
      'model': modelId,
      'prompt': prompt,
      if (isOpenRouter || providerId == 'xai') 'aspect_ratio': ?aspect else 'size': ?pixelSizeFor(aspect),
      if (providerId == 'xai') 'response_format': 'b64_json',
      if (isOpenRouter && inputs.isNotEmpty) 'input_references': [for (final a in inputs) reference(a)],
      if (providerId == 'xai' && inputs.isNotEmpty)
        'image': {'type': 'image_url', 'url': 'data:${inputs.first.mime};base64,${base64Encode(inputs.first.bytes!)}'},
      ...o.extra,
    };
  }

  @override
  Stream<AIResponseChunk> generateImages({
    required String modelId,
    required String prompt,
    required List<Attachment> inputs,
    String? aspectRatio,
    required AIRequestOptions options,
  }) async* {
    if (!(isOpenRouter || providerId == 'openai' || providerId == 'xai' || config.custom)) {
      yield* super.generateImages(modelId: modelId, prompt: prompt, inputs: inputs, options: options);
      return;
    }
    final (text, images) = imagePrompt(prompt, inputs, config.name);
    if (images.isNotEmpty && !isOpenRouter && providerId != 'xai') {
      throw ApiException('Editing an attached image is not supported for ${config.name} yet. '
          'Remove it, or pick an OpenRouter, Gemini or xAI image model.', status: 400);
    }
    if (images.length > 1 && providerId == 'xai') {
      throw ApiException('Attach only one image to edit with ${config.name}.', status: 400);
    }
    final path = isOpenRouter ? '/images' : (images.isEmpty ? '/images/generations' : '/images/edits');
    final body = buildImageBody(modelId, text, images, aspectRatio, options);
    await for (final event in post(url(path), body, options, stream: false)) {
      if (event['error'] != null) throw ApiException(errorMessage(jsonEncode(event)), status: 400);
      final results = <AIImage>[];
      for (final item in (event['data'] as List? ?? []).whereType<Map>()) {
        final mime = (item['media_type'] ?? item['mime_type']) as String?;
        if (item['b64_json'] is String) {
          results.add(decodeImage(item['b64_json'] as String, mime));
        } else if (item['url'] is String) {
          results.add(await downloadImage(item['url'] as String, mime: mime, client: client, abort: aborted));
        }
      }
      final usage = event['usage'] as Map?;
      yield AIResponseChunk(
        images: results,
        promptTokens: ((usage?['prompt_tokens'] ?? usage?['input_tokens']) as num?)?.toInt(),
        completionTokens: ((usage?['completion_tokens'] ?? usage?['output_tokens']) as num?)?.toInt(),
        cost: (usage?['cost'] as num?)?.toDouble(),
      );
    }
  }

  @override
  Future<bool> testConnection() async {
    // The OpenRouter catalog is public, so check the key itself.
    if (isOpenRouter) {
      await get('/key');
      return true;
    }
    return super.testConnection();
  }

  Object content(ChatMessage m) {
    if (m.attachments.isEmpty) return m.content;
    final parts = <Map<String, dynamic>>[];
    final rich = isOpenRouter || providerId == 'openai';
    for (final a in m.attachments) {
      if (a.text != null) {
        parts.add({'type': 'text', 'text': attachmentAsText(a)});
      } else if (a.bytes == null) {
        unsupportedAttachment(a, config.name);
      } else if (a.kind == AttachmentKind.image) {
        parts.add({
          'type': 'image_url',
          'image_url': {'url': 'data:${a.mime};base64,${base64Encode(a.bytes!)}'},
        });
      } else if (a.kind == AttachmentKind.pdf && rich) {
        parts.add({
          'type': 'file',
          'file': {'filename': a.name, 'file_data': 'data:application/pdf;base64,${base64Encode(a.bytes!)}'},
        });
      } else if (a.kind == AttachmentKind.audio &&
          rich &&
          RegExp(r'\.(wav|mp3)$', caseSensitive: false).hasMatch(a.name)) {
        parts.add({
          'type': 'input_audio',
          'input_audio': {'data': base64Encode(a.bytes!), 'format': a.name.toLowerCase().split('.').last},
        });
      } else {
        unsupportedAttachment(a, config.name);
      }
    }
    if (m.content.isNotEmpty) parts.add({'type': 'text', 'text': m.content});
    return parts;
  }

  Map<String, dynamic> buildBody(String modelId, List<ChatMessage> messages, AIRequestOptions o, bool stream) => {
        'model': modelId,
        'messages': [
          if (o.systemPrompt.isNotEmpty) {'role': 'system', 'content': o.systemPrompt},
          for (final m in usable(messages)) {'role': m.role, 'content': m.isUser ? content(m) : m.content},
        ],
        'stream': stream,
        'temperature': ?o.temperature,
        if (o.maxTokens != null) (providerId == 'openai' ? 'max_completion_tokens' : 'max_tokens'): o.maxTokens,
        if (stream && const {'openai', 'openrouter', 'groq', 'deepseek', 'xai'}.contains(providerId))
          'stream_options': {'include_usage': true},
        if (isOpenRouter) 'usage': {'include': true},
        ...o.extra,
      };

  @override
  Stream<AIResponseChunk> sendMessage({
    required String modelId,
    required List<ChatMessage> messages,
    required AIRequestOptions options,
  }) async* {
    final stream = options.stream && config.streaming;
    final events = post(url(config.chatPath), buildBody(modelId, messages, options, stream), options, stream: stream);
    await for (final event in events) {
      if (event['error'] != null) throw ApiException(errorMessage(jsonEncode(event)), status: 400);
      final chunk = parseChunk(event);
      if (chunk != null) yield chunk;
    }
  }

  static AIResponseChunk? parseChunk(Map<String, dynamic> event) {
    final choices = event['choices'] as List?;
    final choice = choices == null || choices.isEmpty ? null : choices.first as Map;
    final delta = (choice?['delta'] ?? choice?['message']) as Map?;
    final usage = event['usage'] as Map?;
    var text = '';
    final content = delta?['content'];
    if (content is String) text = content;
    if (content is List) {
      text = content.whereType<Map>().map((p) => p['text'] is String ? p['text'] as String : '').join();
    }
    final reasoning = delta?['reasoning_content'] ?? delta?['reasoning'];
    if (choice == null && usage == null) return null;
    return AIResponseChunk(
      text: text,
      reasoning: reasoning is String ? reasoning : '',
      promptTokens: (usage?['prompt_tokens'] as num?)?.toInt(),
      completionTokens: (usage?['completion_tokens'] as num?)?.toInt(),
      cost: (usage?['cost'] as num?)?.toDouble(),
      finishReason: choice?['finish_reason'] as String?,
    );
  }

  static double? _perMillion(Object? perToken) {
    final v = double.tryParse('$perToken');
    return v == null || v < 0 ? null : v * 1e6;
  }

  static List<AIModel> parseModels(Object? json, ProviderConfig config) {
    final list = json is List ? json : (json as Map)['data'] ?? json['models'];
    if (list is! List) throw ApiException('Unrecognised model list format.', status: 400);
    final now = DateTime.now();
    return [
      for (final raw in list.whereType<Map>())
        if (raw['id'] != null) _model(Map<String, dynamic>.from(raw), config, now),
    ];
  }

  static AIModel _model(Map<String, dynamic> m, ProviderConfig config, DateTime now) {
    final pricing = m['pricing'] is Map ? m['pricing'] as Map : null;
    var input = _perMillion(pricing?['prompt']);
    var output = _perMillion(pricing?['completion']);
    if (config.custom) {
      input = config.inputPrice ?? input;
      output = config.outputPrice ?? output;
    }
    // Only an explicit zero price counts as free; missing data stays unknown.
    final status = input == null || output == null ? 'unknown' : (input == 0 && output == 0 ? 'free' : 'paid');
    final arch = m['architecture'] is Map ? m['architecture'] as Map : null;
    final inputs = arch?['input_modalities'] as List?;
    final outputs = arch?['output_modalities'] as List?;
    final params = m['supported_parameters'] as List?;
    final caps = m['capabilities'] is Map ? m['capabilities'] as Map : null; // Mistral
    final top = m['top_provider'] is Map ? m['top_provider'] as Map : null;
    int? asInt(Object? v) => v is num ? v.toInt() : null;
    return AIModel(
      id: m['id'] as String,
      name: (m['name'] ?? m['display_name'] ?? m['id']) as String,
      providerId: config.id,
      inputPrice: input,
      outputPrice: output,
      pricingStatus: status,
      contextLength: asInt(m['context_length'] ?? m['context_window'] ?? m['max_context_length']),
      maxOutputTokens: asInt(top?['max_completion_tokens'] ?? m['max_completion_tokens']),
      supportsVision: inputs?.contains('image') ?? caps?['vision'] as bool?,
      supportsAudio: inputs?.contains('audio'),
      supportsVideo: inputs?.contains('video'),
      supportsImageGeneration: outputs?.contains('image'),
      supportsTools: params?.contains('tools') ?? caps?['function_calling'] as bool?,
      supportsReasoning: params?.contains('reasoning') ?? caps?['reasoning'] as bool?,
      created: asInt(m['created']),
      lastUpdated: now,
    );
  }

  static List<AIModel> parseCohereModels(Map<String, dynamic> json, String providerId) => [
        for (final m in (json['models'] as List).whereType<Map>())
          AIModel(
            id: m['name'] as String,
            name: m['name'] as String,
            providerId: providerId,
            contextLength: (m['context_length'] as num?)?.toInt(),
            supportsVision: m['supports_vision'] as bool?,
            lastUpdated: DateTime.now(),
          ),
      ];
}
