import 'dart:async';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _RubiOperatorMark extends StatelessWidget {
  const _RubiOperatorMark({this.size = 56});
  final double size;
  @override Widget build(BuildContext context) => Container(width: size, height: size, decoration: BoxDecoration(color: const Color(0xffEAF6EF), borderRadius: BorderRadius.circular(size * .30)), child: Icon(Icons.route_rounded, size: size * .62, color: const Color(0xff16834A)));
}

const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8000/api/v1',
);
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

const brandGreen = Color(0xff16834A);
const operatorAuthRedirectUrl = 'et.ethiobus.staging.operator://auth-callback';
final operatorNavigatorKey = GlobalKey<NavigatorState>();

String friendlyApiError(Object error) {
  if (error is DioException) {
    final status = error.response?.statusCode;
    final data = error.response?.data;
    final detail = data is Map ? (data['detail'] ?? data['error']) : null;
    if (detail is String && detail.isNotEmpty) {
      return status == null ? detail : 'HTTP $status: $detail';
    }
    if (status != null) return 'HTTP $status: ${error.message ?? 'Request failed'}';
  }
  return error.toString();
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
    runApp(const ConfigurationApp());
    return;
  }
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  try { await Firebase.initializeApp(); } catch (_) { /* In-app inbox remains available. */ }
  runApp(const OperatorApp());
}

class ConfigurationApp extends StatelessWidget {
  const ConfigurationApp({super.key});
  @override
  Widget build(BuildContext context) => const MaterialApp(
home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Configure SUPABASE_URL, SUPABASE_ANON_KEY and API_BASE_URL using --dart-define.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}

class OperatorApi {
  final Dio dio = Dio(BaseOptions(
    baseUrl: apiBaseUrl,
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
  ));

  Future<void> _authorize() async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) throw Exception('Your session expired. Please sign in again.');
    dio.options.headers['Authorization'] = 'Bearer $token';
  }

  Future<Map<String, dynamic>> submitOperatorApplication(Map<String, dynamic> data) async {
    await _authorize();
    final response = await dio.post('/operator-applications', data: data);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>?> myOperatorApplication() async {
    await _authorize();
    final response = await dio.get('/operator-applications/mine');
    final value = response.data['application'];
    return value == null ? null : Map<String, dynamic>.from(value as Map);
  }

  Future<List<dynamic>> notifications() async { await _authorize(); final r = await dio.get('/notifications', queryParameters: {'limit': 50}); return List<dynamic>.from(r.data['items']); }
  Future<void> markNotificationRead(String id) async { await _authorize(); await dio.patch('/notifications/$id/read'); }
  Future<void> registerDevice(String token) async { await _authorize(); await dio.post('/notifications/devices', data: {'token': token, 'platform': 'android', 'device_label': 'Ethio Bus operator'}); }
  Future<void> unregisterDevice(String token) async { await _authorize(); await dio.delete('/notifications/devices', queryParameters: {'token': token}); }

  Future<List<Map<String, dynamic>>> overview() async {
    await _authorize();
    final response = await dio.get('/crew/operator/overview');
    return (response.data['operators'] as List<dynamic>)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }


  Future<List<dynamic>> sharedRideOversight() async {
    await _authorize();
    final response = await dio.get('/shared-rides/oversight/operator');
    return List<dynamic>.from(response.data['items']);
  }

  Future<Map<String, dynamic>> schedulingOptions() async {
    await _authorize();
    final response = await dio.get('/crew/operator/scheduling-options');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> createTrip({
    required String routeId,
    required String vehicleId,
    required String driverUserId,
    required DateTime departureAt,
    DateTime? arrivalEstimateAt,
    required int fareMinor,
    required List<String> seatCodes,
  }) async {
    await _authorize();
    final response = await dio.post('/crew/operator/trips', data: {
      'route_id': routeId,
      'vehicle_id': vehicleId,
      'driver_user_id': driverUserId,
      'departure_at': departureAt.toUtc().toIso8601String(),
      'arrival_estimate_at': arrivalEstimateAt?.toUtc().toIso8601String(),
      'fare_minor': fareMinor,
      'seat_codes': seatCodes,
    });
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> tripManifest(String tripId) async {
    await _authorize();
    final response = await dio.get('/crew/operator/trips/$tripId/manifest');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> tripLocation(String tripId) async {
    await _authorize();
    final response = await dio.get('/crew/operator/trips/$tripId/location');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> scan(String payload) async {
    await _authorize();
    final response = await dio.post('/tickets/scan', data: {
      'qr_payload': payload,
      'device_id': 'operator-mobile-scanner',
    });
    return Map<String, dynamic>.from(response.data as Map);
  }
  Future<List<dynamic>> incidents() async {
    await _authorize();
    final response = await dio.get('/incidents/operator');
    return List<dynamic>.from(response.data['items']);
  }

  Future<void> acknowledgeIncident(String incidentId) async {
    await _authorize();
    await dio.patch('/incidents/$incidentId/acknowledge');
  }

  Future<List<dynamic>> bankTransfers({String status = 'pending'}) async {
    await _authorize();
    final response = await dio.get('/payments/operator/bank-transfers', queryParameters: {'status': status});
    return List<dynamic>.from(response.data['items']);
  }

  Future<List<dynamic>> walletDeposits() async {
    await _authorize();
    final response = await dio.get('/wallet/deposits/pending');
    return List<dynamic>.from(response.data['items']);
  }

  Future<void> reviewWalletDeposit(String id, String action, String note) async {
    await _authorize();
    await dio.post('/wallet/deposits/$id/review', data: {'action': action, 'review_note': note});
  }

  Future<void> reviewBankTransfer(String id, String decision, String note) async {
    await _authorize();
    await dio.patch('/payments/operator/bank-transfers/$id', data: {
      'decision': decision,
      'review_note': note,
    });
  }

}

class OperatorApp extends StatefulWidget {
  const OperatorApp({super.key});
  @override
  State<OperatorApp> createState() => _OperatorAppState();
}

class _OperatorAppState extends State<OperatorApp> {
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
  @override
  void initState() {
    super.initState();
    _loadLocale();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        navigatorKey: operatorNavigatorKey,
        title: 'Ethio Bus Operator',
        debugShowCheckedModeBanner: false,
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
                  final navigatorContext = operatorNavigatorKey.currentState?.overlay?.context;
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
        home: const OperatorAuthRouter(),
      );
}

class OperatorAuthRouter extends StatefulWidget {
  const OperatorAuthRouter({super.key});
  @override
  State<OperatorAuthRouter> createState() => _OperatorAuthRouterState();
}

class _OperatorAuthRouterState extends State<OperatorAuthRouter> {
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
      _hasSession ? const OperatorHome() : const OperatorSignIn();
}

class OperatorSignIn extends StatefulWidget {
  const OperatorSignIn({super.key});
  @override
  State<OperatorSignIn> createState() => _OperatorSignInState();
}

class _OperatorSignInState extends State<OperatorSignIn> {
  final email = TextEditingController(), phone = TextEditingController(), password = TextEditingController();
  bool busy = false, usePhone = false;
  String? error;
  String get normalizedPhone {
    var value = phone.text.trim().replaceAll(RegExp(r'[\s()-]'), '');
    if (value.startsWith('0')) value = '+251' + value.substring(1);
    if (value.startsWith('251')) value = '+$value';
    return value;
  }
  Future<void> signIn() async {
    if (usePhone && !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(normalizedPhone)) {
      setState(() => error = 'Enter a valid number, e.g. +251912345678.');
      return;
    }
    if (!usePhone && !email.text.trim().contains('@')) { setState(() => error = 'Enter a valid email address.'); return; }
    setState(() { busy = true; error = null; });
    try {
      if (usePhone) {
        await authenticateWithPhonePassword(phone: normalizedPhone, password: password.text, createAccount: false);
      } else {
        await Supabase.instance.client.auth.signInWithPassword(email: email.text.trim(), password: password.text);
      }
    } catch (exception) {
      if (mounted) setState(() => error = exception.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  @override void dispose() { email.dispose(); phone.dispose(); password.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Scaffold(
    body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.directions_bus_filled, size: 64, color: brandGreen),
        const SizedBox(height: 12),
        Text(AppLocalizations.of(context)!.authOperatorSignIn, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 20),
        Wrap(spacing: 8, children: [
          ChoiceChip(label: Text(AppLocalizations.of(context)!.authEmail), selected: !usePhone, onSelected: busy ? null : (_) => setState(() { usePhone = false; error = null; })),
          ChoiceChip(label: Text(AppLocalizations.of(context)!.authPhoneNumber), selected: usePhone, onSelected: busy ? null : (_) => setState(() { usePhone = true; error = null; })),
        ]),
        const SizedBox(height: 12),
        if (usePhone) TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.authPhoneNumber, hintText: AppLocalizations.of(context)!.authPhoneHint, border: OutlineInputBorder()))
        else TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.authEmail, border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: password, obscureText: true, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.authPassword, border: OutlineInputBorder()), onSubmitted: (_) => busy ? null : signIn()),
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(error!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center),
        ],
        const SizedBox(height: 18),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: busy ? null : signIn, child: Text(busy ? AppLocalizations.of(context)!.authPleaseWait : AppLocalizations.of(context)!.authSignIn))),
        TextButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OperatorApplicationPage())), icon: const Icon(Icons.business_outlined), label: Text(AppLocalizations.of(context)!.authRegisterAssociation)),
      ]),
    ))),
  );
}

