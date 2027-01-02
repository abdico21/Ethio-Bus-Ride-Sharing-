import 'dart:async';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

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

// Ruby brand identity with the Passenger logo's ruby-red role accent.
const brandGreen = Color(0xffC62845);
const passengerAuthRedirectUrl = 'et.ethiobus.staging.passenger.v3://auth-callback';


ThemeData _rubiTheme({
  required Color seedColor,
  required Brightness brightness,
}) {
  final isDark = brightness == Brightness.dark;
  final background = isDark ? const Color(0xff181012) : const Color(0xffF8F6F7);
  final surface = isDark ? const Color(0xff271B1D) : const Color(0xffFFFFFF);
  final textColor = isDark ? const Color(0xffF1EEEF) : const Color(0xff423436);
  final borderColor = isDark ? const Color(0xff76636A) : const Color(0xffA78E93);
  final primaryColor = isDark
      ? Color.lerp(seedColor, Colors.white, 0.30)!
      : seedColor;
  final scheme = ColorScheme.fromSeed(
    seedColor: primaryColor,
    brightness: brightness,
  ).copyWith(
    primary: primaryColor,
    onPrimary: isDark ? const Color(0xff181012) : Colors.white,
    surface: surface,
    onSurface: textColor,
    outline: borderColor,
  );

  return ThemeData(
    colorScheme: scheme,
    brightness: brightness,
    useMaterial3: true,
    fontFamily: 'Roboto',
    scaffoldBackgroundColor: background,
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: background,
      foregroundColor: textColor,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: borderColor),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: borderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: primaryColor, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    dividerTheme: DividerThemeData(color: borderColor, thickness: 1),
  );
}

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
  Future<Map<String, dynamic>> createWalletDeposit({
    required String bankName,
    required String senderName,
    required String accountLast4,
    required String transferReference,
    required int amountMinor,
  }) async {
    await authorize();
    final r = await dio.post('/wallet/deposits', data: {
      'sender_bank_name': bankName,
      'sender_name': senderName,
      'sender_account_last4': accountLast4,
      'transfer_reference': transferReference,
      'amount_minor': amountMinor,
    });
    return Map<String, dynamic>.from(r.data);
  }
  Future<void> attachWalletDepositProof(String depositId, String objectPath) async {
    await authorize();
    await dio.patch('/wallet/deposits/$depositId/proof', data: {'proof_object_path': objectPath});
  }
  Future<Map<String, dynamic>> payBookingFromWallet(String bookingId, String idempotencyKey) async {
    await authorize();
    final r = await dio.post('/wallet/bookings/$bookingId/pay', options: Options(headers: {'Idempotency-Key': idempotencyKey}));
    return Map<String, dynamic>.from(r.data);
  }

  Future<List<dynamic>> searchSharedRides({
    double? originLatitude, double? originLongitude,
    double? destinationLatitude, double? destinationLongitude,
    String? originLabel, String? destinationLabel,
    required DateTime departureFrom, required DateTime departureTo, required int seats,
  }) async {
    await authorize();
    final r = await dio.get('/shared-rides/search', queryParameters: {
      if (originLatitude != null) 'origin_latitude': originLatitude,
      if (originLongitude != null) 'origin_longitude': originLongitude,
      if (destinationLatitude != null) 'destination_latitude': destinationLatitude,
      if (destinationLongitude != null) 'destination_longitude': destinationLongitude,
      if (originLabel != null) 'origin_label': originLabel,
      if (destinationLabel != null) 'destination_label': destinationLabel,
      'departure_from': departureFrom.toUtc().toIso8601String(),
      'departure_to': departureTo.toUtc().toIso8601String(), 'seats': seats,
    });
    return List<dynamic>.from(r.data['items']);
  }
  Future<Map<String, dynamic>> requestSharedRide(String rideId, int seats, String pickup, String dropoff, String key) async {
    await authorize();
    final r = await dio.post('/shared-rides/$rideId/requests',
      data: {'seats_requested': seats, 'pickup_label': pickup, 'dropoff_label': dropoff},
      options: Options(headers: {'Idempotency-Key': key}));
    return Map<String, dynamic>.from(r.data);
  }
  Future<List<dynamic>> mySharedRideRequests() async {
    await authorize();
    final r = await dio.get('/shared-rides/requests/me');
    return List<dynamic>.from(r.data['items']);
  }
  Future<void> cancelSharedRideRequest(String requestId) async {
    await authorize();
    await dio.delete('/shared-rides/requests/$requestId');
  }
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
  bool _hasSession = Supabase.instance.client.auth.currentSession != null;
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
      if (!mounted) return;
      setState(() => _hasSession = state.session != null);
    });
  }
  @override void dispose() { _authSubscription?.cancel(); super.dispose(); }
  @override Widget build(BuildContext context) => MaterialApp(
    navigatorKey: passengerNavigatorKey,
    key: ValueKey<bool>(_hasSession),
    title: 'Ethio Bus', debugShowCheckedModeBanner: false,
    theme: _rubiTheme(seedColor: brandGreen, brightness: Brightness.light),
    darkTheme: _rubiTheme(seedColor: brandGreen, brightness: Brightness.dark),
    themeMode: ThemeMode.system,
    localizationsDelegates: [
      const _FallbackMaterialLocalizationsDelegate(),
      GlobalWidgetsLocalizations.delegate,
      const _FallbackCupertinoLocalizationsDelegate(),
      ...AppLocalizations.localizationsDelegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: _locale,
    builder: (context, child) => child ?? const SizedBox.shrink(),
    home: _hasSession ? const PassengerHome() : const AuthPage(),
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
      if (mounted) setState(() => info = AppLocalizations.of(context)!.confirmationEmailRequested);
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
          if (mounted) setState(() => info = '${AppLocalizations.of(context)!.passengerAccountCreated} ${AppLocalizations.of(context)!.authPhoneUnverifiedNotice}');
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
    Container(
      width: 88,
      height: 88,
      decoration: BoxDecoration(
        color: brandGreen.withOpacity(0.10),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: brandGreen.withOpacity(0.18)),
      ),
      child: const Icon(Icons.route_rounded, size: 54, color: brandGreen),
    ),
    const SizedBox(height: 12),
    Text(
      AppLocalizations.of(context)!.appTitle,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.headlineLarge?.copyWith(
        fontWeight: FontWeight.w900,
        color: brandGreen,
        letterSpacing: -0.6,
      ),
    ),
    Text(AppLocalizations.of(context)!.journeyStartsHere, textAlign: TextAlign.center), const SizedBox(height: 16),
    DropdownButtonFormField<String>(
      value: Localizations.localeOf(context).languageCode,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: AppLocalizations.of(context)!.chooseLanguage,
        prefixIcon: const Icon(Icons.language),
        border: const OutlineInputBorder(),
      ),
      items: [
        DropdownMenuItem(value: 'en', child: Text(AppLocalizations.of(context)!.english)),
        DropdownMenuItem(value: 'am', child: Text(AppLocalizations.of(context)!.amharic)),
        DropdownMenuItem(value: 'om', child: Text(AppLocalizations.of(context)!.afaanOromo)),
        DropdownMenuItem(value: 'ti', child: Text(AppLocalizations.of(context)!.tigrinya)),
        DropdownMenuItem(value: 'so', child: Text(AppLocalizations.of(context)!.somali)),
        DropdownMenuItem(value: 'aa', child: Text(AppLocalizations.of(context)!.afar)),
      ],
      onChanged: busy ? null : (code) async {
        if (code != null) await passengerLocaleSetter?.call(code);
      },
    ),
    const SizedBox(height: 16),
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
      TextButton(onPressed: busy ? null : resendConfirmation, child: Text(AppLocalizations.of(context)!.resendConfirmationEmail)),
    TextButton(onPressed: busy ? null : () => setState(() { createAccount = !createAccount; error = null; info = null; }), child: Text(createAccount ? AppLocalizations.of(context)!.alreadyHaveAccount : AppLocalizations.of(context)!.newPassengerCreateAccount)),
  ])))));
}

