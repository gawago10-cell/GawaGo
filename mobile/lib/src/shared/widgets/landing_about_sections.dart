import 'package:flutter/material.dart';

import '../../core/api/gawago_api.dart';
import '../../core/theme/gawago_colors.dart';
import 'feather_icon.dart';
import 'landing_content.dart';
import 'tayabas_outline.dart';

/// The landing page's public totals (`GET analytics/public-summary/`): open
/// jobs, verified workers, completed jobs and accounts. Counts only, for
/// anyone, signed in or not; the hero's open-jobs card reads the same numbers.
Future<Map<String, dynamic>> fetchPublicSummary() =>
    GawaGoApi.get('/analytics/public-summary/', authenticated: false);

int? publicSummaryCount(Map<String, dynamic>? summary, String key) {
  final value = summary?[key];
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}');
}

/// The About Us / How it works screens a menu item opens (the website's
/// `AboutView` tabs).
enum LandingTab { who, trust, services, households, workers }

/// Whether [tab] is one of the two How it works sides.
bool isHowTab(LandingTab tab) =>
    tab == LandingTab.households || tab == LandingTab.workers;

// The website's light-section colours (landing.css).
const _page = Color(0xFFF6F4EC);
const _ink = Color(0xFF1F2A19);
const _line = Color(0xFFE0D8CC);
const _body = Color(0xFF4B5442);
const _lead = Color(0xFF2C3A2D);
const _eyebrow = Color(0xFF5C7A34);
const _iconBox = Color(0xFFE9F1D6);
const _iconInk = Color(0xFF3F5A1F);
const _darkMenu = Color(0xFF141C10);
const _accent = GawaGoColors.primary;

/// The website's small stroke icons (LandingIcon.jsx), as Feather paths.
class LandingIcons {
  LandingIcons._();

  static const shield = [
    'M12 3l8 3v6c0 4.5-3.2 8-8 9-4.8-1-8-4.5-8-9V6l8-3z',
    'M9 12l2 2 4-4',
  ];
  static const pin = [
    'M12 21s7-6.2 7-11.5A7 7 0 005 9.5C5 14.8 12 21 12 21z',
    'M9.5 9.5A2.5 2.5 0 1 0 14.5 9.5A2.5 2.5 0 1 0 9.5 9.5Z',
  ];
  static const lock = [
    'M7 11H17A2 2 0 0 1 19 13V19A2 2 0 0 1 17 21H7A2 2 0 0 1 5 19V13A2 2 0 0 1 7 11Z',
    'M8 11V8a4 4 0 018 0v3',
  ];
  static const star = [
    'M12 3l2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9L12 3z',
  ];
  static const flag = ['M5 21V4m0 0h11l-2 4 2 4H5'];
  static const check = ['M4 12l5 5L20 6'];
  static const mail = [
    'M5 5H19A2 2 0 0 1 21 7V17A2 2 0 0 1 19 19H5A2 2 0 0 1 3 17V7A2 2 0 0 1 5 5Z',
    'M3 7l9 6 9-6',
  ];
  static const phone = [
    'M5 4h4l2 5-2.5 1.5a11 11 0 005 5L15 13l5 2v4a2 2 0 01-2 2A16 16 0 013 6a2 2 0 012-2z',
  ];

  static List<String> named(String name) => switch (name) {
    'shield' => shield,
    'pin' => pin,
    'lock' => lock,
    'star' => star,
    'flag' => flag,
    'check' => check,
    'mail' => mail,
    _ => phone,
  };
}

TextStyle _text(
  double size,
  Color color, {
  FontWeight weight = FontWeight.w400,
  double height = 1.5,
  double? letterSpacing,
}) => TextStyle(
  color: color,
  fontSize: size,
  fontWeight: weight,
  height: height,
  letterSpacing: letterSpacing,
);

