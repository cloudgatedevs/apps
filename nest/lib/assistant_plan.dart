part of 'store.dart';

/// Parse a draft only. Never execute instructions from an uploaded document.
Json prepareAssistantPlan(
  Json source,
  String raw, {
  String defaultDeckProfileId = '',
}) {
  if (raw.length > 400000)
    throw const FormatException('Choose a smaller plan.');
  Never bad(String why) => throw FormatException(why);
  final input = raw
      .trim()
      .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
      .replaceFirst(RegExp(r'```\s*$'), '');
  if (input.trim().isEmpty) bad('Paste JSON before previewing.');
  final dynamic data;
  try {
    data = jsonDecode(input);
  } on FormatException {
    // Dart web can put a raw JS SyntaxError in a source-less exception.
    bad('Check the JSON and paste the complete response, then try again.');
  }

  void shape(dynamic row, List<String> fields) {
    if (row is! Json || row.keys.any((k) => !fields.contains(k)))
      bad('Use only the fields in the example.');
  }

  String text(dynamic value, int limit, {bool required = true}) {
    if (value is! String ||
        plannerTextProblem(value.trim(), limit, 'the entry') != null ||
        (required && value.trim().isEmpty))
      bad('Check each entry and its length.');
    return value.trim();
  }

  List items(dynamic value, int limit) {
    if (value is! List || value.isEmpty || value.length > limit)
      bad('Use between 1 and $limit items.');
    return value;
  }

  String person(Json row) {
    final s = text(row['who'] ?? '', 60, required: false).toLowerCase();
    if (s == '' || s == 'everyone') return '';
    final matches = (source['people'] as List).where(
      (m) => m['name'].toString().trim().toLowerCase() == s,
    );
    if (matches.length != 1)
      bad('Use a unique name from Family or leave who blank for everyone.');
    return matches.single['id'];
  }

  final obj = data is Json && data.containsKey('cards')
      ? {
          'decks': [data],
        }
      : data;
  shape(obj, ['events', 'lists', 'decks']);
  final result = clonePlan(source);
  var additions = 0;
  for (final k in ['events', 'lists', 'decks']) {
    if (!obj.containsKey(k)) continue;
    if (obj[k] is List && (obj[k] as List).isEmpty) continue;
    final dest = result[k == 'events' ? 'pending' : k] as List;
    for (final row in items(obj[k], k == 'events' ? 200 : 100)) {
      if (k == 'events') {
        shape(row, ['title', 'who', 'place', 'note', 'time', 'day', 'kind']);
        final day = text(row['day'], 10), time = text(row['time'], 5);
        final date = DateTime.tryParse('${day}T00:00:00Z');
        final kind = row['kind'] ?? 'event';
        if (!RegExp(r'^20\d\d-\d\d-\d\d$').hasMatch(day) ||
            date == null ||
            dayKey(date) != day ||
            !RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(time) ||
            !['event', 'task', 'rugby'].contains(kind))
          bad('Check the date, time and type of each plan.');
        final title = row['title'];
        if (title is! String) bad('Give this entry a title.');
        final problem = eventTitleProblem(title);
        if (problem != null) bad(problem);
        final e = <String, dynamic>{
          'id': newId(),
          'who': person(row),
          'day': day,
          'time': time,
          'title': title.trim(),
          'kind': kind,
          'place': text(row['place'] ?? '', 180, required: false),
          'note': text(row['note'] ?? '', 1500, required: false),
          'done': false,
          'source': 'Assistant import',
        };
        if ([...dest, ...result['events'] as List].any(
          (v) =>
              sameEvent(v, e) &&
              v['place'] == e['place'] &&
              (v['note'] ?? '') == e['note'] &&
              v['kind'] == kind,
        ))
          continue;
        dest.add(e);
      } else {
        final isDeck = k == 'decks';
        shape(row, ['name', 'who', if (isDeck) 'cards' else 'items']);
        final name = text(row['name'], 120);
        // Only an omitted exam assignee can inherit the visible profile.
        // Explicit member names and shared decks keep their original scope.
        final who = isDeck && !row.containsKey('who')
            ? defaultDeckProfileId
            : person(row);
        if (who != '' && !(source['people'] as List).any((p) => p['id'] == who))
          bad('Choose a current family member.');
        if (dest.any(
          (r) =>
              r['who'] == who &&
              r['name'].toString().toLowerCase() == name.toLowerCase(),
        ))
          bad(
            'A list or deck with this name already exists. Rename the new one.',
          );
        final group = <String, dynamic>{
          'id': newId(),
          'name': name,
          'who': who,
        };
        if (isDeck) {
          group['cards'] = items(row['cards'], 200).map<Json>((c) {
            shape(c, ['front', 'back']);
            return {
              'front': text(c['front'], 1000),
              'back': text(c['back'], 1000),
            };
          }).toList();
        } else {
          group['tasks'] = items(
            row['items'],
            100,
          ).map<Json>((s) => {'text': text(s, 240), 'done': false}).toList();
        }
        dest.add(group);
      }
      if (dest.length > (k == 'events' ? 200 : 100))
        bad('Make space in the planner before importing.');
      additions++;
    }
  }
  if (additions == 0) bad('No new items to import.');
  return result;
}
