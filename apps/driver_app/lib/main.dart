import 'dart:async';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'l10n/app_localizations.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _RubiDriverMark extends StatelessWidget {
  const _RubiDriverMark({this.size = 56});
  final double size;
  @override Widget build(BuildContext context) => Container(width: size, height: size, decoration: BoxDecoration(color: const Color(0xffEAF1FC), borderRadius: BorderRadius.circular(size * .30)), child: Icon(Icons.route_rounded, size: size * .62, color: const Color(0xff2463C5)));
}

const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8000/api/v1',
);
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
const driverAuthRedirectUrl = 'et.ethiobus.staging.driver://auth-callback';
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
  try { await Firebase.initializeApp(); } catch (_) { /* In-app inbox remains available. */ }
  runApp(const DriverApp());
}

class ConfigErrorApp extends StatelessWidget {
  const ConfigErrorApp({super.key});
  @override
  Widget build(BuildContext context) => const MaterialApp(
    home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Configuration missing. Provide SUPABASE_URL, SUPABASE_ANON_KEY and API_BASE_URL using --dart-define.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}

class ApiClient {
  final Dio dio = Dio(BaseOptions(
    baseUrl: apiBaseUrl,
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
    headers: {'Accept': 'application/json'},
  ));

  Future<void> authorize() async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) throw Exception('Sign in is required.');
    dio.options.headers['Authorization'] = 'Bearer $token';
  }

  String errorMessage(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map && data['detail'] != null) return data['detail'].toString();
      if (error.response?.statusCode == 401) return 'Your session expired. Sign in again.';
      if (error.response?.statusCode == 403) return 'Your account is not authorized for driver operations.';
      return error.message ?? 'Network request failed.';
    }
    return error.toString().replaceFirst('Exception: ', '');
  }

  Future<List<dynamic>> notifications() async { await authorize(); final r = await dio.get('/notifications', queryParameters: {'limit': 50}); return List<dynamic>.from(r.data['items']); }
  Future<void> markNotificationRead(String id) async { await authorize(); await dio.patch('/notifications/$id/read'); }
  Future<void> registerDevice(String token) async { await authorize(); await dio.post('/notifications/devices', data: {'token': token, 'platform': 'android', 'device_label': 'Ethio Bus driver'}); }
  Future<void> unregisterDevice(String token) async { await authorize(); await dio.delete('/notifications/devices', queryParameters: {'token': token}); }

  Future<Map<String, dynamic>> submitDriverApplication(Map<String, dynamic> data) async {
    await authorize();
    final response = await dio.post('/driver-applications', data: data);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>?> myDriverApplication() async {
    await authorize();
    final response = await dio.get('/driver-applications/mine');
    final value = response.data['application'];
    return value == null ? null : Map<String, dynamic>.from(value as Map);
  }

  Future<List<Map<String, dynamic>>> trips() async {
    await authorize();
    final response = await dio.get('/crew/driver/trips');
    return (response.data['items'] as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<List<dynamic>> messages(String bookingId) async {
    await authorize();
    final response = await dio.get('/messages/bookings/$bookingId');
    return response.data['items'] as List<dynamic>;
  }

  Future<void> sendMessage(String bookingId, String body) async {
    await authorize();
    await dio.post('/messages/bookings/$bookingId', data: {'body': body});
  }


  Future<List<dynamic>> cities() async { await authorize(); final r = await dio.get('/transport/cities'); return List<dynamic>.from(r.data['items']); }
  Future<List<dynamic>> sharedRideVehicles() async { await authorize(); final r = await dio.get('/shared-rides/vehicles/me'); return List<dynamic>.from(r.data['items']); }
  Future<List<dynamic>> mySharedRides() async { await authorize(); final r = await dio.get('/shared-rides/me'); return List<dynamic>.from(r.data['items']); }
  Future<Map<String,dynamic>> publishSharedRide(Map<String,dynamic> data) async { await authorize(); final r = await dio.post('/shared-rides', data: data); return Map<String,dynamic>.from(r.data); }
  Future<Map<String,dynamic>> updateSharedRide(String rideId, Map<String,dynamic> data) async { await authorize(); final r = await dio.patch('/shared-rides/$rideId', data: data); return Map<String,dynamic>.from(r.data); }
  Future<List<dynamic>> sharedRideRequests(String rideId) async { await authorize(); final r = await dio.get('/shared-rides/$rideId/requests'); return List<dynamic>.from(r.data['items']); }
  Future<void> decideSharedRideRequest(String requestId, String decision) async { await authorize(); await dio.patch('/shared-rides/requests/$requestId', data: {'decision': decision}); }
  Future<void> cancelSharedRide(String rideId) async { await authorize(); await dio.post('/shared-rides/$rideId/cancel'); }
  Future<Map<String, dynamic>> manifest(String tripId) async {
    await authorize();
    final response = await dio.get('/crew/driver/trips/$tripId/manifest');
    return Map<String, dynamic>.from(response.data);
  }

  Future<Map<String, dynamic>> updateTripStatus(String tripId, String status) async {
    await authorize();
    final response = await dio.patch(
      '/crew/driver/trips/$tripId/status',
      data: {'status': status},
    );
    return Map<String, dynamic>.from(response.data);
  }

  Future<Map<String, dynamic>> scan(String payload) async {
    await authorize();
    final response = await dio.post(
      '/tickets/scan',
      data: {'qr_payload': payload, 'device_id': 'driver-android'},
    );
    return Map<String, dynamic>.from(response.data);
  }
  Future<void> reportDriverLocation(String tripId, Position position) async {
    await authorize();
    await dio.post('/crew/driver/trips/$tripId/location', data: {
      'latitude': position.latitude,
      'longitude': position.longitude,
      'accuracy_m': position.accuracy.isFinite ? position.accuracy : null,
      'speed_mps': position.speed.isFinite ? position.speed.clamp(0, 150) : null,
      'bearing_degrees': position.heading.isFinite && position.heading >= 0 && position.heading < 360 ? position.heading : null,
      'captured_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> reportIncident(String tripId, String category, String severity, String description) async {
    await authorize();
    await dio.post('/incidents', data: {'trip_id': tripId, 'category': category, 'severity': severity, 'description': description});
  }

  Future<List<dynamic>> myIncidents() async {
    await authorize();
    final response = await dio.get('/incidents/mine');
    return List<dynamic>.from(response.data['items']);
  }

}

final GlobalKey<NavigatorState> driverNavigatorKey = GlobalKey<NavigatorState>();

class DriverApp extends StatefulWidget {
  const DriverApp({super.key});
  @override State<DriverApp> createState() => _DriverAppState();
}

class _DriverAppState extends State<DriverApp> {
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
    navigatorKey: driverNavigatorKey,
    title: 'Ethio Bus Driver',
    theme: _rubiTheme(seedColor: const Color(0xff2463C5), brightness: Brightness.light),
    darkTheme: _rubiTheme(seedColor: const Color(0xff2463C5), brightness: Brightness.dark),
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
                  final navigatorContext = driverNavigatorKey.currentState?.overlay?.context;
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
    home: const DriverAuthRouter(),
  );
}

class DriverAuthRouter extends StatefulWidget {
  const DriverAuthRouter({super.key});
  @override
  State<DriverAuthRouter> createState() => _DriverAuthRouterState();
}

class _DriverAuthRouterState extends State<DriverAuthRouter> {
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
      _hasSession ? const DriverHomePage() : const SignInPage();
}

class SignInPage extends StatefulWidget {
  const SignInPage({super.key});
  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final email = TextEditingController();
  final phone = TextEditingController();
  final password = TextEditingController();
  final otp = TextEditingController();
  bool busy = false;
  bool createAccount = false;
  bool usePhone = false;
  bool awaitingPhoneOtp = false;
  String? error;
  String? info;
  String get normalizedPhone {
    var value = phone.text.trim().replaceAll(RegExp(r'[\s()-]'), '');
    if (value.startsWith('0')) value = '+251${value.substring(1)}';
    if (value.startsWith('251')) value = '+$value';
    return value;
  }

  Future<void> submit() async {
    final emailValue = email.text.trim();
    final phoneValue = normalizedPhone;
    final passwordValue = password.text;
    if (usePhone) {
      if (!RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(phoneValue)) {
        setState(() { error = 'Enter a valid phone number with country code, for example +251912345678.'; info = null; });
        return;
      }
    } else if (emailValue.isEmpty || !emailValue.contains('@')) {
      setState(() { error = 'Enter a valid email address.'; info = null; });
      return;
    }
    if (passwordValue.length < 8) {
      setState(() { error = 'Password must be at least 8 characters.'; info = null; });
      return;
    }

    setState(() { busy = true; error = null; info = null; });
    try {
      if (createAccount) {
        if (usePhone) {
          await authenticateWithPhonePassword(phone: phoneValue, password: passwordValue, createAccount: true);
          if (mounted) setState(() => info =
              'Phone/password account created. Your phone number is not verified. Submit your driving licence application for administrator review.');
        } else {
          final result = await Supabase.instance.client.auth.signUp(
            email: emailValue,
            password: passwordValue,
            emailRedirectTo: driverAuthRedirectUrl,
          );
          if (result.session == null && mounted) {
            setState(() => info = 'Account created. Check your email and confirm your address, then return here to sign in.');
          }
        }
      } else if (usePhone) {
        await authenticateWithPhonePassword(phone: phoneValue, password: passwordValue, createAccount: false);
      } else {
        await Supabase.instance.client.auth.signInWithPassword(
          email: emailValue, password: passwordValue,
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> verifyPhone() async {
    if (otp.text.trim().length < 4) {
      setState(() => error = 'Enter the SMS verification code.');
      return;
    }
    setState(() { busy = true; error = null; info = null; });
    try {
      await Supabase.instance.client.auth.verifyOTP(
        phone: normalizedPhone,
        token: otp.text.trim(),
        type: OtpType.sms,
      );
      if (mounted) setState(() {
        awaitingPhoneOtp = false;
        info = 'Phone number verified. Your account is ready. Submit your driving licence application for administrator review.';
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> resendPhoneOtp() async {
    setState(() { busy = true; error = null; });
    try {
      await Supabase.instance.client.auth.resend(
        type: OtpType.sms,
        phone: normalizedPhone,
      );
      if (mounted) setState(() => info = 'A new verification code has been sent.');
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    email.dispose();
    phone.dispose();
    password.dispose();
    otp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(awaitingPhoneOtp ? 'Verify phone number' : createAccount ? 'Create driver account' : 'Driver sign in')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: MediaQuery.of(context).size.height - 120),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                _RubiDriverMark(size: 64),
                const SizedBox(height: 12),
                Text(awaitingPhoneOtp ? AppLocalizations.of(context)!.confirmMobileNumber : createAccount ? AppLocalizations.of(context)!.joinAsDriver : AppLocalizations.of(context)!.welcomeBackDriver,
                    style: Theme.of(context).textTheme.titleLarge),
                if (!awaitingPhoneOtp) ...[
                  const SizedBox(height: 20),
                  Wrap(spacing: 8, children: [
                    ChoiceChip(label: Text(AppLocalizations.of(context)!.email), selected: !usePhone,
                      onSelected: busy ? null : (_) => setState(() { usePhone = false; error = null; info = null; })),
                    ChoiceChip(label: Text(AppLocalizations.of(context)!.phoneNumber), selected: usePhone,
                      onSelected: busy ? null : (_) => setState(() { usePhone = true; error = null; info = null; })),
                  ]),
                  const SizedBox(height: 16),
                  if (usePhone)
                    TextField(controller: phone, keyboardType: TextInputType.phone,
                      autofillHints: const [AutofillHints.telephoneNumber],
                      decoration: InputDecoration(labelText: AppLocalizations.of(context)!.phoneNumber, hintText: AppLocalizations.of(context)!.phoneNumberHint, border: const OutlineInputBorder()))
                  else
                    TextField(controller: email, keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: InputDecoration(labelText: AppLocalizations.of(context)!.email, border: const OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(controller: password, obscureText: true,
                    autofillHints: [createAccount ? AutofillHints.newPassword : AutofillHints.password],
                    decoration: InputDecoration(labelText: AppLocalizations.of(context)!.password,
                      helperText: createAccount ? AppLocalizations.of(context)!.passwordMinLength : null,
                      border: const OutlineInputBorder())),
                ] else ...[
                  const SizedBox(height: 12),
                  Text(AppLocalizations.of(context)!.smsCodeSentTo(normalizedPhone)),
                  const SizedBox(height: 12),
                  TextField(controller: otp, keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    decoration: InputDecoration(labelText: AppLocalizations.of(context)!.smsVerificationCode, border: const OutlineInputBorder())),
                  TextButton(onPressed: busy ? null : resendPhoneOtp, child: Text(AppLocalizations.of(context)!.resendCode)),
                ],
                if (error != null) Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(error!, style: const TextStyle(color: Colors.red)),
                ),
                if (info != null) Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(info!, style: const TextStyle(color: Color(0xff0F6F3A))),
                ),
                const SizedBox(height: 18),
                SizedBox(width: double.infinity,
                  child: FilledButton(
                    onPressed: busy ? null : awaitingPhoneOtp ? verifyPhone : submit,
                    child: Text(busy ? AppLocalizations.of(context)!.authPleaseWait : awaitingPhoneOtp ? AppLocalizations.of(context)!.authVerifyPhone : createAccount ? AppLocalizations.of(context)!.authNewDriverAccount : AppLocalizations.of(context)!.authSignIn),
                  ),
                ),
                if (!awaitingPhoneOtp) TextButton(
                  onPressed: busy ? null : () => setState(() {
                    createAccount = !createAccount;
                    error = null;
                    info = null;
                  }),
                  child: Text(createAccount ? AppLocalizations.of(context)!.authAlreadyHaveAccount : AppLocalizations.of(context)!.authNewDriverAccount),
                ),
                if (createAccount && !awaitingPhoneOtp)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      AppLocalizations.of(context)!.authDriverApprovalNotice,
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (usePhone && createAccount && !awaitingPhoneOtp)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      AppLocalizations.of(context)!.authPhoneUnverifiedNotice,
                      textAlign: TextAlign.center,
                    ),
                  ),
              ]),
            ),
          ),
        ),
      );
}

class DriverHomePage extends StatefulWidget {
  const DriverHomePage({super.key});
  @override
  State<DriverHomePage> createState() => _DriverHomePageState();
}

class _DriverHomePageState extends State<DriverHomePage> {
  final api = ApiClient();
  late Future<List<Map<String, dynamic>>> future = api.trips();
  StreamSubscription<String>? _pushTokenSubscription;
  bool _gpsBusy = false;
  Position? _homeGpsPosition;
  @override void initState() { super.initState(); _setupPush(); }
  Future<void> _getHomeGps() async {
    if (_gpsBusy) return;
    setState(() => _gpsBusy = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception(AppLocalizations.of(context)!.gpsWaiting);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        throw Exception(AppLocalizations.of(context)!.gpsWaiting);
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
      if (!mounted) return;
      setState(() => _homeGpsPosition = position);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${position.latitude.toStringAsFixed(5)}, ${position.longitude.toStringAsFixed(5)}')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))));
    } finally {
      if (mounted) setState(() => _gpsBusy = false);
    }
  }
  Future<void> _setupPush() async {
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      final token = await messaging.getToken();
      if (token != null) await api.registerDevice(token);
      _pushTokenSubscription ??= messaging.onTokenRefresh.listen((next) async { try { await api.registerDevice(next); } catch (_) {} });
    } catch (_) { /* The in-app inbox remains available without native Firebase setup. */ }
  }
  @override void dispose() { _pushTokenSubscription?.cancel(); super.dispose(); }

  Future<void> refresh() async {
    final next = api.trips();
    setState(() => future = next);
    await next;
  }

  Future<void> openTrip(Map<String, dynamic> trip) async {
    await Navigator.push(context, MaterialPageRoute(
      builder: (_) => DriverTripPage(api: api, trip: trip),
    ));
    if (mounted) await refresh();
  }

  Future<void> signOut() async {
    try { final token = await FirebaseMessaging.instance.getToken(); if (token != null) await api.unregisterDevice(token); } catch (_) {}
    await Supabase.instance.client.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: const Padding(padding: EdgeInsets.all(12), child: _RubiDriverMark(size: 28)),
        title: Text(l.driverAssignedTrips),
        actions: [
          IconButton(
            tooltip: l.driverSharedRides,
            icon: const Icon(Icons.people_alt_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => DriverSharedRidesPage(api: api)),
            ).then((_) {
              if (mounted) refresh();
            }),
          ),
          IconButton(
            tooltip: l.driverNotifications,
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => DriverAppNotificationsPage(api: api)),
            ),
          ),
          IconButton(
            tooltip: l.driverApplication,
            icon: const Icon(Icons.badge_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => DriverApplicationPage(api: api)),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: l.driverRefresh,
            onSelected: (value) {
              if (value == 'refresh') refresh();
              if (value == 'signout') signOut();
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'refresh',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.refresh),
                  title: Text(l.driverRefresh),
                ),
              ),
              PopupMenuItem(
                value: 'signout',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.logout),
                  title: Text(l.driverSignOut),
                ),
              ),
            ],
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _ErrorView(
              message: api.errorMessage(snapshot.error!),
              onRetry: refresh,
            );
          }
          final items = snapshot.data ?? [];
          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                Container(
                  margin: const EdgeInsets.fromLTRB(0, 4, 0, 12),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface.withOpacity(0.82),
                          borderRadius: BorderRadius.circular(17),
                        ),
                        child: Icon(
                          Icons.route_rounded,
                          size: 28,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l.driverAssignedTrips,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: theme.colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              l.driverSharedRides,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onPrimaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Card(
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
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 23,
                              backgroundColor: theme.colorScheme.primaryContainer,
                              foregroundColor: theme.colorScheme.onPrimaryContainer,
                              child: const Icon(Icons.route_outlined),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                l.driverAssignedTrips,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              '${items.length}',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _gpsBusy ? null : _getHomeGps,
                          icon: _gpsBusy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.my_location),
                          label: Text(
                            _gpsBusy ? l.gpsGettingLocation : l.attachCurrentGps,
                          ),
                        ),
                        if (_homeGpsPosition != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            '${_homeGpsPosition!.latitude.toStringAsFixed(5)}, ${_homeGpsPosition!.longitude.toStringAsFixed(5)}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  elevation: 0,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.people_alt_outlined),
                        title: Text(l.driverSharedRides),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => DriverSharedRidesPage(api: api)),
                        ).then((_) {
                          if (mounted) refresh();
                        }),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.notifications_outlined),
                        title: Text(l.driverNotifications),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => DriverAppNotificationsPage(api: api)),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.badge_outlined),
                        title: Text(l.driverApplication),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => DriverApplicationPage(api: api)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                if (items.isEmpty)
                  Card(
                    elevation: 0,
                    color: theme.colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(color: theme.colorScheme.outlineVariant),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          CircleAvatar(
                            radius: 30,
                            backgroundColor: theme.colorScheme.primaryContainer,
                            foregroundColor: theme.colorScheme.onPrimaryContainer,
                            child: const Icon(Icons.directions_bus_outlined, size: 30),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            l.driverNoTrips,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 14),
                          OutlinedButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => DriverSharedRidesPage(api: api)),
                            ).then((_) {
                              if (mounted) refresh();
                            }),
                            icon: const Icon(Icons.people_alt_outlined),
                            label: Text(l.driverSharedRides),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ...items.map((trip) {
                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: theme.colorScheme.outlineVariant),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => openTrip(trip),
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
                                  _StatusChip(status: '${trip['status']}'),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Icon(
                                    Icons.schedule,
                                    size: 16,
                                    color: theme.colorScheme.secondary,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(child: Text(_dateTime(trip['departure_at']))),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${trip['plate_number']} • ${trip['confirmed_bookings']} confirmed',
                                style: theme.textTheme.bodySmall,
                              ),
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: Icon(
                                  Icons.arrow_forward,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
          );
        },
      ),
    );
  }
}

