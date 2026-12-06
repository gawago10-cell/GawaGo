import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../core/api/gawago_api.dart';
import '../core/api/otp_models.dart';
import '../core/auth/account_role.dart';
import '../core/errors/api_error.dart';
import '../core/storage/session_storage.dart';
import '../core/theme/gawago_colors.dart';
import '../shared/constants/gawago_options.dart';
import '../shared/utils/map_tile_guard.dart';
import '../shared/utils/signup_validation.dart';
import '../shared/widgets/authenticated_shell.dart' show gawagoTextTheme;
import '../shared/widgets/intro_splash.dart';
import '../shared/widgets/otp_channel_widgets.dart';
import '../shared/widgets/otp_code_field.dart';
import '../shared/widgets/terms_agreement_dialog.dart';
import '../features/worker/presentation/worker_home_screen.dart';
import '../features/household/presentation/household_home_screen.dart';
import '../features/admin/presentation/admin_home_screen.dart';
import '../features/chat/presentation/chat_dock.dart';

class GawaGoApp extends StatefulWidget {
  const GawaGoApp({super.key});

  @override
  State<GawaGoApp> createState() => _GawaGoAppState();
}

class _GawaGoAppState extends State<GawaGoApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    SessionStorage.sessionExpired.addListener(_handleExpiredSession);
  }

  @override
  void dispose() {
    SessionStorage.sessionExpired.removeListener(_handleExpiredSession);
    super.dispose();
  }

  void _handleExpiredSession() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LandingPage()),
        (route) => false,
      );
      final reason = SessionStorage.endedMessage;
      SessionStorage.endedMessage = null;
      _messengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(reason ?? 'Your session expired. Please log in again.'),
          duration: Duration(seconds: reason == null ? 4 : 8),
        ),
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _messengerKey,
      title: 'GawaGo',
      debugShowCheckedModeBanner: false,
      theme: _landingTheme(),
      home: const _SessionGate(),
      // The floating chat over every signed-in screen, as on the website;
      // it hides behind dialogs and menus.
      navigatorObservers: [ChatDock.observer],
      builder: (context, child) =>
          ChatDockHost(child: child ?? const SizedBox.shrink()),
    );
  }
}

ThemeData _landingTheme() {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: GawaGoColors.fontBody,
    scaffoldBackgroundColor: GawaGoColors.deepGreen,
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: GawaGoColors.primary,
          brightness: Brightness.dark,
        ).copyWith(
          primary: GawaGoColors.primary,
          onPrimary: GawaGoColors.onPrimary,
        ),
  );
  return base.copyWith(textTheme: gawagoTextTheme(base.textTheme));
}

class _SessionGate extends StatefulWidget {
  const _SessionGate();

  @override
  State<_SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<_SessionGate> {
  late final Future<AuthSession?> _session = SessionStorage.restore();
  // The brand intro plays once per launch, over the landing page, and only
  // for someone signed out -- a signed-in user goes straight to their home.
  bool _introDone = false;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AuthSession?>(
      future: _session,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            backgroundColor: GawaGoColors.deepGreen,
            body: Center(
              child: CircularProgressIndicator(color: GawaGoColors.primary),
            ),
          );
        }

        final session = snapshot.data;
        if (session == null || !session.isAuthenticated) {
          // Kept in one Stack either way so removing the intro doesn't
          // rebuild the landing page (and refetch its live counts).
          return Stack(
            children: [
              const LandingPage(),
              if (!_introDone)
                Positioned.fill(
                  child: IntroSplash(
                    onDone: () => setState(() => _introDone = true),
                  ),
                ),
            ],
          );
        }
        void onLogout() {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const LandingPage()),
            (route) => false,
          );
        }

        return switch (accountRoleFrom(session.role)) {
          AccountRole.household => HouseholdHomeScreen(onLogout: onLogout),
          AccountRole.admin || AccountRole.superadmin => AdminHomeScreen(
            isSuperAdmin:
                accountRoleFrom(session.role) == AccountRole.superadmin,
            onLogout: onLogout,
          ),
          AccountRole.worker => WorkerHomeScreen(onLogout: onLogout),
          // A stored session with an unknown role never opens the worker app.
          null => const UnsupportedAccountScreen(),
        };
      },
    );
  }
}

/// Shown instead of any role's home when a stored session carries a role the
/// app doesn't recognise. Clears that session so the next launch starts clean.
class UnsupportedAccountScreen extends StatefulWidget {
  const UnsupportedAccountScreen({super.key});

  @override
  State<UnsupportedAccountScreen> createState() =>
      _UnsupportedAccountScreenState();
}

class _UnsupportedAccountScreenState extends State<UnsupportedAccountScreen> {
  @override
  void initState() {
    super.initState();
    GawaGoApi.logout();
    SessionStorage.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.no_accounts_outlined,
                  size: 48,
                  color: Colors.white70,
                ),
                const SizedBox(height: 16),
                const Text(
                  "This account type isn't supported in the app.",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Please sign in again.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const LandingPage()),
                    (route) => false,
                  ),
                  child: const Text('Back to sign in'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum LandingMode { stats, login, signupChoice, householdSignup, workerSignup }

class LandingPage extends StatefulWidget {
  const LandingPage({super.key});

  @override
  State<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends State<LandingPage> {
  LandingMode _mode = LandingMode.stats;

  void _setMode(LandingMode mode) {
    setState(() => _mode = mode);
  }

  void _openWorkerDashboard() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WorkerHomeScreen(
          onLogout: () {
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const LandingPage()),
              (route) => false,
            );
          },
        ),
      ),
    );
  }

  void _openHouseholdDashboard() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HouseholdHomeScreen(
          onLogout: () {
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const LandingPage()),
              (route) => false,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 380;
    final horizontalPadding = compact ? 18.0 : 22.0;

    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.72, -0.12),
            radius: 1.08,
            colors: [Color(0xFF34432A), GawaGoColors.deepGreen],
            stops: [0.0, 0.72],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              6,
              horizontalPadding,
              28,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight:
                    size.height -
                    MediaQuery.paddingOf(context).top -
                    MediaQuery.paddingOf(context).bottom -
                    34,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TopNav(
                    onLogin: () => _setMode(LandingMode.login),
                    onSignup: () => _setMode(LandingMode.signupChoice),
                  ),
                  SizedBox(height: compact ? 18 : 22),
                  const _LocationPill(),
                  SizedBox(height: compact ? 24 : 30),
                  _HeroHeadline(compact: compact),
                  const SizedBox(height: 22),
                  const _HeroCopy(),
                  const SizedBox(height: 34),
                  _HeroActions(
                    onPostJob: () => _setMode(LandingMode.householdSignup),
                    onFindWork: () => _setMode(LandingMode.workerSignup),
                  ),
                  const SizedBox(height: 34),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    child: _LandingPanel(
                      mode: _mode,
                      onStats: () => _setMode(LandingMode.stats),
                      onLogin: () => _setMode(LandingMode.login),
                      onWorkerDashboard: _openWorkerDashboard,
                      onHouseholdDashboard: _openHouseholdDashboard,
                      onSignupChoice: () => _setMode(LandingMode.signupChoice),
                      onHouseholdSignup: () =>
                          _setMode(LandingMode.householdSignup),
                      onWorkerSignup: () => _setMode(LandingMode.workerSignup),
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

class _TopNav extends StatelessWidget {
  const _TopNav({required this.onLogin, required this.onSignup});

  final VoidCallback onLogin;
  final VoidCallback onSignup;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: 'Gawa'),
                TextSpan(
                  text: 'Go',
                  style: TextStyle(color: GawaGoColors.primary),
                ),
              ],
            ),
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w900,
              letterSpacing: 0,
            ),
          ),
        ),
        _NavButton(label: 'Login', outlined: true, onPressed: onLogin),
        const SizedBox(width: 10),
        _NavButton(label: 'Sign Up', onPressed: onSignup),
      ],
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.label,
    required this.onPressed,
    this.outlined = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: outlined ? Colors.transparent : GawaGoColors.primary,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
            side: outlined
                ? const BorderSide(color: Color(0x47F5F1E6))
                : BorderSide.none,
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w900,
            letterSpacing: 0,
          ),
        ),
      ),
    );
  }
}

