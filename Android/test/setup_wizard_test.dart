import 'package:bpb/state/app_state.dart';
import 'package:bpb/ui/setup_wizard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpWizard(WidgetTester tester) async {
    // A small phone (360×800 dp) to catch layout overflows.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        state: AppState(),
        child: const MaterialApp(home: SetupWizard()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('setup starts with the current VOIDCORE sign-in experience', (tester) async {
    await pumpWizard(tester);

    expect(find.text('Step 1 of 3'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Discord'), findsOneWidget);
    expect(find.text('Email or username'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Create one.'));
    await tester.pumpAndSettle();

    expect(find.text('Create your account'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sign-in proceeds to password and exposes password recovery', (tester) async {
    await pumpWizard(tester);

    await tester.enterText(find.byType(TextFormField).first, 'ratin.test@gmail.com');
    await tester.tap(find.text('Continue').last);
    await tester.pumpAndSettle();

    expect(find.text('Enter your password'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
