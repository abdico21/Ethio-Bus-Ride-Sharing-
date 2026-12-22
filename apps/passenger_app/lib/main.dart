import 'dart:async';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8000/api/v1');
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
// Phone numbers are account identifiers only; this flow does not verify ownership or send SMS.
Future<void> authenticateWithPhonePassword({
  required String phone,
  required String password,
  required bool createAccount,
  String? fullName,
}) async {
  final response = await Dio().post(
    '$supabaseUrl/functions/v1/phone-password-auth',
    data: {
      'mode': createAccount ? 'signup' : 'login',
      'phone': phone,
      'password': password,
      if (createAccount && fullName != null && fullName.trim().isNotEmpty)
        'full_name': fullName.trim(),
    },
    options: Options(
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      headers: {
        'apikey': supabaseAnonKey,
        'Authorization': 'Bearer $supabaseAnonKey',
        'Accept': 'application/json',
      },
    ),
  );
  final refreshToken = response.data is Map ? response.data['refresh_token'] : null;
  if (refreshToken is! String || refreshToken.isEmpty) {
    throw Exception('The authentication service did not return a session.');
  }
  await Supabase.instance.client.auth.setSession(refreshToken);
}

const brandGreen = Color(0xff0F6F3A);
const passengerAuthRedirectUrl = 'et.ethiobus.staging.passenger.v3://auth-callback';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseUrl.isEmpty || supabaseAnonKey.isEmpty) {
    runApp(const ConfigErrorApp());
    return;
  }
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  // Firebase native configuration is optional during local development.
  try { await Firebase.initializeApp(); } catch (_) { /* In-app inbox remains available. */ }
  runApp(const PassengerApp());
}

class ConfigErrorApp extends StatelessWidget {
  const ConfigErrorApp({super.key});
  @override
  Widget build(BuildContext context) => const MaterialApp(home: Scaffold(
    body: Center(child: Padding(padding: EdgeInsets.all(24), child: Text(
      'Configuration missing. Provide SUPABASE_URL, SUPABASE_ANON_KEY and API_BASE_URL using --dart-define.')))));
}

class ApiClient {
  final Dio dio = Dio(BaseOptions(baseUrl: apiBaseUrl, connectTimeout: const Duration(seconds: 12), receiveTimeout: const Duration(seconds: 20)));
  Future<void> authorize() async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) throw Exception('Please sign in again.');
    dio.options.headers['Authorization'] = 'Bearer $token';
  }
  Future<List<dynamic>> notifications() async { await authorize(); final r = await dio.get('/notifications', queryParameters: {'limit': 50}); return r.data['items'] as List<dynamic>; }
  Future<void> markNotificationRead(String id) async { await authorize(); await dio.patch('/notifications/$id/read'); }
  Future<void> registerDevice(String token) async { await authorize(); await dio.post('/notifications/devices', data: {'token': token, 'platform': 'android', 'device_label': 'Ethio Bus passenger'}); }
  Future<void> unregisterDevice(String token) async { await authorize(); await dio.delete('/notifications/devices', queryParameters: {'token': token}); }
  Future<List<dynamic>> messages(String bookingId) async { await authorize(); final r = await dio.get('/messages/bookings/$bookingId'); return r.data['items'] as List<dynamic>; }
  Future<void> sendMessage(String bookingId, String body) async { await authorize(); await dio.post('/messages/bookings/$bookingId', data: {'body': body}); }
  Future<List<dynamic>> cities() async { await authorize(); final r = await dio.get('/transport/cities'); return r.data['items'] as List<dynamic>; }
  Future<List<dynamic>> trips({int? origin, int? destination}) async {
    await authorize();
    final r = await dio.get('/transport/trips', queryParameters: {if (origin != null) 'origin_city_id': origin, if (destination != null) 'destination_city_id': destination});
    return r.data['items'] as List<dynamic>;
  }
  Future<Map<String, dynamic>> seats(String tripId) async { await authorize(); final r = await dio.get('/bookings/trips/$tripId/seats'); return Map<String, dynamic>.from(r.data); }
  Future<Map<String, dynamic>> book(String tripId, String seatId, String idempotencyKey) async {
    await authorize();
    final r = await dio.post('/bookings', data: {'trip_id': tripId, 'seat_id': seatId}, options: Options(headers: {'Idempotency-Key': idempotencyKey}));
    return Map<String, dynamic>.from(r.data);
  }
  Future<List<dynamic>> bookings() async { await authorize(); final r = await dio.get('/bookings/me'); return r.data['items'] as List<dynamic>; }
  Future<Map<String, dynamic>> wallet() async { await authorize(); final r = await dio.get('/wallet/me'); return Map<String, dynamic>.from(r.data); }
  Future<List<dynamic>> tripReminders() async { await authorize(); final r = await dio.get('/bookings/me/reminders'); return List<dynamic>.from(r.data['items']); }
  Future<void> cancelBooking(String bookingId) async { await authorize(); await dio.post('/bookings/$bookingId/cancel'); }
  Future<Map<String, dynamic>> requestBookingCancellation(String bookingId, String reason) async {
    await authorize();
    final r = await dio.post('/bookings/$bookingId/cancellation-requests', data: {'reason': reason});
    return Map<String, dynamic>.from(r.data);
  }
  Future<List<dynamic>> paymentProviders() async { await authorize(); final r = await dio.get('/payments/providers'); return r.data['items'] as List<dynamic>; }
  Future<Map<String, dynamic>> paymentMethods() async { await authorize(); final r = await dio.get('/payments/methods'); return Map<String, dynamic>.from(r.data); }
  Future<Map<String, dynamic>> submitBankTransfer({
    required String bookingId,
    required String reference,
    required String senderName,
    required String senderBankName,
    required String accountLast4,
    required String idempotencyKey,
  }) async {
    await authorize();
    final r = await dio.post('/payments/bank-transfer-submissions', data: {
      'booking_id': bookingId,
      'transfer_reference': reference,
      'sender_name': senderName,
      'sender_bank_name': senderBankName,
      'sender_account_last4': accountLast4,
    }, options: Options(headers: {'Idempotency-Key': idempotencyKey}));
    return Map<String, dynamic>.from(r.data);
  }
  Future<void> attachBankTransferProof(String submissionId, String objectPath) async {
    await authorize();
    await dio.post('/payments/bank-transfer-submissions/$submissionId/proof', data: {'object_path': objectPath});
  }
  Future<List<dynamic>> tickets() async { await authorize(); final r = await dio.get('/tickets/me'); return r.data['items'] as List<dynamic>; }
  Future<Map<String, dynamic>> tracking(String bookingId) async { await authorize(); final r = await dio.get('/crew/passenger/bookings/$bookingId/tracking'); return Map<String, dynamic>.from(r.data); }
  Future<void> reportIncident(String tripId, String category, String severity, String description, {double? latitude, double? longitude}) async {
    await authorize();
    await dio.post('/incidents', data: {'trip_id': tripId, 'category': category, 'severity': severity, 'description': description, if (latitude != null && longitude != null) 'latitude': latitude, if (latitude != null && longitude != null) 'longitude': longitude});
  }

  Future<Map<String, dynamic>> createCallCenterRequest(String note, bool consent, {String? tripId, bool bookingConsent = false}) async {
    await authorize();
    final r = await dio.post('/call-center/requests', data: {
      'request_note': note,
      'consent_to_staff_contact': consent,
      'consent_to_assisted_booking': bookingConsent,
      if (tripId != null) 'trip_id': tripId,
    });
    return Map<String, dynamic>.from(r.data);
  }
  Future<List<dynamic>> myCallCenterRequests() async {
    await authorize();
    final r = await dio.get('/call-center/requests/mine');
    return List<dynamic>.from(r.data['items']);
  }

  Future<List<dynamic>> myIncidents() async {
    await authorize();
    final response = await dio.get('/incidents/mine');
    return List<dynamic>.from(response.data['items']);
  }

}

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
  Future<CupertinoLocalizations> load(Locale locale) async {
    final target = GlobalCupertinoLocalizations.delegate.isSupported(locale)
        ? locale
        : const Locale('en');
    return GlobalCupertinoLocalizations.delegate.load(target);
  }

  @override
  bool shouldReload(_FallbackCupertinoLocalizationsDelegate old) => false;
}

final GlobalKey<NavigatorState> passengerNavigatorKey = GlobalKey<NavigatorState>();
Future<void> Function(String)? passengerLocaleSetter;

class PassengerApp extends StatefulWidget {
  const PassengerApp({super.key});
  @override State<PassengerApp> createState() => _PassengerAppState();
}

class _PassengerAppState extends State<PassengerApp> {
  Locale? _locale;
  Future<void> _loadLocale() async {
    final preferences = await SharedPreferences.getInstance();
    final code = preferences.getString('app_locale');
    if (!mounted) return;
    if (code != null && const ['en', 'am', 'om', 'ti', 'so', 'aa'].contains(code)) {
      setState(() => _locale = Locale(code));
    }
  }
  Future<void> _setLocale(String code) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('app_locale', code);
    if (mounted) setState(() => _locale = Locale(code));
  }
  StreamSubscription<AuthState>? _authSubscription;
  @override void initState() {
    super.initState();
    passengerLocaleSetter = _setLocale;
    _loadLocale();
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((state) {
      final navigator = passengerNavigatorKey.currentState;
      if (navigator == null) return;
      if (state.event == AuthChangeEvent.signedIn && state.session != null) {
        navigator.pushAndRemoveUntil(
          MaterialPageRoute<void>(builder: (_) => const PassengerHome()), (_) => false,
        );
      } else if (state.event == AuthChangeEvent.signedOut) {
        navigator.pushAndRemoveUntil(
          MaterialPageRoute<void>(builder: (_) => const AuthPage()), (_) => false,
        );
      }
    });
  }
  @override void dispose() { _authSubscription?.cancel(); super.dispose(); }
  @override Widget build(BuildContext context) => MaterialApp(
    navigatorKey: passengerNavigatorKey,
    title: 'Ethio Bus', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: brandGreen), useMaterial3: true, scaffoldBackgroundColor: const Color(0xffF7FAF8)),
    localizationsDelegates: [
      const _FallbackMaterialLocalizationsDelegate(),
      GlobalWidgetsLocalizations.delegate,
      const _FallbackCupertinoLocalizationsDelegate(),
      ...AppLocalizations.localizationsDelegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: _locale,
    builder: (context, child) => child ?? const SizedBox.shrink(),
    home: Supabase.instance.client.auth.currentSession == null ? const AuthPage() : const PassengerHome(),
  );
}