class DriverSharedRidesPage extends StatefulWidget {
  const DriverSharedRidesPage({super.key, required this.api});
  final ApiClient api;
  @override State<DriverSharedRidesPage> createState() => _DriverSharedRidesPageState();
}
class _DriverSharedRidesPageState extends State<DriverSharedRidesPage> {
  late Future<List<dynamic>> future = widget.api.mySharedRides();
  late Future<List<dynamic>> vehicleFuture = widget.api.sharedRideVehicles();
  late Future<List<dynamic>> cityFuture = widget.api.cities();
  String? selectedVehicleId, selectedOriginCity, selectedDestinationCity;
  double? sharedOriginLatitude, sharedOriginLongitude, sharedDestinationLatitude, sharedDestinationLongitude;
  final vehicle = TextEditingController(), origin = TextEditingController(), destination = TextEditingController();
  final seats = TextEditingController(text: '3'), fare = TextEditingController(text: '0');
  DateTime departure = DateTime.now().add(const Duration(days: 1));
  bool busy = false;

  Future<Position> _readSharedRideGps() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception(AppLocalizations.of(context)!.gpsWaiting);
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      throw Exception(AppLocalizations.of(context)!.gpsWaiting);
    }
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 30),
        ),
      );
    } on TimeoutException {
      final cached = await Geolocator.getLastKnownPosition();
      if (cached != null &&
          DateTime.now().difference(cached.timestamp).inMilliseconds.abs() <=
              const Duration(minutes: 2).inMilliseconds) {
        return cached;
      }
      rethrow;
    }
  }

  Future<void> attachSharedRideOriginGps() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final position = await _readSharedRideGps();
      if (!mounted) return;
      setState(() {
        sharedOriginLatitude = position.latitude;
        sharedOriginLongitude = position.longitude;
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.api.errorMessage(e))),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseSharedRideDestination() async {
    if (sharedOriginLatitude == null || sharedOriginLongitude == null) {
      await attachSharedRideOriginGps();
    }
    if (!mounted || sharedOriginLatitude == null || sharedOriginLongitude == null) return;
    final originPoint = LatLng(sharedOriginLatitude!, sharedOriginLongitude!);
    var selected = originPoint;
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
                child: Text(AppLocalizations.of(sheetContext)!.sharedRideDestination,
                    style: Theme.of(sheetContext).textTheme.titleMedium),
              ),
              Expanded(child: FlutterMap(
                options: MapOptions(
                  initialCenter: originPoint,
                  initialZoom: 12,
                  onTap: (_, point) => setSheetState(() => selected = point),
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'et.ethiobus.staging.driver',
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
                    attributions: [TextSourceAttribution('© OpenStreetMap contributors', onTap: () {})],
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
        sharedDestinationLatitude = point.latitude;
        sharedDestinationLongitude = point.longitude;
      });
    }
  }

  Future<void> refresh() async { final next=widget.api.mySharedRides(); setState(()=>future=next); await next; }
  @override void dispose() { for(final c in [vehicle,origin,destination,seats,fare]) { c.dispose(); } super.dispose(); }
  Future<void> publish() async {
    if (selectedOriginCity == null || selectedDestinationCity == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.driverSelectSharedRideCities)));
      return;
    }
    setState(()=>busy=true);
    try {
      await widget.api.publishSharedRide({
        'vehicle_id': (selectedVehicleId ?? vehicle.text).trim(), 'origin_label': selectedOriginCity!, 'destination_label': selectedDestinationCity!,
        'departure_at': departure.toUtc().toIso8601String(), 'available_seats': int.parse(seats.text),
        'fare_per_seat_minor': int.parse(fare.text), 'currency': 'ETB',
        if (sharedOriginLatitude != null && sharedOriginLongitude != null &&
            sharedDestinationLatitude != null && sharedDestinationLongitude != null) ...{
          'origin_latitude': sharedOriginLatitude,
          'origin_longitude': sharedOriginLongitude,
          'destination_latitude': sharedDestinationLatitude,
          'destination_longitude': sharedDestinationLongitude,
        }
      });
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.driverSharedRidePublished)));
      await refresh();
    } catch(e) { if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.api.errorMessage(e)))); }
    finally { if(mounted)setState(()=>busy=false); }
  }
  Future<void> editRide(Map<String,dynamic> ride) async {
    final originEdit = TextEditingController(text: ride['origin_label']?.toString() ?? '');
    final destinationEdit = TextEditingController(text: ride['destination_label']?.toString() ?? '');
    final seatsEdit = TextEditingController(text: ride['available_seats']?.toString() ?? '1');
    final fareEdit = TextEditingController(text: ride['fare_per_seat_minor']?.toString() ?? '0');
    var departureEdit = DateTime.parse(ride['departure_at'].toString()).toLocal();
    var saving = false;
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text(AppLocalizations.of(context)!.driverEditSharedRide),
            content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              field(originEdit, AppLocalizations.of(context)!.sharedRideOrigin),
              field(destinationEdit, AppLocalizations.of(context)!.sharedRideDestination),
              field(seatsEdit, AppLocalizations.of(context)!.sharedRideSeats, numeric: true),
              field(fareEdit, AppLocalizations.of(context)!.driverFarePerSeatMinor, numeric: true),
              OutlinedButton.icon(
                onPressed: saving ? null : () async {
                  final selected = await showDatePicker(
                    context: dialogContext,
                    initialDate: departureEdit,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 180)),
                  );
                  if (selected != null) setDialogState(() => departureEdit = DateTime(
                    selected.year, selected.month, selected.day, departureEdit.hour, departureEdit.minute,
                  ));
                },
                icon: const Icon(Icons.calendar_month),
                label: Text('${AppLocalizations.of(context)!.sharedRideDepartureWindow}: ${_dateTime(departureEdit.toIso8601String())}'),
              ),
            ])),
            actions: [
              TextButton(onPressed: saving ? null : () => Navigator.pop(dialogContext, false), child: Text(AppLocalizations.of(context)!.cancelLabel)),
              FilledButton(
                onPressed: saving ? null : () async {
                  setDialogState(() => saving = true);
                  try {
                    await widget.api.updateSharedRide(ride['id'].toString(), {
                      'origin_label': originEdit.text.trim(),
                      'destination_label': destinationEdit.text.trim(),
                      'departure_at': departureEdit.toUtc().toIso8601String(),
                      'available_seats': int.parse(seatsEdit.text),
                      'fare_per_seat_minor': int.parse(fareEdit.text),
                    });
                    if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                  } catch (e) {
                    if (dialogContext.mounted) {
                      ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(widget.api.errorMessage(e))));
                    }
                  } finally {
                    if (dialogContext.mounted) setDialogState(() => saving = false);
                  }
                },
                child: Text(saving ? AppLocalizations.of(context)!.loadingLabel : AppLocalizations.of(context)!.saveLabel),
              ),
            ],
          ),
        ),
      );
      if (saved == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.driverSharedRideUpdated)));
        await refresh();
      }
    } finally {
      originEdit.dispose(); destinationEdit.dispose(); seatsEdit.dispose(); fareEdit.dispose();
    }
  }

  Future<void> showRequests(Map<String,dynamic> ride) async {
    try {
      final items=await widget.api.sharedRideRequests(ride['id'].toString());
      if(!mounted)return;
      await showModalBottomSheet<void>(context:context,isScrollControlled:true,builder:(ctx)=>SafeArea(child: ListView(
        shrinkWrap:true,padding:const EdgeInsets.all(16),children:[
          Text(AppLocalizations.of(context)!.driverSharedRideRequests,style:Theme.of(context).textTheme.titleLarge),
          if(items.isEmpty) Text(AppLocalizations.of(context)!.driverNoSharedRideRequests),
          ...items.map((raw){final item=Map<String,dynamic>.from(raw); return Card(child:ListTile(
            title:Text('${item['pickup_label']} → ${item['dropoff_label']}'),
            subtitle:Text('${item['seats_requested']} • ${item['status']}'),
            trailing:item['status']=='requested'?Wrap(children:[
              IconButton(icon:const Icon(Icons.check,color:Colors.green),onPressed:()async{await widget.api.decideSharedRideRequest(item['id'].toString(),'accepted');if(ctx.mounted)Navigator.pop(ctx);if(mounted)await refresh();}),
              IconButton(icon:const Icon(Icons.close,color:Colors.red),onPressed:()async{await widget.api.decideSharedRideRequest(item['id'].toString(),'rejected');if(ctx.mounted)Navigator.pop(ctx);if(mounted)await refresh();})
            ]):null,
          ));})
        ])));
      await refresh();
    } catch(e) { if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(widget.api.errorMessage(e)))); }
  }
  Widget field(TextEditingController c,String label,{bool numeric=false})=>Padding(padding:const EdgeInsets.only(bottom:8),child:TextField(controller:c,keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true,signed:true):TextInputType.text,decoration:InputDecoration(labelText:label,border:const OutlineInputBorder())));
  @override Widget build(BuildContext context) {
    final l=AppLocalizations.of(context)!;
    return Scaffold(appBar:AppBar(title:Text(l.driverSharedRides),actions:[IconButton(onPressed:refresh,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(12),children:[
        ExpansionTile(title:Text(l.driverPublishSharedRide),children:[
          FutureBuilder<List<dynamic>>(future:vehicleFuture,builder:(context,snapshot){
            if(snapshot.connectionState==ConnectionState.waiting)return const LinearProgressIndicator();
            if(snapshot.hasError)return Text(widget.api.errorMessage(snapshot.error!));
            final eligible=snapshot.data??[];
            if(eligible.isEmpty)return Text(l.driverNoEligibleSharedRideVehicles);
            return DropdownButtonFormField<String>(
              value:selectedVehicleId,
              decoration:InputDecoration(labelText:l.driverVerifiedVehicleId,border:const OutlineInputBorder()),
              items:eligible.map((raw){final v=Map<String,dynamic>.from(raw);return DropdownMenuItem<String>(value:v['id'].toString(),child:Text('${v['plate_number']} • ${v['seat_capacity']}'));}).toList(),
              onChanged:(v)=>setState(()=>selectedVehicleId=v),
            );
          }),
          FutureBuilder<List<dynamic>>(future:cityFuture,builder:(context,snapshot){
            if(snapshot.connectionState==ConnectionState.waiting)return const LinearProgressIndicator();
            if(snapshot.hasError)return Text(widget.api.errorMessage(snapshot.error!));
            final cities=(snapshot.data??[]).map((raw)=>Map<String,dynamic>.from(raw)).toList();
            if(cities.isEmpty)return Text(l.driverNoSharedRides);
            return Column(children:[
              DropdownButtonFormField<String>(
                value:selectedOriginCity,
                decoration:InputDecoration(labelText:l.sharedRideOrigin,border:const OutlineInputBorder()),
                items:cities.map((city)=>DropdownMenuItem<String>(value:city['name'].toString(),child:Text('${city['name']} • ${city['region']??''}'))).toList(),
                onChanged:(value)=>setState(()=>selectedOriginCity=value),
              ),
              const SizedBox(height:8),
              DropdownButtonFormField<String>(
                value:selectedDestinationCity,
                decoration:InputDecoration(labelText:l.sharedRideDestination,border:const OutlineInputBorder()),
                items:cities.map((city)=>DropdownMenuItem<String>(value:city['name'].toString(),child:Text('${city['name']} • ${city['region']??''}'))).toList(),
                onChanged:(value)=>setState(()=>selectedDestinationCity=value),
              ),
              const SizedBox(height:8),
            ]);
          }),
          ExpansionTile(
            title: Text(l.attachCurrentGps),
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : attachSharedRideOriginGps,
                icon: const Icon(Icons.my_location),
                label: Text(busy ? l.gpsGettingLocation : l.attachCurrentGps),
              ),
              if (sharedOriginLatitude != null && sharedOriginLongitude != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text('${l.sharedRideOriginLatitude}: ${sharedOriginLatitude!.toStringAsFixed(6)}, ${l.sharedRideOriginLongitude}: ${sharedOriginLongitude!.toStringAsFixed(6)}'),
                ),
              OutlinedButton.icon(
                onPressed: busy ? null : chooseSharedRideDestination,
                icon: const Icon(Icons.map_outlined),
                label: Text(l.sharedRideDestination),
              ),
              if (sharedDestinationLatitude != null && sharedDestinationLongitude != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('${l.sharedRideDestinationLatitude}: ${sharedDestinationLatitude!.toStringAsFixed(6)}, ${sharedDestinationLongitude!.toStringAsFixed(6)}'),
                ),
            ],
          ),
          field(seats,l.sharedRideSeats,numeric:true),field(fare,l.driverFarePerSeatMinor,numeric:true),
          OutlinedButton.icon(onPressed:()async{final d=await showDatePicker(context:context,initialDate:departure,firstDate:DateTime.now(),lastDate:DateTime.now().add(const Duration(days:180)));if(d!=null&&mounted)setState(()=>departure=DateTime(d.year,d.month,d.day,departure.hour,departure.minute));},icon:const Icon(Icons.calendar_month),label:Text('${l.sharedRideDepartureWindow}: ${_dateTime(departure.toIso8601String())}')),
          FilledButton(onPressed:busy?null:publish,child:Text(busy?l.loadingLabel:l.driverPublishSharedRide))
        ]),
        FutureBuilder<List<dynamic>>(future:future,builder:(context,snapshot){
          if(snapshot.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
          if(snapshot.hasError)return Text(widget.api.errorMessage(snapshot.error!));
          final items=snapshot.data??[];
          if(items.isEmpty)return Padding(padding:const EdgeInsets.all(20),child:Text(l.driverNoSharedRides,textAlign:TextAlign.center));
          return Column(children:items.map((raw){final ride=Map<String,dynamic>.from(raw);return Card(child:ListTile(
            title:Text('${ride['origin_label']} → ${ride['destination_label']}'),
            subtitle:Text('${_dateTime(ride['departure_at'])}\n${ride['seats_remaining']} / ${ride['available_seats']} • ${ride['status']}'),
            isThreeLine:true,
            trailing:PopupMenuButton<String>(onSelected:(v)async{if(v=='requests'){await showRequests(ride);}else if(v=='edit'){await editRide(ride);}else if(v=='cancel'){try{await widget.api.cancelSharedRide(ride['id'].toString());await refresh();}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(widget.api.errorMessage(e))));}}},itemBuilder:(_)=>[PopupMenuItem(value:'requests',child:Text(l.driverSharedRideRequests)),if(ride['status']=='published') PopupMenuItem(value:'edit',child:Text(l.driverEditSharedRide)),if(ride['status']=='published') PopupMenuItem(value:'cancel',child:Text(l.cancelLabel))]),
          ));}).toList());
        })
      ]));
  }
}

