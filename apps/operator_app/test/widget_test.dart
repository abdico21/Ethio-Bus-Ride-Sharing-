import 'package:dio/dio.dart';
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

  testWidgets('operator schedule form submits selected trip to the API',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _FakeOperatorApi();
    String result = 'not saved';

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: StatefulBuilder(
        builder: (context, setState) => Scaffold(
          body: Column(children: [
            Text(result),
            ElevatedButton(
              onPressed: () async {
                final saved = await Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(
                    builder: (_) => OperatorScheduleTripPage(api: api),
                  ),
                );
                setState(() => result = saved == true ? 'saved' : 'not saved');
              },
              child: const Text('Open scheduler'),
            ),
          ]),
        ),
      ),
    ));

    await tester.tap(find.text('Open scheduler'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '250');
    await tester.enterText(find.byType(TextField).at(1), '1A, 1B');

    final departureButton = find.text('Choose departure date and time');
    await tester.ensureVisible(departureButton);
    await tester.tap(departureButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save trip'));
    await tester.pumpAndSettle();

    expect(api.createTripCalled, isTrue);
    expect(api.submittedFareMinor, 25000);
    expect(api.submittedSeatCodes, <String>['1A', '1B']);
    expect(result, 'saved');
  });

  testWidgets('operator schedule form does not submit without departure time',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _FakeOperatorApi();

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: OperatorScheduleTripPage(api: api),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), '250');
    await tester.enterText(find.byType(TextField).at(1), '1A, 1B');
    final saveButton = find.text('Save trip');
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pump();

    expect(api.createTripCalled, isFalse);
    expect(find.text('Complete all required trip details.'), findsOneWidget);
  });
  test('loads all six supported localization catalogs', () async {
    final localeCodes = AppLocalizations.supportedLocales
        .map((locale) => locale.languageCode)
        .toSet();
    expect(
      localeCodes,
      containsAll(<String>['aa', 'am', 'en', 'om', 'so', 'ti']),
    );
    expect(localeCodes, hasLength(6));

    for (final locale in AppLocalizations.supportedLocales) {
      final strings = await AppLocalizations.delegate.load(locale);
      expect(
        strings.appTitle.trim(),
        isNotEmpty,
        reason: 'Missing app title for ${locale.languageCode}',
      );
    }
  });
  test('shows HTTP status and FastAPI detail for fleet access errors', () {
    final request = RequestOptions(path: '/crew/operator/overview');
    final error = DioException(
      requestOptions: request,
      response: Response(
        requestOptions: request,
        statusCode: 403,
        data: {'detail': 'This active account is not assigned to an operator organization.'},
      ),
      type: DioExceptionType.badResponse,
    );

    expect(
      friendlyApiError(error),
      'HTTP 403: This active account is not assigned to an operator organization.',
    );
  });

}

class _FakeOperatorApi extends OperatorApi {
  bool createTripCalled = false;
  int? submittedFareMinor;
  List<String>? submittedSeatCodes;

  @override
  Future<Map<String, dynamic>> schedulingOptions() async => {
        'routes': [
          {
            'id': 'route-1',
            'origin_city': 'Addis Ababa',
            'origin_station': 'Mexico',
            'destination_city': 'Adama',
            'destination_station': 'Bus Station',
          },
        ],
        'vehicles': [
          {
            'id': 'vehicle-1',
            'operator_id': 'org-1',
            'plate_number': 'AA-12345',
            'seat_capacity': 2,
          },
        ],
        'drivers': [
          {'id': 'driver-1', 'full_name': 'Test Driver'},
        ],
      };

  @override
  Future<Map<String, dynamic>> createTrip({
    required String routeId,
    required String vehicleId,
    required String driverUserId,
    required DateTime departureAt,
    DateTime? arrivalEstimateAt,
    required int fareMinor,
    required List<String> seatCodes,
  }) async {
    createTripCalled = true;
    submittedFareMinor = fareMinor;
    submittedSeatCodes = List<String>.from(seatCodes);
    return {'id': 'trip-1'};
  }
}