class PassengerHome extends StatefulWidget { const PassengerHome({super.key}); @override State<PassengerHome> createState() => _PassengerHomeState(); }

class PassengerMorePage extends StatelessWidget {
  const PassengerMorePage({
    super.key,
    required this.onOpenNotifications,
    required this.onOpenAssistance,
    required this.onOpenWallet,
  });

  final VoidCallback onOpenNotifications;
  final VoidCallback onOpenAssistance;
  final VoidCallback onOpenWallet;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          l10n.settings,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: Text(l10n.wallet),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenWallet,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.notifications_outlined),
                title: Text(l10n.alerts),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenNotifications,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.support_agent),
                title: Text(l10n.assistance),
                subtitle: Text(l10n.callCenterIntro),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenAssistance,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PassengerHomeState extends State<PassengerHome> {
  int tab = 0; final api = ApiClient();

  void _openMoreDestination(Widget page, String title) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(child: page),
        ),
      ),
    );
  }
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
    final pages = [
      TripsPage(api: api),
      BookingsPage(api: api),
      TicketsPage(api: api, active: tab == 2),
      PassengerSharedRidesPage(api: api),
      PassengerMorePage(
        onOpenNotifications: () => _openMoreDestination(
          NotificationsPage(api: api),
          AppLocalizations.of(context)!.alerts,
        ),
        onOpenAssistance: () => _openMoreDestination(
          CallCenterAssistancePage(api: api),
          AppLocalizations.of(context)!.assistance,
        ),
        onOpenWallet: () => _openMoreDestination(
          WalletPage(api: api),
          AppLocalizations.of(context)!.wallet,
        ),
      ),
    ];
    return Scaffold(appBar: AppBar(
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: brandGreen.withOpacity(0.10),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(Icons.route_rounded, color: brandGreen, size: 23),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              AppLocalizations.of(context)!.appTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      actions: [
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
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (value) => setState(() => tab = value),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.search),
            label: AppLocalizations.of(context)!.findTrips,
          ),
          NavigationDestination(
            icon: const Icon(Icons.receipt_long),
            label: AppLocalizations.of(context)!.bookings,
          ),
          NavigationDestination(
            icon: const Icon(Icons.confirmation_number),
            label: AppLocalizations.of(context)!.tickets,
          ),
          NavigationDestination(
            icon: const Icon(Icons.people_alt_outlined),
            label: AppLocalizations.of(context)!.sharedRides,
          ),
          NavigationDestination(
            icon: const Icon(Icons.grid_view_rounded),
            label: AppLocalizations.of(context)!.settings,
          ),
        ],
      ),
    );
  }
}

