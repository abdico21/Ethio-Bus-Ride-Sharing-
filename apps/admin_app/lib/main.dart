import 'dart:async';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _RubiAdminMark extends StatelessWidget {
  const _RubiAdminMark({this.size = 56});
  final double size;
  @override Widget build(BuildContext context) => Container(width: size, height: size, decoration: BoxDecoration(color: const Color(0xffF1ECF8), borderRadius: BorderRadius.circular(size * .30)), child: Icon(Icons.route_rounded, size: size * .62, color: const Color(0xff7042A5)));
}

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

// Ruby brand identity with the Admin logo's purple role accent.
const green = Color(0xff7042A5);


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
  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
    try { await Firebase.initializeApp(); } catch (_) { /* In-app inbox remains available. */ }
  }
  runApp(const EthioBusAdminApp());
}

final GlobalKey<NavigatorState> adminNavigatorKey = GlobalKey<NavigatorState>();

class EthioBusAdminApp extends StatefulWidget {
  const EthioBusAdminApp({super.key});
  @override State<EthioBusAdminApp> createState() => _EthioBusAdminAppState();
}

class _EthioBusAdminAppState extends State<EthioBusAdminApp> {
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
  @override void initState() {
    super.initState();
    _loadLocale();
  }
  @override Widget build(BuildContext context) => MaterialApp(
    navigatorKey: adminNavigatorKey,
    title: 'Ethio Bus Admin', debugShowCheckedModeBanner: false,
    theme: _rubiTheme(seedColor: green, brightness: Brightness.light),
    darkTheme: _rubiTheme(seedColor: green, brightness: Brightness.dark),
    themeMode: ThemeMode.system,
    localizationsDelegates: [
      const _FallbackMaterialLocalizationsDelegate(),
      GlobalWidgetsLocalizations.delegate,
      const _FallbackCupertinoLocalizationsDelegate(),
      ...AppLocalizations.localizationsDelegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: _locale,
    builder: (context, child) => Stack(
      fit: StackFit.expand,
      children: [
        child ?? const SizedBox.shrink(),
        Positioned(
          right: 12,
          bottom: 16,
          child: SafeArea(
            child: Material(
              elevation: 5,
              color: Theme.of(context).colorScheme.surface,
              shape: const StadiumBorder(),
              child: InkWell(
                borderRadius: BorderRadius.circular(28),
                onTap: () async {
                  final navigatorContext = adminNavigatorKey.currentState?.overlay?.context;
                  if (navigatorContext == null) return;
                  final selected = await showModalBottomSheet<String>(
                    context: navigatorContext,
                    showDragHandle: true,
                    isScrollControlled: true,
                    builder: (sheetContext) => SafeArea(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                            child: Text(
                              AppLocalizations.of(sheetContext)!.chooseLanguage,
                              style: Theme.of(sheetContext).textTheme.titleLarge,
                            ),
                          ),
                          ...[
                            ('en', AppLocalizations.of(sheetContext)!.english),
                            ('am', AppLocalizations.of(sheetContext)!.amharic),
                            ('om', AppLocalizations.of(sheetContext)!.afaanOromo),
                            ('ti', AppLocalizations.of(sheetContext)!.tigrinya),
                            ('so', AppLocalizations.of(sheetContext)!.somali),
                            ('aa', AppLocalizations.of(sheetContext)!.afar),
                          ].map((language) => ListTile(
                            leading: const Icon(Icons.language),
                            title: Text(language.$2),
                            onTap: () => Navigator.pop(sheetContext, language.$1),
                          )),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  );
                  if (selected != null) await _setLocale(selected);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.translate),
                      const SizedBox(width: 8),
                      Text(AppLocalizations.of(context)!.chooseLanguage),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
    home: supabaseUrl.isEmpty || supabaseAnonKey.isEmpty ? const ConfigError() :
      const AdminAuthRouter(),
  );
}

class ConfigError extends StatelessWidget { const ConfigError({super.key});
  @override Widget build(BuildContext context) => const Scaffold(body: Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Configure the dedicated Ethio Bus SUPABASE_URL and SUPABASE_ANON_KEY using --dart-define.'))));
}

class AdminApi {
  final Dio dio = Dio(BaseOptions(baseUrl: apiBaseUrl, connectTimeout: const Duration(seconds: 12), receiveTimeout: const Duration(seconds: 20)));
  Future<void> auth() async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) throw Exception('Session expired. Sign in again.');
    dio.options.headers['Authorization'] = 'Bearer $token';
  }
  Future<List<dynamic>> notifications() async { await auth(); final r = await dio.get('/notifications', queryParameters: {'limit': 50}); return List<dynamic>.from(r.data['items']); }
  Future<void> markNotificationRead(String id) async { await auth(); await dio.patch('/notifications/$id/read'); }
  Future<void> registerDevice(String token) async { await auth(); await dio.post('/notifications/devices', data: {'token': token, 'platform': 'android', 'device_label': 'Ethio Bus admin'}); }
  Future<void> unregisterDevice(String token) async { await auth(); await dio.delete('/notifications/devices', queryParameters: {'token': token}); }

  Future<List<dynamic>> callCenterRequests({String? status}) async {
    await auth();
    final r = await dio.get('/call-center/requests', queryParameters: {if (status != null) 'status': status});
    return List<dynamic>.from(r.data['items']);
  }
  Future<void> updateCallCenterRequest(String id, String status, {String? note}) async {
    await auth();
    await dio.patch('/call-center/requests/$id', data: {'status': status, 'staff_note': note});
  }
  Future<Map<String, dynamic>> assistedBookingSeats(String requestId) async {
    await auth();
    final r = await dio.get('/call-center/requests/$requestId/seats');
    return Map<String, dynamic>.from(r.data);
  }
  Future<Map<String, dynamic>> createAssistedBooking(String requestId, String seatId) async {
    await auth();
    final key = 'callcenter-$requestId-$seatId';
    final r = await dio.post(
      '/call-center/requests/$requestId/book',
      data: {'seat_id': seatId},
      options: Options(headers: {'Idempotency-Key': key}),
    );
    return Map<String, dynamic>.from(r.data);
  }
  Future<void> grantCallCenterAccess(String userId) async {
    await auth();
    await dio.post('/call-center/staff', data: {'user_id': userId});
  }

  Future<Map<String,dynamic>> profile() async { await auth(); final r = await dio.get('/users/me'); return Map<String,dynamic>.from(r.data); }
  Future<Map<String,dynamic>> dashboard() async { await auth(); final r = await dio.get('/admin/dashboard'); return Map<String,dynamic>.from(r.data); }
  Future<List<dynamic>> sharedRideOversight() async {
    await auth();
    final r = await dio.get('/shared-rides/oversight/admin');
    return List<dynamic>.from(r.data['items']);
  }
  Future<List<dynamic>> users() async { await auth(); final r = await dio.get('/admin/users'); return List<dynamic>.from(r.data['items']); }
  Future<List<dynamic>> phoneVerificationQueue({bool? verified}) async {
    await auth();
    final r = await dio.get('/admin/phone-verification', queryParameters: {if (verified != null) 'verified': verified});
    return List<dynamic>.from(r.data['items']);
  }
  Future<void> setPhoneVerified(String userId, bool verified, String note) async {
    await auth();
    await dio.patch('/admin/phone-verification/$userId', data: {'verified': verified, 'note': note});
  }
  Future<List<dynamic>> records(String resource) async { await auth(); final r = await dio.get('/admin/$resource'); return List<dynamic>.from(r.data['items']); }
  Future<List<dynamic>> operatorApplications({String status = 'pending'}) async { await auth(); final r = await dio.get('/operator-applications/admin', queryParameters: {'status': status}); return List<dynamic>.from(r.data['items']); }
  Future<List<dynamic>> driverApplications({String status = 'pending'}) async { await auth(); final r = await dio.get('/driver-applications/admin', queryParameters: {'status': status}); return List<dynamic>.from(r.data['items']); }
  Future<void> reviewDriverApplication(String id, String status, {String? note}) async { await auth(); await dio.patch('/driver-applications/admin/$id', data: {'status': status, 'review_note': note}); }
  Future<void> reviewOperatorApplication(String id, String status, {String? note}) async { await auth(); await dio.patch('/operator-applications/admin/$id', data: {'status': status, 'review_note': note}); }
  Future<List<dynamic>> cities() async { await auth(); final r = await dio.get('/admin/cities'); return List<dynamic>.from(r.data['items']); }
  Future<List<dynamic>> stations({int? cityId}) async { await auth(); final r = await dio.get('/admin/stations', queryParameters: {if (cityId != null) 'city_id': cityId}); return List<dynamic>.from(r.data['items']); }
  Future<void> createCity({required String name, required String region, String countryCode = 'ET', String locationType = 'unspecified'}) async {
    await auth(); await dio.post('/admin/cities', data: {'name': name, 'region': region, 'country_code': countryCode, 'location_type': locationType});
  }
  Future<void> updateCity({required int id, required String name, required String region, String countryCode = 'ET', String locationType = 'unspecified'}) async {
    await auth();
    await dio.patch('/admin/cities/$id', data: {'name': name, 'region': region, 'country_code': countryCode, 'location_type': locationType});
  }
  Future<Map<String, dynamic>> seedEthiopiaCityDirectory() async {
    await auth(); final r = await dio.post('/admin/cities/ethiopia-directory');
    return Map<String, dynamic>.from(r.data);
  }
  Future<void> createStation({required int cityId, required String name, String? address}) async {
    await auth(); await dio.post('/admin/stations', data: {'city_id': cityId, 'name': name, 'address': address});
  }
  Future<void> createOperator({required String ownerUserId, required String legalName, required String displayName, String? registrationNumber}) async {
    await auth(); await dio.post('/admin/operators', data: {'owner_user_id': ownerUserId, 'legal_name': legalName, 'display_name': displayName, 'registration_number': registrationNumber});
  }
  Future<void> createVehicle({required String operatorId, required String plateNumber, required String vehicleType, required int seatCapacity}) async {
    await auth(); await dio.post('/admin/vehicles', data: {'operator_id': operatorId, 'plate_number': plateNumber, 'vehicle_type': vehicleType, 'seat_capacity': seatCapacity});
  }
  Future<void> createRoute({required String originStationId, required String destinationStationId, String? operatorId, double? distanceKm}) async {
    await auth(); await dio.post('/admin/routes', data: {'origin_station_id': originStationId, 'destination_station_id': destinationStationId, 'operator_id': operatorId, 'distance_km': distanceKm});
  }
  Future<Map<String, dynamic>> createTrip({required String routeId, required String vehicleId, required String driverUserId, required String departureAt, String? arrivalEstimateAt, required int fareMinor, required List<String> seatCodes}) async {
    await auth();
    final response = await dio.post('/admin/trips', data: {'route_id': routeId, 'vehicle_id': vehicleId, 'driver_user_id': driverUserId, 'departure_at': departureAt, 'arrival_estimate_at': arrivalEstimateAt, 'fare_minor': fareMinor, 'currency': 'ETB', 'seat_codes': seatCodes});
    if (response.statusCode != 201 || response.data is! Map || response.data['id'] == null) {
      throw Exception('The server did not confirm that the trip was saved.');
    }
    return Map<String, dynamic>.from(response.data as Map);
  }
  Future<void> updateTrip(String id, String status) async { await auth(); await dio.patch('/admin/trips/$id/status', data: {'status': status, 'reason': 'Reviewed in Ethio Bus Admin App'}); }
  Future<void> setRouteActive(String id, bool active) async { await auth(); await dio.patch('/admin/routes/$id/active', queryParameters: {'active': active}); }
  Future<List<dynamic>> activity() async { await auth(); final r = await dio.get('/admin/activity'); return List<dynamic>.from(r.data['items']); }
  Future<void> updateApproval(String kind, String id, String status) async {
    await auth();
    final path = switch (kind) { 'user' => '/admin/users/$id/status', 'operator' => '/admin/operators/$id/status', 'vehicle' => '/admin/vehicles/$id/status', _ => throw Exception('Unsupported approval type') };
    final approvedStatus = kind == 'vehicle' && status == 'active' ? 'verified' : status;
    await dio.patch(path, data: {'status': approvedStatus, 'reason': 'Reviewed in Ethio Bus Admin App'});
  }
  Future<List<dynamic>> walletDeposits() async { await auth(); final r = await dio.get('/wallet/deposits/pending'); return List<dynamic>.from(r.data['items']); }
  Future<void> reviewWalletDeposit(String id, String action, String note) async { await auth(); await dio.post('/wallet/deposits/$id/review', data: {'action': action, 'review_note': note}); }
    Future<List<dynamic>> paymentReconciliation() async { await auth(); final r = await dio.get('/admin/payment-reconciliation'); return List<dynamic>.from(r.data['items']); }
  Future<List<dynamic>> refundReconciliation({String? status}) async {
    await auth();
    final r = await dio.get('/admin/refund-reconciliation', queryParameters: {if (status != null) 'status': status});
    return List<dynamic>.from(r.data['items']);
  }
  Future<void> reviewRefund(String id, String action, {String? adminNote, String? refundReference}) async {
    await auth();
    await dio.patch('/admin/refund-reconciliation/$id', data: {
      'action': action,
      if (adminNote != null && adminNote.trim().isNotEmpty) 'admin_note': adminNote.trim(),
      if (refundReference != null && refundReference.trim().isNotEmpty) 'refund_reference': refundReference.trim(),
    });
  }
  Future<List<dynamic>> incidents() async { await auth(); final r = await dio.get('/incidents'); return List<dynamic>.from(r.data['items']); }
  Future<void> updateIncident(String id, String status, {String? note}) async {
    await auth();
    await dio.patch('/incidents/$id/status', data: {'status': status, if (note != null) 'resolution_note': note});
  }

}

class AdminAuthRouter extends StatefulWidget {
  const AdminAuthRouter({super.key});
  @override
  State<AdminAuthRouter> createState() => _AdminAuthRouterState();
}

class _AdminAuthRouterState extends State<AdminAuthRouter> {
  late bool _hasSession = Supabase.instance.client.auth.currentSession != null;
  StreamSubscription<AuthState>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = Supabase.instance.client.auth.onAuthStateChange.listen((state) {
      if (!mounted) return;
      final next = state.session != null;
      if (next != _hasSession) setState(() => _hasSession = next);
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _hasSession ? const AdminGate() : const AdminLogin();
}

class AdminLogin extends StatefulWidget { const AdminLogin({super.key}); @override State<AdminLogin> createState() => _AdminLoginState(); }
class _AdminLoginState extends State<AdminLogin> {
  final email = TextEditingController(), phone = TextEditingController(), password = TextEditingController(), otp = TextEditingController();
  bool busy = false, usePhone = false, createAccount = false, awaitingOtp = false; String? error, info;
  String get normalizedPhone {
    var value = phone.text.trim().replaceAll(RegExp(r'[\s()-]'), '');
    if (value.startsWith('0')) value = '+251${value.substring(1)}';
    if (value.startsWith('251')) value = '+$value';
    return value;
  }
  Future<void> submit() async {
    final phoneValue = normalizedPhone;
    if (usePhone && !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(phoneValue)) { setState(() => error = 'Enter a valid phone number, e.g. +251912345678.'); return; }
    if (!usePhone && (email.text.trim().isEmpty || !email.text.contains('@'))) { setState(() => error = 'Enter a valid email address.'); return; }
    if (password.text.length < 8) { setState(() => error = 'Password must be at least 8 characters.'); return; }
    setState(() { busy = true; error = null; info = null; });
    try {
      if (createAccount) {
        if (!usePhone) throw Exception('Admin account self-registration is phone-only. Contact the system owner for staff authorization.');
        await authenticateWithPhonePassword(phone: phoneValue, password: password.text, createAccount: true);
        if (mounted) setState(() => info = 'Phone/password account created. Your phone number is not verified. Administrator role approval is still required before access.');
      } else {
        if (usePhone) {
          await authenticateWithPhonePassword(phone: phoneValue, password: password.text, createAccount: false);
        } else {
          await Supabase.instance.client.auth.signInWithPassword(email: email.text.trim(), password: password.text);
        }

      }
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> verifyOtp() async {
    if (otp.text.trim().length < 4) { setState(() => error = 'Enter the SMS verification code.'); return; }
    setState(() { busy = true; error = null; });
    try {
      await Supabase.instance.client.auth.verifyOTP(phone: normalizedPhone, token: otp.text.trim(), type: OtpType.sms);
      if (mounted) setState(() { awaitingOtp = false; info = 'Phone verified. Admin role approval is still required; account creation does not grant administrator access.'; });
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> resendOtp() async {
    setState(() { busy = true; error = null; });
    try { await Supabase.instance.client.auth.resend(type: OtpType.sms, phone: normalizedPhone); if (mounted) setState(() => info = 'A new SMS code was sent.'); }
    catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  @override void dispose() { email.dispose(); phone.dispose(); password.dispose(); otp.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Scaffold(body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Icon(Icons.admin_panel_settings, color: green, size: 72), Text('Ethio Bus Admin', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: green, fontWeight: FontWeight.bold)), const SizedBox(height: 8), Text(AppLocalizations.of(context)!.authRestrictedStaff, textAlign: TextAlign.center), const SizedBox(height: 24),
    if (!awaitingOtp) ...[
      Wrap(spacing: 8, children: [
        if (!createAccount) ChoiceChip(label: Text(AppLocalizations.of(context)!.authEmail), selected: !usePhone, onSelected: busy ? null : (_) => setState(() { usePhone = false; error = null; info = null; })),
        ChoiceChip(label: Text(AppLocalizations.of(context)!.authPhoneNumber), selected: usePhone, onSelected: busy ? null : (_) => setState(() { usePhone = true; error = null; info = null; })),
      ]),
      const SizedBox(height: 12),
      if (usePhone) TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.authPhoneNumber, hintText: AppLocalizations.of(context)!.authPhoneHint, border: OutlineInputBorder()))
      else TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.authAdminEmail, border: OutlineInputBorder())),
      const SizedBox(height: 12),
      TextField(controller: password, obscureText: true, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.authPassword, border: OutlineInputBorder())),
    ] else ...[
      Text(AppLocalizations.of(context)!.adminSmsCodeSentTo(normalizedPhone)),
      TextField(controller: otp, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminSmsVerificationCode, border: OutlineInputBorder())),
      TextButton(onPressed: busy ? null : resendOtp, child: Text(AppLocalizations.of(context)!.adminResendCode)),
    ],
    if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
    if (info != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(info!, style: const TextStyle(color: green))),
    const SizedBox(height: 16),
    FilledButton(onPressed: busy ? null : awaitingOtp ? verifyOtp : submit, child: Text(busy ? AppLocalizations.of(context)!.authPleaseWait : awaitingOtp ? AppLocalizations.of(context)!.authVerifyPhone : createAccount ? AppLocalizations.of(context)!.authCreateAccount : AppLocalizations.of(context)!.authSignInSecurely)),
    if (!awaitingOtp) TextButton(onPressed: busy ? null : () => setState(() { createAccount = !createAccount; if (createAccount) usePhone = true; error = null; info = null; }), child: Text(createAccount ? AppLocalizations.of(context)!.authAlreadyRegistered : AppLocalizations.of(context)!.authNeedPhoneAccount)),
  ])))));
}

class AdminGate extends StatefulWidget { const AdminGate({super.key}); @override State<AdminGate> createState() => _AdminGateState(); }
class _AdminGateState extends State<AdminGate> {
  final api = AdminApi(); bool loading = true; String? error;
  @override void initState() { super.initState(); verify(); }
  Future<void> verify() async {
    try { final p = await api.profile(); final roles = List<String>.from(p['roles'] ?? []); if (!roles.contains('admin')) throw Exception('This account does not have the administrator role.');
      if (mounted) Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => AdminHome(api: api)));
    } catch (e) { if (mounted) setState(() { loading = false; error = e.toString(); }); }
  }
  @override Widget build(BuildContext context) => Scaffold(body: Center(child: loading ? const CircularProgressIndicator() : Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.lock, size: 52), Text(error ?? 'Access denied', textAlign: TextAlign.center), const SizedBox(height: 16), FilledButton(onPressed: () async { await Supabase.instance.client.auth.signOut(); }, child: const Text('Sign out'))]))));
}

