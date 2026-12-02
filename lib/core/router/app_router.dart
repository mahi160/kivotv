import 'package:go_router/go_router.dart';

import '../../models/channel.dart';
import '../../features/home/home_screen.dart';
import '../../features/player/player_screen.dart';
import '../../features/search/search_screen.dart';
import '../../features/settings/settings_screen.dart';

abstract final class AppRoutes {
  static const home = '/';
  static const search = '/search';
  static const player = '/player';
  static const settings = '/settings';
}

class PlaybackRequest {
  const PlaybackRequest(this.channel, {this.favouriteUrls});

  final Channel channel;
  final List<String>? favouriteUrls;
}

final appRouter = GoRouter(
  initialLocation: AppRoutes.home,
  routes: [
    GoRoute(path: AppRoutes.home, builder: (_, _) => const HomeScreen()),
    GoRoute(path: AppRoutes.search, builder: (_, _) => const SearchScreen()),
    GoRoute(
      path: AppRoutes.settings,
      builder: (_, _) => const SettingsScreen(),
    ),
    GoRoute(
      path: AppRoutes.player,
      builder: (_, state) {
        final request = state.extra;
        if (request is! PlaybackRequest) return const HomeScreen();
        return PlayerScreen(
          channel: request.channel,
          favouriteUrls: request.favouriteUrls,
        );
      },
    ),
  ],
);

/// The current top-level route path, or null if the router isn't ready yet
/// (shouldn't happen post-bootstrap, but callers guard anyway).
String? get currentRoutePath {
  try {
    return appRouter.routerDelegate.currentConfiguration.uri.path;
  } catch (_) {
    return null;
  }
}
