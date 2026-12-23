import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/theme/app_spacing.dart';
import 'package:kivo/core/theme/app_theme.dart';
import 'package:kivo/core/widgets/focus_ring.dart';
import 'package:kivo/core/widgets/glass_surface.dart';
import 'package:kivo/features/player/drift_tracker.dart';
import 'package:kivo/features/player/playback_session.dart';
import 'package:kivo/features/player/widgets/player_status_views.dart';
import 'package:kivo/features/player/widgets/channel_list_panel.dart';
import 'package:kivo/features/player/widgets/player_overlay.dart';
import 'package:kivo/models/channel.dart';

import 'support/large_text.dart';

const _channel = Channel(
  id: '1',
  name: 'Evening News',
  url: 'https://tv.example/news',
);

void main() {
  for (final size in [
    const Size(960, 540),
    const Size(1280, 720),
    const Size(800, 450),
  ]) {
    for (final (isPlaying, scale) in [
      (true, 1.0),
      (false, 1.0),
      for (final scale in largeTextScales) (true, scale),
    ]) {
      testWidgets(
        'deck fits and works from the D-pad at $size, playing=$isPlaying, '
        'text $scale',
        (tester) async {
          await tester.runAsync(loadKivoFont);
          useTextScale(tester, scale);
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final drift = DriftTracker();
          final playFocus = FocusNode();
          final listFocus = FocusNode();
          final outerFocus = FocusNode();
          addTearDown(drift.dispose);
          addTearDown(playFocus.dispose);
          addTearDown(listFocus.dispose);
          addTearDown(outerFocus.dispose);
          var toggled = false;
          var openedChannels = false;
          var wentBack = false;
          var synced = false;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.dark(),
              home: Scaffold(
                body: Focus(
                  focusNode: outerFocus,
                  autofocus: true,
                  child: FocusTraversalGroup(
                    child: PlayerOverlay(
                      channel: _channel.copyWith(
                        name:
                            'A very long current channel name that must '
                            'never push the controls off screen',
                        group: 'News',
                      ),
                      drift: drift,
                      onSync: () => synced = true,
                      channelNumber: 3,
                      channelTotal: 42,
                      playing: const Stream.empty(),
                      initialPlaying: isPlaying,
                      onTogglePlayback: () => toggled = true,
                      onInteraction: () {},
                      onBack: () => wentBack = true,
                      onToggleList: () => openedChannels = true,
                      onToggleFavorite: () {},
                      playFocusNode: playFocus,
                      listFocusNode: listFocus,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text(isPlaying ? 'Pause' : 'Play'), findsOneWidget);
          expect(find.text('Add to favourites'), findsOneWidget);
          expect(find.text('News, channel 3 of 42'), findsOneWidget);

          expect(clippedText(tester), isEmpty);

          drift.start(() => Duration.zero);
          drift.anchor(const Duration(seconds: 10));
          await tester.pump(const Duration(seconds: 1));
          expect(find.text('Go live'), findsOneWidget);
          expect(clippedText(tester), isEmpty);

          playFocus.requestFocus();
          await tester.pump();
          _expectFocused(tester, isPlaying ? 'Pause' : 'Play');
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          expect(toggled, isTrue);

          // Play → Go live → Channels.
          for (var step = 0; step < 2; step++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
            await tester.pump();
          }
          expect(listFocus.hasPrimaryFocus, isTrue);
          _expectFocused(tester, 'Channels');
          for (final button in [isPlaying ? 'Pause' : 'Play', 'Channels']) {
            _expectRadius(tester, button, AppSpacing.pill);
          }
          expect(_glassShadows(tester), isEmpty);
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          expect(openedChannels, isTrue);

          for (var step = 0; step < 8; step++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
            await tester.pump();
          }
          expect(outerFocus.hasPrimaryFocus, isFalse);

          await tester.tap(find.text('Go live'));
          expect(synced, isTrue);
          await tester.tap(find.text('Back'));
          expect(wentBack, isTrue);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }

  for (final scale in [1.0, ...largeTextScales]) {
    testWidgets('the channel list fits text at $scale', (tester) async {
      await tester.runAsync(loadKivoFont);
      useTextScale(tester, scale);
      await tester.binding.setSurfaceSize(const Size(800, 450));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final scroll = ScrollController();
      final initialFocus = FocusNode();
      final allFocus = FocusNode();
      addTearDown(scroll.dispose);
      addTearDown(initialFocus.dispose);
      addTearDown(allFocus.dispose);
      final long = _channel.copyWith(
        name: 'বাংলাদেশ টেলিভিশন চট্টগ্রাম আন্তর্জাতিক সম্প্রচার',
        group: 'News',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: ChannelListPanel(
              channels: [long, long.copyWith(url: 'https://tv.example/2')],
              numberOf: (_) => 8888, // The widest four digits.
              currentChannel: long,
              showingAll: false,
              onShowAll: () {},
              initialFocusIndex: 0,
              loading: false,
              scrollController: scroll,
              onSelectChannel: (_) {},
              onToggleFavorite: (_) {},
              onItemFocused: (_) {},
              initialChannelFocusNode: initialFocus,
              allFocusNode: allFocus,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(clippedText(tester), isEmpty);
      // A four-digit number stays on one line.
      final number = tester.renderObject<RenderParagraph>(
        find.text('8888').first,
      );
      expect(
        number.getMaxIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(number.size.width),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final scale in [1.0, ...largeTextScales]) {
    testWidgets('player status views fit long names at text $scale', (
      tester,
    ) async {
      await tester.runAsync(loadKivoFont);
      useTextScale(tester, scale);
      await tester.binding.setSurfaceSize(const Size(800, 450));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final name = 'Independent Television Network Bangladesh ' * 3;
      final speed = ValueNotifier<double>(2.5 * 1024 * 1024);
      addTearDown(speed.dispose);
      for (final view in [
        Align(
          alignment: Alignment.topRight,
          child: ChannelNumberEntry(
            digits: '1234',
            channel: _channel.copyWith(name: name),
          ),
        ),
        Center(child: AutoSkipToast(channelName: name)),
        StreamErrorView(
          channelName: name,
          error: PlaybackError.channelUnavailable,
        ),
        BufferingIndicator(speedBytesPerSec: speed),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(body: view),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '${view.runtimeType}');
        expect(clippedText(tester), isEmpty, reason: '${view.runtimeType}');
      }
    });
  }

  testWidgets('a long channel list numbers only the rows it builds', (
    tester,
  ) async {
    final scroll = ScrollController();
    final initialFocus = FocusNode();
    final allFocus = FocusNode();
    addTearDown(scroll.dispose);
    addTearDown(initialFocus.dispose);
    addTearDown(allFocus.dispose);
    final numbered = <String>{};
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: ChannelListPanel(
            channels: [
              for (var i = 0; i < 10000; i++)
                _channel.copyWith(id: '$i', url: 'https://tv.example/$i'),
            ],
            numberOf: (channel) {
              numbered.add(channel.url);
              return 1;
            },
            currentChannel: _channel,
            showingAll: true,
            onShowAll: () {},
            initialFocusIndex: 0,
            loading: false,
            scrollController: scroll,
            onSelectChannel: (_) {},
            onToggleFavorite: (_) {},
            onItemFocused: (_) {},
            initialChannelFocusNode: initialFocus,
            allFocusNode: allFocus,
          ),
        ),
      ),
    );
    expect(numbered, isNotEmpty);
    expect(numbered.length, lessThan(30));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'the channel list marks the playing channel and OK selects the focused row',
    (tester) async {
      final scroll = ScrollController();
      final initialFocus = FocusNode();
      final allFocus = FocusNode();
      addTearDown(scroll.dispose);
      addTearDown(initialFocus.dispose);
      addTearDown(allFocus.dispose);
      final other = _channel.copyWith(
        id: '2',
        name: 'Weekend Sports',
        url: 'https://tv.example/sport',
      );
      Channel? selected;
      var showedAll = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: ChannelListPanel(
              channels: [other, _channel],
              numberOf: (channel) => channel == other ? 2 : 1,
              currentChannel: _channel,
              showingAll: false,
              onShowAll: () => showedAll = true,
              initialFocusIndex: 1,
              loading: false,
              scrollController: scroll,
              onSelectChannel: (value) => selected = value,
              onToggleFavorite: (_) {},
              onItemFocused: (_) {},
              initialChannelFocusNode: initialFocus,
              allFocusNode: allFocus,
            ),
          ),
        ),
      );
      expect(find.text('Playing'), findsOneWidget);
      expect(find.text('Favourites'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Close'), findsNothing);
      _expectRadius(tester, other.name, AppSpacing.radius);
      expect(_glassShadows(tester), isEmpty);
      initialFocus.requestFocus();
      await tester.pumpAndSettle();
      _expectFocused(tester, _channel.name);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(selected, _channel);
      allFocus.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(showedAll, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

/// The focusable holding [label] is ringed with [radius].
void _expectRadius(WidgetTester tester, String label, double radius) {
  final ring = find.ancestor(
    of: find.text(label),
    matching: find.byType(FocusRing),
  );
  expect(tester.widget<FocusRing>(ring.first).radius, radius);
}

/// Every shadow drawn by the glass surfaces on screen.
List<BoxShadow> _glassShadows(WidgetTester tester) => [
  for (final box in tester.widgetList<DecoratedBox>(
    find.descendant(
      of: find.byType(GlassSurface),
      matching: find.byType(DecoratedBox),
    ),
  ))
    if (box.decoration case BoxDecoration(:final boxShadow?)) ...boxShadow,
];

/// The item holding [label] shows the focus ring, and only that item does.
void _expectFocused(WidgetTester tester, String label) {
  final rings = tester.widgetList<FocusRing>(find.byType(FocusRing));
  expect(rings.where((ring) => ring.focused), hasLength(1));
  final ring = tester.widget<FocusRing>(
    find.ancestor(of: find.text(label), matching: find.byType(FocusRing)),
  );
  expect(ring.focused, isTrue);
}