class DriverAppNotificationsPage extends StatefulWidget {
  const DriverAppNotificationsPage({super.key, required this.api});
  final ApiClient api;
  @override State<DriverAppNotificationsPage> createState() => _DriverAppNotificationsPageState();
}
class _DriverAppNotificationsPageState extends State<DriverAppNotificationsPage> {
  late Future<List<dynamic>> future = widget.api.notifications();
  Future<void> refresh() async { final next = widget.api.notifications(); setState(() => future = next); await next; }
  Future<void> markRead(String id) async {
    try { await widget.api.markNotificationRead(id); await refresh(); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.errorLabel}: $e'))); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.driverNotifications), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${AppLocalizations.of(context)!.notificationLoadFailed}: ${snapshot.error}')));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.noNotificationsYet));
      return RefreshIndicator(onRefresh: refresh, child: ListView.separated(
        padding: const EdgeInsets.all(12), itemCount: items.length, separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final item = Map<String,dynamic>.from(items[index] as Map);
          final unread = item['read_at'] == null;
          return ListTile(leading: Icon(unread ? Icons.notifications_active : Icons.notifications_none, color: unread ? Colors.green : null),
            title: Text(item['title']?.toString() ?? AppLocalizations.of(context)!.ethioBusUpdate, style: TextStyle(fontWeight: unread ? FontWeight.bold : FontWeight.normal)),
            subtitle: Text(item['body']?.toString() ?? ''),
            trailing: unread ? TextButton(onPressed: () => markRead(item['id'].toString()), child: Text(AppLocalizations.of(context)!.markNotificationRead)) : const Icon(Icons.check, size: 18),
          );
        },
      ));
    }),
  );
}

