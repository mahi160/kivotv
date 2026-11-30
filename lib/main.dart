import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/kivo_logo.dart';
import 'core/widgets/update_dialog.dart';
import 'services/app_updater.dart';
import 'services/error_log.dart';
import 'providers/bootstrap_provider.dart';
import 'providers/theme_mode_provider.dart';
import 'core/router/app_router.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  if (kReleaseMode) debugPrint = (String? message, {int? wrapWidth}) {};

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    ErrorLog.instance.record('Flutter error', details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    ErrorLog.instance.record('Uncaught error', error, stack);
    return true;
  };

  // Cap the Flutter image cache so channel logos don't exhaust RAM on
  // low-end Android TV boxes (1 GB RAM) that also buffer video.
  PaintingBinding.instance.imageCache
    ..maximumSize = 150
    ..maximumSizeBytes = 48 << 20; // 48 MB

  runApp(const ProviderScope(child: KivoApp()));
}

// ─────────────────────────────────────────────────────────────────────────────
//  App root
// ─────────────────────────────────────────────────────────────────────────────

class KivoApp extends ConsumerStatefulWidget {
  const KivoApp({super.key});

  @override
  ConsumerState<KivoApp> createState() => _KivoAppState();
}

class _KivoAppState extends ConsumerState<KivoApp> {
  bool _updateCheckStarted = false;

  @override
  Widget build(BuildContext context) {
    final bootstrap = ref.watch(bootstrapProvider);

    if (!_updateCheckStarted && bootstrap is AsyncData) {
      _updateCheckStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkForUpdate());
    }

    // Map the TV remote SELECT / OK key to ActivateIntent at the app root.
    // This makes every Material button respond to the remote select key
    // without custom onKeyEvent handlers in individual widgets.
    // Fixed cinematic palette (no Material You / dynamic colour) so the brand
    // look is identical on every device. Theme mode is a persisted user choice.
    final themeMode = ref.watch(themeModeProvider);

    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
      },
      child: MaterialApp.router(
        routerConfig: appRouter,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        builder: (context, child) {
          // TV UIs are pre-sized for 10-foot viewing; accessibility text scale
          // should not apply or it will overflow fixed-height cards and rows.
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(
              textScaler: mq.textScaler.clamp(
                minScaleFactor: 1.0,
                maxScaleFactor: 1.0,
              ),
            ),
            child: bootstrap.when(
              data: (_) => child!,
              error: (err, _) => _BootstrapError(error: err),
              loading: () => const _SplashScreen(),
            ),
          );
        },
      ),
    );
  }

  Future<void> _checkForUpdate() async {
    try {
      final release = await AppUpdater.check();
      final context = appRouter.routerDelegate.navigatorKey.currentContext;
      if (release == null || context == null || !context.mounted) return;
      await showUpdateDialog(context, release);
    } catch (e) {
      // Offline or GitHub unreachable — try again next launch.
      debugPrint('kivo update check failed: $e');
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Splash screen
// ─────────────────────────────────────────────────────────────────────────────

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primary(isDark);
    return Scaffold(
      backgroundColor: isDark
          ? AppColors.darkBackground
          : AppColors.lightBackground,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const KivoLogo(size: 100),
            const SizedBox(height: 28),
            Text('Kivo', style: Theme.of(context).textTheme.displayLarge),
            const SizedBox(height: 8),
            Text(
              'Live TV launcher',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 48),
            SizedBox(
              width: 280,
              child: LinearProgressIndicator(
                backgroundColor: accent.withValues(alpha: 0.20),
                valueColor: AlwaysStoppedAnimation<Color>(accent),
                minHeight: 4,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Starting up…',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Bootstrap error screen
// ─────────────────────────────────────────────────────────────────────────────

class _BootstrapError extends StatelessWidget {
  const _BootstrapError({required this.error});
  final Object error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.darkBackground,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 64,
                color: AppColors.error,
              ),
              const SizedBox(height: 24),
              Text(
                'Failed to start Kivo',
                style: Theme.of(
                  context,
                ).textTheme.headlineMedium?.copyWith(color: Colors.white),
              ),
              const SizedBox(height: 12),
              Text(
                'Database could not be initialised.\n$error',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.darkOnSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
