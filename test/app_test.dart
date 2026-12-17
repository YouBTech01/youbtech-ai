import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:youbtech_ai/core/storage/json_store.dart';
import 'package:youbtech_ai/core/storage/secrets.dart';
import 'package:youbtech_ai/features/state/app_providers.dart';
import 'package:youbtech_ai/main.dart';
import 'package:youbtech_ai/models/chat.dart';

Future<ProviderContainer> start(WidgetTester tester, Size size) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = MemoryStore();
  // Providers disabled so startup makes no network requests.
  await store.write('providers', [
    for (final id in ['openrouter'])
      {'id': id, 'name': 'OpenRouter', 'baseUrl': 'https://openrouter.ai/api/v1', 'enabled': false},
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [storeProvider.overrideWithValue(store), secretsProvider.overrideWithValue(MemorySecrets())],
    child: const YouBTechApp(),
  ));
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(YouBTechApp)), listen: false);
}

Finder button(String label) =>
    find.byWidgetPredicate((w) => w is FButton && w.semanticsLabel == label, description: 'button "$label"');

void main() {
  for (final (name, size) in [('phone', const Size(380, 800)), ('desktop', const Size(1400, 900))]) {
    testWidgets('$name: splash, chat, sheets and settings lay out', (tester) async {
      final app = await start(tester, size);
      expect(find.text('How can I help?'), findsOneWidget);

      final chat = app.read(chatProvider);
      chat.current.messages.addAll([
        ChatMessage(role: 'user', content: 'Show me a page'),
        ChatMessage(role: 'assistant', content: '# Title\n\nHere:\n\n```html\n<h1>Hi</h1>\n```\n\n- one\n- two'),
      ]);
      chat.setNotice(null);
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Show me a page'));
      await tester.pumpAndSettle();
      expect(find.text('Regenerate response from this prompt'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.tap(button('Conversation actions'));
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.tap(button('Add attachment'));
      await tester.pumpAndSettle();
      expect(find.text('Photos'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Select a model'));
      await tester.pumpAndSettle();
      expect(find.text('Select AI model'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      if (size.width < 600) {
        await tester.tap(button('Toggle sidebar'));
        await tester.pumpAndSettle();
        expect(find.text('Explore models'), findsOneWidget);
        await tester.tap(button('Collapse sidebar'));
        await tester.pumpAndSettle();
      }

      await tester.tap(button('Edit and run'));
      await tester.pumpAndSettle();
      expect(find.text('Run'), findsOneWidget);
      await tester.tap(button('Close workspace'));
      await tester.pumpAndSettle();

      await tester.tap(button('Settings'));
      await tester.pumpAndSettle();
      for (final section in [
        'Personalization', 'AI Providers', 'Model Preferences', 'Appearance', 'Chat Preferences', 'Voice & Audio',
        'Privacy & Data', 'Storage Management', 'Advanced Settings', 'About',
      ]) {
        await tester.scrollUntilVisible(find.text(section), 120, scrollable: find.byType(Scrollable).first);
        await tester.tap(find.text(section));
        await tester.pumpAndSettle();
        final error = tester.takeException();
        expect(error, isNull, reason: section);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
      }
    });
  }
}
