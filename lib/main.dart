import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Material, MaterialType;

import 'core/routing/routes.dart';
import 'core/storage/json_store.dart';
import 'core/theme/app_theme.dart';
import 'features/state/app_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await JsonStore.open();
  runApp(ProviderScope(overrides: [storeProvider.overrideWithValue(store)], child: const YouBTechApp()));
}

class YouBTechApp extends ConsumerWidget {
  const YouBTechApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final platform = MediaQuery.maybePlatformBrightnessOf(context) ??
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final theme = buildTheme(settings, platform);
    return MaterialApp(
      title: 'You B Tech AI',
      debugShowCheckedModeBanner: false,
      localizationsDelegates: FLocalizations.localizationsDelegates,
      supportedLocales: FLocalizations.supportedLocales,
      theme: theme.toApproximateMaterialTheme(),
      onGenerateRoute: (route) => onGenerateRoute(route, settings),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(media.textScaler.scale(1) * settings.num_('fontScale')),
            disableAnimations: media.disableAnimations || settings.flag('reduceMotion'),
          ),
          child: FTheme(
            data: theme,
            child: Material(
              type: MaterialType.transparency,
              child: FToaster(child: FTooltipGroup(child: child!)),
            ),
          ),
        );
      },
    );
  }
}
