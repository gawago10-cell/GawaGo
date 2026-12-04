part of 'worker_home_screen.dart';

// A worker's My Profile, laid out as the website's worker profile page at
// phone width (AppViews.jsx "worker-profile", WorkerLocationPicker.jsx,
// WorkerSkillsDialog.jsx, PortfolioSections.jsx; main.css .profile-card,
// .worker-location-picker and .pf-*). Measured at 360 px on 2026-12-03.

/// Body text with the web's line box: the leading split evenly above and
/// below the way CSS does it.
TextStyle _wpText(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = GawaGoColors.ink,
  String family = GawaGoColors.fontBody,
  double height = 1.5,
  double letterSpacing = 0,
}) => TextStyle(
  fontFamily: family,
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height,
  leadingDistribution: TextLeadingDistribution.even,
  letterSpacing: letterSpacing,
);

/// Bootstrap's invalid-feedback red, under a field.
const _wpErrorInk = Color(0xFFDC3545);

/// The theme's red border and ring on a field that failed its check.
const _wpInvalidLine = Color(0xFFC44747);
const _wpInvalidRing = Color(0x38C44747);

/// The leaf ring around a focused field.
const _wpFocusRing = Color(0x409EBF5E);

/// The picker's note about a moved barangay or a coarse GPS fix.
const _wpWarnInk = Color(0xFF7A5200);

/// Bootstrap's modal lines (--bs-border-color).
const _wpModalLine = Color(0xFFDEE2E6);

/// Bootstrap's btn-secondary grey.
const _wpSecondaryGrey = Color(0xFF6C757D);

/// --gg-danger-ink: the outline-danger buttons and a certificate's reason.
const _wpDangerInk = GawaGoColors.danger;

/// The web's card shadow, 0 8px 20px rgba(31, 42, 25, 0.08).
const _wpCardShadow = [
  BoxShadow(color: GawaGoColors.line, blurRadius: 16.5, offset: Offset(0, 8)),
];

/// Asked before saving without a pin (registrationValidation.js).
const _wpPinRequiredMessage =
    'Pin where you live on the map, or use your current location. '
    'Households see your distance from this point.';

const _wpServiceRateMessage = 'Give an hourly or a daily rate above PHP 0.';

enum _WpTone { filled, outline, outlineDanger, secondary }

/// A web Bootstrap button. [small] is btn-sm (31 px, 14 px text); the rest
/// are 38 px with 16 px text. The colours hold when disabled:
/// [_wpButtonWidget] fades the whole button, as CSS opacity does.
ButtonStyle _wpButton(_WpTone tone, {bool small = false}) {
  final (Color background, Color foreground, Color line) = switch (tone) {
    _WpTone.filled => (
      GawaGoColors.primary,
      GawaGoColors.onPrimary,
      GawaGoColors.primary,
    ),
    _WpTone.outline => (
      Colors.transparent,
      GawaGoColors.ink,
      GawaGoColors.lineStrong,
    ),
    _WpTone.outlineDanger => (
      Colors.transparent,
      _wpDangerInk,
      const Color(0x66B5573E),
    ),
    _WpTone.secondary => (_wpSecondaryGrey, Colors.white, _wpSecondaryGrey),
  };
  return ButtonStyle(
    backgroundColor: WidgetStatePropertyAll(background),
    foregroundColor: WidgetStatePropertyAll(foreground),
    overlayColor: WidgetStatePropertyAll(foreground.withValues(alpha: 0.08)),
    side: WidgetStatePropertyAll(BorderSide(color: line)),
    padding: WidgetStatePropertyAll(
      small
          ? const EdgeInsets.symmetric(horizontal: 9, vertical: 4)
          : const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
    ),
    minimumSize: WidgetStatePropertyAll(Size(0, small ? 31 : 38)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.standard,
    elevation: const WidgetStatePropertyAll(0),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tone == _WpTone.secondary ? 6 : 10),
      ),
    ),
    textStyle: WidgetStatePropertyAll(
      _wpText(
        small ? 14 : 16,
        weight: tone == _WpTone.secondary ? FontWeight.w400 : FontWeight.w700,
      ),
    ),
  );
}

/// A [_wpButton]. Without [onPressed] it shows at [disabledOpacity]:
/// Bootstrap's 65%, or the 50% the web gives buttons in a locked form.
/// [semanticsLabel] names it for screen readers ("Edit Housekeeping NC II"
/// rather than a bare "Edit") and leaves its tap action in place.
Widget _wpButtonWidget(
  String label, {
  required _WpTone tone,
  required VoidCallback? onPressed,
  bool small = false,
  double disabledOpacity = 0.65,
  String? semanticsLabel,
  Key? key,
}) {
  final style = _wpButton(tone, small: small);
  final text = Text(label, semanticsLabel: semanticsLabel);
  return Opacity(
    opacity: onPressed == null ? disabledOpacity : 1,
    child: tone == _WpTone.filled || tone == _WpTone.secondary
        ? FilledButton(
            key: key,
            onPressed: onPressed,
            style: style,
            child: text,
          )
        : OutlinedButton(
            key: key,
            onPressed: onPressed,
            style: style,
            child: text,
          ),
  );
}

// ---- Location, read and written the way the web does ----

final _wpNotAStreet = RegExp(
  r'^(tayabas|tayabas city|quezon|qz|philippines|poblacion)$',
  caseSensitive: false,
);

/// The Tayabas barangay [value] names, spelled as the list spells it.
String? _wpKnownBarangay(String value) {
  final name = value
      .trim()
      .replaceFirst(RegExp(r'^barangay\s+', caseSensitive: false), '')
      .toLowerCase();
  return gawagoBarangays
      .where((barangay) => barangay.toLowerCase() == name)
      .firstOrNull;
}

/// A saved label's barangay and street (the web's parseProfileLocation):
/// "Anos, Tayabas City coordinates 13.98337, 121.56527" is Anos and the
/// coordinates line. The barangay used to be left in the street box, so
/// saving a typed street dropped it.
({String? barangay, String street}) _wpParseLocation(String label) {
  final parts = label
      .split(',')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
  final cityParts = RegExp(
    r'^(tayabas|tayabas city|quezon|qz|philippines)$',
    caseSensitive: false,
  );
  for (var i = 0; i < parts.length; i++) {
    final barangay = _wpKnownBarangay(parts[i]);
    if (barangay != null) {
      return (
        barangay: barangay,
        street: [
          for (var j = 0; j < parts.length; j++)
            if (j != i && !cityParts.hasMatch(parts[j])) parts[j],
        ].join(', '),
      );
    }
  }
  return (
    barangay: null,
    street: parts.where((part) => !_wpNotAStreet.hasMatch(part)).join(', '),
  );
}

/// Street text the form wrote itself, which a new pin may replace; anything
/// else was typed by the worker and is kept (isAutoFilledStreetAddress).
bool _wpIsAutoFilledStreet(String text) {
  final value = text.trim();
  return value.isEmpty ||
      RegExp(
        r'^(barangay\s+)?(tayabas|tayabas city|quezon|qz|philippines|poblacion)$',
        caseSensitive: false,
      ).hasMatch(value) ||
      RegExp(
        r'^barangay\s+.+,\s*tayabas city$',
        caseSensitive: false,
      ).hasMatch(value) ||
      RegExp(
        r'^tayabas city coordinates\s',
        caseSensitive: false,
      ).hasMatch(value);
}

/// A number as JavaScript prints it: 121.0 is "121".
String _wpJsNumber(double value) {
  final text = value.toString();
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

double _wpRound(double value, int digits) =>
    double.parse(value.toStringAsFixed(digits));

/// The street the web writes for a pin with no typed street.
String _wpCoordinateStreet(LatLng point) =>
    'Tayabas City coordinates ${_wpJsNumber(_wpRound(point.latitude, 5))}, '
    '${_wpJsNumber(_wpRound(point.longitude, 5))}';

/// The barangay whose centre is nearest [point].
String? _wpNearestBarangay(LatLng point) {
  const distance = Distance();
  String? nearest;
  var best = double.infinity;
  for (final barangay in gawagoBarangays) {
    final center = barangayCenter(barangay);
    if (center == null) continue;
    final meters = distance.as(LengthUnit.Meter, point, center);
    if (meters < best) {
      best = meters;
      nearest = barangay;
    }
  }
  return nearest;
}

/// A rate as the form shows it: the saved "100.00", or blank when unset.
String _wpRateText(double? rate) => rate == null ? '' : rate.toStringAsFixed(2);

/// formatWorkerRate: "PHP 100.00", or "Not disclosed" for none.
String _wpRateLabel(String text) {
  final value = double.tryParse(text.trim());
  if (value == null || value <= 0) return 'Not disclosed';
  return 'PHP ${value.toStringAsFixed(2)}';
}

String _wpFileName(String path) => path.split(RegExp(r'[/\\]')).last;

/// A picked file's preview: a blob URL in the browser build, a file on a
/// phone.
Widget _wpLocalImage(String path, {BoxFit fit = BoxFit.cover}) =>
    kIsWeb ? Image.network(path, fit: fit) : Image.file(File(path), fit: fit);

class _WorkerProfile extends StatefulWidget {
  const _WorkerProfile({
    required this.repository,
    required this.onSaved,
    this.onSkillsChanged,
  });

  final WorkerRepository repository;

  /// The profile was saved: the home screen rebuilds this page from the
  /// server.
  final VoidCallback onSaved;

  /// The skill list changed. Matching reads it, so the pages built from it
  /// need a refresh -- without remounting this page.
  final VoidCallback? onSkillsChanged;

  @override
  State<_WorkerProfile> createState() => _WorkerProfileState();
}

class _WorkerProfileState extends State<_WorkerProfile> {
  late Future<WorkerProfile> _future = widget.repository.getProfile();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<WorkerProfile>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(
            error: snapshot.error,
            onRetry: () {
              setState(() {
                _future = widget.repository.getProfile();
              });
            },
          );
        }
        if (!snapshot.hasData) return const AppLoadingState();
        return _WorkerProfileForm(
          profile: snapshot.data!,
          repository: widget.repository,
          onSaved: widget.onSaved,
          onSkillsChanged: widget.onSkillsChanged,
        );
      },
    );
  }
}

class _WorkerProfileForm extends StatefulWidget {
  const _WorkerProfileForm({
    required this.profile,
    required this.repository,
    required this.onSaved,
    this.onSkillsChanged,
  });

  final WorkerProfile profile;
  final WorkerRepository repository;
  final VoidCallback onSaved;
  final VoidCallback? onSkillsChanged;

  @override
  State<_WorkerProfileForm> createState() => _WorkerProfileFormState();
}

class _WorkerProfileFormState extends State<_WorkerProfileForm> {
  late final _saved = _wpParseLocation(widget.profile.locationLabel);
  late final _first = TextEditingController(text: widget.profile.firstName);
  late final _last = TextEditingController(text: widget.profile.lastName);
  late final _email = TextEditingController(text: widget.profile.email);

