import 'dart:async';
import 'dart:math' as math;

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
import '../shared/widgets/landing_about_sections.dart';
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

enum LandingMode {
  stats,
  about,
  login,
  signupChoice,
  householdSignup,
  workerSignup,
}

// The website's landing colours (main.css, --gg-moss-*): the page, the cream
// text, the green accent and the dark text on it.
const _mossBg = Color(0xFF1F2A19);
const _mossText = Color(0xFFF5F1E6);
const _mossAccent = Color(0xFF9EBF5E);
const _mossOnAccent = Color(0xFF1B2412);

class LandingPage extends StatefulWidget {
  const LandingPage({super.key});

  @override
  State<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends State<LandingPage> {
  LandingMode _mode = LandingMode.stats;

  /// The About Us / How it works screen open in [LandingMode.about].
  LandingTab _aboutTab = LandingTab.who;

  /// Whether the header's menu is open (the website's phone "Menu" button).
  bool _menuOpen = false;

  /// The views this one was opened from, so the phone's back button steps
  /// back through them as the browser's does on the website.
  final List<LandingMode> _history = [];
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  // A menu item opens the About Us or How it works screen on its section,
  // from anywhere on the landing. Going from one section to another stays on
  // the same screen, so one back press still returns to where it began.
  void _openAbout(LandingTab tab) {
    if (_mode == LandingMode.about) {
      setState(() {
        _aboutTab = tab;
        _menuOpen = false;
      });
      _toTop();
      return;
    }
    _aboutTab = tab;
    _setMode(LandingMode.about);
  }

  void _setMode(LandingMode mode) {
    if (mode == _mode) return;
    setState(() {
      _menuOpen = false;
      if (mode == LandingMode.stats) {
        _history.clear();
      } else {
        _history.add(_mode);
      }
      _mode = mode;
    });
    _toTop();
  }

  void _goBack() {
    setState(
      () =>
          _mode = _history.isEmpty ? LandingMode.stats : _history.removeLast(),
    );
    _toTop();
  }

  // A finished sign-up opens the login with the landing behind it: going
  // back to a blank form for an account that now exists would only confuse.
  void _loginAfterSignup() {
    setState(() {
      _history.clear();
      _mode = LandingMode.login;
    });
    _toTop();
  }

  // Each view opens at its top, as each page does on the website; an offset
  // kept from the long landing would leave a short form off the screen.
  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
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
    final registering =
        _mode == LandingMode.householdSignup ||
        _mode == LandingMode.workerSignup;
    return PopScope(
      canPop: _mode == LandingMode.stats,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: Scaffold(
        backgroundColor: _mossBg,
        body: registering ? _buildRegister(context) : _buildLanding(context),
      ),
    );
  }

  // The website's landing at phone width (HomeView.jsx): the header, then
  // the hero with its open-jobs card and the light sections under it. Login
  // and Sign Up put their panel in the hero's place, 20px under the header,
  // with "← Back" over it.
  Widget _buildLanding(BuildContext context) {
    final media = MediaQuery.of(context);
    final aboutOpen = _mode == LandingMode.about;
    final authOpen = !aboutOpen && _mode != LandingMode.stats;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopNav(
          onLogin: () => _setMode(LandingMode.login),
          onSignup: () => _setMode(LandingMode.signupChoice),
          onHome: () => _setMode(LandingMode.stats),
          menuOpen: _menuOpen,
          onMenu: () => setState(() => _menuOpen = !_menuOpen),
        ),
        if (_menuOpen)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: media.size.height * 0.6),
            child: SingleChildScrollView(
              child: LandingMenuPanel(
                activeTab: aboutOpen ? _aboutTab : null,
                onNavigate: _openAbout,
              ),
            ),
          ),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (aboutOpen)
                  LandingAboutPage(
                    tab: _aboutTab,
                    onNavigate: _openAbout,
                    onHome: () => _setMode(LandingMode.stats),
                    onPostJob: () => _setMode(LandingMode.householdSignup),
                    onFindWork: () => _setMode(LandingMode.workerSignup),
                  )
                else
                  CustomPaint(
                    painter: const _HeroBackdropPainter(),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: media.size.height - media.padding.top - 64,
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          authOpen ? 20 : 112,
                          20,
                          authOpen ? 48 + media.padding.bottom : 128,
                        ),
                        child: authOpen ? _authPanel() : _hero(),
                      ),
                    ),
                  ),
                if (_mode == LandingMode.stats)
                  LandingTrustStrip(
                    onReadMore: () => _openAbout(LandingTab.trust),
                  ),
                if (!authOpen)
                  LandingFooter(
                    onNavigate: _openAbout,
                    bottomInset: media.padding.bottom,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _hero() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _LocationPill(),
        const SizedBox(height: 24),
        const _HeroHeadline(),
        const SizedBox(height: 20),
        const _HeroCopy(),
        const SizedBox(height: 22),
        const _HeroChips(),
        const SizedBox(height: 28),
        _HeroActions(
          onPostJob: () => _setMode(LandingMode.householdSignup),
          onFindWork: () => _setMode(LandingMode.workerSignup),
        ),
        const SizedBox(height: 36),
        const _StatsCard(),
      ],
    );
  }

  Widget _authPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: _BackLink(onPressed: () => _setMode(LandingMode.stats)),
        ),
        const SizedBox(height: 16),
        if (_mode == LandingMode.login)
          _LoginPanel(
            onWorkerDashboard: _openWorkerDashboard,
            onHouseholdDashboard: _openHouseholdDashboard,
          )
        else
          _SignupChoicePanel(
            onHousehold: () => _setMode(LandingMode.householdSignup),
            onWorker: () => _setMode(LandingMode.workerSignup),
          ),
      ],
    );
  }

  // The website's register page (AppViews.jsx, .register-page): no header,
  // the light card on the dark page. "Login here" under it opens Login; the
  // phone's back button returns to where it was opened from.
  Widget _buildRegister(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return Stack(
      children: [
        SingleChildScrollView(
          controller: _scroll,
          child: CustomPaint(
            painter: const _RegisterBackdropPainter(),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                padding.top + 28,
                24,
                padding.bottom + 60,
              ),
              child: _SignupFormPanel(
                key: ValueKey(_mode),
                role: _mode == LandingMode.workerSignup
                    ? SignupRole.worker
                    : SignupRole.household,
                onLogin: () => _setMode(LandingMode.login),
                onCreated: _loginAfterSignup,
              ),
            ),
          ),
        ),
        // The light card scrolls under a dark strip, so the status bar's
        // white icons never sit on cream.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: padding.top,
          child: const ColoredBox(color: _mossBg),
        ),
      ],
    );
  }
}