class AdminHome extends StatefulWidget { const AdminHome({super.key, required this.api}); final AdminApi api; @override State<AdminHome> createState() => _AdminHomeState(); }
class _AdminHomeState extends State<AdminHome> {
  int tab = 0;
  StreamSubscription<String>? _pushTokenSubscription;

  @override
  void initState() {
    super.initState();
    _setupPush();
  }

  Future<void> _setupPush() async {
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      final token = await messaging.getToken();
      if (token != null) await widget.api.registerDevice(token);
      _pushTokenSubscription ??= messaging.onTokenRefresh.listen((next) async {
        try {
          await widget.api.registerDevice(next);
        } catch (_) {}
      });
    } catch (_) {
      // The in-app inbox remains available without native Firebase setup.
    }
  }

  @override
  void dispose() {
    _pushTokenSubscription?.cancel();
    super.dispose();
  }

  void _openMorePage(Widget page, String title) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(child: page),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        leading: const Padding(padding: EdgeInsets.all(12), child: _RubiAdminMark(size: 28)),
        title: const Text('Rubi Bus Admin'),
        actions: [
          IconButton(
            tooltip: l10n.walletDepositReviewTitle,
            icon: const Icon(Icons.account_balance_wallet_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AdminWalletDepositsPage(api: widget.api),
              ),
            ),
          ),
          IconButton(
            tooltip: l10n.notificationsTitle,
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AdminAppNotificationsPage(api: widget.api),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: () async {
              try {
                final token = await FirebaseMessaging.instance.getToken();
                if (token != null) await widget.api.unregisterDevice(token);
              } catch (_) {}
              await Supabase.instance.client.auth.signOut();
            },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: IndexedStack(
        index: tab,
        children: [
          DashboardPage(api: widget.api),
          UsersPage(api: widget.api),
          TripsPage(api: widget.api),
          OperatorApplicationsPage(api: widget.api),
          AdminMorePage(
            onOpenFleet: () => _openMorePage(
              FleetPage(api: widget.api),
              l10n.adminNavFleet,
            ),
            onOpenActivity: () => _openMorePage(
              ActivityPage(api: widget.api),
              l10n.adminNavActivity,
            ),
            onOpenSafety: () => _openMorePage(
              AdminIncidentsPage(api: widget.api),
              l10n.adminNavSafety,
            ),
            onOpenDrivers: () => _openMorePage(
              DriverApplicationsPage(api: widget.api),
              l10n.adminNavDrivers,
            ),
            onOpenCallCenter: () => _openMorePage(
              CallCenterQueuePage(api: widget.api),
              l10n.adminNavCallCenter,
            ),
            onOpenCities: () => _openMorePage(
              ReferenceDataPage(api: widget.api),
              l10n.adminCitiesAndStations,
            ),
            onOpenPhoneVerification: () => _openMorePage(
              PhoneVerificationPage(api: widget.api),
              l10n.adminPhoneVerification,
            ),
            onOpenPayments: () => _openMorePage(
              PaymentReconciliationPage(api: widget.api),
              l10n.paymentReconciliation,
            ),
            onOpenRefunds: () => _openMorePage(
              RefundReviewPage(api: widget.api),
              l10n.adminRefunds,
            ),
            onOpenSharedRides: () => _openMorePage(
              AdminSharedRideOversightPage(api: widget.api),
              l10n.sharedRideOversightTitle,
            ),
            onOpenWalletDeposits: () => _openMorePage(
              AdminWalletDepositsPage(api: widget.api),
              l10n.walletDepositReviewTitle,
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (value) => setState(() => tab = value),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.dashboard_outlined),
            label: l10n.adminNavOverview,
          ),
          NavigationDestination(
            icon: const Icon(Icons.people_outline),
            label: l10n.adminNavUsers,
          ),
          NavigationDestination(
            icon: const Icon(Icons.route),
            label: l10n.adminNavTrips,
          ),
          NavigationDestination(
            icon: const Icon(Icons.assignment_outlined),
            label: l10n.adminNavApplications,
          ),
          NavigationDestination(
            icon: const Icon(Icons.grid_view_rounded),
            label: l10n.settings,
          ),
        ],
      ),
    );
  }
}

class AdminMorePage extends StatelessWidget {
  const AdminMorePage({
    super.key,
    required this.onOpenFleet,
    required this.onOpenActivity,
    required this.onOpenSafety,
    required this.onOpenDrivers,
    required this.onOpenCallCenter,
    required this.onOpenCities,
    required this.onOpenPhoneVerification,
    required this.onOpenPayments,
    required this.onOpenRefunds,
    required this.onOpenSharedRides,
    required this.onOpenWalletDeposits,
  });

