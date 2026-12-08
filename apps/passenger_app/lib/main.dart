import 'dart:async';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8000/api/v1');
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
const brandGreen = Color(0xff0F6F3A);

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
  Future<List<dynamic>> tripReminders() async { await authorize(); final r = await dio.get('/bookings/me/reminders'); return List<dynamic>.from(r.data['items']); }
  Future<void> cancelBooking(String bookingId) async { await authorize(); await dio.post('/bookings/$bookingId/cancel'); }
  Future<List<dynamic>> paymentProviders() async { await authorize(); final r = await dio.get('/payments/providers'); return r.data['items'] as List<dynamic>; }
  Future<Map<String, dynamic>> paymentMethods() async { await authorize(); final r = await dio.get('/payments/methods'); return Map<String, dynamic>.from(r.data); }
  Future<Map<String, dynamic>> submitBankTransfer({
    required String bookingId,
    required String reference,
    required String senderName,
    required String accountLast4,
    required String idempotencyKey,
  }) async {
    await authorize();
    final r = await dio.post('/payments/bank-transfer-submissions', data: {
      'booking_id': bookingId,
      'transfer_reference': reference,
      'sender_name': senderName,
      'sender_account_last4': accountLast4,
    }, options: Options(headers: {'Idempotency-Key': idempotencyKey}));
    return Map<String, dynamic>.from(r.data);
  }
  Future<List<dynamic>> tickets() async { await authorize(); final r = await dio.get('/tickets/me'); return r.data['items'] as List<dynamic>; }
  Future<Map<String, dynamic>> tracking(String bookingId) async { await authorize(); final r = await dio.get('/crew/passenger/bookings/$bookingId/tracking'); return Map<String, dynamic>.from(r.data); }
  Future<void> reportIncident(String tripId, String category, String severity, String description, {double? latitude, double? longitude}) async {
    await authorize();
    await dio.post('/incidents', data: {'trip_id': tripId, 'category': category, 'severity': severity, 'description': description, if (latitude != null && longitude != null) 'latitude': latitude, if (latitude != null && longitude != null) 'longitude': longitude});
  }

  Future<List<dynamic>> myIncidents() async {
    await authorize();
    final response = await dio.get('/incidents/mine');
    return List<dynamic>.from(response.data['items']);
  }

}

class PassengerApp extends StatelessWidget {
  const PassengerApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Ethio Bus', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: brandGreen), useMaterial3: true, scaffoldBackgroundColor: const Color(0xffF7FAF8)),
    home: Supabase.instance.client.auth.currentSession == null ? const AuthPage() : const PassengerHome(),
  );
}

