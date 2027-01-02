part of 'planner.dart';

extension _Home on _PlannerState {
  Widget header(bool wide) {
    final roomy = MediaQuery.sizeOf(context).width >= 1000;
    final unread = store.unreadAlerts ?? 0;
    final logo = InkWell(
      onTap: () => go(0),
      borderRadius: BorderRadius.circular(16),
      child: _focusFrame(
        Semantics(
          button: true,
          label: 'Nest home',
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: _art(
              'logo',
              width: (wide && !roomy) || MediaQuery.sizeOf(context).width < 370
                  ? 96
                  : 132,
            ),
          ),
        ),
      ),
    );
    final stacked = wide && MediaQuery.textScalerOf(context).scale(16) > 19;
    final tabs = <Widget>[
      for (int i = 0; i < _tabs.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: TextButton(
            onPressed: () => go(i),
            style: TextButton.styleFrom(
              backgroundColor: i == tab ? _pale : null,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            ).copyWith(side: _focusOutline.side),
            child: Semantics(
              selected: i == tab,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (roomy) ...[
                    Icon(
                      i == tab ? _active[i] : _icons[i],
                      color: i == tab ? _purple : _ink,
                      size: 21,
                    ),
                    const SizedBox(width: 7),
                  ],
                  Text(
                    _tabs[i],
                    style: _type(
                      16,
                      weight: 700,
                      color: i == tab ? _purple : _ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ];
    final bar = Padding(
      padding: wide
          ? const EdgeInsets.symmetric(horizontal: 30)
          : EdgeInsets.zero,
      child: SizedBox(
        height: wide ? 88 : 73,
        child: Row(
          children: [
            if (!wide)
              Expanded(
                child: Align(alignment: Alignment.centerLeft, child: logo),
              ),
            if (wide) ...[
              logo,
              const Spacer(),
              if (!stacked) ...tabs,
              const Spacer(),
              FilledButton.icon(
                focusNode: _addFocus,
                onPressed: addMenu,
                style: FilledButton.styleFrom(backgroundColor: _purple)
                    .copyWith(
                      backgroundBuilder: (_, states, child) => Stack(
                        fit: StackFit.passthrough,
                        children: [
                          ?child,
                          if (states.contains(WidgetState.focused))
                            Positioned.fill(
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(color: _white, width: 3),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                label: const Text('Add'),
                icon: const Icon(Icons.add),
              ),
              _pad,
            ],
            if (store.demo)
              TextButton(
                style: _focusOutline,
                onPressed: profile,
                child: const Text('Demo'),
              ),
            IconButton(
              tooltip: [
                'Notifications',
                if (unread > 0) _count(unread, 'unread Cloudgate alert'),
                if (store.inboxUnread) 'New family updates',
              ].join(' · '),
              style: _focusOutline,
              onPressed: alerts,
              icon: ExcludeSemantics(
                child: Badge(
                  isLabelVisible: unread > 0,
                  backgroundColor: _danger,
                  textColor: _white,
                  offset: const Offset(-4, -4),
                  // The compact count must not cover the adjacent account
                  // button. The tooltip and inbox give the full count.
                  label: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 24,
                      maxHeight: 18,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(unread > 99 ? '99+' : '$unread'),
                    ),
                  ),
                  child: Badge(
                    isLabelVisible: store.inboxUnread,
                    alignment: unread > 0
                        ? Alignment.topLeft
                        : Alignment.topRight,
                    backgroundColor: const Color(0xffef2339),
                    smallSize: 10,
                    child: Icon(
                      Icons.notifications_none_rounded,
                      size: wide ? 30 : 34,
                      color: _ink,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 7),
            Tooltip(
              message: 'Account',
              child: InkWell(
                onTap: profile,
                customBorder: const CircleBorder(),
                child: _focusFrame(
                  store.demo
                      ? _avatar(member('sarah'), size: wide ? 46 : 56)
                      : _avatar(
                          member(store.linkedProfileId) ??
                              {
                                'name': store.displayName.isEmpty
                                    ? store.householdName
                                    : store.displayName,
                                'color': '#6533ea',
                              },
                          size: 46,
                        ),
                  circle: true,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (!stacked) return bar;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        bar,
        Wrap(alignment: WrapAlignment.center, children: tabs),
        _tiny,
      ],
    );
  }

  Widget bottomBar() => DecoratedBox(
    decoration: const BoxDecoration(
      color: _white,
      border: Border(top: BorderSide(color: _line)),
    ),
    child: SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (int i = 0; i < 4; i++) ...[
                if (i == 2)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: SizedBox.square(
                      dimension: 54,
                      child: FloatingActionButton(
                        focusNode: _addFocus,
                        tooltip: 'Add',
                        backgroundColor: _purple,
                        foregroundColor: _white,
                        elevation: 2,
                        shape: const CircleBorder(),
                        onPressed: addMenu,
                        child: _focusFrame(
                          const SizedBox.square(
                            dimension: 46,
                            child: Icon(Icons.add_rounded, size: 36),
                          ),
                          circle: true,
                          color: _white,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Semantics(
                    selected: tab == i,
                    button: true,
                    child: InkWell(
                      onTap: () => go(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 8,
                          horizontal: 2,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              tab == i ? _active[i] : _icons[i],
                              size: 26,
                              color: tab == i ? _purple : _ink,
                            ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _tabs[i],
                                style: _type(
                                  14,
                                  weight: 700,
                                  color: tab == i ? _purple : _ink,
                                ),
                              ),
                            ),
                            _tiny,
                            Container(
                              width: 44,
                              height: 4,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                color: tab == i ? _purple : Colors.transparent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  List<DateTime> get week =>
      List.generate(7, (i) => _shift(day, 1 - day.weekday + i));
  Future<void> pickDay() async {
    final d = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: DateTime(day.year < 1900 ? day.year : 1900),
      lastDate: DateTime(day.year > 2099 ? day.year : 2099, 12, 31),
    );
    if (mounted && d != null) change(() => day = d);
  }

  Widget weekBar({bool monthly = false}) => Row(
    children: [
      IconButton(
        tooltip: monthly ? 'Previous month' : 'Previous week',
        onPressed: day.isAfter(DateTime(1900, 1, monthly ? 31 : 7))
            ? () => monthly ? moveMonth(-1) : moveWeek(-1)
            : null,
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(
        child: TextButton(
          onPressed: pickDay,
          child: Text(
            monthly
                ? _day(day, 'MMMM y')
                : '${_day(week.first, 'd MMM')} – ${_day(week.last, 'd MMM y')}',
            textAlign: TextAlign.center,
            style: _type(17, weight: 700),
          ),
        ),
      ),
      IconButton(
        tooltip: monthly ? 'Next month' : 'Next week',
        onPressed: day.isBefore(DateTime(2099, 12, monthly ? 1 : 25))
            ? () => monthly ? moveMonth(1) : moveWeek(1)
            : null,
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
  Widget strip() => Row(
    children: [
      for (final d in week)
        Expanded(
          child: Semantics(
            selected: day == d,
            label: _day(d, 'EEEE d MMMM y'),
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => change(() => day = d),
              child: _focusFrame(
                ExcludeSemantics(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: d == day
                          ? _ink
                          : d == today
                          ? _pale
                          : _white,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      children: [
                        Text(
                          _day(d, 'EEEEE'),
                          style: _type(
                            15,
                            weight: 700,
                            color: d == day ? _white : _ink,
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${d.day}',
                            style: _type(
                              21,
                              weight: 800,
                              color: d == day ? _white : _ink,
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        SizedBox(
                          height: 8,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (d != day)
                                for (final e in onDate(d).take(3))
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 1,
                                    ),
                                    child: _dot(eventColor(e), 8),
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
          ),
        ),
    ],
  );

  Color eventColor(Json e) =>
      e['kind'] == 'study' ? _purple : _color(member(e['who']));
  Widget hero() {
    final queue = pending;
    final rugby = queue.every((e) => e['kind'] == 'rugby');
    final label = queue.isEmpty
        ? 'Plan your\nfamily week'
        : rugby
        ? '${queue.length} new rugby\n${queue.length == 1 ? 'match' : 'matches'}'
        : '${queue.length} new\n${queue.length == 1 ? 'suggestion' : 'suggestions'}';
    return LayoutBuilder(
      builder: (ctx, c) {
        final scale = (c.maxWidth / 378).clamp(.74, 1.21);
        return Padding(
          padding: const EdgeInsets.only(top: 26),
          child: Material(
            color: _purple,
            borderRadius: BorderRadius.circular(29),
            child: InkWell(
              onTap: queue.isEmpty ? () => editEvent() : review,
              borderRadius: BorderRadius.circular(29),
              child: SizedBox(
                height: 181 * scale,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      right: c.maxWidth * .01,
                      bottom: 1,
                      width: c.maxWidth * .545,
                      height: 202 * scale,
                      child: _art('flower', alignment: Alignment.bottomRight),
                    ),
                    Positioned(
                      left: 17 * scale,
                      top: 17 * scale,
                      bottom: 16 * scale,
                      width: c.maxWidth * .46,
                      child: FittedBox(
                        fit: BoxFit.contain,
                        alignment: Alignment.centerLeft,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.auto_awesome_outlined,
                                  color: _white,
                                  size: 19,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  queue.isEmpty
                                      ? 'GET STARTED'
                                      : queue.every(
                                          (e) =>
                                              _sourceLabel(e['source'] ?? '') ==
                                              'Assistant',
                                        )
                                      ? 'FROM ASSISTANT'
                                      : queue.every(
                                          (e) => e['source'] == 'Claude',
                                        )
                                      ? 'FROM CLAUDE'
                                      : 'NEST INBOX',
                                  style: _type(14, weight: 800, color: _white),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              label,
                              style: _type(
                                30,
                                weight: 800,
                                color: _white,
                                height: 1.03,
                              ),
                            ),
                            _gap,
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: _white,
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: Row(
                                children: [
                                  Text(
                                    queue.isEmpty
                                        ? 'Add an event'
                                        : 'Review dates',
                                    style: _type(16, weight: 800),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.north_east_rounded,
                                    size: 18,
                                    color: _ink,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget eventRow(Json e) {
    final done = e['done'] == true;
    final compact = MediaQuery.sizeOf(context).width < 370;
    final art = const {
      'swim': 'swim',
      'kit': 'bag',
      'study': 'study',
      'rugby': 'flower',
    }[e['kind']];
    final color = eventColor(e);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => eventDetails(e),
        borderRadius: BorderRadius.circular(18),
        child: _focusFrame(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Container(
                  width: compact ? 56 : 83,
                  height: compact ? 54 : 69,
                  decoration: BoxDecoration(
                    color: art == null || art == 'flower'
                        ? color.withValues(alpha: .11)
                        : null,
                    borderRadius: BorderRadius.circular(19),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: art == null
                      ? Icon(
                          e['kind'] == 'task'
                              ? Icons.check_box_outlined
                              : Icons.calendar_today_outlined,
                          size: 29,
                          color: color,
                        )
                      : _art(
                          art,
                          fit: art == 'flower' ? BoxFit.contain : BoxFit.cover,
                        ),
                ),
                SizedBox(width: compact ? 10 : 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e['title'],
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            _type(
                              compact ? 17 : 20,
                              weight: 800,
                              color: done ? _muted : _ink,
                            ).copyWith(
                              decoration: done
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (done)
                            const Icon(
                              Icons.check_circle,
                              color: _green,
                              size: 16,
                              semanticLabel: 'Completed',
                            )
                          else
                            _dot(color, 11),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              name(e['who']),
                              style: _type(15, color: _muted),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(e['time'], style: _type(compact ? 16 : 18, weight: 800)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget agenda({bool compact = false}) {
    final items = onDate(day);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!compact) ...[
          _gap,
          InkWell(
            onTap: filters,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.tune_rounded, color: _ink, size: 29),
                  _pad,
                  Expanded(
                    child: Text(
                      filter.isEmpty ? 'Family agenda' : '$scope’s agenda',
                      style: _type(27, weight: 800),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (filter.isNotEmpty)
                    IconButton(
                      tooltip: 'Show everyone',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => change(() {
                        _viewing = '';
                        _personal = store.personalProfileId;
                        filter = '';
                      }),
                    ),
                ],
              ),
            ),
          ),
        ],
        if (items.isEmpty) ...[
          _tiny,
          _box([
            _title('A clear day'),
            _tiny,
            _detail(
              filter.isEmpty
                  ? 'Nothing planned for ${_day(day)}.'
                  : 'No plans for $scope on ${_day(day)}.',
            ),
            _gap,
            _pair(
              _button('Add event', () => editEvent(), secondary: true),
              _button('Add task', () => editEvent(task: true), secondary: true),
            ),
          ]),
        ],
        for (final e in items) ...[
          eventRow(e),
          if (e != items.last)
            const Padding(padding: EdgeInsets.only(left: 90), child: _divider),
        ],
      ],
    );
  }

  Widget split(Widget left, Widget right, {bool wide = true}) => wide
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 6, child: left),
            const SizedBox(width: 48),
            Expanded(flex: 5, child: right),
          ],
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [left, _space, right],
        );
  Widget todayPage(bool wide) {
    final firstPlan = rows('pending').isEmpty && rows('events').isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          child: InkWell(
            onTap: pickDay,
            borderRadius: BorderRadius.circular(14),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          Text(
                            day == today ? 'Today' : _day(day, 'EEEE'),
                            style: _type(40, weight: 800),
                          ),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 29,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (wide)
                  const SizedBox(width: 18)
                else
                  const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width / 2,
                  ),
                  child: Text(
                    _day(
                      day,
                      day.year == today.year ? 'EEE, d MMM' : 'd MMM y',
                    ),
                    textAlign: TextAlign.end,
                    style: _type(wide ? 21 : 18, weight: 700),
                  ),
                ),
                if (wide) ...[
                  const Spacer(),
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: filterButton(),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        _gap,
        split(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              swipeDates(strip()),
              if (pending.isNotEmpty || firstPlan) hero(),
              if (firstPlan) ...[
                _gap,
                _tile(
                  _icon(Icons.groups_outlined),
                  'Manage family',
                  () => go(3),
                  subtitle: store.owner
                      ? 'Add profiles and invite people'
                      : 'See profiles and sharing',
                ),
                _divider,
                _tile(
                  _icon(Icons.upload_file_outlined),
                  'Import fixtures',
                  importSchedule,
                  subtitle: store.canPickFile
                      ? 'Check dates from a PDF or text file'
                      : 'Review dates from a pasted schedule',
                ),
                _divider,
                _tile(
                  _icon(Icons.auto_awesome_outlined),
                  'ChatGPT & Claude',
                  chatGptHelp,
                  subtitle: 'Connection setup and manual prompts',
                ),
              ] else
                agenda(),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              reminderCard(),
              _space,
              _box([
                _title('Checklists'),
                ...listPreview(),
                _tiny,
                _button(
                  'New checklist',
                  () => editCollection(false),
                  secondary: true,
                  icon: Icons.add,
                ),
              ]),
            ],
          ),
          wide: wide,
        ),
      ],
    );
  }

  // Give the title its natural width. Move the whole filter below it when
  // the selected name or the user's text size needs more room.
  Widget pageHeading(String title, {bool showFilter = true}) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Semantics(
          header: true,
          child: Text(title, style: _type(37, weight: 800)),
        ),
      ),
      if (showFilter) filterButton(),
    ],
  );
  Widget filterButton() => TextButton.icon(
    onPressed: filters,
    icon: const Icon(Icons.tune),
    label: Text(
      filter.isEmpty ? 'Everyone' : scope,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
  Widget calendarPage(bool wide) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      pageHeading('Calendar'),
      _tiny,
      if (wide) ...[weekBar(), _tiny, matrix()] else mobileCalendar(),
      _sportsWeek(),
      _space,
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          FilledButton.icon(
            onPressed: importSchedule,
            icon: const Icon(Icons.upload_file),
            label: const Text('Import fixtures'),
          ),
          if (wide)
            OutlinedButton.icon(
              onPressed: () => change(() => day = today),
              icon: const Icon(Icons.today),
              label: const Text('Today'),
            ),
          if (pending.isNotEmpty)
            OutlinedButton.icon(
              onPressed: review,
              icon: const Icon(Icons.auto_awesome_outlined),
              label: Text('Review dates (${pending.length})'),
            ),
        ],
      ),
      _tiny,
      _reminderLink(),
    ],
  );
  Widget matrix() {
    final slots = <(String, String), List<Json>>{};
    final suggestions = pending;

    Widget entry(Json e, DateTime date) {
      final needsReview = suggestions.contains(e);
      final done = e['done'] == true;
      return Semantics(
        button: true,
        label: [
          e['title'],
          name(e['who']),
          _day(date, 'EEEE d MMMM y'),
          e['time'],
          if (needsReview) 'Review' else if (done) 'Completed',
        ].join(' · '),
        child: InkWell(
          onTap: needsReview ? review : () => eventDetails(e),
          child: _focusFrame(
            ExcludeSemantics(
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: eventColor(e).withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e['time'], style: _type(14, weight: 800)),
                    Text(
                      e['title'],
                      style: _type(14).copyWith(
                        decoration: done ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    if (needsReview)
                      Text('Review', style: _type(12, color: _purple)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    for (final e in [...events, ...suggestions]) {
      (slots[(e['day'] as String, e['who'] as String)] ??= []).add(e);
    }
    final members = [
      null,
      ...people.where((m) => filter.isEmpty || m['id'] == filter),
    ];
    return Table(
      columnWidths: const {0: FixedColumnWidth(102)},
      border: TableBorder.all(
        color: _line,
        borderRadius: BorderRadius.circular(18),
      ),
      children: [
        TableRow(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: _detail('Family'),
            ),
            for (final d in week)
              TextButton(
                style: _focusOutline,
                onPressed: () => go(0, date: d),
                child: Semantics(
                  selected: d == day,
                  child: Text(
                    _day(d, 'EEE d'),
                    semanticsLabel: _day(d, 'EEEE d MMMM y'),
                    style: _type(
                      15,
                      weight: 700,
                      color: d == day ? _purple : _ink,
                    ),
                  ),
                ),
              ),
          ],
        ),
        for (final m in members)
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 16,
                  horizontal: 5,
                ),
                child: Column(
                  children: [
                    _avatar(m, size: 36),
                    _tiny,
                    Text(
                      name(m?['id']),
                      style: _type(14, weight: 700),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
              for (final d in week)
                Container(
                  color: d == day ? const Color(0xfffaf8ff) : null,
                  padding: const EdgeInsets.all(4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final e
                          in slots[(dayKey(d), (m?['id'] ?? '') as String)] ??
                              const <Json>[]) ...[
                        entry(e, d),
                        const SizedBox(height: 4),
                      ],
                      IconButton(
                        tooltip: 'Add for ${name(m?['id'])} on ${_day(d)}',
                        style: _focusOutline,
                        onPressed: () =>
                            editEvent(date: d, who: m?['id'] ?? ''),
                        icon: const Icon(
                          Icons.add_rounded,
                          color: _muted,
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