class OperatorApplicationPage extends StatefulWidget {
  const OperatorApplicationPage({super.key});
  @override State<OperatorApplicationPage> createState() => _OperatorApplicationPageState();
}

class _OperatorApplicationPageState extends State<OperatorApplicationPage> {
  final formKey = GlobalKey<FormState>();
  final email = TextEditingController(), password = TextEditingController();
  final legal = TextEditingController(), display = TextEditingController();
  final registration = TextEditingController(), phone = TextEditingController(), notes = TextEditingController();
  final otp = TextEditingController();
  bool creating = false, busy = false, usePhoneAccount = false, awaitingPhoneOtp = false;
  String? message, error;
  final api = OperatorApi();

  String get normalizedPhone {
    var value = phone.text.trim().replaceAll(RegExp(r'[\s()-]'), '');
    if (value.startsWith('0')) value = '+251' + value.substring(1);
    if (value.startsWith('251')) value = '+$value';
    return value;
  }

  @override
  void initState() {
    super.initState();
    email.text = Supabase.instance.client.auth.currentUser?.email ?? '';
  }

  Future<void> createAccount() async {
    if (password.text.length < 8) {
      setState(() => error = 'Use at least 8 characters.');
      return;
    }
    if (usePhoneAccount && !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(normalizedPhone)) {
      setState(() => error = 'Enter a valid number, e.g. +251912345678 or 0912345678.');
      return;
    }
    if (!usePhoneAccount && !email.text.trim().contains('@')) {
      setState(() => error = 'Enter a valid representative email.');
      return;
    }
    setState(() { creating = true; error = null; message = null; });
    try {
      if (usePhoneAccount) {
        await authenticateWithPhonePassword(phone: normalizedPhone, password: password.text, createAccount: true);
        if (mounted) setState(() => message = 'Phone/password account created. Your phone number is not verified. Complete the association details and submit for administrator review.');
      } else {
        final signup = await Supabase.instance.client.auth.signUp(
          email: email.text.trim(),
          password: password.text,
          emailRedirectTo: operatorAuthRedirectUrl,
        );
        if (signup.session == null) {
          setState(() => message = 'Account created. Verify your email, then sign in and return here to submit your application.');
        } else {
          setState(() => message = 'Account created. Complete the association details and submit below.');
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => creating = false);
    }
  }

  Future<void> verifyPhoneOtp() async {
    if (otp.text.trim().length < 4) {
      setState(() => error = 'Enter the SMS verification code.');
      return;
    }
    setState(() { creating = true; error = null; });
    try {
      await Supabase.instance.client.auth.verifyOTP(
        phone: normalizedPhone,
        token: otp.text.trim(),
        type: OtpType.sms,
      );
      if (mounted) {
        setState(() {
          awaitingPhoneOtp = false;
          message = 'Phone verified. Complete the association details and submit for administrator review.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => creating = false);
    }
  }

  Future<void> resendPhoneOtp() async {
    setState(() { creating = true; error = null; });
    try {
      await Supabase.instance.client.auth.resend(type: OtpType.sms, phone: normalizedPhone);
      if (mounted) setState(() => message = 'A new SMS code was sent.');
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => creating = false);
    }
  }

  Future<void> submit() async {
    if (!formKey.currentState!.validate()) return;
    setState(() { busy = true; error = null; message = null; });
    try {
      final response = await api.submitOperatorApplication({
        'legal_name': legal.text.trim(),
        'display_name': display.text.trim(),
        'registration_number': registration.text.trim().isEmpty ? null : registration.text.trim(),
        'contact_phone': phone.text.trim(),
        'contact_email': email.text.trim(),
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
      });
      setState(() => message = 'Application submitted successfully. Reference: ${response['id']}. Status: pending administrator review.');
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(TextEditingController controller, String label, {
    bool required = true,
    TextInputType type = TextInputType.text,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      keyboardType: type,
      maxLines: lines,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      validator: (value) => required && (value == null || value.trim().length < 2)
          ? 'Please enter $label'
          : null,
    ),
  );

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    legal.dispose();
    display.dispose();
    registration.dispose();
    phone.dispose();
    notes.dispose();
    otp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.associationRegistrationTitle)),
    body: Form(
      key: formKey,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Center(child: Padding(padding: EdgeInsets.only(bottom: 12), child: _RubiOperatorMark(size: 60))),
          Text(AppLocalizations.of(context)!.registerTransportAssociation, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 6),
          Text(AppLocalizations.of(context)!.operatorRepresentativeAccountNotice),
          const SizedBox(height: 18),
          if (Supabase.instance.client.auth.currentSession == null) ...[
            if (!awaitingPhoneOtp) ...[
              Wrap(spacing: 8, children: [
                ChoiceChip(
                  label: Text(AppLocalizations.of(context)!.emailAccount),
                  selected: !usePhoneAccount,
                  onSelected: creating ? null : (_) => setState(() {
                    usePhoneAccount = false;
                    error = null;
                    message = null;
                  }),
                ),
                ChoiceChip(
                  label: Text(AppLocalizations.of(context)!.phoneAccount),
                  selected: usePhoneAccount,
                  onSelected: creating ? null : (_) => setState(() {
                    usePhoneAccount = true;
                    error = null;
                    message = null;
                  }),
                ),
              ]),
              const SizedBox(height: 12),
              if (usePhoneAccount)
                field(phone, AppLocalizations.of(context)!.representativePhone, type: TextInputType.phone)
              else
                field(email, AppLocalizations.of(context)!.representativeEmail, type: TextInputType.emailAddress),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  controller: password,
                  obscureText: true,
                  decoration: InputDecoration(labelText: AppLocalizations.of(context)!.accountPassword, border: const OutlineInputBorder()),
                  validator: (value) => value == null || value.length < 8 ? AppLocalizations.of(context)!.passwordMinimumLength : null,
                ),
              ),
              FilledButton(
                onPressed: creating ? null : () async {
                  if (formKey.currentState!.validate()) await createAccount();
                },
                child: Text(creating ? AppLocalizations.of(context)!.authPleaseWait : AppLocalizations.of(context)!.createRepresentativeAccount),
              ),
            ] else ...[
              Text('${AppLocalizations.of(context)!.enterSmsCodeSentTo} $normalizedPhone.'),
              TextFormField(
                controller: otp,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: AppLocalizations.of(context)!.smsVerificationCode, border: const OutlineInputBorder()),
              ),
              FilledButton(
                onPressed: creating ? null : verifyPhoneOtp,
                child: Text(creating ? AppLocalizations.of(context)!.authPleaseWait : AppLocalizations.of(context)!.authVerifyPhone),
              ),
              TextButton(onPressed: creating ? null : resendPhoneOtp, child: Text(AppLocalizations.of(context)!.resendCode)),
            ],
            const SizedBox(height: 8),
            Text(AppLocalizations.of(context)!.associationPendingReviewNotice),
          ] else ...[
            field(email, AppLocalizations.of(context)!.representativeEmail, required: false, type: TextInputType.emailAddress),
          ],
          const Divider(height: 28),
          field(legal, AppLocalizations.of(context)!.associationLegalName),
          field(display, AppLocalizations.of(context)!.associationDisplayName),
          field(registration, AppLocalizations.of(context)!.registrationNumber, required: false),
          field(phone, AppLocalizations.of(context)!.representativeContactPhone, type: TextInputType.phone),
          field(notes, AppLocalizations.of(context)!.additionalInformationOptional, required: false, lines: 3),
          FilledButton.icon(
            onPressed: busy || Supabase.instance.client.auth.currentSession == null ? null : submit,
            icon: const Icon(Icons.send),
            label: Text(busy ? AppLocalizations.of(context)!.authPleaseWait : AppLocalizations.of(context)!.submitAssociationApplication),
          ),
          if (message != null)
            Padding(padding: const EdgeInsets.only(top: 14), child: Text(message!, style: const TextStyle(color: brandGreen))),
          if (error != null)
            Padding(padding: const EdgeInsets.only(top: 14), child: Text(error!, style: const TextStyle(color: Colors.red))),
        ],
      ),
    ),
  );
}