class PassengerSharedRidesPage extends StatefulWidget {
  const PassengerSharedRidesPage({super.key, required this.api});
  final ApiClient api;
  @override State<PassengerSharedRidesPage> createState() => _PassengerSharedRidesPageState();
}
class _PassengerSharedRidesPageState extends State<PassengerSharedRidesPage> {
  final originLat = TextEditingController(), originLon = TextEditingController();
  final destLat = TextEditingController(), destLon = TextEditingController();
  final pickup = TextEditingController(), dropoff = TextEditingController();
  late Future<List<dynamic>> cityOptionsFuture = widget.api.cities();
  String? selectedOriginCity, selectedDestinationCity;
  DateTime departureFrom = DateTime.now().add(const Duration(hours: 1));
  DateTime departureTo = DateTime.now().add(const Duration(days: 1));
  int seats = 1;
  bool busy = false, showRequests = false;
  List<dynamic> results = [], requests = [];
  String? error;
  @override void dispose() { originLat.dispose(); originLon.dispose(); destLat.dispose(); destLon.dispose(); pickup.dispose(); dropoff.dispose(); super.dispose(); }
  Future<void> useCurrentLocation() async {
    setState(() { busy = true; error = null; });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception(AppLocalizations.of(context)!.locationServicesOff);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        throw Exception(AppLocalizations.of(context)!.locationPermissionMissing);
      }
      Position position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 30),
          ),
        );
      } on TimeoutException {
        // Reuse a recent device fix when GPS cannot obtain a fresh fix in time.
        final cached = await Geolocator.getLastKnownPosition();
        if (cached == null ||
            DateTime.now().difference(cached.timestamp).inMilliseconds.abs() >
                const Duration(minutes: 2).inMilliseconds) {
          rethrow;
        }
        position = cached;
      }
      if (!mounted) return;
      setState(() {
        originLat.text = position.latitude.toStringAsFixed(6);
        originLon.text = position.longitude.toStringAsFixed(6);
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseDestinationOnMap() async {
    if (originLat.text.isEmpty || originLon.text.isEmpty) {
      await useCurrentLocation();
    }
    if (!mounted || originLat.text.isEmpty || originLon.text.isEmpty) return;
    final origin = LatLng(double.parse(originLat.text), double.parse(originLon.text));
    var selected = origin;
    final point = await showModalBottomSheet<LatLng>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sheetContext).size.height * 0.72,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(AppLocalizations.of(sheetContext)!.chooseDestinationOnMap,
                    style: Theme.of(sheetContext).textTheme.titleMedium),
              ),
              Expanded(child: FlutterMap(
                options: MapOptions(
                  initialCenter: origin,
                  initialZoom: 12,
                  onTap: (_, point) => setSheetState(() => selected = point),
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'et.ethiobus.staging.passenger',
                  ),
                  MarkerLayer(markers: [
                    Marker(
                      point: selected,
                      width: 44,
                      height: 44,
                      child: const Icon(Icons.location_pin, color: Colors.red, size: 40),
                    ),
                  ]),
                  RichAttributionWidget(
                    attributions: [
                      TextSourceAttribution('© OpenStreetMap contributors', onTap: () {}),
                    ],
                  ),
                ],
              )),
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(sheetContext, selected),
                    child: Text(AppLocalizations.of(sheetContext)!.saveLabel),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
    if (point != null && mounted) {
      setState(() {
        destLat.text = point.latitude.toStringAsFixed(6);
        destLon.text = point.longitude.toStringAsFixed(6);
      });
    }
  }

  Future<void> search() async {
    final hasCoordinates = originLat.text.trim().isNotEmpty && originLon.text.trim().isNotEmpty
        && destLat.text.trim().isNotEmpty && destLon.text.trim().isNotEmpty;
    if (!hasCoordinates && (selectedOriginCity == null || selectedDestinationCity == null)) {
      setState(() => error = AppLocalizations.of(context)!.sharedRidePickupDropoffRequired);
      return;
    }
    setState(() { busy = true; error = null; results = []; });
    try {
      final found = await widget.api.searchSharedRides(
        originLatitude: hasCoordinates ? double.parse(originLat.text) : null,
        originLongitude: hasCoordinates ? double.parse(originLon.text) : null,
        destinationLatitude: hasCoordinates ? double.parse(destLat.text) : null,
        destinationLongitude: hasCoordinates ? double.parse(destLon.text) : null,
        originLabel: hasCoordinates ? null : selectedOriginCity,
        destinationLabel: hasCoordinates ? null : selectedDestinationCity,
        departureFrom: departureFrom, departureTo: departureTo, seats: seats);
      if (mounted) setState(() => results = found);
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> loadRequests() async {
    setState(() { busy = true; error = null; showRequests = true; });
    try { final found = await widget.api.mySharedRideRequests(); if (mounted) setState(() => requests = found); }
    catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> request(Map<String,dynamic> ride) async {
    if (pickup.text.trim().length < 2 || dropoff.text.trim().length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.sharedRidePickupDropoffRequired))); return;
    }
    try {
      await widget.api.requestSharedRide(ride['id'].toString(), seats, pickup.text.trim(), dropoff.text.trim(), const Uuid().v4());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.sharedRideRequestSent)));
      await loadRequests();
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); }
  }
  Future<void> cancelRequest(Map<String, dynamic> item) async {
    final l = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l.cancelLabel),
        content: Text('${item['origin_label']} → ${item['destination_label']}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(l.cancelLabel)),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(l.continueLabel)),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.api.cancelSharedRideRequest(item['id'].toString());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.bookingCancelled)));
      await loadRequests();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  @override Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 6), child: Row(children: [
        Expanded(child: Text(l.sharedRides, style: Theme.of(context).textTheme.titleLarge)),
        TextButton(onPressed: busy ? null : loadRequests, child: Text(l.myRideRequests)),
        TextButton(onPressed: () => setState(() => showRequests = false), child: Text(l.searchSharedRides)),
      ])),
      if (!showRequests) Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 14), children: [
        FutureBuilder<List<dynamic>>(
          future: cityOptionsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const LinearProgressIndicator();
            if (snapshot.hasError) return Text('${l.errorLabel}: ${snapshot.error}');
            final cities = (snapshot.data ?? []).map((raw) => Map<String, dynamic>.from(raw)).toList();
            if (cities.isEmpty) return Text(l.noSharedRides);
            return Column(children: [
              DropdownButtonFormField<String>(
                value: selectedOriginCity,
                decoration: InputDecoration(labelText: l.sharedRideOrigin, border: const OutlineInputBorder()),
                items: cities.map((city) => DropdownMenuItem<String>(value: city['name'].toString(), child: Text('${city['name']} • ${city['region'] ?? ''}'))).toList(),
                onChanged: (value) => setState(() { selectedOriginCity = value; originLat.clear(); originLon.clear(); destLat.clear(); destLon.clear(); }),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: selectedDestinationCity,
                decoration: InputDecoration(labelText: l.sharedRideDestination, border: const OutlineInputBorder()),
                items: cities.map((city) => DropdownMenuItem<String>(value: city['name'].toString(), child: Text('${city['name']} • ${city['region'] ?? ''}'))).toList(),
                onChanged: (value) => setState(() { selectedDestinationCity = value; originLat.clear(); originLon.clear(); destLat.clear(); destLon.clear(); }),
              ),
              const SizedBox(height: 8),
            ]);
          },
        ),
        ExpansionTile(
          title: Text(l.attachGpsLocation),
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : useCurrentLocation,
              icon: const Icon(Icons.my_location),
              label: Text(busy ? l.gettingLocation : l.attachGpsLocation),
            ),
            if (originLat.text.isNotEmpty && originLon.text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 8),
                child: Text(
                  AppLocalizations.of(context)!.sharedRidePickupGps('${originLat.text}, ${originLon.text}'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            OutlinedButton.icon(
              onPressed: busy ? null : chooseDestinationOnMap,
              icon: const Icon(Icons.map_outlined),
              label: Text(l.chooseDestinationOnMap),
            ),
            if (destLat.text.isNotEmpty && destLon.text.isNotEmpty)
              Text('${destLat.text}, ${destLon.text}', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        TextField(controller: pickup, decoration: InputDecoration(labelText: l.sharedRidePickup, border: const OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(controller: dropoff, decoration: InputDecoration(labelText: l.sharedRideDropoff, border: const OutlineInputBorder())),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(value: seats, decoration: InputDecoration(labelText: l.sharedRideSeats, border: const OutlineInputBorder()),
          items: List.generate(8, (i) => DropdownMenuItem(value: i+1, child: Text('${i+1}'))), onChanged: (v) => setState(() => seats = v ?? 1)),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: () async {
          final d = await showDatePicker(context: context, initialDate: departureFrom, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 180)));
          if (d != null && mounted) setState(() { departureFrom = DateTime(d.year,d.month,d.day,departureFrom.hour); departureTo = departureFrom.add(const Duration(hours: 12)); });
        }, icon: const Icon(Icons.calendar_month), label: Text('${l.sharedRideDepartureWindow}: ${DateFormat('d MMM HH:mm').format(departureFrom)} – ${DateFormat('d MMM HH:mm').format(departureTo)}')),
        FilledButton.icon(onPressed: busy ? null : search, icon: const Icon(Icons.search), label: Text(l.searchSharedRides)),
        if (busy) const Center(child: CircularProgressIndicator()),
        if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
        if (results.isEmpty && !busy) Text(l.noSharedRides, textAlign: TextAlign.center),
        ...results.map((raw) {
          final ride = Map<String,dynamic>.from(raw);
          final fare = ((ride['fare_per_seat_minor'] as num?) ?? 0) / 100;
          return Card(child: ListTile(
            leading: const Icon(Icons.people_alt_outlined),
            title: Text('${ride['origin_label']} → ${ride['destination_label']}'),
            subtitle: Text('${DateFormat('EEE, d MMM • HH:mm').format(DateTime.parse(ride['departure_at']).toLocal())}\n${ride['seats_remaining']} ${l.sharedRideSeatsAvailable}${ride['origin_distance_km'] is num ? ' • ${(ride['origin_distance_km'] as num).toStringAsFixed(1)} km' : ''}'),
            isThreeLine: true,
            trailing: Text('${ride['currency']} ${fare.toStringAsFixed(2)}'),
            onTap: () => request(ride),
          ));
        }),
      ])) else Expanded(child: busy ? const Center(child: CircularProgressIndicator()) : requests.isEmpty
        ? Center(child: Text(error ?? l.noRideRequests))
        : ListView(children: requests.map((raw) {
          final item = Map<String,dynamic>.from(raw);
          final canCancel = item['status'] == 'requested' || item['status'] == 'accepted';
          return Card(child: ListTile(
            title: Text('${item['origin_label']} → ${item['destination_label']}'),
            subtitle: Text('${item['pickup_label']} → ${item['dropoff_label']}\n${item['seats_requested']} • ${item['status']}'),
            trailing: canCancel ? IconButton(
              tooltip: l.cancelLabel,
              onPressed: busy ? null : () => cancelRequest(item),
              icon: const Icon(Icons.cancel_outlined),
            ) : null,
          ));
        }).toList())),
    ]);
  }
}