/// The hero's backdrop (main.css, .hero-section.hero-dark): a 22px grid of
/// faint cream dots, a dark glow at the top left and a green one low down.
class _HeroBackdropPainter extends CustomPainter {
  const _HeroBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.save();
    canvas.clipRect(bounds);
    canvas.drawRect(bounds, Paint()..color = _mossBg);
    // ::before, a 700px circle at -80/-120 from the page top (64px over
    // this box, under the header); ::after, 500px with its right edge 200px
    // in from the right and its bottom 100px under the hero. Each fades out
    // at 70% of the way to its box's corner.
    _glow(
      canvas,
      bounds,
      const Offset(-80 + 350, -120 + 350 - 64),
      350 * math.sqrt2 * 0.7,
      const Color(0xBF37462A),
    );
    _glow(
      canvas,
      bounds,
      Offset(size.width - 200 - 250, size.height + 100 - 250),
      250 * math.sqrt2 * 0.7,
      const Color(0x1F9EBF5E),
    );
    final dot = Paint()..color = const Color(0x0DF5F1E6);
    for (var y = 11.0; y < size.height; y += 22) {
      for (var x = 11.0; x < size.width; x += 22) {
        canvas.drawCircle(Offset(x, y), 1, dot);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HeroBackdropPainter oldDelegate) => false;
}

/// A CSS radial glow: [color] at [center] fading out by [radius].
void _glow(
  Canvas canvas,
  Rect bounds,
  Offset center,
  double radius,
  Color color,
) {
  canvas.drawRect(
    bounds,
    Paint()
      ..shader = RadialGradient(
        colors: [color, color.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(center: center, radius: radius)),
  );
}

/// The register page's backdrop (.register-page): two wide, faint glows
/// from the top-left and bottom-right corners.
class _RegisterBackdropPainter extends CustomPainter {
  const _RegisterBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, Paint()..color = _mossBg);
    // A CSS circle reaches the farthest corner; its stop is a share of that.
    double farthest(Offset center) => [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((corner) => (corner - center).distance).reduce(math.max);
    const topLeft = Offset(-120, -120);
    final bottomRight = Offset(size.width + 80, size.height + 80);
    _glow(
      canvas,
      bounds,
      topLeft,
      farthest(topLeft) * 0.42,
      const Color(0x9929341F),
    );
    _glow(
      canvas,
      bounds,
      bottomRight,
      farthest(bottomRight) * 0.36,
      const Color(0x1A9EBF5E),
    );
  }

  @override
  bool shouldRepaint(covariant _RegisterBackdropPainter oldDelegate) => false;
}

/// The website's fixed header: the brand, a Menu button, then Login and Sign
/// Up. The Menu button opens the About, How it works, Services and Trust &
/// safety menus under it, as the website's phone header does.
class _TopNav extends StatelessWidget {
  const _TopNav({
    required this.onLogin,
    required this.onSignup,
    required this.onHome,
    required this.menuOpen,
    required this.onMenu,
  });

  final VoidCallback onLogin;
  final VoidCallback onSignup;
  final VoidCallback onHome;
  final bool menuOpen;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      height: top + 64,
      padding: EdgeInsets.fromLTRB(16, top, 16, 0),
      decoration: const BoxDecoration(
        color: Color(0xE629341F),
        border: Border(bottom: BorderSide(color: Color(0x269EBF5E))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                button: true,
                label: 'GawaGo home',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onHome,
                  child: const Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: 'Gawa'),
                        TextSpan(
                          text: 'Go',
                          style: TextStyle(color: _mossAccent),
                        ),
                      ],
                    ),
                    style: TextStyle(
                      color: _mossText,
                      fontSize: 20,
                      height: 1.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                ),
              ),
            ),
          ),
          _NavButton(label: 'Login', outlined: true, onPressed: onLogin),
          const SizedBox(width: 6),
          _NavButton(label: 'Sign Up', onPressed: onSignup),
          const SizedBox(width: 4),
          // The website's phone header: an icon, not the word "Menu" --
          // three lines, or an X while the menu is open.
          Semantics(
            button: true,
            label: 'Menu',
            expanded: menuOpen,
            excludeSemantics: true,
            child: SizedBox(
              width: 40,
              height: 40,
              child: IconButton(
                onPressed: onMenu,
                padding: EdgeInsets.zero,
                color: _mossText,
                icon: Icon(menuOpen ? Icons.close : Icons.menu, size: 24),
              ),
            ),
          ),
        ],
      ),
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
    // 41px: 9px by 12px around 14px text, inside a 1px edge (the website's
    // phone header).
    return _navButton();
  }

  Widget _navButton() {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: outlined ? _mossText : _mossOnAccent,
        backgroundColor: outlined ? Colors.transparent : _mossAccent,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: outlined ? const Color(0x59F5F1E6) : _mossAccent,
          ),
        ),
        textStyle: const TextStyle(
          fontFamily: GawaGoColors.fontBody,
          fontSize: 14,
          height: 1.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
      ),
      child: Text(label),
    );
  }
}