class DriverTripPage extends StatefulWidget {
  const DriverTripPage({super.key, required this.api, required this.trip});
  final ApiClient api;
  final Map<String, dynamic> trip;
  @override
  State<DriverTripPage> createState() => _DriverTripPageState();
}

class _DriverTripPageState extends State<DriverTripPage> with WidgetsBindingObserver {
  late Future<Map<String, dynamic>> future = _load();
  bool updating = false;
  bool sharingLocation = false;
  bool _locationStartInProgress = false;
  int _locationStartGeneration = 0;
  bool _locationUpdateInProgress = false;
  Position? _driverMapPosition;
  Timer? _locationTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android can report "inactive" while a system permission dialog is visible.
    // Only cancel when the app is actually backgrounded or detached.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _locationStartGeneration++;
      if (sharingLocation) stopLocationSharing();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _locationTimer?.cancel();
    super.dispose();
  }

  Future<Position> _readCurrentGps() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception('Location services are turned off. Enable GPS and retry.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      throw Exception('Location permission is required to share the trip location.');
    }
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 30),
        ),
      );
    } on TimeoutException {
      // A recent cached fix keeps the driver from waiting indefinitely for a new GPS fix.
      final cached = await Geolocator.getLastKnownPosition();
      if (cached != null &&
          DateTime.now().difference(cached.timestamp).inMilliseconds.abs() <= const Duration(minutes: 2).inMilliseconds) {
        return cached;
      }
      rethrow;
    }
  }

  Future<void> startLocationSharing() async {
    if (sharingLocation || _locationStartInProgress) return;
    final startGeneration = ++_locationStartGeneration;
    setState(() => _locationStartInProgress = true);
    try {
      final position = await _readCurrentGps();
      if (!mounted || startGeneration != _locationStartGeneration) {
        return;
      }
      try {
        await widget.api.reportDriverLocation('${widget.trip['id']}', position);
      } on DioException catch (error) {
        // The API may already have a point from this same trip within its 5-second
        // anti-spam window. That means tracking is already fresh, not that GPS failed.
        if (error.response?.statusCode != 429) rethrow;
      }
      if (!mounted || startGeneration != _locationStartGeneration) {
        return;
      }
      setState(() { sharingLocation = true; _driverMapPosition = position; });
      _locationTimer?.cancel();
      _locationTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        _sendLocationUpdate();
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.api.errorMessage(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _locationStartInProgress = false);
    }
  }

  Future<void> _sendLocationUpdate() async {
    if (!mounted || !sharingLocation || _locationUpdateInProgress) return;
    _locationUpdateInProgress = true;
    try {
      final latest = await _readCurrentGps();
      if (!mounted || !sharingLocation) return;
      await widget.api.reportDriverLocation('${widget.trip['id']}', latest);
      if (mounted) setState(() => _driverMapPosition = latest);
    } on DioException catch (error) {
      if (error.response?.statusCode != 429 && mounted) {
        stopLocationSharing();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.api.errorMessage(error))),
        );
      }
    } catch (error) {
      if (mounted) {
        stopLocationSharing();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.api.errorMessage(error))),
        );
      }
    } finally {
      _locationUpdateInProgress = false;
    }
  }

  void stopLocationSharing() {
    _locationTimer?.cancel();
    _locationTimer = null;
    if (mounted) setState(() => sharingLocation = false);
  }

  Future<Map<String, dynamic>> _load() async {
    return await widget.api.manifest('${widget.trip['id']}');
  }

  Future<void> refresh() async {
    final next = _load();
    setState(() => future = next);
    await next;
  }

  String? nextStatus(String status) {
    switch (status) {
      case 'scheduled': return 'boarding';
      case 'boarding': return 'in_progress';
      case 'in_progress': return 'completed';
      default: return null;
    }
  }

  String actionLabel(String status) {
    switch (status) {
      case 'scheduled': return AppLocalizations.of(context)!.startBoarding;
      case 'boarding': return AppLocalizations.of(context)!.startTrip;
      case 'in_progress': return AppLocalizations.of(context)!.completeTrip;
      default: return AppLocalizations.of(context)!.tripCompleted;
    }
  }

  Future<void> advance(String status) async {
    setState(() => updating = true);
    try {
      await widget.api.updateTripStatus('${widget.trip['id']}', status);
      if (status == 'completed' || status == 'cancelled') stopLocationSharing();
      await refresh();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.driverTripStatusUpdated(status))),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.api.errorMessage(e))),
      );
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  Future<void> scanTicket() async {
    await Navigator.push(context, MaterialPageRoute(
      builder: (_) => TicketScanner(api: widget.api),
    ));
    if (mounted) await refresh();
  }


  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(AppLocalizations.of(context)!.tripOperations), actions: [IconButton(tooltip: AppLocalizations.of(context)!.reportIncident, icon: const Icon(Icons.sos_outlined), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => IncidentReportPage(api: widget.api, tripId: widget.trip['id'].toString()))))]),
        body: FutureBuilder<Map<String, dynamic>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return _ErrorView(
              message: widget.api.errorMessage(snapshot.error!), onRetry: refresh,
            );
            final data = snapshot.data!;
            final trip = Map<String, dynamic>.from(data['trip'] as Map);
            final passengers = (data['passengers'] as List)
                .map((p) => Map<String, dynamic>.from(p as Map)).toList();
            final status = '${trip['trip_status']}';
            final next = nextStatus(status);
            final total = data['total_confirmed'] ?? passengers.length;
            final boarded = data['boarded'] ?? 0;
            return RefreshIndicator(
              onRefresh: refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  Text('${trip['origin_city']} → ${trip['destination_city']}',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text(_dateTime(trip['departure_at'])),
                  const SizedBox(height: 12),
                  Row(children: [
                    _StatusChip(status: status),
                    const Spacer(),
                    Text('Vehicle ${widget.trip['plate_number'] ?? ''}'),
                  ]),
                  const SizedBox(height: 16),
                  Card(child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                      _CountMetric(label: AppLocalizations.of(context)!.confirmed, value: '$total'),
                      _CountMetric(label: AppLocalizations.of(context)!.boarded, value: '$boarded'),
                      _CountMetric(label: AppLocalizations.of(context)!.remaining, value: '${(total as num) - (boarded as num)}'),
                    ]),
                  )),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: status == 'boarding' || status == 'in_progress' ? scanTicket : null,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: Text(AppLocalizations.of(context)!.scanPassengerTicket),
                  ),
                  const SizedBox(height: 8),
                  if (next != null) FilledButton.tonal(
                    onPressed: updating ? null : () => advance(next),
                    child: Text(updating ? 'Updating…' : actionLabel(status)),
                  ) else ListTile(
                    leading: Icon(Icons.check_circle, color: Colors.green),
                    title: Text(AppLocalizations.of(context)!.thisTripComplete),
                  ),
                  if (_driverMapPosition != null)
                    SizedBox(
                      height: 240,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: FlutterMap(
                          key: ValueKey(_driverMapPosition!.timestamp),
                          options: MapOptions(
                            initialCenter: LatLng(_driverMapPosition!.latitude, _driverMapPosition!.longitude),
                            initialZoom: 15,
                          ),
                          children: [
                            TileLayer(
                              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                              userAgentPackageName: 'et.ethiobus.staging.driver',
                            ),
                            MarkerLayer(markers: [
                              Marker(
                                point: LatLng(_driverMapPosition!.latitude, _driverMapPosition!.longitude),
                                width: 48,
                                height: 48,
                                child: const Icon(Icons.directions_bus, color: Colors.green, size: 40),
                              ),
                            ]),
                            RichAttributionWidget(
                              attributions: [
                                TextSourceAttribution('© OpenStreetMap contributors', onTap: () {}),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (status == 'boarding' || status == 'in_progress')
                    Card(
                      child: ListTile(
                        leading: Icon(
                          sharingLocation ? Icons.location_on : Icons.location_searching,
                          color: sharingLocation ? Colors.green : null,
                        ),
                        title: Text(AppLocalizations.of(context)!.driverGpsSharing),
                        subtitle: Text(sharingLocation
                            ? AppLocalizations.of(context)!.gpsSharingActive
                            : AppLocalizations.of(context)!.gpsWaiting),
                        trailing: FilledButton.tonal(
                          onPressed: _locationStartInProgress
                              ? null
                              : sharingLocation ? stopLocationSharing : startLocationSharing,
                          child: Text(_locationStartInProgress
                              ? AppLocalizations.of(context)!.gpsGettingLocation
                              : sharingLocation
                                  ? AppLocalizations.of(context)!.cancelLabel
                                  : AppLocalizations.of(context)!.retryGps),
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),
                  Text(AppLocalizations.of(context)!.passengerManifest, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (passengers.isEmpty) Card(
                    child: Padding(padding: EdgeInsets.all(16), child: Text(AppLocalizations.of(context)!.noConfirmedPassengers)),
                  ),
                  ...passengers.map((passenger) => _PassengerTile(api: widget.api, passenger: passenger)),
                  const SizedBox(height: 24),
                  Text(
                    AppLocalizations.of(context)!.boardingServerNote,
                    style: TextStyle(color: Colors.black54),
                  ),
                ],
              ),
            );
          },
        ),
      );
}

class _PassengerTile extends StatelessWidget {
  const _PassengerTile({required this.api, required this.passenger});
  final ApiClient api;
  final Map<String, dynamic> passenger;
  @override
  Widget build(BuildContext context) {
    final state = '${passenger['ticket_status']}';
    final boarded = state == 'boarded';
    final subtitle = [
      if (passenger['passenger_phone'] != null) '${passenger['passenger_phone']}',
      'Ticket: ${state.replaceAll('_', ' ')}',
      if (passenger['boarded_at'] != null) 'Boarded ${_dateTime(passenger['boarded_at'])}',
    ].join(' • ');
    return Card(
      child: ListTile(
        leading: CircleAvatar(child: Text('${passenger['seat_code'] ?? '—'}')),
        title: Text('${passenger['passenger_name'] ?? 'Passenger'}'),
        subtitle: Text(subtitle),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(tooltip: AppLocalizations.of(context)!.messagePassenger, icon: const Icon(Icons.chat_bubble_outline),
            onPressed: passenger['booking_id'] == null ? null : () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => DriverBookingChatPage(api: api, bookingId: '${passenger['booking_id']}')))),
          Icon(boarded ? Icons.check_circle : Icons.confirmation_number_outlined,
              color: boarded ? Colors.green : null),
        ]),
      ),
    );
  }
}

