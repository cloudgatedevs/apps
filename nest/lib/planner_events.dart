part of 'planner.dart';

extension _Events on _PlannerState {
  void addMenu() => panel('Add to Nest', (p) {
    Widget choice(
      IconData icon,
      String title,
      String detail,
      VoidCallback fn,
    ) => _tile(_icon(icon), title, () {
      p.close();
      fn();
    }, subtitle: detail);
    return [
      choice(
        Icons.event_outlined,
        'Event',
        'A date for your family calendar',
        () => editEvent(),
      ),
      choice(
        Icons.task_alt,
        'Task',
        'Something to tick off',
        () => editEvent(task: true),
      ),
      choice(
        Icons.upload_file_rounded,
        'Import fixtures',
        store.canPickFile
            ? 'PDF, text or pasted dates'
            : 'Paste a sports schedule',
        importSchedule,
      ),
      choice(
        Icons.checklist_rounded,
        'Checklist',
        'Packing, chores and more',
        () => editCollection(false),
      ),
      choice(
        Icons.style_outlined,
        'Flashcard deck',
        'Questions and answers for practice',
        () => editCollection(true),
      ),
      if (store.owner)
        choice(
          Icons.person_add_alt,
          'Family member',
          'A new profile on this calendar',
          () => editMember(),
        ),
    ];
  });
  String? overlap(Json event, {List<Json>? extra}) {
    final matches = [...rows('events'), ...?extra].where(
      (e) =>
          e['id'] != event['id'] &&
          e['done'] != true &&
          e['day'] == event['day'] &&
          e['time'] == event['time'],
    );
    if (matches.isEmpty) return null;
    final other = matches.first;
    return 'Also at ${event['time']} · ${name(other['who'])} — ${other['title']}${matches.length > 1 ? ' and ${matches.length - 1} more' : ''}';
  }