class AuthPage extends StatefulWidget { const AuthPage({super.key}); @override State<AuthPage> createState() => _AuthPageState(); }
class _AuthPageState extends State<AuthPage> {
  final email = TextEditingController(), phone = TextEditingController(), password = TextEditingController();
  bool busy = false, createAccount = false, usePhone = false; String? error, info;
  String get normalizedPhone {
    var value = phone.text.trim().replaceAll(RegExp(r'[\s()-]'), '');
    if (value.startsWith('0')) value = '+251${value.substring(1)}';
    if (value.startsWith('251')) value = '+$value';
    return value;
  }
  Future<void> resendConfirmation() async {
    final address = email.text.trim();
    if (address.isEmpty || !address.contains('@')) {
      setState(() => error = AppLocalizations.of(context)!.invalidEmailAddress);
      return;
    }
    setState(() { busy = true; error = null; info = null; });
    try {
      await Supabase.instance.client.auth.resend(
        type: OtpType.signup,
        email: address,
        emailRedirectTo: passengerAuthRedirectUrl,
      );
      if (mounted) setState(() => info = 'If this address has a pending confirmation, a new email has been requested. Check your inbox and spam folder.');
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    final phoneValue = normalizedPhone;
    if (usePhone && !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(phoneValue)) { setState(() => error = AppLocalizations.of(context)!.invalidPhoneNumber); return; }
    if (!usePhone && (email.text.trim().isEmpty || !email.text.contains('@'))) { setState(() => error = AppLocalizations.of(context)!.invalidEmailAddress); return; }
    if (password.text.length < 8) { setState(() => error = AppLocalizations.of(context)!.passwordTooShort); return; }
    setState(() { busy = true; error = null; info = null; });
    try {
      if (createAccount) {
        if (usePhone) {
          await authenticateWithPhonePassword(phone: phoneValue, password: password.text, createAccount: true);
          if (mounted) setState(() => info = 'Account created. Your phone number is not verified; keep your password safe.');
        } else {
          final result = await Supabase.instance.client.auth.signUp(email: email.text.trim(), password: password.text, emailRedirectTo: passengerAuthRedirectUrl);
          if (result.session == null) setState(() => info = AppLocalizations.of(context)!.checkEmailConfirm);
        }
      } else if (usePhone) {
        await authenticateWithPhonePassword(phone: phoneValue, password: password.text, createAccount: false);
      } else {
        await Supabase.instance.client.auth.signInWithPassword(email: email.text.trim(), password: password.text);
      }
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  @override void dispose() { email.dispose(); phone.dispose(); password.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Scaffold(body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Icon(Icons.directions_bus_filled, size: 68, color: brandGreen), const SizedBox(height: 12), Text(AppLocalizations.of(context)!.appTitle, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.bold, color: brandGreen)),
    Text(AppLocalizations.of(context)!.journeyStartsHere, textAlign: TextAlign.center), const SizedBox(height: 24),
    Wrap(spacing: 8, children: [
        ChoiceChip(label: Text(AppLocalizations.of(context)!.email), selected: !usePhone, onSelected: busy ? null : (_) => setState(() { usePhone = false; error = null; info = null; })),
        ChoiceChip(label: Text(AppLocalizations.of(context)!.phoneNumber), selected: usePhone, onSelected: busy ? null : (_) => setState(() { usePhone = true; error = null; info = null; })),
      ]),
      const SizedBox(height: 14),
      if (usePhone) TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.phoneNumber, hintText: AppLocalizations.of(context)!.phoneHint, border: OutlineInputBorder()))
      else TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.emailAddress, border: OutlineInputBorder())),
      const SizedBox(height: 12),
      TextField(controller: password, obscureText: true, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.password, helperText: createAccount ? AppLocalizations.of(context)!.passwordMinLength : null, border: const OutlineInputBorder())),
    if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
    if (info != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(info!, style: const TextStyle(color: brandGreen))),
    const SizedBox(height: 18),
    FilledButton(onPressed: busy ? null : submit, child: Text(busy ? AppLocalizations.of(context)!.pleaseWait : createAccount ? AppLocalizations.of(context)!.createPassengerAccount : AppLocalizations.of(context)!.signIn)),
    if (!usePhone)
      TextButton(onPressed: busy ? null : resendConfirmation, child: const Text('Resend confirmation email')),
    TextButton(onPressed: busy ? null : () => setState(() { createAccount = !createAccount; error = null; info = null; }), child: Text(createAccount ? AppLocalizations.of(context)!.alreadyHaveAccount : AppLocalizations.of(context)!.newPassengerCreateAccount)),
  ])))));
}

class PassengerHome extends StatefulWidget { const PassengerHome({super.key}); @override State<PassengerHome> createState() => _PassengerHomeState(); }
class _PassengerHomeState extends State<PassengerHome> {
  int tab = 0; final api = ApiClient();
  StreamSubscription<String>? tokenSubscription;
  @override void initState() { super.initState(); _setupPush(); }
  Future<void> _setupPush() async {
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      final token = await messaging.getToken();
      if (token != null) await api.registerDevice(token);
      tokenSubscription ??= messaging.onTokenRefresh.listen((next) async { try { await api.registerDevice(next); } catch (_) {} });
    } catch (_) { /* Push is optional; notifications remain in the inbox. */ }
  }
  @override void dispose() { tokenSubscription?.cancel(); super.dispose(); }
  @override Widget build(BuildContext context) {
    final pages = [TripsPage(api: api), BookingsPage(api: api), TicketsPage(api: api), NotificationsPage(api: api), CallCenterAssistancePage(api: api)];
    return Scaffold(appBar: AppBar(title: const Text('Ethio Bus'), actions: [
      IconButton(
        tooltip: AppLocalizations.of(context)!.settings,
        icon: const Icon(Icons.settings_outlined),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(AppLocalizations.of(context)!.languageSettings),
            content: DropdownButtonFormField<String>(
              value: Localizations.localeOf(context).languageCode,
              decoration: InputDecoration(labelText: AppLocalizations.of(context)!.chooseLanguage),
              items: const [
                DropdownMenuItem(value: 'en', child: Text('English')),
                DropdownMenuItem(value: 'am', child: Text('አማርኛ')),
                DropdownMenuItem(value: 'om', child: Text('Afaan Oromoo')),
                DropdownMenuItem(value: 'ti', child: Text('ትግርኛ')),
                DropdownMenuItem(value: 'so', child: Text('Soomaali')),
                DropdownMenuItem(value: 'aa', child: Text('Qafar af')),
              ],
              onChanged: (code) {
                if (code != null) passengerLocaleSetter?.call(code);
                Navigator.of(dialogContext).pop();
              },
            ),
            actions: [TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(AppLocalizations.of(context)!.cancelLabel))],
          ),
        ),
      ),
      IconButton(tooltip: AppLocalizations.of(context)!.signOut, onPressed: () async { try { final token = await FirebaseMessaging.instance.getToken(); if (token != null) await api.unregisterDevice(token); } catch (_) {} await Supabase.instance.client.auth.signOut(); }, icon: const Icon(Icons.logout))
    ]),
      body: IndexedStack(index: tab, children: pages),
      bottomNavigationBar: NavigationBar(selectedIndex: tab, onDestinationSelected: (v) => setState(() => tab = v), destinations: [NavigationDestination(icon: Icon(Icons.search), label: AppLocalizations.of(context)!.findTrips), NavigationDestination(icon: Icon(Icons.receipt_long), label: AppLocalizations.of(context)!.bookings), NavigationDestination(icon: Icon(Icons.confirmation_number), label: AppLocalizations.of(context)!.tickets), NavigationDestination(icon: Icon(Icons.notifications_outlined), label: AppLocalizations.of(context)!.alerts), NavigationDestination(icon: Icon(Icons.support_agent), label: AppLocalizations.of(context)!.assistance)] ),
    );
  }
}

class TripsPage extends StatefulWidget { const TripsPage({super.key, required this.api}); final ApiClient api; @override State<TripsPage> createState() => _TripsPageState(); }
class _TripsPageState extends State<TripsPage> {
  late Future<List<dynamic>> cityFuture = widget.api.cities(); Future<List<dynamic>>? tripFuture;
  int? originId, destinationId;
  void search() => setState(() => tripFuture = widget.api.trips(origin: originId, destination: destinationId));
  @override Widget build(BuildContext context) => Column(children: [
    Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: FutureBuilder<List<dynamic>>(future: cityFuture, builder: (context, snapshot) {
      if (snapshot.hasError) return Text('${AppLocalizations.of(context)!.couldNotLoadCities}: ${snapshot.error}');
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final cities = snapshot.data!.map((e) => Map<String, dynamic>.from(e)).toList();
      return Column(children: [DropdownButtonFormField<int?>(value: originId, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.fromLabel, border: OutlineInputBorder()), items: [DropdownMenuItem(value: null, child: Text(AppLocalizations.of(context)!.anyOrigin)), ...cities.map((c) => DropdownMenuItem<int?>(value: c['id'] as int, child: Text(c['name'] as String)))], onChanged: (v) => setState(() => originId = v)), const SizedBox(height: 10), DropdownButtonFormField<int?>(value: destinationId, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.toLabel, border: OutlineInputBorder()), items: [DropdownMenuItem(value: null, child: Text(AppLocalizations.of(context)!.anyDestination)), ...cities.map((c) => DropdownMenuItem<int?>(value: c['id'] as int, child: Text(c['name'] as String)))], onChanged: (v) => setState(() => destinationId = v)), const SizedBox(height: 10), SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: search, icon: const Icon(Icons.search), label: Text(AppLocalizations.of(context)!.searchBuses)))]);
    })),
    Expanded(child: tripFuture == null ? Center(child: Text(AppLocalizations.of(context)!.chooseRoutePrompt)) : FutureBuilder<List<dynamic>>(future: tripFuture, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Text('${AppLocalizations.of(context)!.couldNotSearchTrips}: ${snapshot.error}'));
      final trips = snapshot.data ?? []; if (trips.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.noUpcomingTrips));
      return RefreshIndicator(onRefresh: () async => search(), child: ListView.builder(itemCount: trips.length, itemBuilder: (context, i) {
        final t = Map<String, dynamic>.from(trips[i]); final fare = (t['fare_minor'] as num).toInt() / 100;
        return Card(margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: ListTile(leading: const CircleAvatar(child: Icon(Icons.directions_bus)), title: Text('${t['origin_city']} → ${t['destination_city']}', style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text('${t['origin_station']} → ${t['destination_station']}\n${DateFormat('EEE, d MMM • HH:mm').format(DateTime.parse(t['departure_at']).toLocal())}\n${t['vehicle_type']} • ${t['seat_capacity']} seats'), isThreeLine: true, trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Text('${t['currency']} ${fare.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, color: brandGreen)), Text(AppLocalizations.of(context)!.perSeat, style: const TextStyle(fontSize: 11))]), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SeatSelectionPage(api: widget.api, trip: t))).then((_) { if (mounted) search(); })));
      }));
    }))
  ]);
}

class SeatSelectionPage extends StatefulWidget { const SeatSelectionPage({super.key, required this.api, required this.trip}); final ApiClient api; final Map<String, dynamic> trip; @override State<SeatSelectionPage> createState() => _SeatSelectionPageState(); }
class _SeatSelectionPageState extends State<SeatSelectionPage> {
  late Future<Map<String, dynamic>> future = widget.api.seats(widget.trip['id']); String? selected; String? bookingKey; bool busy = false; String? message;
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text(AppLocalizations.of(context)!.chooseSeat)), body: FutureBuilder<Map<String, dynamic>>(future: future, builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
    if (snapshot.hasError) return Center(child: Text('${AppLocalizations.of(context)!.couldNotLoadSeats}: ${snapshot.error}'));
    final seats = (snapshot.data!['items'] as List).map((e) => Map<String, dynamic>.from(e)).toList(); final trip = Map<String, dynamic>.from(snapshot.data!['trip']);
    return Column(children: [Padding(padding: const EdgeInsets.all(16), child: Text('${widget.trip['origin_city']} → ${widget.trip['destination_city']}\n${DateFormat('EEE, d MMM • HH:mm').format(DateTime.parse(trip['departure_at']).toLocal())}', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [Legend(color: brandGreen, text: AppLocalizations.of(context)!.available), const SizedBox(width: 16), Legend(color: Colors.grey, text: AppLocalizations.of(context)!.reserved), const SizedBox(width: 16), Legend(color: Colors.orange, text: AppLocalizations.of(context)!.selected)]),
      Expanded(child: GridView.builder(padding: const EdgeInsets.all(20), gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: 1.2), itemCount: seats.length, itemBuilder: (context, i) {
        final seat = seats[i]; final id = seat['id'] as String; final available = seat['available'] == true; final isSelected = selected == id;
        return InkWell(onTap: available ? () => setState(() { selected = isSelected ? null : id; bookingKey = isSelected ? null : (bookingKey ?? const Uuid().v4()); message = null; }) : null, child: Container(decoration: BoxDecoration(color: !available ? Colors.grey.shade300 : isSelected ? Colors.orange : Colors.green.shade50, border: Border.all(color: isSelected ? Colors.orange : brandGreen), borderRadius: BorderRadius.circular(12)), child: Center(child: Text(seat['seat_code'].toString(), style: TextStyle(fontWeight: FontWeight.bold, color: !available ? Colors.grey.shade700 : brandGreen)))));
      })),
      if (message != null) Padding(padding: const EdgeInsets.all(8), child: Text(message!, textAlign: TextAlign.center, style: const TextStyle(color: brandGreen))),
      Padding(padding: const EdgeInsets.all(16), child: SizedBox(width: double.infinity, child: FilledButton(onPressed: selected == null || busy ? null : () async {
        setState(() { busy = true; message = null; });
        try { final result = await widget.api.book(widget.trip['id'], selected!, bookingKey!); if (!mounted) return; setState(() => message = 'Seat reserved. Booking ${result['id']} is ${result['status']}. This is a temporary 10-minute hold; payment is not yet enabled, so no travel ticket has been issued.'); }
        catch (e) { if (mounted) setState(() => message = 'Could not reserve this seat: $e'); }
        finally { if (mounted) setState(() { busy = false; if (message != null && message!.startsWith('Seat reserved.')) { selected = null; bookingKey = null; } future = widget.api.seats(widget.trip['id']); }); }
      }, child: Text(busy ? AppLocalizations.of(context)!.reserving : AppLocalizations.of(context)!.reserveSelectedSeat)))),
      Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: Text(AppLocalizations.of(context)!.seatAvailabilityNotice, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54)))
    ]);
  }));
}

