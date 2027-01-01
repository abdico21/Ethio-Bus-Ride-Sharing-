import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ethio_bus_passenger/main.dart' as passenger;
import 'package:ethio_bus_driver/main.dart' as driver;
import 'package:ethio_bus_operator/main.dart' as operator_app;
import 'package:ethio_bus_admin/main.dart' as admin;

const String apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://ethio-bus-api-staging-90so.onrender.com/api/v1',
);
const String supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://dsfgquxloatkaewcrobl.supabase.co',
);
const String supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

const List<String> supportedLanguageCodes = ['en', 'am', 'om', 'ti', 'so', 'aa'];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseAnonKey.isEmpty) {
    runApp(const RubiConfigurationApp());
    return;
  }

  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  // Push delivery is optional; in-app notifications remain available without Firebase setup.
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Firebase native configuration may be added independently for the unified Android app.
  }
  runApp(const RubiBusRideApp());
}

ThemeData _rubiUnifiedTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final primary = isDark ? const Color(0xffE16B80) : const Color(0xffC62845);
  final background = isDark ? const Color(0xff181012) : const Color(0xffF8F6F7);
  final surface = isDark ? const Color(0xff271B1D) : const Color(0xffFFFFFF);
  final textColor = isDark ? const Color(0xffF1EEEF) : const Color(0xff423436);
  final borderColor = isDark ? const Color(0xff76636A) : const Color(0xffA78E93);
  final scheme = ColorScheme.fromSeed(seedColor: primary, brightness: brightness).copyWith(
    primary: primary,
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
        borderSide: BorderSide(color: primary, width: 1.6),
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

enum WorkspaceRole { passenger, driver, operator, admin }

WorkspaceRole? _workspaceRoleFromValue(String value) {
  switch (value.trim().toLowerCase()) {
    case 'passenger':
      return WorkspaceRole.passenger;
    case 'driver':
      return WorkspaceRole.driver;
    case 'operator':
      return WorkspaceRole.operator;
    case 'admin':
      return WorkspaceRole.admin;
    default:
      return null;
  }
}

/// Reads only server-returned profile roles. Client-side role filtering is a UI convenience;
/// every protected operation remains authorized by the FastAPI backend.
Set<WorkspaceRole> workspaceRolesFromProfile(Map<String, dynamic> profile) {
  final rawRoles = profile['roles'];
  if (rawRoles is! List) return <WorkspaceRole>{};
  return rawRoles
      .whereType<String>()
      .map(_workspaceRoleFromValue)
      .whereType<WorkspaceRole>()
      .toSet();
}

class RubiConfigurationApp extends StatelessWidget {
  const RubiConfigurationApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ሩቢ ባስ ራይድ / Rubi Bus Ride-Sharing',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xffC8102E)),
        useMaterial3: true,
      ),
      home: const Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Rubi Bus Ride-Sharing needs the staging Supabase public anon key. '
                'Build with SUPABASE_URL, SUPABASE_ANON_KEY, and API_BASE_URL dart-defines. '
                'Never use a service-role or secret key in this mobile app.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RubiBusRideApp extends StatefulWidget {
  const RubiBusRideApp({super.key});

  @override
  State<RubiBusRideApp> createState() => _RubiBusRideAppState();
}

class _RubiBusRideAppState extends State<RubiBusRideApp> {
  Locale _locale = const Locale('en');

  @override
  void initState() {
    super.initState();
    _loadLocale();
  }

  Future<void> _loadLocale() async {
    final preferences = await SharedPreferences.getInstance();
    final code = preferences.getString('app_locale');
    if (!mounted || code == null || !supportedLanguageCodes.contains(code)) return;
    setState(() => _locale = Locale(code));
  }