  /// Asked only when the email changes: the backend wants the password then.
  final _emailPassword = TextEditingController();

  /// The ten digits after +63, as at sign-up; the box shows the +63 itself.
  late final _phone = TextEditingController(
    text: sanitizePhilippinesPhone(widget.profile.phone),
  );
  late final _street = TextEditingController(text: _saved.street);
  late String? _barangay = _saved.barangay;
  late final _bio = TextEditingController(text: widget.profile.bio);
  late final _hourly = TextEditingController(
    text: _wpRateText(widget.profile.hourlyRate),
  );
  late final _daily = TextEditingController(
    text: _wpRateText(widget.profile.dailyRate),
  );
  String? _photoPath;

  late LatLng? _pin = _savedPin;
  LatLng? get _savedPin =>
      widget.profile.latitude == null || widget.profile.longitude == null
      ? null
      : LatLng(widget.profile.latitude!, widget.profile.longitude!);

  /// The saved pin prints as the server stores it ("13.9833700"); a new one
  /// as the web prints a number.
  bool _pinFromServer = true;

  /// Why the barangay changed, or that the GPS fix is coarse (the web's
  /// locationWarning).
  String _pinNote = '';

  /// What stopped "Use My Current Location" (the web's warning).
  String _pinProblem = '';
  bool _manualMode = false;
  bool _locating = false;
  final MapController _map = MapController();

  /// The page reads first and edits on request: the fields stay visible but
  /// locked until "Edit Profile" is pressed.
  bool _editing = false;
  bool _saving = false;
  int _tab = 0;

  /// Problems shown under each field, from the checks below or the server.
  Map<String, String> _fieldErrors = {};
  final Map<String, GlobalKey> _fieldKeys = {
    for (final field in const [
      'photo',
      'first',
      'last',
      'email',
      'phone',
      'emailPassword',
      'barangay',
      'bio',
      'location',
      'hourly',
      'daily',
    ])
      field: GlobalKey(),
  };

  // Skills, certificates and work samples save one at a time, so their
  // editing switch is separate from the profile form's.
  bool _portfolioEditing = false;
  late List<String> _skills = [...widget.profile.skills];
  late Future<WorkerPortfolio> _portfolio = widget.repository.getPortfolio();

  // An admin can approve or reject a certificate while this page sits in the
  // tab stack, so the certificate list is quietly re-read now and then and
  // swapped in only when a status (or the list itself) changed.
  Timer? _certificateTimer;
  String? _certificateSignature;
  late final Future<List<WorkerJob>> _history = widget.repository
      .getEmploymentHistory(widget.profile.userId);

  bool get _emailChanged =>
      _email.text.trim().toLowerCase() !=
      widget.profile.email.trim().toLowerCase();

  static String _signatureOf(WorkerPortfolio portfolio) => portfolio
      .certifications
      .map((c) => '${c.id}:${c.verificationStatus}:${c.isVerified}')
      .join('|');

