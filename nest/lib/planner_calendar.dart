part of 'planner.dart';

const _calendarCapacity = 1500;

enum CalendarRepeat {
  once('Does not repeat'),
  daily('Daily'),
  weekly('Weekly'),
  fortnightly('Every two weeks'),
  monthly('Monthly');

  const CalendarRepeat(this.label);
  final String label;

  /// Calculate from the original day each time. A January 31 series visits
  /// the last day of February, then March 31, even in a leap year.
  DateTime date(DateTime start, int index) {
    // A stored date is a civil label. Keep UTC anchors in UTC so even a
    // device whose local zone skipped a day cannot alter the saved series.
    final make = start.isUtc ? DateTime.utc : DateTime.new;
    if (this == monthly) {
      final first = make(start.year, start.month + index);
      final last = DateUtils.getDaysInMonth(first.year, first.month);
      return make(first.year, first.month, start.day > last ? last : start.day);
    }
    final days = switch (this) {
      daily => 1,
      weekly => 7,
      fortnightly => 14,
      _ => 0,
    };
    return make(start.year, start.month, start.day + index * days);
  }
}

class _Schedule {
  // The store can publish a successful save before the sheet animates out.
  // Only exclude entries this editor just generated from its own preview.
  Set<String> _submitted = {};
  CalendarRepeat frequency = CalendarRepeat.once;
  String total = '4';
  bool get repeats => frequency != CalendarRepeat.once;
  bool get validDigits => RegExp(r'^[0-9]{1,4}$').hasMatch(total);
  int get count => repeats ? (validDigits ? int.parse(total) : 0) : 1;
  String? validate(DateTime start, int available) {
    if (available <= 0)
      return 'This calendar is full. Remove an old event to make space.';
    if (repeats && total.isNotEmpty && !validDigits)
      return 'Use 1 to 4 digits for the number of dates.';
    if (repeats && count < 2)
      return 'Enter at least 2 dates, including the first one.';
    if (count > available)
      return 'There is room for ${_count(available, 'more date')}. Choose fewer dates or remove older plans.';
    if (repeats && frequency.date(start, count - 1).year > 2099)
      return 'Choose a series that ends by 31 December 2099.';
    return null;
  }

  List<Widget> controls(
    _PanelState p,
    Json e,
    List<Json> events,
    bool sharedList,
  ) {
    final start = DateTime.parse("${e['day']}T00:00:00Z");
    final existing = _submitted.isEmpty
        ? events
        : events.where((other) => !_submitted.contains(other['id'])).toList();
    final error = validate(start, _calendarCapacity - existing.length);
    final dates = error == null && repeats
        ? List.generate(count, (i) => dayKey(frequency.date(start, i))).toSet()
        : <String>{};
    final collisions =
        existing
            .where(
              (other) =>
                  other['done'] != true &&
                  other['time'] == e['time'] &&
                  dates.contains(other['day']) &&
                  other['day'] != e['day'],
            )
            .map((other) => other['day'] as String)
            .toSet()
            .toList()
          ..sort();
    return [
      _select('Repeat', frequency.name, {
        for (final value in CalendarRepeat.values) value.name: value.label,
      }, (v) => p.update(() => frequency = CalendarRepeat.values.byName(v))),
      if (repeats) ...[
        _gap,
        Row(
          children: [
            SizedBox(
              width: 108,
              child: TextFormField(
                key: const ValueKey('calendar-count'),
                initialValue: total,
                autovalidateMode: AutovalidateMode.disabled,
                keyboardType: TextInputType.number,
                onChanged: (value) => p.update(() => total = value),
                decoration: _decoration('Dates'),
                style: _type(17),
              ),
            ),
            _pad,
            Expanded(
              child: _detail(
                error ??
                    '${_day(start, 'd MMM y')} – ${_day(frequency.date(start, count - 1), 'd MMM y')}',
                color: error == null ? _ink : _danger,
              ),
            ),
          ],
        ),
        _tiny,
        _detail(
          'Includes the first date. Edit or delete each date separately.${frequency == CalendarRepeat.monthly && start.day > 28 ? ' Shorter months use their last day.' : ''}',
        ),
        if (sharedList) ...[
          _tiny,
          _tip(
            'All dates share this checklist. Completing it marks every linked date complete.',
          ),
        ],
        if (collisions.isNotEmpty) ...[
          _tiny,
          _tip(
            '${_count(collisions.length, 'other date')} at ${e['time']} also booked. Check ${_day(DateTime.parse(collisions.first))}${collisions.length > 1 ? ' and ${collisions.length - 1} more' : ''}.',
            warning: true,
          ),
        ],
      ],
    ];
  }

