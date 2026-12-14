// What the landing page and the About Us page say about GawaGo. Every line
// here describes a rule the app really enforces (AGENTS.md), so the page
// never promises something the product doesn't do.
import { SKILLS, OTHER_SKILL } from "../constants/appConstants";

export const CONTACT = {
  email: "gawago10@gmail.com",
  phone: "0999 441 7735",
  phoneHref: "tel:+639994417735",
  place: "Tayabas City, Quezon",
};

export const MISSION =
  "To connect households in Tayabas City with verified domestic helpers and skilled workers through fair, transparent and safe hiring.";
export const VISION =
  "A Tayabas City where every household finds trusted help nearby and every worker finds fair, steady work.";

// The For households / For workers sections: a checklist on the left, and on
// the right a map of Tayabas City showing the search radius. The illustration
// is only a picture (the dots are not real people or jobs).
export const AUDIENCES = {
  households: {
    eyebrow: "For households",
    headline: "Hiring help, in four steps",
    lead: "Post a job, choose who to hire, and keep a record of the work.",
    rows: [
      { title: "Post your job", text: "Say what you need: the pay, the dates and hours, and the qualifications you are looking for." },
      { title: "See matched workers", text: "Workers near your job whose skills fit, on a map, within the distance you choose." },
      { title: "Choose and hire", text: "Compare the applicants and read their offers or counter offers. You make the final choice." },
      { title: "Mark it done and review", text: "Mark the job done and rate the worker. Your employer record is yours to download as CSV or PDF." },
    ],
    cta: "Post a Job",
    otherLabel: "Looking for work? See the worker's steps",
    mapEyebrow: "You choose the distance",
    mapText: "Only workers inside your search radius are matched to your job.",
    pin: "H",
    dotShape: "circle",
    legend: "Workers inside your distance",
    mapLabel: "Tayabas City with a search radius around a household",
  },
  workers: {
    eyebrow: "For workers",
    headline: "Finding work, in four steps",
    lead: "Find jobs near you, apply, and build your reputation.",
    rows: [
      { title: "Set up your profile", text: "Add your skills, your rate and your pin on the map, and send an ID so you can be verified." },
      { title: "Find jobs near you", text: "On a list or a map, narrowed by how far you are willing to travel." },
      { title: "Apply or accept an invitation", text: "Suggest a different rate or start date if you need to." },
      { title: "Do the work and confirm it", text: "Confirm it is finished with a note, photos or a short video. Every review builds your rating." },
    ],
    cta: "Find Work",
    otherLabel: "Need help at home? See the household's steps",
    mapEyebrow: "You choose how far to look",
    mapText: "Your search radius is measured from your own pin on the map.",
    pin: "W",
    dotShape: "square",
    legend: "Jobs inside your distance",
    mapLabel: "Tayabas City with a search radius around a worker",
  },
};

export const RADIUS_CHIPS = ["1 km", "2 km", "5 km", "10 km", "All"];

// `icon` names a path in LandingIcon.
export const TRUST_POINTS = [
  {
    icon: "shield",
    title: "Verified accounts",
    short: "Workers and households submit an ID for review before they can post, apply or hire.",
    text: "Workers and households submit an ID for review before they can post, apply or hire. Approved certificates are shown on a worker's profile.",
  },
  {
    icon: "pin",
    title: "Tayabas City only",
    short: "Every worker and job site is pinned inside the city, so help is always close by.",
    text: "Every worker and job site is pinned on a map inside the city. Signed-out visitors only see an approximate job location.",
  },
  {
    icon: "lock",
    title: "Your contact details stay private",
    short: "A household's phone number and email are hidden until that worker is hired.",
    text: "A household's phone number and email are hidden until that worker is hired.",
  },
  {
    icon: "star",
    title: "A fair reputation",
    short: "Only a finished job can be reviewed, on quality, punctuality, communication and professionalism.",
    text: "Only a finished job can be reviewed, and reviews rate quality, punctuality, communication and professionalism.",
  },
  {
    icon: "flag",
    title: "Confidential complaints",
    short: "Only administrators read a complaint, and the person named is never notified.",
    text: "A complaint needs a hire and a started job. Only administrators read it, and the person named is never notified.",
  },
  {
    icon: "check",
    title: "You decide",
    short: "Smart Matching only suggests workers. The household makes the final choice.",
    text: "Smart Matching only suggests workers. The household reads the offers and makes the final choice.",
  },
];

// The Services menu splits the shared skill catalog in two: the first seven
// skills are household help, the rest are skilled trades.
const CATALOG = SKILLS.filter((skill) => skill !== OTHER_SKILL);
export const SERVICE_GROUPS = [
  { title: "Household help", items: CATALOG.slice(0, 7) },
  { title: "Skilled trades", items: CATALOG.slice(7) },
];
// What each service covers, in plain words (shown on the Services page).
export const SERVICE_INFO = {
  "House Cleaning": "Sweeping, mopping, dusting and tidying rooms, kitchens and bathrooms.",
  Laundry: "Washing, drying, ironing and folding clothes and linens.",
  Cooking: "Preparing daily meals and packed food, and keeping the kitchen clean.",
  Childcare: "Looking after children at home, from meals and play to homework help.",
  "Elder Care": "Caring for older family members at home: daily needs, company and reminders.",
  Gardening: "Watering, weeding, trimming and keeping yards and plants in shape.",
  Driving: "A driver for family errands, school runs and trips around the city.",
  "Electrical Work": "Wiring, outlets, switches and lights, and fixing electrical faults.",
  Plumbing: "Fixing leaks, clogged drains, faucets, pipes and other water fixtures.",
  Carpentry: "Building and repairing doors, cabinets, shelves and other woodwork.",
  Painting: "Painting walls, ceilings, gates and fences, indoors and out.",
  "Aircon Repair": "Cleaning, servicing and repairing air-conditioning units.",
  Welding: "Metal work such as gates, grills and railings, and repairs.",
};