/// The hero's "Tayabas City" kicker.
class _LocationPill extends StatelessWidget {
  const _LocationPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0x1F9EBF5E),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x4D9EBF5E)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: _mossAccent,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          const Text(
            'TAYABAS CITY',
            style: TextStyle(
              color: _mossAccent,
              fontSize: 11,
              height: 1.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.32,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Find trusted helpers and skilled workers near you." at the web's
/// clamp(40px, 13vw, 56px), with "trusted" green over a 4px green rule.
class _HeroHeadline extends StatelessWidget {
  const _HeroHeadline();

  static const _lead = 'Find ';
  static const _accent = 'trusted';

  @override
  Widget build(BuildContext context) {
    final size = (MediaQuery.sizeOf(context).width * 0.13).clamp(40.0, 56.0);
    final span = TextSpan(
      style: TextStyle(
        color: _mossText,
        fontFamily: GawaGoColors.fontBody,
        fontSize: size,
        height: 1.05,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.03 * size,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      children: const [
        TextSpan(text: _lead),
        TextSpan(
          text: _accent,
          style: TextStyle(color: _mossAccent),
        ),
        TextSpan(text: '\nhelpers and\nskilled workers\nnear you.'),
      ],
    );
    return CustomPaint(
      foregroundPainter: _AccentRulePainter(
        span: span,
        start: _lead.length,
        end: _lead.length + _accent.length,
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
      ),
      child: Text.rich(span),
    );
  }
}

/// The 4px rule the web's `.hero-title span` draws under "trusted": a bottom
/// border on the word's own box, just under its letters.
class _AccentRulePainter extends CustomPainter {
  const _AccentRulePainter({
    required this.span,
    required this.start,
    required this.end,
    required this.textScaler,
    required this.textDirection,
  });

  final TextSpan span;
  final int start;
  final int end;
  final TextScaler textScaler;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    final painter = TextPainter(
      text: span,
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout(maxWidth: size.width);
    final paint = Paint()..color = const Color(0x669EBF5E);
    for (final box in painter.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: end),
    )) {
      canvas.drawRect(
        Rect.fromLTRB(box.left, box.bottom, box.right, box.bottom + 4),
        paint,
      );
    }
    painter.dispose();
  }

  @override
  bool shouldRepaint(covariant _AccentRulePainter oldDelegate) =>
      oldDelegate.span != span || oldDelegate.textScaler != textScaler;
}

class _HeroCopy extends StatelessWidget {
  const _HeroCopy();

  @override
  Widget build(BuildContext context) {
    return const Text(
      'GawaGo connects households and workers with smart matching, '
      'transparent rates, and a fair reputation system.',
      style: TextStyle(
        color: Color(0xCCF5F1E6),
        fontSize: 16,
        height: 1.7,
        fontWeight: FontWeight.w300,
        letterSpacing: 0,
        leadingDistribution: TextLeadingDistribution.even,
      ),
    );
  }
}

/// The website's three small pills under the hero copy.
class _HeroChips extends StatelessWidget {
  const _HeroChips();

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final label in const [
          'Post jobs',
          'Apply nearby',
          'Verify profiles',
        ])
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0x12F5F1E6),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: const Color(0x479EBF5E)),
            ),
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xD6F5F1E6),
                fontSize: 12,
                height: 1.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0,
              ),
            ),
          ),
      ],
    );
  }
}

/// "Post a Job" and "Find Work", as wide as their words, side by side.
class _HeroActions extends StatelessWidget {
  const _HeroActions({required this.onPostJob, required this.onFindWork});

  final VoidCallback onPostJob;
  final VoidCallback onFindWork;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _ActionButton(label: 'Post a Job', filled: true, onPressed: onPostJob),
        _ActionButton(label: 'Find Work', onPressed: onFindWork),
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
    // 50.5px: the web's 14px by 30px (filled) or 13px by 28px inside a 1px
    // edge (outlined) around 15px text.
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: filled ? _mossOnAccent : _mossText,
        backgroundColor: filled ? _mossAccent : Colors.transparent,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: filled
            ? const EdgeInsets.symmetric(horizontal: 30, vertical: 14)
            : const EdgeInsets.symmetric(horizontal: 29, vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(filled ? 8 : 10),
          side: filled
              ? BorderSide.none
              : const BorderSide(color: Color(0x59F5F1E6)),
        ),
        textStyle: const TextStyle(
          fontFamily: GawaGoColors.fontBody,
          fontSize: 15,
          height: 1.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
      ),
      child: Text(label),
    );
  }
}