class AuthPage extends StatefulWidget { const AuthPage({super.key}); @override State<AuthPage> createState() => _AuthPageState(); }
class _AuthPageState extends State<AuthPage> {
  final email = TextEditingController(), password = TextEditingController();
  bool busy = false, createAccount = false; String? error, info;
  Future<void> submit() async {
    setState(() { busy = true; error = null; info = null; });
    try {
      if (createAccount) {
        final result = await Supabase.instance.client.auth.signUp(email: email.text.trim(), password: password.text);
        if (result.session == null) { setState(() => info = 'Account created. Check your email to confirm it, then sign in.'); return; }
      } else {
        await Supabase.instance.client.auth.signInWithPassword(email: email.text.trim(), password: password.text);
      }
      if (mounted) Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const PassengerHome()));
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  @override void dispose() { email.dispose(); password.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Scaffold(body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Icon(Icons.directions_bus_filled, size: 68, color: brandGreen), const SizedBox(height: 12), Text('Ethio Bus', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.bold, color: brandGreen)),
    const Text('Your journey starts here', textAlign: TextAlign.center), const SizedBox(height: 32),
    TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email address', border: OutlineInputBorder())), const SizedBox(height: 12),
    TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder())),
    if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
    if (info != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(info!, style: const TextStyle(color: brandGreen))),
    const SizedBox(height: 18), FilledButton(onPressed: busy ? null : submit, child: Text(busy ? 'Please wait…' : createAccount ? 'Create passenger account' : 'Sign in')),
    TextButton(onPressed: busy ? null : () => setState(() { createAccount = !createAccount; error = null; info = null; }), child: Text(createAccount ? 'Already have an account? Sign in' : 'New passenger? Create an account')),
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
    final pages = [TripsPage(api: api), BookingsPage(api: api), TicketsPage(api: api), NotificationsPage(api: api)];
    return Scaffold(appBar: AppBar(title: const Text('Ethio Bus'), actions: [IconButton(tooltip: 'Sign out', onPressed: () async { try { final token = await FirebaseMessaging.instance.getToken(); if (token != null) await api.unregisterDevice(token); } catch (_) {} await Supabase.instance.client.auth.signOut(); if (mounted) Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const AuthPage())); }, icon: const Icon(Icons.logout))]),
      body: IndexedStack(index: tab, children: pages),
      bottomNavigationBar: NavigationBar(selectedIndex: tab, onDestinationSelected: (v) => setState(() => tab = v), destinations: const [NavigationDestination(icon: Icon(Icons.search), label: 'Find trips'), NavigationDestination(icon: Icon(Icons.receipt_long), label: 'Bookings'), NavigationDestination(icon: Icon(Icons.confirmation_number), label: 'Tickets'), NavigationDestination(icon: Icon(Icons.notifications_outlined), label: 'Alerts')]),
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
      if (snapshot.hasError) return Text('Could not load cities: ${snapshot.error}');
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final cities = snapshot.data!.map((e) => Map<String, dynamic>.from(e)).toList();
      return Column(children: [DropdownButtonFormField<int?>(value: originId, decoration: const InputDecoration(labelText: 'From', border: OutlineInputBorder()), items: [const DropdownMenuItem(value: null, child: Text('Any origin')), ...cities.map((c) => DropdownMenuItem<int?>(value: c['id'] as int, child: Text(c['name'] as String)))], onChanged: (v) => setState(() => originId = v)), const SizedBox(height: 10), DropdownButtonFormField<int?>(value: destinationId, decoration: const InputDecoration(labelText: 'To', border: OutlineInputBorder()), items: [const DropdownMenuItem(value: null, child: Text('Any destination')), ...cities.map((c) => DropdownMenuItem<int?>(value: c['id'] as int, child: Text(c['name'] as String)))], onChanged: (v) => setState(() => destinationId = v)), const SizedBox(height: 10), SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: search, icon: const Icon(Icons.search), label: const Text('Search buses')))]);
    })),
    Expanded(child: tripFuture == null ? const Center(child: Text('Choose your route and search for available buses.')) : FutureBuilder<List<dynamic>>(future: tripFuture, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Text('Could not search trips: ${snapshot.error}'));
      final trips = snapshot.data ?? []; if (trips.isEmpty) return const Center(child: Text('No upcoming trips found for this route.'));
      return RefreshIndicator(onRefresh: () async => search(), child: ListView.builder(itemCount: trips.length, itemBuilder: (context, i) {
        final t = Map<String, dynamic>.from(trips[i]); final fare = (t['fare_minor'] as num).toInt() / 100;
        return Card(margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: ListTile(leading: const CircleAvatar(child: Icon(Icons.directions_bus)), title: Text('${t['origin_city']} → ${t['destination_city']}', style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text('${t['origin_station']} → ${t['destination_station']}\n${DateFormat('EEE, d MMM • HH:mm').format(DateTime.parse(t['departure_at']).toLocal())}\n${t['vehicle_type']} • ${t['seat_capacity']} seats'), isThreeLine: true, trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Text('${t['currency']} ${fare.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, color: brandGreen)), const Text('per seat', style: TextStyle(fontSize: 11))]), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SeatSelectionPage(api: widget.api, trip: t))).then((_) { if (mounted) search(); })));
      }));
    }))
  ]);
}