class Legend extends StatelessWidget { const Legend({super.key, required this.color, required this.text}); final Color color; final String text; @override Widget build(BuildContext context) => Row(children: [Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))), const SizedBox(width: 5), Text(text, style: const TextStyle(fontSize: 12))]); }

class BookingsPage extends StatefulWidget { const BookingsPage({super.key, required this.api}); final ApiClient api; @override State<BookingsPage> createState() => _BookingsPageState(); }
class _BookingsPageState extends State<BookingsPage> {
  late Future<List<dynamic>> future = widget.api.bookings();
  late Future<List<dynamic>> providersFuture = widget.api.paymentProviders();
  late Future<Map<String, dynamic>> methodsFuture = widget.api.paymentMethods();
  late Future<List<dynamic>> remindersFuture = widget.api.tripReminders();
  late Future<Map<String, dynamic>> walletFuture = widget.api.wallet();
  final Set<String> cancelling = {};
  final Set<String> requestingCancellation = {};

  Future<void> refresh() async {
    setState(() { future = widget.api.bookings(); providersFuture = widget.api.paymentProviders(); methodsFuture = widget.api.paymentMethods(); remindersFuture = widget.api.tripReminders(); walletFuture = widget.api.wallet(); });
    await future;
  }

  Future<void> cancel(Map<String, dynamic> booking) async {
    final id = booking['id'].toString();
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(AppLocalizations.of(context)!.cancelSeatHoldTitle),
      content: Text(AppLocalizations.of(context)!.cancelSeatHoldMessage),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppLocalizations.of(context)!.keepBooking)), FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(AppLocalizations.of(context)!.cancelHold))],
    ));
    if (confirmed != true || !mounted) return;
    setState(() => cancelling.add(id));
    try {
      await widget.api.cancelBooking(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.seatHoldCancelled)));
      setState(() => future = widget.api.bookings());
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.couldNotCancelBooking}: $e')));
    } finally { if (mounted) setState(() => cancelling.remove(id)); }
  }

  Future<void> requestCancellation(Map<String, dynamic> booking) async {
    final id = booking['id'].toString();
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: Text(AppLocalizations.of(context)!.requestBookingCancellation),
      content: TextField(
        controller: reasonController,
        minLines: 2,
        maxLines: 4,
        maxLength: 1000,
        decoration: InputDecoration(
          labelText: AppLocalizations.of(context)!.cancellationReason,
          hintText: AppLocalizations.of(context)!.cancellationReasonHint,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(AppLocalizations.of(context)!.keepBooking)),
        FilledButton(onPressed: () {
          final value = reasonController.text.trim();
          if (value.length >= 3) Navigator.pop(context, value);
        }, child: Text(AppLocalizations.of(context)!.submitRequest)),
      ],
    ));
    reasonController.dispose();
    if (reason == null || !mounted) return;
    setState(() => requestingCancellation.add(id));
    try {
      await widget.api.requestBookingCancellation(id, reason);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.cancellationRequestSubmitted)));
      setState(() => future = widget.api.bookings());
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.cancellationRequestError}: $e')));
    } finally {
      if (mounted) setState(() => requestingCancellation.remove(id));
    }
  }

  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [Text('${AppLocalizations.of(context)!.couldNotLoadBookings}: ${snapshot.error}'), const SizedBox(height: 12), OutlinedButton(onPressed: () => setState(() => future = widget.api.bookings()), child: Text(AppLocalizations.of(context)!.tryAgain))])));
      final items = snapshot.data ?? [];
      return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(10), children: [
        FutureBuilder<Map<String, dynamic>>(future: methodsFuture, builder: (context, methodSnapshot) {
          if (methodSnapshot.hasError) return Card(child: ListTile(leading: const Icon(Icons.lock_outline, color: Colors.orange), title: Text(AppLocalizations.of(context)!.paymentMethodsUnavailable), subtitle: Text(AppLocalizations.of(context)!.refreshToCheckSetup)));
          if (!methodSnapshot.hasData) return const LinearProgressIndicator();
          final data = methodSnapshot.data!;
          final methods = (data['items'] as List<dynamic>? ?? const []).map((raw) => Map<String, dynamic>.from(raw as Map)).toList();
          return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Icon(Icons.account_balance_wallet_outlined, color: brandGreen), const SizedBox(width: 8), Text(AppLocalizations.of(context)!.paymentOptions, style: const TextStyle(fontWeight: FontWeight.bold))]),
            const SizedBox(height: 6),
            ...methods.map((method) => ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.lock_outline, color: Colors.orange), title: Text(method['name']?.toString() ?? method['code'].toString()), subtitle: Text(method['note']?.toString() ?? AppLocalizations.of(context)!.setupRequired), trailing: Chip(label: Text(method['enabled'] == true ? AppLocalizations.of(context)!.available : AppLocalizations.of(context)!.disabled)))),
            Text(AppLocalizations.of(context)!.paymentSafetyNotice, style: const TextStyle(fontSize: 12, color: Colors.black54)), 
          ])));
        }),
        FutureBuilder<List<dynamic>>(future: providersFuture, builder: (context, providerSnapshot) {
          if (providerSnapshot.hasError) return Card(child: ListTile(leading: const Icon(Icons.info_outline), title: Text(AppLocalizations.of(context)!.paymentAvailabilityError), subtitle: Text(AppLocalizations.of(context)!.refreshBeforePayment)));
          if (!providerSnapshot.hasData) return const LinearProgressIndicator();
          final names = providerSnapshot.data!;
          return Card(child: ListTile(leading: Icon(names.isEmpty ? Icons.lock_outline : Icons.payment, color: names.isEmpty ? Colors.orange : brandGreen), title: Text(names.isEmpty ? AppLocalizations.of(context)!.onlinePaymentsDisabled : AppLocalizations.of(context)!.paymentMethodsAvailable), subtitle: Text(names.isEmpty ? AppLocalizations.of(context)!.noPaymentProvider : names.join(' • '))));
        }),
        FutureBuilder<Map<String, dynamic>>(future: walletFuture, builder: (context, walletSnapshot) {
          if (walletSnapshot.hasError) return const SizedBox.shrink();
          if (!walletSnapshot.hasData) return const SizedBox.shrink();
          final wallet = walletSnapshot.data!;
          final balance = ((wallet['balance_minor'] as num? ?? 0) / 100).toStringAsFixed(2);
          return Card(child: ListTile(
            leading: const Icon(Icons.account_balance_wallet_outlined, color: brandGreen),
            title: Text(AppLocalizations.of(context)!.wallet),
            subtitle: Text('${wallet['currency']} $balance ${AppLocalizations.of(context)!.availableBalance}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => WalletPage(api: widget.api))),
          ));
        }),
        FutureBuilder<List<dynamic>>(future: remindersFuture, builder: (context, reminderSnapshot) {
          if (reminderSnapshot.hasError) return Card(child: ListTile(leading: const Icon(Icons.notifications_none), title: Text(AppLocalizations.of(context)!.tripRemindersUnavailable), subtitle: Text(AppLocalizations.of(context)!.reminderMigrationNotice)));
          if (!reminderSnapshot.hasData || reminderSnapshot.data!.isEmpty) return const SizedBox.shrink();
          final reminders = reminderSnapshot.data!;
          return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Icon(Icons.notifications_active_outlined, color: brandGreen), const SizedBox(width: 8), Text(AppLocalizations.of(context)!.scheduledTripReminders, style: const TextStyle(fontWeight: FontWeight.bold))]),
            const SizedBox(height: 6),
            ...reminders.map((raw) { final r = Map<String,dynamic>.from(raw); final sent = r['sent_at'] != null; final kind = r['reminder_kind'] == '24_hours' ? AppLocalizations.of(context)!.reminder24Hours : AppLocalizations.of(context)!.reminder2Hours; final when = DateFormat('EEE, d MMM • HH:mm').format(DateTime.parse(r['scheduled_for']).toLocal()); return ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(sent ? Icons.check_circle_outline : Icons.schedule, color: sent ? brandGreen : Colors.orange), title: Text(kind), subtitle: Text('${r['origin_city'] ?? AppLocalizations.of(context)!.origin} → ${r['destination_city'] ?? AppLocalizations.of(context)!.destination}\n$when'), trailing: Text(sent ? AppLocalizations.of(context)!.sent : AppLocalizations.of(context)!.scheduled, style: const TextStyle(fontSize: 11))); }),
          ])));
        }),
        if (items.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 28), child: Center(child: Text(AppLocalizations.of(context)!.noBookingsYet))),
        ...items.map((e) {
          final b = Map<String, dynamic>.from(e);
          final expired = b['hold_expired'] == true;
          final pending = b['status'] == 'pending' && !expired;
          final rawStatus = b['status']?.toString() ?? '';
          final statusLabel = rawStatus == 'pending' ? AppLocalizations.of(context)!.bookingPending : rawStatus == 'confirmed' ? AppLocalizations.of(context)!.bookingConfirmed : (rawStatus == 'cancelled' || rawStatus == 'canceled') ? AppLocalizations.of(context)!.bookingCancelled : rawStatus == 'refunded' ? AppLocalizations.of(context)!.bookingRefunded : rawStatus;
          final amount = ((b['amount_minor'] as num) / 100).toStringAsFixed(2);
          final departure = b['departure_at'] == null ? AppLocalizations.of(context)!.departureUnavailable : DateFormat('EEE, d MMM • HH:mm').format(DateTime.parse(b['departure_at']).toLocal());
          return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Icon(Icons.event_seat, color: brandGreen), const SizedBox(width: 8), Expanded(child: Text('${AppLocalizations.of(context)!.seatLabel} ${b['seat_code'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.bold))), Chip(label: Text(expired ? AppLocalizations.of(context)!.expired : statusLabel))]),
            Text(departure), Text('${b['currency']} $amount'),
            Text('${AppLocalizations.of(context)!.bookingLabel} ${b['id']}', style: const TextStyle(fontSize: 11, color: Colors.black54)),
            if (b['status'] == 'refunded')
              Text(AppLocalizations.of(context)!.refundRecorded, style: const TextStyle(color: brandGreen, fontWeight: FontWeight.w600)),
            if (b['cancellation_refund_amount_minor'] != null)
              Text('${AppLocalizations.of(context)!.refundAmount}: ${b['currency']} ${b['cancellation_refund_amount_minor']} minor units'),
            if (b['cancellation_refund_reference'] != null)
              Text('${AppLocalizations.of(context)!.refundReference}: ${b['cancellation_refund_reference']}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
            if (b['status'] == 'confirmed') Wrap(alignment: WrapAlignment.end, children: [TextButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => IncidentReportPage(api: widget.api, tripId: b['trip_id'].toString()))), icon: const Icon(Icons.sos_outlined), label: Text(AppLocalizations.of(context)!.reportIncident)), TextButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BookingChatPage(api: widget.api, bookingId: b['id'].toString()))), icon: const Icon(Icons.chat_bubble_outline), label: Text(AppLocalizations.of(context)!.messageDriver)), TextButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PassengerTrackingPage(api: widget.api, bookingId: b['id'].toString()))), icon: const Icon(Icons.map_outlined), label: Text(AppLocalizations.of(context)!.trackBus))]),
            if (b['status'] == 'confirmed' && (b['cancellation_request_status'] == 'requested' || b['cancellation_request_status'] == 'approved'))
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(
                b['cancellation_request_status'] == 'requested' ? AppLocalizations.of(context)!.cancellationAwaitingReview : AppLocalizations.of(context)!.cancellationApprovedPendingRefund,
                style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.w600),
              )),
            if (b['status'] == 'confirmed' && b['cancellation_request_status'] == 'completed')
              Text(AppLocalizations.of(context)!.refundRecorded, style: const TextStyle(color: brandGreen, fontWeight: FontWeight.w600)),
            if (b['status'] == 'confirmed' && (b['cancellation_request_status'] == null || b['cancellation_request_status'] == 'rejected'))
              Align(alignment: Alignment.centerRight, child: TextButton.icon(
                onPressed: requestingCancellation.contains(b['id'].toString()) ? null : () => requestCancellation(b),
                icon: requestingCancellation.contains(b['id'].toString())
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.assignment_return_outlined),
                label: Text(b['cancellation_request_status'] == 'rejected' ? AppLocalizations.of(context)!.requestAgain : AppLocalizations.of(context)!.requestCancellationRefund),
              )),
            if (pending) Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: cancelling.contains(b['id'].toString()) ? null : () => cancel(b), icon: cancelling.contains(b['id'].toString()) ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.cancel_outlined), label: Text(AppLocalizations.of(context)!.cancelSeatHold))),
            if (pending) FutureBuilder<Map<String, dynamic>>(future: methodsFuture, builder: (context, methodsSnapshot) {
              final methods = (methodsSnapshot.data?['items'] as List<dynamic>? ?? const []).map((raw) => Map<String, dynamic>.from(raw as Map));
              final available = methods.any((method) => method['code'] == 'bank_transfer' && method['enabled'] == true);
              if (!available) return const SizedBox.shrink();
              final instructions = methodsSnapshot.data?['bank_transfer_instructions'] as Map<String, dynamic>?;
              return Align(alignment: Alignment.centerRight, child: FilledButton.tonalIcon(
                onPressed: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => PassengerBankTransferPage(api: widget.api, booking: b, instructions: instructions ?? const {})));
                  if (mounted) refresh();
                },
                icon: const Icon(Icons.account_balance),
                label: Text(AppLocalizations.of(context)!.submitBankTransfer),
              ));
            }),
            if (expired) Text(AppLocalizations.of(context)!.expiredHoldNotice, style: const TextStyle(color: Colors.orange, fontSize: 12)),
          ])));
        }),
      ]));
    },
  );
}