  @override
  void initState() {
    super.initState();
    _portfolio
        .then((portfolio) => _certificateSignature ??= _signatureOf(portfolio))
        .ignore();
    _certificateTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _syncCertificates(),
    );
  }

  Future<void> _syncCertificates() async {
    try {
      final fresh = await widget.repository.getPortfolio();
      if (!mounted) return;
      final signature = _signatureOf(fresh);
      if (signature == _certificateSignature) return;
      setState(() {
        _certificateSignature = signature;
        _portfolio = Future.value(fresh);
      });
    } catch (_) {
      // The next pass tries again.
    }
  }

  @override
  void dispose() {
    _certificateTimer?.cancel();
    for (final controller in [
      _first,
      _last,
      _email,
      _emailPassword,
      _phone,
      _street,
      _bio,
      _hourly,
      _daily,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  void _changed(String field) {
    setState(() => _fieldErrors = {..._fieldErrors}..remove(field));
  }

  /// Shows [errors] and brings the first one on screen: the button is at the
  /// bottom and the field may be far above it.
  void _showFieldErrors(Map<String, String> errors) {
    setState(() => _fieldErrors = errors);
    final first = _fieldKeys.entries
        .where((entry) => errors.containsKey(entry.key))
        .map((entry) => entry.value.currentContext)
        .whereType<BuildContext>()
        .firstOrNull;
    if (first == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (first.mounted) {
        Scrollable.ensureVisible(
          first,
          duration: const Duration(milliseconds: 300),
          alignment: 0.2,
        );
      }
    });
  }

  // ---- Profile tab ----

  Future<void> _pickPhoto() async {
    const group = XTypeGroup(
      label: 'Profile photo',
      extensions: ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'],
    );
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file != null && mounted) {
      setState(() {
        _photoPath = file.path;
        _fieldErrors = {..._fieldErrors}..remove('photo');
      });
    }
  }

  /// Back out of editing: the saved details come back.
  void _cancelEditing() {
    final profile = widget.profile;
    setState(() {
      _first.text = profile.firstName;
      _last.text = profile.lastName;
      _email.text = profile.email;
      _emailPassword.clear();
      _phone.text = sanitizePhilippinesPhone(profile.phone);
      _street.text = _saved.street;
      _barangay = _saved.barangay;
      _bio.text = profile.bio;
      _hourly.text = _wpRateText(profile.hourlyRate);
      _daily.text = _wpRateText(profile.dailyRate);
      _photoPath = null;
      _pin = _savedPin;
      _pinFromServer = true;
      _pinNote = '';
      _pinProblem = '';
      _manualMode = false;
      _fieldErrors = {};
      _editing = false;
    });
    final pin = _pin;
    if (pin != null) _moveMap(pin, 15);
  }

  void _moveMap(LatLng target, double zoom) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _map.move(target, zoom);
      } catch (_) {
        // The map isn't laid out yet; it opens on the pin anyway.
      }
    });
  }

  /// A new barangay needs a new pin, as on the web; naming the barangay of
  /// a profile that had none keeps its pin.
  void _changeBarangay(String? value) {
    if (value == null) return;
    final previous = _barangay;
    setState(() {
      _barangay = value;
      _fieldErrors = {..._fieldErrors}..remove('barangay');
      if (previous != null && previous != value) {
        _pin = null;
        _pinNote = '';
      }
    });
    if (_pin == null) {
      final center = barangayCenter(value);
      if (center != null) _moveMap(center, 14);
    }
  }

  /// A spot the worker chose: a tap on the map or their device's fix. The
  /// point is kept exactly; the barangay follows it, with a note when that
  /// changes what was picked, and a street the form wrote itself is
  /// replaced by the pin's coordinates.
  void _placePin(LatLng point, {double? accuracy}) {
    final previous = _barangay;
    final pinBarangay = _wpNearestBarangay(point);
    final notes = [
      if (pinBarangay != null && previous != null && pinBarangay != previous)
        'The pin is in $pinBarangay, so your barangay was changed from '
            '$previous.',
      if (accuracy != null && accuracy > 150)
        "Your device's location is only accurate to about "
            "${accuracy.round()} m. Check the pin, and use Pin on Map "
            "Manually if it's off.",
    ];
    final pin = LatLng(
      _wpRound(point.latitude, 7),
      _wpRound(point.longitude, 7),
    );
    setState(() {
      _pin = pin;
      _pinFromServer = false;
      _barangay = pinBarangay ?? previous;
      if (_wpIsAutoFilledStreet(_street.text)) {
        _street.text = _wpCoordinateStreet(pin);
      }
      _pinNote = notes.join(' ');
      _pinProblem = '';
      _fieldErrors = {..._fieldErrors}
        ..remove('location')
        ..remove('barangay');
    });
    _moveMap(pin, 15);
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _pinProblem = '';
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const _WpLocationProblem(
          "Your phone's location is turned off. Turn it on, or pin the spot "
          'on the map instead.',
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw const _WpLocationProblem(
          'Location access is blocked for GawaGo. Allow it in your phone '
          'settings, or pin the spot on the map instead.',
        );
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!mounted) return;
      _placePin(
        LatLng(position.latitude, position.longitude),
        accuracy: position.accuracy,
      );
    } on _WpLocationProblem catch (problem) {
      if (mounted) setState(() => _pinProblem = problem.message);
    } on TimeoutException {
      if (mounted) {
        setState(
          () => _pinProblem =
              'Finding your location took too long. Try again, or pin the '
              'spot on the map instead.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _pinProblem =
              "Your device couldn't work out where it is. Pin the spot on "
              'the map instead.',
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final errors = <String, String>{};
    if (_first.text.trim().isEmpty) errors['first'] = 'Enter your first name.';
    if (_last.text.trim().isEmpty) errors['last'] = 'Enter your last name.';
    if (!isValidEmailAddress(_email.text)) {
      errors['email'] =
          'Enter a complete email address, e.g. juan@example.com.';
    }
    if (_emailChanged && _emailPassword.text.isEmpty) {
      errors['emailPassword'] =
          'Enter your current password to change your email.';
    }
    if (!isValidMobileNumber(_phone.text)) errors['phone'] = phoneFormatMessage;
    if (_barangay == null) {
      errors['barangay'] = 'Choose your barangay from the list.';
    }
    if (_pin == null) errors['location'] = _wpPinRequiredMessage;
    final hourlyError = rateProblem(_hourly.text, max: maxHourlyRate);
    final dailyError = rateProblem(_daily.text, max: maxDailyRate);
    if (hourlyError != null) errors['hourly'] = hourlyError;
    if (dailyError != null) errors['daily'] = dailyError;
    if (hourlyError == null &&
        dailyError == null &&
        (double.tryParse(_hourly.text.trim()) ?? 0) <= 0 &&
        (double.tryParse(_daily.text.trim()) ?? 0) <= 0) {
      errors['daily'] = _wpServiceRateMessage;
    }
    if (errors.isNotEmpty) {
      _showFieldErrors(errors);
      return;
    }
    setState(() {
      _fieldErrors = {};
      _saving = true;
    });
    try {
      // Only what this form shows: the skills, years and availability the
      // web resends unchanged are kept by the backend as they are.
      await widget.repository.updateProfile({
        'first_name': _first.text.trim(),
        'last_name': _last.text.trim(),
        'email': _email.text.trim(),
        if (_emailChanged) 'current_password': _emailPassword.text,
        'phone': sanitizePhilippinesPhone(_phone.text),
        'bio': _bio.text.trim(),
        'hourly_rate': _hourly.text.trim(),
        'daily_rate': _daily.text.trim(),
        'location_label': [
          _barangay!,
          _street.text.trim(),
        ].where((part) => part.isNotEmpty).join(', '),
        'latitude': _coordinateForApi(_pin!.latitude),
        'longitude': _coordinateForApi(_pin!.longitude),
      }, profilePhotoPath: _photoPath);
      if (!mounted) return;
      setState(() {
        _emailPassword.clear();
        _editing = false;
      });
      _message('Worker profile updated.');
      widget.onSaved();
    } catch (error) {
      if (!mounted) return;
      final fieldErrors = error is ApiException
          ? serverFieldErrors(error.data, const {
              'first_name': 'first',
              'last_name': 'last',
              'email': 'email',
              'current_password': 'emailPassword',
              'phone': 'phone',
              'bio': 'bio',
              'hourly_rate': 'hourly',
              'daily_rate': 'daily',
              'service_rate': 'daily',
              'location': 'location',
              'location_label': 'location',
              'latitude': 'location',
              'longitude': 'location',
              'profile_photo': 'photo',
            })
          : const <String, String>{};
      if (fieldErrors.isNotEmpty) {
        _showFieldErrors(fieldErrors);
      } else {
        _message(friendlyApiError(error));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  ImageProvider? get _photo {
    final local = _photoPath;
    if (local != null) {
      return kIsWeb ? NetworkImage(local) : FileImage(File(local));
    }
    final url = widget.profile.profilePhotoUrl;
    return url.isEmpty ? null : NetworkImage(url);
  }

  Future<void> _openPhoto(ImageProvider photo) {
    return showDialog<void>(
      context: context,
      barrierColor: const Color(0xD9000000),
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            _wpButtonWidget(
              'Close',
              tone: _WpTone.secondary,
              onPressed: () => Navigator.pop(dialogContext),
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image(
                image: photo,
                fit: BoxFit.contain,
                semanticLabel: 'Worker profile enlarged',
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 104),
      children: [
        ProfileTabs(
          labels: const ['Profile', 'Skills & Portfolio', 'Password'],
          selected: _tab,
          onChanged: (index) => setState(() => _tab = index),
        ),
        const SizedBox(height: 16),
        if (_tab == 0) ..._profileTab(),
        if (_tab == 1) ..._portfolioTab(),
        if (_tab == 2)
          const _WpCard(
            title: 'Change Password',
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: ChangePasswordForm(),
            ),
          ),
      ],
    );
  }

  List<Widget> _profileTab() {
    final profile = widget.profile;
    final first = _first.text.trim();
    final name = [
      first,
      _last.text.trim(),
    ].where((part) => part.isNotEmpty).join(' ');
    final phone = sanitizePhilippinesPhone(_phone.text);
    final email = _email.text.trim();
    final photo = _photo;
    final verification = profile.verificationLabel.isEmpty
        ? 'Not submitted'
        : profile.verificationLabel;
    final locked = !_editing;
    return [
      _WpProfileCard(
        title: 'My Profile',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  _WpAvatar(
                    letter: first.isEmpty
                        ? 'W'
                        : first.characters.first.toUpperCase(),
                    photo: photo,
                    onOpen: photo == null ? null : () => _openPhoto(photo),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    name.isEmpty ? profile.username : name,
                    textAlign: TextAlign.center,
                    style: _wpText(
                      20,
                      family: GawaGoColors.fontHeading,
                      weight: FontWeight.w500,
                      height: 1.2,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '@${profile.username.isEmpty ? 'worker' : profile.username}',
                    textAlign: TextAlign.center,
                    style: _wpText(16, color: GawaGoColors.inkMuted),
                  ),
                  const SizedBox(height: 8),
                  const _WpBadge(label: 'Worker'),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _WpFact(label: 'Barangay', value: _barangay ?? ''),
                  _WpFact(
                    label: 'Phone',
                    value: phone.isEmpty ? '' : '+63 $phone',
                  ),
                  _WpFact(label: 'Email', value: email, bottom: 8),
                  Container(
                    height: 1,
                    margin: const EdgeInsets.only(bottom: 8),
                    color: GawaGoColors.ink.withValues(alpha: 0.25),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    // Inline on the web: the badge drops to the next line
                    // rather than overflow at large text sizes.
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Verification:',
                          style: _wpText(14, weight: FontWeight.w700),
                        ),
                        _WpBadge(
                          label: verification,
                          fontSize: 10.5,
                          tone: switch (verification) {
                            'Verified' => _WpBadgeTone.leaf,
                            'Rejected' => _WpBadgeTone.red,
                            _ => _WpBadgeTone.gold,
                          },
                        ),
                      ],
                    ),
                  ),
                  _WpFact(label: 'Rating', value: profile.displayRating),
                  _WpFact(
                    label: 'Jobs Done',
                    value: '${profile.completedJobs}',
                  ),
                  _WpFact(
                    label: 'Hourly Rate',
                    value: _wpRateLabel(_hourly.text),
                  ),
                  _WpFact(
                    label: 'Daily Rate',
                    value: _wpRateLabel(_daily.text),
                    bottom: 8,
                  ),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: _skills.isEmpty
                        ? const [
                            _WpBadge(
                              label: 'No skills selected yet',
                              tone: _WpBadgeTone.muted,
                            ),
                          ]
                        : [for (final skill in _skills) _WpBadge(label: skill)],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _WpProfileCard(
        title: 'Edit Profile Information',
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _WpHeading('Profile Photo'),
              const SizedBox(height: 8),
              KeyedSubtree(
                key: _fieldKeys['photo'],
                child: _WpFileBox(
                  key: const ValueKey('worker-profile-photo'),
                  label: 'Profile Photo',
                  filename: _photoPath == null
                      ? 'No file chosen'
                      : _wpFileName(_photoPath!),
                  locked: locked,
                  onChoose: _pickPhoto,
                ),
              ),
              _WpHelp(
                _fieldErrors['photo'] ??
                    'Accepted: JPG, PNG. Clear face photo recommended.',
                error: _fieldErrors['photo'] != null,
              ),
              const SizedBox(height: 16),
              const _WpHeading('Personal Information'),
              const SizedBox(height: 8),
              ..._spaced([
                _WpField(
                  key: _fieldKeys['first'],
                  label: 'First Name',
                  error: _fieldErrors['first'],
                  child: _WpInput(
                    controller: _first,
                    locked: locked,
                    invalid: _fieldErrors['first'] != null,
                    onChanged: (_) => _changed('first'),
                  ),
                ),
                _WpField(
                  key: _fieldKeys['last'],
                  label: 'Last Name',
                  error: _fieldErrors['last'],
                  child: _WpInput(
                    controller: _last,
                    locked: locked,
                    invalid: _fieldErrors['last'] != null,
                    onChanged: (_) => _changed('last'),
                  ),
                ),
                _WpField(
                  key: _fieldKeys['email'],
                  label: 'Email',
                  error: _fieldErrors['email'],
                  child: _WpInput(
                    controller: _email,
                    locked: locked,
                    keyboardType: TextInputType.emailAddress,
                    invalid: _fieldErrors['email'] != null,
                    onChanged: (_) => _changed('email'),
                  ),
                ),
                _WpField(
                  key: _fieldKeys['phone'],
                  label: 'Phone Number',
                  error: _fieldErrors['phone'],
                  child: Row(
                    children: [
                      _WpBox(width: 55, child: Text('+63', style: _wpText(16))),
                      Expanded(
                        child: Transform.translate(
                          // The input group's boxes share their middle line.
                          offset: const Offset(-1, 0),
                          child: _WpInput(
                            controller: _phone,
                            locked: locked,
                            hint: '9XXXXXXXXX',
                            keyboardType: TextInputType.phone,
                            maxLength: 10,
                            invalid: _fieldErrors['phone'] != null,
                            onChanged: (_) => _changed('phone'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_editing && _emailChanged)
                  _WpField(
                    key: _fieldKeys['emailPassword'],
                    label: 'Current password',
                    error: _fieldErrors['emailPassword'],
                    help: 'Needed to change your email.',
                    child: _WpInput(
                      controller: _emailPassword,
                      locked: false,
                      obscureText: true,
                      invalid: _fieldErrors['emailPassword'] != null,
                      onChanged: (_) => _changed('emailPassword'),
                    ),
                  ),
                _WpField(
                  key: _fieldKeys['barangay'],
                  label: 'Barangay',
                  error: _fieldErrors['barangay'],
                  child: _WpSelect<String>(
                    key: const ValueKey('worker-profile-barangay'),
                    value: _barangay,
                    hint: '---Select Barangay---',
                    items: [for (final item in gawagoBarangays) (item, item)],
                    locked: locked,
                    invalid: _fieldErrors['barangay'] != null,
                    onChanged: _changeBarangay,
                  ),
                ),
                _WpField(
                  label: 'Street / House No.',
                  child: _WpInput(
                    key: const ValueKey('worker-profile-street'),
                    controller: _street,
                    locked: locked,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                _WpField(
                  key: _fieldKeys['bio'],
                  label: 'Bio / About Me',
                  error: _fieldErrors['bio'],
                  help:
                      'Households read this on your profile before they '
                      'hire you.',
                  child: _WpInput(
                    controller: _bio,
                    locked: locked,
                    lines: 4,
                    hint: 'Tell households about your work and experience.',
                    invalid: _fieldErrors['bio'] != null,
                    onChanged: (_) => _changed('bio'),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              KeyedSubtree(
                key: _fieldKeys['location'],
                child: _locationPicker(locked),
              ),
              const SizedBox(height: 16),
              const _WpHeading('Service Rates'),
              const SizedBox(height: 8),
              Text(
                'Households see these before hiring. Give at least one; '
                "leave the other blank if you don't charge that way.",
                style: _wpText(14, color: GawaGoColors.inkMuted),
              ),
              const SizedBox(height: 8),
              ..._spaced([
                _WpField(
                  key: _fieldKeys['hourly'],
                  label: 'Hourly Rate (PHP)',
                  error: _fieldErrors['hourly'],
                  child: _WpInput(
                    key: const ValueKey('worker-profile-hourly'),
                    controller: _hourly,
                    locked: locked,
                    hint: 'Not disclosed',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    invalid: _fieldErrors['hourly'] != null,
                    onChanged: (_) => _changed('hourly'),
                  ),
                ),
                _WpField(
                  key: _fieldKeys['daily'],
                  label: 'Daily Rate (PHP)',
                  error: _fieldErrors['daily'],
                  child: _WpInput(
                    key: const ValueKey('worker-profile-daily'),
                    controller: _daily,
                    locked: locked,
                    hint: 'Not disclosed',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    invalid: _fieldErrors['daily'] != null,
                    onChanged: (_) => _changed('daily'),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              // A Wrap, so large text puts Save under Cancel instead of
              // running off the card.
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_editing)
                    _wpButtonWidget(
                      'Cancel',
                      tone: _WpTone.outline,
                      onPressed: _saving ? null : _cancelEditing,
                    ),
                  _wpButtonWidget(
                    _saving
                        ? 'Saving...'
                        : (_editing ? 'Save Changes' : 'Edit Profile'),
                    key: const ValueKey('worker-profile-submit'),
                    tone: _WpTone.filled,
                    onPressed: _saving
                        ? null
                        : _editing
                        ? _save
                        : () => setState(() => _editing = true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ];
  }

  /// The web's grid puts 8 px between fields (each label sits 3 px lower).
  List<Widget> _spaced(List<Widget> fields) => [
    for (var i = 0; i < fields.length; i++) ...[
      if (i > 0) const SizedBox(height: 8),
      fields[i],
    ],
  ];

  /// "Exact Worker Location": the map, "Use My Current Location" and "Pin on
  /// Map Manually", and a note on the pin. One finger scrolls the page; two
  /// move or zoom the map; with manual pinning on, a tap pins.
  Widget _locationPicker(bool locked) {
    final pin = _pin;
    final error = _fieldErrors['location'];
    final note = _pinProblem.isNotEmpty ? _pinProblem : _pinNote;
    String coordinate(double value) => _pinFromServer
        ? value.toStringAsFixed(7)
        : _wpJsNumber(_wpRound(value, 7));
    return Container(
      key: const ValueKey('worker-location-picker'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF8),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: error == null ? const Color(0xFFDED7CD) : _wpInvalidLine,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Text(
                pin == null
                    ? 'Exact Worker Location *'
                    : 'Exact Worker Location',
                // The web asks for 900; its font stops at 800, which is
                // what the browser draws.
                style: _wpText(
                  13,
                  weight: FontWeight.w800,
                  color: const Color(0xFF10251A),
                ),
              ),
              Text(
                pin == null ? 'Pin required' : 'Location pinned',
                style: _wpText(
                  12,
                  weight: FontWeight.w800,
                  color: GawaGoColors.leafText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            height: 220,
            decoration: BoxDecoration(
              color: GawaGoColors.input,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: GawaGoColors.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                interactionOptions: const InteractionOptions(
                  flags:
                      InteractiveFlag.pinchZoom |
                      InteractiveFlag.pinchMove |
                      InteractiveFlag.doubleTapZoom,
                ),
                initialCenter:
                    pin ??
                    barangayCenter(_barangay) ??
                    const LatLng(14.0253, 121.5929),
                initialZoom: pin != null
                    ? 15
                    : _barangay != null
                    ? 14
                    : 12,
                onTap: (_, point) {
                  if (!locked && _manualMode) _placePin(point);
                },
              ),
              children: [
                if (shouldLoadMapTiles) osmTileLayer(),
                if (pin != null)
                  MarkerLayer(
                    markers: [
                      // Leaflet's blue pin, its tip on the spot.
                      Marker(
                        point: pin,
                        width: 41,
                        height: 41,
                        alignment: Alignment.topCenter,
                        child: const Icon(
                          Icons.location_on,
                          color: Color(0xFF2A81CB),
                          size: 41,
                        ),
                      ),
                    ],
                  ),
                if (shouldLoadMapTiles) osmAttribution(),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _wpButtonWidget(
                _locating
                    ? 'Finding your location...'
                    : 'Use My Current Location',
                tone: _WpTone.filled,
                small: true,
                disabledOpacity: locked ? 0.5 : 0.65,
                onPressed: locked || _locating ? null : _locate,
              ),
              // The web keeps this button plain while manual mode is on; only
              // its label changes. Buttons in a locked form fade to 50%.
              _wpButtonWidget(
                _manualMode && !locked
                    ? 'Tap the Map to Pin'
                    : 'Pin on Map Manually',
                tone: _WpTone.outline,
                small: true,
                disabledOpacity: 0.5,
                onPressed: locked
                    ? null
                    : () => setState(() => _manualMode = !_manualMode),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            pin == null
                ? 'Use your current location or pin the map. Households see '
                      'your distance from this point.'
                : 'Pinned at ${coordinate(pin.latitude)}, '
                      '${coordinate(pin.longitude)}. Use Pin on Map Manually '
                      'to move it.',
            style: _wpText(12, color: GawaGoColors.inkMuted, height: 1.45),
          ),
          if (error != null) ...[
            const SizedBox(height: 10),
            Text(error, style: _wpText(14, color: _wpErrorInk)),
          ],
          if (note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(note, style: _wpText(12, color: _wpWarnInk, height: 1.45)),
          ],
        ],
      ),
    );
  }

  // ---- Skills & Portfolio tab ----

  // A block body: an arrow would hand setState the Future it assigns, which
  // Flutter rejects (debug builds assert).
  void _reloadPortfolio() {
    setState(() {
      _portfolio = widget.repository.getPortfolio();
    });
  }

  /// Saves the skill list on its own, as the web's Your Skills dialog and
  /// Remove do. Throws so a dialog can keep its draft open.
  Future<void> _saveSkills(List<String> skills) async {
    final profile = await widget.repository.saveSkills(skills);
    if (!mounted) return;
    setState(() {
      _skills = profile.skills.isEmpty ? [...skills] : [...profile.skills];
      _portfolio = widget.repository.getPortfolio();
    });
    widget.onSkillsChanged?.call();
  }

  Future<void> _openSkillsDialog() {
    return showDialog<void>(
      context: context,
      barrierColor: const Color(0x80000000),
      builder: (dialogContext) =>
          _WpSkillsDialog(savedSkills: _skills, onSave: _saveSkills),
    );
  }

  Future<void> _removeSkill(String skill) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Remove $skill?',
      // The server keeps the skill's level and ratings, and brings them back
      // if it is added again.
      message:
          'Matching stops using it. Its level and ratings come back if you '
          'add it again.',
      confirmLabel: 'Remove',
      danger: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await _saveSkills(_skills.where((item) => item != skill).toList());
    } catch (error) {
      if (mounted) _message(friendlyApiError(error));
    }
  }

  Future<void> _setProficiency(PortfolioSkill skill, String value) async {
    try {
      await widget.repository.updatePortfolioSkill(skill.id, value);
      if (mounted) _reloadPortfolio();
    } catch (error) {
      if (mounted) _message(friendlyApiError(error));
    }
  }

  Future<void> _openCertificateDialog([WorkerCertificate? existing]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x80000000),
      builder: (dialogContext) => _WpCertificateDialog(
        existing: existing,
        onSave: (draft) => existing == null
            ? widget.repository.addCertification(
                certificateName: draft.name,
                certificateType: draft.type,
                issuer: draft.issuer,
                issueDate: draft.issueDate,
                expiryDate: draft.expiryDate,
                filePath: draft.filePath,
              )
            : widget.repository.updateCertification(
                existing.id,
                certificateName: draft.name,
                certificateType: draft.type,
                issuer: draft.issuer,
                issueDate: draft.issueDate,
                expiryDate: draft.expiryDate,
                filePath: draft.filePath,
              ),
      ),
    );
    if (saved != true || !mounted) return;
    _reloadPortfolio();
    _message('Certification saved');
  }

  Future<void> _deleteCertificate(WorkerCertificate certificate) async {
    final name = certificate.certificateName.trim().isEmpty
        ? 'this certificate'
        : certificate.certificateName.trim();
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Delete "$name"?',
      message:
          'Households will no longer see it, and a verified certificate has '
          'to be sent for review again.',
      confirmLabel: 'Delete',
      danger: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await widget.repository.deleteCertification(certificate.id);
      if (!mounted) return;
      _reloadPortfolio();
      _message('Certification deleted');
    } catch (error) {
      if (mounted) _message(friendlyApiError(error));
    }
  }

  Future<void> _openSampleDialog([WorkSample? existing]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x80000000),
      builder: (dialogContext) => _WpWorkSampleDialog(
        existing: existing,
        onSave: (draft) => existing == null
            ? widget.repository.addWorkSample(
                title: draft.title,
                description: '',
                beforePath: draft.beforePath!,
                afterPath: draft.afterPath!,
              )
            : widget.repository.updateWorkSample(
                existing.id,
                title: draft.title,
                beforePath: draft.beforePath,
                afterPath: draft.afterPath,
              ),
      ),
    );
    if (saved != true || !mounted) return;
    _reloadPortfolio();
    _message('Work sample saved');
  }

  Future<void> _deleteSample(WorkSample sample) async {
    final title = sample.title.trim().isEmpty
        ? 'this work sample'
        : sample.title.trim();
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Delete "$title"?',
      message: 'Its photos are removed from your portfolio.',
      confirmLabel: 'Delete',
      danger: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await widget.repository.deleteWorkSample(sample.id);
      if (!mounted) return;
      _reloadPortfolio();
      _message('Work sample deleted');
    } catch (error) {
      if (mounted) _message(friendlyApiError(error));
    }
  }

  void _openGallery(WorkerPortfolio portfolio) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _WpPortfolioGallery(portfolio: portfolio),
      ),
    );
  }

  List<Widget> _portfolioTab() {
    final editing = _portfolioEditing;
    return [
      Text(
        editing
            ? 'Changes here save as soon as you add, edit or delete an item.'
            : 'Turn on editing to add or change your skills, certificates '
                  'and work samples.',
        style: _wpText(14.08, color: GawaGoColors.inkMuted),
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: _wpButtonWidget(
          editing ? 'Done' : 'Edit Skills & Portfolio',
          tone: editing ? _WpTone.outline : _WpTone.filled,
          onPressed: () => setState(() => _portfolioEditing = !editing),
        ),
      ),
      const SizedBox(height: 12),
      FutureBuilder<WorkerPortfolio>(
        future: _portfolio,
        builder: (context, snapshot) {
          final portfolio = snapshot.data;
          final failed = snapshot.hasError && portfolio == null;
          final loading = portfolio == null && !failed;
          Widget? state(String what) => failed
              ? _WpEmpty('Could not load your $what right now.')
              : loading
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    ),
                  ),
                )
              : null;
          final certificates = portfolio?.certifications ?? const [];
          final samples = portfolio?.workSamples ?? const [];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _WpCard(
                title: 'Skills & Expertise',
                actions: [
                  if (editing)
                    _WpPillButton(
                      label: 'Edit Skills',
                      onPressed: _openSkillsDialog,
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  // Until the portfolio arrives each skill's level and rating
                  // are unknown, so the cards wait rather than say "Level not
                  // set".
                  child: _skills.isEmpty
                      ? _WpEmpty(
                          'No skills added yet. '
                          '${editing ? 'Click Edit Skills to add one.' : ''}',
                        )
                      : state('skills') ??
                            _WpColumn(
                              gap: 13.6,
                              children: [
                                for (final skill in _skills)
                                  _skillCard(
                                    skill,
                                    portfolio?.skills
                                        .where(
                                          (entry) =>
                                              entry.skillName.toLowerCase() ==
                                              skill.toLowerCase(),
                                        )
                                        .firstOrNull,
                                  ),
                              ],
                            ),
                ),
              ),
              const SizedBox(height: 16),
              _WpCard(
                title: 'Certifications',
                actions: [
                  if (editing)
                    _WpPillButton(
                      label: '+ Add Certificate',
                      onPressed: () => _openCertificateDialog(),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child:
                      state('certificates') ??
                      (certificates.isEmpty
                          ? _WpEmpty(
                              'No certifications added yet. '
                              '${editing ? 'Click Add Certificate to add one.' : 'Turn on editing to add a TESDA certificate or license.'}',
                            )
                          : _WpColumn(
                              gap: 13.6,
                              children: [
                                for (final certificate in certificates)
                                  _WpCertificateCard(
                                    certificate: certificate,
                                    actions: !editing
                                        ? null
                                        : [
                                            _wpButtonWidget(
                                              'Edit',
                                              tone: _WpTone.outline,
                                              small: true,
                                              semanticsLabel:
                                                  'Edit ${certificate.certificateName}',
                                              onPressed: () =>
                                                  _openCertificateDialog(
                                                    certificate,
                                                  ),
                                            ),
                                            _wpButtonWidget(
                                              'Delete',
                                              tone: _WpTone.outlineDanger,
                                              small: true,
                                              semanticsLabel:
                                                  'Delete ${certificate.certificateName}',
                                              onPressed: () =>
                                                  _deleteCertificate(
                                                    certificate,
                                                  ),
                                            ),
                                          ],
                                  ),
                              ],
                            )),
                ),
              ),
              const SizedBox(height: 16),
              _WpCard(
                title: 'Work Samples',
                actions: [
                  if (samples.isNotEmpty)
                    _WpPillButton(
                      label: 'View More',
                      onPressed: () => _openGallery(portfolio!),
                    ),
                  if (editing)
                    _WpPillButton(
                      label: '+ Add Sample',
                      onPressed: () => _openSampleDialog(),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child:
                      state('work samples') ??
                      (samples.isEmpty
                          ? _WpEmpty(
                              'No work samples uploaded yet. '
                              '${editing ? 'Click Add Sample to add one.' : 'Turn on editing to add before-and-after photos of your work.'}',
                            )
                          : _WpColumn(
                              gap: 13.6,
                              children: [
                                for (final sample in samples)
                                  _WpWorkSampleCard(
                                    sample: sample,
                                    onOpen: () =>
                                        _WpSampleViewer.show(context, sample),
                                    actions: !editing
                                        ? null
                                        : [
                                            _wpButtonWidget(
                                              'Edit',
                                              tone: _WpTone.outline,
                                              small: true,
                                              semanticsLabel:
                                                  'Edit ${sample.title}',
                                              onPressed: () =>
                                                  _openSampleDialog(sample),
                                            ),
                                            _wpButtonWidget(
                                              'Delete',
                                              tone: _WpTone.outlineDanger,
                                              small: true,
                                              semanticsLabel:
                                                  'Delete ${sample.title}',
                                              onPressed: () =>
                                                  _deleteSample(sample),
                                            ),
                                          ],
                                  ),
                              ],
                            )),
                ),
              ),
            ],
          );
        },
      ),
      const SizedBox(height: 24),
      _WpCard(
        title: 'Employment History',
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FutureBuilder<List<WorkerJob>>(
            future: _history,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const _WpEmpty(
                  'Could not load your job history right now.',
                );
              }
              final jobs = snapshot.data;
              if (jobs == null) {
                return const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                );
              }
              if (jobs.isEmpty) {
                return const _WpEmpty('No completed jobs yet.');
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final job in jobs) _EmploymentHistoryTile(job: job),
                ],
              );
            },
          ),
        ),
      ),
    ];
  }

  /// One .pf-skill: the name, its level, its household rating, and while
  /// editing the level select and Remove.
  Widget _skillCard(String skill, PortfolioSkill? entry) {
    final rated =
        entry != null && entry.ratingCount > 0 && entry.averageRating != null;
    final count = entry?.ratingCount ?? 0;
    final level = entry?.proficiencyLabel ?? '';
    return Container(
      key: ValueKey('worker-skill-$skill'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14.4),
      decoration: BoxDecoration(
        color: GawaGoColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: GawaGoColors.lineStrong),
      ),
      child: _WpColumn(
        gap: 5.6,
        children: [
          Text(skill, style: _wpText(16, weight: FontWeight.w700)),
          if (level.isNotEmpty)
            Align(alignment: Alignment.centerLeft, child: _WpChip(level))
          else
            const _WpMuted('Level not set'),
          _WpMuted(
            rated
                ? '★ ${entry.averageRating!.toStringAsFixed(1)} from $count '
                      'household rating${count == 1 ? '' : 's'}'
                : 'Not yet rated',
          ),
          if (_portfolioEditing && entry != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _WpSelect<String>(
                key: ValueKey('worker-skill-level-$skill'),
                value: entry.proficiencyLabel.isEmpty ? '' : entry.proficiency,
                small: true,
                items: const [
                  ('', 'Level not set'),
                  ('beginner', 'Beginner'),
                  ('intermediate', 'Intermediate'),
                  ('expert', 'Expert'),
                ],
                onChanged: (value) {
                  if (value != null && value != entry.proficiency) {
                    _setProficiency(entry, value);
                  }
                },
              ),
            ),
          if (_portfolioEditing)
            Align(
              alignment: Alignment.centerLeft,
              child: _wpButtonWidget(
                'Remove',
                tone: _WpTone.outlineDanger,
                small: true,
                semanticsLabel: 'Remove $skill',
                onPressed: () => _removeSkill(skill),
              ),
            ),
        ],
      ),
    );
  }
}

class _WpLocationProblem implements Exception {
  const _WpLocationProblem(this.message);

  final String message;
}

/// Children with a fixed gap between them, like a CSS flex column's gap.
class _WpColumn extends StatelessWidget {
  const _WpColumn({required this.gap, required this.children});

  final double gap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(height: gap),
          children[i],
        ],
      ],
    );
  }
}

