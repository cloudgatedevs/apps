part of 'planner.dart';

extension _Invitations on _PlannerState {
  void inviteMember() {
    final household = store.householdId;
    final actor = store.actorKey;
    String profile = '';
    String recipient = '';
    String? token;
    String? mailed;
    DateTime? expires;
    int? issuedRevision;
    String? issuedFor;
    bool copied = false;
    // The server returns the token only once. A newer revision can replace
    // an invite for the same profile, even with the same expiry timestamp.
    bool current() =>
        store.phase == Phase.planner &&
        store.owner &&
        !store.demo &&
        household != null &&
        store.householdId == household &&
        actor != null &&
        store.actorKey == actor &&
        issuedRevision == store.version &&
        issuedFor == profile &&
        store.pendingProfileId == profile &&
        !store.boundProfileIds.contains(profile) &&
        expires != null &&
        store.pendingExpiresAt == expires &&
        expires!.isAfter(DateTime.now());

    panel('Invite a member', (p) {
      if (!store.owner || store.demo)
        return [_detail('Only the family owner can invite a member.')];
      if (!canGenerateInvitations)
        return [
          _detail('The invitation link is not configured for this build.'),
        ];
      final choices = <String, String>{
        for (final person in people)
          if (!store.boundProfileIds.contains(person['id']))
            person['id']: '${person['name']} · ${person['role']}',
      };
      if (!choices.containsKey(profile))
        profile = choices.keys.firstOrNull ?? '';
      final active = store.pendingExpiresAt?.isAfter(DateTime.now()) == true
          ? store.pendingProfileId
          : null;
      final shown = token;

      Future<void> issue(bool email) async {
        final target = profile;
        final address = email ? recipient.trim().toLowerCase() : null;
        await p.run(() async {
          final value = await store.issueInvite(
            target,
            previewRecipient: address,
          );
          if (value == null) return false;
          token = email ? null : value;
          mailed = address;
          expires = store.pendingExpiresAt;
          issuedFor = target;
          issuedRevision = store.version;
          copied = false;
          return true;
        });
      }

      Future<void> copyLink() async {
        await p.run(() async {
          copied = false;
          if (store.busy || shown == null || shown != token || !current()) {
            throw const FormatException(
              'This invitation is no longer available. Check the profile and issue a new invitation.',
            );
          }
          try {
            await Clipboard.setData(
              ClipboardData(text: inviteUri(shown)),
            );
          } catch (_) {
            throw const FormatException(
              'Could not copy the invitation. Allow clipboard access or share the QR code privately.',
            );
          }
          copied = shown == token && current();
          return true;
        });
      }

      return [
        if (current() && (shown != null || mailed != null)) ...[
          if (shown != null) ...[
            Center(child: InviteQr(token: shown)),
            _gap,
            _detail(
              'Invite for ${name(profile)} · One use · Expires at ${_day(expires!.toLocal(), 'HH:mm')}',
            ),
            _gap,
            _button(
              copied ? 'Link copied' : 'Copy one-time link',
              store.busy ? null : copyLink,
              icon: copied ? Icons.check : Icons.copy_rounded,
              secondary: true,
            ),
            _tiny,
            _detail(
              'Share privately with ${name(profile)} only. Anyone who gets this link can sign in and join your family. Clear the clipboard after sharing.',
            ),
          ] else ...[
            _tip('Fictional inbox for $mailed · No email was sent.'),
            _gap,
            _detail(
              'One use for ${name(profile)} · Expires at ${_day(expires!.toLocal(), 'HH:mm')}',
            ),
          ],
          _gap,
          _detail(
            store.fictionalMailbox
                ? 'Select Join in the preview bar. ${mailed == null ? 'Choose Simulate QR scan' : 'Open the fictional inbox'} and register with made-up details.'
                : 'In another browser, sign in to Nest with your own account. Choose Join a family, paste the link and check the family and profile before confirming.',
          ),
        ] else ...[
          _detail(
            'Choose their calendar profile. They will sign in with their own account and can read and edit all family plans.',
          ),
          _gap,
          if (active != null) ...[
            _tip(
              'One invitation is open for ${name(active)}. Creating another will replace it.',
              warning: true,
            ),
            _gap,
          ],
          if (choices.isEmpty)
            _detail('All profiles are linked. Add a family member first.')
          else ...[
            _select(
              'Calendar profile',
              profile,
              choices,
              (id) => p.update(() => profile = id),
            ),
            _gap,
            _button(
              'Show one-time QR',
              () => issue(false),
              icon: Icons.qr_code_rounded,
            ),
            if (store.fictionalMailbox) ...[
              _space,
              _divider,
              _gap,
              Text('Fictional email', style: _type(18, weight: 700)),
              _tiny,
              _detail(
                'Preview a private invitation in the test inbox. Use a .test address only.',
              ),
              _gap,
              TextFormField(
                initialValue: recipient,
                onChanged: (v) => recipient = v,
                decoration: _decoration(
                  'Fictional address',
                  hint: 'james@example.test',
                ),
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                enableSuggestions: false,
                maxLength: 120,
              ),
              _gap,
              _button(
                'Preview email invite',
                () => issue(true),
                icon: Icons.mail_outline,
                secondary: true,
              ),
            ] else ...[
              _gap,
              _detail('Email delivery is unavailable in this build.'),
            ],
          ],
        ],
        if (active != null) ...[
          _gap,
          _button(
            'Cancel invitation',
            () => p.run(store.cancelInvite, dismiss: true),
            danger: true,
            secondary: true,
          ),
        ],
      ];
    });
  }
}