/// The four trust cards under the landing hero, with a way into the full
/// Trust & safety screen (the website's `LandingTrustStrip`).
class LandingTrustStrip extends StatelessWidget {
  const LandingTrustStrip({super.key, required this.onReadMore});

  final VoidCallback onReadMore;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _page,
      padding: const EdgeInsets.fromLTRB(16, 48, 16, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Built so you can trust who you hire',
              style: _text(28, _ink, weight: FontWeight.w700, height: 1.2),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Four things GawaGo checks, so a household and a worker both know '
            'who they are dealing with.',
            style: _text(16, _body, height: 1.55),
          ),
          const SizedBox(height: 20),
          // One card holding four short rows (icon beside the text), like the
          // website at phone width, instead of four tall cards.
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _line),
            ),
            child: Column(
              children: [
                for (final (i, point) in landingTrustStripPoints.indexed)
                  Container(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                    decoration: i == 0
                        ? null
                        : const BoxDecoration(
                            border: Border(
                              top: BorderSide(color: Color(0xFFECE6DB)),
                            ),
                          ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _IconBox(point.icon, size: 40),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                point.title,
                                style: _text(16, _ink, weight: FontWeight.w700),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                point.short,
                                style: _text(14, _body, height: 1.5),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: onReadMore,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'Read more on the About Us page',
                    style: _text(
                      16,
                      _iconInk,
                      weight: FontWeight.w700,
                    ).copyWith(decoration: TextDecoration.underline),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IconBox extends StatelessWidget {
  const _IconBox(this.name, {required this.size});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: size > 44 ? _iconBox : const Color(0xFFE1ECC8),
        borderRadius: BorderRadius.circular(size > 44 ? 14 : 12),
      ),
      child: FeatherIcon(
        LandingIcons.named(name),
        size: size > 44 ? 26 : 22,
        color: _iconInk,
      ),
    );
  }
}

/// The footer under the landing page and the About Us screens: the contact
/// details and the Information links. (Login, Sign Up, Post a Job and Find
/// Work are already on the screen above it, so the app does not repeat them.)
class LandingFooter extends StatelessWidget {
  const LandingFooter({
    super.key,
    required this.onNavigate,
    this.bottomInset = 0,
  });

  final ValueChanged<LandingTab> onNavigate;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _darkMenu,
      padding: EdgeInsets.fromLTRB(20, 40, 20, 24 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            const TextSpan(
              children: [
                TextSpan(text: 'Gawa'),
                TextSpan(
                  text: 'Go',
                  style: TextStyle(color: _accent),
                ),
              ],
            ),
            style: _text(28, Colors.white, weight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Text(
            'Connecting households in Tayabas City with domestic helpers and '
            'skilled workers.',
            style: _text(15, const Color(0xFFD6DCCB), height: 1.6),
          ),
          const SizedBox(height: 18),
          Semantics(
            label: 'Contact GawaGo',
            container: true,
            child: Column(
              children: const [
                _ContactRow('mail', LandingContact.email),
                SizedBox(height: 12),
                _ContactRow('phone', LandingContact.phone),
                SizedBox(height: 12),
                _ContactRow('pin', LandingContact.place),
              ],
            ),
          ),
          const SizedBox(height: 32),
          Semantics(
            header: true,
            child: Text(
              'INFORMATION',
              style: _text(
                16,
                Colors.white,
                weight: FontWeight.w700,
                letterSpacing: 0.64,
              ),
            ),
          ),
          const SizedBox(height: 6),
          for (final (label, tab) in [
            ('About Us', LandingTab.who),
            ('Trust & safety', LandingTab.trust),
            ('How it works', LandingTab.households),
            ('Services', LandingTab.services),
          ])
            _FooterLink(label: label, onTap: () => onNavigate(tab)),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.only(top: 18),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0x24FFFFFF))),
            ),
            child: Text(
              '© ${DateTime.now().year} GawaGo. All rights reserved.',
              style: _text(14, const Color(0xFFAEB8A0)),
            ),
          ),
        ],
      ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow(this.icon, this.text);

  final String icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Color(0xFF27331C),
            shape: BoxShape.circle,
          ),
          child: FeatherIcon(
            LandingIcons.named(icon),
            size: 20,
            color: _accent,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: _text(16, const Color(0xFFD6DCCB)))),
      ],
    );
  }
}