/// A .profile-card: the header over a rule inside the card's padding, then
/// the body (the summary and the edit form).
class _WpProfileCard extends StatelessWidget {
  const _WpProfileCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: _wpCardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12.8,
              ),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: GawaGoColors.line)),
              ),
              child: Semantics(
                header: true,
                child: Text(title, style: _wpText(16, weight: FontWeight.w700)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: child,
          ),
        ],
      ),
    );
  }
}

/// A Bootstrap card with its header across the top (the portfolio and
/// password cards): the title, any header buttons, then the body.
class _WpCard extends StatelessWidget {
  const _WpCard({
    required this.title,
    required this.child,
    this.actions = const [],
  });

  final String title;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: _wpCardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            constraints: const BoxConstraints(minHeight: 41),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: GawaGoColors.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: _wpText(16, weight: FontWeight.w800),
                    ),
                  ),
                ),
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  actions[i],
                ],
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// The small rounded buttons in a card header ("Edit Skills").
class _WpPillButton extends StatelessWidget {
  const _WpPillButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: GawaGoColors.leafDeep,
        side: const BorderSide(color: GawaGoColors.lineStrong),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        minimumSize: const Size(0, 33.2),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: const StadiumBorder(),
        textStyle: _wpText(12.8, weight: FontWeight.w700),
      ),
      child: Text(label),
    );
  }
}