class OperatorHome extends StatefulWidget {
  const OperatorHome({super.key});
  @override
  State<OperatorHome> createState() => _OperatorHomeState();
}

class _OperatorHomeState extends State<OperatorHome> {
  final api = OperatorApi();
  late Future<List<Map<String, dynamic>>> future = api.overview();
  StreamSubscription<String>? _pushTokenSubscription;
  @override void initState() { super.initState(); _setupPush(); }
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

  void refresh() => setState(() => future = api.overview());

  Future<void> signOut() async {
    try { final token = await FirebaseMessaging.instance.getToken(); if (token != null) await api.unregisterDevice(token); } catch (_) {}
    await Supabase.instance.client.auth.signOut();
    // The root auth-state listener owns navigation after sign-out.
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          leading: const Padding(padding: EdgeInsets.all(12), child: _RubiOperatorMark(size: 28)),
          title: Text(AppLocalizations.of(context)!.operatorWorkspace),
          actions: [
            IconButton(
              tooltip: AppLocalizations.of(context)!.notificationsTitle,
              icon: const Icon(Icons.notifications_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => OperatorAppNotificationsPage(api: api)),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: AppLocalizations.of(context)!.settings,
              icon: const Icon(Icons.more_vert),
              onSelected: (action) async {
                switch (action) {
                  case 'association':
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => const OperatorApplicationPage()));
                    break;
                  case 'shared_rides':
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorSharedRideOversightPage(api: api)));
                    break;
                  case 'safety':
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorIncidentsPage(api: api)));
                    break;
                  case 'bank_transfers':
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorBankTransfersPage(api: api)));
                    break;
                  case 'wallet':
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorWalletDepositsPage(api: api)));
                    break;
                  case 'schedule':
                    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => OperatorScheduleTripPage(api: api)));
                    if (saved == true && mounted) refresh();
                    break;
                  case 'refresh':
                    refresh();
                    break;
                  case 'sign_out':
                    await signOut();
                    break;
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'association',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.business_outlined),
                    title: Text(AppLocalizations.of(context)!.operatorAssociationRegistration),
                  ),
                ),
                PopupMenuItem(
                  value: 'shared_rides',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.people_alt_outlined),
                    title: Text(AppLocalizations.of(context)!.sharedRideOversightTitle),
                  ),
                ),
                PopupMenuItem(
                  value: 'safety',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.health_and_safety_outlined),
                    title: Text(AppLocalizations.of(context)!.operatorSafetyIncidents),
                  ),
                ),
                PopupMenuItem(
                  value: 'bank_transfers',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.account_balance_outlined),
                    title: Text(AppLocalizations.of(context)!.operatorBankTransferReview),
                  ),
                ),
                PopupMenuItem(
                  value: 'wallet',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: Text(AppLocalizations.of(context)!.walletDepositReviewTitle),
                  ),
                ),
                PopupMenuItem(
                  value: 'schedule',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.add_road),
                    title: Text(AppLocalizations.of(context)!.operatorScheduleTrip),
                  ),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'refresh',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.refresh),
                    title: Text(AppLocalizations.of(context)!.operatorRefreshFleet),
                  ),
                ),
                PopupMenuItem(
                  value: 'sign_out',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.logout),
                    title: Text(AppLocalizations.of(context)!.operatorSignOut),
                  ),
                ),
              ],
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorScanner(api: api))),
          icon: const Icon(Icons.qr_code_scanner), label: Text(AppLocalizations.of(context)!.operatorScanTicket),
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return _ErrorPanel(
              message: 'Could not load your fleet. ${friendlyApiError(snapshot.error!)}', onRetry: refresh,
            );
            final operators = snapshot.data ?? [];
            if (operators.isEmpty) return _EmptyPanel(
              icon: Icons.directions_bus_outlined,
              title: AppLocalizations.of(context)!.operatorNoOrganization,
              detail: AppLocalizations.of(context)!.operatorAskAdminLink,
            );
            final vehicles = operators.fold<int>(0, (sum, op) => sum + (op['vehicles'] as List).length);
            final trips = operators.fold<int>(0, (sum, op) => sum + (op['vehicles'] as List).fold<int>(0, (n, vehicle) => n + (vehicle['trips'] as List).length));
            return RefreshIndicator(
              onRefresh: () async => refresh(),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
                Container(
                  margin: const EdgeInsets.fromLTRB(0, 4, 0, 4),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface.withOpacity(0.82),
                          borderRadius: BorderRadius.circular(17),
                        ),
                        child: Icon(
                          Icons.directions_bus_filled_outlined,
                          size: 29,
                          color: Theme.of(context).colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLocalizations.of(context)!.fleetOverview,
                              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                color: Theme.of(context).colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              AppLocalizations.of(context)!.fleetOverviewDescription,
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: Theme.of(context).colorScheme.onPrimaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      final saved = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(builder: (_) => OperatorScheduleTripPage(api: api)),
                      );
                      if (saved == true && mounted) refresh();
                    },
                    icon: const Icon(Icons.add_road),
                    label: Text(AppLocalizations.of(context)!.operatorScheduleNewTrip),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: _MetricCard(label: AppLocalizations.of(context)!.operatorOrganizations, value: '${operators.length}', icon: Icons.business_outlined)),
                  const SizedBox(width: 10),
                  Expanded(child: _MetricCard(label: AppLocalizations.of(context)!.operatorVehicles, value: '$vehicles', icon: Icons.directions_bus_outlined)),
                  const SizedBox(width: 10),
                  Expanded(child: _MetricCard(label: AppLocalizations.of(context)!.operatorTrips, value: '$trips', icon: Icons.route_outlined)),
                ]),
                const SizedBox(height: 20),
                Card(
                  elevation: 0,
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.calendar_month_outlined),
                        title: Text(AppLocalizations.of(context)!.operatorScheduleTrip),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          final saved = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(builder: (_) => OperatorScheduleTripPage(api: api)),
                          );
                          if (saved == true && mounted) refresh();
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.people_alt_outlined),
                        title: Text(AppLocalizations.of(context)!.sharedRideOversightTitle),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => OperatorSharedRideOversightPage(api: api)),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.account_balance_outlined),
                        title: Text(AppLocalizations.of(context)!.operatorBankTransferReview),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => OperatorBankTransfersPage(api: api)),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.account_balance_wallet_outlined),
                        title: Text(AppLocalizations.of(context)!.walletDepositReviewTitle),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => OperatorWalletDepositsPage(api: api)),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.health_and_safety_outlined),
                        title: Text(AppLocalizations.of(context)!.operatorSafetyIncidents),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => OperatorIncidentsPage(api: api)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                ...operators.map((operator) => _OperatorCard(operator: operator, onTripTap: (trip) {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorTripDetail(api: api, trip: trip)));
                })),
              ]),
            );
          },
        ),
      );
}


