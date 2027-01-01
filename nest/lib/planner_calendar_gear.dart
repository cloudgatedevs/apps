part of 'planner.dart';

class _Sport {
  _Sport(this.name, String terms, this.icon, this.gear)
    : match = RegExp('\\b(?:$terms)\\b', caseSensitive: false);
  final String name;
  final RegExp match;
  final IconData icon;
  final String gear;
}

// The planner can recognise text from imported or assistant-created entries.
// These suggestions are derived locally and never add tasks to a family's plan.
final _rugby = _Sport(
  'Rugby',
  'rugby',
  Icons.sports_rugby_rounded,
  'Boots, mouthguard, jersey, shorts, long socks and water',
);
final _swimming = _Sport(
  'Swimming',
  'swim|swimming|swimathon|swimwear',
  Icons.pool_rounded,
  'Swimsuit, goggles, cap, towel, dry clothes and water',
);
final _kit = _Sport(
  'Sports',
  'sports kit|sports day|pe kit',
  Icons.backpack_rounded,
  'Team kit, shoes, socks, towel and water',
);
final _sports = [
  _rugby,
  _swimming,
  _Sport(
    'Soccer',
    'soccer|football|futsal',
    Icons.sports_soccer_rounded,
    'Boots, shin guards, long socks, team shirt, shorts and water',
  ),
  _Sport(
    'Hockey',
    'hockey',
    Icons.sports_hockey_rounded,
    'Hockey stick, shin guards, mouthguard, team kit, shoes and water',
  ),
  _Sport(
    'Netball',
    'netball',
    Icons.sports_basketball_rounded,
    'Court shoes, team kit, bib, hair ties and water',
  ),
  _Sport(
    'Cricket',
    'cricket',
    Icons.sports_cricket_rounded,
    'Bat, pads, gloves, helmet, whites, cap and water',
  ),
  _Sport(
    'Tennis',
    'tennis',
    Icons.sports_tennis_rounded,
    'Racket, tennis shoes, balls, cap and water',
  ),
  _Sport(
    'Basketball',
    'basketball',
    Icons.sports_basketball_rounded,
    'Court shoes, team jersey, shorts, towel and water',
  ),
  _Sport(
    'Volleyball',
    'volleyball',
    Icons.sports_volleyball_rounded,
    'Court shoes, knee pads, team kit and water',
  ),
  _Sport(
    'Athletics',
    'athletics|cross country|cross-country|track and field|running',
    Icons.directions_run_rounded,
    'Running shoes, team vest, shorts, warm layer and water',
  ),
  _kit,
];

_Sport? _sportFor(Json event) {
  if (event['kind'] == 'swim') return _swimming;
  if (event['kind'] == 'rugby') return _rugby;
  for (final sport in _sports) {
    if (sport.match.hasMatch(event['title'])) return sport;
  }
  return event['kind'] == 'kit' ? _kit : null;
}

class _Packing {
  const _Packing(this.event, this.sport, this.day);
  final Json event;
  final _Sport sport;
  final String day;
}

extension _GearSchedule on _Reminders {
  List<_Packing> get packing {
    final start = dayKey(now),
        tomorrow = dayKey(_shift(now, 1)),
        last = dayKey(_shift(now, 6));
    final result = <_Packing>[];
    for (final e in due.followedBy(upcoming)) {
      final String key = e['day'];
      if (key.compareTo(last) > 0) break;
      final sport = _sportFor(e);
      if (sport != null) {
        final label = key == start
            ? 'Today'
            : key == tomorrow
            ? 'Tomorrow'
            : _day(DateTime.parse(key));
        result.add(_Packing(e, sport, label));
      }
    }
    return result;
  }

  // Compare wall-clock minutes to support the final half hour before midnight.
  Json? get soon {
    if (upcoming.isEmpty) return null;
    final e = upcoming.first;
    final deadline = DateTime.parse("${e['day']}T${e['time']}:00Z");
    final minute = DateTime.utc(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
    );
    return deadline.difference(minute).inMinutes <= 30 ? e : null;
  }
}

extension _GearUI on _PlannerState {
  Widget _liveReminders() => ValueListenableBuilder(
    valueListenable: clock,
    builder: (ctx, now, _) {
      final list = _Reminders(personalEvents, now);
      final upcoming = list.due.firstOrNull ?? list.soon;
      final gear = list.packing
          .where((entry) => entry.day == 'Today' || entry.day == 'Tomorrow')
          .firstOrNull;
      if (upcoming == null && gear == null) return const SizedBox.shrink();
      final urgent = list.due.isNotEmpty;
      final color = urgent ? _danger : _purple;
      final next = upcoming != null
          ? '${urgent ? 'Due now' : 'Due soon'} · ${name(upcoming['who'])} · ${upcoming['title']} at ${upcoming['time']}'
          : '';
      final pack = gear != null
          ? '${gear.day == 'Today' ? 'Gear today' : 'Pack for tomorrow'} · ${name(gear.event['who'])} · ${gear.sport.name}'
          : '';
      return Semantics(
        liveRegion: true,
        child: Material(
          color: urgent ? const Color(0xffffedf0) : _pale,
          child: InkWell(
            onTap: reminders,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        upcoming == null
                            ? Icons.backpack_rounded
                            : Icons.alarm_rounded,
                        color: color,
                        size: 23,
                      ),
                      _pad,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'In-app reminders',
                              style: _type(12, color: color, weight: 700),
                            ),
                            if (upcoming != null)
                              Text(
                                next,
                                style: _type(15, weight: 700),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            if (gear != null)
                              Text(
                                pack,
                                style: _type(15, weight: 700),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: _muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _sportsWeek() => ValueListenableBuilder(
    valueListenable: clock,
    builder: (ctx, now, _) => _sportsSummary(_Reminders(events, now)),
  );
  Widget _sportsSummary(_Reminders list, {_PanelState? parent}) {
    final entries = list.packing;
    if (entries.isEmpty) return const SizedBox.shrink();
    Widget row(_Packing gear) {
      final e = gear.event;
      final title = '${gear.sport.name} · ${name(e['who'])}';
      final reminder = gear.day == 'Tomorrow'
          ? 'Pack today'
          : gear.day == 'Today'
          ? 'Check gear today'
          : 'Suggested gear';
      return _tile(
        _icon(gear.sport.icon),
        title,
        () {
          parent?.close();
          eventDetails(e);
        },
        subtitle: '${gear.day} at ${e['time']} · ${e['title']}',
        outlineOnFocus: true,
        below: _detail('$reminder · ${gear.sport.gear}', color: _purple),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: _box([
        Text('Upcoming sports', style: _type(20, weight: 800)),
        _tiny,
        // Packing is a live reminder window even when browsing another week.
        _detail(
          'Next 7 days from today · ${_day(list.now, 'd MMM y')} – '
          '${_day(_shift(list.now, 6), 'd MMM y')}\nIn-app reminders only',
        ),
        for (final gear in entries.take(3)) row(gear),
        if (entries.length > 3)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              '${entries.length - 3} more to pack for',
              style: _type(16, color: _purple),
            ),
            children: [for (final gear in entries.skip(3)) row(gear)],
          ),
      ]),
    );
  }
}