class _WpAvatar extends StatelessWidget {
  const _WpAvatar({required this.letter, required this.photo, this.onOpen});

  final String letter;
  final ImageProvider? photo;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final fallback = Text(
      letter,
      style: _wpText(
        32,
        weight: FontWeight.w700,
        color: GawaGoColors.inkMuted,
        height: 1,
      ),
    );
    final circle = Container(
      width: 84,
      height: 84,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: GawaGoColors.input,
        shape: BoxShape.circle,
        border: Border.all(color: GawaGoColors.line, width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: photo == null
          ? fallback
          : Image(
              image: photo!,
              width: 84,
              height: 84,
              fit: BoxFit.cover,
              // A saved photo whose file is gone shows the letter instead.
              errorBuilder: (_, _, _) => fallback,
            ),
    );
    if (onOpen == null) return circle;
    return Semantics(
      button: true,
      label: 'View profile photo',
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onOpen,
        child: circle,
      ),
    );
  }
}

enum _WpBadgeTone { leaf, gold, red, muted }

/// The web's rounded badges: "Worker", the skills, and the verification.
class _WpBadge extends StatelessWidget {
  const _WpBadge({
    required this.label,
    this.tone = _WpBadgeTone.leaf,
    this.fontSize = 12,
  });

  final String label;
  final _WpBadgeTone tone;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final (ink, fill, line) = switch (tone) {
      _WpBadgeTone.leaf => (
        GawaGoColors.leafText,
        GawaGoColors.leafTint,
        GawaGoColors.leafLine,
      ),
      _WpBadgeTone.gold => (
        const Color(0xFF7A5412),
        const Color(0x29D6AA48),
        const Color(0x73C49234),
      ),
      _WpBadgeTone.red => (
        const Color(0xFF9B2F22),
        const Color(0x1A9B2F22),
        const Color(0x739B2F22),
      ),
      _WpBadgeTone.muted => (
        GawaGoColors.inkMuted,
        GawaGoColors.surfaceMuted,
        GawaGoColors.lineStrong,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12.8, vertical: 6.72),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: line),
      ),
      child: Text(
        label,
        style: _wpText(
          fontSize,
          weight: FontWeight.w700,
          color: ink,
          height: 1,
          letterSpacing: fontSize * 0.01,
        ),
      ),
    );
  }
}

/// "Barangay: Anos" and the like under the badge.
class _WpFact extends StatelessWidget {
  const _WpFact({required this.label, required this.value, this.bottom = 4});

  final String label;
  final String value;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(text: value.trim().isEmpty ? 'Not set' : value),
          ],
        ),
        style: _wpText(14),
      ),
    );
  }
}

/// The form's section headings ("Personal Information").
class _WpHeading extends StatelessWidget {
  const _WpHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        text,
        style: _wpText(
          16,
          family: GawaGoColors.fontHeading,
          weight: FontWeight.w700,
          height: 1.2,
          letterSpacing: -0.16,
        ),
      ),
    );
  }
}

/// A form-text line under a field, or its error.
class _WpHelp extends StatelessWidget {
  const _WpHelp(this.text, {this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        text,
        style: _wpText(14, color: error ? _wpErrorInk : GawaGoColors.inkMuted),
      ),
    );
  }
}

class _WpEmpty extends StatelessWidget {
  const _WpEmpty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text.trim(), style: _wpText(16, color: GawaGoColors.inkMuted));
  }
}

/// .pf-muted: the small grey lines on a portfolio card.
class _WpMuted extends StatelessWidget {
  const _WpMuted(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: _wpText(13.6, color: GawaGoColors.inkMuted, height: 1.45),
    );
  }
}

/// .pf-chip: a skill's level.
class _WpChip extends StatelessWidget {
  const _WpChip(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.8, vertical: 2.4),
      decoration: BoxDecoration(
        color: GawaGoColors.leafTint,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GawaGoColors.leafLine),
      ),
      child: Text(
        label,
        style: _wpText(
          12,
          weight: FontWeight.w700,
          color: GawaGoColors.leafText,
        ),
      ),
    );
  }
}

/// A label over its box (3 px lower, as the web's grid sets it), with an
/// error or help line under it.
class _WpField extends StatelessWidget {
  const _WpField({
    super.key,
    required this.label,
    required this.child,
    this.error,
    this.help,
  });

