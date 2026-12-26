import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:flutter_localizations/flutter_localizations.dart';
import '../lib/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/main.dart';

void main() {
  test('Ethiopic font generates a Unicode booking receipt PDF', () async {
    final fontData = await rootBundle.load('assets/fonts/NotoSansEthiopic.ttf');
    final font = pw.Font.ttf(fontData);
    final document = pw.Document(
      theme: pw.ThemeData.withFont(base: font, bold: font),
    );
    document.addPage(pw.Page(
      build: (_) => pw.Text(
        'የጉዞ ደረሰኝ • ትኬት • ክፍያ',
        style: pw.TextStyle(font: font, fontSize: 14),
      ),
    ));
    final bytes = await document.save();
    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('maps passenger trip, incident, request and booking statuses', () async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    expect(passengerTripStatusLabel(l10n, 'scheduled'), l10n.scheduled);
    expect(passengerTripStatusLabel(l10n, 'boarding'), l10n.tripBoarding);
    expect(passengerTripStatusLabel(l10n, 'in_progress'), l10n.tripInProgress);
    expect(passengerTripStatusLabel(l10n, 'completed'), l10n.tripCompleted);
    expect(passengerTripStatusLabel(l10n, 'cancelled'), l10n.tripCancelled);

    expect(passengerIncidentStatusLabel(l10n, 'open'), l10n.incidentOpen);
    expect(passengerIncidentStatusLabel(l10n, 'investigating'), l10n.incidentInvestigating);
    expect(passengerIncidentStatusLabel(l10n, 'resolved'), l10n.incidentResolved);
    expect(passengerIncidentStatusLabel(l10n, 'closed'), l10n.incidentClosed);

    expect(passengerRequestStatusLabel(l10n, 'pending'), l10n.requestPending);
    expect(passengerRequestStatusLabel(l10n, 'requested'), l10n.requestPending);
    expect(passengerRequestStatusLabel(l10n, 'in_progress'), l10n.requestInProgress);
    expect(passengerRequestStatusLabel(l10n, 'processing'), l10n.requestInProgress);
    expect(passengerRequestStatusLabel(l10n, 'completed'), l10n.requestCompleted);
    expect(passengerRequestStatusLabel(l10n, 'approved'), l10n.requestCompleted);
    expect(passengerRequestStatusLabel(l10n, 'rejected'), l10n.requestRejected);
    expect(passengerRequestStatusLabel(l10n, 'cancelled'), l10n.requestRejected);

    expect(passengerBookingStatusLabel(l10n, 'pending'), l10n.bookingPending);
    expect(passengerBookingStatusLabel(l10n, 'confirmed'), l10n.bookingConfirmed);
    expect(passengerBookingStatusLabel(l10n, 'cancelled'), l10n.bookingCancelled);
    expect(passengerBookingStatusLabel(l10n, 'refunded'), l10n.bookingRefunded);
  });

  test('normalizes status casing and preserves unknown backend values', () async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    expect(passengerTripStatusLabel(l10n, 'IN_PROGRESS'), l10n.tripInProgress);
    expect(passengerIncidentStatusLabel(l10n, 'OPEN'), l10n.incidentOpen);
    expect(passengerRequestStatusLabel(l10n, 'PROCESSING'), l10n.requestInProgress);
    expect(passengerBookingStatusLabel(l10n, 'CONFIRMED'), l10n.bookingConfirmed);

    expect(passengerTripStatusLabel(l10n, 'future_trip_state'), 'future_trip_state');
    expect(passengerIncidentStatusLabel(l10n, 'future_incident_state'), 'future_incident_state');
    expect(passengerRequestStatusLabel(l10n, 'future_request_state'), 'future_request_state');
    expect(passengerBookingStatusLabel(l10n, 'future_booking_state'), 'future_booking_state');
    expect(passengerTripStatusLabel(l10n, null), '');
  });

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
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const AuthPage(),
    ));

    await tester.pumpAndSettle();
    final english = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(english.appTitle), findsOneWidget);
    expect(find.text(english.chooseLanguage), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text(english.emailAddress), findsOneWidget);
    expect(find.text(english.password), findsOneWidget);
    expect(find.text(english.signIn), findsOneWidget);

    final createAccountToggle = find.text(english.newPassengerCreateAccount);
    await tester.ensureVisible(createAccountToggle);
    await tester.pumpAndSettle();
    await tester.tap(createAccountToggle);
    await tester.pumpAndSettle();

    expect(find.text(english.createPassengerAccount), findsOneWidget);
    expect(find.text(english.alreadyHaveAccount), findsOneWidget);
  });

  test('loads all six supported localization catalogs', () async {
    final localeCodes = AppLocalizations.supportedLocales
        .map((locale) => locale.languageCode)
        .toSet();
    expect(localeCodes, containsAll(<String>['aa', 'am', 'en', 'om', 'so', 'ti']));
    expect(localeCodes, hasLength(6));

    for (final locale in AppLocalizations.supportedLocales) {
      final strings = await AppLocalizations.delegate.load(locale);
      expect(strings.appTitle.trim(), isNotEmpty,
          reason: 'Missing app title for ${locale.languageCode}');
    }
  });
}