  /// The workflow stores independent calendar entries. Build and validate the
  /// entire batch against a cloned plan before the caller issues one save.
  String? append(List<Json> events, Json first) {
    final start = DateTime.parse("${first['day']}T00:00:00Z");
    final error = validate(start, _calendarCapacity - events.length);
    if (error != null) return error;
    final existingDays = {
      for (final e in events)
        if (e['who'] == first['who'] &&
            e['time'] == first['time'] &&
            e['title'].toString().trim().toLowerCase() ==
                first['title'].toString().trim().toLowerCase())
          e['day'],
    };
    final batch = <Json>[];
    final length = count;
    for (int i = 0; i < length; i++) {
      final date = frequency.date(start, i);
      final key = dayKey(date);
      if (!existingDays.add(key))
        return 'Already scheduled for ${_day(date, 'd MMM y')} at ${first['time']}. No dates were added.';
      batch.add({...first, 'day': key, if (i != 0) 'id': newId()});
    }
    events.addAll(batch);
    _submitted = {for (final entry in batch) entry['id'] as String};
    return null;
  }
}

class _Reminders {
  _Reminders(List<Json> events, this.now) {
    final minute = dayKey(now) + _day(now, 'HH:mm');
    for (final e in events) {
      if (e['done'] == true) continue;
      final comparison = '${e['day']}${e['time']}'.compareTo(minute);
      if (comparison == 0) {
        due.add(e);
      } else if (comparison > 0) {
        upcoming.add(e);
      } else if (_isTask(e)) {
        overdue.add(e);
      }
    }
  }
  static bool _isTask(Json e) =>
      const {'task', 'kit', 'study'}.contains(e['kind']) ||
      (e['listId'] ?? '') != '' ||
      (e['deckId'] ?? '') != '';
  final DateTime now;
  final List<Json> due = [], upcoming = [], overdue = [];
  String get summary => [
    if (due.isNotEmpty) '${due.length} due now',
    if (overdue.isNotEmpty) '${overdue.length} overdue',
    if (upcoming.isNotEmpty) '${upcoming.length} upcoming',
    if (due.isEmpty && overdue.isEmpty && upcoming.isEmpty) 'All caught up',
  ].join(' · ');

  String when(Json e) {
    final date = DateTime.parse(e['day']);
    final time = e['time'] as String;
    if (DateUtils.isSameDay(date, now)) {
      final parts = time.split(':');
      final minutes =
          60 * (int.parse(parts.first) - now.hour) +
          int.parse(parts.last) -
          now.minute;
      if (minutes == 0) return 'Due now · $time';
      if (minutes > 0 && minutes < 60) return 'In $minutes min · $time';
      return 'Today · $time';
    }
    if (e['day'] == dayKey(_shift(now, 1))) return 'Tomorrow · $time';
    if (e['day'] == dayKey(_shift(now, -1))) return 'Yesterday · $time';
    return '${_day(date, date.year == now.year ? 'EEE d MMM' : 'd MMM y')} · $time';
  }
}

