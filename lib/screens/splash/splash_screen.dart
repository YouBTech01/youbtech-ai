import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../core/routing/routes.dart';
import '../../features/state/app_providers.dart';
import '../../widgets/brand.dart';
import '../../widgets/common.dart';

const appVersion = '0.1.0';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});
  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  String _status = 'Loading your local data…';
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    setState(() {
      _error = null;
      _status = 'Loading your local data…';
    });
    try {
      final minimum = Future<void>.delayed(const Duration(milliseconds: 700));
      await loadLocalData(ref);
      if (mounted) setState(() => _status = 'Ready');
      // Catalogs refresh in the background; an offline provider never blocks startup.
      unawaited(ref.read(providersProvider).refreshAll(onlyStale: true));
      await minimum;
      if (mounted) unawaited(Navigator.pushReplacementNamed(context, Routes.chat));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ColoredBox(
      color: theme.colors.background,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 600),
                curve: Curves.easeOutBack,
                builder: (_, t, child) =>
                    Opacity(opacity: t.clamp(0, 1), child: Transform.scale(scale: .8 + .2 * t, child: child)),
                child: const BrandMark(size: 88),
              ),
              const SizedBox(height: 20),
              Text('You B Tech AI', style: theme.typography.body.xl2.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 28),
              if (_error == null) ...[
                const FCircularProgress(),
                const SizedBox(height: 12),
                Muted(_status),
              ] else ...[
                Muted('Could not load local data.\n$_error', align: TextAlign.center),
                const SizedBox(height: 12),
                SmallButton('Try again', _start),
              ],
              const SizedBox(height: 28),
              const Muted('Version $appVersion'),
            ]),
          ),
        ),
      ),
    );
  }
}
