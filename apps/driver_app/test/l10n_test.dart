import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ethio_bus_driver/l10n/app_localizations.dart';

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
      expect(localization.chooseLanguage, isNotEmpty);
      expect(localization.confirmMobileNumber, isNotEmpty);
      expect(localization.joinAsDriver, isNotEmpty);
      expect(localization.welcomeBackDriver, isNotEmpty);
      expect(localization.email, isNotEmpty);
      expect(localization.phoneNumber, isNotEmpty);
      expect(localization.phoneNumberHint, isNotEmpty);
      expect(localization.password, isNotEmpty);
      expect(localization.passwordMinLength, isNotEmpty);
      expect(localization.smsCodeSentTo('+251911111111'), contains('+251911111111'));
      expect(localization.smsVerificationCode, isNotEmpty);
      expect(localization.resendCode, isNotEmpty);
    }
  });

  testWidgets('runtime locale changes render localized app titles', (tester) async {
    for (final code in <String>['en', 'am', 'om', 'ti', 'so', 'aa']) {
      await tester.pumpWidget(WidgetsApp(
        color: const Color(0xFF0F6F3A),
        locale: Locale(code),
        localizationsDelegates: <LocalizationsDelegate<dynamic>>[
          _FallbackMaterialLocalizationsDelegate(),
          GlobalWidgetsLocalizations.delegate,
          _FallbackCupertinoLocalizationsDelegate(),
          ...AppLocalizations.localizationsDelegates,
        ],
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

class _FallbackMaterialLocalizationsDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<MaterialLocalizations> load(Locale locale) {
    final target = GlobalMaterialLocalizations.delegate.isSupported(locale) ? locale : const Locale('en');
    return GlobalMaterialLocalizations.delegate.load(target);
  }
  @override
  bool shouldReload(_FallbackMaterialLocalizationsDelegate old) => false;
}

class _FallbackCupertinoLocalizationsDelegate extends LocalizationsDelegate<CupertinoLocalizations> {
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<CupertinoLocalizations> load(Locale locale) {
    final target = GlobalCupertinoLocalizations.delegate.isSupported(locale) ? locale : const Locale('en');
    return GlobalCupertinoLocalizations.delegate.load(target);
  }
  @override
  bool shouldReload(_FallbackCupertinoLocalizationsDelegate old) => false;
}