class SeatSelectionPage extends StatefulWidget { const SeatSelectionPage({super.key, required this.api, required this.trip}); final ApiClient api; final Map<String, dynamic> trip; @override State<SeatSelectionPage> createState() => _SeatSelectionPageState(); }
class _SeatSelectionPageState extends State<SeatSelectionPage> {
  late Future<Map<String, dynamic>> future = widget.api.seats(widget.trip['id']); String? selected; String? bookingKey; bool busy = false; String? message;
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Choose a seat')), body: FutureBuilder<Map<String, dynamic>>(future: future, builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
    if (snapshot.hasError) return Center(child: Text('Could not load seats: ${snapshot.error}'));
    final seats = (snapshot.data!['items'] as List).map((e) => Map<String, dynamic>.from(e)).toList(); final trip = Map<String, dynamic>.from(snapshot.data!['trip']);
    return Column(children: [Padding(padding: const EdgeInsets.all(16), child: Text('${widget.trip['origin_city']} → ${widget.trip['destination_city']}\n${DateFormat('EEE, d MMM • HH:mm').format(DateTime.parse(trip['departure_at']).toLocal())}', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
      const Row(mainAxisAlignment: MainAxisAlignment.center, children: [Legend(color: brandGreen, text: 'Available'), SizedBox(width: 16), Legend(color: Colors.grey, text: 'Reserved'), SizedBox(width: 16), Legend(color: Colors.orange, text: 'Selected')]),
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
      }, child: Text(busy ? 'Reserving…' : 'Reserve selected seat')))),
      const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 16), child: Text('Seat availability can change before reservation. A successful reservation is a temporary hold, not a paid ticket.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54)))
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
  final Set<String> cancelling = {};

  Future<void> refresh() async {
    setState(() { future = widget.api.bookings(); providersFuture = widget.api.paymentProviders(); methodsFuture = widget.api.paymentMethods(); remindersFuture = widget.api.tripReminders(); });
    await future;
  }

  Future<void> cancel(Map<String, dynamic> booking) async {
    final id = booking['id'].toString();
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Cancel seat hold?'),
      content: const Text('This releases your pending seat reservation. Confirmed or paid bookings cannot be cancelled here.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep booking')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cancel hold'))],
    ));
    if (confirmed != true || !mounted) return;
    setState(() => cancelling.add(id));
    try {
      await widget.api.cancelBooking(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Seat hold cancelled.')));
      setState(() => future = widget.api.bookings());
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not cancel booking: $e')));
    } finally { if (mounted) setState(() => cancelling.remove(id)); }
  }

  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Could not load bookings: ${snapshot.error}'), const SizedBox(height: 12), OutlinedButton(onPressed: () => setState(() => future = widget.api.bookings()), child: const Text('Try again'))])));
      final items = snapshot.data ?? [];
      return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(10), children: [
        FutureBuilder<Map<String, dynamic>>(future: methodsFuture, builder: (context, methodSnapshot) {
          if (methodSnapshot.hasError) return const Card(child: ListTile(leading: Icon(Icons.lock_outline, color: Colors.orange), title: Text('Payment methods unavailable'), subtitle: Text('Refresh to check setup status.')));
          if (!methodSnapshot.hasData) return const LinearProgressIndicator();
          final data = methodSnapshot.data!;
          final methods = (data['items'] as List<dynamic>? ?? const []).map((raw) => Map<String, dynamic>.from(raw as Map)).toList();
          return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [Icon(Icons.account_balance_wallet_outlined, color: brandGreen), SizedBox(width: 8), Text('Payment options', style: TextStyle(fontWeight: FontWeight.bold))]),
            const SizedBox(height: 6),
            ...methods.map((method) => ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.lock_outline, color: Colors.orange), title: Text(method['name']?.toString() ?? method['code'].toString()), subtitle: Text(method['note']?.toString() ?? 'Setup required'), trailing: Chip(label: Text(method['enabled'] == true ? 'Available' : 'Disabled')))),
            const Text('No payment can be started from this screen. Never transfer money to an account supplied in chat or outside the official app.', style: TextStyle(fontSize: 12, color: Colors.black54)),
          ])));
        }),
        FutureBuilder<List<dynamic>>(future: providersFuture, builder: (context, providerSnapshot) {
          if (providerSnapshot.hasError) return const Card(child: ListTile(leading: Icon(Icons.info_outline), title: Text('Payment availability could not be checked'), subtitle: Text('Refresh this page before attempting payment.')));
          if (!providerSnapshot.hasData) return const LinearProgressIndicator();
          final names = providerSnapshot.data!;
          return Card(child: ListTile(leading: Icon(names.isEmpty ? Icons.lock_outline : Icons.payment, color: names.isEmpty ? Colors.orange : brandGreen), title: Text(names.isEmpty ? 'Online payments are not enabled yet' : 'Payment methods available'), subtitle: Text(names.isEmpty ? 'No payment provider is configured by the platform yet. Do not send money outside the app.' : names.join(' • '))));
        }),
        FutureBuilder<List<dynamic>>(future: remindersFuture, builder: (context, reminderSnapshot) {
          if (reminderSnapshot.hasError) return const Card(child: ListTile(leading: Icon(Icons.notifications_none), title: Text('Trip reminders unavailable'), subtitle: Text('Reminder schedule will appear after the latest database migration is applied.')));
          if (!reminderSnapshot.hasData || reminderSnapshot.data!.isEmpty) return const SizedBox.shrink();
          final reminders = reminderSnapshot.data!;
          return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [Icon(Icons.notifications_active_outlined, color: brandGreen), SizedBox(width: 8), Text('Scheduled trip reminders', style: TextStyle(fontWeight: FontWeight.bold))]),
            const SizedBox(height: 6),
            ...reminders.map((raw) { final r = Map<String,dynamic>.from(raw); final sent = r['sent_at'] != null; final kind = r['reminder_kind'] == '24_hours' ? '24-hour reminder' : '2-hour reminder'; final when = DateFormat('EEE, d MMM • HH:mm').format(DateTime.parse(r['scheduled_for']).toLocal()); return ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(sent ? Icons.check_circle_outline : Icons.schedule, color: sent ? brandGreen : Colors.orange), title: Text(kind), subtitle: Text('${r['origin_city'] ?? 'Origin'} → ${r['destination_city'] ?? 'Destination'}\n$when'), trailing: Text(sent ? 'Sent' : 'Scheduled', style: const TextStyle(fontSize: 11))); }),
          ])));
        }),
        if (items.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 28), child: Center(child: Text('Your bookings will appear here.'))),
        ...items.map((e) {
          final b = Map<String, dynamic>.from(e);
          final expired = b['hold_expired'] == true;
          final pending = b['status'] == 'pending' && !expired;
          final amount = ((b['amount_minor'] as num) / 100).toStringAsFixed(2);
          final departure = b['departure_at'] == null ? 'Departure unavailable' : DateFormat('EEE, d MMM • HH:mm').format(DateTime.parse(b['departure_at']).toLocal());
          return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Icon(Icons.event_seat, color: brandGreen), const SizedBox(width: 8), Expanded(child: Text('Seat ${b['seat_code'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.bold))), Chip(label: Text(expired ? 'expired' : b['status'].toString()))]),
            Text(departure), Text('${b['currency']} $amount'),
            Text('Booking ${b['id']}', style: const TextStyle(fontSize: 11, color: Colors.black54)),
            if (b['status'] == 'confirmed') Wrap(alignment: WrapAlignment.end, children: [TextButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => IncidentReportPage(api: widget.api, tripId: b['trip_id'].toString()))), icon: const Icon(Icons.sos_outlined), label: const Text('Report incident')), TextButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BookingChatPage(api: widget.api, bookingId: b['id'].toString()))), icon: const Icon(Icons.chat_bubble_outline), label: const Text('Message driver')), TextButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PassengerTrackingPage(api: widget.api, bookingId: b['id'].toString()))), icon: const Icon(Icons.map_outlined), label: const Text('Track bus'))]),
            if (pending) Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: cancelling.contains(b['id'].toString()) ? null : () => cancel(b), icon: cancelling.contains(b['id'].toString()) ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.cancel_outlined), label: const Text('Cancel seat hold'))),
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
                label: const Text('Submit bank transfer'),
              ));
            }),
            if (expired) const Text('This temporary hold has expired. Select an available seat again to reserve it.', style: TextStyle(color: Colors.orange, fontSize: 12)),
          ])));
        }),
      ]));
    },
  );
}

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
  bool busy = false;
  String? error;
  @override void dispose() { reference.dispose(); senderName.dispose(); last4.dispose(); super.dispose(); }
  Future<void> submit() async {
    if (reference.text.trim().length < 6 || senderName.text.trim().length < 2 || !RegExp(r'^[0-9]{4}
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
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Message not sent: $e')));
    } finally { if (mounted) setState(() => sending = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Message driver')),
    body: Column(children: [
      const MaterialBanner(content: Text('Use this chat for trip coordination. Do not share passwords, payment codes or sensitive personal information.'), actions: [SizedBox.shrink()]),
      Expanded(child: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Chat unavailable: ${snapshot.error}'), OutlinedButton(onPressed: refresh, child: const Text('Retry'))]));
        final items = snapshot.data ?? [];
        if (items.isEmpty) return const Center(child: Text('No messages yet. Send a message to the assigned driver.'));
        return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(12), children: items.map((raw) {
          final m = Map<String, dynamic>.from(raw); final mine = m['sender_user_id'] == currentUserId;
          return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(
            constraints: const BoxConstraints(maxWidth: 320), margin: const EdgeInsets.symmetric(vertical: 5), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: mine ? const Color(0xffE2F3E8) : Colors.white, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [if (!mine) Text(m['sender_name'] ?? 'Driver', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)), Text(m['body'] ?? ''), Text(m['created_at']?.toString() ?? '', style: const TextStyle(fontSize: 10, color: Colors.black54))]),
          ));
        }).toList()));
      })),
      SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 12), child: Row(children: [Expanded(child: TextField(controller: composer, minLines: 1, maxLines: 4, maxLength: 2000, decoration: const InputDecoration(hintText: 'Write a trip message', border: OutlineInputBorder(), counterText: ''))), const SizedBox(width: 8), IconButton.filled(onPressed: sending ? null : send, icon: sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send))]))),
    ]),
  );
}

