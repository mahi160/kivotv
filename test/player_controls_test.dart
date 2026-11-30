import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/theme/app_theme.dart';
import 'package:kivo/core/widgets/focusable_tap.dart';
import 'package:kivo/features/player/drift_tracker.dart';
import 'package:kivo/features/player/widgets/channel_list_panel.dart';
import 'package:kivo/features/player/widgets/player_overlay.dart';
import 'package:kivo/models/channel.dart';

const _channel = Channel(
  id: '1',
  name: 'Evening News',
  url: 'https://tv.example/news',
);

void main() {
  testWidgets('labelled player controls are usable from the D-pad', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(960, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final drift = DriftTracker();
    final playFocus = FocusNode();
    final listFocus = FocusNode();
    addTearDown(drift.dispose);
    addTearDown(playFocus.dispose);
    addTearDown(listFocus.dispose);
    var paused = false;
    var openedChannels = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Focus(
            autofocus: true,
            child: FocusTraversalGroup(
              child: PlayerOverlay(
                channel: _channel,
                drift: drift,
                onSync: () {},
                channelIndex: 0,
                channelTotal: 4,
                playing: const Stream.empty(),
                initialPlaying: true,
                onTogglePlayback: () => paused = true,
                onPrevious: () {},
                onNext: () {},
                onInteraction: () {},
                onBack: () {},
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
    expect(find.text('Pause'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    playFocus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(paused, isTrue);
    for (var step = 0; step < 2; step++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
    }
    _expectVisibleFocus(tester, 'Channels');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(openedChannels, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final size in [
    const Size(960, 540),
    const Size(1280, 720),
    const Size(800, 450),
  ]) {
    for (final isPlaying in [true, false]) {
      testWidgets(
        'transport stays centred at $size with playing=$isPlaying and drift',
        (tester) async {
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
                            'A very long current channel name that must never '
                            'move the centred playback controls out of position',
                      ),
                      drift: drift,
                      onSync: () => synced = true,
                      channelIndex: 2,
                      channelTotal: 42,
                      playing: const Stream.empty(),
                      initialPlaying: isPlaying,
                      onTogglePlayback: () {},
                      onPrevious: () {},
                      onNext: () {},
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
          final playback = find.ancestor(
            of: find.text(isPlaying ? 'Pause' : 'Play'),
            matching: find.byType(FocusableTap),
          );
          final beforeDrift = tester.getRect(playback);
          expect(beforeDrift.center.dx, size.width / 2);
          for (final label in ['Previous', 'Next']) {
            final button = find.ancestor(
              of: find.text(label),
              matching: find.byType(FocusableTap),
            );
            expect(tester.getRect(button).width, beforeDrift.width);
          }
          expect(find.text('3 of 42'), findsOneWidget);
          drift.start(() => Duration.zero);
          drift.anchor(const Duration(seconds: 10));
          await tester.pump(const Duration(seconds: 1));
          expect(find.text('Go live'), findsOneWidget);
          expect(tester.getRect(playback), beforeDrift);
          playFocus.requestFocus();
          await tester.pump();
          expect(tester.getCenter(playback).dx, size.width / 2);
          for (var step = 0; step < 2; step++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
            await tester.pump();
          }
          expect(listFocus.hasPrimaryFocus, isTrue);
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

  testWidgets(
    'the picker identifies the active channel and OK selects the focused row',
    (tester) async {
      final scroll = ScrollController();
      final initialFocus = FocusNode();
      final closeFocus = FocusNode();
      addTearDown(scroll.dispose);
      addTearDown(initialFocus.dispose);
      addTearDown(closeFocus.dispose);
      final other = _channel.copyWith(
        id: '2',
        name: 'Weekend Sports',
        url: 'https://tv.example/sport',
      );
      Channel? selected;
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: ChannelListPanel(
              channels: [other, _channel],
              currentChannel: _channel,
              initialFocusIndex: 1,
              loading: false,
              scrollController: scroll,
              onSelectChannel: (value) => selected = value,
              onToggleFavorite: (_) {},
              onItemFocused: (_) {},
              initialChannelFocusNode: initialFocus,
              closeFocusNode: closeFocus,
              onClose: () => closed = true,
            ),
          ),
        ),
      );
      expect(find.text('Now watching'), findsOneWidget);
      expect(find.text(_channel.name), findsNWidgets(2));
      expect(find.text('Close'), findsOneWidget);
      initialFocus.requestFocus();
      await tester.pumpAndSettle();
      _expectVisibleFocus(tester, 'Now watching');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(selected, _channel);
      closeFocus.requestFocus();
      await tester.pumpAndSettle();
      _expectVisibleFocus(tester, 'Close');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(closed, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

void _expectVisibleFocus(WidgetTester tester, String label) {
  final button = find.ancestor(
    of: find.text(label),
    matching: find.byType(FocusableTap),
  );
  final surfaces = tester.widgetList<Container>(
    find.descendant(of: button, matching: find.byType(Container)),
  );
  final contrasts = [
    for (final surface in surfaces)
      if ((surface.decoration, surface.foregroundDecoration) case (
        BoxDecoration(color: final fill?),
        BoxDecoration(border: Border(top: final stroke)),
      ))
        _contrast(fill, stroke.color),
  ];
  expect(contrasts, [greaterThanOrEqualTo(3)]);
}

double _contrast(Color fill, Color stroke) {
  final a = fill.computeLuminance() + .05;
  final b = stroke.computeLuminance() + .05;
  return a > b ? a / b : b / a;
}