class OperatorSharedRideOversightPage extends StatefulWidget {
  const OperatorSharedRideOversightPage({super.key, required this.api});
  final OperatorApi api;
  @override State<OperatorSharedRideOversightPage> createState() => _OperatorSharedRideOversightPageState();
}

class _OperatorSharedRideOversightPageState extends State<OperatorSharedRideOversightPage> {
  late Future<List<dynamic>> future = widget.api.sharedRideOversight();
  Future<void> refresh() async { final next = widget.api.sharedRideOversight(); setState(() => future = next); await next; }
  String money(dynamic minor, dynamic currency) {
    final amount = (minor is num ? minor : 0) / 100;
    return '${currency ?? 'ETB'} ${amount.toStringAsFixed(2)}';
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.sharedRideOversightTitle), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      final l10n = AppLocalizations.of(context)!;
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [Text('${l10n.sharedRideLoadError}: ${friendlyApiError(snapshot.error!)}'), TextButton(onPressed: refresh, child: Text(l10n.sharedRideTryAgain))])));
      final rides = snapshot.data ?? [];
      if (rides.isEmpty) return Center(child: Text(l10n.sharedRideEmpty));
      return RefreshIndicator(onRefresh: refresh, child: ListView.separated(
        padding: const EdgeInsets.all(12), itemCount: rides.length, separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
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
            Text('${l10n.sharedRideDriver}: ${ride['driver_name'] ?? 'Not available'} • ${l10n.sharedRideVehicle}: ${ride['plate_number'] ?? '—'}'),
            Text('${l10n.sharedRideDeparture}: ${departure == null ? '—' : DateFormat.yMMMd().add_jm().format(departure)}'),
            const SizedBox(height: 8),
            Wrap(spacing: 12, runSpacing: 6, children: [Text('${l10n.sharedRideRequestCount}: ${ride['request_count'] ?? 0}'), Text('${l10n.sharedRideWaitingRequests}: ${ride['pending_requests'] ?? 0}'), Text('${l10n.sharedRideSeatsRemaining}: ${ride['seats_remaining'] ?? 0}'), Text('${l10n.sharedRideFare}: ${money(ride['fare_per_seat_minor'], ride['currency'])}')]),
          ])));
        },
      ));
    }),
  );
}
class OperatorScheduleTripPage extends StatefulWidget {
  const OperatorScheduleTripPage({super.key, required this.api});
  final OperatorApi api;
  @override State<OperatorScheduleTripPage> createState() => _OperatorScheduleTripPageState();
}

class _OperatorScheduleTripPageState extends State<OperatorScheduleTripPage> {
  late Future<Map<String, dynamic>> options = widget.api.schedulingOptions();
  String? routeId, vehicleId, driverId;
  DateTime? departure, arrival;
  final fare = TextEditingController();
  final seats = TextEditingController();
  bool saving = false;

  @override void dispose() { fare.dispose(); seats.dispose(); super.dispose(); }