  final VoidCallback onOpenFleet;
  final VoidCallback onOpenActivity;
  final VoidCallback onOpenSafety;
  final VoidCallback onOpenDrivers;
  final VoidCallback onOpenCallCenter;
  final VoidCallback onOpenCities;
  final VoidCallback onOpenPhoneVerification;
  final VoidCallback onOpenPayments;
  final VoidCallback onOpenRefunds;
  final VoidCallback onOpenSharedRides;
  final VoidCallback onOpenWalletDeposits;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(Icons.admin_panel_settings_outlined, color: Theme.of(context).colorScheme.onPrimaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.settings,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
        Card(
          child: Column(
            children: [
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.location_city_outlined),
                title: Text(l10n.adminCitiesAndStations),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenCities,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.verified_user_outlined),
                title: Text(l10n.adminPhoneVerification),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenPhoneVerification,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.payments_outlined),
                title: Text(l10n.paymentReconciliation),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenPayments,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.assignment_return_outlined),
                title: Text(l10n.adminRefunds),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenRefunds,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.people_alt_outlined),
                title: Text(l10n.sharedRideOversightTitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenSharedRides,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: Text(l10n.walletDepositReviewTitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenWalletDeposits,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.directions_bus_outlined),
                title: Text(l10n.adminNavFleet),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenFleet,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.history),
                title: Text(l10n.adminNavActivity),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenActivity,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.health_and_safety_outlined),
                title: Text(l10n.adminNavSafety),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenSafety,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.drive_eta_outlined),
                title: Text(l10n.adminNavDrivers),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenDrivers,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                minVerticalPadding: 12,
                leading: const Icon(Icons.support_agent),
                title: Text(l10n.adminNavCallCenter),
                trailing: const Icon(Icons.chevron_right),
                onTap: onOpenCallCenter,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AdminAppNotificationsPage extends StatefulWidget {
  const AdminAppNotificationsPage({super.key, required this.api});
  final AdminApi api;
  @override State<AdminAppNotificationsPage> createState() => _AdminAppNotificationsPageState();
}
class _AdminAppNotificationsPageState extends State<AdminAppNotificationsPage> {
  late Future<List<dynamic>> future = widget.api.notifications();
  Future<void> refresh() async { final next = widget.api.notifications(); setState(() => future = next); await next; }
  Future<void> markRead(String id) async {
    try { await widget.api.markNotificationRead(id); await refresh(); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.adminCouldNotUpdateNotification}: $e'))); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.notificationsTitle), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load notifications: ${snapshot.error}')));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.noNotifications));
      return RefreshIndicator(onRefresh: refresh, child: ListView.separated(
        padding: const EdgeInsets.all(12), itemCount: items.length, separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final item = Map<String,dynamic>.from(items[index] as Map);
          final unread = item['read_at'] == null;
          return ListTile(leading: Icon(unread ? Icons.notifications_active : Icons.notifications_none, color: unread ? Colors.green : null),
            title: Text(item['title']?.toString() ?? 'Ethio Bus update', style: TextStyle(fontWeight: unread ? FontWeight.bold : FontWeight.normal)),
            subtitle: Text(item['body']?.toString() ?? ''),
            trailing: unread ? TextButton(onPressed: () => markRead(item['id'].toString()), child: Text(AppLocalizations.of(context)!.markRead)) : const Icon(Icons.check, size: 18),
          );
        },
      ));
    }),
  );
}

class DashboardPage extends StatefulWidget { const DashboardPage({super.key, required this.api}); final AdminApi api; @override State<DashboardPage> createState() => _DashboardPageState(); }
class _DashboardPageState extends State<DashboardPage> {
  late Future<Map<String,dynamic>> future = widget.api.dashboard();
  Future<void> refresh() async { setState(() => future = widget.api.dashboard()); await future; }
  Future<void> action(Map item, String status) async { try { await widget.api.updateApproval(item['kind'], item['id'], status); if (mounted) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${item['title']} updated: $status'))); refresh(); } } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Update failed: $e'))); } }
  @override Widget build(BuildContext context) => FutureBuilder<Map<String,dynamic>>(future: future, builder: (context, snap) {
    if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snap.hasError) return ErrorPanel(error: snap.error.toString(), retry: refresh);
    final metrics = Map<String,dynamic>.from(snap.data!['metrics']); final pending = List<Map<String,dynamic>>.from((snap.data!['pending_approvals'] as List).map((e) => Map<String,dynamic>.from(e)));
    return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 28), children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface.withOpacity(0.82),
                borderRadius: BorderRadius.circular(17),
              ),
              child: Icon(
                Icons.admin_panel_settings_outlined,
                size: 28,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                AppLocalizations.of(context)!.adminOverview,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, childAspectRatio: 1.65, crossAxisSpacing: 10, mainAxisSpacing: 10, children: [MetricCard(AppLocalizations.of(context)!.adminMetricTotalUsers, metrics['total_users']), MetricCard(AppLocalizations.of(context)!.adminMetricPendingUsers, metrics['pending_users']), MetricCard(AppLocalizations.of(context)!.adminMetricPendingOperators, metrics['pending_operators']), MetricCard(AppLocalizations.of(context)!.adminMetricPendingVehicles, metrics['pending_vehicles']), MetricCard(AppLocalizations.of(context)!.adminMetricActiveTrips, metrics['active_trips']), MetricCard(AppLocalizations.of(context)!.adminMetricConfirmedBookings, metrics['confirmed_bookings']), MetricCard(AppLocalizations.of(context)!.adminMetricSuccessfulPayments, metrics['successful_payments']), MetricCard(AppLocalizations.of(context)!.adminMetricAcceptedScans, metrics['accepted_scans'])]),
      Card(child: ListTile(leading: const Icon(Icons.verified_user_outlined, color: green), title: Text(AppLocalizations.of(context)!.adminPhoneVerification), subtitle: Text(AppLocalizations.of(context)!.adminPhoneVerificationDescription), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PhoneVerificationPage(api: widget.api))))),
      Card(child: ListTile(leading: const Icon(Icons.payments_outlined, color: green), title: Text(AppLocalizations.of(context)!.paymentReconciliation), subtitle: Text(AppLocalizations.of(context)!.adminPaymentReviewDescription), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PaymentReconciliationPage(api: widget.api))))),
      Card(child: ListTile(leading: const Icon(Icons.assignment_return_outlined, color: green), title: Text(AppLocalizations.of(context)!.adminRefunds), subtitle: Text(AppLocalizations.of(context)!.adminRefundsDescription), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RefundReviewPage(api: widget.api))))),
      Card(child: ListTile(leading: const Icon(Icons.people_alt_outlined, color: green), title: Text(AppLocalizations.of(context)!.sharedRideOversightTitle), subtitle: Text(AppLocalizations.of(context)!.sharedRideOversightDescription), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AdminSharedRideOversightPage(api: widget.api))))),
      const SizedBox(height: 22), Text(AppLocalizations.of(context)!.pendingApprovals, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)), const SizedBox(height: 8),
      if (pending.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(20), child: Text(AppLocalizations.of(context)!.noPendingApprovals))),
      ...pending.map((item) => Card(child: ListTile(isThreeLine: true, leading: Icon(item['kind'] == 'vehicle' ? Icons.directions_bus : item['kind'] == 'operator' ? Icons.business : Icons.person), title: Text('${item['title']}'), subtitle: Text('${item['kind']} • ${item['status']}\n${DateFormat.yMMMd().format(DateTime.parse(item['created_at']).toLocal())}'), trailing: PopupMenuButton<String>(tooltip: AppLocalizations.of(context)!.adminReviewAction, onSelected: (v) => action(item, v), itemBuilder: (_) => [PopupMenuItem(value: 'active', child: Text(AppLocalizations.of(context)!.adminApproveActivate)), PopupMenuItem(value: 'rejected', child: Text(AppLocalizations.of(context)!.adminReject))])))),
    ]));
  });
}

class AdminSharedRideOversightPage extends StatefulWidget {
  const AdminSharedRideOversightPage({super.key, required this.api});
  final AdminApi api;
  @override State<AdminSharedRideOversightPage> createState() => _AdminSharedRideOversightPageState();
}

class _AdminSharedRideOversightPageState extends State<AdminSharedRideOversightPage> {
  late Future<List<dynamic>> future = widget.api.sharedRideOversight();
  Future<void> refresh() async { final next = widget.api.sharedRideOversight(); setState(() => future = next); await next; }
  String money(dynamic minor, dynamic currency) => '${currency ?? 'ETB'} ${((minor is num ? minor : 0) / 100).toStringAsFixed(2)}';
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.sharedRideOversightTitle), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      final l10n = AppLocalizations.of(context)!;
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [Text('${l10n.sharedRideLoadError}: ${snapshot.error}'), TextButton(onPressed: refresh, child: Text(l10n.sharedRideTryAgain))])));
      final rides = snapshot.data ?? [];
      if (rides.isEmpty) return Center(child: Text(l10n.sharedRideEmpty));
      return RefreshIndicator(onRefresh: refresh, child: ListView.separated(padding: const EdgeInsets.all(12), itemCount: rides.length, separatorBuilder: (_, __) => const SizedBox(height: 8), itemBuilder: (context, index) {
        final ride = Map<String, dynamic>.from(rides[index] as Map);
        final departure = DateTime.tryParse(ride['departure_at']?.toString() ?? '')?.toLocal();
          final rideStatus = switch (ride['status']?.toString()) {
            'published' => l10n.sharedRideStatusPublished,
            'cancelled' => l10n.sharedRideStatusCancelled,
            final value => value?.replaceAll('_', ' ') ?? l10n.sharedRideStatus,
          };
        return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text('${ride['origin_label']} → ${ride['destination_label']}', style: Theme.of(context).textTheme.titleMedium)), Chip(label: Text(rideStatus))]),
          const SizedBox(height: 6),
          Text('${l10n.sharedRideDriver}: ${ride['driver_name'] ?? 'Not available'} • ${l10n.sharedRideOperator}: ${ride['operator_name'] ?? 'Not assigned'} • ${l10n.sharedRideVehicle}: ${ride['plate_number'] ?? '—'}'),
          Text('${l10n.sharedRideDeparture}: ${departure == null ? '—' : DateFormat.yMMMd().add_jm().format(departure)}'),
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 6, children: [Text('${l10n.sharedRideRequestCount}: ${ride['request_count'] ?? 0}'), Text('${l10n.sharedRideWaitingRequests}: ${ride['pending_requests'] ?? 0}'), Text('${l10n.sharedRideSeatsRemaining}: ${ride['seats_remaining'] ?? 0}'), Text('${l10n.sharedRideFare}: ${money(ride['fare_per_seat_minor'], ride['currency'])}')]),
        ])));
      }));
    }),
  );
}
class AdminWalletDepositsPage extends StatefulWidget {
  const AdminWalletDepositsPage({super.key, required this.api});
  final AdminApi api;
  @override State<AdminWalletDepositsPage> createState() => _AdminWalletDepositsPageState();
}
class _AdminWalletDepositsPageState extends State<AdminWalletDepositsPage> {
  late Future<List<dynamic>> future = widget.api.walletDeposits();
  bool busy = false;
  Future<void> refresh() async { final next = widget.api.walletDeposits(); setState(() => future = next); await next; }
  Future<void> review(Map<String, dynamic> item, String action) async {
    final note = TextEditingController();
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(action == 'approve' ? AppLocalizations.of(context)!.walletDepositReviewTitle : AppLocalizations.of(context)!.walletDepositReviewTitle),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(AppLocalizations.of(context)!.walletDepositVerifyNotice),
        const SizedBox(height: 8),
        if (action == 'approve')
          Text(AppLocalizations.of(context)!.walletDepositIndependentVerificationInstruction),
        const SizedBox(height: 12),
        TextField(controller: note, minLines: 2, maxLines: 4, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.walletDepositReviewNote)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppLocalizations.of(context)!.cancelLabel)),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action == 'approve' ? AppLocalizations.of(context)!.walletDepositApproveCredit : AppLocalizations.of(context)!.walletDepositReject)),
      ],
    ));
    if (accepted != true) { note.dispose(); return; }
    if (action == 'approve' && note.text.trim().length < 8) {
      note.dispose();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.walletDepositIndependentVerificationRequired)),
      );
      return;
    }
    setState(() => busy = true);
    try {
      await widget.api.reviewWalletDeposit(item['id'].toString(), action, note.text.trim());
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(action == 'approve' ? AppLocalizations.of(context)!.walletDepositApprovedNotice : AppLocalizations.of(context)!.walletDepositRejectedNotice)));
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.walletDepositReviewFailed}: $e')));
    } finally { note.dispose(); if (mounted) setState(() => busy = false); }
  }
  Future<void> viewProof(String path) async {
    setState(() => busy = true);
    try {
      final bytes = await Supabase.instance.client.storage.from('wallet-deposit-proofs').download(path);
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (ctx) => Dialog(child: Padding(
        padding: const EdgeInsets.all(12), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(AppLocalizations.of(context)!.walletDepositProofTitle),
          SizedBox(width: 420, height: 520, child: InteractiveViewer(child: Image.memory(bytes, fit: BoxFit.contain))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppLocalizations.of(context)!.walletDepositProofClose)),
        ]),
      )));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open proof: $e'))); }
    finally { if (mounted) setState(() => busy = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.walletDepositReviewTitle), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return ErrorPanel(error: snap.error.toString(), retry: refresh);
      final items = snap.data ?? [];
      if (items.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.walletDepositNoPending));
      return ListView(padding: const EdgeInsets.all(12), children: items.map((raw) {
        final item = Map<String, dynamic>.from(raw as Map);
        final amount = ((item['amount_minor'] as num) / 100).toStringAsFixed(2);
        return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item['passenger_name']?.toString() ?? item['passenger_user_id'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
          Text('${item['sender_bank_name']}'),
          Text('${AppLocalizations.of(context)!.walletDepositSenderAccount}: ${item['sender_account_last4']}'),
          Text('${AppLocalizations.of(context)!.walletDepositSender}: ${item['sender_name']}'),
          Text('${AppLocalizations.of(context)!.amountLabel}: ${item['currency']} $amount'),
          Text('${AppLocalizations.of(context)!.walletDepositReference}: ${item['transfer_reference']}'),
          if (item['proof_object_path'] != null) TextButton.icon(onPressed: busy ? null : () => viewProof(item['proof_object_path'].toString()), icon: const Icon(Icons.receipt_long), label: Text(AppLocalizations.of(context)!.walletDepositViewProof)),
          Wrap(spacing: 8, children: [
            OutlinedButton(onPressed: busy ? null : () => review(item, 'reject'), child: Text(AppLocalizations.of(context)!.walletDepositReject)),
            FilledButton(onPressed: busy ? null : () => review(item, 'approve'), child: Text(AppLocalizations.of(context)!.walletDepositApproveCredit)),
          ]),
        ])));
      }).toList());
    }),
  );
}

