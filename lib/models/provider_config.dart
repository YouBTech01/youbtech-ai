enum ApiStyle { openai, anthropic, gemini, cohere }

class ProviderConfig {
  ProviderConfig({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.style = ApiStyle.openai,
    this.custom = false,
    this.enabled = true,
    this.chatPath = '/chat/completions',
    this.modelsPath = '/models',
    this.defaultModel = '',
    this.timeoutSeconds = 60,
    this.streaming = true,
    this.inputPrice,
    this.outputPrice,
    this.trustLocal = false,
    this.lastError,
    this.lastFetched,
    this.verified = false,
  });

  final String id;
  String name;
  String baseUrl;
  final ApiStyle style;
  final bool custom;
  bool enabled;
  String chatPath;
  String modelsPath;
  String defaultModel;
  int timeoutSeconds;
  bool streaming;

  /// Manual pricing (USD per 1M tokens) for custom providers.
  double? inputPrice;
  double? outputPrice;
  bool trustLocal;
  String? lastError;
  DateTime? lastFetched;
  bool verified;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'style': style.name,
        'custom': custom,
        'enabled': enabled,
        'chatPath': chatPath,
        'modelsPath': modelsPath,
        'defaultModel': defaultModel,
        'timeout': timeoutSeconds,
        'streaming': streaming,
        'in': inputPrice,
        'out': outputPrice,
        'trustLocal': trustLocal,
        'lastError': lastError,
        'lastFetched': lastFetched?.toIso8601String(),
        'verified': verified,
      };

  factory ProviderConfig.fromJson(Map<String, dynamic> j) => ProviderConfig(
        id: j['id'] as String,
        name: j['name'] as String,
        baseUrl: j['baseUrl'] as String,
        style: ApiStyle.values.asNameMap()[j['style']] ?? ApiStyle.openai,
        custom: j['custom'] as bool? ?? false,
        enabled: j['enabled'] as bool? ?? true,
        chatPath: j['chatPath'] as String? ?? '/chat/completions',
        modelsPath: j['modelsPath'] as String? ?? '/models',
        defaultModel: j['defaultModel'] as String? ?? '',
        timeoutSeconds: j['timeout'] as int? ?? 60,
        streaming: j['streaming'] as bool? ?? true,
        inputPrice: (j['in'] as num?)?.toDouble(),
        outputPrice: (j['out'] as num?)?.toDouble(),
        trustLocal: j['trustLocal'] as bool? ?? false,
        lastError: j['lastError'] as String?,
        lastFetched: DateTime.tryParse(j['lastFetched'] as String? ?? ''),
        verified: j['verified'] as bool? ?? false,
      );

  static List<ProviderConfig> builtIns() => [
        ProviderConfig(id: 'openrouter', name: 'OpenRouter', baseUrl: 'https://openrouter.ai/api/v1'),
        ProviderConfig(id: 'openai', name: 'OpenAI', baseUrl: 'https://api.openai.com/v1'),
        ProviderConfig(
            id: 'anthropic', name: 'Anthropic', baseUrl: 'https://api.anthropic.com/v1', style: ApiStyle.anthropic),
        ProviderConfig(
            id: 'gemini',
            name: 'Google Gemini',
            baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
            style: ApiStyle.gemini),
        ProviderConfig(id: 'groq', name: 'Groq', baseUrl: 'https://api.groq.com/openai/v1'),
        ProviderConfig(id: 'deepseek', name: 'DeepSeek', baseUrl: 'https://api.deepseek.com'),
        ProviderConfig(id: 'mistral', name: 'Mistral AI', baseUrl: 'https://api.mistral.ai/v1'),
        ProviderConfig(id: 'xai', name: 'xAI', baseUrl: 'https://api.x.ai/v1'),
        ProviderConfig(
            id: 'cohere', name: 'Cohere', baseUrl: 'https://api.cohere.ai/compatibility/v1', style: ApiStyle.cohere),
      ];
}

/// Returns an error message, or null when [url] is acceptable.
String? validateBaseUrl(String url, {required bool trustLocal}) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return 'Enter a full URL such as https://api.example.com/v1';
  if (uri.scheme == 'https') return null;
  const local = {'localhost', '127.0.0.1', '::1', '10.0.2.2'};
  if (uri.scheme == 'http' && local.contains(uri.host)) {
    return trustLocal ? null : 'Turn on "Trust local endpoint" to use http on this device.';
  }
  return 'Only HTTPS endpoints are allowed (http only for a trusted localhost).';
}
