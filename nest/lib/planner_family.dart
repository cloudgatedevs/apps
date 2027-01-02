part of 'planner.dart';

extension _Family on _PlannerState {
  String? _outsideFilter(Iterable<Json> items, String page) {
    final hidden = {
      for (final item in items)
        if (!visible(item)) name(item['who']),
    };
    if (hidden.isEmpty) return null;
    final target = hidden.length == 1 ? hidden.single : 'other members';
    return 'Change the $page filter to see items for $target.';
  }

  void importAssistantPlan({bool exam = false}) {
    String input = '';
    int revision = 0;
    String? material;
    Json? draft;
    int? fromVersion;
    List<Json> added(String key) =>
        _rows(draft!, key).skip(rows(key).length).toList();
    panel(exam ? 'Import practice exam' : 'Import a plan', (p) {
      void previewFailed(String reason) {
        p.fail(reason);
        // This result describes the last submitted JSON only. Drop it on
        // the next edit. Parsing the whole draft stays on explicit Preview.
        p._textProblem = () => null;
      }

      if (draft == null)
        return [
          _detail(
            exam
                ? 'Ask your assistant to turn your study material into questions and answers. Paste its JSON here and check it before sharing.'
                : 'Paste the JSON from an assistant. Preview it before sharing. Calendar items go to the inbox for approval.',
          ),
          _tiny,
          TextButton(
            onPressed: () {
              if (input.isEmpty && material == null) p.close();
              chatGptHelp(exam: exam);
            },
            child: const Text('Get an example prompt'),
          ),
          if (exam && store.canPickFile) ...[
            _button(
              'Choose study material',
              () => p.run(() async {
                final text = await store.pickStudy(answers: false);
                if (text != null) p.update(() => material = text);
                return true;
              }),
              secondary: true,
              icon: Icons.description_outlined,
            ),
            _tiny,
            _detail(
              'Text PDF or UTF-8 TXT · Up to 10 MB, 40 pages and 30,000 characters. Read locally. Nothing is sent to an assistant. Check for missing text on scanned pages.',
            ),
            if (material != null) ...[
              _gap,
              _title('Review study material'),
              _detail(
                'Remove private details before sharing. Select and copy the prompt and text below into your assistant, then bring back its JSON.',
              ),
              _gap,
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 196),
                child: SingleChildScrollView(
                  child: SelectableText(
                    '$_examPrompt\n\nStudy material\n$material',
                    semanticsLabel: '$_examPrompt\n\nStudy material\n$material',
                    style: _type(15, weight: 500),
                  ),
                ),
              ),
              TextButton(
                onPressed: () => p.update(() => material = null),
                child: const Text('Clear material'),
              ),
            ],
            _gap,
            _button(
              'Choose exam JSON',
              () => p.run(() async {
                final text = await store.pickStudy(answers: true);
                if (text != null)
                  p.update(() {
                    input = text;
                    revision++;
                  });
                return true;
              }),
              secondary: true,
              icon: Icons.file_open_outlined,
            ),
            _gap,
          ],
          _input(
            'Paste JSON',
            input,
            (v) => p.editText(() => input = v),
            // Let the parser reject an oversized paste as a whole. A length
            // formatter could otherwise turn a broken file into a valid prefix.
            max: null,
            lines: 5,
            key: ValueKey(revision),
          ),
          _tiny,
          _detail('Up to 400,000 text units. Some symbols count as two.'),
          _gap,
          _button('Preview import', () {
            try {
              final result = prepareAssistantPlan(
                store.plan,
                input,
                defaultDeckProfileId: exam ? filter : '',
              );
              if (exam &&
                  (_rows(result, 'decks').length != rows('decks').length + 1 ||
                      _rows(result, 'pending').length != pending.length ||
                      _rows(result, 'lists').length != rows('lists').length)) {
                return previewFailed(
                  'Use a single practice exam with a name and cards.',
                );
              }
              p.update(() {
                draft = result;
                fromVersion = store.version;
              });
            } on FormatException catch (ex) {
              previewFailed(
                ex.source == null
                    ? ex.message
                    : 'Use valid JSON from the example prompt.',
              );
            }
          }),
        ];
      final dates = added('pending'),
          decks = added('decks'),
          lists = added('lists');
      final hidden = _outsideFilter([...lists, ...decks], 'Lists');
      return [
        _title('Check the details'),
        _detail(
          exam
              ? 'Check the answers and choose who will study this exam. Your whole household can see the deck.'
              : 'Your household will see these items. Dates still need calendar approval.',
        ),
        if (hidden != null) _tip(hidden),
        for (final e in dates)
          _tile(
            _icon(Icons.calendar_today_outlined),
            e['title'],
            null,
            subtitle:
                '${name(e['who'])} · ${e['day']} · ${e['time']}\n${e['place']} ${e['note']}',
          ),
        for (final l in lists)
          _tile(
            _icon(Icons.checklist),
            l['name'],
            null,
            subtitle:
                "${name(l['who'])}\n${_rows(l, 'tasks').map((t) => t['text']).join(' · ')}",
          ),
        for (final d in decks) ...[
          _gap,
          _title(d['name']),
          personField(d['who'], (v) => p.update(() => d['who'] = v)),
          for (final c in _rows(d, 'cards'))
            ExpansionTile(
              title: Text(c['front']),
              children: [_detail(c['back'])],
            ),
        ],
        _gap,
        _button('Save to family', () async {
          if (fromVersion != store.version)
            return p.fail(
              'The plan has changed. Go back and preview it again.',
            );
          // A reviewer can change the assignment after the initial name check.
          for (final deck in decks) {
            if (_rows(draft!, 'decks').any(
              (other) =>
                  deck['id'] != other['id'] &&
                  deck['who'] == other['who'] &&
                  deck['name'].toString().toLowerCase() ==
                      other['name'].toString().toLowerCase(),
            ))
              return p.fail(
                'That person already has a deck with this name. Change the person or rename the deck.',
              );
          }
          if (await p.save(draft!) && mounted) {
            if (dates.isNotEmpty) {
              review();
            } else {
              go(2);
              if (hidden != null) message('Saved. $hidden');
            }
          }
        }),
        TextButton(
          onPressed: () => p.update(() => draft = null),
          child: const Text('Back to edit'),
        ),
      ];
    }, hasDraft: () => draft != null || input.isNotEmpty || material != null);
  }

  List<Widget> familyFeedback(_PanelState p) {
    final updates = rows('notes');
    return [
      _gap,
      _title('Family updates'),
      _tiny,
      if (updates.isEmpty)
        _detail('Completed chores and messages will appear here.'),
      for (final update in updates.take(8))
        _tile(
          _icon(Icons.chat_bubble_outline_rounded),
          "${store.feedbackAuthor(update)} · ${update['action']}",
          null,
          subtitle: [
            update['subject'] as String,
            if (update['note'] != '') update['note'] as String,
            _day(DateTime.parse(update['at']).toLocal(), 'd MMM, HH:mm'),
          ].join('\n'),
        ),
      _gap,
      _button(
        'Send a family update',
        () {
          p.close();
          sendUpdate();
        },
        secondary: true,
        icon: Icons.edit_note_rounded,
      ),
      _tiny,
      _detail(
        'Updates come from the signed-in account. Nest keeps your household’s latest 60 updates.',
      ),
      if (updates
          .take(8)
          .any((u) => store.feedbackAuthor(u).startsWith('Member ')))
        _detail(
          'A member code appears when Nest can’t show a unique linked profile name. Joining with a family code does not link a profile.',
        ),
    ];
  }

  void sendUpdate() {
    // Updates are saved in notes[].subject. The workflow counts Unicode
    // scalars after report() strips outer whitespace, not graphemes.
    String text = '';
    panel('Family update', (p) {
      return [
        _detail(
          'Everyone in ${store.householdName} will see your message in the family inbox.',
        ),
        _gap,
        _updateField(p, 'Message', text, (v) => text = v, message: true),
        _gap,
        _button('Post to inbox', () async {
          if (text.trim().isEmpty) return p.fail('Enter a message first.');
          if (plannerTextProblem(text.trim(), _subjectLimit, 'your message') !=
              null) {
            return;
          }
          final next = clonePlan(store.plan);
          store.report(next, 'Update', text);
          if (await p.save(next)) message('Shared with your family.');
        }),
      ];
    }, hasDraft: () => text.trim().isNotEmpty);
  }

  Widget _profileChoice(
    Json? person,
    String selectedId,
    IconData checkmark,
    ValueChanged<String> choose,
  ) {
    final String id = person?['id'] ?? '';
    final selected = selectedId == id;
    return Semantics(
      selected: selected,
      child: _tile(
        ExcludeSemantics(child: _avatar(person)),
        name(id),
        () => choose(id),
        outlineOnFocus: true,
        trailing: selected
            ? Icon(checkmark, color: _purple)
            : const SizedBox.shrink(),
      ),
    );
  }

  void personalView() => panel(
    'My view',
    (p) => [
      _detail(
        'Choose whose plans and reminders you see first in this session. Everyone’s shared events stay visible. You can still open the full family planner.',
      ),
      _gap,
      for (final m in <Json?>[null, ...people])
        _profileChoice(m, store.personalProfileId, Icons.check_circle, (id) {
          _viewing = '';
          store.useProfile(id);
          p.close();
          go(0, person: id);
        }),
      _gap,
      _detail(
        'Switching views leaves your account and permissions unchanged. Your updates always come from your own account.',
      ),
    ],
  );

  void filters() => panel('Whose plans?', (p) {
    Widget option(Json? m) {
      return _profileChoice(m, filter, Icons.check_rounded, (id) {
        p.close();
        change(() {
          if (_viewing.isNotEmpty) {
            _viewing = id;
            _personal = id.isEmpty ? store.personalProfileId : id;
          }
          filter = id;
        });
      });
    }

    return [
      option(null),
      for (final m in people) option(m),
      _gap,
      _detail('Shared plans for everyone are always visible.'),
    ];
  });

  void profile() => panel(
    'Account',
    (p) => [
      _tile(
        store.demo
            ? _avatar(member('sarah'))
            : store.linkedProfileId != null
            ? _avatar(member(store.linkedProfileId))
            : _icon(Icons.account_circle_outlined),
        store.displayName.isEmpty ? 'Nest account' : store.displayName,
        null,
        subtitle: 'Family · ${store.householdName}',
      ),
      if (store.demo) ...[
        _gap,
        _tip(
          'This demo uses sample data. Changes last until you exit or reload.',
        ),
      ],
      if (!store.demo && !store.owner && store.linkedProfileId == null) ...[
        _gap,
        _tip(
          'This account has no linked profile. Other people see a member code on your updates.',
        ),
      ],
      _gap,
      if (!store.demo && member(store.linkedProfileId) != null)
        _tile(_icon(Icons.add_a_photo_outlined), 'My profile picture', () {
          p.close();
          editMember(member(store.linkedProfileId));
        }, subtitle: 'Choose an avatar or take a photo'),
      if (store.owner)
        _tile(_icon(Icons.switch_account_outlined), 'Switch member view', () {
          p.close();
          switchMember();
        }, subtitle: _viewing.isEmpty ? 'My planner' : name(_viewing)),
      _tile(_icon(Icons.groups_outlined), 'Manage family', () {
        p.close();
        go(3);
      }, subtitle: 'Profiles and sharing'),
      if (!store.demo)
        _tile(
          _icon(Icons.sync),
          'Refresh planner',
          () => p.run(store.refresh, dismiss: true),
          subtitle: 'Fetch the latest family changes',
        ),
      Semantics(
        button: true,
        child: _tile(
          _icon(Icons.description_outlined),
          'Open-source licenses',
          () => showLicensePage(context: p.context, applicationName: 'Nest'),
          subtitle: 'Fonts and software used in Nest',
        ),
      ),
      _space,
      _button(
        store.demo ? 'Exit demo' : 'Sign out',
        () async {
          if (store.demo &&
              !await confirm(
                p.context,
                'Exit demo?',
                'Your sample changes will be discarded.',
                'Exit demo',
              ))
            return;
          if (!p.mounted) return;
          p.close();
          await store.signOut();
        },
        secondary: true,
        danger: true,
        icon: Icons.logout_rounded,
      ),
    ],
  );

  Widget familyPage(bool wide) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      pageHeading('Family', showFilter: false),
      _gap,
      split(
        _box([
          _title(store.householdName),
          _tiny,
          _tile(
            _icon(Icons.person_pin_outlined),
            'My view',
            personalView,
            subtitle: '${name(store.personalProfileId)} · Agenda and reminders',
          ),
          if (store.canManagePush) _pushLink(),
          _divider,
          _gap,
          if (store.owner)
            _tile(
              _icon(Icons.switch_account_outlined),
              'Switch member view',
              switchMember,
              subtitle: 'See their schedule, lists and reminders. Your account stays signed in.',
            )
          else
            _detail('Select a profile to see their agenda.'),
          for (final m in people)
            Row(
              children: [
                Expanded(
                  child: _tile(
                    ExcludeSemantics(child: _avatar(m)),
                    m['name'],
                    () => store.owner
                        ? viewMember(m['id'])
                        : go(0, person: m['id']),
                    subtitle:
                        '${m['role']} · ${rows('events').where((e) => e['day'] == dayKey(today) && e['who'] == m['id'] && e['done'] != true).length} left today',
                    outlineOnFocus: true,
                    trailing: const SizedBox.shrink(),
                  ),
                ),
                IconButton(
                  tooltip: 'Edit ${m['name']}',
                  style: _focusOutline,
                  onPressed: () => editMember(m),
                  icon: const Icon(Icons.edit_outlined, color: _muted),
                ),
              ],
            ),
          _gap,
          if (store.owner)
            _button(
              'Add family member',
              () => editMember(),
              icon: Icons.person_add_alt,
            ),
          TextButton(
            onPressed: () {
              _viewing = '';
              _personal = store.personalProfileId;
              go(0, person: '');
            },
            child: const Text('View everyone'),
          ),
        ]),
        _box([
          _title('Sharing'),
          _gap,
          if (!store.demo) ...[
            _detail(
              '${_count(store.memberCount, 'connected account')} · ${_count(people.length, 'calendar profile')}',
            ),
            _tiny,
          ],
          _detail(
            'Everyone who joins can edit, complete or delete events for any family member. Profiles organise the calendar. Changing a profile does not change account access.',
          ),
          _gap,
          if (store.demo)
            _tip(
              'Sign in and create a family to invite others. Invitations are disabled in this demo.',
            )
          else if (store.owner) ...[
            _button(
              'Invite a member',
              inviteMember,
              icon: Icons.qr_code_rounded,
            ),
            _tiny,
            _detail(
              store.fictionalMailbox
                  ? 'One-time QR or fictional email · Valid for 10 minutes'
                  : 'One-time QR · Valid for 10 minutes',
            ),
            _gap,
            _tip(
              'Anyone signed in with your invite code can join, read and edit the entire family planner. Share it privately.',
            ),
            _gap,
            _button(
              'Manage access',
              manageAccess,
              icon: Icons.key_rounded,
              secondary: true,
            ),
          ] else ...[
            _detail(
              'You can view and edit this planner. Ask the owner for an invitation to share.',
            ),
            _gap,
            _button(
              'Leave family',
              leave,
              secondary: true,
              danger: true,
              icon: Icons.logout,
            ),
          ],
          _gap,
          _divider,
          _tile(
            _icon(Icons.mark_chat_unread_outlined),
            'Family updates',
            alerts,
            subtitle: 'Chores, messages and suggestions',
          ),
          _tile(
            _icon(Icons.auto_awesome_outlined),
            'Assistant prompts',
            chatGptHelp,
            subtitle: 'Set up ChatGPT or Claude, or copy a prompt',
          ),
          _tile(
            _icon(Icons.playlist_add_rounded),
            'Import a plan',
            importAssistantPlan,
            subtitle: 'Review events, lists and study questions',
          ),
          if (!store.demo)
            _tile(
              _icon(Icons.sync),
              'Refresh family',
              store.busy ? null : store.refresh,
              subtitle: store.lastSynced == null
                  ? 'Check for new updates'
                  : 'Last checked ${_day(store.lastSynced!, 'HH:mm')} · Every 30 seconds',
            ),
          _tile(
            _icon(Icons.person_outline),
            'Account',
            profile,
            subtitle: store.displayName,
          ),
        ]),
        wide: wide,
      ),
    ],
  );

  void leave() => panel(
    'Leave family?',
    (p) => [
      _detail(
        'You will lose access to ${store.householdName}. Your calendar profile and shared plans will stay. Leaving does not replace the family invite code.',
      ),
      _space,
      _button(
        'Leave family',
        () => p.run(store.leave, dismiss: true),
        danger: true,
      ),
      _tiny,
      _button('Cancel', p.close, secondary: true),
    ],
  );

  void manageAccess() {
    bool copied = false;
    bool revealed = false;
    panel('Manage access', (p) {
      final code = store.inviteCode;
      Future<void> rotate(bool revoke) async {
        if (!await confirm(
          p.context,
          revoke ? 'Remove all other accounts?' : 'Replace invite code?',
          revoke
              ? 'All other accounts lose access to this household. The invite code changes and pending invitations expire. Family profiles and plans stay in place.'
              : 'The old code and any open invitation will stop working. People who already joined keep their access.',
          revoke ? 'Remove all others' : 'Replace code',
        ))
          return;
        if (await p.run(revoke ? store.revokeAccess : store.rotateInvite))
          p.update(() {
            copied = false;
            revealed = false;
          });
      }

      return [
        _detail(
          'Invite someone you trust. Ask them to sign in to Nest, choose Join family and enter this code. They can read and edit all plans.',
        ),
        _gap,
        if (code != null && code.isNotEmpty) ...[
          _box([
            _detail('PRIVATE INVITE CODE'),
            _tiny,
            if (revealed)
              SelectableText(
                code,
                style: _type(21, weight: 700, color: _purple),
              )
            else
              Text('••••  ••••  ••••  ••••', style: _type(18, color: _purple)),
            TextButton(
              onPressed: () => p.update(() => revealed = !revealed),
              child: Text(revealed ? 'Hide code' : 'Show code'),
            ),
          ]),
          _gap,
          _button(copied ? 'Copied' : 'Copy invite code', () async {
            try {
              await Clipboard.setData(ClipboardData(text: code));
              p.update(() => copied = true);
            } catch (_) {
              p.fail('Show the code and copy it manually.');
            }
          }, icon: copied ? Icons.check : Icons.copy),
          _gap,
        ],
        _button(
          code == null ? 'Create invite code' : 'Replace invite code',
          () => rotate(false),
          secondary: true,
          icon: Icons.refresh_rounded,
        ),
        _space,
        _divider,
        _gap,
        _detail(
          'Remove every other account and replace the invite code in one step.',
        ),
        _gap,
        _button(
          'Remove all other accounts',
          () => rotate(true),
          secondary: true,
          danger: true,
        ),
      ];
    });
  }

  void editMember([Json? original]) {
    if (original == null && !store.owner) return;
    const palette = {
      '#7041ef': 'Purple',
      '#0587c4': 'Blue',
      '#f96a1a': 'Orange',
      '#ff499a': 'Pink',
      '#16875f': 'Green',
      '#bd2d44': 'Red',
      '#94712c': 'Gold',
    };
    final Json m = original != null
        ? clonePlan(original)
        : {
            'name': '',
            'id': newId(),
            'role': 'Member',
            'color': palette.keys.elementAt(people.length % palette.length),
          };
    // Compare editable values, including picture removal, without depending
    // on map key order or treating a newly generated profile ID as an edit.
    (String, String, String, Picture) draft() =>
        (m['name'], m['role'], m['color'], pictureOf(m));
    final initial = draft();
    panel(original == null ? 'Add family member' : 'Edit profile', (p) {
      Future<void> save({bool remove = false}) async {
        final revision = store.version;
        if (remove &&
            !await confirm(
              p.context,
              'Delete this profile?',
              'Plans assigned to ${original?['name']} will move to Everyone. This includes confirmed dates, pending suggestions, checklists and decks. Account access will stay the same.',
              'Delete profile',
            ))
          return;
        if (!p.mounted) return;
        if (remove && revision != store.version)
          return p.fail(
            'The planner changed. Review the latest assignments before deleting this profile.',
          );
        final plan = clonePlan(store.plan);
        if (!p.unchanged(plan, 'people', original)) return;
        final members = _rows(plan, 'people');
        if (remove) {
          if (members.length < 2)
            return p.fail('Keep at least one family member.');
          if (!store.owner ||
              store.boundProfileIds.contains(m['id']) ||
              store.pendingProfileId == m['id'])
            return p.fail(
              'Check the account or invitation linked to this profile.',
            );
          final moving = <(String, String, String)>{};
          final shared = <(String, String, String)>{};
          for (final e in _rows(plan, 'events')) {
            final slot = (
              e['day'] as String,
              e['time'] as String,
              (e['title'] as String).trim().toLowerCase(),
            );
            if (e['who'] == '') shared.add(slot);
            if (e['who'] == m['id'] && !moving.add(slot))
              return p.fail(
                'This would duplicate a confirmed event. Resolve matching dates before deleting this profile.',
              );
          }
          if (moving.any(shared.contains))
            return p.fail(
              'This would duplicate a confirmed event for Everyone. Resolve matching dates before deleting this profile.',
            );
          members.removeWhere((x) => x['id'] == m['id']);
          for (final key in ['events', 'pending', 'lists', 'decks']) {
            for (final item in _rows(plan, key)) {
              if (item['who'] == m['id']) item['who'] = '';
            }
          }
        } else {
          if (p.invalidCollection(() {
            final text = m['name'].toString().trim();
            if (text.isEmpty) return 'Enter a name.';
            if (people.any(
              (other) =>
                  other['id'] != m['id'] &&
                  other['name'].toString().toLowerCase() == text.toLowerCase(),
            ))
              return 'Choose a distinct name.';
            return null;
          }))
            return;
          if (original == null && members.length >= 30)
            return p.fail('A family can have up to 30 profiles.');
          final saved = <String, dynamic>{
            ...m,
            'name': m['name'].toString().trim(),
          };
          if (original == null) {
            members.add(saved);
          } else {
            members[members.indexWhere((x) => x['id'] == m['id'])] = saved;
          }
        }
        if (await p.save(plan) && mounted) go(3, person: '');
      }

      return [
        if (store.pendingProfileId == m['id'] || !store.owner)
          _title(m['name'])
        else
          _input(
            'Name',
            m['name'],
            (v) => p.editText(() => m['name'] = v),
            max: 60,
            autofocus: original == null,
          ),
        _gap,
        if (store.canChangePicture(m['id'])) ...[
          PicturePicker(
            value: pictureOf(m),
            onChanged: (v) => p.update(() => setPicture(m, v)),
          ),
          _gap,
        ],
        if (store.owner)
          _select('Role', m['role'], const {
            'Child': 'Child',
            'Parent': 'Parent',
            'Member': 'Member',
          }, (v) => p.update(() => m['role'] = v))
        else
          _detail('Role · ${m['role']}'),
        _tiny,
        _detail(
          'The family owner manages profile names and roles. Changing a role leaves account access unchanged.',
        ),
        _gap,
        _detail('Calendar colour'),
        _tiny,
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final color in palette.entries)
              IconButton(
                tooltip: color.value,
                isSelected: m['color'] == color.key,
                style: IconButton.styleFrom(
                  backgroundColor: _color({'color': color.key}),
                  foregroundColor: _white,
                ),
                onPressed: () => p.update(() => m['color'] = color.key),
                icon: Icon(
                  m['color'] == color.key ? Icons.check : Icons.circle_outlined,
                ),
              ),
          ],
        ),
        _gap,
        _tip(
          store.pendingProfileId == m['id']
              ? 'Cancel the invitation before renaming or removing this profile.'
              : store.boundProfileIds.contains(m['id'])
              ? 'This profile also labels updates from its linked account. Only the family owner can rename it.'
              : 'This profile labels plans only. Manage account access separately under Sharing.',
        ),
        _space,
        _button(original == null ? 'Add member' : 'Save changes', save),
        if (store.owner &&
            original != null &&
            people.length > 1 &&
            !store.boundProfileIds.contains(m['id']) &&
            store.pendingProfileId != m['id']) ...[
          _gap,
          _button(
            'Delete profile',
            () => save(remove: true),
            secondary: true,
            danger: true,
          ),
        ],
      ];
    }, hasDraft: () => draft() != initial);
  }
}
