import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:ethio_bus_passenger/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/main.dart';

void main() {
  testWidgets('shows configuration guidance when staging credentials are absent',
      (tester) async {
    await tester.pumpWidget(const ConfigErrorApp());
    expect(find.textContaining('Configuration missing'), findsOneWidget);
  });

  testWidgets('renders passenger sign-in and account creation controls',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        ...AppLocalizations.localizationsDelegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const AuthPage(),
    ));

    await tester.pumpAndSettle();
    final english = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(english.appTitle), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text(english.emailAddress), findsOneWidget);
    expect(find.text(english.password), findsOneWidget);
    expect(find.text(english.signIn), findsOneWidget);

    await tester.tap(find.text(english.newPassengerCreateAccount));
    await tester.pump();

    expect(find.text(english.createPassengerAccount), findsOneWidget);
    expect(find.text(english.alreadyHaveAccount), findsOneWidget);
  });
}