  Future<void> _setLocale(String code) async {
    if (!supportedLanguageCodes.contains(code)) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('app_locale', code);
    if (mounted) setState(() => _locale = Locale(code));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ሩቢ ባስ ራይድ / Rubi Bus Ride-Sharing',
      debugShowCheckedModeBanner: false,
      locale: _locale,
      supportedLocales: const [
        Locale('en'),
        Locale('am'),
        Locale('om'),
        Locale('ti'),
        Locale('so'),
        Locale('aa'),
      ],
      theme: _rubiUnifiedTheme(Brightness.light),
      darkTheme: _rubiUnifiedTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: WorkspaceChooser(locale: _locale, onLocaleChanged: _setLocale),
    );
  }
}

class _RubiBrandMark extends StatelessWidget {
  const _RubiBrandMark({this.size = 80});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(size * 0.25),
            ),
            child: SizedBox(width: size, height: size),
          ),
          Icon(
            Icons.route_rounded,
            size: size * 0.68,
            color: const Color(0xffC62845),
          ),
          Positioned(
            top: size * 0.09,
            right: size * 0.11,
            child: Container(
              width: size * 0.30,
              height: size * 0.30,
              decoration: const BoxDecoration(
                color: Color(0xffC62845),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.location_on_rounded,
                color: Colors.white,
                size: size * 0.23,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WorkspaceChooser extends StatefulWidget {
  const WorkspaceChooser({
    super.key,
    required this.locale,
    required this.onLocaleChanged,
  });

  final Locale locale;
  final ValueChanged<String> onLocaleChanged;

  @override
  State<WorkspaceChooser> createState() => _WorkspaceChooserState();
}

class _WorkspaceChooserState extends State<WorkspaceChooser> {
  bool _signedIn = false;
  bool _loading = true;
  Set<WorkspaceRole> _roles = <WorkspaceRole>{};
  String? _error;
  WorkspaceRole? _openingRole;
  StreamSubscription<AuthState>? _authSubscription;

  @override
  void initState() {
    super.initState();
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((_) {
      _refreshProfile();
    });
    _refreshProfile();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  Future<Set<WorkspaceRole>> _fetchRoles() async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) return <WorkspaceRole>{};
    final response = await Dio(
      BaseOptions(
        baseUrl: apiBaseUrl,
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 20),
        headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      ),
    ).get('/users/me');
    return workspaceRolesFromProfile(Map<String, dynamic>.from(response.data));
  }

  Future<void> _refreshProfile() async {
    final hasSession = Supabase.instance.client.auth.currentSession != null;
    if (!hasSession) {
      if (!mounted) return;
      setState(() {
        _signedIn = false;
        _loading = false;
        _roles = <WorkspaceRole>{};
        _error = null;
      });
      return;
    }

    if (mounted) {
      setState(() {
        _signedIn = true;
        _loading = true;
        _error = null;
      });
    }
    try {
      final roles = await _fetchRoles();
      if (!mounted) return;
      setState(() {
        _roles = roles;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not verify your assigned workspaces. $error';
      });
    }
  }

  String _text(String key) => _copy(widget.locale.languageCode, key);

  Future<void> _openWorkspace(WorkspaceRole role) async {
    if (_openingRole != null) return;
    setState(() => _openingRole = role);
    try {
      Widget app;
      switch (role) {
        case WorkspaceRole.passenger:
          app = const passenger.PassengerApp();
          break;
        case WorkspaceRole.driver:
          app = const driver.DriverApp();
          break;
        case WorkspaceRole.operator:
          app = const operator_app.OperatorApp();
          break;
        case WorkspaceRole.admin:
          app = const admin.EthioBusAdminApp();
          break;
      }

      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => WorkspaceHost(role: role, child: app),
        ),
      );
      await _refreshProfile();
    } finally {
      if (mounted) setState(() => _openingRole = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Keep workspace order predictable even when the server returns roles
    // in a different order for different accounts.
    final rolesToShow = WorkspaceRole.values
        .where((role) => !_signedIn || _roles.contains(role))
        .toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 18,
        title: const Text(
          'ሩቢ ባስ ራይድ',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: _text('language'),
            icon: const Icon(Icons.translate),
            onSelected: widget.onLocaleChanged,
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'en', child: Text('English')),
              PopupMenuItem(value: 'am', child: Text('አማርኛ')),
              PopupMenuItem(value: 'om', child: Text('Afaan Oromoo')),
              PopupMenuItem(value: 'ti', child: Text('ትግርኛ')),
              PopupMenuItem(value: 'so', child: Text('Soomaali')),
              PopupMenuItem(value: 'aa', child: Text('Qafar Af')),
            ],
          ),
          IconButton(
            tooltip: _text('refresh'),
            onPressed: _refreshProfile,
            icon: const Icon(Icons.refresh),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshProfile,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Theme.of(context).colorScheme.primary,
                    Color.lerp(
                      Theme.of(context).colorScheme.primary,
                      const Color(0xff4B1020),
                      0.22,
                    )!,
                  ],
                ),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 92,
                        height: 92,
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.30),
                          ),
                        ),
                        child: const _RubiBrandMark(size: 78),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'ሩቢ ባስ ራይድ',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 23,
                                height: 1.15,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 7),
                            const Text(
                              'TRAVEL  •  SHARE  •  CONNECT',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                letterSpacing: 1.05,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _text('brandSubtitle'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                height: 1.3,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    _signedIn ? _text('signedInHint') : _text('signInHint'),
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.94),
                      fontSize: 14,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Text(
              _text('chooseWorkspace'),
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 6),
            Text(
              _signedIn ? _text('authorizedHint') : _text('selectToSignIn'),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 16),
            if (_loading && _signedIn)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              _MessagePanel(
                icon: Icons.shield_outlined,
                message: _error!,
                actionLabel: _text('retry'),
                onAction: _refreshProfile,
              )
            else if (rolesToShow.isEmpty && _signedIn)
              _MessagePanel(
                icon: Icons.lock_outline,
                message: _text('noRoles'),
                actionLabel: _text('signOut'),
                onAction: () => Supabase.instance.client.auth.signOut(),
              )
            else
              ...rolesToShow.map((role) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _WorkspaceCard(
                      role: role,
                      localeCode: widget.locale.languageCode,
                      isOpening: _openingRole == role,
                      enabled: _openingRole == null,
                      onTap: () => _openWorkspace(role),
                    ),
                  )),
            const SizedBox(height: 12),
            Text(
              _text('securityHint'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 12),
            if (_signedIn)
              OutlinedButton.icon(
                onPressed: () => Supabase.instance.client.auth.signOut(),
                icon: const Icon(Icons.logout),
                label: Text(_text('signOut')),
              ),
          ],
        ),
      ),
    );
  }
}

