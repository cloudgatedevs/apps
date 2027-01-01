part of 'store.dart';

// Read the date first. Capture a year-like prefix even if unsupported, so
// its month and day can never be reinterpreted as a yearless fixture.
final _fixtureDate = RegExp(
  r'\b(?:(\d{3,})[ /.-]+(\d{1,2})[ /.-]+(\d{1,2})|'
  r'(\d{1,2})[ /.-]+([a-z]{3,9}|\d{1,2}))\b',
  caseSensitive: false,
);
final _iso = RegExp(r'^20\d{2}-\d\d-\d\d$');
// Match the entire optional year and clock immediately after the date.
// Searching for a later clock would turn 24:10:15 into 10:15.
final _clock = RegExp(
  r'^\.?(?:[ /.,-]+(20\d\d|\d\d))?(?:[\s|,;–]|-(?!\d))+(?:at\s+)?'
  r'([01]?\d|2[0-3])[:h.]([0-5]\d)(?:\s*([ap])\.?m\.?)?(?!\w)',
  caseSensitive: false,
);
// Only local wall times are supported. A separate clock modifier column
// must not be stripped into a venue (or change 01:30 PM into 01:30).
// Keep ordinary names such as "PM Academy" and "Team Z" intact.
final _clockSuffix = RegExp(
  r'^(?:[:.]\d|\s*(?:utc|gmt|z)\b|'
  r'[\s|,;]*(?:(?:utc|gmt)?[+-]\d{1,2}(?::?\d\d)?\b|'
  r'(?:utc|gmt|z|[ap]\.?m\.?)\s*(?:[|,;]|$)))',
  caseSensitive: false,
);
const _months = [
  'january',
  'february',
  'march',
  'april',
  'may',
  'june',
  'july',
  'august',
  'september',
  'october',
  'november',
  'december',
];

List<Json> parseFixtures(String text, String who, int year) {
  if (text.length > 500000)
    throw const FormatException('Choose a shorter schedule.');
  final out = <Json>[], seen = <String>{};
  for (final line in const LineSplitter().convert(text)) {
    final date = _fixtureDate.firstMatch(line);
    if (date == null) continue;
    final iso = date[1] != null;
    if (iso && !_iso.hasMatch(date[0]!)) continue;
    final rest = line.substring(date.end);
    final clock = _clock.firstMatch(rest);
    if (clock == null || (iso && clock[1] != null)) continue;
    final suffix = rest.substring(clock.end);
    if (_clockSuffix.hasMatch(suffix)) continue;
    final day = int.parse((date[3] ?? date[4])!);
    final mon = (date[2] ?? date[5])!.toLowerCase();
    final month =
        int.tryParse(mon) ??
        _months.indexWhere(
              (m) =>
                  m == mon ||
                  m.substring(0, 3) == mon ||
                  (m == 'september' && mon == 'sept'),
            ) +
            1;
    final digits = date[1] ?? clock[1];
    final y = digits == null
        ? year
        : int.parse(digits) + (digits.length == 2 ? 2000 : 0);
    if (month < 1 ||
        month > 12 ||
        day < 1 ||
        day > DateTime.utc(y, month + 1, 0).day)
      continue;
    var hour = int.parse(clock[2]!);
    if (clock[4] != null) {
      if (hour < 1 || hour > 12) continue;
      hour = hour % 12 + (clock[4]!.toLowerCase() == 'p' ? 12 : 0);
    }
    final key = dayKey(DateTime.utc(y, month, day));
    final time = _two(hour) + ':' + clock[3]!;
    final venue = suffix.replaceFirst(RegExp(r'^[\s|,–-]+'), '').trim();
    final problem = plannerTextProblem(venue, 180, 'each venue');
    if (problem != null) throw FormatException(problem);
    if (!seen.add(key + ' ' + time + ' ' + venue.toLowerCase())) continue;
    out.add(<String, dynamic>{
      'id': newId(),
      'who': who,
      'day': key,
      'time': time,
      'title': 'Rugby match',
      'place': venue,
      'kind': 'rugby',
      'done': false,
      'source': 'Fixture import',
    });
    if (out.length > 200)
      throw const FormatException('Review up to 200 dates at once.');
  }
  out.sort(
    (a, b) => ('${a["day"]}${a["time"]}').compareTo('${b["day"]}${b["time"]}'),
  );
  return out;
}