  Future<void> pickDateTime({required bool isArrival}) async {
    final initial = (isArrival ? arrival : departure) ?? DateTime.now().add(const Duration(days: 1));
    final date = await showDatePicker(context: context, initialDate: initial, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 730)));
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
    if (time == null || !mounted) return;
    final value = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() { if (isArrival) { arrival = value; } else { departure = value; } });
  }

  Future<void> submit(Map<String, dynamic> data) async {
    final routes = List<Map<String, dynamic>>.from((data['routes'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
    final vehicles = List<Map<String, dynamic>>.from((data['vehicles'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
    final drivers = List<Map<String, dynamic>>.from((data['drivers'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
    final routeExists = routes.any((e) => e['id'].toString() == routeId);
    final vehicle = vehicles.where((e) => e['id'].toString() == vehicleId).isEmpty
        ? null : vehicles.firstWhere((e) => e['id'].toString() == vehicleId);
    final driverExists = drivers.any((e) => e['id'].toString() == driverId);
    final amount = double.tryParse(fare.text.trim());
    final codes = seats.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (!routeExists || vehicle == null || !driverExists || departure == null || amount == null || amount < 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.scheduleTripCompleteRequired)));
      return;
    }
    if (arrival != null && !arrival!.isAfter(departure!)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.scheduleTripArrivalAfterDeparture)));
      return;
    }
    if (codes.length != (vehicle['seat_capacity'] as num).toInt() || codes.toSet().length != codes.length || codes.any((e) => e.isEmpty || e.length > 20)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.scheduleTripSeatCountInvalid)));
      return;
    }
    setState(() => saving = true);
    try {
      await widget.api.createTrip(
        routeId: routeId!, vehicleId: vehicle['id'].toString(),
        driverUserId: driverId!, departureAt: departure!,
        arrivalEstimateAt: arrival, fareMinor: (amount * 100).round(), seatCodes: codes,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.scheduleTripSaved)));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.scheduleTripSaveFailed}: $e')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.scheduleTripTitle)),
    body: FutureBuilder<Map<String, dynamic>>(
      future: options,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return _ErrorPanel(message: '${AppLocalizations.of(context)!.scheduleTripLoadFailed} ${snapshot.error}', onRetry: () => setState(() => options = widget.api.schedulingOptions()));
        final data = snapshot.data!;
        final allRoutes = List<Map<String, dynamic>>.from((data['routes'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
        final vehicles = List<Map<String, dynamic>>.from((data['vehicles'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
        final drivers = List<Map<String, dynamic>>.from((data['drivers'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
        final routes = allRoutes.where((route) => vehicles.any((vehicle) =>
          route['operator_id'] == null || vehicle['operator_id'].toString() == route['operator_id'].toString()
        )).toList();
        if (routes.isEmpty || vehicles.isEmpty || drivers.isEmpty) return _EmptyPanel(icon: Icons.event_busy, title: AppLocalizations.of(context)!.scheduleTripRequirementsMissing, detail: AppLocalizations.of(context)!.scheduleTripRequirementsDetail);
        routeId ??= routes.first['id'].toString();
        final compatibleVehicles = () {
          final selectedRoute = routes.firstWhere((route) => route['id'].toString() == routeId);
          return vehicles.where((vehicle) => selectedRoute['operator_id'] == null || vehicle['operator_id'].toString() == selectedRoute['operator_id'].toString()).toList();
        };
        if (vehicleId == null || !compatibleVehicles().any((vehicle) => vehicle['id'].toString() == vehicleId)) {
          vehicleId = compatibleVehicles().first['id'].toString();
        }
        driverId ??= drivers.first['id'].toString();
        return ListView(padding: const EdgeInsets.all(16), children: [
          Text(AppLocalizations.of(context)!.scheduleTripIntro),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(value: routeId, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.scheduleTripRoute), items: routes.map((r) => DropdownMenuItem(value: r['id'].toString(), child: Text('${r['origin_city']} • ${r['origin_station']} → ${r['destination_city']} • ${r['destination_station']}'))).toList(), onChanged: (v) => setState(() { routeId = v; final nextRoute = routes.firstWhere((route) => route['id'].toString() == v); final nextVehicles = vehicles.where((vehicle) => nextRoute['operator_id'] == null || vehicle['operator_id'].toString() == nextRoute['operator_id'].toString()).toList(); vehicleId = nextVehicles.first['id'].toString(); })),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(value: vehicleId, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.scheduleTripVerifiedVehicle), items: compatibleVehicles().map((v) => DropdownMenuItem(value: v['id'].toString(), child: Text('${v['plate_number']} • ${v['seat_capacity']} seats'))).toList(), onChanged: (v) => setState(() => vehicleId = v)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(value: driverId, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.scheduleTripActiveDriver), items: drivers.map((d) => DropdownMenuItem(value: d['id'].toString(), child: Text(d['full_name']?.toString() ?? 'Driver'))).toList(), onChanged: (v) => setState(() => driverId = v)),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: () => pickDateTime(isArrival: false), icon: const Icon(Icons.calendar_month), label: Text(departure == null ? AppLocalizations.of(context)!.scheduleTripChooseDeparture : '${AppLocalizations.of(context)!.scheduleTripDeparture}: ${departure!.toLocal()}')),
          OutlinedButton.icon(onPressed: () => pickDateTime(isArrival: true), icon: const Icon(Icons.event_available), label: Text(arrival == null ? AppLocalizations.of(context)!.scheduleTripOptionalArrival : '${AppLocalizations.of(context)!.scheduleTripArrival}: ${arrival!.toLocal()}')),
          const SizedBox(height: 12),
          TextField(controller: fare, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: AppLocalizations.of(context)!.scheduleTripFare, hintText: '250.00')),
          const SizedBox(height: 12),
          TextField(controller: seats, maxLines: 3, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.scheduleTripSeatCodes, hintText: AppLocalizations.of(context)!.scheduleTripSeatCodesHint, helperText: AppLocalizations.of(context)!.scheduleTripSeatCodesHelper)),
          const SizedBox(height: 20),
          FilledButton.icon(onPressed: saving ? null : () => submit(data), icon: saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save), label: Text(saving ? AppLocalizations.of(context)!.scheduleTripSaving : AppLocalizations.of(context)!.scheduleTripSave)),
        ]);
      },
    ),
  );
}


class OperatorAppNotificationsPage extends StatefulWidget {
  const OperatorAppNotificationsPage({super.key, required this.api});
  final OperatorApi api;
  @override State<OperatorAppNotificationsPage> createState() => _OperatorAppNotificationsPageState();
}
class _OperatorAppNotificationsPageState extends State<OperatorAppNotificationsPage> {
  late Future<List<dynamic>> future = widget.api.notifications();
  Future<void> refresh() async { final next = widget.api.notifications(); setState(() => future = next); await next; }
  Future<void> markRead(String id) async {
    try { await widget.api.markNotificationRead(id); await refresh(); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.notificationUpdateFailed}: $e'))); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.notificationsTitle), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${AppLocalizations.of(context)!.notificationLoadFailed}: ${snapshot.error}')));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.noNotifications));
      return RefreshIndicator(onRefresh: refresh, child: ListView.separated(
        padding: const EdgeInsets.all(12), itemCount: items.length, separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final item = Map<String,dynamic>.from(items[index] as Map);
          final unread = item['read_at'] == null;
          return ListTile(leading: Icon(unread ? Icons.notifications_active : Icons.notifications_none, color: unread ? Colors.green : null),
            title: Text(item['title']?.toString() ?? AppLocalizations.of(context)!.appTitle, style: TextStyle(fontWeight: unread ? FontWeight.bold : FontWeight.normal)),
            subtitle: Text(item['body']?.toString() ?? ''),
            trailing: unread ? TextButton(onPressed: () => markRead(item['id'].toString()), child: Text(AppLocalizations.of(context)!.markRead)) : const Icon(Icons.check, size: 18),
          );
        },
      ));
    }),
  );
}

class _OperatorCard extends StatelessWidget {
  const _OperatorCard({required this.operator, required this.onTripTap});
  final Map<String, dynamic> operator;
  final ValueChanged<Map<String, dynamic>> onTripTap;

  @override
  Widget build(BuildContext context) {
    final vehicles = (operator['vehicles'] as List<dynamic>).cast<Map<String, dynamic>>();
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: true,
        leading: const CircleAvatar(backgroundColor: Color(0xffE7F4EB), child: Icon(Icons.business, color: brandGreen)),
        title: Text(operator['display_name']?.toString() ?? AppLocalizations.of(context)!.operatorLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${AppLocalizations.of(context)!.operatorStatus}: ${operator['status']} • ${vehicles.length} ${AppLocalizations.of(context)!.vehicleCount}'),
        children: vehicles.isEmpty
            ? [ListTile(title: Text(AppLocalizations.of(context)!.noVehiclesRegistered))]
            : vehicles.map((vehicle) => _VehicleTile(vehicle: vehicle, onTripTap: onTripTap)).toList(),
      ),
    );
  }
}

class _VehicleTile extends StatelessWidget {
  const _VehicleTile({required this.vehicle, required this.onTripTap});
  final Map<String, dynamic> vehicle;
  final ValueChanged<Map<String, dynamic>> onTripTap;
  @override
  Widget build(BuildContext context) {
    final trips = (vehicle['trips'] as List<dynamic>).cast<Map<String, dynamic>>();
    return ExpansionTile(
      tilePadding: const EdgeInsets.only(left: 24, right: 16),
      leading: const Icon(Icons.directions_bus_outlined),
      title: Text(vehicle['plate_number']?.toString() ?? AppLocalizations.of(context)!.vehicleLabel),
      subtitle: Text('${vehicle['vehicle_type']} • ${vehicle['seat_capacity']} ${AppLocalizations.of(context)!.seatCountLabel} • ${vehicle['status']}'),
      children: trips.isEmpty
          ? [ListTile(title: Text(AppLocalizations.of(context)!.noTripsScheduledForVehicle))]
          : trips.map((trip) => ListTile(
              leading: const Icon(Icons.route, color: brandGreen),
              title: Text('${trip['origin_city'] ?? AppLocalizations.of(context)!.originLabel} → ${trip['destination_city'] ?? AppLocalizations.of(context)!.destinationLabel}'),
              subtitle: Text('${_date(trip['departure_at'])}\n${AppLocalizations.of(context)!.driverLabel}: ${trip['driver_name'] ?? AppLocalizations.of(context)!.notAssigned}'),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_right),
              onTap: () => onTripTap({...trip, 'plate_number': vehicle['plate_number'], 'vehicle_type': vehicle['vehicle_type']}),
            )).toList(),
    );
  }
}

