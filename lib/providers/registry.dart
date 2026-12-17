import 'package:http/http.dart' as http;

import '../models/provider_config.dart';
import 'anthropic.dart';
import 'gemini.dart';
import 'openai_compatible.dart';
import 'provider_interface.dart';

AIProvider createProvider(
  ProviderConfig config,
  String apiKey, {
  Map<String, String> customHeaders = const {},
  http.Client? client,
}) =>
    switch (config.style) {
      ApiStyle.anthropic => AnthropicProvider(config, apiKey, customHeaders: customHeaders, client: client),
      ApiStyle.gemini => GeminiProvider(config, apiKey, customHeaders: customHeaders, client: client),
      ApiStyle.openai ||
      ApiStyle.cohere =>
        OpenAICompatibleProvider(config, apiKey, customHeaders: customHeaders, client: client),
    };
