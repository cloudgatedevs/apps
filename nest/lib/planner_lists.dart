part of 'planner.dart';

// Attach a live check only to a local validation failure. The panel drops
// this callback on any other error, including a conflict or a failed save.
extension _CollectionValidation on _PanelState {
  bool invalidCollection(String? Function() check) {
    final problem = check();
    if (problem == null) return false;
    fail(problem);
    _textProblem = check;
    return true;
  }
}

String? _cardProblem(List<Json> rows) {
  const message = 'Add a question and answer for each flashcard.';
  var complete = false;
  for (final row in rows) {
    final front = (row['front'] as String).trim().isNotEmpty;
    final back = (row['back'] as String).trim().isNotEmpty;
    if (front != back) return message;
    if (front) complete = true;
  }
  return complete ? null : message;
}

void _syncChecklist(Json plan, Json list) {
  final tasks = _rows(list, 'tasks');
  final done = tasks.isNotEmpty && tasks.every((t) => t['done'] == true);
  for (final key in ['events', 'pending']) {
    for (final e in _rows(plan, key)) {
      if (e['listId'] == list['id']) e['done'] = done;
    }
  }
}

extension _Lists on _PlannerState {
  Widget listTile(Json l) {
    final tasks = _rows(l, 'tasks');
    final n = tasks.where((t) => t['done'] == true).length;
    final complete = n > 0 && n == tasks.length;
    return _tile(
      complete
          ? _icon(Icons.check_circle, _green)
          : _icon(Icons.checklist_rounded),
      l['name'],
      () => openList(l),
      subtitle: '${name(l['who'])} · $n of ${tasks.length} done',
      outlineOnFocus: true,
      // The subtitle already announces the count. A merged progress bar
      // obscures the checklist's button role on the web.
      below: ExcludeSemantics(
        child: LinearProgressIndicator(
          value: tasks.isEmpty ? 0 : n / tasks.length,
          color: complete ? _green : _purple,
          backgroundColor: _pale,
          borderRadius: BorderRadius.circular(8),
          minHeight: 5,
        ),
      ),
    );
  }

  List<Widget> listPreview() {
    final lists = rows('lists').where(visible);
    return [
      if (lists.isEmpty) ...[
        _tiny,
        _detail('Create a list to get started.'),
        _tiny,
      ],
      for (final l in lists.take(3)) listTile(l),
      if (lists.length > 3)
        TextButton(onPressed: () => go(2), child: const Text('All checklists')),
    ];
  }