String passengerTripStatusLabel(AppLocalizations l10n, dynamic raw) {
  switch (raw?.toString().toLowerCase()) {
    case 'scheduled': return l10n.scheduled;
    case 'boarding': return l10n.tripBoarding;
    case 'in_progress': return l10n.tripInProgress;
    case 'completed': return l10n.tripCompleted;
    case 'cancelled':
    case 'canceled': return l10n.tripCancelled;
    default: return raw?.toString() ?? '';
  }
}

String passengerIncidentStatusLabel(AppLocalizations l10n, dynamic raw) {
  switch (raw?.toString().toLowerCase()) {
    case 'open': return l10n.incidentOpen;
    case 'investigating': return l10n.incidentInvestigating;
    case 'resolved': return l10n.incidentResolved;
    case 'closed': return l10n.incidentClosed;
    default: return raw?.toString() ?? '';
  }
}

String passengerRequestStatusLabel(AppLocalizations l10n, dynamic raw) {
  switch (raw?.toString().toLowerCase()) {
    case 'pending':
    case 'requested': return l10n.requestPending;
    case 'in_progress':
    case 'processing': return l10n.requestInProgress;
    case 'completed':
    case 'approved': return l10n.requestCompleted;
    case 'rejected':
    case 'cancelled':
    case 'canceled': return l10n.requestRejected;
    default: return raw?.toString() ?? '';
  }
}

String passengerBookingStatusLabel(AppLocalizations l10n, dynamic raw) {
  switch (raw?.toString().toLowerCase()) {
    case 'pending': return l10n.bookingPending;
    case 'confirmed': return l10n.bookingConfirmed;
    case 'cancelled':
    case 'canceled': return l10n.bookingCancelled;
    case 'refunded': return l10n.bookingRefunded;
    default: return raw?.toString() ?? '';
  }
}