/// The web's "← Back" over the Login and Sign Up panels.
class _BackLink extends StatelessWidget {
  const _BackLink({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      color: _mossAccent,
      fontSize: 15.2,
      height: 1.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
    );
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(6),
        child: const Padding(
          padding: EdgeInsets.symmetric(vertical: 5.6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(child: Text('←', style: style)),
              SizedBox(width: 6.4),
              Text('Back', style: style),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sign Up's two choices, as the web shows them on a phone: the picture
/// beside the words so both fit on the screen.
class _SignupChoicePanel extends StatelessWidget {
  const _SignupChoicePanel({required this.onHousehold, required this.onWorker});

  final VoidCallback onHousehold;
  final VoidCallback onWorker;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Create your account',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _mossText,
            fontSize: 24,
            height: 1.2,
            fontWeight: FontWeight.w500,
            letterSpacing: 0,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Choose how you’ll use GawaGo.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Color(0xCCF5F1E6),
            fontSize: 16,
            height: 1.5,
            letterSpacing: 0,
          ),
        ),
        const SizedBox(height: 14),
        _RoleCard(
          title: 'Household',
          subtitle: 'Post jobs and hire trusted workers',
          worker: false,
          onPressed: onHousehold,
        ),
        const SizedBox(height: 12),
        _RoleCard(
          title: 'Worker',
          subtitle: 'Find jobs near your barangay',
          worker: true,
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
    required this.worker,
    required this.onPressed,
  });

  final String title;
  final String subtitle;
  final bool worker;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: Material(
        color: const Color(0xFFF3EFE5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0x479EBF5E)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 15),
            child: Row(
              children: [
                _RoleArt(worker: worker),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Color(0xFF10251A),
                          fontSize: 22,
                          height: 1.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: Color(0xFF385042),
                          fontSize: 13,
                          height: 1.45,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0,
                        ),
                      ),
                      const SizedBox(height: 10),
                      // Sized to its label, like the web's inline button.
                      Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: _mossAccent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Align(
                          widthFactor: 1,
                          child: Text(
                            'Create Account',
                            style: TextStyle(
                              color: _mossOnAccent,
                              fontSize: 14,
                              height: 1.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The web's household and worker pictures (.home-role-illustration), drawn
/// on its 170 by 138 box and shown at its phone size, 55%.
class _RoleArt extends StatelessWidget {
  const _RoleArt({required this.worker});

  final bool worker;

  static Widget _shape({
    required double left,
    required double top,
    required double width,
    required double height,
    required Color color,
    required BorderRadius radius,
    double angle = 0,
  }) {
    Widget box = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: color, borderRadius: radius),
    );
    if (angle != 0) box = Transform.rotate(angle: angle, child: box);
    return Positioned(left: left, top: top, child: box);
  }

  @override
  Widget build(BuildContext context) {
    // The pale blob behind both: 150 by 88, corners 55% 45% 48% 52%.
    final blob = _shape(
      left: 10,
      top: 42,
      width: 150,
      height: 88,
      color: const Color(0xFFDFE9F1),
      radius: const BorderRadius.only(
        topLeft: Radius.elliptical(82.5, 48.4),
        topRight: Radius.elliptical(67.5, 39.6),
        bottomRight: Radius.elliptical(72, 42.2),
        bottomLeft: Radius.elliptical(78, 45.8),
      ),
    );
    final parts = worker
        ? [
            blob,
            _shape(
              left: 43,
              top: 54,
              width: 84,
              height: 56,
              color: const Color(0xFFFF9858),
              radius: const BorderRadius.vertical(
                top: Radius.circular(22),
                bottom: Radius.circular(10),
              ),
            ),
            _shape(
              left: 57,
              top: -2,
              width: 56,
              height: 62,
              color: const Color(0xFF08365B),
              radius: const BorderRadius.vertical(
                top: Radius.elliptical(28, 31),
                bottom: Radius.elliptical(24.6, 27.3),
              ),
            ),
            // The bowl: a 10px brown rim under its white top.
            _shape(
              left: 21,
              top: 78,
              width: 128,
              height: 42,
              color: const Color(0xFFB97562),
              radius: const BorderRadius.vertical(
                top: Radius.circular(6.7),
                bottom: Radius.circular(35.3),
              ),
            ),
            _shape(
              left: 21,
              top: 78,
              width: 128,
              height: 32,
              color: const Color(0xFFF2F5F7),
              radius: const BorderRadius.vertical(
                top: Radius.circular(6.7),
                bottom: Radius.elliptical(35.3, 25.3),
              ),
            ),
          ]
        : [
            blob,
            _shape(
              left: 37,
              top: 55,
              width: 66,
              height: 48,
              color: const Color(0xFFFF9858),
              radius: const BorderRadius.vertical(
                top: Radius.circular(24),
                bottom: Radius.circular(16),
              ),
              angle: -8 * math.pi / 180,
            ),
            _shape(
              left: 79,
              top: 46,
              width: 34,
              height: 42,
              color: const Color(0xFF08365B),
              radius: const BorderRadius.vertical(
                top: Radius.elliptical(15.3, 18.9),
                bottom: Radius.elliptical(17, 21),
              ),
            ),
            _shape(
              left: 15,
              top: 86,
              width: 140,
              height: 34,
              color: const Color(0xFF31BEA1),
              radius: const BorderRadius.vertical(
                top: Radius.circular(27.9),
                bottom: Radius.circular(6.1),
              ),
            ),
          ];
    return ExcludeSemantics(
      child: SizedBox(
        width: 93.5,
        height: 75.9,
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox(
            width: 170,
            height: 138,
            child: Stack(clipBehavior: Clip.none, children: parts),
          ),
        ),
      ),
    );
  }
}

enum SignupRole { household, worker }

class _SignupFormPanel extends StatefulWidget {
  const _SignupFormPanel({
    super.key,
    required this.role,
    required this.onLogin,
    required this.onCreated,
  });

  final SignupRole role;

  /// The "Login here" link.
  final VoidCallback onLogin;

  /// The account was created: go to the login.
  final VoidCallback onCreated;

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
        widget.onCreated();
        return;
      }
      _showMessage('Account created. Please login to continue.');
      widget.onCreated();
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

  // The website's register card at phone width (AppViews.jsx, .login-shell
  // on .register-page): a cream card with the green "GawaGo Community
  // Platform" bar, the form, and "Already have an account?" under it.
  @override
  Widget build(BuildContext context) {
    final title = isWorker ? 'Register as Worker' : 'Register as Household';
    final subtitle = isWorker
        ? 'Set up your worker profile to start applying for jobs near you.'
        : 'Create your account to start finding trusted workers near you.';
    final emailNote = _currentEmailStatus?.message ?? '';

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: _regCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xE6D8CDBB)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x241F2A19),
            offset: Offset(0, 24),
            blurRadius: 64,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _RegisterTopBar(),
          Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: _regInk,
                    fontSize: 22,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.44,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: GawaGoColors.inkMuted,
                    fontSize: 13,
                    height: 1.5,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(height: 28),
                const _SectionTitle('Personal Information'),
                const SizedBox(height: 19),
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
                      // The web's note under the email: which accounts it
                      // already has, red when this role is taken.
                      below: emailNote.isEmpty
                          ? null
                          : Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                emailNote,
                                key: const Key('register-email-note'),
                                style: TextStyle(
                                  color: _roleBlocked
                                      ? _regError
                                      : GawaGoColors.inkMuted,
                                  fontSize: 14,
                                  height: 1.5,
                                  letterSpacing: 0,
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const _SectionTitle('Contact & Location'),
                const SizedBox(height: 18.6),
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
                  ],
                ),
                const SizedBox(height: 18.6),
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
                const SizedBox(height: 18.6),
                _ResponsiveInputs(
                  errors: _errors,
                  fields: [
                    _InputSpec(
                      'Street / House No.',
                      'e.g. 45 Mabini St.',
                      _streetController,
                      fieldKey: SignupField.streetAddress,
                      required: true,
                      below: const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          'Location coverage: Tayabas City, Quezon only.',
                          style: _regHelpStyle,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // The website asks a worker for the pin; the app asks a
                // household too, since its location is the pin rather than
                // a looked-up street.
                _WorkerLocationPreview(
                  worker: isWorker,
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
                  const SizedBox(height: 24),
                  const _SectionTitle('Worker Profile'),
                  const SizedBox(height: 19),
                  const _RegLabel('Bio / About Me'),
                  const SizedBox(height: 6),
                  _MultiLineInput(
                    hint:
                        'Tell households about yourself and your experience...',
                    controller: _bioController,
                  ),
                  const SizedBox(height: 18.6),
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
                    _RegError(_errors[SignupField.rate]!),
                  const SizedBox(height: 24),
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
                const SizedBox(height: 24),
                const _SectionTitle('Security'),
                const SizedBox(height: 19),
                _ResponsiveInputs(
                  errors: _errors,
                  fields: [
                    _InputSpec(
                      'Password',
                      '••••••••',
                      _passwordController,
                      obscure: true,
                      fieldKey: SignupField.password,
                      required: true,
                    ),
                    _InputSpec(
                      'Confirm Password',
                      '••••••••',
                      _confirmPasswordController,
                      obscure: true,
                      fieldKey: SignupField.confirmPassword,
                      required: true,
                    ),
                  ],
                ),
                const SizedBox(height: 29.5),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: TextButton(
                    onPressed: (_isSubmitting || _roleBlocked) ? null : _submit,
                    style: TextButton.styleFrom(
                      backgroundColor: _mossAccent,
                      foregroundColor: _mossOnAccent,
                      disabledBackgroundColor: _mossAccent.withValues(
                        alpha: 0.65,
                      ),
                      disabledForegroundColor: _mossOnAccent.withValues(
                        alpha: 0.65,
                      ),
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: const BorderSide(color: _mossAccent),
                      ),
                      textStyle: const TextStyle(
                        fontFamily: GawaGoColors.fontBody,
                        fontSize: 16,
                        height: 1.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                      ),
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: _mossOnAccent,
                            ),
                          )
                        : Text(
                            isWorker
                                ? 'Create Worker Account'
                                : 'Create Household Account',
                          ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
            decoration: const BoxDecoration(
              color: Color(0xFFF3EFE6),
              border: Border(top: BorderSide(color: Color(0xE6E0D8CC))),
            ),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Already have an account? ',
                  style: TextStyle(
                    color: Color(0xFF4A5E4F),
                    fontSize: 11.375,
                    height: 1.5,
                    letterSpacing: 0,
                  ),
                ),
                InkWell(
                  onTap: widget.onLogin,
                  child: const Text(
                    'Login here',
                    style: TextStyle(
                      color: _regGreen,
                      fontSize: 14,
                      height: 1.5,
                      letterSpacing: 0,
                      decoration: TextDecoration.underline,
                      decorationColor: _regGreen,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The register card's top bar: "GG" and "GawaGo Community Platform" on the
/// web's 135° dark-to-green gradient.
class _RegisterTopBar extends StatelessWidget {
  const _RegisterTopBar();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // CSS's 135deg runs corner-ward at 45°, whatever the box's shape.
        final width = constraints.maxWidth;
        const height = 78.0;
        final reach = (width + height) / 4;
        return Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 28),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-reach / (width / 2), -reach / (height / 2)),
              end: Alignment(reach / (width / 2), reach / (height / 2)),
              colors: const [_mossBg, Color(0xFF29341F), Color(0xFF8AAF4C)],
              stops: const [0, 0.55, 1],
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0x29FFFFFF),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: _mossAccent),
                ),
                child: const Text(
                  'GG',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    height: 1,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'GawaGo Community Platform',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// The register card's colours (main.css, .register-page .register-card).
const _regCard = Color(0xFFF2ECDC);
const _regInk = Color(0xFF1A2A1E);
const _regGreen = Color(0xFF4A632A);
const _regError = Color(0xFFB3372F);
const _regErrorEdge = Color(0xFFC44747);
const _regFill = Color(0xFFF5F0E8);
const _regEdge = Color(0xFFD8CDBB);
const _regPlaceholder = Color(0xFFA8A196);
const _regHelpStyle = TextStyle(
  color: GawaGoColors.inkMuted,
  fontSize: 11,
  height: 1.5,
  letterSpacing: 0,
);

/// A section's small green title with the rule running after it.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.extra = const []});

  final String text;

  /// More pieces after the title, before the rule (the skills' asterisk and
  /// "(choose up to 3)").
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: 8,
      children: [
        Text(
          text.toUpperCase(),
          style: const TextStyle(
            color: _regGreen,
            fontSize: 10,
            height: 1.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.9,
          ),
        ),
        ...extra,
        Expanded(child: Container(height: 1, color: const Color(0x4D9EBF5E))),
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
    this.below,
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

  /// A note under the field, after any message.
  final Widget? below;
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
        const gap = 16.0;
        final itemWidth = twoColumns
            ? (constraints.maxWidth - gap) / 2
            : constraints.maxWidth;

        return Wrap(
          spacing: gap,
          runSpacing: 18.6,
          children: fields
              .map(
                (field) => SizedBox(
                  width: field.label == 'Street / House No.'
                      ? constraints.maxWidth
                      : itemWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _RegLabel(
                        field.label,
                        showRequired:
                            field.required &&
                            field.controller.text.trim().isEmpty,
                      ),
                      const SizedBox(height: 6),
                      _RegInput(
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
                        _RegError(errors[field.fieldKey]!),
                      ?field.below,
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

/// The register form's label: 12px bold ink, with the red asterisk while the
/// field is still empty.
class _RegLabel extends StatelessWidget {
  const _RegLabel(this.text, {this.showRequired = false});

  final String text;
  final bool showRequired;

  static const _style = TextStyle(
    color: _regInk,
    fontSize: 12,
    height: 1.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.12,
  );

  @override
  Widget build(BuildContext context) {
    if (!showRequired) return Text(text, style: _style);
    return Text.rich(
      TextSpan(
        text: text,
        children: const [
          TextSpan(
            text: ' *',
            style: TextStyle(
              color: _regError,
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
            ),
          ),
        ],
      ),
      style: _style,
    );
  }
}

/// A field's problem, in the web's red under it.
class _RegError extends StatelessWidget {
  const _RegError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        message,
        style: const TextStyle(
          color: _regError,
          fontSize: 13.12,
          height: 1.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// The red ring the web draws round a field with a problem.
List<BoxShadow> _regErrorGlow(bool hasError) => hasError
    ? const [BoxShadow(color: Color(0x38C44747), spreadRadius: 2.88)]
    : const [];

OutlineInputBorder _regBorder(Color color, {double radius = 10}) =>
    OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: color),
    );

/// The register form's 45px field: cream fill, beige edge, 14px text; the
/// phone's "+63" sits in a tinted box at its left.
class _RegInput extends StatelessWidget {
  const _RegInput({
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
  final bool hasError;
  final Key? inputKey;

  @override
  Widget build(BuildContext context) {
    final edge = hasError ? _regErrorEdge : _regEdge;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        boxShadow: _regErrorGlow(hasError),
      ),
      child: SizedBox(
        height: 45,
        child: TextField(
          key: inputKey,
          controller: controller,
          obscureText: obscureText,
          keyboardType: keyboardType,
          style: const TextStyle(
            color: _regInk,
            fontSize: 14,
            height: 1.5,
            letterSpacing: 0,
          ),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: const TextStyle(
              color: _regPlaceholder,
              fontSize: 14,
              height: 1.5,
              letterSpacing: 0,
            ),
            prefixIcon: prefix == null
                ? null
                // The web's "+63" addon: a tinted cell with no rule of its
                // own between it and the number.
                : Container(
                    width: 51.6,
                    alignment: Alignment.center,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: const BoxDecoration(
                      color: Color(0x1A9EBF5E),
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(9),
                      ),
                    ),
                    child: Text(
                      prefix!,
                      style: const TextStyle(
                        color: _regGreen,
                        fontSize: 13,
                        height: 1.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 61.6,
              minHeight: 45,
            ),
            filled: true,
            fillColor: _regFill,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: _regBorder(edge),
            enabledBorder: _regBorder(edge),
            focusedBorder: _regBorder(hasError ? _regErrorEdge : _mossAccent),
          ),
        ),
      ),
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
    final edge = error == null ? _regEdge : _regErrorEdge;
    // A dropdown's style replaces the theme's text style, so the family has
    // to be named here or the field falls back to Roboto.
    const text = TextStyle(
      fontFamily: GawaGoColors.fontBody,
      color: _regInk,
      fontSize: 14,
      height: 1.5,
      letterSpacing: 0,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _RegLabel(label, showRequired: value == null),
        const SizedBox(height: 6),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            boxShadow: _regErrorGlow(error != null),
          ),
          child: DropdownButtonFormField<String>(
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
            dropdownColor: _regFill,
            style: text,
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: GawaGoColors.inkMuted,
            ),
            // The web's select shows its "--- Select Barangay ---" option in
            // the field's own ink.
            hint: Text(hint, style: text),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: _regFill,
              // A dense dropdown row is 24 tall, so 10.5 above and below
              // keeps the field at the web's 45.
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10.5,
              ),
              border: _regBorder(edge),
              enabledBorder: _regBorder(edge),
              focusedBorder: _regBorder(
                error == null ? _mossAccent : _regErrorEdge,
              ),
            ),
          ),
        ),
        if (error != null) _RegError(error!),
      ],
    );
  }
}

class _WorkerLocationPreview extends StatefulWidget {
  const _WorkerLocationPreview({
    required this.label,
    required this.value,
    required this.onChanged,
    this.worker = true,
    this.focus,
    this.error,
  });

  /// Whose pin this is: a worker's ("W", seen by households) or a
  /// household's ("H", seen by workers).
  final bool worker;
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

  // The web's .worker-location-picker: a pale box with the label and "Pin
  // required", the 260px map, the button and its note, 10px apart.
  @override
  Widget build(BuildContext context) {
    final hasError = widget.error != null;
    const header = TextStyle(
      color: _regInk,
      fontSize: 12,
      height: 1.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.12,
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF9F6EE),
        borderRadius: BorderRadius.circular(hasError ? 12 : 8),
        border: Border.all(color: hasError ? _regErrorEdge : _regLine),
        boxShadow: _regErrorGlow(hasError),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: widget.label,
                    children: [
                      if (widget.value == null)
                        const TextSpan(
                          text: ' *',
                          style: TextStyle(
                            color: _regGreen,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2,
                          ),
                        ),
                    ],
                  ),
                  style: header,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                widget.value == null ? 'Pin required' : 'Location pinned',
                style: const TextStyle(
                  color: _regGreen,
                  fontSize: 12,
                  height: 1.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            height: 260,
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0x3D4CAF74)),
            ),
            clipBehavior: Clip.antiAlias,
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
                            child: _MapPin(
                              label: widget.worker ? 'W' : 'H',
                              color: const Color(0xFFE85D04),
                            ),
                          ),
                        ],
                ),
                if (shouldLoadMapTiles) osmAttribution(),
              ],
            ),
          ),
          const SizedBox(height: 26),
          // Manual pinning already works by tapping the map above -- the
          // second button here used to claim a separate "manual" mode that
          // was permanently disabled and did nothing (F-24).
          _MiniMapButton(
            label: _locating
                ? 'Finding your location...'
                : 'Use My Current Location',
            onPressed: _locating ? null : _useCurrentLocation,
          ),
          const SizedBox(height: 10),
          // The web's note (WorkerLocationPicker): what the pin is for until
          // there is one, then where it sits. The app adds how its map moves,
          // since one finger scrolls the form.
          Text(
            widget.value == null
                ? 'Use your current location or tap the map to pin it. '
                      '${widget.worker ? 'Households' : 'Workers'} see your '
                      'distance from this point. Use two fingers to move or '
                      'zoom the map.'
                : 'Pinned at ${widget.value!.latitude.toStringAsFixed(7)}, '
                      '${widget.value!.longitude.toStringAsFixed(7)}. Tap the '
                      'map to move it.',
            style: const TextStyle(
              color: GawaGoColors.inkMuted,
              fontSize: 12,
              height: 1.45,
              letterSpacing: 0,
            ),
          ),
          if (widget.error != null) _RegError(widget.error!),
        ],
      ),
    );
  }
}

