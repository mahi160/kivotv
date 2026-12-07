import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/core/widgets/focusable_tap.dart';

// The TV's logical size; overscan can hide ~5% at each edge.
const _screen = Size(960, 540);
const _overscan = 540 * 0.05;
const _rows = 40;

void main() {
  testWidgets('D-pad keeps the focused row clear of the screen edges', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(_screen);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (_, _) => ListView.builder(
          itemCount: _rows,
          itemBuilder: (_, i) => SizedBox(
            height: 56,
            child: FocusableTap(
              autofocus: i == 0,
              onTap: () {},
              builder: (_, _) => Text('Row $i'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    void expectSafe(int i) {
      final row = find.text('Row $i');
      expect(Focus.of(tester.element(row)).hasPrimaryFocus, isTrue);
      final rect = tester.getRect(row);
      expect(rect.top, greaterThanOrEqualTo(_overscan), reason: 'Row $i top');
      expect(
        rect.bottom,
        lessThanOrEqualTo(_screen.height - _overscan),
        reason: 'Row $i bottom',
      );
    }

    for (var i = 1; i < _rows - 1; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expectSafe(i);
    }
    // Back up from the bottom, where the list is mid-scroll.
    for (var i = _rows - 3; i > 0; i--) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expectSafe(i);
    }
  });
}
