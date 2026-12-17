import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../state/settings_controller.dart';

class VoiceService extends ChangeNotifier {
  VoiceService(this.settings);
  final SettingsController settings;

  FlutterTts? _tts;
  final _speech = SpeechToText();
  String? speakingId;
  bool listening = false;

  FlutterTts get tts => _tts ??= FlutterTts()
    ..setCompletionHandler(_done)
    ..setCancelHandler(_done)
    ..setErrorHandler((_) => _done());

  void _done() {
    speakingId = null;
    notifyListeners();
  }

  Future<List<Map<String, String>>> voices() async {
    final raw = await tts.getVoices;
    return [
      for (final v in (raw as List? ?? const []))
        {'name': '${(v as Map)['name']}', 'locale': '${v['locale']}'},
    ];
  }

  Future<void> speak(String id, String markdown) async {
    await stopSpeaking();
    final text = markdown
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' Code block. ')
        .replaceAll(RegExp(r'[*_#`>|]'), '');
    final language = settings.str('audioLanguage').trim();
    if (language.isNotEmpty) await tts.setLanguage(language);
    final voice = settings.str('ttsVoice');
    if (voice.contains('|')) {
      final parts = voice.split('|');
      await tts.setVoice({'name': parts[0], 'locale': parts[1]});
    }
    await tts.setSpeechRate(settings.num_('ttsRate'));
    speakingId = id;
    notifyListeners();
    await tts.speak(text);
  }

  Future<void> stopSpeaking() async {
    if (speakingId == null) return;
    speakingId = null;
    notifyListeners();
    await tts.stop();
  }

  /// Returns an error message when dictation cannot start.
  Future<String?> startListening(void Function(String text) onText) async {
    final ok = await _speech.initialize(
      onStatus: (status) {
        if (status == 'done' || status == 'notListening') {
          listening = false;
          notifyListeners();
        }
      },
      onError: (_) {
        listening = false;
        notifyListeners();
      },
    );
    if (!ok) return 'Speech recognition is unavailable or microphone permission was denied.';
    final language = settings.str('audioLanguage').trim();
    listening = true;
    notifyListeners();
    await _speech.listen(
      onResult: (r) => onText(r.recognizedWords),
      listenOptions: SpeechListenOptions(localeId: language.isEmpty ? null : language),
    );
    return null;
  }

  Future<void> stopListening() async {
    listening = false;
    notifyListeners();
    await _speech.stop();
  }
}
