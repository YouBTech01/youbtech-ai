import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../core/storage/json_store.dart';
import '../../core/storage/secrets.dart';
import '../voice/voice_service.dart';
import 'chat_controller.dart';
import 'providers_controller.dart';
import 'settings_controller.dart';
import 'workspace_controller.dart';

/// Overridden in main() once the platform store is open.
final storeProvider = Provider<JsonStore>((ref) => throw UnimplementedError());
final secretsProvider = Provider<Secrets>((ref) => const SecureSecrets());

final settingsProvider = ChangeNotifierProvider((ref) => SettingsController(ref.watch(storeProvider)));

final providersProvider =
    ChangeNotifierProvider((ref) => ProvidersController(ref.watch(storeProvider), ref.watch(secretsProvider)));

final voiceProvider = ChangeNotifierProvider((ref) => VoiceService(ref.read(settingsProvider)));

final chatProvider = ChangeNotifierProvider((ref) {
  final chat = ChatController(ref.watch(storeProvider), ref.read(settingsProvider), ref.read(providersProvider));
  chat.onReplyDone = (reply) {
    if (ref.read(settingsProvider).flag('ttsAuto')) ref.read(voiceProvider).speak(reply.id, reply.content);
  };
  var shown = '';
  chat.addListener(() {
    if (chat.current.id == shown) return;
    shown = chat.current.id;
    if (ref.read(settingsProvider).flag('stopOnSwitch')) ref.read(voiceProvider).stopSpeaking();
  });
  return chat;
});

final workspaceProvider = ChangeNotifierProvider((ref) => WorkspaceController(ref.watch(storeProvider)));

/// Loads everything held on this device.
Future<void> loadLocalData(WidgetRef ref) async {
  await ref.read(settingsProvider).load();
  await ref.read(providersProvider).load();
  await ref.read(chatProvider).load();
  await ref.read(workspaceProvider).load();
}