class TripsPage extends StatefulWidget { const TripsPage({super.key, required this.api}); final ApiClient api; @override State<TripsPage> createState() => _TripsPageState(); }
class _TripsPageState extends State<TripsPage> {
  late Future<List<dynamic>> cityFuture = widget.api.cities(); Future<List<dynamic>>? tripFuture;
  int? originId, destinationId;
  Position? _pickupPosition;
  bool _gpsBusy = false;
  String? _gpsError;
  void search() => setState(() => tripFuture = widget.api.trips(origin: originId, destination: destinationId));
  Future<void> _usePickupGps() async {
    setState(() { _gpsBusy = true; _gpsError = null; });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception(AppLocalizations.of(context)!.locationServicesOff);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        throw Exception(AppLocalizations.of(context)!.locationPermissionMissing);
      }
      Position position;
      try {
        position = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 30)));
      } on TimeoutException {
        final cached = await Geolocator.getLastKnownPosition();
        if (cached == null || DateTime.now().difference(cached.timestamp).abs() > const Duration(minutes: 2)) rethrow;
        position = cached;
      }
      if (mounted) setState(() => _pickupPosition = position);
    } catch (error) {
      if (mounted) setState(() => _gpsError = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _gpsBusy = false);
    }
  }
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.route_rounded,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.findTrips,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      l.chooseRoutePrompt,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          elevation: 0,
          color: theme.colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton.icon(
                  onPressed: _gpsBusy ? null : _usePickupGps,
                  icon: _gpsBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location),
                  label: Text(_gpsBusy ? l.gettingLocation : l.attachGpsLocation),
                ),
                if (_pickupPosition != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    l.sharedRidePickupGps(
                      '${_pickupPosition!.latitude.toStringAsFixed(5)}, ${_pickupPosition!.longitude.toStringAsFixed(5)}',
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                if (_gpsError != null) ...[
                  const SizedBox(height: 6),
                  Text(_gpsError!, style: TextStyle(color: theme.colorScheme.error)),
                ],
                const SizedBox(height: 12),
                FutureBuilder<List<dynamic>>(
                  future: cityFuture,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            l.couldNotLoadCities,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () => setState(() => cityFuture = widget.api.cities()),
                            icon: const Icon(Icons.refresh),
                            label: Text(l.tryAgain),
                          ),
                        ],
                      );
                    }
                    if (!snapshot.hasData) return const LinearProgressIndicator();
                    final cities = snapshot.data!
                        .map((e) => Map<String, dynamic>.from(e))
                        .toList();
                    return Column(
                      children: [
                        DropdownButtonFormField<int?>(
                          value: originId,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: l.fromLabel,
                            prefixIcon: const Icon(Icons.trip_origin),
                            border: const OutlineInputBorder(),
                          ),
                          items: [
                            DropdownMenuItem<int?>(
                              value: null,
                              child: Text(l.anyOrigin),
                            ),
                            ...cities.map(
                              (city) => DropdownMenuItem<int?>(
                                value: city['id'] as int,
                                child: Text(
                                  city['name'] as String,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                          onChanged: (value) => setState(() => originId = value),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton.filledTonal(
                            tooltip: '${l.fromLabel} / ${l.toLabel}',
                            onPressed: () {
                              final previousOrigin = originId;
                              setState(() {
                                originId = destinationId;
                                destinationId = previousOrigin;
                              });
                            },
                            icon: const Icon(Icons.swap_vert_rounded),
                          ),
                        ),
                        const SizedBox(height: 4),
                        DropdownButtonFormField<int?>(
                          value: destinationId,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: l.toLabel,
                            prefixIcon: const Icon(Icons.location_on_outlined),
                            border: const OutlineInputBorder(),
                          ),
                          items: [
                            DropdownMenuItem<int?>(
                              value: null,
                              child: Text(l.anyDestination),
                            ),
                            ...cities.map(
                              (city) => DropdownMenuItem<int?>(
                                value: city['id'] as int,
                                child: Text(
                                  city['name'] as String,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                          onChanged: (value) => setState(() => destinationId = value),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: FilledButton.icon(
                            onPressed: search,
                            icon: const Icon(Icons.search),
                            label: Text(l.searchBuses),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: tripFuture == null
              ? Center(child: Text(l.chooseRoutePrompt))
              : FutureBuilder<List<dynamic>>(
                  future: tripFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.cloud_off, size: 40, color: theme.colorScheme.error),
                              const SizedBox(height: 12),
                              Text(
                                l.couldNotSearchTrips,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyLarge,
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: search,
                                icon: const Icon(Icons.refresh),
                                label: Text(l.tryAgain),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    final trips = snapshot.data ?? [];
                    if (trips.isEmpty) {
                      return Center(child: Text(l.noUpcomingTrips));
                    }
                    return RefreshIndicator(
                      onRefresh: () async => search(),
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                        itemCount: trips.length,
                        itemBuilder: (context, index) {
                          final trip = Map<String, dynamic>.from(trips[index]);
                          final fare = (trip['fare_minor'] as num).toInt() / 100;
                          final departure = DateTime.parse(trip['departure_at']).toLocal();
                          return Card(
                            margin: const EdgeInsets.symmetric(vertical: 6),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                              side: BorderSide(color: theme.colorScheme.outlineVariant),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => SeatSelectionPage(api: widget.api, trip: trip),
                                ),
                              ).then((_) {
                                if (mounted) search();
                              }),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        CircleAvatar(
                                          backgroundColor: theme.colorScheme.primaryContainer,
                                          foregroundColor: theme.colorScheme.onPrimaryContainer,
                                          child: const Icon(Icons.directions_bus_outlined),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            '${trip['origin_city']} → ${trip['destination_city']}',
                                            style: theme.textTheme.titleMedium?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      '${trip['origin_station']} → ${trip['destination_station']}',
                                      style: theme.textTheme.bodyMedium,
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Icon(Icons.schedule, size: 16, color: theme.colorScheme.secondary),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            DateFormat('EEE, d MMM • HH:mm').format(departure),
                                            style: theme.textTheme.bodyMedium,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Divider(height: 1, color: theme.colorScheme.outlineVariant),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${trip['vehicle_type']} • ${trip['seat_capacity']} ${l.seatCountLabel}',
                                            style: theme.textTheme.bodySmall,
                                          ),
                                        ),
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              '${trip['currency']} ${fare.toStringAsFixed(2)}',
                                              style: theme.textTheme.titleMedium?.copyWith(
                                                color: theme.colorScheme.primary,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            Text(l.perSeat, style: theme.textTheme.labelSmall),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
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
        var reservationSucceeded = false;
        try { final result = await widget.api.book(widget.trip['id'], selected!, bookingKey!); reservationSucceeded = true; if (!mounted) return; setState(() => message = AppLocalizations.of(context)!.seatReservedMessage('${result['id']}', '${result['status']}')); }
        catch (e) { if (mounted) setState(() => message = AppLocalizations.of(context)!.seatReserveFailed(e.toString())); }
        finally { if (mounted) setState(() { busy = false; if (reservationSucceeded) { selected = null; bookingKey = null; } future = widget.api.seats(widget.trip['id']); }); }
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
  final Set<String> walletPaying = {};
  final Set<String> requestingCancellation = {};

  Future<void> refresh() async {
    setState(() { future = widget.api.bookings(); providersFuture = widget.api.paymentProviders(); methodsFuture = widget.api.paymentMethods(); remindersFuture = widget.api.tripReminders(); walletFuture = widget.api.wallet(); });
    await future;
  }

  Future<void> payFromWallet(Map<String, dynamic> booking) async {
    final id = booking['id'].toString();
    setState(() => walletPaying.add(id));
    try {
      final key = 'wallet-pay-$id-${DateTime.now().microsecondsSinceEpoch}';
      await widget.api.payBookingFromWallet(id, key);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.walletBookingPaid)));
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.walletInsufficientBalance}: $e')));
    } finally {
      if (mounted) setState(() => walletPaying.remove(id));
    }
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
          final statusLabel = passengerBookingStatusLabel(AppLocalizations.of(context)!, rawStatus);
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
            if (pending) Align(alignment: Alignment.centerRight, child: FilledButton.tonalIcon(
              onPressed: walletPaying.contains(b['id'].toString()) ? null : () => payFromWallet(b),
              icon: walletPaying.contains(b['id'].toString())
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.account_balance_wallet_outlined),
              label: Text(AppLocalizations.of(context)!.walletPayBooking),
            )),
            if (pending) Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: cancelling.contains(b['id'].toString()) ? null : () => cancel(b), icon: cancelling.contains(b['id'].toString()) ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.cancel_outlined), label: Text(AppLocalizations.of(context)!.cancelSeatHold))),
            if (pending) FutureBuilder<Map<String, dynamic>>(future: methodsFuture, builder: (context, methodsSnapshot) {
              final methods = (methodsSnapshot.data?['items'] as List<dynamic>? ?? const [])
                  .map((raw) => Map<String, dynamic>.from(raw as Map)).toList();
              final matching = methods.where((method) => method['code'] == 'bank_transfer').toList();
              final bankTransfer = matching.isEmpty ? <String, dynamic>{} : matching.first;
              final available = bankTransfer['enabled'] == true;
              final instructions = methodsSnapshot.data?['bank_transfer_instructions'] as Map<String, dynamic>?;
              final statusNote = bankTransfer['note']?.toString();
              return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Align(alignment: Alignment.centerRight, child: FilledButton.tonalIcon(
                  onPressed: available ? () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => PassengerBankTransferPage(api: widget.api, booking: b, instructions: instructions ?? const {})));
                    if (mounted) refresh();
                  } : null,
                  icon: const Icon(Icons.account_balance),
                  label: Text(available
                      ? AppLocalizations.of(context)!.submitBankTransfer
                      : '${AppLocalizations.of(context)!.bankTransfer} • ${AppLocalizations.of(context)!.setupRequired}'),
                )),
                if (!available)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      statusNote ?? AppLocalizations.of(context)!.refreshToCheckSetup,
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ),
              ]);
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
  bool busy = false;
  String? error, submissionId;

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
        !RegExp(r'^[0-9]{4}$').hasMatch(last4.text.trim())) {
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
          SelectableText('${AppLocalizations.of(context)!.accountNumberLabel}: ${widget.instructions['account_number'] ?? AppLocalizations.of(context)!.notConfigured}'),
          Text('${AppLocalizations.of(context)!.accountNameLabel}: ${widget.instructions['account_name'] ?? AppLocalizations.of(context)!.notConfigured}'),
        ]))),
        const SizedBox(height: 10),
        Text(AppLocalizations.of(context)!.bankTransferInstructions),
        if (!submitted) ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            value: selectedSendingBank,
            isExpanded: true,
            decoration: InputDecoration(labelText: AppLocalizations.of(context)!.bankLabel, border: const OutlineInputBorder()),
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
              decoration: InputDecoration(labelText: AppLocalizations.of(context)!.bankNameLabel, border: const OutlineInputBorder()),
            ),
          ],
          const SizedBox(height: 12),
          TextField(controller: last4, keyboardType: TextInputType.number, maxLength: 4, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.sendingAccountLastFour, helperText: 'Enter only the last 4 digits for privacy.', border: const OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: senderName, maxLength: 120, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.sendingAccountName, border: const OutlineInputBorder())),
          const SizedBox(height: 12),
          Text('${AppLocalizations.of(context)!.amountLabel}: ${widget.booking['currency']} $amount', style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          TextField(controller: reference, maxLength: 100, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.bankTransactionReference, border: const OutlineInputBorder())),
          FilledButton.icon(onPressed: busy ? null : submit, icon: const Icon(Icons.send), label: Text(busy ? AppLocalizations.of(context)!.submitting : AppLocalizations.of(context)!.submitTransferDetails)),
        ] else ...[
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.check_circle_outline, color: brandGreen),
            title: Text(AppLocalizations.of(context)!.transferSubmittedForReview),
            subtitle: Text(AppLocalizations.of(context)!.bookingStillPending),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.receipt_long_outlined, color: brandGreen),
            title: Text(AppLocalizations.of(context)!.bookingReceiptAfterApproval),
          ),
          OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(AppLocalizations.of(context)!.done)),
        ],
        if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(error!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 10),
      ]),
    );
  }
}