class OperatorTripDetail extends StatefulWidget {
  const OperatorTripDetail({super.key, required this.api, required this.trip});
  final OperatorApi api;
  final Map<String, dynamic> trip;
  @override
  State<OperatorTripDetail> createState() => _OperatorTripDetailState();
}

class _OperatorTripDetailState extends State<OperatorTripDetail> {
  late Future<Map<String, dynamic>> future = widget.api.tripManifest(widget.trip['id'].toString());
  void refresh() => setState(() => future = widget.api.tripManifest(widget.trip['id'].toString()));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(AppLocalizations.of(context)!.tripOperationsTitle), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
        body: FutureBuilder<Map<String, dynamic>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return _ErrorPanel(message: '${AppLocalizations.of(context)!.tripManifestLoadFailed}: ${snapshot.error}', onRetry: refresh);
            final data = snapshot.data!;
            final trip = Map<String, dynamic>.from(data['trip'] as Map);
            final passengers = (data['passengers'] as List<dynamic>).cast<Map<String, dynamic>>();
            final total = data['total_confirmed'] as int? ?? passengers.length;
            final boarded = data['boarded'] as int? ?? 0;
            return RefreshIndicator(onRefresh: () async => refresh(), child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('${trip['origin_city']} → ${trip['destination_city']}', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  Chip(label: Text(trip['trip_status']?.toString() ?? 'unknown')),
                  Chip(avatar: const Icon(Icons.directions_bus, size: 16), label: Text(trip['plate_number']?.toString() ?? 'Vehicle')),
                ]),
                const SizedBox(height: 8),
                _InfoLine(icon: Icons.schedule, text: 'Departure: ${_date(trip['departure_at'])}'),
                _InfoLine(icon: Icons.person_outline, text: 'Driver: ${trip['driver_name'] ?? 'Not assigned'}'),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: _MetricCard(label: AppLocalizations.of(context)!.confirmedLabel, value: '$total', icon: Icons.people_alt_outlined)),
                  const SizedBox(width: 10),
                  Expanded(child: _MetricCard(label: AppLocalizations.of(context)!.boardedLabel, value: '$boarded', icon: Icons.how_to_reg_outlined)),
                  const SizedBox(width: 10),
                  Expanded(child: _MetricCard(label: AppLocalizations.of(context)!.remainingLabel, value: '${total - boarded}', icon: Icons.event_seat_outlined)),
                ]),
                const SizedBox(height: 20),
                OutlinedButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => OperatorTripMapPage(api: widget.api, tripId: widget.trip['id'].toString()))), icon: const Icon(Icons.map_outlined), label: Text(AppLocalizations.of(context)!.openLiveFleetMap)),
                const SizedBox(height: 12),
                Text(AppLocalizations.of(context)!.passengerManifestTitle, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                if (passengers.isEmpty) _EmptyPanel(
                  icon: Icons.people_outline, title: AppLocalizations.of(context)!.noConfirmedPassengers, detail: AppLocalizations.of(context)!.confirmedBookingsAppearHere,
                ) else ...passengers.map((passenger) => _PassengerTile(passenger: passenger)),
                const SizedBox(height: 12),
                Text(AppLocalizations.of(context)!.operatorReadOnlyBoardingNotice, style: const TextStyle(color: Colors.black54)),
              ],
            ));
          },
        ),
      );
}

class _PassengerTile extends StatelessWidget {
  const _PassengerTile({required this.passenger});
  final Map<String, dynamic> passenger;
  @override
  Widget build(BuildContext context) {
    final status = passenger['ticket_status']?.toString() ?? 'not_issued';
    final boarded = status == 'boarded';
    return Card(
      child: ListTile(
        leading: CircleAvatar(child: Text(passenger['seat_code']?.toString() ?? '—')),
        title: Text(passenger['passenger_name']?.toString() ?? 'Passenger'),
        subtitle: Text('${passenger['passenger_phone'] ?? 'No phone'} • Ticket: ${passenger['public_ticket_code'] ?? status}'),
        isThreeLine: true,
        trailing: Icon(boarded ? Icons.check_circle : status == 'revoked' ? Icons.block : Icons.confirmation_number_outlined,
          color: boarded ? Colors.green : status == 'revoked' ? Colors.red : Colors.orange),
      ),
    );
  }
}

class OperatorScanner extends StatefulWidget {
  const OperatorScanner({super.key, required this.api});
  final OperatorApi api;
  @override
  State<OperatorScanner> createState() => _OperatorScannerState();
}

class _OperatorScannerState extends State<OperatorScanner> {
  final controller = MobileScannerController();
  bool busy = false;
  String message = 'Scan a passenger ticket QR.';
  Color messageColor = Colors.black;

  Future<void> detect(BarcodeCapture capture) async {
    if (busy || capture.barcodes.isEmpty) return;
    final raw = capture.barcodes.first.rawValue;
    if (raw == null || raw.isEmpty) return;
    setState(() { busy = true; message = 'Verifying with server…'; messageColor = Colors.orange; });
    try {
      final result = await widget.api.scan(raw);
      final state = result['result'];
      if (!mounted) return;
      setState(() {
        message = state == 'accepted' ? 'ACCEPTED • ${result['ticket_code']}'
            : state == 'duplicate' ? 'ALREADY USED • ${result['ticket_code']}'
            : 'REJECTED • ${result['reason']}';
        messageColor = state == 'accepted' ? Colors.green : Colors.red;
      });
      await controller.stop();
    } catch (exception) {
      if (mounted) setState(() { message = 'NOT VERIFIED — retry when connected. $exception'; messageColor = Colors.red; });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() { controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(AppLocalizations.of(context)!.boardingTicketScanTitle)),
        body: Column(children: [
          Expanded(child: MobileScanner(controller: controller, onDetect: detect)),
          Padding(padding: const EdgeInsets.all(20), child: Column(children: [
            Text(message, textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: messageColor)),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: busy ? null : () async {
                setState(() { message = 'Scan a passenger ticket QR.'; messageColor = Colors.black; });
                await controller.start();
              },
              icon: const Icon(Icons.qr_code_scanner), label: Text(AppLocalizations.of(context)!.scanNextTicket),
            ),
            const SizedBox(height: 8),
            Text(AppLocalizations.of(context)!.operatorBoardingSafetyNotice, textAlign: TextAlign.center),
          ])),
        ]),
      );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: colors.primaryContainer,
              child: Icon(
                icon,
                size: 19,
                color: colors.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [Icon(icon, size: 18), const SizedBox(width: 8), Expanded(child: Text(text))]));
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.icon, required this.title, required this.detail});
  final IconData icon;
  final String title;
  final String detail;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
    Icon(icon, size: 44, color: Colors.black45), const SizedBox(height: 10),
    Text(title, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
    const SizedBox(height: 6), Text(detail, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
  ]));
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
    const Icon(Icons.cloud_off, size: 44, color: Colors.redAccent), const SizedBox(height: 12),
    Text(message, textAlign: TextAlign.center), const SizedBox(height: 12),
    OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: Text(AppLocalizations.of(context)!.tryAgainLabel)),
  ])));
}

String _date(dynamic value) {
  if (value == null) return 'Not scheduled';
  final parsed = DateTime.tryParse(value.toString());
  return parsed == null ? value.toString() : DateFormat('dd MMM yyyy, HH:mm').format(parsed.toLocal());
}


