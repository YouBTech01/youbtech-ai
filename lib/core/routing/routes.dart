import 'package:flutter/widgets.dart';

import '../../features/state/settings_controller.dart';
import '../../screens/chat/chat_screen.dart';
import '../../screens/settings/settings_screen.dart';
import '../../screens/splash/splash_screen.dart';

/// The application has exactly three screens.
abstract final class Routes {
  static const splash = '/';
  static const chat = '/chat';
  static const settings = '/settings';
}

Route<void> onGenerateRoute(RouteSettings route, SettingsController settings) {
  final Widget page = switch (route.name) {
    Routes.chat => const ChatScreen(),
    Routes.settings => const SettingsScreen(),
    _ => const SplashScreen(),
  };
  final duration = settings.motion('animPages', 240);
  return PageRouteBuilder<void>(
    settings: route,
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    pageBuilder: (_, _, _) => page,
    transitionsBuilder: (_, animation, _, child) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, .02), end: Offset.zero)
            .animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  );
}