class _LocationPill extends StatelessWidget {
  const _LocationPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x269EBF5E),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GawaGoColors.borderGreen),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 6, color: GawaGoColors.primary),
          SizedBox(width: 8),
          Text(
            'TAYABAS CITY',
            style: TextStyle(
              color: GawaGoColors.primaryLight,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroHeadline extends StatelessWidget {
  const _HeroHeadline({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: const [
          TextSpan(text: 'Find '),
          TextSpan(
            text: 'trusted\n',
            style: TextStyle(color: GawaGoColors.primary),
          ),
          TextSpan(text: 'helpers and\nskilled workers\nnear you.'),
        ],
      ),
      style: TextStyle(
        color: Colors.white,
        fontSize: compact ? 43 : 48,
        height: 1.08,
        fontWeight: FontWeight.w900,
        letterSpacing: 0,
      ),
    );
  }
}

class _HeroCopy extends StatelessWidget {
  const _HeroCopy();

  @override
  Widget build(BuildContext context) {
    return const Text(
      'GawaGo connects households and workers with smart matching, '
      'transparent rates, and a fair reputation system.',
      style: TextStyle(
        color: Colors.white,
        fontSize: 16,
        height: 1.45,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
      ),
    );
  }
}

class _HeroActions extends StatelessWidget {
  const _HeroActions({required this.onPostJob, required this.onFindWork});

  final VoidCallback onPostJob;
  final VoidCallback onFindWork;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _ActionButton(
            label: 'Post a Job',
            filled: true,
            onPressed: onPostJob,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _ActionButton(label: 'Find Work', onPressed: onFindWork),
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onPressed,
    this.filled = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 47,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: filled ? GawaGoColors.primary : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
            side: filled
                ? BorderSide.none
                : const BorderSide(color: Color(0x47F5F1E6)),
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w900,
            letterSpacing: 0,
          ),
        ),
      ),
    );
  }
}

class _LandingPanel extends StatelessWidget {
  const _LandingPanel({
    required this.mode,
    required this.onStats,
    required this.onLogin,
    required this.onWorkerDashboard,
    required this.onHouseholdDashboard,
    required this.onSignupChoice,
    required this.onHouseholdSignup,
    required this.onWorkerSignup,
  });

  final LandingMode mode;
  final VoidCallback onStats;
  final VoidCallback onLogin;
  final VoidCallback onWorkerDashboard;
  final VoidCallback onHouseholdDashboard;
  final VoidCallback onSignupChoice;
  final VoidCallback onHouseholdSignup;
  final VoidCallback onWorkerSignup;

  @override
  Widget build(BuildContext context) {
    return switch (mode) {
      LandingMode.stats => const _StatsCard(key: ValueKey('stats')),
      LandingMode.login => _LoginPanel(
        key: const ValueKey('login'),
        onBack: onStats,
        onWorkerDashboard: onWorkerDashboard,
        onHouseholdDashboard: onHouseholdDashboard,
      ),
      LandingMode.signupChoice => _SignupChoicePanel(
        key: const ValueKey('signup-choice'),
        onHousehold: onHouseholdSignup,
        onWorker: onWorkerSignup,
      ),
      LandingMode.householdSignup => _SignupFormPanel(
        key: const ValueKey('household-signup'),
        role: SignupRole.household,
        onBack: onSignupChoice,
        onLogin: onLogin,
      ),
      LandingMode.workerSignup => _SignupFormPanel(
        key: const ValueKey('worker-signup'),
        role: SignupRole.worker,
        onBack: onSignupChoice,
        onLogin: onLogin,
      ),
    };
  }
}

class _SignupChoicePanel extends StatelessWidget {
  const _SignupChoicePanel({
    super.key,
    required this.onHousehold,
    required this.onWorker,
  });

