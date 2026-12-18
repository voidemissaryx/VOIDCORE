import 'package:flutter_test/flutter_test.dart';
import 'package:voidcore/main.dart';

void main() {
  testWidgets('renders VOIDCORE Windows desktop shell', (tester) async {
    await tester.pumpWidget(const VoidCoreApp());
    expect(find.text('VOIDCORE'), findsOneWidget);
    expect(find.text('WINDOWS CLIENT'), findsOneWidget);
    expect(find.text('WINDOWS VPN ENGINE PENDING'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
  });
}
