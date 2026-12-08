import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kivo/core/theme/app_colors.dart';
import 'package:kivo/core/widgets/channel_card.dart';
import 'package:kivo/core/widgets/channel_logo.dart';
import 'package:kivo/main.dart';
import 'package:kivo/models/channel.dart';

void main() {
  testWidgets('initials fallback tint is stable and varies by channel name', (
    tester,
  ) async {
    Widget logo(String name) => MaterialApp(
      theme: ThemeData(
        brightness: Brightness.dark,
        extensions: [KivoPalette.jamun.dark],
      ),
      home: Scaffold(
        body: SizedBox(
          width: 220,
          child: LogoCard(logoUrl: null, name: name),
        ),
      ),
    );

    await tester.pumpWidget(logo('Deepto TV'));
    final deepto = tester.widget<ColoredBox>(
      find.descendant(
        of: find.byType(LogoCard),
        matching: find.byType(ColoredBox),
      ).first,
    );
    expect(find.text('DT'), findsOneWidget);
    await tester.pumpWidget(logo('Duronto TV'));
    final duronto = tester.widget<ColoredBox>(
      find.descendant(
        of: find.byType(LogoCard),
        matching: find.byType(ColoredBox),
      ).first,
    );
    expect(duronto.color, isNot(deepto.color));
    await tester.pumpWidget(logo('Deepto TV'));
    final repeated = tester.widget<ColoredBox>(
      find.descendant(
        of: find.byType(LogoCard),
        matching: find.byType(ColoredBox),
      ).first,
    );
    expect(repeated.color, deepto.color);
  });

  testWidgets('OK opens the focused channel card', (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => SizedBox(
                width: 220,
                // The height the home grid gives a tile this wide.
                height: channelCardHeight(context, 220),
                child: ChannelCard(
                  channel: const Channel(id: '1', name: 'Star Jalsha', url: ''),
                  autofocus: true,
                  onTap: () => opened = true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.select);

    expect(opened, isTrue);
  });

  testWidgets('shows splash while bootstrapping', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: KivoApp()));

    // On first pump the bootstrap FutureProvider is loading — splash shown.
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });
}