/// The register card's beige rule (#e0d8cc).
const _regLine = Color(0xFFE0D8CC);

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

/// The map box's green "Use My Current Location", 46px tall.
class _MiniMapButton extends StatelessWidget {
  const _MiniMapButton({required this.label, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: _mossAccent,
        foregroundColor: _mossOnAccent,
        disabledBackgroundColor: _mossAccent.withValues(alpha: 0.65),
        disabledForegroundColor: _mossOnAccent.withValues(alpha: 0.65),
        minimumSize: const Size(0, 46),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: _mossAccent),
        ),
        textStyle: const TextStyle(
          fontFamily: GawaGoColors.fontBody,
          fontSize: 14,
          height: 1.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
      ),
      child: Text(label),
    );
  }
}

/// The bio box: the register form's field, 100px tall.
class _MultiLineInput extends StatelessWidget {
  const _MultiLineInput({required this.hint, this.controller});

  final String hint;
  final TextEditingController? controller;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 100,
      child: TextField(
        controller: controller,
        maxLines: null,
        expands: true,
        textAlignVertical: TextAlignVertical.top,
        style: const TextStyle(
          color: _regInk,
          fontSize: 14,
          height: 1.5,
          letterSpacing: 0,
        ),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintMaxLines: 3,
          hintStyle: const TextStyle(
            color: _regPlaceholder,
            fontSize: 14,
            height: 1.5,
            letterSpacing: 0,
          ),
          filled: true,
          fillColor: _regFill,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 11,
          ),
          border: _regBorder(_regEdge),
          enabledBorder: _regBorder(_regEdge),
          focusedBorder: _regBorder(_mossAccent),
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
  void _toggle(String skill, bool checked) {
    final next = Set<String>.of(widget.selectedSkills);
    if (checked && next.length >= maxWorkerSkills) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('You can select up to $maxWorkerSkills skills only.'),
        ),
      );
      return;
    }
    setState(() {
      if (checked) {
        next.add(skill);
      } else {
        next.remove(skill);
      }
    });
    widget.onChanged(next);
  }

  Widget _skill(String skill) {
    final checked = widget.selectedSkills.contains(skill);
    final label = skill == gawagoOtherSkill ? 'Other (type it below)' : skill;
    return MergeSemantics(
      child: InkWell(
        onTap: () => _toggle(skill, !checked),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          child: Row(
            spacing: 8,
            children: [
              SizedBox.square(
                dimension: 16,
                child: OverflowBox(
                  maxWidth: 24,
                  maxHeight: 24,
                  child: Transform.scale(
                    scale: 16 / 18,
                    child: Checkbox(
                      value: checked,
                      onChanged: (value) => _toggle(skill, value ?? false),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: const VisualDensity(
                        horizontal: -4,
                        vertical: -4,
                      ),
                      overlayColor: const WidgetStatePropertyAll(
                        Colors.transparent,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(5),
                      ),
                      side: WidgetStateBorderSide.resolveWith(
                        (states) => BorderSide(
                          color: states.contains(WidgetState.selected)
                              ? _mossAccent
                              : const Color(0xFFDEE2E6),
                          width: 1,
                        ),
                      ),
                      fillColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.selected)
                            ? _mossAccent
                            : Colors.white,
                      ),
                      checkColor: Colors.white,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Color(0xFF4A5E4F),
                    fontSize: 13,
                    height: 1.5,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // The web's .skills-grid: a pale box, two columns 10px apart, each row as
  // tall as its taller skill.
  @override
  Widget build(BuildContext context) {
    final hasError = widget.error != null;
    final skills = gawagoSignupSkills;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(
          'Skills',
          extra: [
            if (widget.selectedSkills.isEmpty)
              const Text(
                '*',
                style: TextStyle(
                  color: _regError,
                  fontSize: 10,
                  height: 1.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            const Text(
              '(choose up to $maxWorkerSkills)',
              style: TextStyle(
                color: GawaGoColors.inkMuted,
                fontSize: 10,
                height: 1.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
              ),
            ),
          ],
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFF6F3EC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: hasError ? _regErrorEdge : _regLine),
            boxShadow: _regErrorGlow(hasError),
          ),
          child: Column(
            spacing: 10,
            children: [
              for (var index = 0; index < skills.length; index += 2)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      Expanded(child: _skill(skills[index])),
                      Expanded(
                        child: index + 1 < skills.length
                            ? _skill(skills[index + 1])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (widget.error != null) _RegError(widget.error!),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'More skills, like Childcare, Driving or Plumbing, can be added on '
            'My Profile after you sign up. Or tick Other and type yours.',
            style: _regHelpStyle,
          ),
        ),
        if (widget.selectedSkills.contains(gawagoOtherSkill)) ...[
          const SizedBox(height: 18.6),
          // Same label and field as the rest of the form.
          _RegLabel(
            'Your other skill',
            showRequired: widget.customSkillController.text.trim().isEmpty,
          ),
          const SizedBox(height: 6),
          KeyedSubtree(
            key: const ValueKey('register-custom-skill'),
            child: _RegInput(
              hint: 'e.g. Masonry',
              controller: widget.customSkillController,
              hasError: widget.customSkillError != null,
            ),
          ),
          if (widget.customSkillError != null)
            _RegError(widget.customSkillError!),
        ],
      ],
    );
  }
}

class _LoginPanel extends StatefulWidget {
  const _LoginPanel({
    required this.onWorkerDashboard,
    required this.onHouseholdDashboard,
  });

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
        builder: (_) =>
            ForgotPasswordScreen(initialIdentifier: _usernameController.text),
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

  // The website's login card at phone width (HomeView.jsx, .home-login-card
  // form): the heading, any error under it, the two fields, "Forgot your
  // password?" and the full-width Login.
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 32),
      decoration: BoxDecoration(
        color: const Color(0xF029341F),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x409EBF5E)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Login to GawaGo',
            style: TextStyle(
              color: _mossText,
              fontSize: 24,
              height: 1.2,
              fontWeight: FontWeight.w500,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Enter your credentials. We will open the right dashboard for '
            'your account.',
            style: TextStyle(
              color: Color(0xCCF5F1E6),
              fontSize: 16,
              height: 1.5,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 20),
          if (_loginError != null) ...[
            _LoginErrorBanner(
              key: const Key('login-error'),
              message: _loginError!,
            ),
            const SizedBox(height: 18),
          ],
          if (_choices.isNotEmpty) ...[
            Container(
              key: const Key('login-choose-account'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: GawaGoColors.primary.withValues(alpha: 0.12),
                border: Border.all(
                  color: GawaGoColors.primary.withValues(alpha: 0.4),
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Two accounts use this email and password. Which one do you want to log in to?',
                    style: TextStyle(
                      color: _mossText,
                      fontSize: 14,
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
                          foregroundColor: _mossText,
                          side: const BorderSide(color: Color(0x599EBF5E)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Text(
                          'Log in as ${choice.roleLabel} (@${choice.username})',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          const _LoginLabel('Email or Username'),
          const SizedBox(height: 8),
          _LoginInput(
            hint: 'Enter your email or username',
            controller: _usernameController,
            hasError: _loginError != null,
          ),
          const SizedBox(height: 16),
          const _LoginLabel('Password'),
          const SizedBox(height: 8),
          _LoginInput(
            hint: 'Enter your password',
            obscureText: true,
            controller: _passwordController,
            hasError: _loginError != null,
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 25.2,
            child: Align(
              alignment: Alignment.centerRight,
              child: InkWell(
                onTap: _openForgotPassword,
                borderRadius: BorderRadius.circular(4),
                child: const Text(
                  'Forgot your password?',
                  style: TextStyle(
                    color: _mossAccent,
                    fontSize: 14,
                    height: 1.5,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 38,
            child: TextButton(
              onPressed: _isSubmitting ? null : _login,
              style: TextButton.styleFrom(
                backgroundColor: _mossAccent,
                foregroundColor: _mossOnAccent,
                disabledBackgroundColor: _mossAccent.withValues(alpha: 0.65),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: const BorderSide(color: _mossAccent),
                ),
                textStyle: const TextStyle(
                  fontFamily: GawaGoColors.fontBody,
                  fontSize: 16,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                ),
              ),
              child: _isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _mossOnAccent,
                      ),
                    )
                  : const Text('Login'),
            ),
          ),
        ],
      ),
    );
  }
}

/// The login card's label: 16px semibold cream at 80%.
class _LoginLabel extends StatelessWidget {
  const _LoginLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: Color(0xCCF5F1E6),
        fontSize: 16,
        height: 1.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
    );
  }
}

/// The login card's 46px field: the web's #f0e7cc fill, 8px corners and
/// 16px text, red-edged after a failed login.
class _LoginInput extends StatelessWidget {
  const _LoginInput({
    required this.hint,
    this.obscureText = false,
    this.controller,
    this.hasError = false,
  });

  final String hint;
  final bool obscureText;
  final TextEditingController? controller;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder edge(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: color),
    );
    return SizedBox(
      height: 46,
      child: TextField(
        controller: controller,
        obscureText: obscureText,
        style: const TextStyle(
          color: GawaGoColors.inkMuted,
          fontSize: 16,
          height: 1.5,
          letterSpacing: 0,
        ),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: const TextStyle(
            color: Color(0x94113021),
            fontSize: 16,
            height: 1.5,
            letterSpacing: 0,
          ),
          filled: true,
          fillColor: GawaGoColors.input,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 11,
          ),
          border: edge(GawaGoColors.line),
          enabledBorder: edge(
            hasError ? const Color(0xFFDC3545) : GawaGoColors.line,
          ),
          focusedBorder: edge(hasError ? const Color(0xFFDC3545) : _mossAccent),
        ),
      ),
    );
  }
}

/// The web's dark-card error banner (.home-login-error): a red-tinted box
/// with a thicker left edge and a round "!".
class _LoginErrorBanner extends StatelessWidget {
  const _LoginErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    const edge = Color(0x80C44747);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      decoration: BoxDecoration(
        color: const Color(0x24C44747),
        borderRadius: BorderRadius.circular(10),
        border: const Border(
          left: BorderSide(color: edge, width: 4),
          top: BorderSide(color: edge),
          right: BorderSide(color: edge),
          bottom: BorderSide(color: edge),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 9,
        children: [
          Container(
            width: 18,
            height: 18,
            margin: const EdgeInsets.only(top: 1),
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFFC44747),
              shape: BoxShape.circle,
            ),
            child: const Text(
              '!',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                height: 1,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xFFF0B5AB),
                fontSize: 14,
                height: 1.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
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
      setState(
        () => _error = 'Enter the email or username you signed up with.',
      );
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
            onPressed: (_busy || _code.length != _codeLength) ? null : _confirm,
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

/// The label over a field on the confirm-code and password-reset screens.
class _FormLabel extends StatelessWidget {
  const _FormLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: GawaGoColors.mutedText,
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 0,
      ),
    );
  }
}

/// A field on the confirm-code and password-reset screens.
class _TextInput extends StatelessWidget {
  const _TextInput({
    required this.hint,
    this.obscureText = false,
    this.controller,
    this.keyboardType,
  });

  final String hint;
  final bool obscureText;
  final TextEditingController? controller;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: TextField(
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
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(
              color: GawaGoColors.primary,
              width: 1.4,
            ),
          ),
        ),
      ),
    );
  }
}

