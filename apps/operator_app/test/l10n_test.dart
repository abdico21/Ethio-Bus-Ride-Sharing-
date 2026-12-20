import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ethio_bus_operator/l10n/app_localizations.dart';

void main() {
  test('all requested Ethiopian locales are registered', () {
    final languageCodes = AppLocalizations.supportedLocales
        .map((locale) => locale.languageCode)
        .toSet();
    expect(
      languageCodes,
      containsAll(<String>{'en', 'am', 'om', 'ti', 'so', 'aa'}),
    );
  });

  test('Afar and other locale catalogs can be loaded', () async {
    for (final code in <String>['en', 'am', 'om', 'ti', 'so', 'aa']) {
      final localization = await AppLocalizations.delegate.load(Locale(code));
      expect(localization.appTitle, isNotEmpty);
      expect(localization.notificationsTitle, isNotEmpty);
      expect(localization.noNotifications, isNotEmpty);
      expect(localization.markRead, isNotEmpty);
      expect(localization.operatorWorkspace, isNotEmpty);
      expect(localization.fleetOverview, isNotEmpty);
      expect(localization.fleetOverviewDescription, isNotEmpty);
      expect(localization.adminOverview, isNotEmpty);
      expect(localization.paymentReconciliation, isNotEmpty);
      expect(localization.pendingApprovals, isNotEmpty);
      expect(localization.noPendingApprovals, isNotEmpty);
      expect(localization.chooseLanguage, isNotEmpty);
    }
  });

  testWidgets('runtime locale changes render localized app titles', (tester) async {
    for (final code in <String>['en', 'am', 'om', 'ti', 'so', 'aa']) {
      await tester.pumpWidget(WidgetsApp(
        color: const Color(0xFF0F6F3A),
        locale: Locale(code),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        onGenerateRoute: (_) => PageRouteBuilder<void>(
          pageBuilder: (context, animation, secondaryAnimation) =>
              Text(AppLocalizations.of(context)!.appTitle),
        ),
      ));
      await tester.pumpAndSettle();
      final expected = await AppLocalizations.delegate.load(Locale(code));
      expect(find.text(expected.appTitle), findsOneWidget, reason: 'Locale $code should render its app title.');
    }
  });

}
