bool isImageModelName(String id) => RegExp(
        r'gpt-image|chatgpt-image|dall-e|imagine-image|nano-banana|(gemini|grok)[\w.-]*-image',
        caseSensitive: false)
    .hasMatch(id);

/// A model as listed by a provider. Capability fields are `null` when the
/// provider's catalog does not say.
class AIModel {
  const AIModel({
    required this.id,
    required this.name,
    required this.providerId,
    this.inputPrice,
    this.outputPrice,
    this.contextLength,
    this.maxOutputTokens,
    this.supportsVision,
    this.supportsAudio,
    this.supportsVideo,
    this.supportsImageGeneration,
    this.supportsTools,
    this.supportsReasoning,
    this.pricingStatus = 'unknown',
    this.created,
    this.lastUpdated,
  });

  final String id;
  final String name;
  final String providerId;

  /// USD per one million tokens.
  final double? inputPrice;
  final double? outputPrice;
  final int? contextLength;
  final int? maxOutputTokens;
  final bool? supportsVision;
  final bool? supportsAudio;
  final bool? supportsVideo;
  final bool? supportsImageGeneration;
  final bool? supportsTools;
  final bool? supportsReasoning;

  /// `free`, `paid` or `unknown`.
  final String pricingStatus;
  final int? created;
  final DateTime? lastUpdated;

  String get key => '$providerId::$id';
  bool get longContext => (contextLength ?? 0) >= 128000;
  /// Whether requests go to the image API: as reported by the catalog, or by
  /// name when the catalog is silent. OpenRouter's routers also list image
  /// output but are chat models.
  bool get generatesImages =>
      !id.startsWith('openrouter/') && (supportsImageGeneration ?? isImageModelName(id));

  bool get namedForCoding => RegExp(r'code|coder|codestral|devstral', caseSensitive: false).hasMatch(id);

  double? costFor(int promptTokens, int completionTokens) => inputPrice == null || outputPrice == null
      ? null
      : (promptTokens * inputPrice! + completionTokens * outputPrice!) / 1e6;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'providerId': providerId,
        'in': inputPrice,
        'out': outputPrice,
        'ctx': contextLength,
        'max': maxOutputTokens,
        'vision': supportsVision,
        'audio': supportsAudio,
        'video': supportsVideo,
        'image': supportsImageGeneration,
        'tools': supportsTools,
        'reasoning': supportsReasoning,
        'pricing': pricingStatus,
        'created': created,
        'updated': lastUpdated?.toIso8601String(),
      };

  factory AIModel.fromJson(Map<String, dynamic> j) => AIModel(
        id: j['id'] as String,
        name: j['name'] as String? ?? j['id'] as String,
        providerId: j['providerId'] as String,
        inputPrice: (j['in'] as num?)?.toDouble(),
        outputPrice: (j['out'] as num?)?.toDouble(),
        contextLength: (j['ctx'] as num?)?.toInt(),
        maxOutputTokens: (j['max'] as num?)?.toInt(),
        supportsVision: j['vision'] as bool?,
        supportsAudio: j['audio'] as bool?,
        supportsVideo: j['video'] as bool?,
        supportsImageGeneration: j['image'] as bool?,
        supportsTools: j['tools'] as bool?,
        supportsReasoning: j['reasoning'] as bool?,
        pricingStatus: j['pricing'] as String? ?? 'unknown',
        created: (j['created'] as num?)?.toInt(),
        lastUpdated: DateTime.tryParse(j['updated'] as String? ?? ''),
      );
}