  final VoidCallback onHousehold;
  final VoidCallback onWorker;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _RoleCard(
          title: 'Household',
          subtitle: 'Post jobs and hire trusted workers',
          icon: const _HouseholdIcon(),
          onPressed: onHousehold,
        ),
        const SizedBox(height: 12),
        _RoleCard(
          title: 'Worker',
          subtitle: 'Find jobs near your barangay',
          icon: const _WorkerIcon(),
          onPressed: onWorker,
        ),
      ],
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onPressed,
  });

  final String title;
  final String subtitle;
  final Widget icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
      decoration: BoxDecoration(
        color: GawaGoColors.cream,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2D9CA)),
      ),
      child: Column(
        children: [
          icon,
          const SizedBox(height: 18),
          Text(
            title,
            style: const TextStyle(
              color: GawaGoColors.ink,
              fontSize: 25,
              fontWeight: FontWeight.w900,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF536458),
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: 138,
            height: 40,
            child: TextButton(
              onPressed: onPressed,
              style: TextButton.styleFrom(
                backgroundColor: GawaGoColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: const Text(
                'Create Account',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HouseholdIcon extends StatelessWidget {
  const _HouseholdIcon();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 104,
      height: 74,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 2,
            child: Container(
              width: 82,
              height: 49,
              decoration: const BoxDecoration(
                color: Color(0xFFE2F1F7),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Positioned(
            top: 16,
            left: 30,
            child: Container(
              width: 46,
              height: 34,
              decoration: const BoxDecoration(
                color: Color(0xFFFFA65E),
                borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
              ),
            ),
          ),
          Positioned(
            top: 0,
            right: 28,
            child: Container(
              width: 25,
              height: 35,
              decoration: const BoxDecoration(
                color: Color(0xFF073E68),
                borderRadius: BorderRadius.all(Radius.circular(14)),
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            child: Container(
              width: 96,
              height: 25,
              decoration: const BoxDecoration(
                color: Color(0xFF2DBDA6),
                borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkerIcon extends StatelessWidget {
  const _WorkerIcon();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 108,
      height: 92,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            bottom: 6,
            child: Container(
              width: 78,
              height: 42,
              decoration: const BoxDecoration(
                color: Color(0xFFDDEBF1),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Positioned(
            bottom: 19,
            child: Container(
              width: 62,
              height: 37,
              decoration: const BoxDecoration(
                color: Color(0xFFFFA65E),
                borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              ),
            ),
          ),
          Positioned(
            top: 0,
            child: Container(
              width: 40,
              height: 52,
              decoration: const BoxDecoration(
                color: Color(0xFF073E68),
                borderRadius: BorderRadius.all(Radius.circular(22)),
              ),
            ),
          ),
          Positioned(
            bottom: 4,
            child: Container(
              width: 80,
              height: 18,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: const Color(0xFFB67761).withValues(alpha: 0.9),
                    width: 4,
                  ),
                ),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(40),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum SignupRole { household, worker }

class _SignupFormPanel extends StatefulWidget {
  const _SignupFormPanel({
    super.key,
    required this.role,
    required this.onBack,
    required this.onLogin,
  });

  final SignupRole role;
  final VoidCallback onBack;
  final VoidCallback onLogin;

  @override
  State<_SignupFormPanel> createState() => _SignupFormPanelState();
}

class _SignupFormPanelState extends State<_SignupFormPanel> {
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _streetController = TextEditingController();
  final _bioController = TextEditingController();
  // Empty, with "0.00" only as the hint: a pre-filled "0.00" turned a typed
  // 700 into "0.00700", and an untouched rate was saved as a free service.
  final _hourlyRateController = TextEditingController();
  final _dailyRateController = TextEditingController();
  final _yearsController = TextEditingController(text: '0');
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final Set<String> _selectedSkills = {};
  final _customSkillController = TextEditingController();

  String? _barangay;
  LatLng? _selectedLocation;
  bool _isSubmitting = false;

  /// Which roles the email typed already has accounts for (one Worker and one
  /// Household can share an email). Only trusted for the very email it was
  /// fetched for; the server refuses a taken role at sign-up either way.
  EmailRoleStatus? _emailStatus;
  Timer? _emailCheck;
  static final _looksLikeEmail = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  String get _role => isWorker ? 'worker' : 'household';

  String get _emailKey => _emailController.text.trim().toLowerCase();

  EmailRoleStatus? get _currentEmailStatus {
    final status = _emailStatus;
    return status != null && status.email == _emailKey ? status : null;
  }

  bool get _roleBlocked => _currentEmailStatus?.blocks(_role) ?? false;

  void _scheduleEmailCheck() {
    _emailCheck?.cancel();
    final key = _emailKey;
    if (!_looksLikeEmail.hasMatch(key)) return;
    _emailCheck = Timer(const Duration(milliseconds: 400), () async {
      final status = await GawaGoApi.checkEmailRoles(key);
      if (!mounted || status == null) return;
      setState(() => _emailStatus = status);
    });
  }

  /// Problems found on the last submit, by [SignupField]. A field's entry is
  /// dropped as soon as it is edited, so its red box goes away while fixing.
  Map<String, String> _errors = const {};

  bool get isWorker => widget.role == SignupRole.worker;

  Map<String, TextEditingController> get _fieldControllers => {
    SignupField.firstName: _firstNameController,
    SignupField.lastName: _lastNameController,
    SignupField.username: _usernameController,
    SignupField.email: _emailController,
    SignupField.phone: _phoneController,
    SignupField.streetAddress: _streetController,
    SignupField.customSkill: _customSkillController,
    SignupField.password: _passwordController,
    SignupField.confirmPassword: _confirmPasswordController,
    'hourlyRate': _hourlyRateController,
    'dailyRate': _dailyRateController,
  };

  @override
  void initState() {
    super.initState();
    // Rebuild on every edit: the label's asterisk shows only while the field
    // is empty, and an edited field loses its error.
    for (final entry in _fieldControllers.entries) {
      entry.value.addListener(() => _clearError(entry.key));
    }
    _emailController.addListener(_scheduleEmailCheck);
  }

  void _clearError(String key) {
    if (!mounted) return;
    setState(() {
      final cleared = {
        key,
        if (key == SignupField.password) SignupField.confirmPassword,
        if (key == 'hourlyRate' || key == 'dailyRate') SignupField.rate,
      };
      if (cleared.any(_errors.containsKey)) {
        _errors = Map.of(_errors)..removeWhere((k, _) => cleared.contains(k));
      }
    });
  }

  @override
  void dispose() {
    _emailCheck?.cancel();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _usernameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _streetController.dispose();
    _bioController.dispose();
    _hourlyRateController.dispose();
    _dailyRateController.dispose();
    _yearsController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _customSkillController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting || _roleBlocked) return;
    final errors = signupFieldErrors(
      isWorker: isWorker,
      text: {
        for (final entry in _fieldControllers.entries)
          entry.key: entry.value.text,
      },
      barangay: _barangay,
      hasLocation: _selectedLocation != null,
      skills: _selectedSkills,
    );
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
      _showMessage(
        errors.length == 1
            ? errors.values.first
            : 'Please fix the ${errors.length} fields marked in red.',
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final created = await GawaGoApi.register(
        role: isWorker ? 'worker' : 'household',
        firstName: _firstNameController.text,
        lastName: _lastNameController.text,
        username: _usernameController.text,
        email: _emailController.text,
        password: _passwordController.text,
        phone: _phoneController.text,
        barangay: _barangay!,
        streetAddress: _streetController.text,
        bio: _bioController.text,
        hourlyRate: _hourlyRateController.text,
        dailyRate: _dailyRateController.text,
        yearsExperience: int.tryParse(_yearsController.text.trim()) ?? 0,
        skills: isWorker
            ? resolveWorkerSkills(_selectedSkills, _customSkillController.text)
            : const [],
        latitude: _selectedLocation?.latitude,
        longitude: _selectedLocation?.longitude,
      );
      if (!mounted) return;
      if (created['verification_required'] == true) {
        final confirmed = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => ConfirmEmailScreen(
              accountRef: created['account_ref']?.toString() ?? '',
              options: OtpOption.listFrom(created['options']),
            ),
          ),
        );
        if (!mounted) return;
        _showMessage(
          confirmed == true
              ? 'Account confirmed. Please login to continue.'
              : 'Account created. Confirm it with a code when you log in.',
        );
        widget.onLogin();
        return;
      }
      _showMessage('Account created. Please login to continue.');
      widget.onLogin();
    } catch (error) {
      if (!mounted) return;
      // The server's refusals (a taken username or email, a too-common
      // password, a blocked email or phone) go under their fields too; they
      // were only a passing SnackBar (mobile household audit, 2026-11-23).
      final fieldErrors = error is ApiException
          ? serverFieldErrors(error.data, const {
              'username': SignupField.username,
              'email': SignupField.email,
              'password': SignupField.password,
              'phone': SignupField.phone,
              'first_name': SignupField.firstName,
              'last_name': SignupField.lastName,
              'skills': SignupField.skills,
              'hourly_rate': SignupField.rate,
              'daily_rate': SignupField.rate,
              'service_rate': SignupField.rate,
            })
          : const <String, String>{};
      if (fieldErrors.isNotEmpty) {
        setState(() => _errors = fieldErrors);
        _showMessage(
          fieldErrors.length == 1
              ? fieldErrors.values.first
              : 'Please fix the ${fieldErrors.length} fields marked in red.',
        );
      } else {
        _showMessage(friendlyApiError(error));
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final title = isWorker ? 'Register as Worker' : 'Register as Household';
    final subtitle = isWorker
        ? 'Set up your worker profile to start applying for jobs near you.'
        : 'Create your account to start finding trusted workers near you.';

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: GawaGoColors.cardGreen.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: GawaGoColors.borderGreen),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: GawaGoColors.primary,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'GG',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 8,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'GawaGo Community Platform',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0,
                    ),
                  ),
                ),
                _BackChip(label: 'Back', onPressed: widget.onBack),
              ],
            ),
          ),
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: GawaGoColors.mutedText,
                    fontSize: 12,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(height: 24),
                const _SectionTitle('Personal Information'),
                const SizedBox(height: 14),
                _ResponsiveInputs(
                  errors: _errors,
                  fields: [
                    _InputSpec(
                      'First Name',
                      'Juan',
                      _firstNameController,
                      fieldKey: SignupField.firstName,
                      required: true,
                    ),
                    _InputSpec(
                      'Last Name',
                      'dela Cruz',
                      _lastNameController,
                      fieldKey: SignupField.lastName,
                      required: true,
                    ),
                    _InputSpec(
                      'Username',
                      'juandc',
                      _usernameController,
                      fieldKey: SignupField.username,
                      required: true,
                    ),
                    _InputSpec(
                      'Email',
                      'juan@email.com',
                      _emailController,
                      keyboardType: TextInputType.emailAddress,
                      fieldKey: SignupField.email,
                      required: true,
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                const _SectionTitle('Contact & Location'),
                const SizedBox(height: 14),
                _ResponsiveInputs(
                  errors: _errors,
                  fields: [
                    _InputSpec(
                      'Phone Number',
                      '9XXXXXXXXX',
                      _phoneController,
                      prefix: '+63',
                      keyboardType: TextInputType.phone,
                      fieldKey: SignupField.phone,
                      required: true,
                    ),
                    _InputSpec(
                      'Street / House No.',
                      'e.g. 45 Mabini St.',
                      _streetController,
                      fieldKey: SignupField.streetAddress,
                      required: true,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _SignupDropdownField(
                  label: 'Barangay',
                  value: _barangay,
                  hint: '--- Select Barangay ---',
                  items: gawagoBarangays,
                  error: _errors[SignupField.barangay],
                  // A new barangay moves the map there and drops a pin from
                  // the old one, so the saved point matches the barangay.
                  onChanged: (value) => setState(() {
                    if (value != _barangay) _selectedLocation = null;
                    _barangay = value;
                    _errors = Map.of(_errors)..remove(SignupField.barangay);
                  }),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Choose your exact location pin for distance matching.',
                  style: TextStyle(
                    color: GawaGoColors.mutedText,
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 18),
                _WorkerLocationPreview(
                  label: isWorker
                      ? 'Exact Worker Location'
                      : 'Exact Household Location',
                  value: _selectedLocation,
                  focus: barangayCenter(_barangay),
                  error: _errors[SignupField.location],
                  onChanged: (value) => setState(() {
                    _selectedLocation = value;
                    _errors = Map.of(_errors)..remove(SignupField.location);
                  }),
                ),
                if (isWorker) ...[
                  const SizedBox(height: 22),
                  const _SectionTitle('Worker Profile'),
                  const SizedBox(height: 14),
                  const _FormLabel('Bio / About Me'),
                  const SizedBox(height: 8),
                  _MultiLineInput(
                    hint:
                        'Tell households about yourself and your experience...',
                    controller: _bioController,
                  ),
                  const SizedBox(height: 14),
                  _ResponsiveInputs(
                    errors: _errors,
                    fields: [
                      // One of the two rates is needed; the message shows
                      // once under the row rather than under both boxes.
                      _InputSpec(
                        'Hourly Rate (PHP)',
                        '0.00',
                        _hourlyRateController,
                        keyboardType: TextInputType.number,
                        fieldKey: SignupField.rate,
                        showMessage: false,
                      ),
                      _InputSpec(
                        'Daily Rate (PHP)',
                        '0.00',
                        _dailyRateController,
                        keyboardType: TextInputType.number,
                        fieldKey: SignupField.rate,
                        showMessage: false,
                      ),
                      _InputSpec(
                        'Years of Experience',
                        '0',
                        _yearsController,
                        keyboardType: TextInputType.number,
                      ),
                    ],
                  ),
                  if (_errors[SignupField.rate] != null)
                    _FieldError(_errors[SignupField.rate]!),
                  const SizedBox(height: 18),
                  _SkillsBox(
                    selectedSkills: _selectedSkills,
                    customSkillController: _customSkillController,
                    error: _errors[SignupField.skills],
                    customSkillError: _errors[SignupField.customSkill],
                    onChanged: (skills) => setState(() {
                      _selectedSkills
                        ..clear()
                        ..addAll(skills);
                      _errors = Map.of(_errors)
                        ..remove(SignupField.skills)
                        ..remove(SignupField.customSkill);
                    }),
                  ),
                ],
                const SizedBox(height: 22),
                const _SectionTitle('Security'),
                const SizedBox(height: 14),
                _ResponsiveInputs(
                  errors: _errors,
                  fields: [
                    _InputSpec(
                      'Password',
                      '********',
                      _passwordController,
                      obscure: true,
                      fieldKey: SignupField.password,
                      required: true,
                    ),
                    _InputSpec(
                      'Confirm Password',
                      '********',
                      _confirmPasswordController,
                      obscure: true,
                      fieldKey: SignupField.confirmPassword,
                      required: true,
                    ),
                  ],
                ),
                if (_currentEmailStatus?.message.isNotEmpty ?? false) ...[
                  const SizedBox(height: 14),
                  Text(
                    _currentEmailStatus!.message,
                    key: const Key('register-email-note'),
                    style: TextStyle(
                      color: _roleBlocked
                          ? const Color(0xFFFFB4AB)
                          : GawaGoColors.mutedText,
                      fontSize: 12.5,
                      height: 1.4,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: TextButton(
                    onPressed: (_isSubmitting || _roleBlocked) ? null : _submit,
                    style: TextButton.styleFrom(
                      backgroundColor: GawaGoColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            isWorker
                                ? 'Create Worker Account'
                                : 'Create Household Account',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Already have an account? ',
                    style: TextStyle(
                      color: GawaGoColors.mutedText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  InkWell(
                    onTap: widget.onLogin,
                    child: const Text(
                      'Login here',
                      style: TextStyle(
                        color: GawaGoColors.primaryLight,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        decoration: TextDecoration.underline,
                        decorationColor: GawaGoColors.primaryLight,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          text.toUpperCase(),
          style: const TextStyle(
            color: GawaGoColors.primaryLight,
            fontSize: 10,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Container(height: 1, color: GawaGoColors.borderGreen)),
      ],
    );
  }
}

class _InputSpec {
  const _InputSpec(
    this.label,
    this.hint,
    this.controller, {
    this.prefix,
    this.obscure = false,
    this.keyboardType,
    this.fieldKey,
    this.required = false,
    this.showMessage = true,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final String? prefix;
  final bool obscure;
  final TextInputType? keyboardType;

  /// The [SignupField] whose error turns this field red.
  final String? fieldKey;

  /// Shows the label's asterisk while the field is empty.
  final bool required;

  /// False when a shared message is shown once under the row instead.
  final bool showMessage;
}

class _ResponsiveInputs extends StatelessWidget {
  const _ResponsiveInputs({required this.fields, this.errors = const {}});

  final List<_InputSpec> fields;
  final Map<String, String> errors;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoColumns = constraints.maxWidth >= 560;
        final gap = twoColumns ? 12.0 : 14.0;
        final itemWidth = twoColumns
            ? (constraints.maxWidth - gap) / 2
            : constraints.maxWidth;

        return Wrap(
          spacing: gap,
          runSpacing: 14,
          children: fields
              .map(
                (field) => SizedBox(
                  width: field.label == 'Street / House No.'
                      ? constraints.maxWidth
                      : itemWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FormLabel(
                        field.label,
                        showRequired:
                            field.required &&
                            field.controller.text.trim().isEmpty,
                      ),
                      const SizedBox(height: 8),
                      _TextInput(
                        hint: field.hint,
                        controller: field.controller,
                        prefix: field.prefix,
                        obscureText: field.obscure,
                        keyboardType: field.keyboardType,
                        hasError: errors.containsKey(field.fieldKey),
                        inputKey: field.fieldKey == null
                            ? null
                            : ValueKey('signup-${field.label}'),
                      ),
                      if (field.showMessage && errors[field.fieldKey] != null)
                        _FieldError(errors[field.fieldKey]!),
                    ],
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _SignupDropdownField extends StatelessWidget {
  const _SignupDropdownField({
    required this.label,
    required this.value,
    required this.hint,
    required this.items,
    required this.onChanged,
    this.error,
  });

  final String label;
  final String? value;
  final String hint;
  final List<String> items;
  final ValueChanged<String?> onChanged;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FormLabel(label, showRequired: value == null),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('signup-$label'),
          initialValue: value,
          // Without this, a long barangay name doesn't wrap or ellipsize --
          // it just overflows the dropdown's fixed intrinsic width at phone
          // sizes (F-07).
          isExpanded: true,
          items: items
              .map(
                (item) => DropdownMenuItem(
                  value: item,
                  child: Text(item, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
          onChanged: onChanged,
          dropdownColor: GawaGoColors.cream,
          style: const TextStyle(
            color: GawaGoColors.ink,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(
              color: Color(0xFF7D8A82),
              fontSize: 14,
              fontWeight: FontWeight.w500,
              letterSpacing: 0,
            ),
            filled: true,
            fillColor: GawaGoColors.cream,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 13,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide.none,
            ),
            enabledBorder: error == null
                ? null
                : OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: const BorderSide(
                      color: _signupErrorColor,
                      width: 2,
                    ),
                  ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(
                color: error == null ? GawaGoColors.primary : _signupErrorColor,
                width: error == null ? 1.4 : 2,
              ),
            ),
          ),
        ),
        if (error != null) _FieldError(error!),
      ],
    );
  }
}

class _WorkerLocationPreview extends StatefulWidget {
  const _WorkerLocationPreview({
    required this.label,
    required this.value,
    required this.onChanged,
    this.focus,
    this.error,
  });

  final String label;
  final LatLng? value;
  final ValueChanged<LatLng> onChanged;

  /// Why the form can't be sent without a pin; draws the red box.
  final String? error;

  /// Where the map should look when there is no pin: the chosen barangay.
  final LatLng? focus;

  static const _tayabasCenter = LatLng(14.0253, 121.5929);

  @override
  State<_WorkerLocationPreview> createState() => _WorkerLocationPreviewState();
}

class _WorkerLocationPreviewState extends State<_WorkerLocationPreview> {
  final MapController _controller = MapController();
  bool _locating = false;

  @override
  void didUpdateWidget(covariant _WorkerLocationPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final focus = widget.focus;
    if (widget.value == null && focus != null && focus != oldWidget.focus) {
      _controller.move(focus, 15);
    }
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _locating = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Location permission was denied.');
      }
      final position = await Geolocator.getCurrentPosition();
      final point = LatLng(position.latitude, position.longitude);
      widget.onChanged(point);
      _controller.move(point, 16);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: GawaGoColors.cardGreen,
        borderRadius: BorderRadius.circular(8),
        border: widget.error == null
            ? Border.all(color: GawaGoColors.borderGreen)
            : Border.all(color: _signupErrorColor, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: widget.label,
                    children: [
                      if (widget.value == null)
                        const TextSpan(
                          text: '\u00A0*',
                          style: TextStyle(color: _signupErrorColor),
                        ),
                    ],
                  ),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              // Fixed-width, unwrapped text here overflowed the row at
              // phone widths once the label took its share (F-07).
              const Flexible(
                child: Text(
                  'Pin required for accurate distance',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: GawaGoColors.primaryLight,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              height: 150,
              width: double.infinity,
              child: FlutterMap(
                mapController: _controller,
                options: MapOptions(
                  initialCenter:
                      widget.value ??
                      widget.focus ??
                      _WorkerLocationPreview._tayabasCenter,
                  initialZoom: 14,
                  onTap: (_, point) => widget.onChanged(point),
                  // One finger scrolls the sign-up form; two move or zoom
                  // the map (mobile household audit, 2026-11-23).
                  interactionOptions: const InteractionOptions(
                    flags:
                        InteractiveFlag.pinchZoom |
                        InteractiveFlag.pinchMove |
                        InteractiveFlag.doubleTapZoom,
                  ),
                ),
                children: [
                  if (shouldLoadMapTiles) osmTileLayer(),
                  MarkerLayer(
                    markers: widget.value == null
                        ? const []
                        : [
                            Marker(
                              point: widget.value!,
                              width: 42,
                              height: 52,
                              alignment: Alignment.topCenter,
                              child: const _MapPin(
                                label: 'W',
                                color: Color(0xFFE85D04),
                              ),
                            ),
                          ],
                  ),
                  if (shouldLoadMapTiles) osmAttribution(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 11),
          // Manual pinning already works by tapping the map above -- the
          // second button here used to claim a separate "manual" mode that
          // was permanently disabled and did nothing (F-24).
          _MiniMapButton(
            label: _locating ? 'Locating...' : 'Use My Current Location',
            onPressed: _locating ? null : _useCurrentLocation,
          ),
          const SizedBox(height: 8),
          const Text(
            'Use your current location, or tap the map so households can see accurate distance and routes. Use two fingers to move or zoom the map.',
            style: TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 9,
              height: 1.35,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (widget.error != null) _FieldError(widget.error!),
        ],
      ),
    );
  }
}

class _MapPin extends StatelessWidget {
  const _MapPin({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        Icon(Icons.location_pin, color: color, size: 42),
        Positioned(
          top: 7,
          child: Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 0,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniMapButton extends StatelessWidget {
  const _MiniMapButton({
    required this.label,
    this.outlined = false,
    this.onPressed,
  });

  final String label;
  final bool outlined;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 34,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          backgroundColor: outlined ? Colors.transparent : GawaGoColors.primary,
          foregroundColor: outlined ? GawaGoColors.mutedText : Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(5),
            side: outlined
                ? const BorderSide(color: GawaGoColors.borderGreen)
                : BorderSide.none,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w900,
              letterSpacing: 0,
            ),
          ),
        ),
      ),
    );
  }
}

class _MultiLineInput extends StatelessWidget {
  const _MultiLineInput({required this.hint, this.controller});

  final String hint;
  final TextEditingController? controller;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: 4,
      style: const TextStyle(
        color: GawaGoColors.ink,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(
          color: Color(0xFF7D8A82),
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        filled: true,
        fillColor: GawaGoColors.cream,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: GawaGoColors.primary, width: 1.4),
        ),
      ),
    );
  }
}

class _SkillsBox extends StatefulWidget {
  const _SkillsBox({
    required this.selectedSkills,
    required this.customSkillController,
    required this.onChanged,
    this.error,
    this.customSkillError,
  });

  final Set<String> selectedSkills;
  // Filled in when "Other" is ticked; the word "Other" is never saved.
  final TextEditingController customSkillController;
  final ValueChanged<Set<String>> onChanged;
  final String? error;
  final String? customSkillError;

  @override
  State<_SkillsBox> createState() => _SkillsBoxState();
}

class _SkillsBoxState extends State<_SkillsBox> {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: 'SKILLS',
            children: [
              if (widget.selectedSkills.isEmpty)
                const TextSpan(
                  text: '\u00A0*',
                  style: TextStyle(color: _signupErrorColor),
                ),
              const TextSpan(text: '  (select up to $maxWorkerSkills)'),
            ],
          ),
          style: const TextStyle(
            color: GawaGoColors.primaryLight,
            fontSize: 10,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: widget.error == null
                ? Border.all(color: GawaGoColors.borderGreen)
                : Border.all(color: _signupErrorColor, width: 2),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 2,
            children: gawagoSignupSkills
                .map(
                  (skill) => SizedBox(
                    width: 136,
                    child: Material(
                      type: MaterialType.transparency,
                      child: CheckboxListTile(
                        value: widget.selectedSkills.contains(skill),
                        onChanged: (checked) {
                          final next = Set<String>.of(widget.selectedSkills);
                          if ((checked ?? false) &&
                              next.length >= maxWorkerSkills) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'You can select up to $maxWorkerSkills skills only.',
                                ),
                              ),
                            );
                            return;
                          }
                          setState(() {
                            if (checked ?? false) {
                              next.add(skill);
                            } else {
                              next.remove(skill);
                            }
                          });
                          widget.onChanged(next);
                        },
                        controlAffinity: ListTileControlAffinity.leading,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        checkColor: Colors.white,
                        activeColor: GawaGoColors.primary,
                        title: Text(
                          skill == gawagoOtherSkill
                              ? 'Other (type it below)'
                              : skill,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        if (widget.error != null) _FieldError(widget.error!),
        const SizedBox(height: 8),
        const Text(
          'More skills, like Childcare, Driving or Plumbing, can be added on '
          'My Profile after you sign up. Or tick Other and type yours.',
          style: TextStyle(
            color: GawaGoColors.mutedText,
            fontSize: 11.5,
            height: 1.35,
          ),
        ),
        if (widget.selectedSkills.contains(gawagoOtherSkill)) ...[
          const SizedBox(height: 12),
          // Same label and field as the rest of the form.
          _FormLabel(
            'Your other skill',
            showRequired: widget.customSkillController.text.trim().isEmpty,
          ),
          const SizedBox(height: 8),
          KeyedSubtree(
            key: const ValueKey('register-custom-skill'),
            child: _TextInput(
              hint: 'e.g. Masonry',
              controller: widget.customSkillController,
              hasError: widget.customSkillError != null,
            ),
          ),
          if (widget.customSkillError != null)
            _FieldError(widget.customSkillError!),
        ],
      ],
    );
  }
}

class _LoginPanel extends StatefulWidget {
  const _LoginPanel({
    super.key,
    required this.onBack,
    required this.onWorkerDashboard,
    required this.onHouseholdDashboard,
  });

  final VoidCallback onBack;
  final VoidCallback onWorkerDashboard;
  final VoidCallback onHouseholdDashboard;

  @override
  State<_LoginPanel> createState() => _LoginPanelState();
}

class _LoginPanelState extends State<_LoginPanel> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isSubmitting = false;

  /// Why the last attempt failed, kept in the form beside the button. A
  /// SnackBar vanished in four seconds, and a suspension reason or "account
  /// deactivated" went with it; the web keeps it in the form too (mobile
  /// admin audit, 2026-11-22).
  String? _loginError;

  /// Set when one email's Worker and Household accounts share this password:
  /// the person picks which one to log in to, then the same login is sent
  /// again with that role.
  List<LoginChoice> _choices = const [];

  @override
  void initState() {
    super.initState();
    _usernameController.addListener(_clearLoginError);
    _passwordController.addListener(_clearLoginError);
  }

  void _clearLoginError() {
    if (!mounted) return;
    if (_loginError != null || _choices.isNotEmpty) {
      setState(() {
        _loginError = null;
        _choices = const [];
      });
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login([String role = '']) async {
    if (_isSubmitting) return;
    if (_usernameController.text.trim().isEmpty ||
        _passwordController.text.isEmpty) {
      setState(
        () => _loginError = 'Please enter your username/email and password.',
      );
      return;
    }
    setState(() {
      _isSubmitting = true;
      _loginError = null;
    });
    try {
      await GawaGoApi.login(
        username: _usernameController.text,
        password: _passwordController.text,
        role: role,
      );
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const _SessionGate()),
        (route) => false,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.needsEmailCode) {
        final confirmed = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => ConfirmEmailScreen(
              accountRef: error.data?['account_ref']?.toString() ?? '',
              options: OtpOption.listFrom(error.data?['options']),
            ),
          ),
        );
        if (mounted && confirmed == true) {
          _showMessage('Account confirmed. You can log in now.');
        }
        return;
      }
      if (error.code == 'choose_account') {
        final choices = LoginChoice.listFrom(error.data?['accounts']);
        if (choices.isNotEmpty) {
          setState(() {
            _choices = choices;
            _loginError = null;
          });
          return;
        }
      }
      setState(() => _loginError = friendlyApiError(error));
    } catch (error) {
      if (!mounted) return;
      setState(() => _loginError = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _openForgotPassword() async {
    final username = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => ForgotPasswordScreen(
          initialIdentifier: _usernameController.text,
        ),
      ),
    );
    // After a reset, the account's username comes back to be filled in.
    if (!mounted || username == null || username.isEmpty) return;
    setState(() {
      _usernameController.text = username;
      _passwordController.clear();
    });
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(26, 28, 26, 30),
      decoration: BoxDecoration(
        color: GawaGoColors.cardGreen.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: GawaGoColors.borderGreen),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              _BackChip(label: 'Back', onPressed: widget.onBack),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Login to GawaGo',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0,
                    ),
                  ),
                  SizedBox(height: 5),
                  Text(
                    'Enter your credentials. We will open the\nright dashboard for your account.',
                    style: TextStyle(
                      color: GawaGoColors.mutedText,
                      fontSize: 13,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 22),
          const _FormLabel('Email or Username'),
          const SizedBox(height: 8),
          _TextInput(
            hint: 'Enter your email or username',
            controller: _usernameController,
          ),
          const SizedBox(height: 17),
          const _FormLabel('Password'),
          const SizedBox(height: 8),
          _TextInput(
            hint: 'Enter your password',
            obscureText: true,
            controller: _passwordController,
          ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _openForgotPassword,
              style: TextButton.styleFrom(
                foregroundColor: GawaGoColors.primary,
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Forgot your password?',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                ),
              ),
            ),
          ),
          if (_loginError != null) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('login-error'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFDECEA),
                border: Border.all(color: const Color(0xFFF0C4BE)),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                _loginError!,
                style: const TextStyle(
                  color: Color(0xFF8C1D18),
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ),
          ],
          if (_choices.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('login-choose-account'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: GawaGoColors.primary.withValues(alpha: 0.12),
                border: Border.all(
                  color: GawaGoColors.primary.withValues(alpha: 0.4),
                ),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Two accounts use this email and password. Which one do you want to log in to?',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      height: 1.4,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final choice in _choices)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: OutlinedButton(
                        key: ValueKey('login-as-${choice.role}'),
                        onPressed: _isSubmitting
                            ? null
                            : () => _login(choice.role),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(
                            color: GawaGoColors.borderGreen,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        child: Text(
                          'Log in as ${choice.roleLabel} (@${choice.username})',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: TextButton(
              onPressed: _isSubmitting ? null : _login,
              style: TextButton.styleFrom(
                backgroundColor: GawaGoColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
              child: _isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Login',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The step after sign-up when the backend holds a new account until a
/// one-time code is entered (REQUIRE_SIGNUP_EMAIL_CODE). Nothing has been sent
/// on arrival: the person picks email or text message, using only the email
/// and number they signed up with, then enters the code. Pops true once the
/// code is accepted.
///
/// [accountRef] and [options] come from the sign-up (or sign-in) reply; with
/// no reference the screen asks for the email or username to find the waiting
/// account.
class ConfirmEmailScreen extends StatefulWidget {
  const ConfirmEmailScreen({
    super.key,
    this.accountRef = '',
    this.options = const [],
  });

  final String accountRef;
  final List<OtpOption> options;

  @override
  State<ConfirmEmailScreen> createState() => _ConfirmEmailScreenState();
}

enum _ConfirmStage { find, account, channel, verify }

class _ConfirmEmailScreenState extends State<ConfirmEmailScreen> {
  static const _codeLength = 6;

  final _identifier = TextEditingController();
  // Two accounts on one email can both be waiting: pick which one to confirm.
  List<OtpAccount> _waiting = const [];
  String _pickedRef = '';
  late String _accountRef = widget.accountRef;
  late List<OtpOption> _options = widget.options;
  late String _channel = widget.options.isEmpty
      ? ''
      : widget.options.first.channel;
  late _ConfirmStage _stage = widget.accountRef.isEmpty
      ? _ConfirmStage.find
      : _ConfirmStage.channel;
  String _sentTo = '';
  DateTime? _expiresAt;
  DateTime? _resendAt;
  // Changes with every send so the code boxes start empty again.
  int _sendCount = 0;
  String _code = '';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _identifier.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    if (_identifier.text.trim().isEmpty) {
      setState(() => _error = 'Enter the email or username you signed up with.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final found = await GawaGoApi.findSignupAccount(_identifier.text);
      if (!mounted) return;
      setState(() {
        if (found.accounts.length > 1) {
          _waiting = found.accounts;
          _pickedRef = '';
          _stage = _ConfirmStage.account;
        } else {
          _accountRef = found.accountRef;
          _options = found.options;
          _channel = found.options.isEmpty ? '' : found.options.first.channel;
          _stage = _ConfirmStage.channel;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _confirmAccount() {
    final account = _waiting.firstWhere(
      (item) => item.accountRef == _pickedRef,
      orElse: () => _waiting.first,
    );
    setState(() {
      _error = null;
      _accountRef = account.accountRef;
      _options = account.options;
      _channel = account.options.isEmpty ? '' : account.options.first.channel;
      _stage = _ConfirmStage.channel;
    });
  }

  // The picked card, "Resend code" (same channel) or "Send to ... instead".
  Future<void> _send([String? channel]) async {
    final chosen = channel ?? _channel;
    if (chosen.isEmpty) {
      setState(() => _error = 'Choose where to send the code.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final sent = await GawaGoApi.sendSignupCode(
        accountRef: _accountRef,
        channel: chosen,
      );
      if (!mounted) return;
      setState(() {
        _channel = sent.channel.isEmpty ? chosen : sent.channel;
        _sentTo = sent.sentTo;
        _expiresAt = _expiryFrom(sent.expiresIn);
        if (sent.options.isNotEmpty) _options = sent.options;
        _resendAt = DateTime.now().add(Duration(seconds: sent.resendIn));
        _code = '';
        _sendCount++;
        _stage = _ConfirmStage.verify;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.retryAfter > 0) {
          _resendAt = DateTime.now().add(Duration(seconds: error.retryAfter));
        }
        _error = friendlyApiError(error);
        // A stale reference can't be used again: find the account once more.
        if (error.code == 'account_expired') {
          _accountRef = '';
          _stage = _ConfirmStage.find;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await GawaGoApi.verifySignupCode(
        accountRef: _accountRef,
        token: _code,
      );
      if (!mounted) return;
      if (!result.termsRequired) {
        // A backend without the terms step has already confirmed the account.
        Navigator.of(context).pop(true);
        return;
      }
      // The code was right. The account is confirmed only once the person
      // reads and accepts the Terms & Agreements.
      final terms = await GawaGoApi.fetchTerms();
      if (!mounted) return;
      final outcome = await showTermsAgreementDialog(
        context,
        terms: terms,
        accept: (shown) => GawaGoApi.acceptTerms(
          termsToken: result.termsToken,
          termsVersion: shown.version,
        ),
        reload: GawaGoApi.fetchTerms,
      );
      if (!mounted) return;
      switch (outcome) {
        case TermsOutcome.accepted:
          Navigator.of(context).pop(true);
        case TermsOutcome.expired:
          setState(() {
            _code = '';
            _sendCount++; // a fresh, empty code field
            _error = 'That took too long. Enter your code again.';
          });
        case TermsOutcome.cancelled:
          // Nothing was accepted: the code stays and the account waits.
          setState(
            () => _error =
                'You need to accept the Terms & Agreements to finish creating your account.',
          );
      }
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Widget> _buildStage() {
    switch (_stage) {
      case _ConfirmStage.find:
        return [
          const Text(
            'Enter the email or username you signed up with.',
            style: TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 13,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          const _FormLabel('Email or username'),
          const SizedBox(height: 8),
          _TextInput(
            hint: 'you@example.com or username',
            controller: _identifier,
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 20),
          _PrimaryButton(
            label: _busy ? 'Looking...' : 'Continue',
            onPressed: _busy ? null : _find,
          ),
        ];
      case _ConfirmStage.account:
        return [
          const Text(
            'Which account?',
            style: TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Two accounts on that email are waiting for a code. Pick the one to confirm.',
            style: TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 12.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          OtpAccountPicker(
            accounts: _waiting,
            selectedRef: _pickedRef,
            enabled: !_busy,
            onChanged: (account) =>
                setState(() => _pickedRef = account.accountRef),
          ),
          const SizedBox(height: 4),
          _PrimaryButton(
            label: 'Continue',
            onPressed: (_busy || _pickedRef.isEmpty) ? null : _confirmAccount,
          ),
        ];
      case _ConfirmStage.channel:
        return [
          const Text(
            'Where should we send your code?',
            style: TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Pick one. We only use the email and number you signed up with.',
            style: TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          if (_options.isEmpty)
            const _InlineBanner(
              text:
                  'This account has no email or mobile number we can send a code to.',
              isError: true,
            )
          else ...[
            OtpChannelPicker(
              options: _options,
              value: _channel,
              enabled: !_busy,
              onChanged: (value) => setState(() => _channel = value),
            ),
            const SizedBox(height: 10),
            _PrimaryButton(
              label: _busy ? 'Sending...' : 'Send Code',
              onPressed: (_busy || _channel.isEmpty) ? null : _send,
            ),
          ],
        ];
      case _ConfirmStage.verify:
        return [
          Text(
            'Enter the $_codeLength-digit code',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          OtpExpiresLine(
            sentLine: _sentLine(_channel, _sentTo),
            expiresAt: _expiresAt,
            style: const TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          OtpCodeField(
            key: ValueKey('signup-code-$_sendCount'),
            length: _codeLength,
            enabled: !_busy,
            onChanged: (value) => setState(() => _code = value),
          ),
          const SizedBox(height: 20),
          _PrimaryButton(
            label: _busy ? 'Checking...' : 'Confirm Account',
            onPressed: (_busy || _code.length != _codeLength)
                ? null
                : _confirm,
          ),
          const SizedBox(height: 6),
          Center(
            child: OtpResendControls(
              options: _options,
              channel: _channel,
              resendAt: _resendAt,
              busy: _busy,
              onSend: _send,
            ),
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GawaGoColors.deepGreen,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(26, 28, 26, 30),
                decoration: BoxDecoration(
                  color: GawaGoColors.cardGreen.withValues(alpha: 0.97),
                  borderRadius: BorderRadius.circular(17),
                  border: Border.all(color: GawaGoColors.borderGreen),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _BackChip(
                          label: 'Back',
                          onPressed: () => Navigator.of(context).pop(false),
                        ),
                        const Text(
                          'Confirm your account',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    if (_error != null) ...[
                      _InlineBanner(text: _error!, isError: true),
                      const SizedBox(height: 14),
                    ],
                    ..._buildStage(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "We emailed it to jo***@gmail.com." -- where the backend says the code
/// went, not a guess. The live "Expires in 5:00." follows it ([OtpExpiresLine]).
String _sentLine(String channel, String sentTo) {
  final verb = channel == 'sms' ? 'texted' : 'emailed';
  return sentTo.isEmpty
      ? 'We sent it the way you picked.'
      : 'We $verb it to $sentTo.';
}

/// When a code the backend said lasts [expiresIn] seconds stops working.
DateTime? _expiryFrom(int expiresIn) =>
    expiresIn > 0 ? DateTime.now().add(Duration(seconds: expiresIn)) : null;

/// Password reset, matching the web's forgot-password page: say which
/// account (email, username or mobile number), pick one account if a number
/// is shared, pick where to send the code (email or text message), enter the
/// code in boxed digit fields, then set a new password.
class ForgotPasswordScreen extends StatefulWidget {
  /// [initialIdentifier] is what was already typed on the login screen: it is
  /// looked up at once, so the person goes straight to "Which account?" (two
  /// accounts) or "Send the code to" (one) without typing it again.
  const ForgotPasswordScreen({super.key, this.initialIdentifier = ''});

  final String initialIdentifier;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

enum _ResetStep { identify, account, channel, verify, reset, done }

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  static const _codeLength = 6;

  final _identifier = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();
  String _code = '';
  // The accounts a lookup found, the one picked (as the backend's signed
  // reference) and the ways it can be sent a code.
  List<OtpAccount> _accounts = const [];
  String _heading = '';
  String _accountRef = '';
  List<OtpOption> _options = const [];
  String _channel = '';
  // Where the backend sent the code (masked), and the account's username
  // once reset.
  String _sentTo = '';
  DateTime? _expiresAt;
  DateTime? _resendAt;
  // Changes with every send so the code boxes start empty again.
  int _sendCount = 0;
  // Earned by a right code; the only thing that can set the password.
  String _resetToken = '';
  String _username = '';
  String _roleLabel = '';
  String _note = '';
  _ResetStep _step = _ResetStep.identify;
  bool _busy = false;
  String? _notice;
  String? _error;

  @override
  void initState() {
    super.initState();
    final typed = widget.initialIdentifier.trim();
    if (typed.isNotEmpty) {
      _identifier.text = typed;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _lookUp();
      });
    }
  }

  @override
  void dispose() {
    _identifier.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  /// "Household account", or just "account" before one is known.
  String get _who => _roleLabel.isEmpty ? 'account' : '$_roleLabel account';

  void _applyAccount(OtpAccount account) {
    _accountRef = account.accountRef;
    _roleLabel = account.label;
    _username = account.username;
    _resetToken = '';
    _options = account.options;
    _channel = account.options.isEmpty ? '' : account.options.first.channel;
    _code = '';
  }

  // A stale reference can't be used again: back to the first step. A reset
  // token that ran out (10 minutes) needs a new code: back to where to send it.
  void _restartIfStale(ApiException error) {
    if (error.code == 'account_expired') _step = _ResetStep.identify;
    if (error.code == 'reset_expired') {
      _resetToken = '';
      _step = _ResetStep.channel;
    }
  }

  void _restart() {
    setState(() {
      _step = _ResetStep.identify;
      _error = null;
      _notice = null;
    });
  }

  // Looking up sends nothing: one account goes straight to "where should we
  // send it"; a shared number asks which account first.
  Future<void> _lookUp() async {
    if (_identifier.text.trim().isEmpty) {
      setState(
        () => _error = 'Enter your email address, username or mobile number.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final lookup = await GawaGoApi.lookupResetAccounts(_identifier.text);
      if (!mounted) return;
      final accounts = lookup.accounts;
      setState(() {
        _accounts = accounts;
        _heading = lookup.heading;
        if (accounts.isEmpty) {
          // The same neutral answer whether or not an account exists.
          _notice = lookup.detail.isNotEmpty
              ? lookup.detail
              : "If an account exists for that, we'll send a code. Check the spelling if nothing comes up.";
        } else if (accounts.length == 1) {
          _applyAccount(accounts.first);
          _step = _ResetStep.channel;
        } else {
          // The first card starts picked, like the web's radio list.
          _accountRef = accounts.first.accountRef;
          _options = const [];
          _channel = '';
          _roleLabel = '';
          _username = '';
          _step = _ResetStep.account;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // The radio card only marks the pick; Continue moves on.
  void _pickAccount(OtpAccount account) {
    setState(() {
      _error = null;
      _accountRef = account.accountRef;
    });
  }

  void _chooseAccount() {
    final account = _accounts.where((item) => item.accountRef == _accountRef);
    if (account.isEmpty) return;
    setState(() {
      _error = null;
      _applyAccount(account.first);
      _step = _ResetStep.channel;
    });
  }

  // Sends through exactly one channel: the card picked, "Resend code" (the
  // same channel) or "Send to ... instead" (the other one).
  Future<void> _sendCode([String? channel]) async {
    final chosen = channel ?? _channel;
    if (_accountRef.isEmpty || chosen.isEmpty) {
      setState(() => _error = 'Choose where to send the code.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final sent = await GawaGoApi.sendResetCode(
        accountRef: _accountRef,
        channel: chosen,
      );
      if (!mounted) return;
      setState(() {
        _channel = sent.channel.isEmpty ? chosen : sent.channel;
        _sentTo = sent.sentTo;
        _expiresAt = _expiryFrom(sent.expiresIn);
        if (sent.options.isNotEmpty) _options = sent.options;
        _resendAt = DateTime.now().add(Duration(seconds: sent.resendIn));
        _code = '';
        _sendCount++;
        _step = _ResetStep.verify;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.retryAfter > 0) {
          _resendAt = DateTime.now().add(Duration(seconds: error.retryAfter));
        }
        _error = friendlyApiError(error);
        _restartIfStale(error);
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyCode() async {
    if (_code.length != _codeLength) {
      setState(() => _error = 'Enter the $_codeLength-digit code.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final verified = await GawaGoApi.verifyPasswordResetToken(
        accountRef: _accountRef,
        token: _code,
      );
      if (!mounted) return;
      setState(() {
        _resetToken = verified.resetToken;
        if (verified.username.isNotEmpty) _username = verified.username;
        if (verified.roleLabel.isNotEmpty) _roleLabel = verified.roleLabel;
        _step = _ResetStep.reset;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = friendlyApiError(error);
        _restartIfStale(error);
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitNewPassword() async {
    if (_newPassword.text.length < 8) {
      setState(() => _error = 'Password must be at least 8 characters.');
      return;
    }
    if (_newPassword.text != _confirmPassword.text) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final done = await GawaGoApi.resetPassword(
        resetToken: _resetToken,
        newPassword: _newPassword.text,
      );
      if (!mounted) return;
      setState(() {
        _username = done.username.isNotEmpty ? done.username : _username;
        if (done.roleLabel.isNotEmpty) _roleLabel = done.roleLabel;
        _note = done.note;
        _resetToken = '';
        _newPassword.clear();
        _confirmPassword.clear();
        _step = _ResetStep.done;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = friendlyApiError(error);
        _restartIfStale(error);
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GawaGoColors.deepGreen,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(26, 28, 26, 30),
                decoration: BoxDecoration(
                  color: GawaGoColors.cardGreen.withValues(alpha: 0.97),
                  borderRadius: BorderRadius.circular(17),
                  border: Border.all(color: GawaGoColors.borderGreen),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _BackChip(
                          label: 'Back',
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        const Text(
                          'Reset your password',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    if (_notice != null) ...[
                      _InlineBanner(text: _notice!, isError: false),
                      const SizedBox(height: 14),
                    ],
                    if (_error != null) ...[
                      _InlineBanner(text: _error!, isError: true),
                      const SizedBox(height: 14),
                    ],
                    ..._buildStep(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildStep() {
    switch (_step) {
      case _ResetStep.identify:
        return [
          const Text(
            "Enter the email, username or mobile number on your account. We'll ask where to send the code next.",
            style: TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 13,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          const _FormLabel('Email, username or mobile number'),
          const SizedBox(height: 8),
          _TextInput(
            hint: 'you@example.com, username or 0912 345 6789',
            controller: _identifier,
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 20),
          _PrimaryButton(
            label: _busy ? 'Looking...' : 'Continue',
            onPressed: _busy ? null : _lookUp,
          ),
        ];
      case _ResetStep.account:
        return [
          const Text(
            'Which account?',
            style: TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _heading.isNotEmpty
                ? _heading
                : 'More than one account matches. Pick the one you want to reset.',
            style: const TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 12.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          OtpAccountPicker(
            accounts: _accounts,
            selectedRef: _accountRef,
            enabled: !_busy,
            onChanged: _pickAccount,
          ),
          const SizedBox(height: 4),
          _PrimaryButton(
            label: 'Continue',
            onPressed: (_busy || _accountRef.isEmpty) ? null : _chooseAccount,
          ),
          Center(
            child: TextButton(
              onPressed: _restart,
              child: const Text('Use a different email, username or number'),
            ),
          ),
        ];
      case _ResetStep.channel:
        return [
          const Text(
            'Send the code to',
            style: TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Resetting the $_who. Only this account gets a code.',
            style: const TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          if (_options.isEmpty)
            const _InlineBanner(
              text:
                  'This account has no email or mobile number we can send a code to.',
              isError: true,
            )
          else ...[
            OtpChannelPicker(
              options: _options,
              value: _channel,
              enabled: !_busy,
              onChanged: (value) => setState(() => _channel = value),
            ),
            const SizedBox(height: 10),
            _PrimaryButton(
              label: _busy ? 'Sending...' : 'Send Code',
              onPressed: (_busy || _channel.isEmpty) ? null : _sendCode,
            ),
          ],
          Center(
            child: TextButton(
              onPressed: _restart,
              child: const Text('Use a different email, username or number'),
            ),
          ),
        ];
      case _ResetStep.verify:
        return [
          Text(
            'Enter the $_codeLength-digit code',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          OtpExpiresLine(
            sentLine: _sentLine(_channel, _sentTo),
            expiresAt: _expiresAt,
            style: const TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          OtpCodeField(
            key: ValueKey('reset-code-$_sendCount'),
            length: _codeLength,
            enabled: !_busy,
            onChanged: (value) => setState(() => _code = value),
          ),
          const SizedBox(height: 20),
          _PrimaryButton(
            label: _busy ? 'Verifying...' : 'Verify Code',
            onPressed: (_busy || _code.length != _codeLength)
                ? null
                : _verifyCode,
          ),
          const SizedBox(height: 6),
          Center(
            child: OtpResendControls(
              options: _options,
              channel: _channel,
              resendAt: _resendAt,
              busy: _busy,
              onSend: _sendCode,
            ),
          ),
        ];
      case _ResetStep.reset:
        return [
          const Text(
            'Set a new password',
            style: TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'For your $_who${_username.isEmpty ? '' : ' (@$_username)'}. Choose a password with at least 8 characters.',
            style: const TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 12.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          const _FormLabel('New Password'),
          const SizedBox(height: 8),
          _TextInput(
            hint: 'At least 8 characters',
            controller: _newPassword,
            obscureText: true,
          ),
          const SizedBox(height: 17),
          const _FormLabel('Confirm Password'),
          const SizedBox(height: 8),
          _TextInput(
            hint: 'Re-enter your new password',
            controller: _confirmPassword,
            obscureText: true,
          ),
          const SizedBox(height: 20),
          _PrimaryButton(
            label: _busy ? 'Changing...' : 'Change password',
            onPressed: _busy ? null : _submitNewPassword,
          ),
        ];
      case _ResetStep.done:
        return [
          const Text(
            'Password changed',
            style: TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            [
              _username.isNotEmpty
                  ? 'You can now log in to your $_who (@$_username) with your new password.'
                  : 'You can now log in with your new password.',
              if (_note.isNotEmpty) _note,
            ].join(' '),
            style: const TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 13,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 20),
          // Hands the username back so the login form comes up filled in.
          _PrimaryButton(
            label: 'Back to login',
            onPressed: () => Navigator.of(context).pop(_username),
          ),
        ];
    }
  }
}

class _InlineBanner extends StatelessWidget {
  const _InlineBanner({required this.text, required this.isError});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final color = isError ? GawaGoColors.danger : GawaGoColors.primary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: GawaGoColors.primary,
          foregroundColor: GawaGoColors.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: onPressed,
        child: Text(
          label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}

class _BackChip extends StatelessWidget {
  const _BackChip({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 32,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: GawaGoColors.primaryLight,
          backgroundColor: const Color(0x269EBF5E),
          padding: const EdgeInsets.symmetric(horizontal: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
            side: const BorderSide(color: GawaGoColors.borderGreen),
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
        ),
      ),
    );
  }
}

/// Red for the sign-up form's asterisks, messages and error borders. Lighter
/// than GawaGoColors.danger, which is too dark to read on the green card.
const _signupErrorColor = Color(0xFFFF9C87);

class _FormLabel extends StatelessWidget {
  const _FormLabel(this.text, {this.showRequired = false});

  final String text;

  /// Adds the red asterisk; callers pass true only while the field is empty.
  final bool showRequired;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      color: GawaGoColors.mutedText,
      fontSize: 13,
      fontWeight: FontWeight.w800,
      letterSpacing: 0,
    );
    if (!showRequired) return Text(text, style: style);
    return Text.rich(
      TextSpan(
        text: text,
        children: const [
          TextSpan(
            text: '\u00A0*',
            style: TextStyle(
              color: _signupErrorColor,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
      style: style,
    );
  }
}

/// A sign-up field's problem, shown under it.
class _FieldError extends StatelessWidget {
  const _FieldError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        message,
        style: const TextStyle(
          color: _signupErrorColor,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          height: 1.3,
        ),
      ),
    );
  }
}

class _TextInput extends StatelessWidget {
  const _TextInput({
    required this.hint,
    this.obscureText = false,
    this.prefix,
    this.controller,
    this.keyboardType,
    this.hasError = false,
    this.inputKey,
  });

  final String hint;
  final bool obscureText;
  final String? prefix;
  final TextEditingController? controller;
  final TextInputType? keyboardType;

  /// Draws the red box, focused or not, until the field is fixed.
  final bool hasError;
  final Key? inputKey;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: TextField(
        key: inputKey,
        controller: controller,
        obscureText: obscureText,
        keyboardType: keyboardType,
        style: const TextStyle(
          color: GawaGoColors.ink,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: prefix == null
              ? null
              : Container(
                  width: 54,
                  alignment: Alignment.center,
                  child: Text(
                    prefix!,
                    style: const TextStyle(
                      color: GawaGoColors.primaryLight,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
          hintStyle: const TextStyle(
            color: Color(0xFF7D8A82),
            fontSize: 14,
            fontWeight: FontWeight.w500,
            letterSpacing: 0,
          ),
          filled: true,
          fillColor: GawaGoColors.cream,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 13,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide.none,
          ),
          enabledBorder: hasError
              ? OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(
                    color: _signupErrorColor,
                    width: 2,
                  ),
                )
              : null,
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide(
              color: hasError ? _signupErrorColor : GawaGoColors.primary,
              width: hasError ? 2 : 1.4,
            ),
          ),
        ),
      ),
    );
  }
}

class _StatsCard extends StatefulWidget {
  const _StatsCard({super.key});

  @override
  State<_StatsCard> createState() => _StatsCardState();
}

class _StatsCardState extends State<_StatsCard> {
  final Future<List<dynamic>> _jobs = GawaGoApi.getList(
    '/jobs/?accepting=true',
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<dynamic>>(
      future: _jobs,
      builder: (context, snapshot) {
        final openJobs = snapshot.data?.length ?? 0;
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(26, 26, 26, 27),
          decoration: BoxDecoration(
            color: GawaGoColors.cardGreen.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: GawaGoColors.borderGreen),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _LivePill(),
              const SizedBox(height: 22),
              const Text(
                'Open Jobs',
                style: TextStyle(
                  color: GawaGoColors.mutedText,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$openJobs',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 56,
                  height: 1,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Jobs waiting for workers to apply',
                style: TextStyle(
                  color: GawaGoColors.mutedText,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LivePill extends StatelessWidget {
  const _LivePill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x269EBF5E),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GawaGoColors.borderGreen),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 6, color: GawaGoColors.primary),
          SizedBox(width: 8),
          Text(
            'OPEN JOBS LIVE',
            style: TextStyle(
              color: GawaGoColors.primaryLight,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.9,
            ),
          ),
        ],
      ),
    );
  }
}
