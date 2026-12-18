import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/l10n/app_localizations.dart';
import '../lib/main.dart';

void main() {
  testWidgets('shows configuration guidance when staging credentials are absent',
      (tester) async {
    await tester.pumpWidget(const ConfigurationApp());
    expect(find.textContaining('Configure SUPABASE_URL'), findsOneWidget);
  });

  testWidgets('renders operator sign-in and registration entry point',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const OperatorSignIn(),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Operator sign in'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Register a transport association'), findsOneWidget);
  });
}