const ethiopianSendingBanks = <String>[
  'Abay Bank S.C.',
  'Addis International Bank S.C.',
  'Ahadu Bank S.C.',
  'Amhara Bank S.C.',
  'Anbesa Bank S.C.',
  'Awash Bank S.C.',
  'Bank of Abyssinia S.C.',
  'Berhan Bank S.C.',
  'Bunna Bank S.C.',
  'Commercial Bank of Ethiopia',
  'Cooperative Bank of Oromia S.C.',
  'Dashen Bank S.C.',
  'Debub Global Bank S.C.',
  'Development Bank of Ethiopia',
  'Enat Bank S.C.',
  'Gadaa Bank S.C.',
  'Goh Betoch Bank S.C.',
  'Global Bank Ethiopia S.C.',
  'Hibret Bank S.C.',
  'Hijra Bank S.C.',
  'Lion International Bank S.C.',
  'Nib International Bank S.C.',
  'Omo Bank S.C.',
  'Oromia Bank S.C.',
  'Rammis Bank S.C.',
  'Shabelle Bank S.C.',
  'Sidama Bank S.C.',
  'Siket Bank S.C.',
  'Siinqee Bank S.C.',
  'Tsehay Bank S.C.',
  'Tsedey Bank S.C.',
  'Wegagen Bank S.C.',
  'ZamZam Bank S.C.',
  'Zemen Bank S.C.',
  'Other / not listed',
];

class PassengerBankTransferPage extends StatefulWidget {
  const PassengerBankTransferPage({super.key, required this.api, required this.booking, required this.instructions});
  final ApiClient api;
  final Map<String, dynamic> booking;
  final Map<String, dynamic> instructions;
  @override State<PassengerBankTransferPage> createState() => _PassengerBankTransferPageState();
}
class _PassengerBankTransferPageState extends State<PassengerBankTransferPage> {
  final reference = TextEditingController();
  final senderName = TextEditingController();
  final last4 = TextEditingController();
  final otherSendingBank = TextEditingController();
  String? selectedSendingBank;
  final picker = ImagePicker();
  bool busy = false, proofBusy = false, proofAttached = false, objectUploaded = false;
  String? error, submissionId, operatorId, pendingObjectPath;
  XFile? selectedProof;

  @override void dispose() {
    reference.dispose();
    senderName.dispose();
    last4.dispose();
    otherSendingBank.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final senderBankName = selectedSendingBank == 'Other / not listed'
        ? otherSendingBank.text.trim()
        : (selectedSendingBank ?? '');
    if (reference.text.trim().length < 6 || senderName.text.trim().length < 2 ||
        senderBankName.length < 2 ||
        !RegExp(r'^[0-9]{4}
      setState(() => error = AppLocalizations.of(context)!.validTransferDetails);
      return;
    }
    final bookingId = widget.booking['id'].toString();
    final transferReference = reference.text.trim();
    // A stable key lets the backend recover the same submission after a timeout,
    // app restart, or a repeated tap for this booking and bank reference.
    final idempotencyKey = const Uuid().v5(
      Uuid.NAMESPACE_URL,
      'ethio-bus-bank-transfer:$bookingId:$transferReference',
    );
    setState(() { busy = true; error = null; });
    try {
      final result = await widget.api.submitBankTransfer(
        bookingId: bookingId,
        reference: transferReference,
        senderName: senderName.text.trim(),
        senderBankName: senderBankName,
        accountLast4: last4.text.trim(),
        idempotencyKey: idempotencyKey,
      );
      if (!mounted) return;
      setState(() {
        submissionId = result['id']?.toString();
        operatorId = result['operator_id']?.toString();
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context)!.transferSubmittedNotice),
      ));
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseProof() async {
    try {
      final file = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 78,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (file == null || !mounted) return;
      final ext = file.name.split('.').last.toLowerCase();
      if (!{'jpg', 'jpeg', 'png', 'webp'}.contains(ext)) {
        setState(() => error = AppLocalizations.of(context)!.chooseImageFormat);
        return;
      }
      setState(() { selectedProof = file; error = null; pendingObjectPath = null; objectUploaded = false; });
    } catch (e) {
      if (mounted) setState(() => error = '${AppLocalizations.of(context)!.couldNotSelectImage}: $e');
    }
  }

  Future<void> uploadProof() async {
    final file = selectedProof;
    final submission = submissionId;
    final operator = operatorId;
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (file == null || submission == null || operator == null || userId == null) return;
    setState(() { proofBusy = true; error = null; });
    try {
      final ext = file.name.split('.').last.toLowerCase();
      final mime = ext == 'png' ? 'image/png' : ext == 'webp' ? 'image/webp' : 'image/jpeg';
      final objectPath = pendingObjectPath ?? '$userId/$operator/${widget.booking['id']}/${const Uuid().v4()}.$ext';
      pendingObjectPath = objectPath;
      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) throw Exception(AppLocalizations.of(context)!.imageSizeLimit);
      if (!objectUploaded) {
        await Supabase.instance.client.storage.from('bank-transfer-proofs').uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(contentType: mime, upsert: false),
        );
        objectUploaded = true;
      }
      await widget.api.attachBankTransferProof(submission, objectPath);
      if (!mounted) return;
      setState(() => proofAttached = true);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.privateProofUploaded)));
    } catch (e) {
      if (mounted) setState(() => error = '${AppLocalizations.of(context)!.proofUploadFailed}: $e');
    } finally {
      if (mounted) setState(() => proofBusy = false);
    }
  }

  @override Widget build(BuildContext context) {
    final amount = ((widget.booking['amount_minor'] as num) / 100).toStringAsFixed(2);
    final submitted = submissionId != null;
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context)!.bankTransfer)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(AppLocalizations.of(context)!.officialReceivingAccount, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text('${AppLocalizations.of(context)!.bankLabel}: ${widget.instructions['bank_name'] ?? AppLocalizations.of(context)!.notConfigured}'),
          Text('${AppLocalizations.of(context)!.accountNameLabel}: ${widget.instructions['account_name'] ?? AppLocalizations.of(context)!.notConfigured}'),
          SelectableText('${AppLocalizations.of(context)!.accountNumberLabel}: ${widget.instructions['account_number'] ?? AppLocalizations.of(context)!.notConfigured}'),
          Text('${AppLocalizations.of(context)!.amountLabel}: ${widget.booking['currency']} $amount', style: const TextStyle(fontWeight: FontWeight.bold)),
        ]))),
        const SizedBox(height: 10),
        Text(AppLocalizations.of(context)!.bankTransferInstructions),
        if (!submitted) ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            value: selectedSendingBank,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Sending bank', border: OutlineInputBorder()),
            items: ethiopianSendingBanks.map((bank) => DropdownMenuItem<String>(
              value: bank,
              child: Text(bank, overflow: TextOverflow.ellipsis),
            )).toList(),
            onChanged: (value) => setState(() => selectedSendingBank = value),
          ),
          if (selectedSendingBank == 'Other / not listed') ...[
            const SizedBox(height: 12),
            TextField(
              controller: otherSendingBank,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Enter Ethiopian bank name', border: OutlineInputBorder()),
            ),
          ],
          const SizedBox(height: 12),
          TextField(controller: reference, maxLength: 100, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.bankTransactionReference, border: const OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: senderName, maxLength: 120, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.sendingAccountName, border: const OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: last4, keyboardType: TextInputType.number, maxLength: 4, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.sendingAccountLastFour, border: const OutlineInputBorder())),
          FilledButton.icon(onPressed: busy ? null : submit, icon: const Icon(Icons.send), label: Text(busy ? AppLocalizations.of(context)!.submitting : AppLocalizations.of(context)!.submitTransferDetails)),
        ] else ...[
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.check_circle_outline, color: brandGreen),
            title: Text(AppLocalizations.of(context)!.transferSubmittedForReview),
            subtitle: Text(AppLocalizations.of(context)!.bookingStillPending),
          ),
          if (proofAttached)
            ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.verified, color: brandGreen), title: Text(AppLocalizations.of(context)!.privateProofAttached))
          else ...[
            OutlinedButton.icon(
              onPressed: proofBusy ? null : chooseProof,
              icon: const Icon(Icons.image_outlined),
              label: Text(selectedProof == null ? AppLocalizations.of(context)!.choosePaymentReceipt : AppLocalizations.of(context)!.changeSelectedImage),
            ),
            if (selectedProof != null) Text('${AppLocalizations.of(context)!.selectedFile}: ${selectedProof!.name}', style: const TextStyle(fontSize: 12)),
            FilledButton.icon(
              onPressed: proofBusy || selectedProof == null ? null : uploadProof,
              icon: proofBusy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.cloud_upload_outlined),
              label: Text(proofBusy ? AppLocalizations.of(context)!.uploadingPrivately : AppLocalizations.of(context)!.uploadProofImage),
            ),
          ],
          OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(AppLocalizations.of(context)!.done)),
        ],
        if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(error!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 10),
        Text(AppLocalizations.of(context)!.receiptEvidenceNotice, style: const TextStyle(fontSize: 12, color: Colors.black54)), 
      ]),
    );
  }
}