class MetricCard extends StatelessWidget { const MetricCard(this.label, this.value, {super.key}); final String label; final dynamic value; @override Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [Text('${value ?? 0}', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold, color: green)), const SizedBox(height: 4), Text(label, maxLines: 2, overflow: TextOverflow.ellipsis)]))); }

class UsersPage extends StatefulWidget { const UsersPage({super.key, required this.api}); final AdminApi api; @override State<UsersPage> createState() => _UsersPageState(); }
class _UsersPageState extends State<UsersPage> {
  late Future<List<dynamic>> future = widget.api.users();
  Future<void> refresh() async { setState(() => future = widget.api.users()); await future; }
  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snap) {
    if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snap.hasError) return ErrorPanel(error: snap.error.toString(), retry: refresh);
    return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(12), children: [Text(AppLocalizations.of(context)!.adminRegisteredAccounts, style: Theme.of(context).textTheme.titleLarge), ...snap.data!.map((raw) { final u = Map<String,dynamic>.from(raw); return Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.person)), title: Text(u['full_name'] ?? AppLocalizations.of(context)!.adminUnnamed), subtitle: Text('${u['roles']} • ${u['status']}\n${u['phone_e164'] ?? AppLocalizations.of(context)!.adminPhoneNotProvided}'), isThreeLine: true)); })]));
  });
}

class PhoneVerificationPage extends StatefulWidget {
  const PhoneVerificationPage({super.key, required this.api});
  final AdminApi api;
  @override State<PhoneVerificationPage> createState() => _PhoneVerificationPageState();
}
class _PhoneVerificationPageState extends State<PhoneVerificationPage> {
  late Future<List<dynamic>> future = widget.api.phoneVerificationQueue();
  bool busy = false;
  Future<void> refresh() async { final next = widget.api.phoneVerificationQueue(); setState(() => future = next); await next; }

  Future<void> review(Map<String, dynamic> user, bool verified) async {
    final note = TextEditingController();
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(verified ? AppLocalizations.of(ctx)!.adminVerifyPhone : AppLocalizations.of(ctx)!.adminRevokePhone),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${AppLocalizations.of(ctx)!.adminAccount}: ${user['full_name'] ?? AppLocalizations.of(ctx)!.adminUser}\n${AppLocalizations.of(ctx)!.adminPhone}: ${user['phone_e164']}'),
        const SizedBox(height: 12),
        TextField(controller: note, minLines: 2, maxLines: 4, decoration: InputDecoration(
          labelText: AppLocalizations.of(ctx)!.adminVerificationEvidence, hintText: AppLocalizations.of(ctx)!.adminIndependentCheckHint, border: OutlineInputBorder())),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppLocalizations.of(ctx)!.cancel)),
        FilledButton(onPressed: () => Navigator.pop(ctx, note.text.trim().length >= 8), child: Text(verified ? AppLocalizations.of(ctx)!.adminConfirmVerification : AppLocalizations.of(ctx)!.adminConfirmRevocation)),
      ],
    ));
    final reason = note.text.trim();
    note.dispose();
    if (accepted != true || reason.length < 8) return;
    setState(() => busy = true);
    try {
      await widget.api.setPhoneVerified(user['id'].toString(), verified, reason);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(verified ? AppLocalizations.of(context)!.adminPhoneVerificationRecorded : AppLocalizations.of(context)!.adminPhoneVerificationRevoked)));
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.adminCouldNotUpdatePhoneVerification}: $e')));
    } finally { if (mounted) setState(() => busy = false); }
  }

  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snap) {
    if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snap.hasError) return ErrorPanel(error: '${AppLocalizations.of(context)!.adminCouldNotLoadPhoneQueue}: ${snap.error}', retry: refresh);
    final items = snap.data ?? [];
    return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(12), children: [
      Row(children: [Expanded(child: Text(AppLocalizations.of(context)!.adminPhoneChecks, style: Theme.of(context).textTheme.titleLarge)), IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
      Text(AppLocalizations.of(context)!.adminPhoneVerificationWarning),
      const SizedBox(height: 10),
      if (items.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(18), child: Text(AppLocalizations.of(context)!.adminNoPhonesToReview))),
      ...items.map((raw) {
        final user = Map<String, dynamic>.from(raw as Map);
        final verified = user['phone_verified'] == true;
        return Card(child: ListTile(
          leading: Icon(verified ? Icons.verified_user : Icons.phone_android, color: verified ? green : null),
          title: Text(user['full_name']?.toString() ?? AppLocalizations.of(context)!.adminUnnamedAccount),
          subtitle: Text('${user['phone_e164']}\n${AppLocalizations.of(context)!.adminStatus}: ${verified ? AppLocalizations.of(context)!.adminVerifiedByAdmin : AppLocalizations.of(context)!.adminNotVerified}${user['phone_verification_note'] == null ? '' : '\nNote: ${user['phone_verification_note']}'}'),
          isThreeLine: true,
          trailing: busy ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)) : TextButton(
            onPressed: () => review(user, !verified),
            child: Text(verified ? AppLocalizations.of(context)!.adminRevoke : AppLocalizations.of(context)!.adminVerify),
          ),
        ));
      }),
    ]));
  });
}