class TicketsPage extends StatefulWidget { const TicketsPage({super.key, required this.api}); final ApiClient api; @override State<TicketsPage> createState() => _TicketsPageState(); }
class _TicketsPageState extends State<TicketsPage> { late Future<List<dynamic>> future = widget.api.tickets(); @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
  if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator()); if (snapshot.hasError) return Center(child: Text('Could not load tickets: ${snapshot.error}'));
  final items = snapshot.data ?? []; if (items.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No tickets yet. Tickets appear here only after a booking is successfully paid and confirmed.')));
  return RefreshIndicator(onRefresh: () async => setState(() => future = widget.api.tickets()), child: ListView(children: items.map((e) { final t = Map<String, dynamic>.from(e); return Card(margin: const EdgeInsets.all(12), child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [Text('Ethio Bus • ${t['public_ticket_code']}', style: const TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 8), if (t['revoked_at'] == null) QrImageView(data: t['qr_payload'], version: QrVersions.auto, size: 190) else const Text('This ticket has been revoked.', style: TextStyle(color: Colors.red)), Text('Seat ${t['seat_code'] ?? '—'} • ${t['currency']} ${((t['amount_minor'] as num) / 100).toStringAsFixed(2)}'), Text('Departure: ${t['departure_at'] ?? '—'}'), const Text('Keep this QR private and show it to the driver at boarding.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12))]))); }).toList()));
}); }


class NotificationsPage extends StatefulWidget { const NotificationsPage({super.key, required this.api}); final ApiClient api; @override State<NotificationsPage> createState() => _NotificationsPageState(); }
class _NotificationsPageState extends State<NotificationsPage> {
  late Future<List<dynamic>> future = widget.api.notifications();
  Future<void> refresh() async { final next = widget.api.notifications(); setState(() => future = next); await next; }
  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
    if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Could not load alerts: ${snapshot.error}'), OutlinedButton(onPressed: refresh, child: const Text('Retry'))]));
    final items = snapshot.data ?? [];
    if (items.isEmpty) return RefreshIndicator(onRefresh: refresh, child: ListView(children: const [SizedBox(height: 180), Center(child: Text('Your trip and booking alerts will appear here.'))]));
    return RefreshIndicator(onRefresh: refresh, child: ListView(children: items.map((raw) { final n = Map<String, dynamic>.from(raw); final read = n['read_at'] != null; return Card(child: ListTile(leading: Icon(read ? Icons.notifications_none : Icons.notifications_active, color: read ? Colors.grey : brandGreen), title: Text(n['title'] ?? 'Notification', style: TextStyle(fontWeight: read ? FontWeight.normal : FontWeight.bold)), subtitle: Text('${n['body'] ?? ''}\n${n['created_at'] ?? ''}'), isThreeLine: true, onTap: read ? null : () async { try { await widget.api.markNotificationRead(n['id'].toString()); await refresh(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not update alert: $e'))); } })); }).toList()));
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
    appBar: AppBar(title: const Text('Live bus tracking'), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<Map<String, dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Tracking is unavailable: ${snapshot.error}')));
      final data = snapshot.data!;
      final lat = (data['latitude'] as num?)?.toDouble();
      final lon = (data['longitude'] as num?)?.toDouble();
      final fresh = data['location_is_fresh'] == true;
      final hasPoint = lat != null && lon != null;
      final point = hasPoint ? LatLng(lat, lon) : const LatLng(9.03, 38.74);
      return ListView(padding: const EdgeInsets.all(16), children: [
        Text('${data['origin_city']} → ${data['destination_city']}', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [Chip(label: Text('Trip: ${data['trip_status']}')), Chip(avatar: Icon(fresh ? Icons.wifi : Icons.wifi_off, size: 16), label: Text(!hasPoint ? 'Waiting for driver GPS' : fresh ? 'Location live' : 'Location is stale'))]),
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
        if (!hasPoint) const Text('The driver has not shared a GPS position yet. Keep this page open or refresh later.'),
        if (hasPoint) Text('Last GPS update: ${data['location_recorded_at'] ?? data['location_captured_at'] ?? 'Unknown'}'),
        Text('Trip status: ${data['trip_status']}'),
        if (data['arrival_estimate_at'] != null) Text('Scheduled arrival estimate: ${data['arrival_estimate_at']}'),
        const Text('Map position updates approximately every 20 seconds while this screen is open. Arrival time is the scheduled estimate, not a traffic prediction.', style: TextStyle(fontSize: 12, color: Colors.black54)),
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
      if (!await Geolocator.isLocationServiceEnabled()) throw Exception('Location services are turned off. You can submit without GPS.');
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) throw Exception('Location permission was not granted. You can submit without GPS.');
      return await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)));
    } finally { if (mounted) setState(() => locating = false); }
  }
  Future<void> submit() async {
    if (description.text.trim().length < 5) { setState(() => error = 'Describe the issue in at least 5 characters.'); return; }
    setState(() { sending = true; error = null; });
    try {
      Position? position;
      try { position = await _currentPosition(); } catch (locationError) { if (mounted) setState(() => error = locationError.toString().replaceFirst('Exception: ', '')); }
      await widget.api.reportIncident(widget.tripId, category, severity, description.text.trim(), latitude: position?.latitude, longitude: position?.longitude);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Incident report submitted to the safety team.')));
      Navigator.pop(context);
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => sending = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Report a safety incident'), actions: [TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MyIncidentsPage(api: widget.api))), child: const Text('My reports'))]),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('Trip: ${widget.tripId}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(value: category, decoration: const InputDecoration(labelText: 'Incident type', border: OutlineInputBorder()),
        items: const [DropdownMenuItem(value:'medical',child:Text('Medical emergency')),DropdownMenuItem(value:'accident',child:Text('Accident')),DropdownMenuItem(value:'safety',child:Text('Safety concern')),DropdownMenuItem(value:'vehicle_breakdown',child:Text('Vehicle breakdown')),DropdownMenuItem(value:'road_hazard',child:Text('Road hazard')),DropdownMenuItem(value:'other',child:Text('Other'))],
        onChanged: (v) => setState(() => category = v ?? category)),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(value: severity, decoration: const InputDecoration(labelText: 'Severity', border: OutlineInputBorder()),
        items: const [DropdownMenuItem(value:'low',child:Text('Low')),DropdownMenuItem(value:'medium',child:Text('Medium')),DropdownMenuItem(value:'high',child:Text('High')),DropdownMenuItem(value:'critical',child:Text('Critical'))],
        onChanged: (v) => setState(() => severity = v ?? severity)),
      const SizedBox(height: 8),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: attachLocation, onChanged: sending ? null : (v) => setState(() => attachLocation = v), title: const Text('Attach current GPS location'), subtitle: Text(locating ? 'Getting location…' : 'Optional; only attached to this incident report')),
      const SizedBox(height: 8),
      TextField(controller: description, minLines: 4, maxLines: 7, maxLength: 2000, decoration: const InputDecoration(labelText: 'What happened?', hintText: 'Describe the incident and where it occurred.', border: OutlineInputBorder())),
      if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(error!, style: const TextStyle(color: Colors.red))),
      FilledButton.icon(onPressed: sending || locating ? null : submit, icon: const Icon(Icons.sos), label: Text(sending ? 'Submitting…' : 'Submit incident report')),
      const SizedBox(height: 10),
      const Text('If anyone is in immediate danger, contact local emergency services directly. This app report is not an emergency dispatch service.', style: TextStyle(fontSize: 12, color: Colors.black54)),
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
    appBar: AppBar(title: const Text('My incident reports'), actions: [IconButton(onPressed: () => setState(() => future = widget.api.myIncidents()), icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Text('Could not load reports: ${snapshot.error}'));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return const Center(child: Text('You have not submitted any incident reports.'));
      return ListView.builder(padding: const EdgeInsets.all(12), itemCount: items.length, itemBuilder: (context, i) {
        final item = Map<String,dynamic>.from(items[i]);
        return Card(child: ListTile(isThreeLine: true, leading: const Icon(Icons.health_and_safety_outlined),
          title: Text('${item['category']} • ${item['severity']}'), subtitle: Text('${item['description']}\nStatus: ${item['status']}\n${item['resolution_note'] ?? ''}')));
      });
    }),
  );
}
).hasMatch(last4.text.trim())) {
      setState(() => error = 'Enter a valid transfer reference, sender name, and last four account digits.');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      final result = await widget.api.submitBankTransfer(
        bookingId: widget.booking['id'].toString(),
        reference: reference.text.trim(),
        senderName: senderName.text.trim(),
        accountLast4: last4.text.trim(),
        idempotencyKey: const Uuid().v4(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Transfer submitted for operator review. Status: ${result['status']}. Your ticket is not issued until the deposit is verified.')));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override Widget build(BuildContext context) {
    final amount = ((widget.booking['amount_minor'] as num) / 100).toStringAsFixed(2);
    return Scaffold(
      appBar: AppBar(title: const Text('Bank transfer')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Official receiving account', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text('Bank: ${widget.instructions['bank_name'] ?? 'Not configured'}'),
          Text('Account name: ${widget.instructions['account_name'] ?? 'Not configured'}'),
          SelectableText('Account number: ${widget.instructions['account_number'] ?? 'Not configured'}'),
          Text('Amount: ${widget.booking['currency']} $amount', style: const TextStyle(fontWeight: FontWeight.bold)),
        ]))),
        const SizedBox(height: 10),
        const Text('Transfer only to the official account shown above. The operator will compare your reference and details with the bank statement. Do not submit until the transfer is complete.'),
        const SizedBox(height: 16),
        TextField(controller: reference, maxLength: 100, decoration: const InputDecoration(labelText: 'Bank transaction reference', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: senderName, maxLength: 120, decoration: const InputDecoration(labelText: 'Name on sending account', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: last4, keyboardType: TextInputType.number, maxLength: 4, decoration: const InputDecoration(labelText: 'Last four digits of sending account', border: OutlineInputBorder())),
        if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(error!, style: const TextStyle(color: Colors.red))),
        FilledButton.icon(onPressed: busy ? null : submit, icon: const Icon(Icons.send), label: Text(busy ? 'Submitting…' : 'Submit for verification')),
        const SizedBox(height: 10),
        const Text('Submitting these details does not confirm payment. Your booking remains pending until an operator verifies the deposit. QR tickets are issued only after verification.', style: TextStyle(fontSize: 12, color: Colors.black54)),
      ]),
    );
  }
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
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Message not sent: $e')));
    } finally { if (mounted) setState(() => sending = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Message driver')),
    body: Column(children: [
      const MaterialBanner(content: Text('Use this chat for trip coordination. Do not share passwords, payment codes or sensitive personal information.'), actions: [SizedBox.shrink()]),
      Expanded(child: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Chat unavailable: ${snapshot.error}'), OutlinedButton(onPressed: refresh, child: const Text('Retry'))]));
        final items = snapshot.data ?? [];
        if (items.isEmpty) return const Center(child: Text('No messages yet. Send a message to the assigned driver.'));
        return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.all(12), children: items.map((raw) {
          final m = Map<String, dynamic>.from(raw); final mine = m['sender_user_id'] == currentUserId;
          return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(
            constraints: const BoxConstraints(maxWidth: 320), margin: const EdgeInsets.symmetric(vertical: 5), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: mine ? const Color(0xffE2F3E8) : Colors.white, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [if (!mine) Text(m['sender_name'] ?? 'Driver', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)), Text(m['body'] ?? ''), Text(m['created_at']?.toString() ?? '', style: const TextStyle(fontSize: 10, color: Colors.black54))]),
          ));
        }).toList()));
      })),
      SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 12), child: Row(children: [Expanded(child: TextField(controller: composer, minLines: 1, maxLines: 4, maxLength: 2000, decoration: const InputDecoration(hintText: 'Write a trip message', border: OutlineInputBorder(), counterText: ''))), const SizedBox(width: 8), IconButton.filled(onPressed: sending ? null : send, icon: sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send))]))),
    ]),
  );
}