class DriverBookingChatPage extends StatefulWidget {
  const DriverBookingChatPage({super.key, required this.api, required this.bookingId});
  final ApiClient api;
  final String bookingId;
  @override State<DriverBookingChatPage> createState() => _DriverBookingChatPageState();
}

class _DriverBookingChatPageState extends State<DriverBookingChatPage> {
  final composer = TextEditingController();
  late Future<List<dynamic>> future = widget.api.messages(widget.bookingId);
  Timer? timer;
  bool sending = false;
  final currentUserId = Supabase.instance.client.auth.currentUser?.id;
  @override void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted && !sending) setState(() => future = widget.api.messages(widget.bookingId));
    });
  }
  @override void dispose() { timer?.cancel(); composer.dispose(); super.dispose(); }
  Future<void> refresh() async { final next = widget.api.messages(widget.bookingId); setState(() => future = next); await next; }
  Future<void> send() async {
    final body = composer.text.trim();
    if (body.isEmpty || sending) return;
    setState(() => sending = true);
    try {
      await widget.api.sendMessage(widget.bookingId, body);
      composer.clear();
      if (mounted) setState(() => future = widget.api.messages(widget.bookingId));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.api.errorMessage(error))));
    } finally { if (mounted) setState(() => sending = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.passengerMessages)),
    body: Column(children: [
      Padding(padding: const EdgeInsets.all(10), child: Text(AppLocalizations.of(context)!.driverChatSafetyNotice, style: const TextStyle(fontSize: 12))),
      Expanded(child: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return _ErrorView(message: widget.api.errorMessage(snapshot.error!), onRetry: refresh);
        final items = snapshot.data ?? [];
        if (items.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.driverNoMessagesYet));
        return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(12), children: items.map((raw) {
          final message = Map<String, dynamic>.from(raw); final mine = message['sender_user_id'] == currentUserId;
          return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(
            constraints: const BoxConstraints(maxWidth: 320), margin: const EdgeInsets.symmetric(vertical: 5), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: mine ? const Color(0xffE2F3E8) : Colors.white, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [if (!mine) Text(message['sender_name'] ?? 'Passenger', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)), Text(message['body'] ?? ''), Text(message['created_at']?.toString() ?? '', style: const TextStyle(fontSize: 10, color: Colors.black54))]),
          ));
        }).toList()));
      })),
      SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 12), child: Row(children: [Expanded(child: TextField(controller: composer, minLines: 1, maxLines: 4, maxLength: 2000, decoration: InputDecoration(hintText: AppLocalizations.of(context)!.driverWriteTripMessage, border: const OutlineInputBorder(), counterText: ''))), const SizedBox(width: 8), IconButton.filled(onPressed: sending ? null : send, icon: sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send))]))),
    ]),
  );
}

