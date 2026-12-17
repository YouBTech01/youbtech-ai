import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;

import '../models/ai_model.dart';
import '../models/chat.dart';
import 'provider_interface.dart';

class AnthropicProvider extends AIProvider {
  AnthropicProvider(super.config, super.apiKey, {super.customHeaders, super.client});

  @override
  Map<String, String> get authHeaders => {
        'x-api-key': apiKey,
        'anthropic-version': '2023-06-01',
        if (kIsWeb) 'anthropic-dangerous-direct-browser-access': 'true',
      };

  @override
  Future<List<AIModel>> fetchModels() async {
    final models = <AIModel>[];
    String? after;
    do {
      final json = await get('/models', {'limit': '1000', 'after_id': ?after}) as Map<String, dynamic>;
      for (final m in (json['data'] as List).whereType<Map>()) {
        final caps = m['capabilities'] as Map?;
        bool? cap(String k) => (caps?[k] as Map?)?['supported'] as bool?;
        final created = DateTime.tryParse(m['created_at'] as String? ?? '');
        models.add(AIModel(
          id: m['id'] as String,
          name: m['display_name'] as String? ?? m['id'] as String,
          providerId: providerId,
          contextLength: (m['max_input_tokens'] as num?)?.toInt(),
          maxOutputTokens: (m['max_tokens'] as num?)?.toInt(),
          supportsVision: cap('image_input'),
          supportsReasoning: cap('thinking'),
          created: created == null ? null : created.millisecondsSinceEpoch ~/ 1000,
          lastUpdated: DateTime.now(),
        ));
      }
      after = json['has_more'] == true ? json['last_id'] as String? : null;
    } while (after != null);
    return models;
  }

  List<Map<String, dynamic>> _content(ChatMessage m) => [
        for (final a in m.attachments)
          if (a.text != null)
            {'type': 'text', 'text': attachmentAsText(a)}
          else if (a.bytes != null && (a.kind == AttachmentKind.image || a.kind == AttachmentKind.pdf))
            {
              'type': a.kind == AttachmentKind.image ? 'image' : 'document',
              'source': {'type': 'base64', 'media_type': a.mime, 'data': base64Encode(a.bytes!)},
            }
          else
            unsupportedAttachment(a, config.name),
        if (m.content.isNotEmpty) {'type': 'text', 'text': m.content},
      ];

  Map<String, dynamic> buildBody(String modelId, List<ChatMessage> messages, AIRequestOptions o, bool stream) => {
        'model': modelId,
        'max_tokens': o.maxTokens ?? 8192,
        if (o.systemPrompt.isNotEmpty) 'system': o.systemPrompt,
        'messages': [
          for (final m in usable(messages)) {'role': m.role, 'content': _content(m)},
        ],
        'stream': stream,
        if (o.temperature != null) 'temperature': o.temperature!.clamp(0, 1),
        ...o.extra,
      };

  @override
  Stream<AIResponseChunk> sendMessage({
    required String modelId,
    required List<ChatMessage> messages,
    required AIRequestOptions options,
  }) async* {
    final stream = options.stream && config.streaming;
    final events = post(url('/messages'), buildBody(modelId, messages, options, stream), options, stream: stream);
    await for (final e in events) {
      final chunk = parseEvent(e);
      if (chunk != null) yield chunk;
    }
  }

  static AIResponseChunk? parseEvent(Map<String, dynamic> e) {
    int? input(Map? u) => u == null || u['input_tokens'] == null
        ? null
        : (u['input_tokens'] as int) +
            (u['cache_read_input_tokens'] as int? ?? 0) +
            (u['cache_creation_input_tokens'] as int? ?? 0);
    switch (e['type']) {
      case 'message_start':
        return AIResponseChunk(promptTokens: input((e['message'] as Map)['usage'] as Map?));
      case 'content_block_delta':
        final d = e['delta'] as Map;
        return AIResponseChunk(text: d['text'] as String? ?? '', reasoning: d['thinking'] as String? ?? '');
      case 'message_delta':
        return AIResponseChunk(
          completionTokens: (e['usage'] as Map?)?['output_tokens'] as int?,
          finishReason: (e['delta'] as Map?)?['stop_reason'] as String?,
        );
      case 'message': // non-streaming response
        final u = e['usage'] as Map?;
        return AIResponseChunk(
          text: (e['content'] as List).whereType<Map>().map((b) => b['text'] as String? ?? '').join(),
          promptTokens: input(u),
          completionTokens: u?['output_tokens'] as int?,
          finishReason: e['stop_reason'] as String?,
        );
    }
    return null;
  }
}