class TicketsPage extends StatefulWidget { const TicketsPage({super.key, required this.api}); final ApiClient api; @override State<TicketsPage> createState() => _TicketsPageState(); }
class _TicketsPageState extends State<TicketsPage> { late Future<List<dynamic>> future = widget.api.tickets(); @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
  if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator()); if (snapshot.hasError) return Center(child: Text('Could not load tickets: ${snapshot.error}'));
  final items = snapshot.data ?? []; if (items.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No tickets yet. Tickets appear here only after a booking is successfully paid and confirmed.')));
  return RefreshIndicator(onRefresh: () async => setState(() => future = widget.api.tickets()), child: ListView(children: items.map((e) { final t = Map<String, dynamic>.from(e); return Card(margin: const EdgeInsets.all(12), child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [Text('Ethio Bus • ${t['public_ticket_code']}', style: const TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 8), if (t['revoked_at'] == null) QrImageView(data: t['qr_payload'], version: QrVersions.auto, size: 190) else const Text('This ticket has been revoked.', style: TextStyle(color: Colors.red)), Text('Seat ${t['seat_code'] ?? '—'} • ${t['currency']} ${((t['amount_minor'] as num) / 100).toStringAsFixed(2)}'), Text('Departure: ${t['departure_at'] ?? '—'}'), const Text('Keep this QR private and show it to the driver at boarding.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12))]))); }).toList()));
}); }


class NotificationsPage extends StatefulWidget { const NotificationsPage({super.key, required this.api}); final ApiClient api; @override State<NotificationsPage> createState() => _NotificationsPageState(); }
class _NotificationsPageState extends State<NotificationsPage> {
  late Future<List<dynamic>> future = widget.api.notifications();
  Future<void> refresh() async { final next = widget.api.notifications(); setState(() => future = next); await next; }
  @override Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
    if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Could not load alerts: ${snapshot.error}'), OutlinedButton(onPressed: refresh, child: const Text('Retry'))]));
    final items = snapshot.data ?? [];
    if (items.isEmpty) return RefreshIndicator(onRefresh: refresh, child: ListView(children: const [SizedBox(height: 180), Center(child: Text('Your trip and booking alerts will appear here.'))]));
    return RefreshIndicator(onRefresh: refresh, child: ListView(children: items.map((raw) { final n = Map<String, dynamic>.from(raw); final read = n['read_at'] != null; return Card(child: ListTile(leading: Icon(read ? Icons.notifications_none : Icons.notifications_active, color: read ? Colors.grey : brandGreen), title: Text(n['title'] ?? 'Notification', style: TextStyle(fontWeight: read ? FontWeight.normal : FontWeight.bold)), subtitle: Text('${n['body'] ?? ''}\n${n['created_at'] ?? ''}'), isThreeLine: true, onTap: read ? null : () async { try { await widget.api.markNotificationRead(n['id'].toString()); await refresh(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not update alert: $e'))); } })); }).toList()));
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
    appBar: AppBar(title: const Text('Live bus tracking'), actions: [IconButton(onPressed: refresh, icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<Map<String, dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Tracking is unavailable: ${snapshot.error}')));
      final data = snapshot.data!;
      final lat = (data['latitude'] as num?)?.toDouble();
      final lon = (data['longitude'] as num?)?.toDouble();
      final fresh = data['location_is_fresh'] == true;
      final hasPoint = lat != null && lon != null;
      final point = hasPoint ? LatLng(lat, lon) : const LatLng(9.03, 38.74);
      return ListView(padding: const EdgeInsets.all(16), children: [
        Text('${data['origin_city']} → ${data['destination_city']}', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [Chip(label: Text('Trip: ${data['trip_status']}')), Chip(avatar: Icon(fresh ? Icons.wifi : Icons.wifi_off, size: 16), label: Text(!hasPoint ? 'Waiting for driver GPS' : fresh ? 'Location live' : 'Location is stale'))]),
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
        if (!hasPoint) const Text('The driver has not shared a GPS position yet. Keep this page open or refresh later.'),
        if (hasPoint) Text('Last GPS update: ${data['location_recorded_at'] ?? data['location_captured_at'] ?? 'Unknown'}'),
        Text('Trip status: ${data['trip_status']}'),
        if (data['arrival_estimate_at'] != null) Text('Scheduled arrival estimate: ${data['arrival_estimate_at']}'),
        const Text('Map position updates approximately every 20 seconds while this screen is open. Arrival time is the scheduled estimate, not a traffic prediction.', style: TextStyle(fontSize: 12, color: Colors.black54)),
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
      if (!await Geolocator.isLocationServiceEnabled()) throw Exception('Location services are turned off. You can submit without GPS.');
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) throw Exception('Location permission was not granted. You can submit without GPS.');
      return await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)));
    } finally { if (mounted) setState(() => locating = false); }
  }
  Future<void> submit() async {
    if (description.text.trim().length < 5) { setState(() => error = 'Describe the issue in at least 5 characters.'); return; }
    setState(() { sending = true; error = null; });
    try {
      Position? position;
      try { position = await _currentPosition(); } catch (locationError) { if (mounted) setState(() => error = locationError.toString().replaceFirst('Exception: ', '')); }
      await widget.api.reportIncident(widget.tripId, category, severity, description.text.trim(), latitude: position?.latitude, longitude: position?.longitude);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Incident report submitted to the safety team.')));
      Navigator.pop(context);
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => sending = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Report a safety incident'), actions: [TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MyIncidentsPage(api: widget.api))), child: const Text('My reports'))]),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('Trip: ${widget.tripId}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(value: category, decoration: const InputDecoration(labelText: 'Incident type', border: OutlineInputBorder()),
        items: const [DropdownMenuItem(value:'medical',child:Text('Medical emergency')),DropdownMenuItem(value:'accident',child:Text('Accident')),DropdownMenuItem(value:'safety',child:Text('Safety concern')),DropdownMenuItem(value:'vehicle_breakdown',child:Text('Vehicle breakdown')),DropdownMenuItem(value:'road_hazard',child:Text('Road hazard')),DropdownMenuItem(value:'other',child:Text('Other'))],
        onChanged: (v) => setState(() => category = v ?? category)),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(value: severity, decoration: const InputDecoration(labelText: 'Severity', border: OutlineInputBorder()),
        items: const [DropdownMenuItem(value:'low',child:Text('Low')),DropdownMenuItem(value:'medium',child:Text('Medium')),DropdownMenuItem(value:'high',child:Text('High')),DropdownMenuItem(value:'critical',child:Text('Critical'))],
        onChanged: (v) => setState(() => severity = v ?? severity)),
      const SizedBox(height: 8),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: attachLocation, onChanged: sending ? null : (v) => setState(() => attachLocation = v), title: const Text('Attach current GPS location'), subtitle: Text(locating ? 'Getting location…' : 'Optional; only attached to this incident report')),
      const SizedBox(height: 8),
      TextField(controller: description, minLines: 4, maxLines: 7, maxLength: 2000, decoration: const InputDecoration(labelText: 'What happened?', hintText: 'Describe the incident and where it occurred.', border: OutlineInputBorder())),
      if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(error!, style: const TextStyle(color: Colors.red))),
      FilledButton.icon(onPressed: sending || locating ? null : submit, icon: const Icon(Icons.sos), label: Text(sending ? 'Submitting…' : 'Submit incident report')),
      const SizedBox(height: 10),
      const Text('If anyone is in immediate danger, contact local emergency services directly. This app report is not an emergency dispatch service.', style: TextStyle(fontSize: 12, color: Colors.black54)),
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
    appBar: AppBar(title: const Text('My incident reports'), actions: [IconButton(onPressed: () => setState(() => future = widget.api.myIncidents()), icon: const Icon(Icons.refresh))]),
    body: FutureBuilder<List<dynamic>>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Text('Could not load reports: ${snapshot.error}'));
      final items = snapshot.data ?? [];
      if (items.isEmpty) return const Center(child: Text('You have not submitted any incident reports.'));
      return ListView.builder(padding: const EdgeInsets.all(12), itemCount: items.length, itemBuilder: (context, i) {
        final item = Map<String,dynamic>.from(items[i]);
        return Card(child: ListTile(isThreeLine: true, leading: const Icon(Icons.health_and_safety_outlined),
          title: Text('${item['category']} • ${item['severity']}'), subtitle: Text('${item['description']}\nStatus: ${item['status']}\n${item['resolution_note'] ?? ''}')));
      });
    }),
  );
}