class _CountMetric extends StatelessWidget {
  const _CountMetric({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Column(children: [
    Text(value, style: Theme.of(context).textTheme.headlineSmall),
    Text(label, style: Theme.of(context).textTheme.bodySmall),
  ]);
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final normalized = status.toLowerCase().replaceAll('-', '_');
    final Color background;
    final Color foreground;
    final IconData icon;

    if (const {'completed', 'confirmed', 'published', 'accepted'}.contains(normalized)) {
      background = colors.tertiaryContainer;
      foreground = colors.onTertiaryContainer;
      icon = Icons.check_circle_outline;
    } else if (const {'in_progress', 'started', 'active'}.contains(normalized)) {
      background = colors.primaryContainer;
      foreground = colors.onPrimaryContainer;
      icon = Icons.play_circle_outline;
    } else if (const {'cancelled', 'canceled', 'rejected', 'failed'}.contains(normalized)) {
      background = colors.errorContainer;
      foreground = colors.onErrorContainer;
      icon = Icons.error_outline;
    } else {
      background = colors.surfaceContainerHighest;
      foreground = colors.onSurfaceVariant;
      icon = Icons.schedule_outlined;
    }

    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(icon, size: 16, color: foreground),
      backgroundColor: background,
      side: BorderSide.none,
      label: Text(
        status.replaceAll('_', ' '),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;
  @override
  Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(24),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.cloud_off, size: 42),
      const SizedBox(height: 12),
      Text(message, textAlign: TextAlign.center),
      const SizedBox(height: 12),
      OutlinedButton(onPressed: onRetry, child: Text(AppLocalizations.of(context)!.tryAgain)),
    ]),
  ));
}