  final String label;
  final Widget child;
  final String? error;
  final String? help;

  @override
  Widget build(BuildContext context) {
    // One node for the label, the control and its help or error, so a
    // screen reader says "First Name, Ana, edit box" rather than an unnamed
    // box (each field holds a single control).
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: _wpText(
                14,
                family: GawaGoColors.fontHeading,
                weight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            child,
            if (error != null)
              _WpHelp(error!, error: true)
            else if (help != null)
              _WpHelp(help!),
          ],
        ),
      ),
    );
  }
}

/// A web form-control box: beige with a hairline, leaf ring while focused,
/// red after a failed check.
class _WpBox extends StatelessWidget {
  const _WpBox({
    required this.child,
    this.width,
    this.height = 38,
    this.focused = false,
    this.invalid = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
  });

  final Widget child;
  final double? width;
  final double height;
  final bool focused;
  final bool invalid;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      padding: padding,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: GawaGoColors.input,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: invalid
              ? _wpInvalidLine
              : focused
              ? GawaGoColors.primary
              : GawaGoColors.inputBorder,
        ),
        boxShadow: invalid
            ? const [BoxShadow(color: _wpInvalidRing, spreadRadius: 2.88)]
            : focused
            ? const [BoxShadow(color: _wpFocusRing, spreadRadius: 3.2)]
            : null,
      ),
      child: child,
    );
  }
}

class _WpInput extends StatefulWidget {
  const _WpInput({
    super.key,
    required this.controller,
    required this.locked,
    this.hint,
    this.keyboardType,
    this.maxLength,
    this.obscureText = false,
    this.invalid = false,
    this.lines = 1,
    this.onChanged,
    this.semanticLabel,
  });

  final TextEditingController controller;

  /// The box's spoken name when no [_WpField] or [_WpModalField] gives it.
  final String? semanticLabel;

  /// Shown but not editable, in the muted colour, until Edit Profile.
  final bool locked;
  final String? hint;
  final TextInputType? keyboardType;
  final int? maxLength;
  final bool obscureText;
  final bool invalid;

  /// Above 1, a textarea that tall (the bio's 4 rows).
  final int lines;
  final ValueChanged<String>? onChanged;

  @override
  State<_WpInput> createState() => _WpInputState();
}

class _WpInputState extends State<_WpInput> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final area = widget.lines > 1;
    final box = _WpBox(
      height: area ? 24.0 * widget.lines + 14 : 38,
      focused: _focus.hasFocus,
      invalid: widget.invalid,
      padding: area
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
          : const EdgeInsets.symmetric(horizontal: 12),
      child: TextField(
        controller: widget.controller,
        focusNode: _focus,
        enabled: !widget.locked,
        keyboardType: area ? TextInputType.multiline : widget.keyboardType,
        maxLength: widget.maxLength,
        obscureText: widget.obscureText,
        minLines: area ? widget.lines : 1,
        maxLines: area ? widget.lines : 1,
        onChanged: widget.onChanged,
        style: _wpText(
          16,
          color: widget.locked ? GawaGoColors.inkMuted : GawaGoColors.ink,
        ),
        strutStyle: const StrutStyle(
          fontFamily: GawaGoColors.fontBody,
          fontSize: 16,
          height: 1.5,
          leadingDistribution: TextLeadingDistribution.even,
          forceStrutHeight: true,
        ),
        // Every border, fill and padding off, or the app theme's input
        // style draws a second box inside this one.
        decoration: InputDecoration(
          isCollapsed: true,
          filled: false,
          contentPadding: EdgeInsets.zero,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
          counterText: '',
          hintText: widget.hint,
          hintMaxLines: widget.lines,
          hintStyle: _wpText(16, color: GawaGoColors.textFaint),
        ),
      ),
    );
    final name = widget.semanticLabel;
    return name == null
        ? box
        : MergeSemantics(
            child: Semantics(label: name, child: box),
          );
  }
}

/// A web form-select: the chosen value with the arrow, shown muted and
/// fixed while [locked]. [small] is form-select-sm.
class _WpSelect<T> extends StatelessWidget {
  const _WpSelect({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
    this.locked = false,
    this.invalid = false,
    this.small = false,
  });

  final T? value;
  final List<(T, String)> items;
  final ValueChanged<T?> onChanged;
  final String? hint;
  final bool locked;
  final bool invalid;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final size = small ? 14.0 : 16.0;
    final ink = locked ? GawaGoColors.inkMuted : GawaGoColors.ink;
    final selected = items.where((item) => item.$1 == value).firstOrNull;
    if (locked) {
      // A disabled select on the web: the value in the muted ink, no arrow.
      return _WpBox(
        height: small ? 31 : 38,
        padding: EdgeInsets.symmetric(horizontal: small ? 8 : 12),
        child: Text(
          selected?.$2 ?? hint ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _wpText(size, color: ink),
        ),
      );
    }
    return _WpBox(
      height: small ? 31 : 38,
      invalid: invalid,
      padding: EdgeInsets.only(left: small ? 8 : 12, right: 6),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: selected?.$1,
          isExpanded: true,
          isDense: true,
          menuMaxHeight: 360,
          borderRadius: BorderRadius.circular(10),
          dropdownColor: GawaGoColors.surface,
          icon: Icon(Icons.arrow_drop_down, color: ink),
          style: _wpText(size, color: ink),
          hint: hint == null ? null : Text(hint!, style: _wpText(size)),
          disabledHint: Text(
            selected?.$2 ?? hint ?? '',
            style: _wpText(size, color: ink),
          ),
          items: [
            for (final item in items)
              DropdownMenuItem<T>(value: item.$1, child: Text(item.$2)),
          ],
          onChanged: locked ? null : onChanged,
        ),
      ),
    );
  }
}

/// The web's file input: "Choose File | No file chosen".
class _WpFileBox extends StatelessWidget {
  const _WpFileBox({
    super.key,
    required this.label,
    required this.filename,
    required this.onChoose,
    this.locked = false,
  });

  final String label;
  final String filename;
  final VoidCallback onChoose;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final ink = locked ? GawaGoColors.inkMuted : GawaGoColors.ink;
    // excludeSemantics drops the InkWell's action too, so it is given here.
    return Semantics(
      container: true,
      button: true,
      enabled: !locked,
      label: '$label, Choose File, $filename',
      onTap: locked ? null : onChoose,
      excludeSemantics: true,
      child: _WpBox(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(9),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: locked ? null : onChoose,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: GawaGoColors.surface,
                    border: Border(
                      right: BorderSide(color: GawaGoColors.inputBorder),
                    ),
                  ),
                  child: Text('Choose File', style: _wpText(16)),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _wpText(16, color: ink),
                    ),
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

/// The web's date input: the date (or mm/dd/yyyy) with a calendar icon.
class _WpDateBox extends StatelessWidget {
  const _WpDateBox({required this.label, required this.value, this.onTap});

  final String label;
  final DateTime? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = value == null
        ? 'mm/dd/yyyy'
        : '${value!.month.toString().padLeft(2, '0')}/'
              '${value!.day.toString().padLeft(2, '0')}/${value!.year}';
    return Semantics(
      container: true,
      button: true,
      label: '$label, $text',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: _WpBox(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                    style: _wpText(16),
                  ),
                ),
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 16,
                  color: GawaGoColors.ink,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A web Bootstrap modal: a beige header with the title and a close X, a
/// white body, and the buttons at the right of the footer.
class _WpModal extends StatelessWidget {
  const _WpModal({
    required this.title,
    required this.body,
    required this.actions,
    required this.onClose,
    this.bodyPadding = const EdgeInsets.all(16),
  });