class _WorkspaceCard extends StatelessWidget {
  const _WorkspaceCard({
    required this.role,
    required this.localeCode,
    required this.onTap,
    required this.enabled,
    required this.isOpening,
  });

  final WorkspaceRole role;
  final String localeCode;
  final VoidCallback onTap;
  final bool enabled;
  final bool isOpening;

  @override
  Widget build(BuildContext context) {
    final metadata = _workspaceMetadata[role]!;
    final title = _copy(localeCode, metadata.titleKey);
    final subtitle = _copy(localeCode, metadata.subtitleKey);
    final colors = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      enabled: enabled,
      label: '$title. $subtitle',
      child: Card(
        clipBehavior: Clip.antiAlias,
        color: colors.surface,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: enabled ? onTap : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 96),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Row(
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: metadata.color.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(metadata.icon, color: metadata.color, size: 29),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: colors.onSurface,
                              ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          subtitle,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                                height: 1.35,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (isOpening)
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: metadata.color,
                      ),
                    )
                  else
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: metadata.color.withOpacity(0.08),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: 19,
                        color: enabled ? metadata.color : colors.outline,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WorkspaceHost extends StatefulWidget {
  const WorkspaceHost({super.key, required this.role, required this.child});

  final WorkspaceRole role;
  final Widget child;

  @override
  State<WorkspaceHost> createState() => _WorkspaceHostState();
}

class _WorkspaceHostState extends State<WorkspaceHost> {
  StreamSubscription<AuthState>? _authSubscription;
  bool _checking = true;
  bool? _authorized;
  String? _error;