class TicketScanner extends StatefulWidget {
  const TicketScanner({super.key, required this.api});
  final ApiClient api;
  @override
  State<TicketScanner> createState() => _TicketScannerState();
}

class _TicketScannerState extends State<TicketScanner> {
  bool busy = false;
  bool verified = false;
  String message = 'Align the passenger ticket QR inside the frame.';
  Color resultColor = Colors.black;
  final controller = MobileScannerController();

  Future<void> handle(BarcodeCapture capture) async {
    if (busy || verified || capture.barcodes.isEmpty) return;
    final raw = capture.barcodes.first.rawValue;
    if (raw == null || raw.isEmpty) return;
    setState(() { busy = true; message = 'Verifying with server…'; resultColor = Colors.orange; });
    try {
      final result = await widget.api.scan(raw);
      final state = result['result'];
      if (!mounted) return;
      setState(() {
        verified = true;
        message = state == 'accepted'
            ? 'TICKET ACCEPTED — ${result['ticket_code']}'
            : state == 'duplicate'
                ? 'ALREADY USED — ${result['ticket_code']}'
                : 'REJECTED — ${result['reason']}';
        resultColor = state == 'accepted' ? Colors.green : Colors.red;
      });
      await controller.stop();
    } catch (e) {
      if (mounted) setState(() {
        verified = true;
        message = 'NOT VERIFIED. ${widget.api.errorMessage(e)}';
        resultColor = Colors.red;
      });
      await controller.stop();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() { controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.ticketVerification)),
    body: Column(children: [
      Expanded(child: MobileScanner(controller: controller, onDetect: handle)),
      Padding(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          Text(message, textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: resultColor)),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: busy ? null : () async {
              setState(() { verified = false; message = 'Align the passenger ticket QR inside the frame.'; resultColor = Colors.black; });
              await controller.start();
            },
            icon: const Icon(Icons.qr_code_scanner), label: Text(AppLocalizations.of(context)!.scanNextTicket),
          ),
          Text(AppLocalizations.of(context)!.driverOfflineScanWarning, textAlign: TextAlign.center),
        ]),
      ),
    ]),
  );
}