  final String title;
  final Widget body;
  final List<Widget> actions;
  final VoidCallback onClose;
  final EdgeInsets bodyPadding;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(8),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0x2D000000)),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
                decoration: const BoxDecoration(
                  color: GawaGoColors.surfaceMuted,
                  border: Border(bottom: BorderSide(color: _wpModalLine)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: _wpText(
                            20,
                            family: GawaGoColors.fontHeading,
                            weight: FontWeight.w500,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: onClose,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(
                        Icons.close,
                        size: 22,
                        color: GawaGoColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(padding: bodyPadding, child: body),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: _wpModalLine)),
                ),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: actions,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A modal's form label: Space Grotesk 16 px, 8 px over its box. [spoken]
/// false keeps it from screen readers when its box already says the name
/// (the date and file boxes).
class _WpModalLabel extends StatelessWidget {
  const _WpModalLabel(this.text, {this.spoken = true});

  final String text;
  final bool spoken;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ExcludeSemantics(
        excluding: !spoken,
        child: Text(
          text,
          style: _wpText(
            16,
            family: GawaGoColors.fontHeading,
            weight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// A modal label over its single control, read as one field.
class _WpModalField extends StatelessWidget {
  const _WpModalField({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_WpModalLabel(label), child],
      ),
    );
  }
}

/// "Your Skills": up to three from the catalog, plus any typed skill not
/// listed, saved in one step (WorkerSkillsDialog.jsx).
class _WpSkillsDialog extends StatefulWidget {
  const _WpSkillsDialog({required this.savedSkills, required this.onSave});

  final List<String> savedSkills;
  final Future<void> Function(List<String> skills) onSave;

  @override
  State<_WpSkillsDialog> createState() => _WpSkillsDialogState();
}

class _WpSkillsDialogState extends State<_WpSkillsDialog> {
  static final _catalog = gawagoSkills
      .where((skill) => !isOtherSkillChoice(skill))
      .toList();

  late final List<String> _skills = [
    for (final skill in widget.savedSkills)
      if (!isOtherSkillChoice(skill)) skill,
  ];
  final _typed = TextEditingController();
  String _error = '';
  bool _saving = false;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  bool _has(String name) =>
      _skills.any((skill) => skill.toLowerCase() == name.toLowerCase());

  bool get _full => _skills.length >= maxWorkerSkills;

  void _toggle(String name) {
    setState(() {
      _error = '';
      if (_has(name)) {
        _skills.removeWhere(
          (skill) => skill.toLowerCase() == name.toLowerCase(),
        );
      } else if (_full) {
        _error =
            'You can list up to $maxWorkerSkills skills. Remove one first.';
      } else {
        _skills.add(name);
      }
    });
  }

  void _addTyped() {
    final name = _typed.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return;
    setState(() {
      if (isOtherSkillChoice(name)) {
        _error = 'Type the skill\'s name instead of "Other".';
        return;
      }
      final catalogName = _catalog
          .where((skill) => skill.toLowerCase() == name.toLowerCase())
          .firstOrNull;
      if (_has(catalogName ?? name)) {
        _typed.clear();
        return;
      }
      if (_full) {
        _error =
            'You can list up to $maxWorkerSkills skills. Remove one first.';
        return;
      }
      _skills.add(catalogName ?? name);
      _typed.clear();
      _error = '';
    });
  }

  Future<void> _save() async {
    if (_skills.isEmpty) {
      setState(
        () => _error = 'Choose at least one skill so households can find you.',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.onSave([..._skills]);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final custom = _skills
        .where(
          (skill) => !_catalog.any(
            (name) => name.toLowerCase() == skill.toLowerCase(),
          ),
        )
        .toList();
    return _WpModal(
      title: 'Your Skills',
      onClose: () => Navigator.pop(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Choose up to $maxWorkerSkills. Matching uses these to find jobs '
            'for you.',
            style: _wpText(14, color: GawaGoColors.inkMuted),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(13.6),
            decoration: BoxDecoration(
              color: GawaGoColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: GawaGoColors.line),
            ),
            child: _WpColumn(
              gap: 7.2,
              children: [
                for (final skill in _catalog)
                  _WpCheckRow(
                    label: skill,
                    checked: _has(skill),
                    onTap: () => _toggle(skill),
                  ),
              ],
            ),
          ),
          if (custom.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final skill in custom)
                  Container(
                    padding: const EdgeInsets.only(left: 12.8, right: 4),
                    decoration: BoxDecoration(
                      color: GawaGoColors.leafTint,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: GawaGoColors.leafLine),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          skill,
                          style: _wpText(
                            12,
                            weight: FontWeight.w700,
                            color: GawaGoColors.leafText,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove $skill',
                          onPressed: () => _toggle(skill),
                          visualDensity: VisualDensity.compact,
                          iconSize: 16,
                          icon: const Icon(
                            Icons.close,
                            color: GawaGoColors.leafText,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: ExcludeSemantics(
              child: Text(
                'A skill not listed',
                style: _wpText(
                  16,
                  family: GawaGoColors.fontHeading,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: _WpInput(
                  key: const ValueKey('worker-skills-typed'),
                  controller: _typed,
                  locked: false,
                  semanticLabel: 'A skill not listed',
                  hint: 'e.g. Masonry',
                  maxLength: 120,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              Transform.translate(
                offset: const Offset(-1, 0),
                child: _wpButtonWidget(
                  'Add',
                  tone: _WpTone.outline,
                  onPressed: _typed.text.trim().isEmpty ? null : _addTyped,
                ),
              ),
            ],
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(_error, style: _wpText(14, color: _wpErrorInk)),
            ),
          ],
        ],
      ),
      actions: [
        _wpButtonWidget(
          'Cancel',
          tone: _WpTone.outline,
          onPressed: _saving ? null : () => Navigator.pop(context),
        ),
        _wpButtonWidget(
          _saving ? 'Saving...' : 'Save skills',
          tone: _WpTone.filled,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}

/// One catalog skill in the dialog: a checkbox row on the beige field.
class _WpCheckRow extends StatelessWidget {
  const _WpCheckRow({
    required this.label,
    required this.checked,
    required this.onTap,
  });

  final String label;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      checked: checked,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: GawaGoColors.input,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5.6, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: checked ? GawaGoColors.line : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 15.2,
                  height: 15.2,
                  decoration: BoxDecoration(
                    color: checked ? GawaGoColors.primary : Colors.white,
                    borderRadius: BorderRadius.circular(3.8),
                    border: Border.all(
                      color: checked ? GawaGoColors.primary : _wpModalLine,
                    ),
                  ),
                  child: checked
                      ? const Icon(Icons.check, size: 12, color: Colors.white)
                      : null,
                ),
                const SizedBox(width: 7.2),
                Expanded(child: Text(label, style: _wpText(15.2, height: 1.5))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WpCertificateDraft {
  const _WpCertificateDraft({
    required this.name,
    required this.type,
    required this.issuer,
    required this.issueDate,
    required this.expiryDate,
    required this.filePath,
  });

  final String name;
  final String type;
  final String issuer;
  final String issueDate;
  final String expiryDate;
  final String? filePath;
}

/// "Add Certificate" / "Edit Certificate", as on the web: it stays open
/// while saving and says what's missing.
class _WpCertificateDialog extends StatefulWidget {
  const _WpCertificateDialog({required this.onSave, this.existing});

  final WorkerCertificate? existing;
  final Future<void> Function(_WpCertificateDraft draft) onSave;

  @override
  State<_WpCertificateDialog> createState() => _WpCertificateDialogState();
}

class _WpCertificateDialogState extends State<_WpCertificateDialog> {
  late String? _type =
      WorkerCertificate.typeOptions.containsKey(
        widget.existing?.certificateType,
      )
      ? widget.existing!.certificateType
      : null;
  late final _name = TextEditingController(
    text: widget.existing?.certificateName ?? '',
  );
  late final _issuer = TextEditingController(
    text: widget.existing?.issuer ?? '',
  );
  late DateTime? _issued = DateTime.tryParse(widget.existing?.issueDate ?? '');
  late DateTime? _expires = DateTime.tryParse(
    widget.existing?.expiryDate ?? '',
  );
  String? _filePath;
  String _error = '';
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  @override
  void dispose() {
    _name.dispose();
    _issuer.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    const group = XTypeGroup(
      label: 'Certificate image',
      extensions: ['jpg', 'jpeg', 'png', 'webp'],
    );
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file != null && mounted) {
      setState(() {
        _filePath = file.path;
        _error = '';
      });
    }
  }

  Future<void> _pickDate({required bool expiry}) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // The issue date can't be in the future, and the expiry can't come
    // before the issue date (the web's max and min).
    final first = expiry && _issued != null
        ? _issued!
        : DateTime(now.year - 60);
    final last = expiry ? DateTime(now.year + 60) : today;
    var initial = (expiry ? _expires : _issued) ?? today;
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _error = '';
      if (expiry) {
        _expires = picked;
      } else {
        _issued = picked;
      }
    });
  }

  Future<void> _save() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final existing = widget.existing;
    final String problem;
    if (_type == null) {
      problem = 'Please choose the certificate type';
    } else if (_name.text.trim().isEmpty) {
      problem = 'Please enter certification name';
    } else if (_issued != null && _issued!.isAfter(today)) {
      problem = "The issue date can't be in the future";
    } else if (_issued != null &&
        _expires != null &&
        _expires!.isBefore(_issued!)) {
      problem = "The expiry date can't be before the issue date";
    } else if (_filePath == null &&
        (existing == null || existing.fileUrl.isEmpty)) {
      problem = 'Please upload a certificate image';
    } else {
      problem = '';
    }
    if (problem.isNotEmpty) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = '';
    });
    try {
      await widget.onSave(
        _WpCertificateDraft(
          name: _name.text.trim(),
          type: _type!,
          issuer: _issuer.text.trim(),
          issueDate: _issued == null ? '' : _dateValue(_issued!),
          expiryDate: _expires == null ? '' : _dateValue(_expires!),
          filePath: _filePath,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return _WpModal(
      title: _isEdit ? 'Edit Certificate' : 'Add Certificate',
      onClose: () => Navigator.pop(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WpModalField(
            label: 'Certificate Type *',
            child: _WpSelect<String>(
              key: const ValueKey('certificate-type'),
              value: _type,
              hint: 'Select type...',
              items: [
                for (final entry in WorkerCertificate.typeOptions.entries)
                  (entry.key, entry.value),
              ],
              onChanged: (value) => setState(() {
                _type = value;
                _error = '';
              }),
            ),
          ),
          const SizedBox(height: 16),
          _WpModalField(
            label: 'Certificate Name *',
            child: _WpInput(
              key: const ValueKey('certificate-name'),
              controller: _name,
              locked: false,
              hint: 'e.g., Housekeeping NC II',
              onChanged: (_) => setState(() => _error = ''),
            ),
          ),
          const SizedBox(height: 16),
          _WpModalField(
            label: 'Issued by',
            child: _WpInput(
              key: const ValueKey('certificate-issuer'),
              controller: _issuer,
              locked: false,
              hint: 'e.g., TESDA',
            ),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _WpModalLabel('Date issued', spoken: false),
                    _WpDateBox(
                      label: 'Date issued',
                      value: _issued,
                      onTap: () => _pickDate(expiry: false),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _WpModalLabel('Expiry date', spoken: false),
                    _WpDateBox(
                      label: 'Expiry date',
                      value: _expires,
                      onTap: () => _pickDate(expiry: true),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const _WpModalLabel('Certificate Image *', spoken: false),
          _WpFileBox(
            key: const ValueKey('certificate-file'),
            label: 'Certificate Image',
            filename: _filePath == null
                ? 'No file chosen'
                : _wpFileName(_filePath!),
            onChoose: _pickFile,
          ),
          if (_filePath != null) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(height: 200, child: _wpLocalImage(_filePath!)),
            ),
          ] else if (existing != null && existing.fileUrl.isNotEmpty) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 200,
                child: _WpCertificateThumb(certificate: existing),
              ),
            ),
          ],
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(_error, style: _wpText(14, color: _wpErrorInk)),
            ),
          ],
        ],
      ),
      actions: [
        _wpButtonWidget(
          'Cancel',
          tone: _WpTone.secondary,
          onPressed: _saving ? null : () => Navigator.pop(context),
        ),
        _wpButtonWidget(
          _saving ? 'Saving…' : 'Save Certificate',
          tone: _WpTone.filled,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}

class _WpWorkSampleDraft {
  const _WpWorkSampleDraft({
    required this.title,
    required this.beforePath,
    required this.afterPath,
  });

  final String title;
  final String? beforePath;
  final String? afterPath;
}

/// "Add Work Sample" / "Edit Work Sample": a title and a before and an after
/// photo. On an edit the saved photos stay unless new ones are chosen.
class _WpWorkSampleDialog extends StatefulWidget {
  const _WpWorkSampleDialog({required this.onSave, this.existing});

  final WorkSample? existing;
  final Future<void> Function(_WpWorkSampleDraft draft) onSave;

  @override
  State<_WpWorkSampleDialog> createState() => _WpWorkSampleDialogState();
}

class _WpWorkSampleDialogState extends State<_WpWorkSampleDialog> {
  late final _title = TextEditingController(text: widget.existing?.title ?? '');
  String? _beforePath;
  String? _afterPath;
  String _error = '';
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pick({required bool after}) async {
    const group = XTypeGroup(
      label: 'Photo',
      extensions: ['jpg', 'jpeg', 'png', 'webp'],
    );
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file == null || !mounted) return;
    setState(() {
      _error = '';
      if (after) {
        _afterPath = file.path;
      } else {
        _beforePath = file.path;
      }
    });
  }

  Future<void> _save() async {
    final existing = widget.existing;
    final hasBefore =
        _beforePath != null ||
        (existing != null && existing.beforeOrFallback.isNotEmpty);
    final hasAfter =
        _afterPath != null ||
        (existing != null && existing.afterImageUrl.isNotEmpty);
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Please enter work sample title');
      return;
    }
    if (!hasBefore || !hasAfter) {
      setState(() => _error = 'Please upload both before and after images');
      return;
    }
    setState(() {
      _saving = true;
      _error = '';
    });
    try {
      await widget.onSave(
        _WpWorkSampleDraft(
          title: _title.text.trim(),
          beforePath: _beforePath,
          afterPath: _afterPath,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _photoField({required bool after}) {
    final existing = widget.existing;
    final path = after ? _afterPath : _beforePath;
    final saved = existing == null
        ? ''
        : after
        ? existing.afterImageUrl
        : existing.beforeOrFallback;
    final label = after ? 'After Image' : 'Before Image';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WpModalLabel('$label *', spoken: false),
        _WpFileBox(
          key: ValueKey(after ? 'sample-after' : 'sample-before'),
          label: label,
          filename: path == null ? 'No file chosen' : _wpFileName(path),
          onChoose: () => _pick(after: after),
        ),
        if (path != null || saved.isNotEmpty) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 150,
              child: path != null
                  ? _wpLocalImage(path)
                  : Image.network(
                      saved,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const ColoredBox(color: GawaGoColors.input),
                    ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return _WpModal(
      title: _isEdit ? 'Edit Work Sample' : 'Add Work Sample',
      onClose: () => Navigator.pop(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WpModalField(
            label: 'Project Title *',
            child: _WpInput(
              key: const ValueKey('sample-title'),
              controller: _title,
              locked: false,
              hint: 'e.g., House Deep Cleaning',
              onChanged: (_) => setState(() => _error = ''),
            ),
          ),
          const SizedBox(height: 16),
          _photoField(after: false),
          const SizedBox(height: 16),
          _photoField(after: true),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(_error, style: _wpText(14, color: _wpErrorInk)),
            ),
          ],
        ],
      ),
      actions: [
        _wpButtonWidget(
          'Cancel',
          tone: _WpTone.secondary,
          onPressed: _saving ? null : () => Navigator.pop(context),
        ),
        _wpButtonWidget(
          _saving ? 'Saving…' : 'Save Sample',
          tone: _WpTone.filled,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}

/// A certificate's thumbnail (CertificatePreview.jsx): the image, or a box
/// naming the file when it's a PDF or other document, which the app can't
/// show.
class _WpCertificateThumb extends StatelessWidget {
  const _WpCertificateThumb({required this.certificate});

  final WorkerCertificate certificate;

  @override
  Widget build(BuildContext context) {
    if (certificate.fileUrl.isNotEmpty && certificate.isImage) {
      return ColoredBox(
        color: GawaGoColors.surfaceMuted,
        child: AuthenticatedImage(url: certificate.fileUrl),
      );
    }
    final label = certificate.fileUrl.isEmpty
        ? 'No file'
        : certificate.isPdf
        ? 'PDF'
        : 'File';
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.only(bottom: 40),
      decoration: BoxDecoration(
        color: GawaGoColors.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GawaGoColors.lineStrong),
      ),
      child: Text(
        label,
        style: _wpText(
          14.4,
          weight: FontWeight.w700,
          color: certificate.fileUrl.isEmpty
              ? GawaGoColors.inkMuted
              : GawaGoColors.ink,
        ),
      ),
    );
  }
}

String _wpShortDate(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return value;
  return '${_month(parsed.month)} ${parsed.day}, ${parsed.year}';
}

/// One .pf-cert: the thumbnail beside the name, the issuer and dates, the
/// review status, a rejection's reason, and the worker's Edit and Delete.
class _WpCertificateCard extends StatelessWidget {
  const _WpCertificateCard({required this.certificate, this.actions});

  final WorkerCertificate certificate;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (certificate.issuer.isNotEmpty) certificate.issuer,
      if (certificate.issueDate.isNotEmpty)
        'Issued ${_wpShortDate(certificate.issueDate)}',
      if (certificate.expiryDate.isNotEmpty)
        'Expires ${_wpShortDate(certificate.expiryDate)}',
    ];
    final status = certificate.isVerified
        ? 'approved'
        : certificate.verificationStatus.isEmpty
        ? 'pending'
        : certificate.verificationStatus;
    final (statusLabel, statusFill) = switch (status) {
      'approved' => ('✓ Verified', GawaGoColors.leafDeep),
      'rejected' => ('Rejected', const Color(0xFF9B3D27)),
      'pending' => ('Pending review', const Color(0xFF7A5200)),
      _ => (status, const Color(0xFF7A5200)),
    };
    return Container(
      key: ValueKey('worker-certificate-${certificate.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: GawaGoColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: GawaGoColors.lineStrong),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 92,
              height: 88,
              child: _WpCertificateThumb(certificate: certificate),
            ),
          ),
          const SizedBox(width: 14.4),
          Expanded(
            child: _WpColumn(
              gap: 4.8,
              children: [
                Text(
                  certificate.certificateName.isEmpty
                      ? 'Certificate'
                      : certificate.certificateName,
                  style: _wpText(16, weight: FontWeight.w700),
                ),
                if (meta.isNotEmpty) _WpMuted(meta.join(' · ')),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2.4,
                    ),
                    decoration: BoxDecoration(
                      color: statusFill,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      statusLabel,
                      style: _wpText(
                        11.52,
                        weight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                if (status == 'rejected' &&
                    certificate.verificationNotes.isNotEmpty)
                  Text(
                    'Reason: ${certificate.verificationNotes}',
                    style: _wpText(13.12, color: _wpDangerInk),
                  ),
                if (actions != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6.4),
                    child: Wrap(
                      spacing: 6.4,
                      runSpacing: 6.4,
                      children: actions!,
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

/// One .pf-sample: the title, then the before/after pair (or the one photo),
/// each opening the viewer.
class _WpWorkSampleCard extends StatelessWidget {
  const _WpWorkSampleCard({
    required this.sample,
    required this.onOpen,
    this.actions,
    this.large = false,
  });

  final WorkSample sample;
  final VoidCallback onOpen;
  final List<Widget>? actions;

  /// The gallery's bigger photos.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final before = sample.beforeOrFallback;
    final after = sample.afterImageUrl;
    final pair = before.isNotEmpty && after.isNotEmpty;
    final single = before.isNotEmpty ? before : after;
    final title = sample.title.isEmpty ? 'Work sample' : sample.title;
    return Container(
      key: ValueKey('worker-sample-${sample.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: GawaGoColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: GawaGoColors.lineStrong),
      ),
      child: _WpColumn(
        gap: 8.8,
        children: [
          Text(title, style: _wpText(16, weight: FontWeight.w700)),
          if (pair)
            Row(
              children: [
                Expanded(
                  child: _WpSamplePhoto(
                    url: before,
                    tag: 'Before',
                    height: large ? 240 : 130,
                    semanticLabel: '$title (before)',
                    onTap: onOpen,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _WpSamplePhoto(
                    url: after,
                    tag: 'After',
                    height: large ? 240 : 130,
                    semanticLabel: '$title (after)',
                    onTap: onOpen,
                  ),
                ),
              ],
            )
          else if (single.isNotEmpty)
            _WpSamplePhoto(
              url: single,
              height: large ? 280 : 170,
              semanticLabel: title,
              onTap: onOpen,
            )
          else
            const _WpMuted('No photo'),
          if (actions != null)
            Wrap(spacing: 6.4, runSpacing: 6.4, children: actions!),
        ],
      ),
    );
  }
}

class _WpSamplePhoto extends StatelessWidget {
  const _WpSamplePhoto({
    required this.url,
    required this.height,
    required this.semanticLabel,
    required this.onTap,
    this.tag,
  });

  final String url;
  final double height;
  final String semanticLabel;
  final VoidCallback onTap;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Material(
            color: GawaGoColors.input,
            child: InkWell(
              onTap: onTap,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.network(
                    url,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                  if (tag != null)
                    Positioned(
                      left: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7.2,
                          vertical: 1.6,
                        ),
                        decoration: BoxDecoration(
                          color: tag == 'After'
                              ? GawaGoColors.leafDeep
                              : const Color(0xD91F2A19),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          tag!,
                          style: _wpText(
                            11.52,
                            weight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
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

/// A work sample opened full size: the before and after photos with their
/// labels, and Close.
class _WpSampleViewer extends StatelessWidget {
  const _WpSampleViewer({required this.sample});

  final WorkSample sample;

  static Future<void> show(BuildContext context, WorkSample sample) {
    return showDialog<void>(
      context: context,
      barrierColor: const Color(0xB3000000),
      builder: (_) => _WpSampleViewer(sample: sample),
    );
  }

  Widget _photo(String url, String? label) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 400),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Image.network(
              url,
              width: double.infinity,
              fit: label == null ? BoxFit.contain : BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox(
                height: 160,
                child: ColoredBox(color: GawaGoColors.input),
              ),
            ),
            if (label != null)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: label == 'After'
                      ? GawaGoColors.leafDeep
                      : const Color(0xFF212529),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  label,
                  style: _wpText(
                    18,
                    weight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final before = sample.beforeOrFallback;
    final after = sample.afterImageUrl;
    final pair = before.isNotEmpty && after.isNotEmpty;
    return _WpModal(
      title: sample.title.isEmpty ? 'Work sample' : sample.title,
      onClose: () => Navigator.pop(context),
      bodyPadding: const EdgeInsets.all(24),
      body: pair
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _photo(before, 'Before'),
                const SizedBox(height: 24),
                _photo(after, 'After'),
              ],
            )
          : _photo(before.isNotEmpty ? before : after, null),
      actions: [
        _wpButtonWidget(
          'Close',
          tone: _WpTone.secondary,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}

/// "View More": every certificate and work sample on one page, the photos
/// larger.
class _WpPortfolioGallery extends StatelessWidget {
  const _WpPortfolioGallery({required this.portfolio});

  final WorkerPortfolio portfolio;

  @override
  Widget build(BuildContext context) {
    final heading = _wpText(
      21.5,
      family: GawaGoColors.fontHeading,
      weight: FontWeight.w700,
      height: 1.2,
    );
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Portfolio Gallery',
                      style: _wpText(
                        24.5,
                        family: GawaGoColors.fontHeading,
                        weight: FontWeight.w500,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
                _wpButtonWidget(
                  'Close',
                  tone: _WpTone.secondary,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text('Certifications', style: heading),
            const SizedBox(height: 16),
            if (portfolio.certifications.isEmpty)
              const _WpEmpty('No certifications added yet.')
            else
              _WpColumn(
                gap: 13.6,
                children: [
                  for (final certificate in portfolio.certifications)
                    _WpCertificateCard(certificate: certificate),
                ],
              ),
            const SizedBox(height: 48),
            Text('Work Samples', style: heading),
            const SizedBox(height: 24),
            if (portfolio.workSamples.isEmpty)
              const _WpEmpty('No work samples added yet.')
            else
              _WpColumn(
                gap: 13.6,
                children: [
                  for (final sample in portfolio.workSamples)
                    _WpWorkSampleCard(
                      sample: sample,
                      large: true,
                      onOpen: () => _WpSampleViewer.show(context, sample),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