class FleetPage extends StatefulWidget { const FleetPage({super.key, required this.api}); final AdminApi api; @override State<FleetPage> createState() => _FleetPageState(); }
class _FleetPageState extends State<FleetPage> {
  String kind = 'operators'; late Future<List<dynamic>> future = widget.api.records(kind);
  Future<void> load(String value) async { setState(() { kind = value; future = widget.api.records(value); }); await future; }
  void message(String value) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value))); }
  Future<void> addRecord() async {
    try {
      if (kind == 'operators') {
        final users = await widget.api.users();
        final eligible = users.where((u) => u['status'] == 'active' && (u['roles'] as List? ?? []).contains('operator')).toList();
        if (!mounted) return;
        if (eligible.isEmpty) { message('No active users with the operator role. Complete verified operator onboarding first.'); return; }
        final legal = TextEditingController(), display = TextEditingController(), reg = TextEditingController();
        String? owner = eligible.first['id'].toString();
        final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
          title: Text(AppLocalizations.of(context)!.adminRegisterOperator),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(initialValue: owner, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminActiveOperatorUser), items: eligible.map((u) => DropdownMenuItem(value: u['id'].toString(), child: Text('${u['full_name']}'))).toList(), onChanged: (v) => setD(() => owner = v)),
            TextField(controller: legal, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminLegalName)),
            TextField(controller: display, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminDisplayName)),
            TextField(controller: reg, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminRegistrationNumberOptional)),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppLocalizations.of(context)!.cancel)), FilledButton(onPressed: () => Navigator.pop(ctx, owner != null && legal.text.trim().length >= 2 && display.text.trim().length >= 2), child: const Text('Create'))])));
        if (ok == true && owner != null) { await widget.api.createOperator(ownerUserId: owner!, legalName: legal.text.trim(), displayName: display.text.trim(), registrationNumber: reg.text.trim().isEmpty ? null : reg.text.trim()); message('Operator registered.'); }
        legal.dispose(); display.dispose(); reg.dispose();
      } else if (kind == 'vehicles') {
        final operators = await widget.api.records('operators');
        if (!mounted) return;
        if (operators.isEmpty) { message('Register an operator first.'); return; }
        final plate = TextEditingController(), type = TextEditingController(), seats = TextEditingController();
        String? operatorId = operators.first['id'].toString();
        final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
          title: Text(AppLocalizations.of(context)!.adminRegisterVehicle),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(initialValue: operatorId, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminOperator), items: operators.map((o) => DropdownMenuItem(value: o['id'].toString(), child: Text(o['display_name'].toString()))).toList(), onChanged: (v) => setD(() => operatorId = v)),
            TextField(controller: plate, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminPlateNumber)),
            TextField(controller: type, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminVehicleType)),
            TextField(controller: seats, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminSeatCapacity)),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppLocalizations.of(context)!.cancelLabel)), FilledButton(onPressed: () => Navigator.pop(ctx, operatorId != null && plate.text.trim().length >= 3 && type.text.trim().length >= 2 && (int.tryParse(seats.text) ?? 0) > 0), child: const Text('Create'))])));
        if (ok == true && operatorId != null) { await widget.api.createVehicle(operatorId: operatorId!, plateNumber: plate.text.trim().toUpperCase(), vehicleType: type.text.trim(), seatCapacity: int.parse(seats.text)); message('Vehicle registered as pending verification.'); }
        plate.dispose(); type.dispose(); seats.dispose();
      } else if (kind == 'routes') {
        final stations = await widget.api.stations();
        final operators = await widget.api.records('operators');
        if (!mounted) return;
        if (stations.length < 2) { message('Add at least two verified stations before creating a route.'); return; }
        final distance = TextEditingController();
        String? origin = stations.first['id'].toString(), destination = stations[1]['id'].toString();
        String? operatorId;
        final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
          title: Text(AppLocalizations.of(context)!.adminCreateRoute),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(initialValue: origin, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminOriginStation), items: stations.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text('${s['name']} • ${s['city_name']}'))).toList(), onChanged: (v) => setD(() => origin = v)),
            DropdownButtonFormField<String>(initialValue: destination, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminDestinationStation), items: stations.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text('${s['name']} • ${s['city_name']}'))).toList(), onChanged: (v) => setD(() => destination = v)),
            DropdownButtonFormField<String?>(initialValue: operatorId, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminOptionalOperator), items: [DropdownMenuItem<String?>(value: null, child: Text(AppLocalizations.of(context)!.adminOpenRoute)), ...operators.map((o) => DropdownMenuItem<String?>(value: o['id'].toString(), child: Text(o['display_name'].toString())))], onChanged: (v) => setD(() => operatorId = v)),
            TextField(controller: distance, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminDistanceKmOptional)),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppLocalizations.of(context)!.cancelLabel)), FilledButton(onPressed: () => Navigator.pop(ctx, origin != null && destination != null && origin != destination && (distance.text.trim().isEmpty || (double.tryParse(distance.text) ?? 0) > 0)), child: const Text('Create'))])));
        if (ok == true && origin != null && destination != null) { await widget.api.createRoute(originStationId: origin!, destinationStationId: destination!, operatorId: operatorId, distanceKm: distance.text.trim().isEmpty ? null : double.parse(distance.text)); message('Route created.'); }
        distance.dispose();

      } else {
        final allRoutes = (await widget.api.records('routes')).where((r) => r['active'] == true).toList();
        final vehicles = (await widget.api.records('vehicles')).where((v) => v['status'] == 'verified').toList();
        final routes = allRoutes.where((route) => vehicles.any((vehicle) =>
          route['operator_id'] == null || vehicle['operator_id'].toString() == route['operator_id'].toString()
        )).toList();
        final users = await widget.api.users();
        final drivers = users.where((u) => u['status'] == 'active' && (u['roles'] as List? ?? []).contains('driver')).toList();
        if (!mounted) return;
        if (routes.isEmpty || vehicles.isEmpty || drivers.isEmpty) {
          message('Trip scheduling requires an active route, a compatible verified vehicle, and an active driver-role user.');
          return;
        }
        final departure = TextEditingController();
        final arrival = TextEditingController();
        final fare = TextEditingController();
        final seats = TextEditingController();
        String? routeId = routes.first['id'].toString();
        List<dynamic> compatibleVehicles() => vehicles.where((v) {
          final selectedRoute = routes.firstWhere((r) => r['id'].toString() == routeId);
          return selectedRoute['operator_id'] == null || v['operator_id'].toString() == selectedRoute['operator_id'].toString();
        }).toList();
        String? vehicleId = compatibleVehicles().first['id'].toString();
        String? driverId = drivers.first['id'].toString();
        final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
          title: Text(AppLocalizations.of(context)!.adminScheduleTrip),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(initialValue: routeId, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminActiveRoute), items: routes.map((r) => DropdownMenuItem(value: r['id'].toString(), child: Text('${r['origin_station']} → ${r['destination_station']}'))).toList(), onChanged: (v) => setD(() { routeId = v; vehicleId = compatibleVehicles().first['id'].toString(); })),
            DropdownButtonFormField<String>(key: ValueKey(routeId), initialValue: vehicleId, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminVerifiedVehicle), items: compatibleVehicles().map((v) => DropdownMenuItem(value: v['id'].toString(), child: Text('${v['plate_number']} • ${v['seat_capacity']} seats'))).toList(), onChanged: (v) => setD(() => vehicleId = v)),
            DropdownButtonFormField<String>(initialValue: driverId, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminActiveDriver), items: drivers.map((d) => DropdownMenuItem(value: d['id'].toString(), child: Text(d['full_name'].toString()))).toList(), onChanged: (v) => setD(() => driverId = v)),
            TextField(controller: departure, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminDepartureTimezone, hintText: '2027-01-15T08:00:00+03:00')),
            TextField(controller: arrival, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminArrivalEstimateOptional)),
            TextField(controller: fare, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminFareEtb)),
            TextField(controller: seats, maxLines: 3, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminSeatCodes, hintText: '1A, 1B, 2A, 2B')),
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(AppLocalizations.of(context)!.adminSeatCodeGuidance, style: TextStyle(fontSize: 12))),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppLocalizations.of(context)!.cancelLabel)), FilledButton(onPressed: () {
            final dep = DateTime.tryParse(departure.text.trim());
            final arrText = arrival.text.trim();
            final arr = arrText.isEmpty ? null : DateTime.tryParse(arrText);
            final fareValue = double.tryParse(fare.text.trim());
            final codes = seats.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
            final cap = vehicles.firstWhere((v) => v['id'].toString() == vehicleId)['seat_capacity'] as int;
            final hasZone = (String value) => value.endsWith('Z') || RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(value);
            Navigator.pop(ctx, routeId != null && vehicleId != null && driverId != null && dep != null && hasZone(departure.text.trim()) && (arrText.isEmpty || (arr != null && hasZone(arrText) && arr.isAfter(dep))) && fareValue != null && fareValue >= 0 && codes.length == cap && codes.toSet().length == codes.length && codes.every((c) => c.length <= 20));
          }, child: Text(AppLocalizations.of(context)!.adminSchedule))])));
        if (ok == true && routeId != null && vehicleId != null && driverId != null) {
          final codes = seats.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
          final fareMinor = (double.parse(fare.text.trim()) * 100).round();
          final created = await widget.api.createTrip(routeId: routeId!, vehicleId: vehicleId!, driverUserId: driverId!, departureAt: departure.text.trim(), arrivalEstimateAt: arrival.text.trim().isEmpty ? null : arrival.text.trim(), fareMinor: fareMinor, seatCodes: codes);
          message('Trip saved successfully: ${created['id']}');
        }
        departure.dispose(); arrival.dispose(); fare.dispose(); seats.dispose();
      }
      await load(kind);
    } catch (e) { message('Could not create $kind: $e'); }
  }
  @override Widget build(BuildContext context) => Column(children: [
    Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: Row(children: [
      Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: SegmentedButton<String>(segments: [ButtonSegment(value: 'operators', label: Text(AppLocalizations.of(context)!.adminOperators)), ButtonSegment(value: 'vehicles', label: Text(AppLocalizations.of(context)!.adminVehicles)), ButtonSegment(value: 'routes', label: Text(AppLocalizations.of(context)!.adminRoutes)), ButtonSegment(value: 'trips', label: Text(AppLocalizations.of(context)!.adminTrips))], selected: {kind}, onSelectionChanged: (v) => load(v.first)))),
      IconButton(tooltip: AppLocalizations.of(context)!.adminAddRecord, onPressed: addRecord, icon: const Icon(Icons.add_circle_outline)),
      IconButton(tooltip: AppLocalizations.of(context)!.adminManageCitiesStations, onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReferenceDataPage(api: widget.api))), icon: const Icon(Icons.location_city)),
    ])),
    Expanded(child: FutureBuilder<List<dynamic>>(future: future, builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return ErrorPanel(error: snap.error.toString(), retry: () => load(kind));
      final rows = snap.data ?? [];
      return RefreshIndicator(onRefresh: () async => load(kind), child: ListView(padding: const EdgeInsets.all(10), children: [if (rows.isEmpty) ListTile(title: Text(AppLocalizations.of(context)!.adminNoRecordsFound)), ...rows.map((raw) { final m = Map<String,dynamic>.from(raw); final title = kind == 'operators' ? (m['display_name'] ?? '') : kind == 'vehicles' ? (m['plate_number'] ?? '') : '${m['origin_station'] ?? ''} → ${m['destination_station'] ?? ''}'; final subtitle = kind == 'operators' ? 'Owner: ${m['owner_name'] ?? '—'} • Vehicles: ${m['vehicle_count'] ?? 0}\\n${m['status']}' : kind == 'vehicles' ? '${m['vehicle_type']} • ${m['seat_capacity']} seats • ${m['operator_name'] ?? 'Independent'}\\n${m['status']}' : kind == 'routes' ? '${m['operator_name'] ?? 'Open route'} • ${m['distance_km'] ?? '—'} km • ${m['active'] == true ? 'Active' : 'Inactive'}' : 'Departure: ${m['departure_at']} • Fare: ${m['fare_minor']} ${m['currency']}\\n${m['status']} • ${m['plate_number']} • Driver: ${m['driver_name']}';
        return Card(child: ListTile(leading: Icon(kind == 'operators' ? Icons.business : kind == 'vehicles' ? Icons.directions_bus : kind == 'routes' ? Icons.route : Icons.event), title: Text('$title'), subtitle: Text(subtitle), isThreeLine: true, trailing: kind == 'routes' ? Switch(value: m['active'] == true, onChanged: (v) async { try { await widget.api.setRouteActive(m['id'], v); await load(kind); } catch (e) { message('Update failed: $e'); } }) : null));
      })]));
    })),
  ]);
}

class ReferenceDataPage extends StatefulWidget {
  const ReferenceDataPage({super.key, required this.api});
  final AdminApi api;
  @override State<ReferenceDataPage> createState() => _ReferenceDataPageState();
}
class _ReferenceDataPageState extends State<ReferenceDataPage> {
  late Future<List<dynamic>> citiesFuture = widget.api.cities();
  late Future<List<dynamic>> stationsFuture = widget.api.stations();
  final citySearch = TextEditingController();
  String locationTypeFilter = 'all';
  static const regions = <String>[
    'Addis Ababa', 'Afar', 'Amhara', 'Benishangul-Gumuz', 'Central Ethiopia',
    'Dire Dawa', 'Gambella', 'Harari', 'Oromia', 'Sidama', 'Somali',
    'South Ethiopia', 'South West Ethiopia Peoples', 'Tigray',
  ];
  Future<void> refresh() async {
    final c = widget.api.cities(); final s = widget.api.stations();
    setState(() { citiesFuture = c; stationsFuture = s; });
    await Future.wait([c, s]);
  }
  String locationTypeLabel(String value) => switch (value) {
    'city' => AppLocalizations.of(context)!.adminLocationTypeCity,
    'town' => AppLocalizations.of(context)!.adminLocationTypeTown,
    _ => AppLocalizations.of(context)!.adminLocationTypeUnspecified,
  };