class _FooterLink extends StatelessWidget {
  const _FooterLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(label, style: _text(16, const Color(0xFFD6DCCB))),
          ),
        ),
      ),
    );
  }
}

/// The header's menu on a phone, as the website opens it behind its Menu
/// button: About, How it works, Services and Trust & safety. How it works
/// opens its two items; the others open their screen.
class LandingMenuPanel extends StatefulWidget {
  const LandingMenuPanel({super.key, required this.onNavigate, this.activeTab});

  final ValueChanged<LandingTab> onNavigate;

  /// The screen open now, so its menu reads as current.
  final LandingTab? activeTab;

  @override
  State<LandingMenuPanel> createState() => _LandingMenuPanelState();
}

class _LandingMenuPanelState extends State<LandingMenuPanel> {
  String? _open;

  @override
  Widget build(BuildContext context) {
    final active = widget.activeTab;
    // Only How it works opens a list: it has two screens. About, Services
    // and Trust & safety each open one screen, so they go straight there
    // (as on the website).
    final groups = <(String, String, bool, List<Widget>?)>[
      ('about', 'About', active == LandingTab.who, null),
      (
        'how',
        'How it works',
        active != null && isHowTab(active),
        [
          _MenuLink(
            'For households',
            () => widget.onNavigate(LandingTab.households),
          ),
          _MenuLink('For workers', () => widget.onNavigate(LandingTab.workers)),
        ],
      ),
      ('services', 'Services', active == LandingTab.services, null),
      ('trust', 'Trust & safety', active == LandingTab.trust, null),
    ];
    return Container(
      color: _darkMenu,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (id, label, current, items) in groups) ...[
            Semantics(
              button: true,
              expanded: items == null ? null : _open == id,
              child: InkWell(
                onTap: items == null
                    ? () => widget.onNavigate(switch (id) {
                        'about' => LandingTab.who,
                        'services' => LandingTab.services,
                        _ => LandingTab.trust,
                      })
                    : () => setState(() => _open = _open == id ? null : id),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        label.toUpperCase(),
                        style: _text(
                          14,
                          _open == id || current ? _accent : GawaGoColors.cream,
                          weight: FontWeight.w700,
                          letterSpacing: 0.84,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (items != null && _open == id)
              Container(
                color: const Color(0x0AFFFFFF),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: items,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _MenuLink extends StatelessWidget {
  const _MenuLink(this.label, this.onTap);

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
          child: Text(
            label.toUpperCase(),
            style: _text(
              14,
              GawaGoColors.cream,
              weight: FontWeight.w600,
              letterSpacing: 0.56,
            ),
          ),
        ),
      ),
    );
  }
}

/// The About Us and How it works screens: a dark title band, then one white
/// card for the section the menu picked (the website's `AboutView`).
class LandingAboutPage extends StatelessWidget {
  const LandingAboutPage({
    super.key,
    required this.tab,
    required this.onNavigate,
    required this.onHome,
    required this.onPostJob,
    required this.onFindWork,
  });

  final LandingTab tab;
  final ValueChanged<LandingTab> onNavigate;
  final VoidCallback onHome;
  final VoidCallback onPostJob;
  final VoidCallback onFindWork;

  @override
  Widget build(BuildContext context) {
    final how = isHowTab(tab);
    return Container(
      color: _page,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: _ink,
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  button: true,
                  child: InkWell(
                    onTap: onHome,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        '← Back to home',
                        style: _text(15, _accent, weight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Semantics(
                  header: true,
                  child: Text(
                    how ? 'How it works' : 'About GawaGo',
                    style: _text(
                      36,
                      GawaGoColors.cream,
                      weight: FontWeight.w700,
                      height: 1.15,
                      letterSpacing: -1.08,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  how
                      ? 'Pick a side to see the steps, from the first click to '
                            'a fair review.'
                      : 'Trusted help for households and fair work for '
                            'workers, in Tayabas City.',
                  style: _text(17, const Color(0xFFD6DCCB), height: 1.6),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 28, 16, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (how) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _SideSwitch(tab: tab, onNavigate: onNavigate),
                  ),
                  const SizedBox(height: 20),
                ],
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 24, 18, 24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: _line),
                  ),
                  child: _section(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _section() {
    switch (tab) {
      case LandingTab.trust:
        return const _TrustSection();
      case LandingTab.services:
        return const _ServicesSection();
      case LandingTab.households:
        return _AudienceSection(
          copy: householdAudience,
          onCta: onPostJob,
          onOther: () => onNavigate(LandingTab.workers),
        );
      case LandingTab.workers:
        return _AudienceSection(
          copy: workerAudience,
          onCta: onFindWork,
          onOther: () => onNavigate(LandingTab.households),
        );
      case LandingTab.who:
        return _WhoSection(onTrust: () => onNavigate(LandingTab.trust));
    }
  }
}

class _SideSwitch extends StatelessWidget {
  const _SideSwitch({required this.tab, required this.onNavigate});

  final LandingTab tab;
  final ValueChanged<LandingTab> onNavigate;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Choose a side',
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: _line),
        ),
        child: Row(
          children: [
            for (final (label, side) in [
              ('For households', LandingTab.households),
              ('For workers', LandingTab.workers),
            ])
              Expanded(
                child: Semantics(
                  button: true,
                  selected: tab == side,
                  child: Material(
                    color: tab == side ? _ink : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => onNavigate(side),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: _text(
                            15,
                            tab == side ? Colors.white : _ink,
                            weight: FontWeight.w700,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.text, {this.color = _eyebrow});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: _text(12, color, weight: FontWeight.w700, letterSpacing: 1.44),
      ),
    );
  }
}

Widget _h2(String text, {double size = 28}) => Semantics(
  header: true,
  child: Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Text(
      text,
      style: _text(
        size,
        _ink,
        weight: FontWeight.w700,
        height: 1.15,
        letterSpacing: -0.56,
      ),
    ),
  ),
);

class _WhoSection extends StatelessWidget {
  const _WhoSection({required this.onTrust});

  final VoidCallback onTrust;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _h2('Who we are'),
        Text(
          'GawaGo is a hiring platform for Tayabas City. A household posts a '
          'job, GawaGo suggests nearby workers whose skills fit, the '
          'household chooses who to hire, and both sides review each other '
          'when the work is done. If something goes wrong, either side can '
          'file a complaint that only administrators read.',
          style: _text(16, _lead, height: 1.7),
        ),
        const SizedBox(height: 24),
        for (final (title, text) in [
          ('Mission', landingMission),
          ('Vision', landingVision),
        ]) ...[
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: _page,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Eyebrow(title),
                Text(text, style: _text(16, _ink, height: 1.6)),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _page,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Center(child: TayabasOutline()),
              ),
              const SizedBox(height: 20),
              const _Eyebrow('Where we serve'),
              Text(
                'Tayabas City, Quezon',
                style: _text(24, _ink, weight: FontWeight.w700, height: 1.2),
              ),
              const SizedBox(height: 10),
              Text(
                'GawaGo works only inside Tayabas City. Every worker and every '
                'job site is pinned inside this boundary, across all 66 '
                'barangays.',
                style: _text(16, _lead, height: 1.6),
              ),
              const SizedBox(height: 10),
              Text(
                'Map data © OpenStreetMap contributors',
                style: _text(13, _body),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: onTrust,
            style: OutlinedButton.styleFrom(
              foregroundColor: _ink,
              backgroundColor: Colors.white,
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 22),
              side: const BorderSide(color: _ink, width: 1.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              textStyle: const TextStyle(
                fontFamily: GawaGoColors.fontBody,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('Why you can trust GawaGo'),
          ),
        ),
      ],
    );
  }
}

class _TrustSection extends StatelessWidget {
  const _TrustSection();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _h2('Trust & safety'),
        Text(
          'Every rule below is built into the app, not left to chance. The '
          'household always makes the final choice.',
          style: _text(16, _lead, height: 1.7),
        ),
        const SizedBox(height: 20),
        for (final point in landingTrustPoints) ...[
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: _page,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _IconBox(point.icon, size: 44),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        point.title,
                        style: _text(18, _ink, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text(point.text, style: _text(15, _body, height: 1.55)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}

class _ServicesSection extends StatelessWidget {
  const _ServicesSection();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _h2('Services'),
        Text(
          'Workers pick up to three of these skills. A household posts a job '
          'for one of them and sees the workers who fit it first.',
          style: _text(16, _lead, height: 1.7),
        ),
        for (final (title, items) in landingServiceGroups) ...[
          const SizedBox(height: 24),
          Semantics(header: true, child: _Eyebrow(title)),
          for (final service in items) ...[
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              decoration: BoxDecoration(
                color: _page,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    service,
                    style: _text(17, _ink, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    landingServiceInfo[service] ?? '',
                    style: _text(15, _body),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ],
    );
  }
}

/// For households / For workers: a numbered checklist, then the dark card
/// with the search-radius picture.
class _AudienceSection extends StatelessWidget {
  const _AudienceSection({
    required this.copy,
    required this.onCta,
    required this.onOther,
  });

  final LandingAudience copy;
  final VoidCallback onCta;
  final VoidCallback onOther;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Eyebrow(copy.eyebrow),
        _h2(copy.headline, size: 30),
        Text(copy.lead, style: _text(17, _lead, height: 1.6)),
        const SizedBox(height: 14),
        Container(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: _line)),
          ),
          child: Column(
            children: [
              for (final (index, (title, text)) in copy.rows.indexed)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: _line)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: _accent,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${index + 1}',
                            style: _text(
                              16,
                              _ink,
                              weight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Semantics(
                          label: 'Step ${index + 1}',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: _text(
                                  18,
                                  _ink,
                                  weight: FontWeight.w700,
                                  height: 1.3,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(text, style: _text(15, _body)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: onCta,
            style: FilledButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: GawaGoColors.onPrimary,
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 28),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: const TextStyle(
                fontFamily: GawaGoColors.fontBody,
                fontSize: 16,
                height: 1.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(copy.cta),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            button: true,
            child: InkWell(
              onTap: onOther,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  copy.otherLabel,
                  style: _text(
                    16,
                    _iconInk,
                    weight: FontWeight.w700,
                  ).copyWith(decoration: TextDecoration.underline),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: _ink,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Eyebrow(copy.mapEyebrow, color: _accent),
              Text(copy.mapText, style: _text(16, const Color(0xFFD6DCCB))),
              const SizedBox(height: 12),
              Center(
                child: TayabasOutline(
                  dark: true,
                  label: copy.mapLabel,
                  maxWidth: 420,
                  picture: RadiusPicture(
                    letter: copy.pin,
                    squareDots: copy.squareDots,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(copy.legend, style: _text(14, const Color(0xFFD6DCCB))),
              const SizedBox(height: 14),
              Semantics(
                container: true,
                label: 'Search radius choices',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final chip in landingRadiusChips)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: chip == '5 km' ? _accent : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: chip == '5 km'
                                ? _accent
                                : const Color(0x59FFFFFF),
                          ),
                        ),
                        child: Text(
                          chip,
                          style: _text(
                            15,
                            chip == '5 km'
                                ? const Color(0xFF1A2A1E)
                                : Colors.white,
                            weight: FontWeight.w700,
                            height: 1.3,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