class TicketsPage extends StatefulWidget { const TicketsPage({super.key, required this.api}); final ApiClient api; @override State<TicketsPage> createState() => _TicketsPageState(); }
class _TicketsPageState extends State<TicketsPage> { late Future<List<dynamic>> future = widget.api.tickets(); @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
  if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator()); if (snapshot.hasError) return Center(child: Text('${AppLocalizations.of(context)!.couldNotLoadTickets}: ${snapshot.error}'));
  final items = snapshot.data ?? []; if (items.isEmpty) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(AppLocalizations.of(context)!.noTicketsYet)));
  return RefreshIndicator(onRefresh: () async => setState(() => future = widget.api.tickets()), child: ListView(children: items.map((e) { final t = Map<String, dynamic>.from(e); return Card(margin: const EdgeInsets.all(12), child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [Text('${AppLocalizations.of(context)!.ticketCodeLabel} • ${t['public_ticket_code']}', style: const TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 8), if (t['revoked_at'] == null) QrImageView(data: t['qr_payload'], version: QrVersions.auto, size: 190) else Text(AppLocalizations.of(context)!.ticketRevoked, style: const TextStyle(color: Colors.red)), Text('${AppLocalizations.of(context)!.seatLabel} ${t['seat_code'] ?? '—'} • ${t['currency']} ${((t['amount_minor'] as num) / 100).toStringAsFixed(2)}'), Text('${AppLocalizations.of(context)!.departureLabel}: ${t['departure_at'] ?? '—'}'), Text(AppLocalizations.of(context)!.keepQrPrivate, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))]))); }).toList()));
}); }


class NotificationsPage extends StatefulWidget { const NotificationsPage({super.key, required this.api}); final ApiClient api; @override State<NotificationsPage> createState() => _NotificationsPageState(); }
class _NotificationsPageState extends State<NotificationsPage> {
  late Future<List<dynamic>> future = widget.api.notifications();
  Future<void> refresh() async { final next = widget.api.notifications(); setState(() => future = next); await next; }
  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
    if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('${AppLocalizations.of(context)!.alertsLoadError}: ${snapshot.error}'), OutlinedButton(onPressed: refresh, child: Text(AppLocalizations.of(context)!.retry))]));
    final items = snapshot.data ?? [];
    if (items.isEmpty) return RefreshIndicator(onRefresh: refresh, child: ListView(children: [const SizedBox(height: 180), Center(child: Text(AppLocalizations.of(context)!.alertsEmpty))]));
    return RefreshIndicator(onRefresh: refresh, child: ListView(children: items.map((raw) { final n = Map<String, dynamic>.from(raw); final read = n['read_at'] != null; return Card(child: ListTile(leading: Icon(read ? Icons.notifications_none : Icons.notifications_active, color: read ? Colors.grey : brandGreen), title: Text(n['title'] ?? AppLocalizations.of(context)!.notification, style: TextStyle(fontWeight: read ? FontWeight.normal : FontWeight.bold)), subtitle: Text('${n['body'] ?? ''}\n${n['created_at'] ?? ''}'), isThreeLine: true, onTap: read ? null : () async { try { await widget.api.markNotificationRead(n['id'].toString()); await refresh(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.alertUpdateError}: $e'))); } })); }).toList()));
  });
}

class PassengerTrackingPage extends StatefulWidget {
  const PassengerTrackingPage({super.key, required this.api, required this.bookingId});
  final ApiClient api;
  final String bookingId;
  @override State<PassengerTrackingPage> createState() => _PassengerTrackingPageState();
}

class _PassengerTrackingPageState extends State<PassengerTrackingPage> {
  late Future<Map<String, dynamic>> future = widget.api.tracking(widget.bookingId);
  Timer? timer;
  @override void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => future = widget.api.tracking(widget.bookingId));
    });
  }
  @override void dispose() { timer?.cancel(); super.dispose(); }
  Future<void> refresh() async { final next = widget.api.tracking(widget.bookingId); setState(() => future = next); await next; }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.liveBusTracking), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<Map<String, dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${AppLocalizations.of(context)!.trackingUnavailable}: ${snapshot.error}')));
      final data = snapshot.data!;
      final lat = (data['latitude'] as num?)?.toDouble();
      final lon = (data['longitude'] as num?)?.toDouble();
      final fresh = data['location_is_fresh'] == true;
      final hasPoint = lat != null && lon != null;
      final point = hasPoint ? LatLng(lat, lon) : const LatLng(9.03, 38.74);
      return ListView(padding: const EdgeInsets.all(16), children: [
        Text('${data['origin_city']} → ${data['destination_city']}', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [Chip(label: Text('${AppLocalizations.of(context)!.trip}: ${data['trip_status']}')), Chip(avatar: Icon(fresh ? Icons.wifi : Icons.wifi_off, size: 16), label: Text(!hasPoint ? AppLocalizations.of(context)!.waitingForDriverGps : fresh ? AppLocalizations.of(context)!.locationLive : AppLocalizations.of(context)!.locationStale))]),
        const SizedBox(height: 12),
        SizedBox(height: 360, child: ClipRRect(borderRadius: BorderRadius.circular(14), child: FlutterMap(
          options: MapOptions(initialCenter: point, initialZoom: hasPoint ? 13 : 6),
          children: [
            TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'org.ethiobus.passenger'),
            if (hasPoint) MarkerLayer(markers: [Marker(point: point, width: 56, height: 56, child: const Icon(Icons.directions_bus, size: 42, color: brandGreen))]),
            RichAttributionWidget(attributions: [TextSourceAttribution('© OpenStreetMap contributors', onTap: () {})]),
          ],
        ))),
        const SizedBox(height: 12),
        if (!hasPoint) Text(AppLocalizations.of(context)!.driverGpsMissing),
        if (hasPoint) Text('${AppLocalizations.of(context)!.lastGpsUpdate}: ${data['location_recorded_at'] ?? data['location_captured_at'] ?? 'Unknown'}'),
        Text('${AppLocalizations.of(context)!.tripStatus}: ${data['trip_status']}'),
        if (data['arrival_estimate_at'] != null) Text('${AppLocalizations.of(context)!.scheduledArrivalEstimate}: ${data['arrival_estimate_at']}'),
        Text(AppLocalizations.of(context)!.trackingRefreshNotice, style: const TextStyle(fontSize: 12, color: Colors.black54)), 
      ]);
    }),
  );
}


class IncidentReportPage extends StatefulWidget {
  const IncidentReportPage({super.key, required this.api, required this.tripId});
  final dynamic api;
  final String tripId;
  @override State<IncidentReportPage> createState() => _IncidentReportPageState();
}
class _IncidentReportPageState extends State<IncidentReportPage> {
  final description = TextEditingController();
  String category = 'safety', severity = 'high';
  bool sending = false, attachLocation = true, locating = false;
  String? error;
  @override void dispose() { description.dispose(); super.dispose(); }
  Future<Position?> _currentPosition() async {
    if (!attachLocation) return null;
    setState(() => locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw Exception(AppLocalizations.of(context)!.locationServicesOff);
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) throw Exception(AppLocalizations.of(context)!.locationPermissionMissing);
      return await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)));
    } finally { if (mounted) setState(() => locating = false); }
  }
  Future<void> submit() async {
    if (description.text.trim().length < 5) { setState(() => error = AppLocalizations.of(context)!.describeIncidentMin); return; }
    setState(() { sending = true; error = null; });
    try {
      Position? position;
      try { position = await _currentPosition(); } catch (locationError) { if (mounted) setState(() => error = locationError.toString().replaceFirst('Exception: ', '')); }
      await widget.api.reportIncident(widget.tripId, category, severity, description.text.trim(), latitude: position?.latitude, longitude: position?.longitude);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.incidentSubmitted)));
      Navigator.pop(context);
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => sending = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.reportSafetyIncident), actions: [TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MyIncidentsPage(api: widget.api))), child: Text(AppLocalizations.of(context)!.myReports))]),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('${AppLocalizations.of(context)!.trip}: ${widget.tripId}', style: const TextStyle(fontSize: 12, color: Colors.black54)), 
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(value: category, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.incidentType, border: const OutlineInputBorder()),
        items: [DropdownMenuItem(value:'medical',child:Text(AppLocalizations.of(context)!.medicalEmergency)),DropdownMenuItem(value:'accident',child:Text(AppLocalizations.of(context)!.accident)),DropdownMenuItem(value:'safety',child:Text(AppLocalizations.of(context)!.safetyConcern)),DropdownMenuItem(value:'vehicle_breakdown',child:Text(AppLocalizations.of(context)!.vehicleBreakdown)),DropdownMenuItem(value:'road_hazard',child:Text(AppLocalizations.of(context)!.roadHazard)),DropdownMenuItem(value:'other',child:Text(AppLocalizations.of(context)!.other))],
        onChanged: (v) => setState(() => category = v ?? category)),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(value: severity, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.severity, border: const OutlineInputBorder()),
        items: [DropdownMenuItem(value:'low',child:Text(AppLocalizations.of(context)!.low)),DropdownMenuItem(value:'medium',child:Text(AppLocalizations.of(context)!.medium)),DropdownMenuItem(value:'high',child:Text(AppLocalizations.of(context)!.high)),DropdownMenuItem(value:'critical',child:Text(AppLocalizations.of(context)!.critical))],
        onChanged: (v) => setState(() => severity = v ?? severity)),
      const SizedBox(height: 8),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: attachLocation, onChanged: sending ? null : (v) => setState(() => attachLocation = v), title: Text(AppLocalizations.of(context)!.attachGpsLocation), subtitle: Text(locating ? AppLocalizations.of(context)!.gettingLocation : AppLocalizations.of(context)!.optionalLocation)),
      const SizedBox(height: 8),
      TextField(controller: description, minLines: 4, maxLines: 7, maxLength: 2000, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.whatHappened, hintText: AppLocalizations.of(context)!.incidentDescriptionHint, border: const OutlineInputBorder())),
      if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(error!, style: const TextStyle(color: Colors.red))),
      FilledButton.icon(onPressed: sending || locating ? null : submit, icon: const Icon(Icons.sos), label: Text(sending ? AppLocalizations.of(context)!.submittingIncident : AppLocalizations.of(context)!.submitIncident)),
      const SizedBox(height: 10),
      Text(AppLocalizations.of(context)!.emergencyWarning, style: const TextStyle(fontSize: 12, color: Colors.black54)), 
    ]),
  );
}


class MyIncidentsPage extends StatefulWidget {
  const MyIncidentsPage({super.key, required this.api});
  final dynamic api;
  @override State<MyIncidentsPage> createState() => _MyIncidentsPageState();
}
class _MyIncidentsPageState extends State<MyIncidentsPage> {
  late Future<List<dynamic>> future = widget.api.myIncidents();
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.myIncidentReports), actions: [IconButton(onPressed: () => setState(() => future = widget.api.myIncidents()), icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Text('${AppLocalizations.of(context)!.couldNotLoadIncidentReports}: ${snapshot.error}'));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.myReportsEmpty));
      return ListView.builder(padding: const EdgeInsets.all(12), itemCount: items.length, itemBuilder: (context, i) {
        final item = Map<String,dynamic>.from(items[i]);
        return Card(child: ListTile(isThreeLine: true, leading: const Icon(Icons.health_and_safety_outlined),
          title: Text('${item['category']} • ${item['severity']}'), subtitle: Text('${item['description']}\n${AppLocalizations.of(context)!.incidentStatus}: ${item['status']}\n${item['resolution_note'] ?? ''}')));
      });
    }),
  );
}
class BookingChatPage extends StatefulWidget {
  const BookingChatPage({super.key, required this.api, required this.bookingId});
  final ApiClient api;
  final String bookingId;
  @override State<BookingChatPage> createState() => _BookingChatPageState();
}

class _BookingChatPageState extends State<BookingChatPage> {
  final composer = TextEditingController();
  late Future<List<dynamic>> future = widget.api.messages(widget.bookingId);
  Timer? refreshTimer;
  bool sending = false;
  final currentUserId = Supabase.instance.client.auth.currentUser?.id;