extension _PlannerCalendar on _PlannerState {
  Widget _pushLink([_PanelState? parent]) => _tile(
    _icon(Icons.notifications_none_rounded),
    'Browser notifications',
    () {
      parent?.close();
      _pushSettings();
    },
    subtitle: 'Cloudgate alerts on this browser',
  );

  Future<void> _offerNotifications() async {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final actor = store.actorKey, home = store.householdId;
    try {
      final state = await store.loginPushOffer();
      if (mounted && actor == store.actorKey && home == store.householdId &&
          ModalRoute.of(context)?.isCurrent == true && state['offer'] == true) {
        _pushSettings(initial: state);
      }
    } on FormatException {
      // Notification setup is optional. Family always offers a manual retry.
    }
  }

  void _pushSettings({Json? initial}) {
    final actor = store.actorKey, home = store.householdId;
    Json? status = initial;
    var opened = initial != null;
    panel('Browser notifications', (p) {
      void check([bool? enable]) {
        if (!p.mounted ||
            p.running ||
            actor != store.actorKey ||
            home != store.householdId ||
            ModalRoute.of(p.context)?.isCurrent != true)
          return;
        p.run(() async {
          status = null;
          status = await store.browserPush(enable);
          return true;
        });
      }

      if (!opened) {
        opened = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => check());
      }
      final data = status;
      if (data == null) {
        return [
          if (p.error == null)
            _detail('Checking notifications…')
          else
            _button('Check again', check),
        ];
      }
      final supported =
          data['supported'] && data['permission'] != 'unsupported';
      final configured = data['configured'] == true;
      final blocked = data['permission'] == 'denied';
      final subscribed = data['subscribed'] == true;
      final enabled = data['enabled'] == true;
      final on =
          configured &&
          enabled &&
          subscribed &&
          data['permission'] == 'granted';
      final message = !supported
          ? 'This browser doesn’t support push notifications.'
          : blocked
          ? 'Notifications are blocked. Allow Nest in your browser’s site settings, then check again.'
          : on
          ? 'On for your account in this browser.'
          : subscribed
          ? 'This browser has a subscription. Delivery for your account is unconfirmed.'
          : 'Off in this browser.';
      return [
        _detail(
          configured
              ? 'Push service configured'
              : 'Push service not configured',
        ),
        _tiny,
        Semantics(liveRegion: true, child: _tip(message)),
        _gap,
        _detail(
          'Cloudgate alerts may appear on your lock screen. Turn them off before sharing this device. Scheduled reminders stay in Nest.',
        ),
        if (supported && configured && !blocked && !on) ...[
          _gap,
          _button('Turn on notifications', () => check(true)),
          if (initial != null)
            TextButton(onPressed: p.close, child: const Text('Not now')),
        ],
        if (subscribed || enabled) ...[
          _gap,
          _button(
            'Turn off notifications',
            () => check(false),
            secondary: true,
          ),
        ],
        TextButton(onPressed: check, child: const Text('Check again')),
      ];
    });
  }

  Widget _reminderLink([_PanelState? parent]) => ValueListenableBuilder(
    valueListenable: clock,
    builder: (ctx, now, _) {
      final list = _Reminders(personalEvents, now);
      return _tile(
        _icon(Icons.alarm_rounded, list.due.isEmpty ? _purple : _danger),
        'In-app reminders',
        () {
          parent?.close();
          reminders();
        },
        subtitle: list.summary,
        outlineOnFocus: true,
      );
    },
  );

  void reminders() {
    int maxRows = 12;
    panel(
      'In-app reminders',
      (p) => [
        _detail(
          'Times follow this device’s clock. ${_personal.isEmpty ? 'Showing the whole family.' : 'Showing ${name(_personal)} and shared plans.'}',
        ),
        if (store.canManagePush) _pushLink(p),
        _gap,
        ValueListenableBuilder(
          valueListenable: clock,
          builder: (ctx, now, _) {
            final list = _Reminders(personalEvents, now);
            List<Widget> section(
              String title,
              List<Json> entries,
              Color color,
              IconData icon,
            ) => entries.isEmpty
                ? []
                : [
                    Text(title, style: _type(20, weight: 800, color: color)),
                    for (final e in entries.take(maxRows)) ...[
                      Row(
                        children: [
                          Expanded(
                            child: _tile(
                              _icon(icon, color),
                              e['title'],
                              () {
                                p.close();
                                eventDetails(e);
                              },
                              subtitle: '${name(e['who'])} · ${list.when(e)}',
                              outlineOnFocus: true,
                              trailing: const SizedBox.shrink(),
                            ),
                          ),
                          IconButton(
                            style: _focusOutline,
                            tooltip: 'View ${e['title']} on calendar',
                            onPressed: () {
                              p.close();
                              go(
                                1,
                                date: DateTime.parse(e['day']),
                                person: _personal,
                              );
                            },
                            icon: const Icon(
                              Icons.calendar_today_outlined,
                              color: _purple,
                              size: 21,
                            ),
                          ),
                        ],
                      ),
                      _divider,
                    ],
                    if (entries.length > maxRows)
                      TextButton(
                        onPressed: () => p.update(() => maxRows += 12),
                        child: Text(
                          'More · ${entries.length - maxRows} remaining',
                        ),
                      ),
                    _gap,
                  ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...section('Due now', list.due, _danger, Icons.alarm_rounded),
                _sportsSummary(list, parent: p),
                ...section(
                  'Upcoming',
                  list.upcoming,
                  _purple,
                  Icons.schedule_rounded,
                ),
                ...section(
                  'Overdue tasks',
                  list.overdue.reversed.toList(),
                  _danger,
                  Icons.assignment_late_outlined,
                ),
                if (list.due.isEmpty &&
                    list.upcoming.isEmpty &&
                    list.overdue.isEmpty) ...[
                  _tip(
                    'You’re all caught up. Add a plan with a date and time to see it here.',
                  ),
                  _gap,
                ],
              ],
            );
          },
        ),
        _button('Add a task', () {
          p.close();
          editEvent(task: true, date: today, who: _personal);
        }, icon: Icons.add),
      ],
    );
  }

  Widget reminderCard() => ValueListenableBuilder(
    valueListenable: clock,
    builder: (ctx, now, _) {
      final list = _Reminders(personalEvents, now);
      final next = [...list.due, ...list.upcoming].take(3);
      return _box([
        InkWell(
          onTap: reminders,
          borderRadius: BorderRadius.circular(12),
          child: Row(
            children: [
              Expanded(child: _title('Coming up')),
              const Icon(Icons.alarm_rounded, color: _purple),
            ],
          ),
        ),
        _tiny,
        _detail(
          _personal.isEmpty
              ? 'In-app reminders for the family.'
              : 'In-app reminders for ${name(_personal)} and shared plans.',
        ),
        if (list.overdue.isNotEmpty) ...[
          _gap,
          InkWell(
            onTap: reminders,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: _danger.withValues(alpha: .07),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.assignment_late_outlined,
                    color: _danger,
                    size: 21,
                  ),
                  _pad,
                  Expanded(
                    child: Text(
                      _count(list.overdue.length, 'overdue task'),
                      style: _type(16, weight: 700, color: _danger),
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: _danger),
                ],
              ),
            ),
          ),
        ],
        if (next.isEmpty) ...[_gap, _detail('No upcoming plans.')],
        for (final e in next)
          _tile(
            _avatar(member(e['who']), size: 39),
            e['title'],
            () => eventDetails(e),
            subtitle: '${name(e['who'])} · ${list.when(e)}',
            color: list.due.contains(e) ? _danger : null,
          ),
        _gap,
        _button(
          'All reminders',
          reminders,
          secondary: true,
          icon: Icons.alarm_rounded,
        ),
      ]);
    },
  );

  void moveWeek(int offset) {
    final next = _shift(day, offset * 7);
    if (next.year >= 1900 && next.year <= 2099) change(() => day = next);
  }

  void moveMonth(int offset) {
    final next = CalendarRepeat.monthly.date(day, offset);
    if (next.year >= 1900 && next.year <= 2099) change(() => day = next);
  }

  Widget swipeDates(Widget child, {bool monthly = false}) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onHorizontalDragEnd: (details) {
      final speed = details.primaryVelocity ?? 0;
      if (speed.abs() < 100) return;
      (monthly ? moveMonth : moveWeek)(speed < 0 ? 1 : -1);
    },
    child: child,
  );

  Widget monthGrid() {
    final first = DateTime(day.year, day.month);
    final last = DateUtils.getDaysInMonth(day.year, day.month);
    final cells = ((first.weekday - 1 + last + 6) ~/ 7) * 7;
    final markers = <String, List<Color>>{};
    for (final e in events) {
      (markers[e['day']] ??= []).add(eventColor(e));
    }
    return swipeDates(
      Column(
        children: [
          Row(
            children: [
              for (final s in 'MTWTFSS'.split(''))
                Expanded(
                  child: Center(
                    child: Text(s, style: _type(14, color: _muted)),
                  ),
                ),
            ],
          ),
          _tiny,
          for (int i = 0; i < cells; i += 7)
            Row(
              children: [
                for (int j = i; j < i + 7; j++)
                  Expanded(
                    child: Builder(
                      builder: (ctx) {
                        final d = _shift(first, 1 - first.weekday + j);
                        final active = d == day;
                        final mark = markers[dayKey(d)] ?? [];
                        return Semantics(
                          label:
                              "${_day(d, 'EEEE d MMMM y')} · ${_count(mark.length, 'plan')}",
                          selected: active,
                          button: true,
                          child: InkWell(
                            onTap: () => change(() => day = d),
                            borderRadius: BorderRadius.circular(14),
                            child: _focusFrame(
                              ExcludeSemantics(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 7,
                                  ),
                                  margin: const EdgeInsets.all(1),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? _ink
                                        : d == today
                                        ? _pale
                                        : _white,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Column(
                                    children: [
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          '${d.day}',
                                          style: _type(
                                            17,
                                            weight: 700,
                                            color: active
                                                ? _white
                                                : d.month != day.month
                                                ? _muted
                                                : d == today
                                                ? _purple
                                                : _ink,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      SizedBox(
                                        height: 7,
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            for (final color in mark.take(3))
                                              Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 1,
                                                    ),
                                                child: _dot(
                                                  active ? _white : color,
                                                  6,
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
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
        ],
      ),
      monthly: true,
    );
  }

  Widget mobileCalendar() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        weekBar(monthly: showMonth),
        _tiny,
        if (showMonth) monthGrid() else swipeDates(strip()),
        _tiny,
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                onPressed: () => change(() => showMonth = !showMonth),
                style: _focusOutline,
                icon: Icon(
                  showMonth
                      ? Icons.view_week_outlined
                      : Icons.calendar_month_rounded,
                  size: 20,
                ),
                label: Text(showMonth ? 'Week view' : 'Month view'),
              ),
            ),
            const SizedBox(width: 4),
            TextButton.icon(
              onPressed: () => change(() => day = today),
              style: _focusOutline,
              icon: const Icon(Icons.today_outlined, size: 20),
              label: const Text('Today'),
            ),
          ],
        ),
        _divider,
        _gap,
        Row(
          children: [
            Expanded(
              child: Text(
                _day(day, 'EEEE, d MMMM'),
                style: _type(19, weight: 700),
              ),
            ),
            IconButton(
              tooltip: 'Add on ${_day(day)}',
              onPressed: () => editEvent(),
              style: _focusOutline,
              icon: const Icon(Icons.add_circle_outline, color: _purple),
            ),
          ],
        ),
        agenda(compact: true),
      ],
    );
  }
}
