import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ethio_bus_admin/l10n/app_localizations.dart';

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
      expect(localization.adminPhoneVerificationWarning, isNotEmpty);
      expect(localization.adminDriverApplications, isNotEmpty);
      expect(localization.adminDriverApplicationGuidance, isNotEmpty);
      expect(localization.adminNoPendingDriverApplications, isNotEmpty);
      expect(localization.adminAssociationApplications, isNotEmpty);
      expect(localization.adminAssociationApplicationGuidance, isNotEmpty);
      expect(localization.adminNoPendingAssociationApplications, isNotEmpty);
      expect(localization.adminPaymentReviewDescription, isNotEmpty);
      expect(localization.adminPaymentReconciliationNotice, isNotEmpty);
      expect(localization.adminNoPaymentReconciliationItems, isNotEmpty);
      expect(localization.adminRefundProcessingNotice, isNotEmpty);
      expect(localization.adminNoCancellationRequests, isNotEmpty);
      expect(localization.refundRecordTitle, isNotEmpty);
      expect(localization.refundManualWarning, isNotEmpty);
      expect(localization.refundTransactionReference, isNotEmpty);
      expect(localization.refundCompletionRecorded, isNotEmpty);
      expect(localization.walletDepositReviewTitle, isNotEmpty);
      expect(localization.walletDepositVerifyNotice, isNotEmpty);
      expect(localization.walletDepositApproveCredit, isNotEmpty);
      expect(localization.walletDepositReject, isNotEmpty);
      expect(localization.walletDepositNoPending, isNotEmpty);
      expect(localization.walletDepositReviewFailed, isNotEmpty);
      expect(localization.walletDepositApprovedNotice, isNotEmpty);
      expect(localization.walletDepositRejectedNotice, isNotEmpty);
    }
  });

  testWidgets('switching Ethiopian locales keeps page navigation working', (tester) async {
    Locale locale = const Locale('en');
    late StateSetter updateLocale;
  
    await tester.pumpWidget(StatefulBuilder(
      builder: (context, setState) {
        updateLocale = setState;
        return MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            const _FallbackMaterialLocalizationsDelegate(),
            GlobalWidgetsLocalizations.delegate,
            const _FallbackCupertinoLocalizationsDelegate(),
            ...AppLocalizations.localizationsDelegates,
          ],
          home: Builder(builder: (context) => Scaffold(
            body: Column(children: [
              Text(AppLocalizations.of(context)!.appTitle),
              TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (context) => Scaffold(body: Column(children: [
                    Text(AppLocalizations.of(context)!.chooseLanguage),
                    TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back')),
                  ])),
                )),
                child: const Text('Open page'),
              ),
            ]),
          )),
        );
      },
    ));
  
    for (final code in <String>['en', 'am', 'om', 'ti', 'so', 'aa']) {
      updateLocale(() => locale = Locale(code));
      await tester.pumpAndSettle();
      final expected = await AppLocalizations.delegate.load(Locale(code));
      expect(find.text(expected.appTitle), findsOneWidget, reason: 'Root page should render for $code.');
      await tester.tap(find.text('Open page'));
      await tester.pumpAndSettle();
      expect(find.text(expected.chooseLanguage), findsOneWidget, reason: 'Pushed page should render for $code.');
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Open page'), findsOneWidget, reason: 'Back navigation should work for $code.');
    }
  });
}


class _FallbackMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _FallbackMaterialLocalizationsDelegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<MaterialLocalizations> load(Locale locale) {
    final target = GlobalMaterialLocalizations.delegate.isSupported(locale)
        ? locale : const Locale('en');
    return GlobalMaterialLocalizations.delegate.load(target);
  }
  @override
  bool shouldReload(_FallbackMaterialLocalizationsDelegate old) => false;
}

class _FallbackCupertinoLocalizationsDelegate
    extends LocalizationsDelegate<CupertinoLocalizations> {
  const _FallbackCupertinoLocalizationsDelegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<CupertinoLocalizations> load(Locale locale) {
    final target = GlobalCupertinoLocalizations.delegate.isSupported(locale)
        ? locale : const Locale('en');
    return GlobalCupertinoLocalizations.delegate.load(target);
  }
  @override
  bool shouldReload(_FallbackCupertinoLocalizationsDelegate old) => false;
}