class TicketsPage extends StatefulWidget {
  const TicketsPage({super.key, required this.api, required this.active});
  final ApiClient api;
  final bool active;
  @override State<TicketsPage> createState() => _TicketsPageState();
}

class _TicketsPageState extends State<TicketsPage> {
  late Future<List<dynamic>> future = widget.api.tickets();
  final Set<String> sharing = {};
  Timer? refreshTimer;
  bool refreshing = false;

  @override void initState() {
    super.initState();
    _syncAutoRefresh();
  }

  @override void didUpdateWidget(covariant TicketsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _syncAutoRefresh();
      if (widget.active) refresh();
    }
  }

  void _syncAutoRefresh() {
    refreshTimer?.cancel();
    refreshTimer = null;
    if (widget.active) {
      refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted) refresh();
      });
    }
  }

  @override void dispose() {
    refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    if (refreshing || !mounted) return;
    refreshing = true;
    final next = widget.api.tickets();
    setState(() => future = next);
    try {
      await next;
    } finally {
      refreshing = false;
    }
  }

  Future<void> shareReceipt(Map<String, dynamic> ticket) async {
    final id = ticket['id'].toString();
    if (sharing.contains(id)) return;
    setState(() => sharing.add(id));
    try {
      final l = AppLocalizations.of(context)!;
      final fontData = await rootBundle.load('assets/fonts/NotoSansEthiopic.ttf');
      final receiptFont = pw.Font.ttf(fontData);
      final doc = pw.Document(
        theme: pw.ThemeData.withFont(base: receiptFont, bold: receiptFont),
      );
      final method = ticket['payment_method'] == 'wallet'
          ? l.receiptWallet
          : ticket['payment_method'] == 'bank_transfer'
              ? l.receiptBankTransfer
              : ticket['payment_method']?.toString() ?? l.receiptNotAvailable;
      final departure = ticket['departure_at'] == null
          ? l.receiptNotAvailable
          : DateFormat.yMMMd().add_jm().format(DateTime.parse(ticket['departure_at']).toLocal());
      final paidAt = ticket['paid_at'] == null
          ? l.receiptNotAvailable
          : DateFormat.yMMMd().add_jm().format(DateTime.parse(ticket['paid_at']).toLocal());
      final amount = '${ticket['currency']} ${((ticket['amount_minor'] as num) / 100).toStringAsFixed(2)}';
      final route = '${ticket['origin_city'] ?? l.receiptNotAvailable} → ${ticket['destination_city'] ?? l.receiptNotAvailable}';
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('Ethio Bus Ride Sharing', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 6),
            pw.Text(l.bookingReceiptTitle, style: const pw.TextStyle(fontSize: 17)),
            pw.SizedBox(height: 18),
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400), borderRadius: pw.BorderRadius.circular(8)),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                _receiptPdfRow(l.receiptPassenger, ticket['passenger_name']?.toString() ?? l.receiptNotAvailable),
                _receiptPdfRow(l.receiptBookingId, ticket['booking_id'].toString()),
                _receiptPdfRow(l.receiptTicketCode, ticket['public_ticket_code'].toString()),
                _receiptPdfRow(l.receiptRoute, route),
                _receiptPdfRow(l.receiptDeparture, departure),
                _receiptPdfRow(l.receiptSeat, ticket['seat_code']?.toString() ?? l.receiptNotAvailable),
                _receiptPdfRow(l.receiptPaymentMethod, method),
                _receiptPdfRow(l.receiptPaymentReference, ticket['payment_reference']?.toString() ?? l.receiptNotAvailable),
                _receiptPdfRow(l.receiptAmountPaid, amount),
                _receiptPdfRow(l.receiptPaidAt, paidAt),
              ]),
            ),
            pw.SizedBox(height: 20),
            pw.Center(child: pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(),
              data: ticket['qr_payload'].toString(),
              width: 130,
              height: 130,
            )),
            pw.SizedBox(height: 8),
            pw.Center(child: pw.Text(l.keepQrPrivate, textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 9))),
            pw.Spacer(),
            pw.Divider(),
            pw.Text(l.ticketReadyNotice, style: const pw.TextStyle(fontSize: 10)),
            pw.Text('Generated by Ethio Bus Ride Sharing', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
          ],
        ),
      ));
      final bytes = await doc.save();
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'Ethio-Bus-Receipt-${ticket['public_ticket_code']}.pdf',
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.couldNotLoadTickets}: $e')));
    } finally {
      if (mounted) setState(() => sharing.remove(id));
    }
  }

  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Text('${AppLocalizations.of(context)!.couldNotLoadTickets}: ${snapshot.error}'));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(AppLocalizations.of(context)!.noTicketsYet)));
      return RefreshIndicator(
        onRefresh: refresh,
        child: ListView(children: items.map((raw) {
          final t = Map<String, dynamic>.from(raw as Map);
          final amount = '${t['currency']} ${((t['amount_minor'] as num) / 100).toStringAsFixed(2)}';
          final departure = t['departure_at'] == null ? AppLocalizations.of(context)!.receiptNotAvailable : DateFormat.yMMMd().add_jm().format(DateTime.parse(t['departure_at']).toLocal());
          final id = t['id'].toString();
          return Card(
            margin: const EdgeInsets.all(12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Text('${AppLocalizations.of(context)!.ticketCodeLabel} • ${t['public_ticket_code']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (t['revoked_at'] == null)
                  QrImageView(data: t['qr_payload'], version: QrVersions.auto, size: 190)
                else
                  Text(AppLocalizations.of(context)!.ticketRevoked, style: const TextStyle(color: Colors.red)),
                Text('${AppLocalizations.of(context)!.seatLabel} ${t['seat_code'] ?? '—'} • $amount'),
                Text('${AppLocalizations.of(context)!.departureLabel}: $departure'),
                const SizedBox(height: 8),
                if (t['booking_status'] == 'confirmed' && t['revoked_at'] == null)
                  FilledButton.icon(
                    onPressed: sharing.contains(id) ? null : () => shareReceipt(t),
                    icon: sharing.contains(id)
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.picture_as_pdf_outlined),
                    label: Text(AppLocalizations.of(context)!.shareBookingReceipt),
                  ),
                Text(AppLocalizations.of(context)!.keepQrPrivate, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
              ]),
            ),
          );
        }).toList()),
      );
    },
  );
}