  @override void initState() {
    super.initState();
    refreshTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted && !sending) setState(() => future = widget.api.messages(widget.bookingId));
    });
  }
  @override void dispose() { refreshTimer?.cancel(); composer.dispose(); super.dispose(); }
  Future<void> refresh() async { final next = widget.api.messages(widget.bookingId); setState(() => future = next); await next; }
  Future<void> send() async {
    final body = composer.text.trim();
    if (body.isEmpty || sending) return;
    setState(() => sending = true);
    try {
      await widget.api.sendMessage(widget.bookingId, body);
      composer.clear();
      if (mounted) setState(() => future = widget.api.messages(widget.bookingId));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.messageNotSent}: $e')));
    } finally { if (mounted) setState(() => sending = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.messageDriver)),
    body: Column(children: [
      MaterialBanner(content: Text(AppLocalizations.of(context)!.chatSafetyNotice), actions: const [SizedBox.shrink()]),
      Expanded(child: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('${AppLocalizations.of(context)!.chatUnavailable}: ${snapshot.error}'), OutlinedButton(onPressed: refresh, child: Text(AppLocalizations.of(context)!.tryAgain))]));
        final items = snapshot.data ?? [];
        if (items.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.noChatMessages));
        return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(12), children: items.map((raw) {
          final m = Map<String, dynamic>.from(raw); final mine = m['sender_user_id'] == currentUserId;
          return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(
            constraints: const BoxConstraints(maxWidth: 320), margin: const EdgeInsets.symmetric(vertical: 5), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: mine ? const Color(0xffE2F3E8) : Colors.white, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [if (!mine) Text(m['sender_name'] ?? 'Driver', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)), Text(m['body'] ?? ''), Text(m['created_at']?.toString() ?? '', style: const TextStyle(fontSize: 10, color: Colors.black54))]),
          ));
        }).toList()));
      })),
      SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 12), child: Row(children: [Expanded(child: TextField(controller: composer, minLines: 1, maxLines: 4, maxLength: 2000, decoration: InputDecoration(hintText: AppLocalizations.of(context)!.writeTripMessage, border: const OutlineInputBorder(), counterText: ''))), const SizedBox(width: 8), IconButton.filled(onPressed: sending ? null : send, icon: sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send))]))),
    ]),
  );
}

class WalletPage extends StatefulWidget {
  const WalletPage({super.key, required this.api});
  final ApiClient api;
  @override State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> {
  late Future<Map<String, dynamic>> future = widget.api.wallet();

  Future<void> refresh() async {
    final next = widget.api.wallet();
    setState(() => future = next);
    await next;
  }

  @override Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${AppLocalizations.of(context)!.walletUnavailable}: ${snapshot.error}'),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: refresh, child: Text(AppLocalizations.of(context)!.tryAgain)),
      ])));
      final wallet = snapshot.data!;
      final balance = ((wallet['balance_minor'] as num? ?? 0) / 100).toStringAsFixed(2);
      final entries = List<dynamic>.from(wallet['entries'] ?? const []);
      return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(AppLocalizations.of(context)!.availableWalletBalance),
          const SizedBox(height: 8),
          Text('${wallet['currency']} $balance', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold, color: brandGreen)),
          const SizedBox(height: 8),
          Text(wallet['notice']?.toString() ?? AppLocalizations.of(context)!.walletFundingDisabled),
        ]))),
        const SizedBox(height: 16),
        Text(AppLocalizations.of(context)!.walletHistory, style: Theme.of(context).textTheme.titleLarge),
        if (entries.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(AppLocalizations.of(context)!.noWalletTransactions))),
        ...entries.map((raw) {
          final entry = Map<String, dynamic>.from(raw as Map);
          final amount = ((entry['amount_minor'] as num) / 100).toStringAsFixed(2);
          final credit = entry['direction'] == 'credit';
          final date = DateFormat.yMMMd().add_jm().format(DateTime.parse(entry['created_at']).toLocal());
          return Card(child: ListTile(
            leading: Icon(credit ? Icons.south_west : Icons.north_east, color: credit ? brandGreen : Colors.orange),
            title: Text('${credit ? '+' : '-'}${entry['currency']} $amount'),
            subtitle: Text('${entry['reference_type']} • ${entry['reference_id']}\n$date'),
          ));
        }),
        const SizedBox(height: 12),
        Text(AppLocalizations.of(context)!.walletServicesDisabled, style: const TextStyle(fontSize: 12, color: Colors.black54)),
      ]));
    },
  );
}


class CallCenterAssistancePage extends StatefulWidget {
  const CallCenterAssistancePage({super.key, required this.api});
  final ApiClient api;
  @override State<CallCenterAssistancePage> createState() => _CallCenterAssistancePageState();
}

class _CallCenterAssistancePageState extends State<CallCenterAssistancePage> {
  final noteController = TextEditingController();
  bool consent = false;
  bool bookingConsent = false;
  String? selectedTripId;
  late Future<List<dynamic>> tripOptions = widget.api.trips();
  late Future<List<dynamic>> requests = widget.api.myCallCenterRequests();
  bool submitting = false;

  @override
  void dispose() {
    noteController.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final next = widget.api.myCallCenterRequests();
    setState(() => requests = next);
    await next;
  }

  Future<void> submit() async {
    if (noteController.text.trim().length < 3 || !consent || (selectedTripId != null && !bookingConsent) || submitting) return;
    setState(() => submitting = true);
    try {
      await widget.api.createCallCenterRequest(noteController.text.trim(), consent, tripId: selectedTripId, bookingConsent: bookingConsent);
      noteController.clear();
      if (mounted) {
        setState(() { consent = false; bookingConsent = false; selectedTripId = null; requests = widget.api.myCallCenterRequests(); });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.assistanceRequestSubmitted)),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${AppLocalizations.of(context)!.couldNotSubmitRequest}: $e')),
      );
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(AppLocalizations.of(context)!.callCenterTitle, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      Text(AppLocalizations.of(context)!.callCenterIntro),
      const SizedBox(height: 12),
      FutureBuilder<List<dynamic>>(
        future: tripOptions,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Text('${AppLocalizations.of(context)!.upcomingTripsLoadError}: ${snapshot.error}');
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final trips = snapshot.data!;
          return DropdownButtonFormField<String?>(
            value: selectedTripId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context)!.optionalTrip,
              border: OutlineInputBorder(),
            ),
            items: [
              DropdownMenuItem<String?>(value: null, child: Text(AppLocalizations.of(context)!.generalBookingHelp)),
              ...trips.map((raw) {
                final trip = Map<String, dynamic>.from(raw);
                final departure = trip['departure_at']?.toString() ?? '';
                return DropdownMenuItem<String?>(
                  value: trip['id'].toString(),
                  child: Text('${trip['origin_city']} → ${trip['destination_city']} • $departure', overflow: TextOverflow.ellipsis),
                );
              }),
            ],
            onChanged: (value) => setState(() => selectedTripId = value),
          );
        },
      ),
      const SizedBox(height: 12),
      TextField(
        controller: noteController,
        onChanged: (_) => setState(() {}),
        minLines: 3,
        maxLines: 5,
        maxLength: 1000,
        decoration: InputDecoration(
          labelText: AppLocalizations.of(context)!.howCanWeHelp,
          hintText: AppLocalizations.of(context)!.callCenterNoteHint,
          border: OutlineInputBorder(),
        ),
      ),
      if (selectedTripId != null)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: bookingConsent,
          onChanged: (value) => setState(() => bookingConsent = value ?? false),
          title: Text(AppLocalizations.of(context)!.assistedBookingConsent),
          controlAffinity: ListTileControlAffinity.leading,
        ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: consent,
        onChanged: (value) => setState(() => consent = value ?? false),
        title: Text(AppLocalizations.of(context)!.staffContactConsent),
        controlAffinity: ListTileControlAffinity.leading,
      ),
      FilledButton.icon(
        onPressed: submitting || !consent || (selectedTripId != null && !bookingConsent) || noteController.text.trim().length < 3 ? null : submit,
        icon: submitting ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
        label: Text(AppLocalizations.of(context)!.requestAssistance),
      ),
      const Divider(height: 32),
      Row(children: [
        Expanded(child: Text(AppLocalizations.of(context)!.myRequests, style: Theme.of(context).textTheme.titleMedium)),
        IconButton(onPressed: refresh, icon: const Icon(Icons.refresh)),
      ]),
      FutureBuilder<List<dynamic>>(
        future: requests,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return Text('${AppLocalizations.of(context)!.couldNotLoadRequests}: ${snapshot.error}');
          final items = snapshot.data ?? [];
          if (items.isEmpty) return Text(AppLocalizations.of(context)!.noAssistanceRequests);
          return Column(children: items.map((raw) {
            final item = Map<String, dynamic>.from(raw);
            return Card(child: ListTile(
              leading: const Icon(Icons.support_agent),
              title: Text('${AppLocalizations.of(context)!.callCenterRequest} ${item['id'].toString().substring(0, 8)}'),
              subtitle: Text('${item['request_note']}\n${AppLocalizations.of(context)!.requestStatus}: ${item['status']}${item['booking_id'] == null ? '' : '\n${AppLocalizations.of(context)!.bookingReference}: ${item['booking_id']} (${AppLocalizations.of(context)!.paymentRequired})'}'),
              isThreeLine: true,
            ));
          }).toList());
        },
      ),
    ],
  );
}
).hasMatch(last4.text.trim())) {
      setState(() => error = AppLocalizations.of(context)!.validTransferDetails);
      return;
    }
    final bookingId = widget.booking['id'].toString();
    final transferReference = reference.text.trim();
    // A stable key lets the backend recover the same submission after a timeout,
    // app restart, or a repeated tap for this booking and bank reference.
    final idempotencyKey = const Uuid().v5(
      Uuid.NAMESPACE_URL,
      'ethio-bus-bank-transfer:$bookingId:$transferReference',
    );
    setState(() { busy = true; error = null; });
    try {
      final result = await widget.api.submitBankTransfer(
        bookingId: bookingId,
        reference: transferReference,
        senderName: senderName.text.trim(),
        accountLast4: last4.text.trim(),
        idempotencyKey: idempotencyKey,
      );
      if (!mounted) return;
      setState(() {
        submissionId = result['id']?.toString();
        operatorId = result['operator_id']?.toString();
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context)!.transferSubmittedNotice),
      ));
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseProof() async {
    try {
      final file = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 78,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (file == null || !mounted) return;
      final ext = file.name.split('.').last.toLowerCase();
      if (!{'jpg', 'jpeg', 'png', 'webp'}.contains(ext)) {
        setState(() => error = AppLocalizations.of(context)!.chooseImageFormat);
        return;
      }
      setState(() { selectedProof = file; error = null; pendingObjectPath = null; objectUploaded = false; });
    } catch (e) {
      if (mounted) setState(() => error = '${AppLocalizations.of(context)!.couldNotSelectImage}: $e');
    }
  }

  Future<void> uploadProof() async {
    final file = selectedProof;
    final submission = submissionId;
    final operator = operatorId;
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (file == null || submission == null || operator == null || userId == null) return;
    setState(() { proofBusy = true; error = null; });
    try {
      final ext = file.name.split('.').last.toLowerCase();
      final mime = ext == 'png' ? 'image/png' : ext == 'webp' ? 'image/webp' : 'image/jpeg';
      final objectPath = pendingObjectPath ?? '$userId/$operator/${widget.booking['id']}/${const Uuid().v4()}.$ext';
      pendingObjectPath = objectPath;
      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) throw Exception(AppLocalizations.of(context)!.imageSizeLimit);
      if (!objectUploaded) {
        await Supabase.instance.client.storage.from('bank-transfer-proofs').uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(contentType: mime, upsert: false),
        );
        objectUploaded = true;
      }
      await widget.api.attachBankTransferProof(submission, objectPath);
      if (!mounted) return;
      setState(() => proofAttached = true);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.privateProofUploaded)));
    } catch (e) {
      if (mounted) setState(() => error = '${AppLocalizations.of(context)!.proofUploadFailed}: $e');
    } finally {
      if (mounted) setState(() => proofBusy = false);
    }
  }

  @override Widget build(BuildContext context) {
    final amount = ((widget.booking['amount_minor'] as num) / 100).toStringAsFixed(2);
    final submitted = submissionId != null;
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context)!.bankTransfer)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(AppLocalizations.of(context)!.officialReceivingAccount, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text('${AppLocalizations.of(context)!.bankLabel}: ${widget.instructions['bank_name'] ?? AppLocalizations.of(context)!.notConfigured}'),
          Text('${AppLocalizations.of(context)!.accountNameLabel}: ${widget.instructions['account_name'] ?? AppLocalizations.of(context)!.notConfigured}'),
          SelectableText('${AppLocalizations.of(context)!.accountNumberLabel}: ${widget.instructions['account_number'] ?? AppLocalizations.of(context)!.notConfigured}'),
          Text('${AppLocalizations.of(context)!.amountLabel}: ${widget.booking['currency']} $amount', style: const TextStyle(fontWeight: FontWeight.bold)),
        ]))),
        const SizedBox(height: 10),
        Text(AppLocalizations.of(context)!.bankTransferInstructions),
        if (!submitted) ...[
          const SizedBox(height: 16),
          TextField(controller: reference, maxLength: 100, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.bankTransactionReference, border: const OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: senderName, maxLength: 120, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.sendingAccountName, border: const OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: last4, keyboardType: TextInputType.number, maxLength: 4, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.sendingAccountLastFour, border: const OutlineInputBorder())),
          FilledButton.icon(onPressed: busy ? null : submit, icon: const Icon(Icons.send), label: Text(busy ? AppLocalizations.of(context)!.submitting : AppLocalizations.of(context)!.submitTransferDetails)),
        ] else ...[
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.check_circle_outline, color: brandGreen),
            title: Text(AppLocalizations.of(context)!.transferSubmittedForReview),
            subtitle: Text(AppLocalizations.of(context)!.bookingStillPending),
          ),
          if (proofAttached)
            ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.verified, color: brandGreen), title: Text(AppLocalizations.of(context)!.privateProofAttached))
          else ...[
            OutlinedButton.icon(
              onPressed: proofBusy ? null : chooseProof,
              icon: const Icon(Icons.image_outlined),
              label: Text(selectedProof == null ? AppLocalizations.of(context)!.choosePaymentReceipt : AppLocalizations.of(context)!.changeSelectedImage),
            ),
            if (selectedProof != null) Text('${AppLocalizations.of(context)!.selectedFile}: ${selectedProof!.name}', style: const TextStyle(fontSize: 12)),
            FilledButton.icon(
              onPressed: proofBusy || selectedProof == null ? null : uploadProof,
              icon: proofBusy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.cloud_upload_outlined),
              label: Text(proofBusy ? AppLocalizations.of(context)!.uploadingPrivately : AppLocalizations.of(context)!.uploadProofImage),
            ),
          ],
          OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(AppLocalizations.of(context)!.done)),
        ],
        if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(error!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 10),
        Text(AppLocalizations.of(context)!.receiptEvidenceNotice, style: const TextStyle(fontSize: 12, color: Colors.black54)), 
      ]),
    );
  }
}