  Widget listsPage(bool wide) {
    final lists = rows('lists').where(visible);
    final decks = rows('decks').where(visible);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        pageHeading('Lists'),
        _gap,
        split(
          _box([
            _title('Checklists'),
            _tiny,
            _detail('Paste a list or add items one at a time.'),
            _gap,
            _pair(
              _button('Shopping', () => pasteList('Shopping'), secondary: true),
              _button('Chores', () => pasteList('Chores'), secondary: true),
            ),
            TextButton.icon(
              onPressed: () => pasteList(''),
              icon: const Icon(Icons.content_paste_rounded, size: 19),
              label: const Text('Paste a custom list'),
            ),
            if (lists.isNotEmpty) _divider,
            for (final l in lists) listTile(l),
            _gap,
            _button(
              'New checklist',
              () => editCollection(false),
              icon: Icons.add,
            ),
          ]),
          _box([
            _title('Flashcards'),
            _tiny,
            _detail('Study a deck or test yourself with a practice exam.'),
            _gap,
            _button(
              'Import practice exam',
              () => importAssistantPlan(exam: true),
              icon: Icons.quiz_outlined,
            ),
            for (final d in decks)
              _tile(
                _art('study', width: 53, height: 46),
                d['name'],
                () => openList(d, isDeck: true),
                subtitle:
                    '${name(d['who'])} · ${_count(_rows(d, 'cards').length, 'card')}',
              ),
            _gap,
            _button(
              'New deck',
              () => editCollection(true),
              icon: Icons.add,
              secondary: true,
            ),
          ]),
          wide: wide,
        ),
      ],
    );
  }

  void pasteList(String preset) {
    String title = preset, who = filter, text = '';
    final initialWho = who;
    panel(preset.isEmpty ? 'Paste a custom list' : preset, (p) {
      final matches = rows('lists')
          .where(
            (list) =>
                list['who'] == who &&
                list['name'].toString().trim().toLowerCase() ==
                    title.trim().toLowerCase(),
          )
          .toList();
      final existing = matches.firstOrNull;
      Future<void> save() async {
        if (title.trim().isEmpty) return p.fail('Give your checklist a name.');
        final problem = plannerTextProblem(
          title.trim(),
          120,
          'the checklist name',
        );
        if (problem != null) return p.fail(problem);
        if (p.invalidCollection(
          () => text.length > 26000 ? 'Paste a shorter list.' : null,
        ))
          return;
        if (who.isNotEmpty && member(who) == null)
          return p.fail('Choose a current family member.');
        if (matches.length > 1)
          return p.fail('Several lists have this name. Choose another name.');
        final next = clonePlan(store.plan);
        final lists = _rows(next, 'lists');
        if (!p.unchanged(next, 'lists', existing)) return;
        if (existing == null && lists.length >= 100)
          return p.fail('You can save up to 100 checklists.');
        final Json target = existing == null
            ? {
                'id': newId(),
                'name': title.trim(),
                'who': who,
                'tasks': <Json>[],
              }
            : _find(lists, existing['id'])!;
        final tasks = _rows(target, 'tasks');
        final additions = <Json>[];
        final bullet = RegExp(r'^(?:[-*•]|\d+[.)])\s+');
        if (p.invalidCollection(() {
          if (text.length > 26000) return 'Paste a shorter list.';
          additions.clear();
          final known = tasks
              .map((t) => t['text'].toString().trim().toLowerCase())
              .toSet();
          for (final raw in const LineSplitter().convert(text)) {
            final line = raw.trim().replaceFirst(bullet, '').trim();
            if (line.isEmpty || !known.add(line.toLowerCase())) continue;
            final itemError = plannerTextProblem(line, 240, 'each item');
            if (itemError != null) return itemError;
            if (tasks.length + additions.length >= 100)
              return 'A checklist can contain up to 100 items.';
            additions.add({'text': line, 'done': false});
          }
          return additions.isEmpty
              ? 'Enter at least one new item, one per line.'
              : null;
        }))
          return;
        tasks.addAll(additions);
        if (existing == null) lists.add(target);
        _syncChecklist(next, target);
        if (await p.save(next) && mounted) {
          go(2, person: visible(target) ? filter : '');
          openList(target);
        }
      }

      return [
        _input(
          'Checklist name',
          title,
          (value) => p.update(() => title = value),
          max: null,
        ),
        _gap,
        personField(who, (value) => p.update(() => who = value)),
        _gap,
        _input(
          'One item per line',
          text,
          (value) => p.editText(() => text = value),
          lines: 5,
          max: null,
          hint: switch (preset) {
            'Shopping' => 'Apples\nMilk\nBread',
            'Chores' => 'Feed the dog\nSet the table\nWater plants',
            _ => 'Add or paste your items here',
          },
        ),
        _gap,
        _detail(
          existing == null
              ? 'The family can check off items together. Repeated lines are skipped.'
              : 'New items will be added to this checklist. Existing items keep their checkmarks.',
        ),
        _space,
        _button(
          existing == null ? 'Create checklist' : 'Add to checklist',
          save,
        ),
      ];
    }, hasDraft: () => text.isNotEmpty || title != preset || who != initialWho);
  }

  void editCollection(bool isDeck, {Json? original}) {
    final key = isDeck ? 'decks' : 'lists';
    final noun = isDeck ? 'deck' : 'checklist';
    final field = isDeck ? 'cards' : 'tasks';
    final Json data = original == null
        ? {'id': newId(), 'name': '', 'who': filter, field: <Json>[]}
        : clonePlan(original);
    final parts = _rows(data, field);
    void append() => parts.add(
      isDeck ? {'front': '', 'back': ''} : {'text': '', 'done': false},
    );
    if (parts.isEmpty) append();
    final initial = jsonEncode(data);
    panel(original == null ? 'New $noun' : 'Edit $noun', (p) {
      Future<void> save() async {
        final next = clonePlan(store.plan);
        if (!p.unchanged(next, key, original)) return;
        final values = _rows(next, key);
        if (original == null && values.length >= 100)
          return p.fail('You can save up to 100 ${noun}s.');
        final saved = clonePlan(data);
        saved['name'] = data['name'].toString().trim();
        if (p.invalidCollection(
          () => data['name'].toString().trim().isEmpty ? 'Enter a name.' : null,
        ))
          return;
        if (p.invalidText(() => data['name'], 120, 'the $noun name')) return;
        if (data['who'] != '' && member(data['who']) == null)
          return p.fail('Choose a current family member.');
        final items = _rows(saved, field);
        for (final (index, row) in items.indexed) {
          final draft = parts[index];
          for (final k in isDeck ? ['front', 'back'] : ['text']) {
            row[k] = (row[k] as String).trim();
            if (p.invalidText(
              () => draft[k],
              isDeck ? 1000 : 240,
              isDeck ? 'each side of a card' : 'each item',
            ))
              return;
          }
        }
        items.removeWhere(
          (row) => isDeck
              ? row['front'] == '' && row['back'] == ''
              : row['text'] == '',
        );
        if (isDeck && p.invalidCollection(() => _cardProblem(parts))) return;
        if (original == null) {
          values.add(saved);
        } else {
          values[values.indexWhere((a) => a['id'] == saved['id'])] = saved;
        }
        if (!isDeck) _syncChecklist(next, saved);
        if (await p.save(next) && mounted) {
          go(2, person: visible(saved) ? filter : '');
          openList(saved, isDeck: isDeck);
        }
      }

      return [
        _input(
          isDeck ? 'Deck name' : 'Checklist name',
          data['name'],
          (v) => p.editText(() => data['name'] = v),
          max: null,
          autofocus: original == null,
        ),
        _gap,
        personField(data['who'], (v) => p.update(() => data['who'] = v)),
        _space,
        for (final row in parts)
          KeyedSubtree(
            key: ObjectKey(row),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        if (isDeck) ...[
                          _input(
                            'Question ${parts.indexOf(row) + 1}',
                            row['front'],
                            (v) => p.editText(() => row['front'] = v),
                            max: null,
                            lines: 2,
                          ),
                          _tiny,
                          _input(
                            'Answer ${parts.indexOf(row) + 1}',
                            row['back'],
                            (v) => p.editText(() => row['back'] = v),
                            max: null,
                            lines: 2,
                          ),
                          _gap,
                        ] else
                          _input(
                            'Item ${parts.indexOf(row) + 1}',
                            row['text'],
                            (v) => p.editText(() => row['text'] = v),
                            max: null,
                          ),
                      ],
                    ),
                  ),
                  Semantics(
                    label: 'Row ${parts.indexOf(row) + 1}',
                    child: IconButton(
                      tooltip: isDeck ? 'Remove card' : 'Remove item',
                      onPressed: () => p.update(() => parts.remove(row)),
                      icon: const Icon(
                        Icons.remove_circle_outline,
                        color: _danger,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (parts.length < (isDeck ? 200 : 100))
          _button(
            isDeck ? 'Add card' : 'Add item',
            () => p.update(append),
            icon: Icons.add,
            secondary: true,
          ),
        _gap,
        _button(original == null ? 'Create $noun' : 'Save changes', save),
      ];
    }, hasDraft: () => initial != jsonEncode(data));
  }

  void openList(Json item, {bool isDeck = false}) {
    final field = isDeck ? 'decks' : 'lists';
    final noun = isDeck ? 'deck' : 'checklist';
    String newTask = '', feedback = '';
    Json? feedbackTarget;
    bool dirty() => feedback.trim().isNotEmpty || newTask.trim().isNotEmpty;
    bool writingNote = false;
    int reset = 0;
    panel(item['name'], (p) {
      final current = _find(rows(field), item['id']);
      if (current == null) return [_detail('This $noun has been removed.')];
      final parts = _rows(current, isDeck ? 'cards' : 'tasks');
      final complete = parts.where((r) => r['done'] == true).length;
      void carryNoteTo(Json list) {
        // Rebase an unsent note only across this person's own accepted
        // change. Keep the stale guard for an intervening family update.
        if (feedbackTarget != null &&
            jsonEncode(feedbackTarget) == jsonEncode(current)) {
          feedbackTarget = list;
        }
      }

      Future<void> mutate(int? index) async {
        final next = clonePlan(store.plan);
        if (!p.unchanged(next, field, current)) return;
        final list = _find(_rows(next, field), current['id'])!;
        final tasks = _rows(list, 'tasks');
        if (index == null) {
          if (p.invalidCollection(
            () => newTask.trim().isEmpty ? 'Enter an item first.' : null,
          ))
            return;
          if (p.invalidText(() => newTask, 240, 'the item')) return;
          if (tasks.length >= 100)
            return p.fail('A checklist can contain up to 100 items.');
          tasks.add({'text': newTask.trim(), 'done': false});
        } else {
          if (plannerTextProblem(feedback.trim(), _noteLimit, 'your note') !=
              null)
            return;
          if (!p.unchanged(next, field, feedbackTarget)) return;
          tasks[index]['done'] = tasks[index]['done'] != true;
          store.report(
            next,
            tasks[index]['done'] ? 'Completed' : 'Reopened',
            tasks[index]['text'],
            note: feedback.trim(),
          );
        }
        _syncChecklist(next, list);
        if (await p.save(next, dismiss: false))
          p.update(() {
            if (index == null) {
              reset++;
              newTask = '';
              carryNoteTo(list);
            } else {
              writingNote = false;
              feedback = '';
              feedbackTarget = null;
            }
          });
      }

      Future<void> clearCompleted() async {
        if (!await confirm(
          p.context,
          'Clear completed items?',
          'Remove ${_count(complete, 'checked item')} from “${current['name']}”? Family updates and calendar dates will stay.',
          'Clear completed',
        ))
          return;
        if (!p.mounted) return;
        final next = clonePlan(store.plan);
        if (!p.unchanged(next, field, current)) return;
        final list = _find(_rows(next, field), current['id'])!;
        final tasks = _rows(list, 'tasks')
          ..removeWhere((t) => t['done'] == true);
        // Clearing a finished list should not reopen its linked calendar event.
        if (tasks.isNotEmpty) _syncChecklist(next, list);
        if (await p.save(next, dismiss: false)) carryNoteTo(list);
      }

      Future<void> remove() async {
        if (!await confirm(
          p.context,
          'Delete $noun?',
          'Remove “${current['name']}” and its contents? Linked calendar entries will be kept.'
              '${dirty() ? ' Unsent changes will be discarded.' : ''}',
          'Delete',
        ))
          return;
        final next = clonePlan(store.plan);
        if (!p.unchanged(next, field, current)) return;
        _rows(next, field).removeWhere((v) => v['id'] == current['id']);
        final link = isDeck ? 'deckId' : 'listId';
        for (final group in ['events', 'pending']) {
          for (final e in _rows(next, group)) {
            if (e[link] == current['id']) e.remove(link);
          }
        }
        if (await p.save(next))
          message(isDeck ? 'Deck deleted' : 'Checklist deleted');
      }

      return [
        _detail(
          '${name(current['who'])} · ${isDeck ? _count(parts.length, 'card') : '$complete of ${parts.length} done'}',
        ),
        _gap,
        if (isDeck) ...[
          _button(
            'Start flashcards',
            parts.isEmpty
                ? null
                : () {
                    p.close();
                    study(current);
                  },
            icon: Icons.style_outlined,
          ),
          _tiny,
          _button(
            'Take practice exam',
            parts.isEmpty
                ? null
                : () {
                    p.close();
                    practiceExam(current);
                  },
            icon: Icons.quiz_outlined,
            secondary: true,
          ),
          for (final card in parts)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(card['front'], style: _type(17)),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: _detail(card['back']),
                ),
                _gap,
              ],
            ),
        ] else ...[
          LinearProgressIndicator(
            semanticsLabel: current['name'],
            value: parts.isEmpty ? 0 : complete / parts.length,
            color: _purple,
            backgroundColor: _pale,
            borderRadius: BorderRadius.circular(6),
            minHeight: 7,
          ),
          _tiny,
          if (parts.isNotEmpty || writingNote) ...[
            _detail(
              'Checking or reopening an item shares an update with your family.',
            ),
            TextButton.icon(
              onPressed: () => p.update(() {
                writingNote = !writingNote;
                if (!writingNote) {
                  feedback = '';
                  feedbackTarget = null;
                }
              }),
              icon: Icon(writingNote ? Icons.close : Icons.edit_note_outlined),
              label: Text(
                writingNote ? 'Discard note' : 'Add a note to the next update',
              ),
            ),
            if (writingNote)
              _updateField(p, 'Family note', feedback, (value) {
                feedbackTarget = value.trim().isEmpty
                    ? null
                    : feedbackTarget ?? current;
                feedback = value;
              }, hint: 'Check or reopen an item to send'),
          ],
          for (int i = 0; i < parts.length; i++)
            Focus(
              canRequestFocus: false,
              includeSemantics: false,
              child: _focusFrame(
                within: true,
                CheckboxListTile(
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  activeColor: _purple,
                  value: parts[i]['done'],
                  onChanged: (_) => mutate(i),
                  title: Text(
                    parts[i]['text'],
                    style: _type(17, color: parts[i]['done'] ? _muted : _ink)
                        .copyWith(
                          decoration: parts[i]['done']
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                  ),
                ),
              ),
            ),
          if (complete > 0)
            TextButton(
              onPressed: clearCompleted,
              child: const Text('Clear completed'),
            ),
          if (parts.length < 100) ...[
            _tiny,
            Row(
              children: [
                Expanded(
                  child: _input(
                    'New item',
                    newTask,
                    (v) => p.editText(() => newTask = v),
                    max: null,
                    key: ValueKey(reset),
                  ),
                ),
                _pad,
                IconButton.filled(
                  tooltip: 'Add item',
                  onPressed: () => mutate(null),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ],
        ],
        _space,
        _button(
          'Schedule on calendar',
          () => p.requestClose(
            afterClose: () => editEvent(
              list: isDeck ? null : current,
              deck: isDeck ? current : null,
            ),
          ),
          secondary: true,
          icon: Icons.calendar_today_outlined,
        ),
        _gap,
        _pair(
          _button(
            'Edit',
            () => p.requestClose(
              afterClose: () => editCollection(isDeck, original: current),
            ),
            icon: Icons.edit_outlined,
            secondary: true,
          ),
          _button(
            'Delete',
            remove,
            danger: true,
            secondary: true,
            icon: Icons.delete_outline,
          ),
        ),
      ];
    }, hasDraft: isDeck ? null : dirty);
  }

  void practiceExam(Json deck) {
    // Keep answers, self-assessment and retries local to this session.
    final cards = _rows(deck, 'cards');
    var questions = cards;
    var missed = <Json>[];
    int index = 0, attempt = 1;
    bool revealed = false;
    String answer = '';
    panel('Practice exam', (p) {
      // A second activation can still hit a button from the previous frame.
      // Only respond to controls for the question and side on screen.
      final rendered = (attempt, index, revealed);
      void advance(VoidCallback change) {
        if (rendered == (attempt, index, revealed)) p.update(change);
      }

      void restart(List<Json> items) => advance(() {
        questions = items;
        missed = [];
        index = 0;
        attempt++;
        revealed = false;
        answer = '';
      });
      void mark(bool correct) => advance(() {
        if (!correct) missed.add(questions[index]);
        index++;
        revealed = false;
        answer = '';
      });
      final score = questions.length - missed.length;
      if (index == questions.length) {
        return [
          _detail('${deck['name']} · Attempt $attempt'),
          _gap,
          Semantics(
            liveRegion: true,
            header: true,
            child: _title('$score of ${questions.length} correct'),
          ),
          _gap,
          LinearProgressIndicator(
            value: score / questions.length,
            color: _green,
            backgroundColor: _pale,
            minHeight: 8,
            borderRadius: BorderRadius.circular(8),
          ),
          _gap,
          if (missed.isEmpty)
            _detail('You got every question right this round.')
          else ...[
            _detail(
              'Review your answers or try the questions you missed again.',
            ),
            _gap,
            _button(
              'Retry missed (${missed.length})',
              () => restart(missed),
              icon: Icons.replay,
            ),
            for (final card in missed)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(card['front'], style: _type(17)),
                expandedAlignment: Alignment.centerLeft,
                children: [_detail(card['back']), _gap],
              ),
          ],
          _gap,
          _button('Retake full exam', () => restart(cards), secondary: true),
          _tiny,
          _button('Done', p.close),
        ];
      }
      final card = questions[index];
      return [
        Semantics(
          liveRegion: true,
          child: _detail(
            '${deck['name']} · Question ${index + 1} of ${questions.length}',
          ),
        ),
        _tiny,
        LinearProgressIndicator(
          value: (index + (revealed ? 1 : 0)) / questions.length,
          color: _purple,
          backgroundColor: _pale,
          minHeight: 6,
        ),
        _space,
        _title(card['front']),
        _gap,
        if (!revealed) ...[
          _input(
            'Your answer (optional)',
            answer,
            (v) => answer = v,
            lines: 3,
            max: 1500,
            key: ValueKey((attempt, index)),
            hint: 'Write your answer or say it aloud',
          ),
          _gap,
          _detail(
            'Mark your own answer after checking the card. Your answers and score disappear when you close the exam.',
          ),
          _space,
          _button('Show answer', () => advance(() => revealed = true)),
        ] else ...[
          if (answer.trim().isNotEmpty) ...[
            _detail('Your answer'),
            _tiny,
            Text(answer.trim(), style: _type(17)),
            _gap,
          ],
          _box([
            Semantics(
              liveRegion: true,
              child: _detail('Answer and explanation', color: _purple),
            ),
            _tiny,
            Text(card['back'], style: _type(18, weight: 600)),
          ]),
          _space,
          _detail('How did you do?'),
          _tiny,
          _pair(
            _button('Missed it', () => mark(false), secondary: true),
            _button('Correct', () => mark(true)),
          ),
        ],
      ];
    });
  }

  void study(Json deck, [Json? event]) {
    final cards = _rows(deck, 'cards');
    if (cards.isEmpty) return message('Add a card to this deck first.');
    int index = 0;
    bool back = false;
    panel(deck['name'], (p) {
      final rendered = (index, back);
      void turn(VoidCallback change) {
        if (rendered == (index, back)) p.update(change);
      }

      Future<void> next() async {
        if (rendered != (index, back)) return;
        if (!back) return turn(() => back = true);
        if (index < cards.length - 1)
          return turn(() {
            index++;
            back = false;
          });
        if (event != null) {
          final plan = clonePlan(store.plan);
          if (!p.unchanged(plan, 'events', event) ||
              !p.unchanged(plan, 'decks', deck))
            return;
          _find(_rows(plan, 'events'), event['id'])!['done'] = true;
          if (!await p.save(plan)) return;
        } else {
          p.close();
        }
        message('${_count(cards.length, 'flashcard')} complete!');
      }

      return [
        _detail('Card ${index + 1} of ${cards.length}'),
        _tiny,
        LinearProgressIndicator(
          value: (index + (back ? 1 : .5)) / cards.length,
          color: _purple,
          backgroundColor: _pale,
        ),
        _space,
        Semantics(
          button: true,
          hint: back ? 'Show question' : 'Show answer',
          child: InkWell(
            onTap: () => turn(() => back = !back),
            borderRadius: BorderRadius.circular(22),
            child: _focusFrame(
              color: back ? _ink : _purple,
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.all(25),
                constraints: const BoxConstraints(minHeight: 220),
                decoration: BoxDecoration(
                  color: back ? _purple : _pale,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _detail(
                      back ? 'ANSWER' : 'QUESTION',
                      color: back ? _white : _purple,
                    ),
                    _gap,
                    Text(
                      cards[index][back ? 'back' : 'front'],
                      textAlign: TextAlign.center,
                      style: _type(
                        24,
                        weight: 700,
                        color: back ? _white : _ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        _space,
        _button(
          !back
              ? 'Show answer'
              : index == cards.length - 1
              ? 'Finish revision'
              : 'Next card',
          next,
        ),
        if (index > 0)
          TextButton(
            style: _focusOutline,
            onPressed: () => turn(() {
              index--;
              back = false;
            }),
            child: const Text('Previous card'),
          ),
      ];
    });
  }
}