pw.Widget _receiptPdfRow(String label, String value) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(vertical: 4),
  child: pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.SizedBox(width: 125, child: pw.Text(label, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9))),
      pw.Expanded(child: pw.Text(value, style: const pw.TextStyle(fontSize: 9))),
    ],
  ),
);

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
  final MapController mapController = MapController();
  Timer? timer;
  bool refreshing = false;
  bool mapReady = false;
  @override void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 20), (_) => refresh());
  }
  @override void dispose() { timer?.cancel(); super.dispose(); }
  Future<void> refresh() async {
    if (refreshing || !mounted) return;
    refreshing = true;
    final next = widget.api.tracking(widget.bookingId);
    setState(() => future = next);
    try {
      final data = await next;
      final lat = (data['latitude'] as num?)?.toDouble();
      final lon = (data['longitude'] as num?)?.toDouble();
      if (mounted && mapReady && lat != null && lon != null) {
        mapController.move(LatLng(lat, lon), 14);
      }
    } finally {
      refreshing = false;
    }
  }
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
        Wrap(spacing: 8, children: [Chip(label: Text('${AppLocalizations.of(context)!.trip}: ${passengerTripStatusLabel(AppLocalizations.of(context)!, data['trip_status'])}')), Chip(avatar: Icon(fresh ? Icons.wifi : Icons.wifi_off, size: 16), label: Text(!hasPoint ? AppLocalizations.of(context)!.waitingForDriverGps : fresh ? AppLocalizations.of(context)!.locationLive : AppLocalizations.of(context)!.locationStale))]),
        const SizedBox(height: 12),
        SizedBox(height: 360, child: ClipRRect(borderRadius: BorderRadius.circular(14), child: FlutterMap(
          mapController: mapController,
          options: MapOptions(
            initialCenter: point,
            initialZoom: hasPoint ? 13 : 6,
            onMapReady: () => mapReady = true,
          ),
          children: [
            TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'org.ethiobus.passenger'),
            if (hasPoint) MarkerLayer(markers: [Marker(point: point, width: 56, height: 56, child: const Icon(Icons.directions_bus, size: 42, color: brandGreen))]),
            RichAttributionWidget(attributions: [TextSourceAttribution('© OpenStreetMap contributors', onTap: () {})]),
          ],
        ))),
        const SizedBox(height: 12),
        if (!hasPoint) Text(AppLocalizations.of(context)!.driverGpsMissing),
        if (hasPoint) Text('${AppLocalizations.of(context)!.lastGpsUpdate}: ${data['location_recorded_at'] ?? data['location_captured_at'] ?? 'Unknown'}'),
        Text('${AppLocalizations.of(context)!.tripStatus}: ${passengerTripStatusLabel(AppLocalizations.of(context)!, data['trip_status'])}'),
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
        final l10n = AppLocalizations.of(context)!;
        final category = <String, String>{'medical': l10n.medicalEmergency, 'accident': l10n.accident, 'safety': l10n.safetyConcern, 'vehicle_breakdown': l10n.vehicleBreakdown, 'road_hazard': l10n.roadHazard, 'other': l10n.other}[item['category']?.toString()] ?? item['category']?.toString() ?? l10n.other;
        final severity = <String, String>{'low': l10n.low, 'medium': l10n.medium, 'high': l10n.high, 'critical': l10n.critical}[item['severity']?.toString()] ?? item['severity']?.toString() ?? '';
        return Card(child: ListTile(isThreeLine: true, leading: const Icon(Icons.health_and_safety_outlined),
          title: Text('$category • $severity'), subtitle: Text('${item['description']}\n${l10n.incidentStatus}: ${passengerIncidentStatusLabel(l10n, item['status'])}\n${item['resolution_note'] ?? ''}')));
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
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [if (!mine) Text(m['sender_name'] ?? AppLocalizations.of(context)!.driver, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)), Text(m['body'] ?? ''), Text(m['created_at']?.toString() ?? '', style: const TextStyle(fontSize: 10, color: Colors.black54))]),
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
  bool submittingDeposit = false;

  Future<void> refresh() async {
    final next = widget.api.wallet();
    setState(() => future = next);
    await next;
  }

  Future<void> requestDeposit() async {
    final walletSnapshot = await widget.api.wallet();
    final receiving = Map<String, dynamic>.from(
      (walletSnapshot['deposit_instructions'] as Map?) ?? const {},
    );
    if (receiving.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Receiving bank details are not configured yet.')),
      );
      return;
    }
    final bank = TextEditingController();
    final sender = TextEditingController();
    final last4 = TextEditingController();
    final reference = TextEditingController();
    final amount = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
      title: Text(AppLocalizations.of(context)!.walletDepositButton),
      content: SingleChildScrollView(child: Form(
        key: formKey,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(AppLocalizations.of(context)!.walletDepositVerificationNotice),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              AppLocalizations.of(context)!.walletTransferSteps,
            ),
          ),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerLeft, child: Text(AppLocalizations.of(context)!.walletReceivingBank, style: const TextStyle(fontWeight: FontWeight.bold))),
          Align(alignment: Alignment.centerLeft, child: Text(receiving['bank_name']?.toString() ?? '—')),
          Align(alignment: Alignment.centerLeft, child: Text('${AppLocalizations.of(context)!.walletReceivingAccountNumber}: ${receiving['account_number'] ?? '—'}')),
          Align(alignment: Alignment.centerLeft, child: Text('${AppLocalizations.of(context)!.walletReceivingAccountName}: ${receiving['account_name'] ?? '—'}')),
          const Divider(height: 24),
          TextFormField(controller: bank, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.walletSenderBank), validator: (v) => (v == null || v.trim().length < 2) ? 'Required' : null),
          TextFormField(
            controller: last4,
            keyboardType: TextInputType.number,
            maxLength: 4,
            decoration: InputDecoration(
              labelText: '${AppLocalizations.of(context)!.walletSenderLast4} (last 4 digits only)',
              helperText: 'Do not enter the full account number.',
              counterText: '',
            ),
            validator: (v) => (v == null || !RegExp(r'^\d{4}$').hasMatch(v.trim()))
                ? 'Enter 4 digits'
                : null,
          ),
          TextFormField(
            controller: sender,
            decoration: InputDecoration(labelText: AppLocalizations.of(context)!.walletSenderName),
            validator: (v) => (v == null || v.trim().length < 2) ? 'Required' : null,
          ),
          TextFormField(
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: AppLocalizations.of(context)!.walletDepositAmount),
            validator: (v) {
              final n = double.tryParse((v ?? '').trim());
              return n == null || n <= 0 ? 'Enter a valid amount' : null;
            },
          ),
          TextFormField(
            controller: reference,
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context)!.walletBankTransactionReference,
              helperText: AppLocalizations.of(context)!.walletBankTransactionReferenceHelp,
            ),
            validator: (v) => (v == null || v.trim().length < 6) ? 'Enter transfer reference' : null,
          ),
        ]),
      )),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(AppLocalizations.of(context)!.keepBooking)),
        FilledButton(onPressed: () { if (formKey.currentState?.validate() == true) Navigator.pop(dialogContext, true); }, child: Text(AppLocalizations.of(context)!.walletSubmitDeposit)),
      ],
    ));
    if (accepted == true && mounted) {
      setState(() => submittingDeposit = true);
      try {
        final amountMinor = (double.parse(amount.text.trim()) * 100).round();
        final deposit = await widget.api.createWalletDeposit(
          bankName: bank.text.trim(),
          senderName: sender.text.trim(),
          accountLast4: last4.text.trim(),
          transferReference: reference.text.trim(),
          amountMinor: amountMinor,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.walletDepositPending)));
          final attachProof = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
            content: Text(AppLocalizations.of(context)!.walletAttachProofPrompt),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppLocalizations.of(context)!.keepBooking)),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(AppLocalizations.of(context)!.walletAttachProofAction)),
            ],
          ));
          if (attachProof == true && mounted) {
            final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 82);
            if (picked != null) {
              final bytes = await picked.readAsBytes();
              if (bytes.length > 5 * 1024 * 1024) throw Exception('Receipt image must be 5 MB or smaller');
              final userId = Supabase.instance.client.auth.currentUser?.id;
              if (userId == null) throw Exception('Sign in again before uploading proof');
              final ext = picked.name.split('.').last.toLowerCase();
              final safeExt = ['jpg', 'jpeg', 'png', 'webp'].contains(ext) ? ext : 'jpg';
              final contentType = safeExt == 'png' ? 'image/png' : safeExt == 'webp' ? 'image/webp' : 'image/jpeg';
              final objectPath = '$userId/${deposit['id']}/${const Uuid().v4()}.$safeExt';
              await Supabase.instance.client.storage.from('wallet-deposit-proofs').uploadBinary(
                objectPath, bytes, fileOptions: FileOptions(contentType: contentType, upsert: false),
              );
              await widget.api.attachWalletDepositProof(deposit['id'].toString(), objectPath);
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.walletProofAttached)));
            }
          }
          await refresh();
        }
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not submit deposit: $e')));
      } finally {
        if (mounted) setState(() => submittingDeposit = false);
      }
    }
    bank.dispose(); sender.dispose(); last4.dispose(); reference.dispose(); amount.dispose();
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
      final deposits = List<dynamic>.from(wallet['deposits'] ?? const []);
      final instructions = wallet['deposit_instructions'] is Map ? Map<String, dynamic>.from(wallet['deposit_instructions']) : null;
      return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(AppLocalizations.of(context)!.availableWalletBalance),
          const SizedBox(height: 8),
          Text('${wallet['currency']} $balance', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold, color: brandGreen)),
          const SizedBox(height: 8),
          Text(wallet['notice']?.toString() ?? AppLocalizations.of(context)!.walletDepositVerificationNotice),
        ]))),
        if (instructions != null) Card(child: ListTile(
          leading: const Icon(Icons.account_balance, color: brandGreen),
          title: Text(instructions['bank_name']?.toString() ?? ''),
          subtitle: Text('${instructions['account_name']}\\n${instructions['account_number']}'),
          isThreeLine: true,
        )),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: submittingDeposit || wallet['funding_enabled'] != true ? null : requestDeposit,
          icon: submittingDeposit ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add),
          label: Text(AppLocalizations.of(context)!.walletDepositButton),
        ),
        const SizedBox(height: 16),
        Text(AppLocalizations.of(context)!.walletDepositButton, style: Theme.of(context).textTheme.titleLarge),
        if (deposits.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(AppLocalizations.of(context)!.noWalletTransactions))),
        ...deposits.map((raw) {
          final d = Map<String, dynamic>.from(raw as Map);
          final amount = ((d['amount_minor'] as num) / 100).toStringAsFixed(2);
          final status = d['status'] == 'pending' ? AppLocalizations.of(context)!.walletDepositPending : d['status'].toString();
          return Card(child: ListTile(
            leading: Icon(d['status'] == 'approved' ? Icons.check_circle : d['status'] == 'rejected' ? Icons.cancel : Icons.hourglass_top, color: d['status'] == 'approved' ? brandGreen : Colors.orange),
            title: Text('${d['currency']} $amount • $status'),
            subtitle: Text('${d['sender_bank_name']} • ${d['transfer_reference']}'),
          ));
        }),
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
            subtitle: Text('${entry['reference_type']} • ${entry['reference_id']}\\n$date'),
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
              subtitle: Text('${item['request_note']}\n${AppLocalizations.of(context)!.requestStatus}: ${passengerRequestStatusLabel(AppLocalizations.of(context)!, item['status'])}${item['booking_id'] == null ? '' : '\n${AppLocalizations.of(context)!.bookingReference}: ${item['booking_id']} (${AppLocalizations.of(context)!.paymentRequired})'}'),
              isThreeLine: true,
            ));
          }).toList());
        },
      ),
    ],
  );
}