String _dateTime(dynamic value) {
  if (value == null) return 'Time not available';
  final parsed = DateTime.tryParse(value.toString());
  if (parsed == null) return value.toString();
  final local = parsed.toLocal();
  final date = '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  final time = '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  return '$date $time';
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
  bool sending = false;
  String? error;
  @override void dispose() { description.dispose(); super.dispose(); }
  Future<void> submit() async {
    if (description.text.trim().length < 5) { setState(() => error = AppLocalizations.of(context)!.describeIssueMin); return; }
    setState(() { sending = true; error = null; });
    try {
      await widget.api.reportIncident(widget.tripId, category, severity, description.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.incidentSubmitted)));
      Navigator.pop(context);
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => sending = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.reportSafetyIncident), actions: [TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MyIncidentsPage(api: widget.api))), child: Text(AppLocalizations.of(context)!.myReports))]),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('Trip: ${widget.tripId}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(value: category, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.incidentType, border: OutlineInputBorder()),
        items: [DropdownMenuItem(value:'medical',child:Text(AppLocalizations.of(context)!.medicalEmergency)),DropdownMenuItem(value:'accident',child:Text(AppLocalizations.of(context)!.accident)),DropdownMenuItem(value:'safety',child:Text(AppLocalizations.of(context)!.safetyConcern)),DropdownMenuItem(value:'vehicle_breakdown',child:Text(AppLocalizations.of(context)!.vehicleBreakdown)),DropdownMenuItem(value:'road_hazard',child:Text(AppLocalizations.of(context)!.roadHazard)),DropdownMenuItem(value:'other',child:Text(AppLocalizations.of(context)!.other))],
        onChanged: (v) => setState(() => category = v ?? category)),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(value: severity, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.severity, border: OutlineInputBorder()),
        items: [DropdownMenuItem(value:'low',child:Text(AppLocalizations.of(context)!.low)),DropdownMenuItem(value:'medium',child:Text(AppLocalizations.of(context)!.medium)),DropdownMenuItem(value:'high',child:Text(AppLocalizations.of(context)!.high)),DropdownMenuItem(value:'critical',child:Text(AppLocalizations.of(context)!.critical))],
        onChanged: (v) => setState(() => severity = v ?? severity)),
      const SizedBox(height: 8),
      TextField(controller: description, minLines: 4, maxLines: 7, maxLength: 2000, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.whatHappened, hintText: AppLocalizations.of(context)!.incidentHint, border: OutlineInputBorder())),
      if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(error!, style: const TextStyle(color: Colors.red))),
      FilledButton.icon(onPressed: sending ? null : submit, icon: const Icon(Icons.sos), label: Text(sending ? AppLocalizations.of(context)!.incidentSubmitting : AppLocalizations.of(context)!.submitIncidentReport)),
      const SizedBox(height: 10),
      Text(AppLocalizations.of(context)!.emergencyNotice, style: TextStyle(fontSize: 12, color: Colors.black54)),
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
      if (snapshot.hasError) return Center(child: Text(AppLocalizations.of(context)!.driverReportsLoadError(snapshot.error.toString())));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.noIncidentReports));
      return ListView.builder(padding: const EdgeInsets.all(12), itemCount: items.length, itemBuilder: (context, i) {
        final item = Map<String,dynamic>.from(items[i]);
        return Card(child: ListTile(isThreeLine: true, leading: const Icon(Icons.health_and_safety_outlined),
          title: Text('${item['category']} • ${item['severity']}'), subtitle: Text('${item['description']}\nStatus: ${item['status']}\n${item['resolution_note'] ?? ''}')));
      });
    }),
  );
}

class DriverApplicationPage extends StatefulWidget {
  const DriverApplicationPage({super.key, required this.api});
  final ApiClient api;
  @override
  State<DriverApplicationPage> createState() => _DriverApplicationPageState();
}

class _DriverApplicationPageState extends State<DriverApplicationPage> {
  final formKey = GlobalKey<FormState>();
  final licenseNumber = TextEditingController();
  final licenseClass = TextEditingController();
  final experience = TextEditingController(text: '0');
  final phone = TextEditingController();
  final notes = TextEditingController();
  DateTime expiryDate = DateTime.now().add(const Duration(days: 365));
  bool busy = false;
  String? message;
  String? error;
  Map<String, dynamic>? existing;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _loadApplication();
  }

  Future<void> _loadApplication() async {
    try {
      final result = await widget.api.myDriverApplication();
      if (mounted) setState(() { existing = result; loading = false; });
    } catch (e) {
      if (mounted) setState(() { error = widget.api.errorMessage(e); loading = false; });
    }
  }

  Future<void> _chooseExpiry() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: expiryDate,
      firstDate: DateTime.now().add(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (selected != null && mounted) setState(() => expiryDate = selected);
  }

  Future<void> _submit() async {
    if (!formKey.currentState!.validate()) return;
    setState(() { busy = true; error = null; message = null; });
    try {
      final result = await widget.api.submitDriverApplication({
        'license_number': licenseNumber.text.trim(),
        'license_class': licenseClass.text.trim(),
        'license_expiry_date': expiryDate.toIso8601String().substring(0, 10),
        'experience_years': int.parse(experience.text.trim()),
        'contact_phone': phone.text.trim(),
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
      });
      if (mounted) setState(() {
        existing = result;
        message = 'Application submitted. It will remain pending until an administrator reviews your licence details.';
      });
    } catch (e) {
      if (mounted) setState(() => error = widget.api.errorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _field(TextEditingController controller, String label, {
    TextInputType type = TextInputType.text,
    String? Function(String?)? validator,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      keyboardType: type,
      maxLines: lines,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      validator: validator ?? (value) => value == null || value.trim().isEmpty ? 'Required' : null,
    ),
  );

  @override
  void dispose() {
    licenseNumber.dispose(); licenseClass.dispose(); experience.dispose();
    phone.dispose(); notes.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.driverApplication)),
    body: loading
      ? const Center(child: CircularProgressIndicator())
      : existing != null
        ? ListView(padding: const EdgeInsets.all(20), children: [
            const Icon(Icons.assignment_turned_in_outlined, size: 52, color: Color(0xff0F6F3A)),
            const SizedBox(height: 12),
            Text('${AppLocalizations.of(context)!.applicationStatus}: ${existing!['status']}', style: Theme.of(context).textTheme.titleLarge),
            Text('${AppLocalizations.of(context)!.drivingLicence}: ${existing!['license_number']} • ${AppLocalizations.of(context)!.licenceClass} ${existing!['license_class']}'),
            Text('${AppLocalizations.of(context)!.drivingExperience}: ${existing!['experience_years']} ${AppLocalizations.of(context)!.yearsLabel}'),
            if (existing!['review_note'] != null) Text('${AppLocalizations.of(context)!.administratorNote}: ${existing!['review_note']}'),
            const SizedBox(height: 12),
            Text(AppLocalizations.of(context)!.driverApplicationAlreadyFiled),
          ])
        : Form(
            key: formKey,
            child: ListView(padding: const EdgeInsets.all(20), children: [
              Text(AppLocalizations.of(context)!.applyToDriveWithEthioBus, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(AppLocalizations.of(context)!.driverApplicationReviewNotice),
              const SizedBox(height: 18),
              _field(licenseNumber, AppLocalizations.of(context)!.drivingLicenceNumber),
              _field(licenseClass, AppLocalizations.of(context)!.licenceClassExample),
              OutlinedButton.icon(
                onPressed: _chooseExpiry,
                icon: const Icon(Icons.calendar_month),
                label: Text('${AppLocalizations.of(context)!.licenceExpiry}: ${expiryDate.toIso8601String().substring(0, 10)}'),
              ),
              const SizedBox(height: 12),
              _field(experience, AppLocalizations.of(context)!.drivingExperienceYears, type: TextInputType.number,
                validator: (value) {
                  final n = int.tryParse(value ?? '');
                  return n == null || n < 0 || n > 60 ? AppLocalizations.of(context)!.enterExperienceRange : null;
                }),
              _field(phone, AppLocalizations.of(context)!.contactPhone,  type: TextInputType.phone),
              _field(notes, AppLocalizations.of(context)!.additionalInformationOptional, lines: 3,
                validator: (_) => null),
              if (error != null) Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(error!, style: const TextStyle(color: Colors.red)),
              ),
              FilledButton.icon(
                onPressed: busy ? null : _submit,
                icon: const Icon(Icons.send),
                label: Text(busy ? AppLocalizations.of(context)!.incidentSubmitting : AppLocalizations.of(context)!.submitForReview),
              ),
              if (message != null) Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(message!, style: const TextStyle(color: Color(0xff0F6F3A))),
              ),
            ]),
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