  Future<void> seedDirectory() async {
    try {
      final result = await widget.api.seedEthiopiaCityDirectory();
      await refresh();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ethiopia directory: ${result['inserted_count']} added, ${result['already_present_count']} already existed.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not load Ethiopia city directory: $e')));
    }
  }
  Future<void> addCity() async {
    final name = TextEditingController();
    final country = TextEditingController(text: 'ET');
    String? region = regions.first;
    String locationType = 'unspecified';
    final formKey = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(AppLocalizations.of(context)!.adminAddCityReference), content: Form(key: formKey, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(controller: name, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminCityName), validator: (v) => (v ?? '').trim().length < 2 ? AppLocalizations.of(context)!.adminEnterCityName : null),
        DropdownButtonFormField<String>(initialValue: region, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminRegionOptional), items: regions.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(), onChanged: (v) => region = v),
        DropdownButtonFormField<String>(initialValue: locationType, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminLocationType), items: [
          DropdownMenuItem(value: 'city', child: Text(AppLocalizations.of(context)!.adminLocationTypeCity)),
          DropdownMenuItem(value: 'town', child: Text(AppLocalizations.of(context)!.adminLocationTypeTown)),
          DropdownMenuItem(value: 'unspecified', child: Text(AppLocalizations.of(context)!.adminLocationTypeUnspecified)),
        ], onChanged: (v) => locationType = v ?? 'unspecified'),
        TextFormField(controller: country, textCapitalization: TextCapitalization.characters, maxLength: 2, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminCountryCode)),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppLocalizations.of(context)!.cancelLabel)), FilledButton(onPressed: () => Navigator.pop(context, formKey.currentState!.validate()), child: Text(AppLocalizations.of(context)!.adminSaveCity))]));
    if (accepted == true) {
      try { await widget.api.createCity(name: name.text.trim(), region: region!, countryCode: country.text.trim().toUpperCase(), locationType: locationType); await refresh(); }
      catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.adminCouldNotAddCity}: $e'))); }
    }
    name.dispose(); country.dispose();
  }
  Future<void> editCity(Map<String, dynamic> city) async {
    final name = TextEditingController(text: city['name']?.toString() ?? '');
    final country = TextEditingController(text: city['country_code']?.toString() ?? 'ET');
    String? region = city['region']?.toString();
    if (region == null || !regions.contains(region)) region = regions.first;
    String locationType = ['city', 'town', 'unspecified'].contains(city['location_type']) ? city['location_type'].toString() : 'unspecified';
    final formKey = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
      title: Text(AppLocalizations.of(context)!.adminEditCity),
      content: Form(key: formKey, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(controller: name, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminCityName), validator: (v) => (v ?? '').trim().length < 2 ? AppLocalizations.of(context)!.adminEnterCityName : null),
        DropdownButtonFormField<String>(initialValue: region, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminRegionOptional), items: regions.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(), onChanged: (v) => region = v),
        DropdownButtonFormField<String>(initialValue: locationType, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminLocationType), items: [
          DropdownMenuItem(value: 'city', child: Text(AppLocalizations.of(context)!.adminLocationTypeCity)),
          DropdownMenuItem(value: 'town', child: Text(AppLocalizations.of(context)!.adminLocationTypeTown)),
          DropdownMenuItem(value: 'unspecified', child: Text(AppLocalizations.of(context)!.adminLocationTypeUnspecified)),
        ], onChanged: (v) => locationType = v ?? 'unspecified'),
        TextFormField(controller: country, textCapitalization: TextCapitalization.characters, maxLength: 2, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminCountryCode)),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(AppLocalizations.of(context)!.cancelLabel)),
        FilledButton(onPressed: () => Navigator.pop(dialogContext, formKey.currentState!.validate()), child: Text(AppLocalizations.of(context)!.adminSaveCity)),
      ],
    ));
    if (accepted == true && region != null) {
      try {
        await widget.api.updateCity(id: int.parse(city['id'].toString()), name: name.text.trim(), region: region!, countryCode: country.text.trim().toUpperCase(), locationType: locationType);
        await refresh();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.adminCouldNotAddCity}: $e')));
      }
    }
    name.dispose();
    country.dispose();
  }

  Future<void> addStation(List<dynamic> cities) async {
    if (cities.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.adminAddVerifiedCityFirst))); return; }
    final name = TextEditingController(); final address = TextEditingController(); int? cityId = int.tryParse(cities.first['id'].toString());
    final formKey = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
      title: Text(AppLocalizations.of(context)!.adminAddStation), content: Form(key: formKey, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<int>(initialValue: cityId, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminCity), items: cities.map((c) => DropdownMenuItem<int>(value: int.parse(c['id'].toString()), child: Text('${c['name']}'))).toList(), onChanged: (v) => setDialogState(() => cityId = v)),
        TextFormField(controller: name, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminStationName), validator: (v) => (v ?? '').trim().length < 2 ? AppLocalizations.of(context)!.adminEnterStationName : null),
        TextFormField(controller: address, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminAddressOptional)),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppLocalizations.of(context)!.cancelLabel)), FilledButton(onPressed: () => Navigator.pop(context, cityId != null && formKey.currentState!.validate()), child: Text(AppLocalizations.of(context)!.adminSaveStation))])));
    if (accepted == true && cityId != null) {
      try { await widget.api.createStation(cityId: cityId!, name: name.text.trim(), address: address.text.trim().isEmpty ? null : address.text.trim()); await refresh(); }
      catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.adminCouldNotAddStation}: $e'))); }
    }
    name.dispose(); address.dispose();
  }
  @override void dispose() { citySearch.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.adminCitiesAndStations), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(12), children: [
      Row(children: [Expanded(child: Text(AppLocalizations.of(context)!.adminCityReferenceData, style: Theme.of(context).textTheme.titleLarge)), TextButton.icon(onPressed: addCity, icon: const Icon(Icons.add), label: Text(AppLocalizations.of(context)!.adminAddCity))]),
      SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: seedDirectory, icon: const Icon(Icons.public), label: Text(AppLocalizations.of(context)!.adminLoadEthiopiaCityDirectory))),
      TextField(controller: citySearch, decoration: InputDecoration(prefixIcon: const Icon(Icons.search), labelText: AppLocalizations.of(context)!.adminSearchCityOrRegion), onChanged: (_) => setState(() {})),
      DropdownButtonFormField<String>(
        initialValue: locationTypeFilter,
        decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminLocationType),
        items: [
          DropdownMenuItem(value: 'all', child: Text(AppLocalizations.of(context)!.adminLocationTypeAll)),
          DropdownMenuItem(value: 'city', child: Text(AppLocalizations.of(context)!.adminLocationTypeCity)),
          DropdownMenuItem(value: 'town', child: Text(AppLocalizations.of(context)!.adminLocationTypeTown)),
          DropdownMenuItem(value: 'unspecified', child: Text(AppLocalizations.of(context)!.adminLocationTypeUnspecified)),
        ],
        onChanged: (value) => setState(() => locationTypeFilter = value ?? 'all'),
      ),
      FutureBuilder<List<dynamic>>(future: citiesFuture, builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
        if (snap.hasError) return Card(
          elevation: 0,
          color: Theme.of(context).colorScheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.cloud_off_outlined, color: Theme.of(context).colorScheme.onErrorContainer),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        AppLocalizations.of(context)!.adminCouldNotLoadCities,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: OutlinedButton.icon(
                    onPressed: refresh,
                    icon: const Icon(Icons.refresh),
                    label: Text(AppLocalizations.of(context)!.retryLabel),
                  ),
                ),
              ],
            ),
          ),
        );
        final items = (snap.data ?? []).map((raw) => Map<String, dynamic>.from(raw)).where((c) {
          final q = citySearch.text.trim().toLowerCase();
          final type = c['location_type']?.toString() ?? 'unspecified';
          final matchesType = locationTypeFilter == 'all' || type == locationTypeFilter;
          final matchesSearch = q.isEmpty || c['name'].toString().toLowerCase().contains(q) || (c['region']?.toString().toLowerCase().contains(q) ?? false);
          return matchesType && matchesSearch;
        }).toList();
        if (items.isEmpty) return Card(child: ListTile(title: Text(AppLocalizations.of(context)!.adminNoCitiesYet), subtitle: Text(AppLocalizations.of(context)!.adminAddOnlyVerifiedCities)));
        final grouped = <String, List<Map<String, dynamic>>>{};
        for (final c in items) { (grouped[c['region']?.toString() ?? 'Unassigned'] ??= []).add(c); }
        final orderedRegions = [...regions, ...grouped.keys.where((r) => !regions.contains(r))];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: orderedRegions.where(grouped.containsKey).map((regionName) {
          final citiesInRegion = grouped[regionName]!;
          citiesInRegion.sort((a, b) => a['name'].toString().compareTo(b['name'].toString()));
          return Card(child: ExpansionTile(
            initiallyExpanded: citySearch.text.isNotEmpty || regionName == 'Oromia' || regionName == 'Amhara',
            title: Text(regionName, style: const TextStyle(fontWeight: FontWeight.w600)),
            trailing: Text('${citiesInRegion.length}'),
            children: citiesInRegion.map((c) => ListTile(
              dense: true,
              leading: const Icon(Icons.location_city),
              title: Text(c['name'].toString()),
              subtitle: Text('${locationTypeLabel(c['location_type']?.toString() ?? 'unspecified')} • ID ${c['id']} • ${c['country_code']}'),
              trailing: IconButton(
                tooltip: AppLocalizations.of(context)!.adminEditCity,
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => editCity(c),
              ),
            )).toList(),
          ));
        }).toList());
      }),
      const Divider(height: 28),
      Row(children: [Expanded(child: Text(AppLocalizations.of(context)!.adminStations, style: Theme.of(context).textTheme.titleLarge)), TextButton.icon(onPressed: () async { final cities = await widget.api.cities(); if (mounted) await addStation(cities); }, icon: const Icon(Icons.add), label: Text(AppLocalizations.of(context)!.adminAddStation))]),
      FutureBuilder<List<dynamic>>(future: stationsFuture, builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
        if (snap.hasError) return Text('${AppLocalizations.of(context)!.adminCouldNotLoadStations}: ${snap.error}');
        final items = snap.data ?? [];
        if (items.isEmpty) return Card(child: ListTile(title: Text(AppLocalizations.of(context)!.adminNoStations), subtitle: Text(AppLocalizations.of(context)!.adminStationsMustBelongCity)));
        return Column(children: items.map((raw) { final s = Map<String,dynamic>.from(raw); return Card(child: ListTile(leading: const Icon(Icons.pin_drop_outlined), title: Text(s['name'].toString()), subtitle: Text('${s['city_name']} • ${s['address'] ?? 'Address not provided'}'))); }).toList());
      }),
    ])),
  );
}

class TripsPage extends StatefulWidget { const TripsPage({super.key, required this.api}); final AdminApi api; @override State<TripsPage> createState() => _TripsPageState(); }
class _TripsPageState extends State<TripsPage> {
  String tripStatusLabel(String value) => switch (value) {
    'scheduled' => AppLocalizations.of(context)!.adminTripStatusScheduled,
    'boarding' => AppLocalizations.of(context)!.adminTripStatusBoarding,
    'in_progress' => AppLocalizations.of(context)!.adminTripStatusInProgress,
    'completed' => AppLocalizations.of(context)!.adminTripStatusCompleted,
    'cancelled' => AppLocalizations.of(context)!.adminTripStatusCancelled,
    _ => value.replaceAll('_', ' '),
  };
  late Future<List<dynamic>> future = widget.api.records('trips');
  Future<void> refresh() async { setState(() => future = widget.api.records('trips')); await future; }
  Future<void> change(Map<String,dynamic> trip, String status) async { try { await widget.api.updateTrip(trip['id'], status); await refresh(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Trip update failed: $e'))); } }
  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snap) {
    if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snap.hasError) return ErrorPanel(error: snap.error.toString(), retry: refresh);
    return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(10), children: [Text(AppLocalizations.of(context)!.adminTripOversight, style: Theme.of(context).textTheme.titleLarge), ...(snap.data ?? []).map((raw) { final t = Map<String,dynamic>.from(raw); final departure = DateTime.parse(t['departure_at']).toLocal(); final arrivalRaw = t['arrival_estimate_at']; final arrival = arrivalRaw == null ? null : DateTime.parse(arrivalRaw).toLocal(); final overnight = arrival != null && DateUtils.dateOnly(arrival).isAfter(DateUtils.dateOnly(departure)); final arrivalLabel = arrival == null ? 'Arrival estimate unavailable' : 'Arrival: ${DateFormat.yMMMd().add_jm().format(arrival)}${overnight ? ' • Overnight' : ''}'; return Card(child: ListTile(isThreeLine: true, leading: const Icon(Icons.directions_bus_filled), title: Text('${t['origin_station']} → ${t['destination_station']}'), subtitle: Text('Departure: ${DateFormat.yMMMd().add_jm().format(departure)}\n$arrivalLabel • ${tripStatusLabel(t['status'].toString())}\n${t['operator_name'] ?? 'Operator'} • ${t['plate_number']} • Driver: ${t['driver_name']}\nConfirmed passengers: ${t['confirmed_passengers']}'), trailing: PopupMenuButton<String>(tooltip: AppLocalizations.of(context)!.adminChangeTripStatus, onSelected: (v) => change(t, v), itemBuilder: (_) => [PopupMenuItem(value: 'scheduled', child: Text(AppLocalizations.of(context)!.adminTripStatusScheduled)), PopupMenuItem(value: 'boarding', child: Text(AppLocalizations.of(context)!.adminTripStatusBoarding)), PopupMenuItem(value: 'in_progress', child: Text(AppLocalizations.of(context)!.adminTripStatusInProgress)), PopupMenuItem(value: 'completed', child: Text(AppLocalizations.of(context)!.adminTripStatusCompleted)), PopupMenuItem(value: 'cancelled', child: Text(AppLocalizations.of(context)!.adminTripStatusCancelled))]))); })]));
  });
}

class ActivityPage extends StatefulWidget { const ActivityPage({super.key, required this.api}); final AdminApi api; @override State<ActivityPage> createState() => _ActivityPageState(); }
class _ActivityPageState extends State<ActivityPage> {
  late Future<List<dynamic>> future = widget.api.activity();
  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snap) {
    if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snap.hasError) return ErrorPanel(error: snap.error.toString(), retry: () async { final next = widget.api.activity(); setState(() => future = next); await next; });
    return RefreshIndicator(onRefresh: () async { final next = widget.api.activity(); setState(() => future = next); await next; }, child: ListView(padding: const EdgeInsets.all(12), children: [Text(AppLocalizations.of(context)!.adminAuditActivity, style: Theme.of(context).textTheme.titleLarge), ...snap.data!.map((raw) { final a = Map<String,dynamic>.from(raw); return Card(child: ListTile(leading: const Icon(Icons.history), title: Text(a['action'] ?? ''), subtitle: Text('${a['resource_type']} • ${a['resource_id'] ?? ''}\n${DateFormat.yMMMd().add_jm().format(DateTime.parse(a['created_at']).toLocal())}'), isThreeLine: true)); })]));
  });
}

class ErrorPanel extends StatelessWidget { const ErrorPanel({super.key, required this.error, required this.retry}); final String error; final Future<void> Function() retry; @override Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.cloud_off, size: 44), const SizedBox(height: 12), Text(error, textAlign: TextAlign.center), const SizedBox(height: 12), OutlinedButton(onPressed: retry, child: const Text('Retry'))]))); }