  Future<void> editEvent({
    Json? item,
    DateTime? date,
    String? who,
    bool task = false,
    bool suggestion = false,
    ValueChanged<Json>? onSuggestionSaved,
    Json? list,
    Json? deck,
  }) async {
    final field = suggestion ? 'pending' : 'events';
    final schedule = _Schedule();
    final Json e = item != null
        ? clonePlan(item)
        : {
            'id': newId(),
            'title': list?['name'] ?? deck?['name'] ?? '',
            'day': dayKey(date ?? day),
            'time': '09:00',
            'who': who ?? list?['who'] ?? deck?['who'] ?? filter,
            'kind': task || list != null
                ? 'task'
                : deck != null
                ? 'study'
                : 'event',
            'place': '',
            'done': false,
            if (list != null) 'listId': list['id'],
            if (deck != null) 'deckId': deck['id'],
          };
    String link = (e['listId'] ?? '') != ''
        ? 'l${e['listId']}'
        : (e['deckId'] ?? '') != ''
        ? 'd${e['deckId']}'
        : '';
    final initial = jsonEncode(e);
    final initialLink = link;
    await panel(
      suggestion
          ? 'Edit suggestion'
          : item != null
          ? 'Edit event'
          : task
          ? 'New task'
          : 'New event',
      (p) {
        final conflicts = overlap(e);
        // Match the workflow's Python len(), including supplementary
        // characters. Keep the whole draft so the user chooses what to cut.
        final titleLength = (e['title'] as String).runes.length;
        const titleLimit = eventTitleLimit;
        final titleError = eventTitleProblem(e['title']);
        final choices = {
          '': 'None',
          for (final l in rows('lists'))
            'l${l['id']}': 'Checklist · ${l['name']}',
          for (final d in rows('decks'))
            'd${d['id']}': 'Flashcards · ${d['name']}',
        };
        Future<void> save() async {
          final next = clonePlan(store.plan);
          if (!p.unchanged(next, field, item)) return;
          final problem = eventTitleProblem(e['title']);
          if (problem != null) return p.fail(problem);
          if (p.invalidText(() => e['place'] ?? '', 180, 'the location') ||
              p.invalidText(() => e['note'] ?? '', 1500, 'the notes'))
            return;
          if (e['who'] != '' && member(e['who']) == null)
            return p.fail('Choose a current family member.');
          if (!choices.containsKey(link))
            return p.fail('Choose an available checklist or deck.');
          final entries = _rows(next, field);
          final updated = clonePlan(e);
          for (final key in ['title', 'place', 'note']) {
            if (updated[key] != null)
              updated[key] = updated[key].toString().trim();
          }
          updated.remove('listId');
          updated.remove('deckId');
          if (link.isNotEmpty) {
            final isList = link.startsWith('l');
            final id = link.substring(1);
            // A refresh can remove the target before choices repaint.
            final linked = _find(_rows(next, isList ? 'lists' : 'decks'), id);
            if (linked == null)
              return p.fail('Choose an available checklist or deck.');
            updated[isList ? 'listId' : 'deckId'] = id;
            if (isList) {
              final tasks = _rows(linked, 'tasks');
              updated['done'] =
                  tasks.isNotEmpty && tasks.every((t) => t['done'] == true);
            }
          }
          if (item == null) {
            final problem = schedule.append(entries, updated);
            if (problem != null) return p.fail(problem);
            if (schedule.count > 52) {
              final version = store.version;
              final proceed = await confirm(
                p.context,
                'Add ${schedule.count} separate dates?',
                'This series runs through ${_day(DateTime.parse(entries.last['day']), 'd MMM y')}. Each date must be edited or removed separately.',
                'Add series',
                danger: false,
              );
              if (!p.mounted) return;
              if (!proceed || store.version != version) {
                schedule._submitted.clear();
                if (proceed)
                  p.fail(
                    'The planner changed. Review the dates and try again.',
                  );
                return;
              }
            }
          } else {
            if (entries.any(
              (a) =>
                  a['id'] != updated['id'] &&
                  (suggestion
                      ? _sameProposal(a, updated)
                      : sameEvent(a, updated)),
            ))
              return p.fail(
                'An entry with this title, time and family member already exists.',
              );
            entries[entries.indexWhere((a) => a['id'] == item['id'])] = updated;
          }
          final saved = await p.save(next);
          if (!saved) schedule._submitted.clear();
          if (saved && mounted && suggestion) onSuggestionSaved?.call(updated);
          if (saved && mounted && !suggestion) {
            go(
              tab == 1 ? 1 : 0,
              date: DateTime.parse(e['day']),
              person: visible(e) ? filter : '',
            );
            message(
              item != null
                  ? 'Event updated'
                  : schedule.repeats
                  ? '${schedule.count} dates added to calendar'
                  : 'Added to calendar',
            );
          }
        }

        return [
          TextFormField(
            initialValue: e['title'],
            inputFormatters: [_safeInput],
            onChanged: (v) => p.update(() => e['title'] = v),
            style: _type(16, weight: 500),
            textCapitalization: TextCapitalization.sentences,
            decoration: _decoration('Title', hint: 'Piano lesson').copyWith(
              counter: Text(
                '$titleLength / $titleLimit',
                style: _type(
                  13,
                  color: titleLength > titleLimit ? _danger : _muted,
                ),
              ),
              errorText: titleLength > 0 ? titleError : null,
              errorMaxLines: 2,
            ),
            autofocus: item == null && e['title'] == '',
          ),
          _gap,
          personField(e['who'], (v) => p.update(() => e['who'] = v)),
          _gap,
          _select('Type', e['kind'], const {
            'event': 'Event',
            'task': 'Task',
            'rugby': 'Rugby',
            'swim': 'Swimming',
            'kit': 'Packing',
            'study': 'Study',
          }, (v) => p.update(() => e['kind'] = v)),
          if (_sportFor(e) case final sport?) ...[
            _tiny,
            _detail(
              '${sport.name} gear reminders appear in Nest the day before and on the day.',
            ),
          ],
          _gap,
          _pair(
            _button(
              _day(DateTime.parse(e['day']), 'd MMM y'),
              () async {
                final date = DateTime.parse(e['day']);
                final picked = await showDatePicker(
                  context: p.context,
                  initialDate: date,
                  firstDate: DateTime(date.year < 1900 ? date.year : 1900),
                  lastDate: DateTime(
                    date.year > 2099 ? date.year : 2099,
                    12,
                    31,
                  ),
                );
                if (picked != null) p.update(() => e['day'] = dayKey(picked));
              },
              icon: Icons.today,
              secondary: true,
            ),
            _button(
              e['time'],
              () async {
                final current = (e['time'] as String).split(':');
                final picked = await showTimePicker(
                  context: p.context,
                  initialTime: TimeOfDay(
                    hour: int.parse(current[0]),
                    minute: int.parse(current[1]),
                  ),
                );
                if (picked != null)
                  p.update(
                    () => e['time'] =
                        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}',
                  );
              },
              icon: Icons.schedule,
              secondary: true,
            ),
          ),
          if (conflicts != null) ...[_tiny, _tip(conflicts, warning: true)],
          if (item == null && !suggestion) ...[
            _gap,
            ...schedule.controls(p, e, rows('events'), link.startsWith('l')),
          ],
          _gap,
          _input(
            'Location',
            e['place'] ?? '',
            (v) => p.editText(() => e['place'] = v),
            max: null,
          ),
          _gap,
          _input(
            'Notes',
            e['note'] ?? '',
            (v) => p.editText(() => e['note'] = v),
            max: null,
            lines: 2,
          ),
          if (choices.length > 1 || link.isNotEmpty) ...[
            _gap,
            _select(
              'Linked checklist or deck',
              link,
              choices,
              (v) => p.update(() => link = v),
            ),
          ],
          _space,
          _button(
            item != null
                ? 'Save changes'
                : schedule.repeats && schedule.count > 1
                ? 'Add ${schedule.count} dates'
                : 'Add to calendar',
            save,
          ),
        ];
      },
      hasDraft: () =>
          initial != jsonEncode(e) || link != initialLink || schedule.repeats,
    );
  }

  Future<void> eventDetails(Json item) async {
    String feedback = '';
    Json? feedbackTarget;
    await panel('Event details', (p) {
      final e = _find(rows('events'), item['id']);
      if (e == null) return [_detail('This event has been removed.')];
      final list = _find(rows('lists'), e['listId']);
      final deck = _find(rows('decks'), e['deckId']);
      final done = e['done'] == true;
      final noun = e['kind'] == 'task' ? 'Task' : 'Event';
      final conflict = overlap(e);
      Future<void> apply(bool remove) async {
        if (!remove &&
            plannerTextProblem(feedback.trim(), _noteLimit, 'your note') !=
                null)
          return;
        if (!remove && !p.unchanged(store.plan, 'events', feedbackTarget))
          return;
        if (remove &&
            !await confirm(
              p.context,
              'Delete this event?',
              'This removes “${e['title']}” from the family calendar. Linked lists and cards are kept.'
                  '${feedback.trim().isEmpty ? '' : ' Your unsent note will be discarded.'}',
              'Delete',
            ))
          return;
        final plan = clonePlan(store.plan);
        if (!p.unchanged(plan, 'events', e)) return;
        final items = _rows(plan, 'events');
        if (remove) {
          items.removeWhere((a) => a['id'] == e['id']);
        } else {
          _find(items, e['id'])!['done'] = !done;
          store.report(
            plan,
            done ? 'Reopened' : 'Completed',
            e['title'],
            note: feedback.trim(),
          );
        }
        if (await p.save(plan))
          message(
            remove
                ? '$noun deleted'
                : done
                ? '$noun reopened'
                : '$noun completed',
          );
      }

      return [
        // Keep the full current title inside the scrolling content. The
        // reusable sheet header is pinned and limited to two lines.
        Semantics(header: true, child: _title(e['title'])),
        _gap,
        _tile(
          _avatar(member(e['who'])),
          name(e['who']),
          null,
          subtitle: '${_date(e)} · ${e['time']}',
        ),
        if ((e['place'] ?? '') != '')
          _tile(_icon(Icons.place_outlined), e['place'], null),
        if ((e['note'] ?? '') != '') ...[
          _gap,
          SelectableText(
            e['note'],
            semanticsLabel: e['note'],
            style: _type(16, weight: 500),
          ),
        ],
        if ((e['source'] ?? '') != '') ...[
          _gap,
          _detail('Source · ${_sourceLabel(e['source'])}'),
        ],
        if (_sportFor(e) case final sport?) ...[
          _gap,
          _tip('${sport.name} gear · ${sport.gear}'),
        ],
        if (conflict != null && !done) ...[_gap, _tip(conflict, warning: true)],
        _space,
        if (list != null)
          _button(
            'Open checklist',
            () => p.requestClose(afterClose: () => openList(list)),
            icon: Icons.checklist,
          )
        else ...[
          if (deck != null) ...[
            _button(
              'Start flashcards',
              () => p.requestClose(afterClose: () => study(deck, e)),
              icon: Icons.style_outlined,
            ),
            _tiny,
          ],
          _updateField(p, 'Family feedback (optional)', feedback, (value) {
            feedbackTarget = value.trim().isEmpty ? null : feedbackTarget ?? e;
            feedback = value;
          }, hint: 'Share a note with this update'),
          _gap,
          _button(
            done ? 'Mark incomplete' : 'Mark complete',
            () => apply(false),
            secondary: deck != null,
            icon: Icons.check_circle_outline,
          ),
        ],
        _gap,
        _pair(
          _button(
            'Edit',
            () => p.requestClose(afterClose: () => editEvent(item: e)),
            icon: Icons.edit_outlined,
            secondary: true,
          ),
          _button(
            'Delete',
            () => apply(true),
            icon: Icons.delete_outline,
            secondary: true,
            danger: true,
          ),
        ),
      ];
    }, hasDraft: () => feedback.trim().isNotEmpty);
    // Navigator restores the keyboard invoker on a normal close. If the
    // event disappeared, focus the persistent Add action instead of an
    // unrelated row which inherited the old position.
    if (mounted &&
        store.phase == Phase.planner &&
        _find(rows('events'), item['id']) == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            ModalRoute.of(context)?.isCurrent == true &&
            _addFocus.canRequestFocus)
          _addFocus.requestFocus();
      });
    }
  }
}