class TicketsPage extends StatefulWidget { const TicketsPage({super.key, required this.api}); final ApiClient api; @override State<TicketsPage> createState() => _TicketsPageState(); }
class _TicketsPageState extends State<TicketsPage> { late Future<List<dynamic>> future = widget.api.tickets(); @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
  if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator()); if (snapshot.hasError) return Center(child: Text('${AppLocalizations.of(context)!.couldNotLoadTickets}: ${snapshot.error}'));
  final items = snapshot.data ?? []; if (items.isEmpty) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(AppLocalizations.of(context)!.noTicketsYet)));
  return RefreshIndicator(onRefresh: () async => setState(() => future = widget.api.tickets()), child: ListView(children: items.map((e) { final t = Map<String, dynamic>.from(e); return Card(margin: const EdgeInsets.all(12), child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [Text('${AppLocalizations.of(context)!.ticketCodeLabel} • ${t['public_ticket_code']}', style: const TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 8), if (t['revoked_at'] == null) QrImageView(data: t['qr_payload'], version: QrVersions.auto, size: 190) else Text(AppLocalizations.of(context)!.ticketRevoked, style: const TextStyle(color: Colors.red)), Text('${AppLocalizations.of(context)!.seatLabel} ${t['seat_code'] ?? '—'} • ${t['currency']} ${((t['amount_minor'] as num) / 100).toStringAsFixed(2)}'), Text('${AppLocalizations.of(context)!.departureLabel}: ${t['departure_at'] ?? '—'}'), Text(AppLocalizations.of(context)!.keepQrPrivate, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))]))); }).toList()));
}); }


class NotificationsPage extends StatefulWidget { const NotificationsPage({super.key, required this.api}); final ApiClient api; @override State<NotificationsPage> createState() => _NotificationsPageState(); }
class _NotificationsPageState extends State<NotificationsPage> {
  late Future<List<dynamic>> future = widget.api.notifications();
  Future<void> refresh() async { final next = widget.api.notifications(); setState(() => future = next); await next; }
  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
    if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('${AppLocalizations.of(context)!.alertsLoadError}: ${snapshot.error}'), OutlinedButton(onPressed: refresh, child: Text(AppLocalizations.of(context)!.retry))]));
    final items = snapshot.data ?? [];
    if (items.isEmpty) return RefreshIndicator(onRefresh: refresh, child: ListView(children: [const SizedBox(height: 180), Center(child: Text(AppLocalizations.of(context)!.alertsEmpty))]));
    return RefreshIndicator(onRefresh: refresh, child: ListView(children: items.map((raw) { final n = Map<String, dynamic>.from(raw); final read = n['read_at'] != null; return Card(child: ListTile(leading: Icon(read ? Icons.notifications_none : Icons.notifications_active, color: read ? Colors.grey : brandGreen), title: Text(n['title'] ?? AppLocalizations.of(context)!.notification, style: TextStyle(fontWeight: read ? FontWeight.normal : FontWeight.bold)), subtitle: Text('${n['body'] ?? ''}\n${n['created_at'] ?? ''}'), isThreeLine: true, onTap: read ? null : () async { try { await widget.api.markNotificationRead(n['id'].toString()); await refresh(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.alertUpdateError}: $e'))); } })); }).toList()));
  });
}

class PassengerTrackingPage extends StatefulWidget {
  const PassengerTrackingPage({super.key, required this.api, required this.bookingId});
  final ApiClient api;
  final String bookingId;
  @override State<PassengerTrackingPage> createState() => _PassengerTrackingPageState();
}

class _PassengerTrackingPageState extends State<PassengerTrackingPage> {
  late Future<Map<String, dynamic>> future = widget.api.tracking(widget.bookingId);
  Timer? timer;
  @override void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => future = widget.api.tracking(widget.bookingId));
    });
  }
  @override void dispose() { timer?.cancel(); super.dispose(); }
  Future<void> refresh() async { final next = widget.api.tracking(widget.bookingId); setState(() => future = next); await next; }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.liveBusTracking), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<Map<String, dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${AppLocalizations.of(context)!.trackingUnavailable}: ${snapshot.error}')));
      final data = snapshot.data!;
      final lat = (data['latitude'] as num?)?.toDouble();
      final lon = (data['longitude'] as num?)?.toDouble();
      final fresh = data['location_is_fresh'] == true;
      final hasPoint = lat != null && lon != null;
      final point = hasPoint ? LatLng(lat, lon) : const LatLng(9.03, 38.74);
      return ListView(padding: const EdgeInsets.all(16), children: [
        Text('${data['origin_city']} → ${data['destination_city']}', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [Chip(label: Text('${AppLocalizations.of(context)!.trip}: ${data['trip_status']}')), Chip(avatar: Icon(fresh ? Icons.wifi : Icons.wifi_off, size: 16), label: Text(!hasPoint ? AppLocalizations.of(context)!.waitingForDriverGps : fresh ? AppLocalizations.of(context)!.locationLive : AppLocalizations.of(context)!.locationStale))]),
        const SizedBox(height: 12),
        SizedBox(height: 360, child: ClipRRect(borderRadius: BorderRadius.circular(14), child: FlutterMap(
          options: MapOptions(initialCenter: point, initialZoom: hasPoint ? 13 : 6),
          children: [
            TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'org.ethiobus.passenger'),
            if (hasPoint) MarkerLayer(markers: [Marker(point: point, width: 56, height: 56, child: const Icon(Icons.directions_bus, size: 42, color: brandGreen))]),
            RichAttributionWidget(attributions: [TextSourceAttribution('© OpenStreetMap contributors', onTap: () {})]),
          ],
        ))),
        const SizedBox(height: 12),
        if (!hasPoint) Text(AppLocalizations.of(context)!.driverGpsMissing),
        if (hasPoint) Text('${AppLocalizations.of(context)!.lastGpsUpdate}: ${data['location_recorded_at'] ?? data['location_captured_at'] ?? 'Unknown'}'),
        Text('${AppLocalizations.of(context)!.tripStatus}: ${data['trip_status']}'),
        if (data['arrival_estimate_at'] != null) Text('${AppLocalizations.of(context)!.scheduledArrivalEstimate}: ${data['arrival_estimate_at']}'),
        Text(AppLocalizations.of(context)!.trackingRefreshNotice, style: const TextStyle(fontSize: 12, color: Colors.black54)), 
      ]);
    }),
  );
}


class IncidentReportPage extends StatefulWidget {
  const IncidentReportPage({super.key, required this.api, required this.tripId});
  final dynamic api;
  final String tripId;
  @override State<IncidentReportPage> createState() => _IncidentReportPageState();
}
class _IncidentReportPageState extends State<IncidentReportPage> {
  final description = TextEditingController();
  String category = 'safety', severity = 'high';
  bool sending = false, attachLocation = true, locating = false;
  String? error;
  @override void dispose() { description.dispose(); super.dispose(); }
  Future<Position?> _currentPosition() async {
    if (!attachLocation) return null;
    setState(() => locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw Exception(AppLocalizations.of(context)!.locationServicesOff);
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) throw Exception(AppLocalizations.of(context)!.locationPermissionMissing);
      return await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)));
    } finally { if (mounted) setState(() => locating = false); }
  }
  Future<void> submit() async {
    if (description.text.trim().length < 5) { setState(() => error = AppLocalizations.of(context)!.describeIncidentMin); return; }
    setState(() { sending = true; error = null; });
    try {
      Position? position;
      try { position = await _currentPosition(); } catch (locationError) { if (mounted) setState(() => error = locationError.toString().replaceFirst('Exception: ', '')); }
      await widget.api.reportIncident(widget.tripId, category, severity, description.text.trim(), latitude: position?.latitude, longitude: position?.longitude);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.incidentSubmitted)));
      Navigator.pop(context);
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => sending = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.reportSafetyIncident), actions: [TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MyIncidentsPage(api: widget.api))), child: Text(AppLocalizations.of(context)!.myReports))]),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('${AppLocalizations.of(context)!.trip}: ${widget.tripId}', style: const TextStyle(fontSize: 12, color: Colors.black54)), 
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(value: category, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.incidentType, border: const OutlineInputBorder()),
        items: [DropdownMenuItem(value:'medical',child:Text(AppLocalizations.of(context)!.medicalEmergency)),DropdownMenuItem(value:'accident',child:Text(AppLocalizations.of(context)!.accident)),DropdownMenuItem(value:'safety',child:Text(AppLocalizations.of(context)!.safetyConcern)),DropdownMenuItem(value:'vehicle_breakdown',child:Text(AppLocalizations.of(context)!.vehicleBreakdown)),DropdownMenuItem(value:'road_hazard',child:Text(AppLocalizations.of(context)!.roadHazard)),DropdownMenuItem(value:'other',child:Text(AppLocalizations.of(context)!.other))],
        onChanged: (v) => setState(() => category = v ?? category)),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(value: severity, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.severity, border: const OutlineInputBorder()),
        items: [DropdownMenuItem(value:'low',child:Text(AppLocalizations.of(context)!.low)),DropdownMenuItem(value:'medium',child:Text(AppLocalizations.of(context)!.medium)),DropdownMenuItem(value:'high',child:Text(AppLocalizations.of(context)!.high)),DropdownMenuItem(value:'critical',child:Text(AppLocalizations.of(context)!.critical))],
        onChanged: (v) => setState(() => severity = v ?? severity)),
      const SizedBox(height: 8),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: attachLocation, onChanged: sending ? null : (v) => setState(() => attachLocation = v), title: Text(AppLocalizations.of(context)!.attachGpsLocation), subtitle: Text(locating ? AppLocalizations.of(context)!.gettingLocation : AppLocalizations.of(context)!.optionalLocation)),
      const SizedBox(height: 8),
      TextField(controller: description, minLines: 4, maxLines: 7, maxLength: 2000, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.whatHappened, hintText: AppLocalizations.of(context)!.incidentDescriptionHint, border: const OutlineInputBorder())),
      if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(error!, style: const TextStyle(color: Colors.red))),
      FilledButton.icon(onPressed: sending || locating ? null : submit, icon: const Icon(Icons.sos), label: Text(sending ? AppLocalizations.of(context)!.submittingIncident : AppLocalizations.of(context)!.submitIncident)),
      const SizedBox(height: 10),
      Text(AppLocalizations.of(context)!.emergencyWarning, style: const TextStyle(fontSize: 12, color: Colors.black54)), 
    ]),
  );
}