class OperatorTripMapPage extends StatefulWidget {
  const OperatorTripMapPage({super.key, required this.api, required this.tripId});
  final OperatorApi api;
  final String tripId;
  @override State<OperatorTripMapPage> createState() => _OperatorTripMapPageState();
}

class _OperatorTripMapPageState extends State<OperatorTripMapPage> {
  late Future<Map<String, dynamic>> future = widget.api.tripLocation(widget.tripId);
  Timer? timer;
  @override void initState() { super.initState(); timer = Timer.periodic(const Duration(seconds: 20), (_) { if (mounted) setState(() => future = widget.api.tripLocation(widget.tripId)); }); }
  @override void dispose() { timer?.cancel(); super.dispose(); }
  Future<void> refresh() async { final next = widget.api.tripLocation(widget.tripId); setState(() => future = next); await next; }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.liveFleetLocationTitle), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<Map<String, dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(AppLocalizations.of(context)!.operatorFleetLocationLoadError(snapshot.error.toString()))));
      final data = snapshot.data!;
      final lat = (data['latitude'] as num?)?.toDouble(); final lon = (data['longitude'] as num?)?.toDouble();
      final hasPoint = lat != null && lon != null; final point = hasPoint ? LatLng(lat, lon) : const LatLng(9.03, 38.74);
      final fresh = data['location_is_fresh'] == true;
      return ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, children: [Chip(label: Text(AppLocalizations.of(context)!.operatorTripStatusLabel(data['trip_status']?.toString() ?? ''))), Chip(label: Text(!hasPoint ? AppLocalizations.of(context)!.operatorNoGpsYet : fresh ? AppLocalizations.of(context)!.operatorLiveLocation : AppLocalizations.of(context)!.operatorStaleLocation))]),
        const SizedBox(height: 12),
        SizedBox(height: 420, child: ClipRRect(borderRadius: BorderRadius.circular(14), child: FlutterMap(options: MapOptions(initialCenter: point, initialZoom: hasPoint ? 13 : 6), children: [
          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'org.ethiobus.operator'),
          if (hasPoint) MarkerLayer(markers: [Marker(point: point, width: 56, height: 56, child: const Icon(Icons.directions_bus, size: 42, color: brandGreen))]),
          RichAttributionWidget(attributions: [TextSourceAttribution('© OpenStreetMap contributors')]),
        ]))),
        const SizedBox(height: 12),
        Text(hasPoint ? AppLocalizations.of(context)!.operatorLastGpsUpdate((data['recorded_at'] ?? data['captured_at'] ?? 'Unknown').toString()) : AppLocalizations.of(context)!.operatorDriverGpsMissing),
        Text(AppLocalizations.of(context)!.operatorFleetMapRefreshNotice, style: const TextStyle(fontSize: 12, color: Colors.black54)),
      ]);
    }),
  );
}


class OperatorBankTransfersPage extends StatefulWidget {
  const OperatorBankTransfersPage({super.key, required this.api});
  final OperatorApi api;
  @override State<OperatorBankTransfersPage> createState() => _OperatorBankTransfersPageState();
}
class _OperatorBankTransfersPageState extends State<OperatorBankTransfersPage> {
  late Future<List<dynamic>> future = widget.api.bankTransfers();
  bool busy = false;
  Future<void> refresh() async {
    final next = widget.api.bankTransfers();
    setState(() => future = next);
    await next;
  }
  Future<void> review(Map<String, dynamic> item, String decision) async {
    final note = TextEditingController();
    final entered = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: Text(decision == 'approved' ? 'Confirm bank deposit' : 'Reject transfer'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(decision == 'approved'
          ? 'Approve only after matching the reference and exact amount against the official receiving bank statement. This confirms the booking and issues its QR ticket.'
          : 'Explain why this transfer could not be verified. The booking will not be confirmed.'),
        const SizedBox(height: 12),
        TextField(controller: note, minLines: 2, maxLines: 4, maxLength: 1000,
          decoration: InputDecoration(labelText: AppLocalizations.of(context)!.reviewNoteRequired, border: const OutlineInputBorder())),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () {
          if (note.text.trim().length < 5) return;
          Navigator.pop(context, note.text.trim());
        }, child: Text(decision == 'approved' ? 'Verify and issue ticket' : 'Reject transfer')),
      ],
    ));
    if (entered == null || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.api.reviewBankTransfer(item['id'].toString(), decision, entered);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(decision == 'approved'
        ? 'Transfer verified. Booking confirmed and ticket issued.'
        : 'Transfer rejected. Booking was not confirmed.')));
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.operatorReviewFailed(e.toString()))));
    } finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> viewProof(String objectPath) async {
    setState(() => busy = true);
    try {
      final bytes = await Supabase.instance.client.storage
          .from('bank-transfer-proofs')
          .download(objectPath);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(AppLocalizations.of(context)!.privatePaymentProof, style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                SizedBox(width: 420, height: 520, child: InteractiveViewer(child: Image.memory(bytes, fit: BoxFit.contain))),
                const SizedBox(height: 8),
                TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(AppLocalizations.of(context)!.closeLabel)),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.operatorPrivateProofOpenFailed(e.toString()))),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.operatorBankTransferReview), actions: [
      IconButton(onPressed: refresh, icon: const Icon(Icons.refresh)),
    ]),
    body: Column(children: [
      MaterialBanner(
        content: Text(AppLocalizations.of(context)!.operatorVerifyTransferBankStatement),
        actions: [SizedBox.shrink()],
      ),
      Expanded(child: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) {
          final l10n = AppLocalizations.of(context)!;
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.cloud_off_outlined, size: 42, color: Theme.of(context).colorScheme.error),
                  const SizedBox(height: 12),
                  Text(
                    l10n.operatorCouldNotLoadTransferQueue,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: refresh,
                    icon: const Icon(Icons.refresh),
                    label: Text(l10n.tryAgainLabel),
                  ),
                ],
              ),
            ),
          );
        }
        final items = snapshot.data ?? [];
        if (items.isEmpty) return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Card(
              elevation: 0,
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.verified_outlined, size: 42, color: Theme.of(context).colorScheme.tertiary),
                    const SizedBox(height: 12),
                    Text(
                      AppLocalizations.of(context)!.operatorNoTransfersAwaitingReview,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        return RefreshIndicator(onRefresh: refresh, child: ListView.builder(
          padding: const EdgeInsets.all(12), itemCount: items.length, itemBuilder: (context, index) {
            final item = Map<String, dynamic>.from(items[index] as Map);
            final amount = ((item['declared_amount_minor'] as num) / 100).toStringAsFixed(2);
            final departure = item['departure_at'] == null ? AppLocalizations.of(context)!.operatorDepartureUnavailable : DateFormat('EEE, d MMM • HH:mm').format(DateTime.parse(item['departure_at']).toLocal());
            return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.account_balance, color: brandGreen),
                const SizedBox(width: 8),
                Expanded(child: Text('${item['origin_city']} → ${item['destination_city']}', style: const TextStyle(fontWeight: FontWeight.bold))),
                Chip(label: Text(item['status'].toString())),
              ]),
              Text('${AppLocalizations.of(context)!.operatorPassengerLabel}: ${item['passenger_name'] ?? AppLocalizations.of(context)!.operatorPassengerLabel}'),
              Text('${AppLocalizations.of(context)!.operatorSeatLabel} ${item['seat_code'] ?? '—'}'),
              Text('${AppLocalizations.of(context)!.operatorSendingBankLabel}: ${item['sender_bank_name'] ?? AppLocalizations.of(context)!.operatorUnknownLegacyBank}'),
              Text('${AppLocalizations.of(context)!.operatorAccountEndingLabel}: ${item['sender_account_last4']}'),
              Text('${AppLocalizations.of(context)!.operatorSenderLabel}: ${item['sender_name']}'),
              Text('${AppLocalizations.of(context)!.amountLabel}: ${item['currency']} $amount'),
              Text('${AppLocalizations.of(context)!.operatorTransferReferenceLabel}: ${item['transfer_reference']}'),
              Text('${AppLocalizations.of(context)!.operatorSubmittedLabel}: ${item['created_at']}'),
              Text('${AppLocalizations.of(context)!.operatorDepartureLabel}: $departure'),
              if (item['proof_object_path'] != null)
                OutlinedButton.icon(
                  onPressed: busy ? null : () => viewProof(item['proof_object_path'].toString()),
                  icon: const Icon(Icons.image_search_outlined),
                  label: Text(AppLocalizations.of(context)!.viewPrivateProofImage),
                )
              else
                Text(AppLocalizations.of(context)!.noReceiptImageAttached, style: TextStyle(fontSize: 12, color: Colors.black54)),
              if (item['booking_status'] != null) Text('${AppLocalizations.of(context)!.operatorBookingStatusLabel}: ${item['booking_status']}'),
              if (item['review_note'] != null) Text('${AppLocalizations.of(context)!.operatorReviewNoteLabel}: ${item['review_note']}'),
              if (item['status'] == 'pending') Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                OutlinedButton(onPressed: busy ? null : () => review(item, 'rejected'), child: Text(AppLocalizations.of(context)!.rejectLabel)),
                FilledButton(onPressed: busy ? null : () => review(item, 'approved'), child: Text(AppLocalizations.of(context)!.verifyDeposit)),
              ]),
            ])));
          },
        ));
      })),
    ]),
  );
}

