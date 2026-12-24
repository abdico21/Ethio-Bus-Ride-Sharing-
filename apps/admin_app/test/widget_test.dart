import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/l10n/app_localizations.dart';
import '../lib/main.dart';

void main() {
  testWidgets('shows configuration guidance when staging credentials are absent',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ConfigError()));
    expect(
      find.textContaining('Configure the dedicated Ethio Bus SUPABASE_URL'),
      findsOneWidget,
    );
  });

  testWidgets('renders restricted admin sign-in controls', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const AdminLogin(),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Ethio Bus Admin'), findsOneWidget);
    expect(find.text('Restricted staff access. Admin role is verified by the server.'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Admin email'), findsOneWidget);
    expect(find.text('Sign in securely'), findsOneWidget);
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
