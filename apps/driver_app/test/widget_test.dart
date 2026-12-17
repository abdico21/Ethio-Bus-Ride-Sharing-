import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/main.dart';

void main() {
  testWidgets('shows configuration guidance when staging credentials are absent',
      (tester) async {
    await tester.pumpWidget(const ConfigErrorApp());
    expect(find.textContaining('Configuration missing'), findsOneWidget);
  });

  testWidgets('renders driver sign-in controls without making network requests',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SignInPage()));

    expect(find.text('Driver sign in'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Email'), findsNWidgets(2));
    expect(find.text('Phone number'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('New driver? Create an account'), findsOneWidget);
  });
}