class OperatorWalletDepositsPage extends StatefulWidget {
  const OperatorWalletDepositsPage({super.key, required this.api});
  final OperatorApi api;
  @override State<OperatorWalletDepositsPage> createState() => _OperatorWalletDepositsPageState();
}

class _OperatorWalletDepositsPageState extends State<OperatorWalletDepositsPage> {
  late Future<List<dynamic>> future = widget.api.walletDeposits();
  bool busy = false;

  Future<void> refresh() async {
    final next = widget.api.walletDeposits();
    setState(() => future = next);
    await next;
  }

  Future<void> review(Map<String, dynamic> item, String action) async {
    final note = TextEditingController();
    final entered = await showDialog<String>(context: context, builder: (dialogContext) => AlertDialog(
      title: Text(action == 'approve' ? AppLocalizations.of(context)!.walletDepositReviewTitle : AppLocalizations.of(context)!.walletDepositReviewTitle),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(AppLocalizations.of(context)!.walletDepositVerifyNotice),
        if (action == 'approve') ...[
          const SizedBox(height: 8),
          Text(AppLocalizations.of(context)!.walletDepositIndependentVerificationInstruction),
        ],
        const SizedBox(height: 12),
        TextField(controller: note, minLines: 2, maxLines: 4, decoration: InputDecoration(labelText: AppLocalizations.of(context)!.walletDepositReviewNote, border: const OutlineInputBorder())),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
        FilledButton(onPressed: () { if (note.text.trim().length >= 3) Navigator.pop(dialogContext, note.text.trim()); },
          child: Text(action == 'approve' ? AppLocalizations.of(context)!.walletDepositApproveCredit : AppLocalizations.of(context)!.walletDepositReject)),
      ],
    ));
    note.dispose();
    if (entered == null || !mounted) return;
    if (action == 'approve' && entered.trim().length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.walletDepositIndependentVerificationRequired)),
      );
      return;
    }
    setState(() => busy = true);
    try {
      await widget.api.reviewWalletDeposit(item['id'].toString(), action, entered);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(action == 'approve' ? AppLocalizations.of(context)!.walletDepositApprovedNotice : AppLocalizations.of(context)!.walletDepositRejectedNotice)));
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${AppLocalizations.of(context)!.walletDepositReviewFailed}: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> viewProof(String path) async {
    setState(() => busy = true);
    try {
      final bytes = await Supabase.instance.client.storage.from('wallet-deposit-proofs').download(path);
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (ctx) => Dialog(
        child: Padding(padding: const EdgeInsets.all(12), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(AppLocalizations.of(context)!.walletDepositProofTitle, style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          SizedBox(width: 420, height: 520, child: InteractiveViewer(child: Image.memory(bytes, fit: BoxFit.contain))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppLocalizations.of(context)!.walletDepositProofClose)),
        ])),
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open proof: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.walletDepositReviewTitle), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Text('${AppLocalizations.of(context)!.walletDepositReviewFailed}: ${snapshot.error}'));
      final items = snapshot.data ?? [];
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
          Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
            OutlinedButton(onPressed: busy ? null : () => review(item, 'reject'), child: const Text('Reject')),
            FilledButton(onPressed: busy ? null : () => review(item, 'approve'), child: const Text('Approve and credit')),
          ]),
        ])));
      }).toList());
    }),
  );
}


class OperatorIncidentsPage extends StatefulWidget {
  const OperatorIncidentsPage({super.key, required this.api});
  final OperatorApi api;
  @override State<OperatorIncidentsPage> createState() => _OperatorIncidentsPageState();
}
class _OperatorIncidentsPageState extends State<OperatorIncidentsPage> {
  late Future<List<dynamic>> future = widget.api.incidents();
  bool busy = false;
  Future<void> refresh() async {
    final next = widget.api.incidents();
    setState(() => future = next);
    await next;
  }
  Future<void> acknowledge(String id) async {
    setState(() => busy = true);
    try {
      await widget.api.acknowledgeIncident(id);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.operatorIncidentAcknowledged)));
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.operatorIncidentAcknowledgeFailed(e.toString()))));
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context)!.fleetSafetyIncidents), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(AppLocalizations.of(context)!.operatorIncidentsLoadFailed(snapshot.error.toString()))));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return Center(child: Text(AppLocalizations.of(context)!.operatorNoFleetIncidents));
      return RefreshIndicator(onRefresh: refresh, child: ListView.builder(padding: const EdgeInsets.all(12), itemCount: items.length, itemBuilder: (context, i) {
        final item = Map<String,dynamic>.from(items[i]);
        final open = item['status'] == 'open';
        final hasGps = item['latitude'] != null && item['longitude'] != null;
        return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(item['severity'] == 'critical' ? Icons.warning_amber : Icons.health_and_safety, color: item['severity'] == 'critical' ? Colors.red : brandGreen), const SizedBox(width: 8), Expanded(child: Text('${item['category']} • ${item['severity']}', style: const TextStyle(fontWeight: FontWeight.bold))), Chip(label: Text(item['status'].toString()))]),
          Text('${item['origin_city']} → ${item['destination_city']} • ${item['plate_number']}'),
          const SizedBox(height: 6), Text(item['description']?.toString() ?? ''),
          if (hasGps) TextButton.icon(onPressed: () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.gpsCoordinates('${item['latitude']}', '${item['longitude']}')))), icon: const Icon(Icons.location_on_outlined), label: Text(AppLocalizations.of(context)!.showReportedGpsCoordinates)),
          if (open) Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: busy ? null : () => acknowledge(item['id'].toString()), icon: const Icon(Icons.check_circle_outline), label: Text(AppLocalizations.of(context)!.acknowledgeIncident))),
        ])));
      }));
    }),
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
