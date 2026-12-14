import '../constants/gawago_options.dart';

/// What the landing page and the About Us screens say about GawaGo: the
/// website's `landingContent.js`, line for line. Every line describes a rule
/// the app really enforces (AGENTS.md).
class LandingContact {
  const LandingContact._();

  static const email = 'gawago10@gmail.com';
  static const phone = '0999 441 7735';
  static const phoneUri = 'tel:+639994417735';
  static const place = 'Tayabas City, Quezon';
}

const landingMission =
    'To connect households in Tayabas City with verified domestic helpers '
    'and skilled workers through fair, transparent and safe hiring.';
const landingVision =
    'A Tayabas City where every household finds trusted help nearby and '
    'every worker finds fair, steady work.';

/// The About menu's items; each one opens "Who we are".
const aboutMenuItems = ['Who we are', 'Mission & Vision', 'Where we serve'];

/// One side of How it works: a checklist, and the search-radius picture.
class LandingAudience {
  const LandingAudience({
    required this.eyebrow,
    required this.headline,
    required this.lead,
    required this.rows,
    required this.cta,
    required this.otherLabel,
    required this.mapEyebrow,
    required this.mapText,
    required this.pin,
    required this.squareDots,
    required this.legend,
    required this.mapLabel,
  });

  final String eyebrow;
  final String headline;
  final String lead;
  final List<(String, String)> rows;
  final String cta;
  final String otherLabel;
  final String mapEyebrow;
  final String mapText;
  final String pin;
  final bool squareDots;
  final String legend;
  final String mapLabel;
}

const householdAudience = LandingAudience(
  eyebrow: 'For households',
  headline: 'Hiring help, in four steps',
  lead: 'Post a job, choose who to hire, and keep a record of the work.',
  rows: [
    (
      'Post your job',
      'Say what you need: the pay, the dates and hours, and the '
          'qualifications you are looking for.',
    ),
    (
      'See matched workers',
      'Workers near your job whose skills fit, on a map, within the '
          'distance you choose.',
    ),
    (
      'Choose and hire',
      'Compare the applicants and read their offers or counter offers. You '
          'make the final choice.',
    ),
    (
      'Mark it done and review',
      'Mark the job done and rate the worker. Your employer record is yours '
          'to download as CSV or PDF.',
    ),
  ],
  cta: 'Post a Job',
  otherLabel: "Looking for work? See the worker's steps",
  mapEyebrow: 'You choose the distance',
  mapText: 'Only workers inside your search radius are matched to your job.',
  pin: 'H',
  squareDots: false,
  legend: 'Workers inside your distance',
  mapLabel: 'Tayabas City with a search radius around a household',
);

const workerAudience = LandingAudience(
  eyebrow: 'For workers',
  headline: 'Finding work, in four steps',
  lead: 'Find jobs near you, apply, and build your reputation.',
  rows: [
    (
      'Set up your profile',
      'Add your skills, your rate and your pin on the map, and send an ID '
          'so you can be verified.',
    ),
    (
      'Find jobs near you',
      'On a list or a map, narrowed by how far you are willing to travel.',
    ),
    (
      'Apply or accept an invitation',
      'Suggest a different rate or start date if you need to.',
    ),
    (
      'Do the work and confirm it',
      'Confirm it is finished with a note, photos or a short video. Every '
          'review builds your rating.',
    ),
  ],
  cta: 'Find Work',
  otherLabel: "Need help at home? See the household's steps",
  mapEyebrow: 'You choose how far to look',
  mapText: 'Your search radius is measured from your own pin on the map.',
  pin: 'W',
  squareDots: true,
  legend: 'Jobs inside your distance',
  mapLabel: 'Tayabas City with a search radius around a worker',
);

const landingRadiusChips = ['1 km', '2 km', '5 km', '10 km', 'All'];

/// A trust rule: [icon] names a [LandingIcons] glyph.
class LandingTrustPoint {
  const LandingTrustPoint(this.icon, this.title, this.short, this.text);

  final String icon;
  final String title;
  final String short;
  final String text;
}

const landingTrustPoints = [
  LandingTrustPoint(
    'shield',
    'Verified accounts',
    'Workers and households submit an ID for review before they can post, '
        'apply or hire.',
    'Workers and households submit an ID for review before they can post, '
        "apply or hire. Approved certificates are shown on a worker's "
        'profile.',
  ),
  LandingTrustPoint(
    'pin',
    'Tayabas City only',
    'Every worker and job site is pinned inside the city, so help is always '
        'close by.',
    'Every worker and job site is pinned on a map inside the city. '
        'Signed-out visitors only see an approximate job location.',
  ),
  LandingTrustPoint(
    'lock',
    'Your contact details stay private',
    "A household's phone number and email are hidden until that worker is "
        'hired.',
    "A household's phone number and email are hidden until that worker is "
        'hired.',
  ),
  LandingTrustPoint(
    'star',
    'A fair reputation',
    'Only a finished job can be reviewed, on quality, punctuality, '
        'communication and professionalism.',
    'Only a finished job can be reviewed, and reviews rate quality, '
        'punctuality, communication and professionalism.',
  ),
  LandingTrustPoint(
    'flag',
    'Confidential complaints',
    'Only administrators read a complaint, and the person named is never '
        'notified.',
    'A complaint needs a hire and a started job. Only administrators read '
        'it, and the person named is never notified.',
  ),
  LandingTrustPoint(
    'check',
    'You decide',
    'Smart Matching only suggests workers. The household makes the final '
        'choice.',
    'Smart Matching only suggests workers. The household reads the offers '
        'and makes the final choice.',
  ),
];

/// The four cards under the landing hero (the website shows these four).
List<LandingTrustPoint> get landingTrustStripPoints => [
  landingTrustPoints[0],
  landingTrustPoints[1],
  landingTrustPoints[3],
  landingTrustPoints[4],
];

/// The Services menu splits the shared skill catalog in two: the first seven
/// skills are household help, the rest are skilled trades.
final List<String> _catalog = gawagoSkills
    .where((skill) => skill != gawagoOtherSkill)
    .toList();
final List<(String, List<String>)> landingServiceGroups = [
  ('Household help', _catalog.take(7).toList()),
  ('Skilled trades', _catalog.skip(7).toList()),
];

/// What each service covers, in plain words.
const landingServiceInfo = {
  'House Cleaning':
      'Sweeping, mopping, dusting and tidying rooms, kitchens and bathrooms.',
  'Laundry': 'Washing, drying, ironing and folding clothes and linens.',
  'Cooking':
      'Preparing daily meals and packed food, and keeping the kitchen clean.',
  'Childcare':
      'Looking after children at home, from meals and play to homework help.',
  'Elder Care':
      'Caring for older family members at home: daily needs, company and '
      'reminders.',
  'Gardening':
      'Watering, weeding, trimming and keeping yards and plants in shape.',
  'Driving':
      'A driver for family errands, school runs and trips around the '
      'city.',
  'Electrical Work':
      'Wiring, outlets, switches and lights, and fixing electrical faults.',
  'Plumbing':
      'Fixing leaks, clogged drains, faucets, pipes and other water fixtures.',
  'Carpentry':
      'Building and repairing doors, cabinets, shelves and other '
      'woodwork.',
  'Painting': 'Painting walls, ceilings, gates and fences, indoors and out.',
  'Aircon Repair': 'Cleaning, servicing and repairing air-conditioning units.',
  'Welding': 'Metal work such as gates, grills and railings, and repairs.',
};
