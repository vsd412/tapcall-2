import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tapcall_two/splash.dart';

void main() {
  testWidgets('splash overlay plays forming animation and unmounts cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SplashOverlay(
          enabled: true,
          child: Scaffold(body: Text('Home Ready')),
        ),
      ),
    );

    expect(find.text('TapCall'), findsOneWidget);
    expect(find.text('Home Ready'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 650));
    expect(find.text('TapCall'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('TapCall'), findsNothing);
    expect(find.text('Home Ready'), findsOneWidget);
  });
}
