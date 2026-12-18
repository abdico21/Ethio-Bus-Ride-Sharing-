import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ethio_bus_passenger/l10n/app_localizations.dart';

void main() {
  test('all requested Ethiopian locales are registered', () {
    final languageCodes = AppLocalizations.supportedLocales
        .map((locale) => locale.languageCode)
        .toSet();
    expect(languageCodes, containsAll(<String>{'en', 'am', 'om', 'ti', 'so', 'aa'}));
  });

  test('Passenger authentication and trip labels load in all six locales', () async {
    final observed = <String>{};
    for (final code in <String>['en', 'am', 'om', 'ti', 'so', 'aa']) {
      final l10n = await AppLocalizations.delegate.load(Locale(code));
      expect(l10n.appTitle, isNotEmpty);
      expect(l10n.chooseLanguage, isNotEmpty);
      expect(l10n.settings, isNotEmpty);
      expect(l10n.journeyStartsHere, isNotEmpty);
      expect(l10n.phoneNumber, isNotEmpty);
      expect(l10n.signIn, isNotEmpty);
      expect(l10n.findTrips, isNotEmpty);
      expect(l10n.searchBuses, isNotEmpty);
      expect(l10n.chooseSeat, isNotEmpty);
      expect(l10n.reserveSelectedSeat, isNotEmpty);
      expect(l10n.seatAvailabilityNotice, isNotEmpty);
      expect(l10n.available, isNotEmpty);
      expect(l10n.reserved, isNotEmpty);
      expect(l10n.selected, isNotEmpty);
      expect(l10n.callCenterTitle, isNotEmpty);
      expect(l10n.callCenterIntro, isNotEmpty);
      expect(l10n.assistedBookingConsent, isNotEmpty);
      expect(l10n.staffContactConsent, isNotEmpty);
      expect(l10n.requestAssistance, isNotEmpty);
      expect(l10n.noAssistanceRequests, isNotEmpty);
      expect(l10n.bankTransfer, isNotEmpty);
      expect(l10n.officialReceivingAccount, isNotEmpty);
      expect(l10n.bankTransactionReference, isNotEmpty);
      expect(l10n.submitTransferDetails, isNotEmpty);
      expect(l10n.transferSubmittedForReview, isNotEmpty);
      expect(l10n.uploadProofImage, isNotEmpty);
      expect(l10n.couldNotLoadTickets, isNotEmpty);
      expect(l10n.noTicketsYet, isNotEmpty);
      expect(l10n.ticketRevoked, isNotEmpty);
      expect(l10n.ticketCodeLabel, isNotEmpty);
      expect(l10n.seatLabel, isNotEmpty);
      expect(l10n.departureLabel, isNotEmpty);
      expect(l10n.keepQrPrivate, isNotEmpty);
      expect(l10n.cancelSeatHoldTitle, isNotEmpty);
      expect(l10n.cancelSeatHoldMessage, isNotEmpty);
      expect(l10n.keepBooking, isNotEmpty);
      expect(l10n.cancelHold, isNotEmpty);
      expect(l10n.seatHoldCancelled, isNotEmpty);
      expect(l10n.couldNotCancelBooking, isNotEmpty);
      expect(l10n.requestBookingCancellation, isNotEmpty);
      expect(l10n.cancellationReason, isNotEmpty);
      expect(l10n.cancellationReasonHint, isNotEmpty);
      expect(l10n.submitRequest, isNotEmpty);
      expect(l10n.cancellationRequestSubmitted, isNotEmpty);
      expect(l10n.cancellationRequestError, isNotEmpty);
      expect(l10n.smsCodeSentTo('+251911111111'), contains('+251911111111'));
      observed.add(l10n.journeyStartsHere);
    }
    expect(observed.length, 6, reason: 'Each supported locale should display its own journey welcome text.');
  });

  testWidgets('localized Passenger labels render in a MaterialApp', (tester) async {
    for (final code in <String>['en', 'am', 'om', 'ti', 'so', 'aa']) {
      await tester.pumpWidget(MaterialApp(
        locale: Locale(code),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) => Scaffold(
          body: Column(children: [
            Text(AppLocalizations.of(context)!.journeyStartsHere),
            Text(AppLocalizations.of(context)!.searchBuses),
          ]),
        )),
      ));
      await tester.pumpAndSettle();
      expect(find.text((await AppLocalizations.delegate.load(Locale(code))).journeyStartsHere), findsOneWidget);
    }
  });
}