/// The hero's open-jobs card (.hero-snapshot-card): a green rule fading out
/// along its top, the live badge, and the count in large green figures.
class _StatsCard extends StatefulWidget {
  const _StatsCard();

  @override
  State<_StatsCard> createState() => _StatsCardState();
}

class _StatsCardState extends State<_StatsCard> {
  // The website's number: the public summary's open jobs, the same total
  // the "Open jobs" tile below shows, rather than counting every page of
  // the job list.
  final Future<Map<String, dynamic>> _summary = fetchPublicSummary();

  static const _quiet = TextStyle(
    color: Color(0x8CF5F1E6),
    fontSize: 15,
    height: 1.5,
    letterSpacing: 0,
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _summary,
      builder: (context, snapshot) {
        final openJobs = publicSummaryCount(snapshot.data, 'openJobs') ?? 0;
        return Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 300),
          decoration: BoxDecoration(
            color: const Color(0xE629341F),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0x409EBF5E)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 30,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _LivePill(),
                    const SizedBox(height: 22),
                    const Text('Open Jobs', style: _quiet),
                    const SizedBox(height: 4),
                    Text(
                      '$openJobs',
                      style: const TextStyle(
                        color: _mossAccent,
                        fontSize: 64,
                        height: 1,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -2.56,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Jobs waiting for workers to apply',
                      style: _quiet,
                    ),
                  ],
                ),
              ),
              const Positioned(
                left: 0,
                top: 0,
                right: 0,
                height: 3,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [_mossAccent, Color(0x009EBF5E)],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The card's "Open Jobs Live" badge.
class _LivePill extends StatelessWidget {
  const _LivePill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x269EBF5E),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x4D9EBF5E)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: _mossAccent,
              shape: BoxShape.circle,
            ),
          ),
          const Text(
            'OPEN JOBS LIVE',
            style: TextStyle(
              color: _mossAccent,
              fontSize: 12,
              height: 1.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.72,
            ),
          ),
        ],
      ),
    );
  }
}
