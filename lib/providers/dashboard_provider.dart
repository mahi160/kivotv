import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/channel.dart';
import '../models/playlist.dart';
import 'notifier_stream.dart';
import 'repository_provider.dart';

final _recentVersionStream = StreamProvider.autoDispose<int>(
  (ref) =>
      valueNotifierStream(ref, ref.watch(repositoryProvider).recentVersion),
);
final _playlistsVersionStream = StreamProvider.autoDispose<int>(
  (ref) =>
      valueNotifierStream(ref, ref.watch(repositoryProvider).playlistsVersion),
);

final recentProvider = FutureProvider.autoDispose<List<Channel>>((ref) async {
  ref.watch(_recentVersionStream);
  return ref.watch(repositoryProvider).recentlyWatched();
});

final playlistsProvider = FutureProvider.autoDispose<List<Playlist>>((
  ref,
) async {
  ref.watch(_playlistsVersionStream);
  return ref.watch(repositoryProvider).playlists();
});