class AdminIncidentsPage extends StatefulWidget {
  const AdminIncidentsPage({super.key, required this.api});
  final AdminApi api;
  @override State<AdminIncidentsPage> createState() => _AdminIncidentsPageState();
}
class _AdminIncidentsPageState extends State<AdminIncidentsPage> {
  String incidentStatusLabel(String value) => switch (value) {
    'open' => AppLocalizations.of(context)!.adminIncidentStatusOpen,
    'acknowledged' => AppLocalizations.of(context)!.adminIncidentStatusAcknowledged,
    'resolved' => AppLocalizations.of(context)!.adminIncidentStatusResolved,
    _ => value.replaceAll('_', ' '),
  };
  late Future<List<dynamic>> future = widget.api.incidents();
  Future<void> refresh() async { setState(() => future = widget.api.incidents()); await future; }
  Future<void> act(Map<String,dynamic> item, String status) async {
    String? note;
    if (status == 'resolved') {
      final controller = TextEditingController();
      final accepted = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.adminResolveIncident), content: TextField(controller: controller, minLines: 2, maxLines: 4, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminResolutionNoteRequired)),
        actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppLocalizations.of(context)!.cancelLabel)), FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim().isNotEmpty), child: Text(AppLocalizations.of(context)!.adminResolve))]));
      if (accepted != true) { controller.dispose(); return; }
      note = controller.text.trim(); controller.dispose();
    }
    try { await widget.api.updateIncident(item['id'].toString(), status, note: note); await refresh(); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.adminIncidentUpdateFailed}: $e'))); }
  }
  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
    if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snapshot.hasError) return ErrorPanel(error: 'Could not load incidents: ${snapshot.error}', retry: refresh);
    final items = snapshot.data ?? [];
    if (items.isEmpty) return RefreshIndicator(onRefresh: refresh, child: ListView(children: [const SizedBox(height: 180), Center(child: Text(AppLocalizations.of(context)!.adminNoSafetyIncidents))]));
    return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(12), children: items.map((raw) {
      final item = Map<String,dynamic>.from(raw);
      return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text('${item['category']} • ${item['severity']}', style: const TextStyle(fontWeight: FontWeight.bold))), Chip(label: Text(incidentStatusLabel(item['status'].toString())))]),
        Text('${AppLocalizations.of(context)!.adminReporter}: ${item['reporter_name'] ?? 'Unknown'}'),
        Text('${AppLocalizations.of(context)!.adminTrip}: ${item['trip_id']}'),
        Text(item['description']?.toString() ?? ''),
        if (item['latitude'] != null && item['longitude'] != null) Text('${AppLocalizations.of(context)!.adminGps}: ${item['latitude']}, ${item['longitude']}'),
        if (item['resolution_note'] != null) Text('${AppLocalizations.of(context)!.adminResolution}: ${item['resolution_note']}'),
        if (item['status'] != 'resolved') Wrap(children: [
          if (item['status'] == 'open') TextButton(onPressed: () => act(item, 'acknowledged'), child: Text(AppLocalizations.of(context)!.adminAcknowledge)),
          TextButton(onPressed: () => act(item, 'resolved'), child: const Text('Resolve')),
        ]),
      ])));
    }).toList()));
  });
}


class DriverApplicationsPage extends StatefulWidget {
  const DriverApplicationsPage({super.key, required this.api});
  final AdminApi api;
  @override State<DriverApplicationsPage> createState() => _DriverApplicationsPageState();
}
class _DriverApplicationsPageState extends State<DriverApplicationsPage> {
  late Future<List<dynamic>> future = widget.api.driverApplications();
  bool busy = false;
  Future<void> refresh() async { final next = widget.api.driverApplications(); setState(() => future = next); await next; }
  Future<void> review(Map<String,dynamic> item, String status) async {
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(status == 'approved' ? AppLocalizations.of(context)!.adminDriverApproveQuestion : AppLocalizations.of(context)!.adminDriverRejectQuestion),
      content: TextField(controller: note, maxLines: 3, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminReviewNoteOptional, border: OutlineInputBorder())),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppLocalizations.of(context)!.cancelLabel)), FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(status == 'approved' ? AppLocalizations.of(context)!.adminApproveLabel : AppLocalizations.of(context)!.adminReject))],
    ));
    if (confirmed != true) { note.dispose(); return; }
    setState(() => busy = true);
    try {
      await widget.api.reviewDriverApplication(item['id'].toString(), status, note: note.text.trim().isEmpty ? null : note.text.trim());
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(status == 'approved' ? AppLocalizations.of(context)!.adminDriverApproved : AppLocalizations.of(context)!.adminDriverRejected)));
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.adminReviewFailed(e.toString()))));
    } finally { note.dispose(); if (mounted) setState(() => busy = false); }
  }
  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snap) {
    if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snap.hasError) return ErrorPanel(error: snap.error.toString(), retry: refresh);
    final items = snap.data ?? [];
    return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [Expanded(child: Text(AppLocalizations.of(context)!.adminDriverApplications, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold))), IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
      Text(AppLocalizations.of(context)!.adminDriverApplicationGuidance),
      const SizedBox(height: 12),
      if (items.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(20), child: Text(AppLocalizations.of(context)!.adminNoPendingDriverApplications))),
      ...items.map((raw) {
        final item = Map<String,dynamic>.from(raw as Map);
        return Card(margin: const EdgeInsets.only(bottom: 12), child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item['applicant_name']?.toString() ?? AppLocalizations.of(context)!.adminApplicant, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
          Text('${AppLocalizations.of(context)!.adminLicence}: ${item['license_number'] ?? '-'} • ${AppLocalizations.of(context)!.adminLicenceClass}: ${item['license_class'] ?? '-'}'),
          Text('${AppLocalizations.of(context)!.adminExpiry}: ${item['license_expiry_date'] ?? '-'}'),
          Text(AppLocalizations.of(context)!.adminExperienceYears('${item['experience_years'] ?? 0}')),
          Text('${AppLocalizations.of(context)!.adminContact}: ${item['contact_phone'] ?? item['profile_phone'] ?? '-'}'),
          Text('${AppLocalizations.of(context)!.adminAccount}: ${item['applicant_user_id'] ?? '-'}'),
          if ((item['notes'] ?? '').toString().isNotEmpty) Text('${AppLocalizations.of(context)!.adminNotes}: ${item['notes']}'),
          const SizedBox(height: 8),
          if (busy) const LinearProgressIndicator() else Wrap(spacing: 8, children: [
            FilledButton.icon(onPressed: () => review(item, 'approved'), icon: const Icon(Icons.check), label: Text(AppLocalizations.of(context)!.adminApproveDriver)),
            OutlinedButton.icon(onPressed: () => review(item, 'rejected'), icon: const Icon(Icons.close), label: Text(AppLocalizations.of(context)!.adminReject)),
          ]),
        ])));
      }),
    ]));
  });
}

class OperatorApplicationsPage extends StatefulWidget {
  const OperatorApplicationsPage({super.key, required this.api});
  final AdminApi api;
  @override State<OperatorApplicationsPage> createState() => _OperatorApplicationsPageState();
}
class _OperatorApplicationsPageState extends State<OperatorApplicationsPage> {
  late Future<List<dynamic>> future = widget.api.operatorApplications();
  bool busy = false;
  Future<void> refresh() async { final next = widget.api.operatorApplications(); setState(() => future = next); await next; }
  Future<void> review(Map<String,dynamic> item, String status) async {
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(status == 'approved' ? AppLocalizations.of(context)!.adminAssociationApproveQuestion : AppLocalizations.of(context)!.adminAssociationRejectQuestion),
      content: TextField(controller: note, maxLines: 3, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.adminReviewNoteOptional, border: OutlineInputBorder())),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppLocalizations.of(context)!.cancelLabel)), FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(status == 'approved' ? 'Approve' : 'Reject'))],
    ));
    if (confirmed != true) { note.dispose(); return; }
    setState(() => busy = true);
    try {
      await widget.api.reviewOperatorApplication(item['id'].toString(), status, note: note.text.trim().isEmpty ? null : note.text.trim());
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(status == 'approved' ? AppLocalizations.of(context)!.adminAssociationApproved : AppLocalizations.of(context)!.adminAssociationRejected)));
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.adminReviewFailed(e.toString()))));
    } finally { note.dispose(); if (mounted) setState(() => busy = false); }
  }
  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snap) {
    if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    if (snap.hasError) return ErrorPanel(error: snap.error.toString(), retry: refresh);
    final items = snap.data ?? [];
    return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [Expanded(child: Text(AppLocalizations.of(context)!.adminAssociationApplications, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold))), IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
      Text(AppLocalizations.of(context)!.adminAssociationApplicationGuidance),
      const SizedBox(height: 12),
      if (items.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(20), child: Text(AppLocalizations.of(context)!.adminNoPendingAssociationApplications))),
      ...items.map((raw) {
        final item = Map<String,dynamic>.from(raw as Map);
        return Card(margin: const EdgeInsets.only(bottom: 12), child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(item['display_name']?.toString() ?? AppLocalizations.of(context)!.adminAssociation, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17))), Chip(label: Text(AppLocalizations.of(context)!.adminPendingLabel))]),
          Text('${AppLocalizations.of(context)!.adminAssociationLegalName}: ${item['legal_name'] ?? '-'}'),
          Text('${AppLocalizations.of(context)!.adminRepresentative}: ${item['applicant_name'] ?? '-'}'),
          Text('${AppLocalizations.of(context)!.authEmail}: ${item['contact_email'] ?? '-'}'),
          Text('${AppLocalizations.of(context)!.adminPhone}: ${item['contact_phone'] ?? item['profile_phone'] ?? '-'}'),
          Text('${AppLocalizations.of(context)!.adminRegistration}: ${item['registration_number'] ?? AppLocalizations.of(context)!.adminNotProvided}'),
          if ((item['notes'] ?? '').toString().isNotEmpty) Text('${AppLocalizations.of(context)!.adminNotes}: ${item['notes']}'),
          const SizedBox(height: 8),
          if (busy) const LinearProgressIndicator() else Wrap(spacing: 8, children: [
            FilledButton.icon(onPressed: () => review(item, 'approved'), icon: const Icon(Icons.check), label: Text(AppLocalizations.of(context)!.adminApproveLabel)),
            OutlinedButton.icon(onPressed: () => review(item, 'rejected'), icon: const Icon(Icons.close), label: const Text('Reject')),
          ]),
        ])));
      }),
    ]));
  });
}


class PaymentReconciliationPage extends StatefulWidget {
  const PaymentReconciliationPage({super.key, required this.api});
  final AdminApi api;
  @override State<PaymentReconciliationPage> createState() => _PaymentReconciliationPageState();
}
class _PaymentReconciliationPageState extends State<PaymentReconciliationPage> {
  late Future<List<dynamic>> future = widget.api.paymentReconciliation();
  Future<void> refresh() async { final next = widget.api.paymentReconciliation(); setState(() => future = next); await next; }
  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return ErrorPanel(error: 'Could not load payment reconciliation: ${snapshot.error}', retry: refresh);
      final items = snapshot.data ?? [];
      return RefreshIndicator(
        onRefresh: refresh,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          Row(children: [Expanded(child: Text(AppLocalizations.of(context)!.paymentReconciliation, style: Theme.of(context).textTheme.titleLarge)), IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
          Text(AppLocalizations.of(context)!.adminPaymentReconciliationNotice),
          const SizedBox(height: 12),
          if (items.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(20), child: Text(AppLocalizations.of(context)!.adminNoPaymentReconciliationItems))),
          ...items.map((raw) {
            final item = Map<String,dynamic>.from(raw as Map);
            final received = item['received_at'] == null ? 'Time unavailable' : DateFormat.yMMMd().add_jm().format(DateTime.parse(item['received_at']).toLocal());
            final amount = item['amount_minor'] == null ? 'Amount unavailable' : '${item['currency'] ?? '-'} ${item['amount_minor']} minor units';
            return Card(margin: const EdgeInsets.only(bottom: 10), child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Expanded(child: Text(item['failure_code']?.toString() ?? 'Payment needs review', style: const TextStyle(fontWeight: FontWeight.bold))), Chip(label: Text(item['processing_status']?.toString() ?? 'unknown'))]),
              Text('Provider: ${item['provider'] ?? '-'} • Event: ${item['event_type'] ?? '-'}'),
              Text('Payment: ${item['payment_status'] ?? 'not matched'} • Booking: ${item['booking_status'] ?? 'unknown'}'),
              Text('Amount: $amount • Currency: ${item['currency'] ?? '-'}'),
              Text('Payment ID: ${item['payment_id'] ?? '-'}'),
              Text('Booking ID: ${item['booking_id'] ?? '-'}'),
              Text('Received: $received'),
            ])));
          }),
        ]),
      );
    },
  );
}

class RefundReviewPage extends StatefulWidget {
  const RefundReviewPage({super.key, required this.api});
  final AdminApi api;
  @override State<RefundReviewPage> createState() => _RefundReviewPageState();
}

class _RefundReviewPageState extends State<RefundReviewPage> {
  String refundStatusLabel(String value) => switch (value) {
    'requested' => AppLocalizations.of(context)!.refundStatusRequested,
    'approved' => AppLocalizations.of(context)!.refundStatusApproved,
    'completed' => AppLocalizations.of(context)!.refundStatusCompleted,
    'rejected' => AppLocalizations.of(context)!.refundStatusRejected,
    _ => value.replaceAll('_', ' '),
  };

