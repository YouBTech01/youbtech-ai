import 'dart:async';

import 'package:http/http.dart' as http;

import '../core/networking/http_transport.dart';
import '../features/image_generation/generated_image.dart';
import '../models/ai_model.dart';
import '../models/chat.dart';
import '../models/provider_config.dart';

class AIResponseChunk {
  const AIResponseChunk({
    this.text = '',
    this.reasoning = '',
    this.promptTokens,
    this.completionTokens,
    this.cost,
    this.finishReason,
    this.images = const [],
  });
  final List<AIImage> images;
  final String text;
  final String reasoning;
  final int? promptTokens;
  final int? completionTokens;
  final double? cost;
  final String? finishReason;
}

class AIRequestOptions {
  const AIRequestOptions({
    this.systemPrompt = '',
    this.temperature,
    this.maxTokens,
    this.stream = true,
    this.requestTimeout = const Duration(seconds: 60),
    this.streamTimeout = const Duration(seconds: 90),
    this.extra = const {},
    this.headers = const {},
  });
  final String systemPrompt;

  /// Null leaves the provider default (some models reject the parameter).
  final double? temperature;
  final int? maxTokens;
  final bool stream;
  final Duration requestTimeout;
  final Duration streamTimeout;
  final Map<String, dynamic> extra;
  final Map<String, String> headers;
}

/// One connector per API format. An instance serves a single generation, so
/// cancelling it never affects another request.
abstract class AIProvider {
  AIProvider(this.config, this.apiKey, {this.customHeaders = const {}, this.client});

  final ProviderConfig config;
  final String apiKey;
  final Map<String, String> customHeaders;

  /// Injected by tests.
  final http.Client? client;
  final _abort = Completer<void>();

  String get providerId => config.id;

  Map<String, String> get authHeaders;

  Uri url(String path, [Map<String, String>? query]) {
    final base = config.baseUrl.replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.parse(path.startsWith('http') ? path : '$base$path');
    return query == null ? uri : uri.replace(queryParameters: {...uri.queryParameters, ...query});
  }

  Future<dynamic> get(String path, [Map<String, String>? query]) {
    final uri = url(path, query);
    // Credentials are only ever sent to the configured host.
    if (uri.host != Uri.parse(config.baseUrl).host) {
      throw ApiException('The endpoint must be on the same host as the base URL.', status: 400);
    }
    return getJson(uri, {...authHeaders, ...customHeaders},
        timeout: Duration(seconds: config.timeoutSeconds), client: client);
  }

  Stream<Map<String, dynamic>> post(Uri uri, Object body, AIRequestOptions options, {required bool stream}) {
    if (uri.host != Uri.parse(config.baseUrl).host) {
      throw ApiException('The endpoint must be on the same host as the base URL.', status: 400);
    }
    return postEvents(
      uri,
      headers: {...authHeaders, ...options.headers, ...customHeaders},
      body: body,
      stream: stream,
      abort: _abort.future,
      requestTimeout: options.requestTimeout,
      streamTimeout: options.streamTimeout,
      client: client,
    );
  }

  Future<List<AIModel>> fetchModels();

  Stream<AIResponseChunk> sendMessage({
    required String modelId,
    required List<ChatMessage> messages,
    required AIRequestOptions options,
  });

  /// Creates images from [prompt]. [inputs] are attachments to edit or follow.
  Stream<AIResponseChunk> generateImages({
    required String modelId,
    required String prompt,
    required List<Attachment> inputs,
    String? aspectRatio,
    required AIRequestOptions options,
  }) =>
      Stream.error(ApiException('Image generation is not available for ${config.name} in this app.', status: 400));

  /// Aborts the running request.
  Future<void> get aborted => _abort.future;

  /// Throws [ApiException] with the reason when the credentials do not work.
  Future<bool> testConnection() async {
    await fetchModels();
    return true;
  }

  Future<void> cancelGeneration() async {
    if (!_abort.isCompleted) _abort.complete();
  }
}

/// Text sent for an attachment that has locally extracted content.
String attachmentAsText(Attachment a) =>
    a.kind == AttachmentKind.location ? a.text ?? '' : 'Attached file "${a.name}":\n```\n${a.text}\n```';

Never unsupportedAttachment(Attachment a, String provider) => throw ApiException(
    '$provider cannot read "${a.name}" (${a.kind.name}) through this app. Remove it or pick another provider.',
    status: 400);

/// The prompt of an image request: the message plus any extracted file text.
/// Returns the binary image inputs separately.
(String, List<Attachment>) imagePrompt(String text, List<Attachment> attachments, String provider) {
  final parts = [text];
  final images = <Attachment>[];
  for (final a in attachments) {
    if (a.text != null) {
      parts.add(attachmentAsText(a));
    } else if (a.kind == AttachmentKind.image && a.bytes != null) {
      images.add(a);
    } else {
      unsupportedAttachment(a, provider);
    }
  }
  final prompt = parts.where((p) => p.trim().isNotEmpty).join('\n\n');
  if (prompt.isEmpty) throw ApiException('Describe the image you want.', status: 400);
  return (prompt, images);
}

/// Drops empty turns, such as a failed response.
List<ChatMessage> usable(List<ChatMessage> messages) => [
      for (final m in messages)
        if (m.content.trim().isNotEmpty || m.attachments.isNotEmpty) m,
    ];
