import 'package:flutter_test/flutter_test.dart';
import 'package:call_bubble_recorder/main.dart';

void main() {
  testWidgets('App builds smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const DeviceCareApp());
    expect(find.text('Device Care'), findsOneWidget);
  });
}