class MyIncidentsPage extends StatefulWidget {
  const MyIncidentsPage({super.key, required this.api});
  final dynamic api;
  @override State<MyIncidentsPage> createState() => _MyIncidentsPageState();
}
class _MyIncidentsPageState extends State<MyIncidentsPage> {
  late Future<List<dynamic>> future = widget.api.myIncidents();
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.myIncidentReports), actions: [IconButton(onPressed: () => setState(() => future = widget.api.myIncidents()), icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Text('${AppLocalizations.of(context)!.couldNotLoadIncidentReports}: ${snapshot.error}'));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.myReportsEmpty));
      return ListView.builder(padding: const EdgeInsets.all(12), itemCount: items.length, itemBuilder: (context, i) {
        final item = Map<String,dynamic>.from(items[i]);
        return Card(child: ListTile(isThreeLine: true, leading: const Icon(Icons.health_and_safety_outlined),
          title: Text('${item['category']} • ${item['severity']}'), subtitle: Text('${item['description']}\n${AppLocalizations.of(context)!.incidentStatus}: ${item['status']}\n${item['resolution_note'] ?? ''}')));
      });
    }),
  );
}
class BookingChatPage extends StatefulWidget {
  const BookingChatPage({super.key, required this.api, required this.bookingId});
  final ApiClient api;
  final String bookingId;
  @override State<BookingChatPage> createState() => _BookingChatPageState();
}

class _BookingChatPageState extends State<BookingChatPage> {
  final composer = TextEditingController();
  late Future<List<dynamic>> future = widget.api.messages(widget.bookingId);
  Timer? refreshTimer;
  bool sending = false;
  final currentUserId = Supabase.instance.client.auth.currentUser?.id;

  @override void initState() {
    super.initState();
    refreshTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted && !sending) setState(() => future = widget.api.messages(widget.bookingId));
    });
  }
  @override void dispose() { refreshTimer?.cancel(); composer.dispose(); super.dispose(); }
  Future<void> refresh() async { final next = widget.api.messages(widget.bookingId); setState(() => future = next); await next; }
  Future<void> send() async {
    final body = composer.text.trim();
    if (body.isEmpty || sending) return;
    setState(() => sending = true);
    try {
      await widget.api.sendMessage(widget.bookingId, body);
      composer.clear();
      if (mounted) setState(() => future = widget.api.messages(widget.bookingId));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.messageNotSent}: $e')));
    } finally { if (mounted) setState(() => sending = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.messageDriver)),
    body: Column(children: [
      MaterialBanner(content: Text(AppLocalizations.of(context)!.chatSafetyNotice), actions: const [SizedBox.shrink()]),
      Expanded(child: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('${AppLocalizations.of(context)!.chatUnavailable}: ${snapshot.error}'), OutlinedButton(onPressed: refresh, child: Text(AppLocalizations.of(context)!.tryAgain))]));
        final items = snapshot.data ?? [];
        if (items.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.noChatMessages));
        return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(12), children: items.map((raw) {
          final m = Map<String, dynamic>.from(raw); final mine = m['sender_user_id'] == currentUserId;
          return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(
            constraints: const BoxConstraints(maxWidth: 320), margin: const EdgeInsets.symmetric(vertical: 5), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: mine ? const Color(0xffE2F3E8) : Colors.white, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [if (!mine) Text(m['sender_name'] ?? 'Driver', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)), Text(m['body'] ?? ''), Text(m['created_at']?.toString() ?? '', style: const TextStyle(fontSize: 10, color: Colors.black54))]),
          ));
        }).toList()));
      })),
      SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 12), child: Row(children: [Expanded(child: TextField(controller: composer, minLines: 1, maxLines: 4, maxLength: 2000, decoration: InputDecoration(hintText: AppLocalizations.of(context)!.writeTripMessage, border: const OutlineInputBorder(), counterText: ''))), const SizedBox(width: 8), IconButton.filled(onPressed: sending ? null : send, icon: sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send))]))),
    ]),
  );
}

class WalletPage extends StatefulWidget {
  const WalletPage({super.key, required this.api});
  final ApiClient api;
  @override State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> {
  late Future<Map<String, dynamic>> future = widget.api.wallet();

  Future<void> refresh() async {
    final next = widget.api.wallet();
    setState(() => future = next);
    await next;
  }

  @override Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${AppLocalizations.of(context)!.walletUnavailable}: ${snapshot.error}'),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: refresh, child: Text(AppLocalizations.of(context)!.tryAgain)),
      ])));
      final wallet = snapshot.data!;
      final balance = ((wallet['balance_minor'] as num? ?? 0) / 100).toStringAsFixed(2);
      final entries = List<dynamic>.from(wallet['entries'] ?? const []);
      return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(AppLocalizations.of(context)!.availableWalletBalance),
          const SizedBox(height: 8),
          Text('${wallet['currency']} $balance', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold, color: brandGreen)),
          const SizedBox(height: 8),
          Text(wallet['notice']?.toString() ?? AppLocalizations.of(context)!.walletFundingDisabled),
        ]))),
        const SizedBox(height: 16),
        Text(AppLocalizations.of(context)!.walletHistory, style: Theme.of(context).textTheme.titleLarge),
        if (entries.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(AppLocalizations.of(context)!.noWalletTransactions))),
        ...entries.map((raw) {
          final entry = Map<String, dynamic>.from(raw as Map);
          final amount = ((entry['amount_minor'] as num) / 100).toStringAsFixed(2);
          final credit = entry['direction'] == 'credit';
          final date = DateFormat.yMMMd().add_jm().format(DateTime.parse(entry['created_at']).toLocal());
          return Card(child: ListTile(
            leading: Icon(credit ? Icons.south_west : Icons.north_east, color: credit ? brandGreen : Colors.orange),
            title: Text('${credit ? '+' : '-'}${entry['currency']} $amount'),
            subtitle: Text('${entry['reference_type']} • ${entry['reference_id']}\n$date'),
          ));
        }),
        const SizedBox(height: 12),
        Text(AppLocalizations.of(context)!.walletServicesDisabled, style: const TextStyle(fontSize: 12, color: Colors.black54)),
      ]));
    },
  );
}


class CallCenterAssistancePage extends StatefulWidget {
  const CallCenterAssistancePage({super.key, required this.api});
  final ApiClient api;
  @override State<CallCenterAssistancePage> createState() => _CallCenterAssistancePageState();
}

class _CallCenterAssistancePageState extends State<CallCenterAssistancePage> {
  final noteController = TextEditingController();
  bool consent = false;
  bool bookingConsent = false;
  String? selectedTripId;
  late Future<List<dynamic>> tripOptions = widget.api.trips();
  late Future<List<dynamic>> requests = widget.api.myCallCenterRequests();
  bool submitting = false;

  @override
  void dispose() {
    noteController.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final next = widget.api.myCallCenterRequests();
    setState(() => requests = next);
    await next;
  }

  Future<void> submit() async {
    if (noteController.text.trim().length < 3 || !consent || (selectedTripId != null && !bookingConsent) || submitting) return;
    setState(() => submitting = true);
    try {
      await widget.api.createCallCenterRequest(noteController.text.trim(), consent, tripId: selectedTripId, bookingConsent: bookingConsent);
      noteController.clear();
      if (mounted) {
        setState(() { consent = false; bookingConsent = false; selectedTripId = null; requests = widget.api.myCallCenterRequests(); });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.assistanceRequestSubmitted)),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${AppLocalizations.of(context)!.couldNotSubmitRequest}: $e')),
      );
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(AppLocalizations.of(context)!.callCenterTitle, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      Text(AppLocalizations.of(context)!.callCenterIntro),
      const SizedBox(height: 12),
      FutureBuilder<List<dynamic>>(
        future: tripOptions,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Text('${AppLocalizations.of(context)!.upcomingTripsLoadError}: ${snapshot.error}');
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final trips = snapshot.data!;
          return DropdownButtonFormField<String?>(
            value: selectedTripId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context)!.optionalTrip,
              border: OutlineInputBorder(),
            ),
            items: [
              DropdownMenuItem<String?>(value: null, child: Text(AppLocalizations.of(context)!.generalBookingHelp)),
              ...trips.map((raw) {
                final trip = Map<String, dynamic>.from(raw);
                final departure = trip['departure_at']?.toString() ?? '';
                return DropdownMenuItem<String?>(
                  value: trip['id'].toString(),
                  child: Text('${trip['origin_city']} → ${trip['destination_city']} • $departure', overflow: TextOverflow.ellipsis),
                );
              }),
            ],
            onChanged: (value) => setState(() => selectedTripId = value),
          );
        },
      ),
      const SizedBox(height: 12),
      TextField(
        controller: noteController,
        onChanged: (_) => setState(() {}),
        minLines: 3,
        maxLines: 5,
        maxLength: 1000,
        decoration: InputDecoration(
          labelText: AppLocalizations.of(context)!.howCanWeHelp,
          hintText: AppLocalizations.of(context)!.callCenterNoteHint,
          border: OutlineInputBorder(),
        ),
      ),
      if (selectedTripId != null)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: bookingConsent,
          onChanged: (value) => setState(() => bookingConsent = value ?? false),
          title: Text(AppLocalizations.of(context)!.assistedBookingConsent),
          controlAffinity: ListTileControlAffinity.leading,
        ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: consent,
        onChanged: (value) => setState(() => consent = value ?? false),
        title: Text(AppLocalizations.of(context)!.staffContactConsent),
        controlAffinity: ListTileControlAffinity.leading,
      ),
      FilledButton.icon(
        onPressed: submitting || !consent || (selectedTripId != null && !bookingConsent) || noteController.text.trim().length < 3 ? null : submit,
        icon: submitting ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
        label: Text(AppLocalizations.of(context)!.requestAssistance),
      ),
      const Divider(height: 32),
      Row(children: [
        Expanded(child: Text(AppLocalizations.of(context)!.myRequests, style: Theme.of(context).textTheme.titleMedium)),
        IconButton(onPressed: refresh, icon: const Icon(Icons.refresh)),
      ]),
      FutureBuilder<List<dynamic>>(
        future: requests,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return Text('${AppLocalizations.of(context)!.couldNotLoadRequests}: ${snapshot.error}');
          final items = snapshot.data ?? [];
          if (items.isEmpty) return Text(AppLocalizations.of(context)!.noAssistanceRequests);
          return Column(children: items.map((raw) {
            final item = Map<String, dynamic>.from(raw);
            return Card(child: ListTile(
              leading: const Icon(Icons.support_agent),
              title: Text('${AppLocalizations.of(context)!.callCenterRequest} ${item['id'].toString().substring(0, 8)}'),
              subtitle: Text('${item['request_note']}\n${AppLocalizations.of(context)!.requestStatus}: ${item['status']}${item['booking_id'] == null ? '' : '\n${AppLocalizations.of(context)!.bookingReference}: ${item['booking_id']} (${AppLocalizations.of(context)!.paymentRequired})'}'),
              isThreeLine: true,
            ));
          }).toList());
        },
      ),
    ],
  );
}