  @override
  void initState() {
    super.initState();
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((_) {
      _verifyAccess();
    });
    _verifyAccess();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  Future<void> _verifyAccess() async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _authorized = null;
        _error = null;
      });
      return;
    }

    if (mounted) {
      setState(() {
        _checking = true;
        _error = null;
      });
    }
    try {
      final response = await Dio(
        BaseOptions(
          baseUrl: apiBaseUrl,
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 20),
          headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
        ),
      ).get('/users/me');
      final roles = workspaceRolesFromProfile(Map<String, dynamic>.from(response.data));
      if (!mounted) return;
      setState(() {
        _authorized = roles.contains(widget.role);
        _checking = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _authorized = false;
        _checking = false;
        _error = 'Workspace access could not be verified. $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null || _authorized == false) {
      return Scaffold(
        appBar: AppBar(title: const Text('Rubi Bus Ride-Sharing')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 42),
                const SizedBox(height: 12),
                Text(
                  _error ?? 'Your account is not assigned to this workspace.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    await Supabase.instance.client.auth.signOut();
                    if (mounted) Navigator.of(context).pop();
                  },
                  child: const Text('Sign out and return'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Back to workspaces'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return widget.child;
  }
}

class _MessagePanel extends StatelessWidget {
  const _MessagePanel({
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            Icon(icon, size: 32),
            const SizedBox(height: 10),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}

class _WorkspaceMetadata {
  const _WorkspaceMetadata({
    required this.titleKey,
    required this.subtitleKey,
    required this.icon,
    required this.color,
  });

  final String titleKey;
  final String subtitleKey;
  final IconData icon;
  final Color color;
}

const Map<WorkspaceRole, _WorkspaceMetadata> _workspaceMetadata = {
  WorkspaceRole.passenger: _WorkspaceMetadata(
    titleKey: 'passenger',
    subtitleKey: 'passengerSubtitle',
    icon: Icons.airline_seat_recline_extra,
    color: Color(0xffC62845),
  ),
  WorkspaceRole.driver: _WorkspaceMetadata(
    titleKey: 'driver',
    subtitleKey: 'driverSubtitle',
    icon: Icons.drive_eta,
    color: Color(0xff2463C5),
  ),
  WorkspaceRole.operator: _WorkspaceMetadata(
    titleKey: 'operator',
    subtitleKey: 'operatorSubtitle',
    icon: Icons.business_center,
    color: Color(0xff16834A),
  ),
  WorkspaceRole.admin: _WorkspaceMetadata(
    titleKey: 'admin',
    subtitleKey: 'adminSubtitle',
    icon: Icons.admin_panel_settings,
    color: Color(0xff7042A5),
  ),
};

const Map<String, Map<String, String>> _translations = {
  'en': {
    'language': 'Language',
    'refresh': 'Refresh access',
    'brandSubtitle': 'One app. Four workspaces. Your journey starts here.',
    'signedInHint': 'Choose one of the workspaces assigned to your account.',
    'signInHint': 'Choose a workspace. Sign in with your existing account to continue.',
    'chooseWorkspace': 'Choose your workspace',
    'authorizedHint': 'Only workspaces assigned to your account are shown.',
    'selectToSignIn': 'Sign in inside the workspace using your existing account.',
    'retry': 'Try again',
    'noRoles': 'Your account has no active workspace assignment. Contact an administrator.',
    'signOut': 'Sign out',
    'securityHint': 'Access is checked against your account by the staging server.',
    'passenger': 'Passenger',
    'passengerSubtitle': 'Find trips, book seats, tickets, wallet and receipts',
    'driver': 'Driver',
    'driverSubtitle': 'GPS, shared rides, passenger requests and trip operations',
    'operator': 'Operator',
    'operatorSubtitle': 'Fleet, schedules, bank-transfer review and boarding',
    'admin': 'Admin',
    'adminSubtitle': 'Platform oversight, users, roles and reports',
  },
  'am': {
    'language': 'ቋንቋ',
    'refresh': 'መዳረሻን አድስ',
    'brandSubtitle': 'አንድ መተግበሪያ። አራት የሥራ ክፍሎች።',
    'signedInHint': 'ለመለያዎ የተፈቀዱ የሥራ ክፍሎችን ይምረጡ።',
    'signInHint': 'የሥራ ክፍል ይምረጡና በነባር መለያዎ ይግቡ።',
    'chooseWorkspace': 'የሥራ ክፍልዎን ይምረጡ',
    'authorizedHint': 'ለመለያዎ የተፈቀዱ ክፍሎች ብቻ ይታያሉ።',
    'selectToSignIn': 'ለመቀጠል በነባር መለያዎ ይግቡ።',
    'retry': 'እንደገና ይሞክሩ',
    'noRoles': 'ለመለያዎ የተመደበ የሥራ ክፍል የለም። አስተዳዳሪን ያነጋግሩ።',
    'signOut': 'ውጣ',
    'securityHint': 'የመዳረሻ ፈቃድ በስታጂንግ ሰርቨር ይረጋገጣል።',
    'passenger': 'ተሳፋሪ',
    'passengerSubtitle': 'ጉዞ ይፈልጉ፣ ወንበር ይያዙ፣ ቲኬትና ደረሰኝ',
    'driver': 'አሽከርካሪ',
    'driverSubtitle': 'GPS፣ የጋራ ጉዞ፣ የተሳፋሪ ጥያቄዎች',
    'operator': 'ኦፕሬተር',
    'operatorSubtitle': 'ተሽከርካሪዎች፣ መርሃ ግብር፣ የባንክ ማረጋገጫ',
    'admin': 'አስተዳዳሪ',
    'adminSubtitle': 'ተጠቃሚዎች፣ ፈቃዶችና ሪፖርቶች',
  },
  'om': {
    'language': 'Afaan',
    'refresh': 'Eeyyama haaromsi',
    'brandSubtitle': 'Appii tokko. Kutaa hojii afur.',
    'signedInHint': 'Kutaa hojii akkaawuntii keetiif hayyamame filadhu.',
    'signInHint': 'Kutaa hojii filadhu; itti fufuuf akkaawuntii kee fayyadami.',
    'chooseWorkspace': 'Kutaa hojii filadhu',
    'authorizedHint': 'Kutaan hojii akkaawuntii keetiif hayyamame qofa mul’ata.',
    'selectToSignIn': 'Kutaa hojii keessatti akkaawuntii kee fayyadamuun seeni.',
    'retry': 'Irra deebi’i',
    'noRoles': 'Akkaawuntiin kee kutaa hojii hin qabu. Bulchaa qunnami.',
    'signOut': 'Ba’i',
    'securityHint': 'Eeyyamni tajaajila staging irratti mirkanaa’a.',
    'passenger': 'Imaltuu',
    'passengerSubtitle': 'Imala barbaadi, teessoo qabsiisi, tikitii fi nagahee',
    'driver': 'Konkolaachisaa',
    'driverSubtitle': 'GPS, imala waliinii fi hojii imalaa',
    'operator': 'Ogeessa hojii',
    'operatorSubtitle': 'Fleenii, sagantaa fi mirkaneessa baankii',
    'admin': 'Bulchaa',
    'adminSubtitle': 'Fayyadamtoota, gahee fi gabaasa',
  },
  'ti': {
    'language': 'ቋንቋ',
    'refresh': 'ፍቓድ ኣሐድስ',
    'brandSubtitle': 'ሓደ መተግበሪ። ኣርባዕተ ክፍልታት ስራሕ።',
    'signedInHint': 'ንሕሳብካ ዝተፈቕዱ ክፍልታት ምረጽ።',
    'signInHint': 'ክፍሊ ስራሕ ምረጽን ብነባሪ ሕሳብካ እቶ።',
    'chooseWorkspace': 'ክፍሊ ስራሕካ ምረጽ',
    'authorizedHint': 'ንሕሳብካ ዝተፈቕዱ ክፍልታት ጥራይ ይርኣዩ።',
    'selectToSignIn': 'ንምቕጻል ብነባሪ ሕሳብካ እቶ።',
    'retry': 'ደጊምካ ፈትን',
    'noRoles': 'ንሕሳብካ ዝተመደበ ክፍሊ የለን። ኣማሓዳሪ ርኸብ።',
    'signOut': 'ውጻእ',
    'securityHint': 'ፍቓድ ብሰርቨር ስታጂንግ ይረጋገጽ።',
    'passenger': 'ተጓዓዚ',
    'passengerSubtitle': 'ጉዕዞ ድለ፣ መቐመጢ ሓዝ፣ ቲኬትን ደረሰኝን',
    'driver': 'ኣሽከርካሪ',
    'driverSubtitle': 'GPS፣ ሓባራዊ ጉዕዞን ስራሕ ጉዕዞን',
    'operator': 'ኦፐሬተር',
    'operatorSubtitle': 'ተሽከርከርቲ፣ መደብን ምርግጋጽ ባንክን',
    'admin': 'ኣስተዳዳሪ',
    'adminSubtitle': 'ተጠቀምቲ፣ ፍቓዳትን ጸብጻባትን',
  },
  'so': {
    'language': 'Luqad',
    'refresh': 'Cusboonaysii oggolaanshaha',
    'brandSubtitle': 'Hal app. Afar goobood oo shaqo.',
    'signedInHint': 'Dooro goobaha shaqo ee akoonkaaga loo oggolaaday.',
    'signInHint': 'Dooro goob shaqo oo ku gal akoonkaagii hore.',
    'chooseWorkspace': 'Dooro goobtaada shaqo',
    'authorizedHint': 'Kaliya goobaha akoonkaaga loo oggolaaday ayaa muuqda.',
    'selectToSignIn': 'Ku gal akoonkaagii hore gudaha goobta shaqada.',
    'retry': 'Mar kale isku day',
    'noRoles': 'Akoonkaaga looma qoondeyn goob shaqo. La xiriir maamule.',
    'signOut': 'Ka bax',
    'securityHint': 'Adeegga staging ayaa xaqiijiya oggolaanshaha.',
    'passenger': 'Rakaab',
    'passengerSubtitle': 'Raadi safarro, qabsasho, tigidh iyo rasiid',
    'driver': 'Darawal',
    'driverSubtitle': 'GPS, safarro wadaag ah iyo codsiyada rakaabka',
    'operator': 'Hawl-wadeen',
    'operatorSubtitle': 'Gaadiid, jadwal iyo hubinta wareejinta bangiga',
    'admin': 'Maamule',
    'adminSubtitle': 'Isticmaaleyaal, doorar iyo warbixinno',
  },
  'aa': {
    'language': 'Af',
    'refresh': 'Oggolaansho cusboonaysii',
    'brandSubtitle': 'App hinnay. Qafar shaqo goob.',
    'signedInHint': 'Akawntik ku oggolte shaqo goobitte doorit.',
    'signInHint': 'Shaqo goob doorit, akawntik ku xoqoy.',
    'chooseWorkspace': 'Ku shaqo goob doorit',
    'authorizedHint': 'Akawntik ku oggolte goobitte hinnay tan faxximta.',
    'selectToSignIn': 'Ku akawntik xoqoy, gexoh.',
    'retry': 'Tatrus',
    'noRoles': 'Akawntik ku shaqo goob malta. Maamuleh coyi.',
    'signOut': 'Yayyo',
    'securityHint': 'Oggolitte staging server aracal xaqiijita.',
    'passenger': 'Passenger',
    'passengerSubtitle': 'Safar gex, kursi qambis, ticket kee receipt',
    'driver': 'Driver',
    'driverSubtitle': 'GPS, wadaag safar kee rakaab codsi',
    'operator': 'Operator',
    'operatorSubtitle': 'Gaadiid, jadwal kee bank transfer xaqiijis',
    'admin': 'Admin',
    'adminSubtitle': 'Isticmaaley, role kee report',
  },
};

String _copy(String languageCode, String key) {
  return _translations[languageCode]?[key] ?? _translations['en']![key] ?? key;
}
