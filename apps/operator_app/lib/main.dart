import 'dart:async';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8000/api/v1',
);
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
const brandGreen = Color(0xff0F6F3A);
const operatorAuthRedirectUrl = 'et.ethiobus.staging.operator://auth-callback';
final operatorNavigatorKey = GlobalKey<NavigatorState>();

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
  StreamSubscription<AuthState>? _authSubscription;

  @override
  void initState() {
    super.initState();
    // Supabase Flutter exchanges the incoming confirmation deep link and emits
    // an auth event. Rebuild the root navigation so a cold/warm app launch
    // does not remain stranded on the sign-in screen.
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen(
      (authState) {
        final navigator = operatorNavigatorKey.currentState;
        if (navigator == null) return;
        if (authState.event == AuthChangeEvent.signedIn &&
            authState.session != null) {
          navigator.pushAndRemoveUntil(
            MaterialPageRoute<void>(builder: (_) => const OperatorHome()),
            (_) => false,
          );
        } else if (authState.event == AuthChangeEvent.signedOut) {
          navigator.pushAndRemoveUntil(
            MaterialPageRoute<void>(builder: (_) => const OperatorSignIn()),
            (_) => false,
          );
        }
      },
    );
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        navigatorKey: operatorNavigatorKey,
        title: 'Ethio Bus Operator',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: brandGreen),
          useMaterial3: true,
          appBarTheme: const AppBarTheme(centerTitle: false),
        ),
        home: Supabase.instance.client.auth.currentSession == null
            ? const OperatorSignIn()
            : const OperatorHome(),
      );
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
        await Supabase.instance.client.auth.signInWithPassword(phone: normalizedPhone, password: password.text);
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
        Text('Operator sign in', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 20),
        Wrap(spacing: 8, children: [
          ChoiceChip(label: const Text('Email'), selected: !usePhone, onSelected: busy ? null : (_) => setState(() { usePhone = false; error = null; })),
          ChoiceChip(label: const Text('Phone number'), selected: usePhone, onSelected: busy ? null : (_) => setState(() { usePhone = true; error = null; })),
        ]),
        const SizedBox(height: 12),
        if (usePhone) TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone number', hintText: '+251912345678 or 0912345678', border: OutlineInputBorder()))
        else TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()), onSubmitted: (_) => busy ? null : signIn()),
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(error!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center),
        ],
        const SizedBox(height: 18),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: busy ? null : signIn, child: Text(busy ? 'Signing in…' : 'Sign in'))),
        TextButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OperatorApplicationPage())), icon: const Icon(Icons.business_outlined), label: const Text('Register a transport association')),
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
        final signup = await Supabase.instance.client.auth.signUp(
          phone: normalizedPhone,
          password: password.text,
        );
        if (signup.session == null) {
          setState(() {
            awaitingPhoneOtp = true;
            message = 'SMS verification code sent to $normalizedPhone. Verify it before submitting the association application.';
          });
        } else {
          setState(() => message = 'Phone account created. Complete the association details and submit below.');
        }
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
      setState(() => message = 'Application submitted successfully. Reference: \${response['id']}. Status: pending administrator review.');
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
    appBar: AppBar(title: const Text('Association registration')),
    body: Form(
      key: formKey,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Register your transport association', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 6),
          const Text('Create or sign in to your representative account. Applications remain pending until an administrator reviews them.'),
          const SizedBox(height: 18),
          if (Supabase.instance.client.auth.currentSession == null) ...[
            if (!awaitingPhoneOtp) ...[
              Wrap(spacing: 8, children: [
                ChoiceChip(
                  label: const Text('Email account'),
                  selected: !usePhoneAccount,
                  onSelected: creating ? null : (_) => setState(() {
                    usePhoneAccount = false;
                    error = null;
                    message = null;
                  }),
                ),
                ChoiceChip(
                  label: const Text('Phone account'),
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
                field(phone, 'Representative phone', type: TextInputType.phone)
              else
                field(email, 'Representative email', type: TextInputType.emailAddress),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  controller: password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Account password', border: OutlineInputBorder()),
                  validator: (value) => value == null || value.length < 8 ? 'Use at least 8 characters' : null,
                ),
              ),
              FilledButton(
                onPressed: creating ? null : () async {
                  if (formKey.currentState!.validate()) await createAccount();
                },
                child: Text(creating ? 'Creating account…' : 'Create representative account'),
              ),
            ] else ...[
              Text('Enter the SMS verification code sent to $normalizedPhone.'),
              TextFormField(
                controller: otp,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'SMS verification code', border: OutlineInputBorder()),
              ),
              FilledButton(
                onPressed: creating ? null : verifyPhoneOtp,
                child: Text(creating ? 'Verifying…' : 'Verify phone'),
              ),
              TextButton(onPressed: creating ? null : resendPhoneOtp, child: const Text('Resend code')),
            ],
            const SizedBox(height: 8),
            const Text('Association applications remain pending until an administrator reviews them.'),
          ] else ...[
            field(email, 'Representative email', required: false, type: TextInputType.emailAddress),
          ],
          const Divider(height: 28),
          field(legal, 'Association legal name'),
          field(display, 'Association display name'),
          field(registration, 'Registration number', required: false),
          field(phone, 'Representative contact phone', type: TextInputType.phone),
          field(notes, 'Additional information (optional)', required: false, lines: 3),
          FilledButton.icon(
            onPressed: busy || Supabase.instance.client.auth.currentSession == null ? null : submit,
            icon: const Icon(Icons.send),
            label: Text(busy ? 'Submitting…' : 'Submit application'),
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
          title: const Text('Operator workspace'),
          actions: [IconButton(tooltip: 'Association registration', icon: const Icon(Icons.business_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OperatorApplicationPage()))), IconButton(tooltip: 'Notifications', icon: const Icon(Icons.notifications_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorAppNotificationsPage(api: api)))),
            IconButton(tooltip: 'Safety incidents', icon: const Icon(Icons.health_and_safety_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorIncidentsPage(api: api)))),
            IconButton(tooltip: 'Bank transfer review', icon: const Icon(Icons.account_balance_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorBankTransfersPage(api: api)))),
            IconButton(onPressed: refresh, tooltip: 'Refresh fleet', icon: const Icon(Icons.refresh)),
            IconButton(onPressed: signOut, tooltip: 'Sign out', icon: const Icon(Icons.logout)),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorScanner(api: api))),
          icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan ticket'),
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return _ErrorPanel(
              message: 'Could not load your fleet. ${snapshot.error}', onRetry: refresh,
            );
            final operators = snapshot.data ?? [];
            if (operators.isEmpty) return const _EmptyPanel(
              icon: Icons.directions_bus_outlined,
              title: 'No operator organization linked',
              detail: 'Ask an administrator to link your operator account to an organization.',
            );
            final vehicles = operators.fold<int>(0, (sum, op) => sum + (op['vehicles'] as List).length);
            final trips = operators.fold<int>(0, (sum, op) => sum + (op['vehicles'] as List).fold<int>(0, (n, vehicle) => n + (vehicle['trips'] as List).length));
            return RefreshIndicator(
              onRefresh: () async => refresh(),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
                Text('Fleet overview', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 4),
                const Text('Monitor your organizations, vehicles and scheduled services.'),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: _MetricCard(label: 'Organizations', value: '${operators.length}', icon: Icons.business_outlined)),
                  const SizedBox(width: 10),
                  Expanded(child: _MetricCard(label: 'Vehicles', value: '$vehicles', icon: Icons.directions_bus_outlined)),
                  const SizedBox(width: 10),
                  Expanded(child: _MetricCard(label: 'Trips', value: '$trips', icon: Icons.route_outlined)),
                ]),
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
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not update notification: $e'))); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifications'), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load notifications: ${snapshot.error}')));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return const Center(child: Text('No notifications yet.'));
      return RefreshIndicator(onRefresh: refresh, child: ListView.separated(
        padding: const EdgeInsets.all(12), itemCount: items.length, separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final item = Map<String,dynamic>.from(items[index] as Map);
          final unread = item['read_at'] == null;
          return ListTile(leading: Icon(unread ? Icons.notifications_active : Icons.notifications_none, color: unread ? Colors.green : null),
            title: Text(item['title']?.toString() ?? 'Ethio Bus update', style: TextStyle(fontWeight: unread ? FontWeight.bold : FontWeight.normal)),
            subtitle: Text(item['body']?.toString() ?? ''),
            trailing: unread ? TextButton(onPressed: () => markRead(item['id'].toString()), child: const Text('Mark read')) : const Icon(Icons.check, size: 18),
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
        title: Text(operator['display_name']?.toString() ?? 'Operator', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('Status: ${operator['status']} • ${vehicles.length} vehicles'),
        children: vehicles.isEmpty
            ? [const ListTile(title: Text('No vehicles registered yet'))]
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
      title: Text(vehicle['plate_number']?.toString() ?? 'Vehicle'),
      subtitle: Text('${vehicle['vehicle_type']} • ${vehicle['seat_capacity']} seats • ${vehicle['status']}'),
      children: trips.isEmpty
          ? [const ListTile(title: Text('No trips scheduled for this vehicle'))]
          : trips.map((trip) => ListTile(
              leading: const Icon(Icons.route, color: brandGreen),
              title: Text('${trip['origin_city'] ?? 'Origin'} → ${trip['destination_city'] ?? 'Destination'}'),
              subtitle: Text('${_date(trip['departure_at'])}\nDriver: ${trip['driver_name'] ?? 'Not assigned'}'),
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
        appBar: AppBar(title: const Text('Trip operations'), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
        body: FutureBuilder<Map<String, dynamic>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return _ErrorPanel(message: 'Unable to load trip manifest. ${snapshot.error}', onRetry: refresh);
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
                  Expanded(child: _MetricCard(label: 'Confirmed', value: '$total', icon: Icons.people_alt_outlined)),
                  const SizedBox(width: 10),
                  Expanded(child: _MetricCard(label: 'Boarded', value: '$boarded', icon: Icons.how_to_reg_outlined)),
                  const SizedBox(width: 10),
                  Expanded(child: _MetricCard(label: 'Remaining', value: '${total - boarded}', icon: Icons.event_seat_outlined)),
                ]),
                const SizedBox(height: 20),
                OutlinedButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => OperatorTripMapPage(api: widget.api, tripId: widget.trip['id'].toString()))), icon: const Icon(Icons.map_outlined), label: const Text('Open live fleet map')),
                const SizedBox(height: 12),
                Text('Passenger manifest', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                if (passengers.isEmpty) const _EmptyPanel(
                  icon: Icons.people_outline, title: 'No confirmed passengers', detail: 'Confirmed bookings will appear here.',
                ) else ...passengers.map((passenger) => _PassengerTile(passenger: passenger)),
                const SizedBox(height: 12),
                const Text('This is a read-only operator view. Boarding is recorded by server-verified ticket scans.', style: TextStyle(color: Colors.black54)),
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
        appBar: AppBar(title: const Text('Boarding ticket scan')),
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
              icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan next'),
            ),
            const SizedBox(height: 8),
            const Text('Do not board a passenger until the server returns ACCEPTED.', textAlign: TextAlign.center),
          ])),
        ]),
      );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8), child: Column(children: [
          Icon(icon, color: brandGreen),
          const SizedBox(height: 6),
          Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          Text(label, style: Theme.of(context).textTheme.labelSmall, textAlign: TextAlign.center),
        ])),
      );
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
    OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Try again')),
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
    appBar: AppBar(title: const Text('Live fleet location'), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<Map<String, dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load fleet location: ${snapshot.error}')));
      final data = snapshot.data!;
      final lat = (data['latitude'] as num?)?.toDouble(); final lon = (data['longitude'] as num?)?.toDouble();
      final hasPoint = lat != null && lon != null; final point = hasPoint ? LatLng(lat, lon) : const LatLng(9.03, 38.74);
      final fresh = data['location_is_fresh'] == true;
      return ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, children: [Chip(label: Text('Trip ${data['trip_status']}')), Chip(label: Text(!hasPoint ? 'No GPS yet' : fresh ? 'Live location' : 'Stale location'))]),
        const SizedBox(height: 12),
        SizedBox(height: 420, child: ClipRRect(borderRadius: BorderRadius.circular(14), child: FlutterMap(options: MapOptions(initialCenter: point, initialZoom: hasPoint ? 13 : 6), children: [
          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'org.ethiobus.operator'),
          if (hasPoint) MarkerLayer(markers: [Marker(point: point, width: 56, height: 56, child: const Icon(Icons.directions_bus, size: 42, color: brandGreen))]),
          RichAttributionWidget(attributions: [TextSourceAttribution('© OpenStreetMap contributors')]),
        ]))),
        const SizedBox(height: 12),
        Text(hasPoint ? 'Last update: ${data['recorded_at'] ?? data['captured_at'] ?? 'Unknown'}' : 'The assigned driver has not shared a GPS position yet.'),
        const Text('This map refreshes every 20 seconds while open. GPS sharing requires the driver app to remain active.', style: TextStyle(fontSize: 12, color: Colors.black54)),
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
          decoration: const InputDecoration(labelText: 'Review note (required)', border: OutlineInputBorder())),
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
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Review failed: $e')));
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
                const Text('Private payment proof', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                SizedBox(width: 420, height: 520, child: InteractiveViewer(child: Image.memory(bytes, fit: BoxFit.contain))),
                const SizedBox(height: 8),
                TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open private proof image: $e')),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bank transfer review'), actions: [
      IconButton(onPressed: refresh, icon: const Icon(Icons.refresh)),
    ]),
    body: Column(children: [
      const MaterialBanner(
        content: Text('Verify every transfer against your official bank statement. A screenshot or passenger message alone is not proof of settlement.'),
        actions: [SizedBox.shrink()],
      ),
      Expanded(child: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load transfer queue: ${snapshot.error}')));
        final items = snapshot.data ?? [];
        if (items.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No bank transfers are awaiting review.')));
        return RefreshIndicator(onRefresh: refresh, child: ListView.builder(
          padding: const EdgeInsets.all(12), itemCount: items.length, itemBuilder: (context, index) {
            final item = Map<String, dynamic>.from(items[index] as Map);
            final amount = ((item['declared_amount_minor'] as num) / 100).toStringAsFixed(2);
            final departure = item['departure_at'] == null ? 'Departure unavailable' : DateFormat('EEE, d MMM • HH:mm').format(DateTime.parse(item['departure_at']).toLocal());
            return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.account_balance, color: brandGreen),
                const SizedBox(width: 8),
                Expanded(child: Text('${item['origin_city']} → ${item['destination_city']}', style: const TextStyle(fontWeight: FontWeight.bold))),
                Chip(label: Text(item['status'].toString())),
              ]),
              Text('Passenger: ${item['passenger_name'] ?? 'Passenger'}'),
              Text('Seat ${item['seat_code'] ?? '—'} • ${item['currency']} $amount'),
              Text('Transfer reference: ${item['transfer_reference']}'),
              Text('Sender: ${item['sender_name']} • account ending ${item['sender_account_last4']}'),
              Text('Submitted: ${item['created_at']}'),
              Text('Departure: $departure'),
              if (item['proof_object_path'] != null)
                OutlinedButton.icon(
                  onPressed: busy ? null : () => viewProof(item['proof_object_path'].toString()),
                  icon: const Icon(Icons.image_search_outlined),
                  label: const Text('View private proof image'),
                )
              else
                const Text('No receipt image attached', style: TextStyle(fontSize: 12, color: Colors.black54)),
              if (item['booking_status'] != null) Text('Booking status: ${item['booking_status']}'),
              if (item['review_note'] != null) Text('Review note: ${item['review_note']}'),
              if (item['status'] == 'pending') Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                OutlinedButton(onPressed: busy ? null : () => review(item, 'rejected'), child: const Text('Reject')),
                FilledButton(onPressed: busy ? null : () => review(item, 'approved'), child: const Text('Verify deposit')),
              ]),
            ])));
          },
        ));
      })),
    ]),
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
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Incident acknowledged.')));
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not acknowledge incident: $e')));
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Fleet safety incidents'), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('Could not load fleet incidents: ${snapshot.error}')));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return const Center(child: Text('No incidents reported for your fleet.'));
      return RefreshIndicator(onRefresh: refresh, child: ListView.builder(padding: const EdgeInsets.all(12), itemCount: items.length, itemBuilder: (context, i) {
        final item = Map<String,dynamic>.from(items[i]);
        final open = item['status'] == 'open';
        final hasGps = item['latitude'] != null && item['longitude'] != null;
        return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(item['severity'] == 'critical' ? Icons.warning_amber : Icons.health_and_safety, color: item['severity'] == 'critical' ? Colors.red : brandGreen), const SizedBox(width: 8), Expanded(child: Text('${item['category']} • ${item['severity']}', style: const TextStyle(fontWeight: FontWeight.bold))), Chip(label: Text(item['status'].toString()))]),
          Text('${item['origin_city']} → ${item['destination_city']} • ${item['plate_number']}'),
          const SizedBox(height: 6), Text(item['description']?.toString() ?? ''),
          if (hasGps) TextButton.icon(onPressed: () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('GPS coordinates: ${item['latitude']}, ${item['longitude']}'))), icon: const Icon(Icons.location_on_outlined), label: const Text('Show reported GPS coordinates')),
          if (open) Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: busy ? null : () => acknowledge(item['id'].toString()), icon: const Icon(Icons.check_circle_outline), label: const Text('Acknowledge incident'))),
        ])));
      }));
    }),
  );
}
).hasMatch(normalizedPhone)) {
      setState(() => error = 'Enter a valid number, e.g. +251912345678 or 0912345678.');
      return;
    }
    if (!usePhoneAccount && !email.text.trim().contains('@')) { setState(() => error = 'Enter a valid representative email.'); return; }
    setState(() { creating = true; error = null; message = null; });
    try {
      if (usePhoneAccount) {
        final result = await Supabase.instance.client.auth.signUp(phone: normalizedPhone, password: password.text);
        if (result.session == null) {
          setState(() { awaitingPhoneOtp = true; message = 'SMS verification code sent to $normalizedPhone. Verify it before submitting the association application.'; });
        } else {
          setState(() => message = 'Phone account created. Complete the association details and submit below.');
        }
      } else {
        final result = await Supabase.instance.client.auth.signUp(email: email.text.trim(), password: password.text, emailRedirectTo: operatorAuthRedirectUrl);
        if (result.session == null) {
          setState(() => message = 'Account created. Verify your email, then sign in and return here to submit your application.');
        } else {
          setState(() => message = 'Account created. Complete the association details and submit below.');
        }
      }
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => creating = false); }
  }

  Future<void> verifyPhoneOtp() async {
    if (otp.text.trim().length < 4) { setState(() => error = 'Enter the SMS verification code.'); return; }
    setState(() { creating = true; error = null; });
    try {
      await Supabase.instance.client.auth.verifyOTP(phone: normalizedPhone, token: otp.text.trim(), type: OtpType.sms);
      if (mounted) setState(() { awaitingPhoneOtp = false; message = 'Phone verified. Complete the association details and submit for administrator review.'; });
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => creating = false); }
  }

  Future<void> resendPhoneOtp() async {
    setState(() { creating = true; error = null; });
    try {
      await Supabase.instance.client.auth.resend(type: OtpType.sms, phone: normalizedPhone);
      if (mounted) setState(() => message = 'A new SMS code was sent.');
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => creating = false); }
  }

  Future<void> submit() async {
    if (!formKey.currentState!.validate()) return;
    setState(() { busy = true; error = null; message = null; });
    try {
      final result = await api.submitOperatorApplication({
        'legal_name': legal.text.trim(), 'display_name': display.text.trim(),
        'registration_number': registration.text.trim().isEmpty ? null : registration.text.trim(),
        'contact_phone': phone.text.trim(),
        'contact_email': email.text.trim(),
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
      });
      setState(() => message = 'Application submitted successfully. Reference: ${result['id']}. Status: pending administrator review.');
    } catch (e) { setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Widget field(TextEditingController controller, String label, {bool required = true, TextInputType type = TextInputType.text, int lines = 1}) =>
    Padding(padding: const EdgeInsets.only(bottom: 12), child: TextFormField(
      controller: controller, keyboardType: type, maxLines: lines,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      validator: (value) => required && (value == null || value.trim().length < 2) ? 'Please enter $label' : null,
    ));

  @override void dispose() { email.dispose(); password.dispose(); legal.dispose(); display.dispose(); registration.dispose(); phone.dispose(); notes.dispose(); super.dispose(); }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Association registration')),
    body: Form(key: formKey, child: ListView(padding: const EdgeInsets.all(20), children: [
      Text('Register your transport association', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 6),
      const Text('Create or sign in to your representative account. Applications remain pending until an administrator reviews them.'),
      const SizedBox(height: 18),
      if (Supabase.instance.client.auth.currentSession == null) ...[
        field(email, 'Representative email', type: TextInputType.emailAddress),
        Padding(padding: const EdgeInsets.only(bottom: 12), child: TextFormField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Account password', border: OutlineInputBorder()), validator: (v) => v == null || v.length < 8 ? 'Use at least 8 characters' : null)),
        FilledButton(onPressed: creating ? null : () async { if (formKey.currentState!.validate()) await createAccount(); }, child: Text(creating ? 'Creating account…' : 'Create representative account')),
        const SizedBox(height: 8),
        const Text('If email verification is enabled, verify first, sign in, then reopen this form.'),
      ] else ...[
        field(email, 'Representative email', type: TextInputType.emailAddress),
      ],
      const Divider(height: 28),
      field(legal, 'Association legal name'),
      field(display, 'Association display name'),
      field(registration, 'Registration number', required: false),
      field(phone, 'Representative phone', type: TextInputType.phone),
      field(notes, 'Additional information (optional)', required: false, lines: 3),
      FilledButton.icon(onPressed: busy || Supabase.instance.client.auth.currentSession == null ? null : submit,
        icon: const Icon(Icons.send), label: Text(busy ? 'Submitting…' : 'Submit application')),
      if (message != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(message!, style: const TextStyle(color: brandGreen))),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(error!, style: const TextStyle(color: Colors.red))),
    ])),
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
          title: const Text('Operator workspace'),
          actions: [IconButton(tooltip: 'Association registration', icon: const Icon(Icons.business_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OperatorApplicationPage()))), IconButton(tooltip: 'Notifications', icon: const Icon(Icons.notifications_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorAppNotificationsPage(api: api)))),
            IconButton(tooltip: 'Safety incidents', icon: const Icon(Icons.health_and_safety_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorIncidentsPage(api: api)))),
            IconButton(tooltip: 'Bank transfer review', icon: const Icon(Icons.account_balance_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorBankTransfersPage(api: api)))),
            IconButton(onPressed: refresh, tooltip: 'Refresh fleet', icon: const Icon(Icons.refresh)),
            IconButton(onPressed: signOut, tooltip: 'Sign out', icon: const Icon(Icons.logout)),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorScanner(api: api))),
          icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan ticket'),
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return _ErrorPanel(
              message: 'Could not load your fleet. ${snapshot.error}', onRetry: refresh,
            );
            final operators = snapshot.data ?? [];
            if (operators.isEmpty) return const _EmptyPanel(
              icon: Icons.directions_bus_outlined,
              title: 'No operator organization linked',
              detail: 'Ask an administrator to link your operator account to an organization.',
            );
            final vehicles = operators.fold<int>(0, (sum, op) => sum + (op['vehicles'] as List).length);
            final trips = operators.fold<int>(0, (sum, op) => sum + (op['vehicles'] as List).fold<int>(0, (n, vehicle) => n + (vehicle['trips'] as List).length));
            return RefreshIndicator(
              onRefresh: () async => refresh(),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
                Text('Fleet overview', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 4),
                const Text('Monitor your organizations, vehicles and scheduled services.'),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: _MetricCard(label: 'Organizations', value: '${operators.length}', icon: Icons.business_outlined)),
                  const SizedBox(width: 10),
                  Expanded(child: _MetricCard(label: 'Vehicles', value: '$vehicles', icon: Icons.directions_bus_outlined)),
                  const SizedBox(width: 10),
                  Expanded(child: _MetricCard(label: 'Trips', value: '$trips', icon: Icons.route_outlined)),
                ]),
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
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not update notification: $e'))); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifications'), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load notifications: ${snapshot.error}')));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return const Center(child: Text('No notifications yet.'));
      return RefreshIndicator(onRefresh: refresh, child: ListView.separated(
        padding: const EdgeInsets.all(12), itemCount: items.length, separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final item = Map<String,dynamic>.from(items[index] as Map);
          final unread = item['read_at'] == null;
          return ListTile(leading: Icon(unread ? Icons.notifications_active : Icons.notifications_none, color: unread ? Colors.green : null),
            title: Text(item['title']?.toString() ?? 'Ethio Bus update', style: TextStyle(fontWeight: unread ? FontWeight.bold : FontWeight.normal)),
            subtitle: Text(item['body']?.toString() ?? ''),
            trailing: unread ? TextButton(onPressed: () => markRead(item['id'].toString()), child: const Text('Mark read')) : const Icon(Icons.check, size: 18),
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
        title: Text(operator['display_name']?.toString() ?? 'Operator', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('Status: ${operator['status']} • ${vehicles.length} vehicles'),
        children: vehicles.isEmpty
            ? [const ListTile(title: Text('No vehicles registered yet'))]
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
      title: Text(vehicle['plate_number']?.toString() ?? 'Vehicle'),
      subtitle: Text('${vehicle['vehicle_type']} • ${vehicle['seat_capacity']} seats • ${vehicle['status']}'),
      children: trips.isEmpty
          ? [const ListTile(title: Text('No trips scheduled for this vehicle'))]
          : trips.map((trip) => ListTile(
              leading: const Icon(Icons.route, color: brandGreen),
              title: Text('${trip['origin_city'] ?? 'Origin'} → ${trip['destination_city'] ?? 'Destination'}'),
              subtitle: Text('${_date(trip['departure_at'])}\nDriver: ${trip['driver_name'] ?? 'Not assigned'}'),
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
        appBar: AppBar(title: const Text('Trip operations'), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
        body: FutureBuilder<Map<String, dynamic>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return _ErrorPanel(message: 'Unable to load trip manifest. ${snapshot.error}', onRetry: refresh);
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
                  Expanded(child: _MetricCard(label: 'Confirmed', value: '$total', icon: Icons.people_alt_outlined)),
                  const SizedBox(width: 10),
                  Expanded(child: _MetricCard(label: 'Boarded', value: '$boarded', icon: Icons.how_to_reg_outlined)),
                  const SizedBox(width: 10),
                  Expanded(child: _MetricCard(label: 'Remaining', value: '${total - boarded}', icon: Icons.event_seat_outlined)),
                ]),
                const SizedBox(height: 20),
                OutlinedButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => OperatorTripMapPage(api: widget.api, tripId: widget.trip['id'].toString()))), icon: const Icon(Icons.map_outlined), label: const Text('Open live fleet map')),
                const SizedBox(height: 12),
                Text('Passenger manifest', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                if (passengers.isEmpty) const _EmptyPanel(
                  icon: Icons.people_outline, title: 'No confirmed passengers', detail: 'Confirmed bookings will appear here.',
                ) else ...passengers.map((passenger) => _PassengerTile(passenger: passenger)),
                const SizedBox(height: 12),
                const Text('This is a read-only operator view. Boarding is recorded by server-verified ticket scans.', style: TextStyle(color: Colors.black54)),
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
        appBar: AppBar(title: const Text('Boarding ticket scan')),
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
              icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan next'),
            ),
            const SizedBox(height: 8),
            const Text('Do not board a passenger until the server returns ACCEPTED.', textAlign: TextAlign.center),
          ])),
        ]),
      );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8), child: Column(children: [
          Icon(icon, color: brandGreen),
          const SizedBox(height: 6),
          Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          Text(label, style: Theme.of(context).textTheme.labelSmall, textAlign: TextAlign.center),
        ])),
      );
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
    OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Try again')),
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
    appBar: AppBar(title: const Text('Live fleet location'), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<Map<String, dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load fleet location: ${snapshot.error}')));
      final data = snapshot.data!;
      final lat = (data['latitude'] as num?)?.toDouble(); final lon = (data['longitude'] as num?)?.toDouble();
      final hasPoint = lat != null && lon != null; final point = hasPoint ? LatLng(lat, lon) : const LatLng(9.03, 38.74);
      final fresh = data['location_is_fresh'] == true;
      return ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, children: [Chip(label: Text('Trip ${data['trip_status']}')), Chip(label: Text(!hasPoint ? 'No GPS yet' : fresh ? 'Live location' : 'Stale location'))]),
        const SizedBox(height: 12),
        SizedBox(height: 420, child: ClipRRect(borderRadius: BorderRadius.circular(14), child: FlutterMap(options: MapOptions(initialCenter: point, initialZoom: hasPoint ? 13 : 6), children: [
          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'org.ethiobus.operator'),
          if (hasPoint) MarkerLayer(markers: [Marker(point: point, width: 56, height: 56, child: const Icon(Icons.directions_bus, size: 42, color: brandGreen))]),
          RichAttributionWidget(attributions: [TextSourceAttribution('© OpenStreetMap contributors')]),
        ]))),
        const SizedBox(height: 12),
        Text(hasPoint ? 'Last update: ${data['recorded_at'] ?? data['captured_at'] ?? 'Unknown'}' : 'The assigned driver has not shared a GPS position yet.'),
        const Text('This map refreshes every 20 seconds while open. GPS sharing requires the driver app to remain active.', style: TextStyle(fontSize: 12, color: Colors.black54)),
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
          decoration: const InputDecoration(labelText: 'Review note (required)', border: OutlineInputBorder())),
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
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Review failed: $e')));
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
                const Text('Private payment proof', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                SizedBox(width: 420, height: 520, child: InteractiveViewer(child: Image.memory(bytes, fit: BoxFit.contain))),
                const SizedBox(height: 8),
                TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open private proof image: $e')),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bank transfer review'), actions: [
      IconButton(onPressed: refresh, icon: const Icon(Icons.refresh)),
    ]),
    body: Column(children: [
      const MaterialBanner(
        content: Text('Verify every transfer against your official bank statement. A screenshot or passenger message alone is not proof of settlement.'),
        actions: [SizedBox.shrink()],
      ),
      Expanded(child: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load transfer queue: ${snapshot.error}')));
        final items = snapshot.data ?? [];
        if (items.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No bank transfers are awaiting review.')));
        return RefreshIndicator(onRefresh: refresh, child: ListView.builder(
          padding: const EdgeInsets.all(12), itemCount: items.length, itemBuilder: (context, index) {
            final item = Map<String, dynamic>.from(items[index] as Map);
            final amount = ((item['declared_amount_minor'] as num) / 100).toStringAsFixed(2);
            final departure = item['departure_at'] == null ? 'Departure unavailable' : DateFormat('EEE, d MMM • HH:mm').format(DateTime.parse(item['departure_at']).toLocal());
            return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.account_balance, color: brandGreen),
                const SizedBox(width: 8),
                Expanded(child: Text('${item['origin_city']} → ${item['destination_city']}', style: const TextStyle(fontWeight: FontWeight.bold))),
                Chip(label: Text(item['status'].toString())),
              ]),
              Text('Passenger: ${item['passenger_name'] ?? 'Passenger'}'),
              Text('Seat ${item['seat_code'] ?? '—'} • ${item['currency']} $amount'),
              Text('Transfer reference: ${item['transfer_reference']}'),
              Text('Sender: ${item['sender_name']} • account ending ${item['sender_account_last4']}'),
              Text('Submitted: ${item['created_at']}'),
              Text('Departure: $departure'),
              if (item['proof_object_path'] != null)
                OutlinedButton.icon(
                  onPressed: busy ? null : () => viewProof(item['proof_object_path'].toString()),
                  icon: const Icon(Icons.image_search_outlined),
                  label: const Text('View private proof image'),
                )
              else
                const Text('No receipt image attached', style: TextStyle(fontSize: 12, color: Colors.black54)),
              if (item['booking_status'] != null) Text('Booking status: ${item['booking_status']}'),
              if (item['review_note'] != null) Text('Review note: ${item['review_note']}'),
              if (item['status'] == 'pending') Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                OutlinedButton(onPressed: busy ? null : () => review(item, 'rejected'), child: const Text('Reject')),
                FilledButton(onPressed: busy ? null : () => review(item, 'approved'), child: const Text('Verify deposit')),
              ]),
            ])));
          },
        ));
      })),
    ]),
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
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Incident acknowledged.')));
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not acknowledge incident: $e')));
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Fleet safety incidents'), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('Could not load fleet incidents: ${snapshot.error}')));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return const Center(child: Text('No incidents reported for your fleet.'));
      return RefreshIndicator(onRefresh: refresh, child: ListView.builder(padding: const EdgeInsets.all(12), itemCount: items.length, itemBuilder: (context, i) {
        final item = Map<String,dynamic>.from(items[i]);
        final open = item['status'] == 'open';
        final hasGps = item['latitude'] != null && item['longitude'] != null;
        return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(item['severity'] == 'critical' ? Icons.warning_amber : Icons.health_and_safety, color: item['severity'] == 'critical' ? Colors.red : brandGreen), const SizedBox(width: 8), Expanded(child: Text('${item['category']} • ${item['severity']}', style: const TextStyle(fontWeight: FontWeight.bold))), Chip(label: Text(item['status'].toString()))]),
          Text('${item['origin_city']} → ${item['destination_city']} • ${item['plate_number']}'),
          const SizedBox(height: 6), Text(item['description']?.toString() ?? ''),
          if (hasGps) TextButton.icon(onPressed: () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('GPS coordinates: ${item['latitude']}, ${item['longitude']}'))), icon: const Icon(Icons.location_on_outlined), label: const Text('Show reported GPS coordinates')),
          if (open) Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: busy ? null : () => acknowledge(item['id'].toString()), icon: const Icon(Icons.check_circle_outline), label: const Text('Acknowledge incident'))),
        ])));
      }));
    }),
  );
}
