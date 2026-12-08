import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/db/database_service.dart';
import 'package:kivo/core/theme/app_colors.dart';
import 'package:kivo/core/theme/app_theme.dart';
import 'package:kivo/core/widgets/focusable_tap.dart';
import 'package:kivo/core/widgets/tv_button.dart';
import 'package:kivo/features/settings/settings_screen.dart';
import 'package:kivo/providers/dashboard_provider.dart';
import 'package:kivo/providers/repository_provider.dart';
import 'package:kivo/services/playlist_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final size in [
    const Size(800, 450),
    const Size(960, 540),
    const Size(1280, 720),
  ]) {
    for (final palette in KivoPalette.values) {
      for (final brightness in Brightness.values) {
        final colors = palette.colors(brightness);
        final label = '${palette.label} ${brightness.name} at $size';

        testWidgets('$label: details panel follows D-pad focus and fits', (
          tester,
        ) async {
          await _mountSettings(tester, palette, brightness, size);
          expect(find.text('App language'), findsWidgets);
          expect(find.text('Choose English or Bangla for the app.'), findsOneWidget);
          expect(tester.takeException(), isNull);

          final sortRow = find.ancestor(
            of: find.text('Sort A to Z'),
            matching: find.byType(FocusableTap),
          );
          Focus.of(tester.element(sortRow)).requestFocus();
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
          expect(find.text('Adjust sound timing to match your TV picture.'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('$label: Audio sync buttons are edged at rest', (
          tester,
        ) async {
          await _mountSettings(tester, palette, brightness, size);
          for (final text in ['Sound earlier', 'Sound later']) {
            final box = _decoration(
              find.descendant(
                of: find.ancestor(
                  of: find.text(text),
                  matching: find.byType(TvButton),
                ),
                matching: find.byType(Container),
              ),
            );
            final edge = (box.border as Border?)?.top.color ?? box.color!;
            expect(_contrast(edge, colors.panel), greaterThanOrEqualTo(3));
          }
        });

        testWidgets('$label: switch is visible both On and Off', (
          tester,
        ) async {
          await _mountSettings(tester, palette, brightness, size);
          _expectSwitchVisible(tester, 'Sort A to Z', colors, on: true);
          await tester.tap(find.text('Sort A to Z'));
          await tester.pumpAndSettle();
          _expectSwitchVisible(tester, 'Sort A to Z', colors, on: false);
        });
      }
    }
  }
}

void _expectSwitchVisible(
  WidgetTester tester,
  String row,
  KivoColors colors, {
  required bool on,
}) {
  final rowFinder = find.ancestor(
    of: find.text(row),
    matching: find.byType(FocusableTap),
  );
  expect(
    find.descendant(of: rowFinder, matching: find.text(on ? 'On' : 'Off')),
    findsOneWidget,
  );
  final trackFinder = find.descendant(
    of: rowFinder,
    matching: find.byType(AnimatedContainer),
  );
  final track = tester.widget<AnimatedContainer>(trackFinder).decoration! as BoxDecoration;
  final knob = _decoration(
    find.descendant(of: trackFinder, matching: find.byType(Container)).last,
  );
  for (final ground in [colors.panel, colors.panelHi]) {
    final edge = (track.border as Border?)?.top.color ?? track.color!;
    final fill = track.color == null || track.color!.a == 0 ? ground : track.color!;
    expect(_contrast(edge, ground), greaterThanOrEqualTo(3));
    expect(_contrast(knob.color!, fill), greaterThanOrEqualTo(3));
  }
}

BoxDecoration _decoration(Finder finder) =>
    (finder.evaluate().first.widget as Container).decoration! as BoxDecoration;

Future<void> _mountSettings(
  WidgetTester tester,
  KivoPalette palette,
  Brightness brightness,
  Size size,
) async {
  await tester.binding.setSurfaceSize(size);
  final db = DatabaseService.forTesting();
  final container = ProviderContainer(
    overrides: [
      repositoryProvider.overrideWithValue(PlaylistRepository(database: db)),
    ],
  );
  await tester.runAsync(() async {
    final playlists = container.listen(playlistsProvider.future, (_, _) {});
    await playlists.read();
  });
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.runAsync(() async => (await db.database).close());
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: brightness == Brightness.dark
            ? AppTheme.dark(palette)
            : AppTheme.light(palette),
        home: const SettingsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

double _contrast(Color a, Color b) {
  final first = a.computeLuminance() + 0.05;
  final second = b.computeLuminance() + 0.05;
  return first > second ? first / second : second / first;
}
