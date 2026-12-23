import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/channel.dart';
import 'notifier_stream.dart';
import 'repository_provider.dart';
import 'sort_provider.dart';

final catalogVersionProvider = StreamProvider.autoDispose<int>(
  (ref) =>
      valueNotifierStream(ref, ref.watch(repositoryProvider).groupsVersion),
);

final channelLineupProvider =
    AsyncNotifierProvider.autoDispose<ChannelLineupNotifier, ChannelLineup>(
      ChannelLineupNotifier.new,
    );

class ChannelLineup {
  ChannelLineup(List<Channel> channels)
    : all = List.unmodifiable(channels),
      _byUrl = {for (final channel in channels) channel.url: channel},
      _numbers = {
        for (final (i, channel) in channels.indexed) channel.url: i + 1,
      };

  final List<Channel> all;
  final Map<String, Channel> _byUrl;
  final Map<String, int> _numbers;

  Channel? operator [](String url) => _byUrl[url];

  /// The channel's one number: its 1-based position in [all].
  int? numberOf(String url) => _numbers[url];

  List<Channel> inOrder(List<String>? urls) =>
      urls == null ? all : [for (final url in urls) ?_byUrl[url]];
}

class ChannelLineupNotifier extends AsyncNotifier<ChannelLineup> {
  @override
  Future<ChannelLineup> build() async {
    final repository = ref.watch(repositoryProvider);
    ref.watch(
      catalogVersionProvider.select(
        (event) => event.value ?? repository.groupsVersion.value,
      ),
    );
    final channels = await repository.channels(
      limit: null,
      sortAlpha: ref.watch(sortAlphaProvider),
    );
    return ChannelLineup(channels);
  }

  Future<Channel> toggleFavorite(Channel channel) async {
    final current = state.value?[channel.url] ?? channel;
    final updated = current.copyWith(isFavorite: !current.isFavorite);
    await ref.read(repositoryProvider).setFavorite(current, updated.isFavorite);
    if (!ref.mounted) return updated;
    final lineup = state.value;
    if (state.isLoading || lineup == null) {
      // Supersede a read that could have captured the old flag before the write.
      ref.invalidateSelf();
    } else if (lineup[current.url] case final latest?) {
      state = AsyncData(
        ChannelLineup([
          for (final item in lineup.all)
            if (item.url == current.url)
              latest.copyWith(isFavorite: updated.isFavorite)
            else
              item,
        ]),
      );
    }
    return updated;
  }
}
