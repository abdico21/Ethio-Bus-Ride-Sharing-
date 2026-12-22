import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ethio_bus_passenger/l10n/app_localizations.dart';


class _FallbackMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _FallbackMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) async {
    final target = GlobalMaterialLocalizations.delegate.isSupported(locale)
        ? locale
        : const Locale('en');
    return await GlobalMaterialLocalizations.delegate.load(target);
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
  Future<CupertinoLocalizations> load(Locale locale) async {
    final target = GlobalCupertinoLocalizations.delegate.isSupported(locale)
        ? locale
        : const Locale('en');
    return await GlobalCupertinoLocalizations.delegate.load(target);
  }

  @override
  bool shouldReload(_FallbackCupertinoLocalizationsDelegate old) => false;
}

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
      expect(l10n.validTransferDetails, isNotEmpty);
      expect(l10n.transferSubmittedNotice, isNotEmpty);
      expect(l10n.chooseImageFormat, isNotEmpty);
      expect(l10n.couldNotSelectImage, isNotEmpty);
      expect(l10n.imageSizeLimit, isNotEmpty);
      expect(l10n.privateProofUploaded, isNotEmpty);
      expect(l10n.proofUploadFailed, isNotEmpty);
      expect(l10n.bankLabel, isNotEmpty);
      expect(l10n.notConfigured, isNotEmpty);
      expect(l10n.accountNameLabel, isNotEmpty);
      expect(l10n.accountNumberLabel, isNotEmpty);
      expect(l10n.amountLabel, isNotEmpty);
      expect(l10n.bookingStillPending, isNotEmpty);
      expect(l10n.selectedFile, isNotEmpty);
      expect(l10n.receiptEvidenceNotice, isNotEmpty);
      expect(l10n.locationServicesOff, isNotEmpty);
      expect(l10n.locationPermissionMissing, isNotEmpty);
      expect(l10n.describeIncidentMin, isNotEmpty);
      expect(l10n.incidentSubmitted, isNotEmpty);
      expect(l10n.reportSafetyIncident, isNotEmpty);
      expect(l10n.myReports, isNotEmpty);
      expect(l10n.incidentType, isNotEmpty);
      expect(l10n.medicalEmergency, isNotEmpty);
      expect(l10n.accident, isNotEmpty);
      expect(l10n.safetyConcern, isNotEmpty);
      expect(l10n.vehicleBreakdown, isNotEmpty);
      expect(l10n.roadHazard, isNotEmpty);
      expect(l10n.other, isNotEmpty);
      expect(l10n.severity, isNotEmpty);
      expect(l10n.low, isNotEmpty);
      expect(l10n.medium, isNotEmpty);
      expect(l10n.high, isNotEmpty);
      expect(l10n.critical, isNotEmpty);
      expect(l10n.attachGpsLocation, isNotEmpty);
      expect(l10n.gettingLocation, isNotEmpty);
      expect(l10n.optionalLocation, isNotEmpty);
      expect(l10n.whatHappened, isNotEmpty);
      expect(l10n.incidentDescriptionHint, isNotEmpty);
      expect(l10n.submittingIncident, isNotEmpty);
      expect(l10n.submitIncident, isNotEmpty);
      expect(l10n.emergencyWarning, isNotEmpty);
      expect(l10n.myIncidentReports, isNotEmpty);
      expect(l10n.couldNotLoadIncidentReports, isNotEmpty);
      expect(l10n.myReportsEmpty, isNotEmpty);
      expect(l10n.incidentStatus, isNotEmpty);
      expect(l10n.alertsLoadError, isNotEmpty);
      expect(l10n.retry, isNotEmpty);
      expect(l10n.alertsEmpty, isNotEmpty);
      expect(l10n.notification, isNotEmpty);
      expect(l10n.alertUpdateError, isNotEmpty);
      expect(l10n.liveBusTracking, isNotEmpty);
      expect(l10n.trackingUnavailable, isNotEmpty);
      expect(l10n.waitingForDriverGps, isNotEmpty);
      expect(l10n.locationLive, isNotEmpty);
      expect(l10n.locationStale, isNotEmpty);
      expect(l10n.driverGpsMissing, isNotEmpty);
      expect(l10n.lastGpsUpdate, isNotEmpty);
      expect(l10n.tripStatus, isNotEmpty);
      expect(l10n.scheduledArrivalEstimate, isNotEmpty);
      expect(l10n.trackingRefreshNotice, isNotEmpty);
      expect(l10n.messageNotSent, isNotEmpty);
      expect(l10n.chatSafetyNotice, isNotEmpty);
      expect(l10n.chatUnavailable, isNotEmpty);
      expect(l10n.noChatMessages, isNotEmpty);
      expect(l10n.writeTripMessage, isNotEmpty);
      expect(l10n.walletUnavailable, isNotEmpty);
      expect(l10n.availableWalletBalance, isNotEmpty);
      expect(l10n.walletFundingDisabled, isNotEmpty);
      expect(l10n.walletHistory, isNotEmpty);
      expect(l10n.noWalletTransactions, isNotEmpty);
      expect(l10n.walletServicesDisabled, isNotEmpty);
      expect(l10n.callCenterRequest, isNotEmpty);
      expect(l10n.requestStatus, isNotEmpty);
      expect(l10n.bookingReference, isNotEmpty);
      expect(l10n.paymentRequired, isNotEmpty);
      expect(l10n.bookingPending, isNotEmpty);
      expect(l10n.bookingConfirmed, isNotEmpty);
      expect(l10n.bookingCancelled, isNotEmpty);
      expect(l10n.bookingRefunded, isNotEmpty);
      expect(l10n.invalidPhoneNumber, isNotEmpty);
      expect(l10n.invalidEmailAddress, isNotEmpty);
      expect(l10n.passwordTooShort, isNotEmpty);
      expect(l10n.passengerAccountCreated, isNotEmpty);
      expect(l10n.checkEmailConfirm, isNotEmpty);
      expect(l10n.enterSmsCode, isNotEmpty);
      expect(l10n.phoneVerified, isNotEmpty);
      expect(l10n.newSmsCodeSent, isNotEmpty);
      expect(l10n.email, isNotEmpty);
      expect(l10n.phoneHint, isNotEmpty);
      expect(l10n.emailAddress, isNotEmpty);
      expect(l10n.password, isNotEmpty);
      expect(l10n.passwordMinLength, isNotEmpty);
      expect(l10n.smsVerificationCode, isNotEmpty);
      expect(l10n.resendCode, isNotEmpty);
      expect(l10n.pleaseWait, isNotEmpty);
      expect(l10n.verifyPhone, isNotEmpty);
      expect(l10n.createPassengerAccount, isNotEmpty);
      expect(l10n.alreadyHaveAccount, isNotEmpty);
      expect(l10n.newPassengerCreateAccount, isNotEmpty);
      expect(l10n.languageSettings, isNotEmpty);
      expect(l10n.cancelLabel, isNotEmpty);
      expect(l10n.signOut, isNotEmpty);
      expect(l10n.bookings, isNotEmpty);
      expect(l10n.tickets, isNotEmpty);
      expect(l10n.alerts, isNotEmpty);
      expect(l10n.assistance, isNotEmpty);
      expect(l10n.couldNotLoadCities, isNotEmpty);
      expect(l10n.fromLabel, isNotEmpty);
      expect(l10n.anyOrigin, isNotEmpty);
      expect(l10n.toLabel, isNotEmpty);
      expect(l10n.anyDestination, isNotEmpty);
      expect(l10n.chooseRoutePrompt, isNotEmpty);
      expect(l10n.couldNotSearchTrips, isNotEmpty);
      expect(l10n.noUpcomingTrips, isNotEmpty);
      expect(l10n.perSeat, isNotEmpty);
      expect(l10n.couldNotLoadSeats, isNotEmpty);
      expect(l10n.reserving, isNotEmpty);
      expect(l10n.couldNotLoadBookings, isNotEmpty);
      expect(l10n.tryAgain, isNotEmpty);
      expect(l10n.paymentMethodsUnavailable, isNotEmpty);
      expect(l10n.refreshToCheckSetup, isNotEmpty);
      expect(l10n.paymentOptions, isNotEmpty);
      expect(l10n.setupRequired, isNotEmpty);
      expect(l10n.disabled, isNotEmpty);
      expect(l10n.paymentSafetyNotice, isNotEmpty);
      expect(l10n.paymentAvailabilityError, isNotEmpty);
      expect(l10n.refreshBeforePayment, isNotEmpty);
      expect(l10n.onlinePaymentsDisabled, isNotEmpty);
      expect(l10n.paymentMethodsAvailable, isNotEmpty);
      expect(l10n.noPaymentProvider, isNotEmpty);
      expect(l10n.wallet, isNotEmpty);
      expect(l10n.availableBalance, isNotEmpty);
      expect(l10n.tripRemindersUnavailable, isNotEmpty);
      expect(l10n.reminderMigrationNotice, isNotEmpty);
      expect(l10n.scheduledTripReminders, isNotEmpty);
      expect(l10n.reminder24Hours, isNotEmpty);
      expect(l10n.reminder2Hours, isNotEmpty);
      expect(l10n.origin, isNotEmpty);
      expect(l10n.destination, isNotEmpty);
      expect(l10n.sent, isNotEmpty);
      expect(l10n.scheduled, isNotEmpty);
      expect(l10n.noBookingsYet, isNotEmpty);
      expect(l10n.departureUnavailable, isNotEmpty);
      expect(l10n.expired, isNotEmpty);
      expect(l10n.bookingLabel, isNotEmpty);
      expect(l10n.refundRecorded, isNotEmpty);
      expect(l10n.refundAmount, isNotEmpty);
      expect(l10n.refundReference, isNotEmpty);
      expect(l10n.reportIncident, isNotEmpty);
      expect(l10n.messageDriver, isNotEmpty);
      expect(l10n.trackBus, isNotEmpty);
      expect(l10n.cancellationAwaitingReview, isNotEmpty);
      expect(l10n.cancellationApprovedPendingRefund, isNotEmpty);
      expect(l10n.requestAgain, isNotEmpty);
      expect(l10n.requestCancellationRefund, isNotEmpty);
      expect(l10n.submitBankTransfer, isNotEmpty);
      expect(l10n.expiredHoldNotice, isNotEmpty);
      expect(l10n.bankTransferInstructions, isNotEmpty);
      expect(l10n.sendingAccountName, isNotEmpty);
      expect(l10n.sendingAccountLastFour, isNotEmpty);
      expect(l10n.submitting, isNotEmpty);
      expect(l10n.privateProofAttached, isNotEmpty);
      expect(l10n.choosePaymentReceipt, isNotEmpty);
      expect(l10n.changeSelectedImage, isNotEmpty);
      expect(l10n.uploadingPrivately, isNotEmpty);
      expect(l10n.done, isNotEmpty);
      expect(l10n.assistanceRequestSubmitted, isNotEmpty);
      expect(l10n.couldNotSubmitRequest, isNotEmpty);
      expect(l10n.upcomingTripsLoadError, isNotEmpty);
      expect(l10n.optionalTrip, isNotEmpty);
      expect(l10n.generalBookingHelp, isNotEmpty);
      expect(l10n.howCanWeHelp, isNotEmpty);
      expect(l10n.callCenterNoteHint, isNotEmpty);
      expect(l10n.myRequests, isNotEmpty);
      expect(l10n.couldNotLoadRequests, isNotEmpty);
      expect(l10n.smsCodeSentTo('+251911111111'), contains('+251911111111'));
      observed.add(l10n.journeyStartsHere);
    }
    expect(observed.length, 6, reason: 'Each supported locale should display its own journey welcome text.');
  });

  testWidgets('localized Passenger labels render in a MaterialApp', (tester) async {
    for (final code in <String>['en', 'am', 'om', 'ti', 'so', 'aa']) {
      await tester.pumpWidget(MaterialApp(
        locale: Locale(code),
        localizationsDelegates: [
          const _FallbackMaterialLocalizationsDelegate(),
          GlobalWidgetsLocalizations.delegate,
          const _FallbackCupertinoLocalizationsDelegate(),
          ...AppLocalizations.localizationsDelegates,
        ],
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