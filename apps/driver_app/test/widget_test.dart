import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/l10n/app_localizations.dart';
import '../lib/main.dart';

void main() {
  testWidgets('shows configuration guidance when staging credentials are absent',
      (tester) async {
    await tester.pumpWidget(const ConfigErrorApp());
    expect(find.textContaining('Configuration missing'), findsOneWidget);
  });

  testWidgets('renders driver sign-in controls without making network requests',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const SignInPage(),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Driver sign in'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    // "Email" appears in both the sign-in method chip and the email field label.
    expect(find.text('Email'), findsNWidgets(2));
    expect(find.text('Phone number'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
  });
  test('loads all six supported localization catalogs', () async {
    final localeCodes = AppLocalizations.supportedLocales
        .map((locale) => locale.languageCode)
        .toSet();
    expect(localeCodes, containsAll(<String>["aa","am","en","om","so","ti"]));
    expect(localeCodes, hasLength(6));

    for (final locale in AppLocalizations.supportedLocales) {
      final strings = await AppLocalizations.delegate.load(locale);
      expect(strings.appTitle.trim(), isNotEmpty,
          reason: 'Missing app title for ${locale.languageCode}');
    }
  });

}
