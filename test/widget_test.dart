import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kivo/core/widgets/channel_card.dart';
import 'package:kivo/main.dart';
import 'package:kivo/models/channel.dart';

void main() {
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