  late Future<List<dynamic>> future = widget.api.refundReconciliation();
  final Set<String> busy = {};

  Future<void> refresh() async {
    final next = widget.api.refundReconciliation();
    setState(() => future = next);
    await next;
  }

  Future<void> review(Map<String, dynamic> item, String action) async {
    final id = item['request_id'].toString();
    String? note;
    String? reference;
    if (action == 'complete') {
      final referenceController = TextEditingController();
      final noteController = TextEditingController();
      final result = await showDialog<Map<String, String>>(context: context, builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.refundRecordTitle),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(AppLocalizations.of(context)!.refundManualWarning),
          const SizedBox(height: 12),
          TextField(controller: referenceController, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.refundTransactionReference, border: const OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: noteController, minLines: 2, maxLines: 3, decoration: InputDecoration(labelText: 'Admin note (optional)', border: OutlineInputBorder())),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(AppLocalizations.of(context)!.refundNotYet)),
          FilledButton(onPressed: () {
            final value = referenceController.text.trim();
            if (value.length >= 6) Navigator.pop(context, {'reference': value, 'note': noteController.text.trim()});
          }, child: Text(AppLocalizations.of(context)!.refundConfirmRecorded)),
        ],
      ));
      referenceController.dispose();
      noteController.dispose();
      if (result == null) return;
      reference = result['reference'];
      note = result['note'];
    } else {
      final approved = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: Text(action == 'approve' ? AppLocalizations.of(context)!.refundApproveCancellationQuestion : AppLocalizations.of(context)!.refundRejectCancellationQuestion),
        content: Text(action == 'approve'
          ? AppLocalizations.of(context)!.refundManualProcessingNotice
          : AppLocalizations.of(context)!.refundPassengerDeclinedNotice),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppLocalizations.of(context)!.refundBack)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action == 'approve' ? AppLocalizations.of(context)!.adminApproveLabel : AppLocalizations.of(context)!.adminReject)),
        ],
      ));
      if (approved != true) return;
    }

    setState(() => busy.add(id));
    try {
      await widget.api.reviewRefund(id, action, adminNote: note, refundReference: reference);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
        action == 'complete' ? AppLocalizations.of(context)!.refundCompletionRecorded : action == 'approve' ? AppLocalizations.of(context)!.refundCancellationApproved : AppLocalizations.of(context)!.refundCancellationRejected,
      )));
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.refundUpdateFailed(e.toString()))));
    } finally {
      if (mounted) setState(() => busy.remove(id));
    }
  }

  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return ErrorPanel(error: AppLocalizations.of(context)!.refundLoadFailed(snapshot.error.toString()), retry: refresh);
      final items = snapshot.data ?? [];
      return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [Expanded(child: Text(AppLocalizations.of(context)!.adminRefunds, style: Theme.of(context).textTheme.titleLarge)), IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
        Text(AppLocalizations.of(context)!.adminRefundProcessingNotice),
        const SizedBox(height: 12),
        if (items.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(20), child: Text(AppLocalizations.of(context)!.adminNoCancellationRequests))),
        ...items.map((raw) {
          final item = Map<String, dynamic>.from(raw as Map);
          final id = item['request_id'].toString();
          final amount = '${item['currency']} ${item['refund_amount_minor']} ${AppLocalizations.of(context)!.adminMinorUnits}';
          final status = item['status'].toString();
          return Card(margin: const EdgeInsets.only(bottom: 10), child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text(item['passenger_name']?.toString() ?? AppLocalizations.of(context)!.adminPassenger, style: const TextStyle(fontWeight: FontWeight.bold))), Chip(label: Text(refundStatusLabel(status)))]),
            Text('${AppLocalizations.of(context)!.refundRequested}: ${item['requested_at'] == null ? '-' : DateFormat.yMMMd().add_jm().format(DateTime.parse(item['requested_at']).toLocal())}'),
            Text('${AppLocalizations.of(context)!.refundReason}: ${item['reason']}'),
            Text('${AppLocalizations.of(context)!.refundAmount}: $amount'),
            Text('${AppLocalizations.of(context)!.refundPayment}: ${item['provider']} • ${item['payment_status']}'),
            Text('${AppLocalizations.of(context)!.refundBooking}: ${item['booking_status']}'),
            Text('${AppLocalizations.of(context)!.refundBookingId}: ${item['booking_id']}'),
            if (item['admin_note'] != null) Text('${AppLocalizations.of(context)!.adminNotes}: ${item['admin_note']}'),
            if (item['refund_reference'] != null) Text('${AppLocalizations.of(context)!.refundReference}: ${item['refund_reference']}'),
            if (status == 'requested') Wrap(alignment: WrapAlignment.end, children: [
              TextButton(onPressed: busy.contains(id) ? null : () => review(item, 'reject'), child: Text(AppLocalizations.of(context)!.adminReject)),
              FilledButton(onPressed: busy.contains(id) ? null : () => review(item, 'approve'), child: Text(AppLocalizations.of(context)!.refundApproveForRefund)),
            ]),
            if (status == 'approved') Align(alignment: Alignment.centerRight, child: FilledButton.icon(
              onPressed: busy.contains(id) ? null : () => review(item, 'complete'),
              icon: const Icon(Icons.verified_outlined),
              label: Text(AppLocalizations.of(context)!.refundRecordCompleted),
            )),
            if (busy.contains(id)) const LinearProgressIndicator(),
          ])));
        }),
      ]));
    },
  );
}


class CallCenterQueuePage extends StatefulWidget {
  const CallCenterQueuePage({super.key, required this.api});
  final AdminApi api;
  @override State<CallCenterQueuePage> createState() => _CallCenterQueuePageState();
}

class _CallCenterQueuePageState extends State<CallCenterQueuePage> {
  String statusLabel(String value) => switch (value) {
    'requested' => AppLocalizations.of(context)!.callCenterStatusRequested,
    'assigned' => AppLocalizations.of(context)!.callCenterStatusAssigned,
    'in_progress' => AppLocalizations.of(context)!.callCenterStatusInProgress,
    'booking_in_progress' => AppLocalizations.of(context)!.callCenterStatusBookingInProgress,
    'completed' => AppLocalizations.of(context)!.callCenterStatusCompleted,
    'cancelled' => AppLocalizations.of(context)!.callCenterStatusCancelled,
    _ => value.replaceAll('_', ' '),
  };

  String actionLabel(String value) => switch (value) {
    'assigned' => AppLocalizations.of(context)!.callCenterActionAssign,
    'in_progress' => AppLocalizations.of(context)!.callCenterActionInProgress,
    'completed' => AppLocalizations.of(context)!.callCenterActionComplete,
    'cancelled' => AppLocalizations.of(context)!.callCenterActionCancel,
    _ => value.replaceAll('_', ' '),
  };
  late Future<List<dynamic>> future = widget.api.callCenterRequests();
  bool enabling = false;

  Future<void> refresh() async {
    final next = widget.api.callCenterRequests();
    setState(() => future = next);
    await next;
  }

  Future<void> enableMyAccess() async {
    setState(() => enabling = true);
    try {
      final profile = await widget.api.profile();
      final userId = (profile['user_id'] ?? profile['id'])?.toString();
      if (userId == null || userId.isEmpty) throw Exception('Could not identify the signed-in admin account.');
      await widget.api.grantCallCenterAccess(userId);
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.callCenterEnableAccessFailed(e.toString()))));
    } finally {
      if (mounted) setState(() => enabling = false);
    }
  }

  Future<void> bookSeatForPassenger(String requestId) async {
    try {
      final availability = await widget.api.assistedBookingSeats(requestId);
      final seats = List<Map<String, dynamic>>.from(
        (availability['items'] as List<dynamic>).map((e) => Map<String, dynamic>.from(e)),
      ).where((seat) => seat['available'] == true).toList();
      if (seats.isEmpty) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.callCenterNoSeats)),
        );
        return;
      }
      String? selectedSeat = availability['retry_selected_seat_id']?.toString() ?? seats.first['id']?.toString();
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text(AppLocalizations.of(context)!.callCenterChooseSeat),
            content: DropdownButtonFormField<String>(
              value: selectedSeat,
              isExpanded: true,
              decoration: InputDecoration(labelText: AppLocalizations.of(context)!.callCenterAvailableSeat),
              items: seats.map((seat) => DropdownMenuItem<String>(
                value: seat['id'].toString(),
                child: Text('${seat['seat_code']}${seat['retry_selected'] == true ? ' (retry existing booking)' : ''}'),
              )).toList(),
              onChanged: (value) => setDialogState(() => selectedSeat = value),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(AppLocalizations.of(context)!.cancelLabel)),
              FilledButton(
                onPressed: selectedSeat == null ? null : () => Navigator.pop(dialogContext, true),
                child: Text(AppLocalizations.of(context)!.callCenterCreateBookingHold),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true || selectedSeat == null) return;
      final result = await widget.api.createAssistedBooking(requestId, selectedSeat!);
      final booking = Map<String, dynamic>.from(result['booking'] as Map);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.callCenterBookingHoldCreated(booking['id'].toString()))),
      );
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.callCenterCreateBookingFailed(e.toString()))),
      );
    }
  }

  Future<void> updateRequest(String id, String status) async {
    try {
      await widget.api.updateCallCenterRequest(id, status);
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.callCenterUpdateRequestFailed(e.toString()))));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(AppLocalizations.of(context)!.callCenterRequestsTitle),
      actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))],
    ),
    body: FutureBuilder<List<dynamic>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) {
          final message = snapshot.error.toString();
          final denied = message.contains('403') || message.toLowerCase().contains('permission');
          return Center(child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.support_agent, size: 48),
              Text(denied ? AppLocalizations.of(context)!.callCenterAccessRequired : AppLocalizations.of(context)!.callCenterQueueLoadFailed(message), textAlign: TextAlign.center),
              if (denied) const SizedBox(height: 12),
              if (denied) FilledButton(
                onPressed: enabling ? null : enableMyAccess,
                child: Text(enabling ? AppLocalizations.of(context)!.callCenterEnabling : AppLocalizations.of(context)!.callCenterEnableAccess),
              ),
            ]),
          ));
        }
        final items = snapshot.data ?? [];
        if (items.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.callCenterNoRequests));
        return RefreshIndicator(
          onRefresh: refresh,
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = Map<String, dynamic>.from(items[index]);
              final status = item['status'].toString();
              final localizedStatus = statusLabel(status);
              final id = item['id'].toString();
              final actions = status == 'requested'
                  ? const ['assigned', 'cancelled']
                  : status == 'assigned'
                      ? const ['in_progress', 'cancelled']
                      : status == 'in_progress'
                          ? const ['completed', 'cancelled']
                          : const <String>[];
              final canBook = item['trip_id'] != null && (status == 'assigned' || status == 'in_progress' || status == 'booking_in_progress');
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.support_agent)),
                  title: Text(item['passenger_name']?.toString() ?? AppLocalizations.of(context)!.adminPassenger),
                  subtitle: Text('${item['request_note']}\\n${AppLocalizations.of(context)!.callCenterPhone}: ${item['phone_e164'] ?? AppLocalizations.of(context)!.adminNotProvided}\\n${AppLocalizations.of(context)!.callCenterStatus}: $localizedStatus${item['booking_id'] == null ? '' : '\\n${AppLocalizations.of(context)!.refundBooking}: ${item['booking_id']}'}'),
                  isThreeLine: true,
                  trailing: PopupMenuButton<String>(
                    tooltip: AppLocalizations.of(context)!.callCenterManageRequest,
                    onSelected: (next) {
                      if (next == 'book') {
                        bookSeatForPassenger(id);
                      } else {
                        updateRequest(id, next);
                      }
                    },
                    itemBuilder: (context) => [
                      if (canBook) PopupMenuItem(value: 'book', child: Text(AppLocalizations.of(context)!.callCenterChooseSeatBook)),
                      ...actions.map((value) => PopupMenuItem(value: value, child: Text(actionLabel(value)))),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    ),
  );
}


// Ethiopian locales that Flutter's built-in Material/Cupertino delegates do not
// cover use English framework chrome while app-owned strings stay localized.
class _FallbackMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _FallbackMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) {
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
  Future<CupertinoLocalizations> load(Locale locale) {
    final target = GlobalCupertinoLocalizations.delegate.isSupported(locale)
        ? locale
        : const Locale('en');
    return GlobalCupertinoLocalizations.delegate.load(target);
  }

  @override
  bool shouldReload(_FallbackCupertinoLocalizationsDelegate old) => false;
}
