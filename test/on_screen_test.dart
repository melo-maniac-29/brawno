import 'package:fit_app/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('scrolled out of its list is off screen, also below a header', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            const SizedBox(height: 300),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    OnScreen(builder: (_, on) => SizedBox(height: 100, child: Text(on ? 'on' : 'off'))),
                    const SizedBox(height: 1000),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('on'), findsOneWidget);
    // Behind the header: still inside the screen, but no longer to be seen.
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -150), touchSlopY: 0);
    await tester.pumpAndSettle();
    expect(find.text('off'), findsOneWidget);
  });
}
