import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'bridge_stub.dart' if (dart.library.js_interop) 'bridge.dart' as bridge;
import 'invite_qr.dart' show parseInvite;

part 'fixtures.dart';
part 'example.dart';
part 'assistant_plan.dart';

// The workflow uses Python len() before whitespace trimming. A decomposed
// accent and the components of an emoji sequence count individually.
const eventTitleLimit = 120;
bool invalidPlannerCharacter(String text) =>
    text.runes.any((n) => n == 0 || (n >= 0xd800 && n <= 0xdfff));
// Apply to the exact value that will cross the workflow boundary. Most form
// fields trim first. The event title has a visible, pre-trim counter.
String? plannerTextProblem(String value, int limit, String field) {
  if (value.runes.length > limit)
    return 'Shorten $field to $limit characters or fewer.';
  if (invalidPlannerCharacter(value))
    return 'Remove the invalid character from $field.';
  return null;
}

String? eventTitleProblem(String value) {
  if (value.trim().isEmpty) return 'Give this entry a title.';
  return plannerTextProblem(value, eventTitleLimit, 'the title');
}

Uri? assistantLink(String provider, String value) {
  final uri = Uri.tryParse(value);
  final allowed = switch (provider) {
    'chatgpt' => const {'chatgpt.com'},
    'claude' => const {'claude.ai'},
    _ => const <String>{},
  };
  if (uri == null ||
      uri.scheme != 'https' ||
      !allowed.contains(uri.host) ||
      uri.hasPort ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.pathSegments.where((s) => s.isNotEmpty).length < 2)
    return null;
  return uri;
}

typedef Json = Map<String, dynamic>;
typedef Transport = Future<String> Function(String operation, String body);
// Track the origin of an edit without adding local metadata to the JSON contract.
final _snapshot = Expando<Object>('Nest planner snapshot');
Json clonePlan(Json p) {
  final copy = jsonDecode(jsonEncode(p)) as Json;
  _snapshot[copy] = _snapshot[p];
  return copy;
}

final _random = Random.secure();
String newId() => List.generate(
  16,
  (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();
String _two(int n) => n.toString().padLeft(2, '0');
String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, "0")}-${_two(d.month)}-${_two(d.day)}';
bool sameEvent(Json a, Json b) =>
    a['who'] == b['who'] &&
    a['day'] == b['day'] &&
    a['time'] == b['time'] &&
    a['title'].toString().trim().toLowerCase() ==
        b['title'].toString().trim().toLowerCase();

// Match the workflow's ID comparisons. Do not infer an assignment from a
// linked list, a display name or the current viewer. A missing target must
// be resolved deliberately, never silently changed to Everyone.
bool _validReferences(Json plan) {
  Set<Object?> ids(String key) => {
    for (final row in plan[key] as List) row['id'],
  };
  final people = ids('people')..add('');
  final lists = ids('lists')..addAll(['', null]);
  final decks = ids('decks')..addAll(['', null]);
  for (final key in ['lists', 'decks', 'events', 'pending']) {
    for (final row in plan[key] as List) {
      if (!people.contains(row['who'])) return false;
      if ((key == 'events' || key == 'pending') &&
          (!lists.contains(row['listId']) || !decks.contains(row['deckId']))) {
        return false;
      }
    }
  }
  return true;
}

enum Phase { opening, welcome, setup, planner, failed, readOnly }

enum SignOutState { idle, waiting, uncertain, checking, active }

Json initialPlan(String name) => {
  'people': <Json>[
    {'id': newId(), 'name': name, 'color': '#7041ef', 'role': 'Parent'},
  ],
  'events': <Json>[],
  'pending': <Json>[],
  'lists': <Json>[],
  'decks': <Json>[],
  'notes': [],
  'source': '',
  'read': true,
};

const _messages = {
  'preview': 'Invitations and sign-in are off in this preview. Use the fictional accounts above.',
  'invalid': 'Check the dates, names and lengths, then try again.',
  'limit': 'This planner has reached a size limit. Try a smaller change.',
  'session': 'Your sign-in expired. Sign in again to open your family.',
  'denied': 'Access was denied. Check your Cloudgate app account.',
  'not_found':
      'That invite is invalid or has changed. Ask for the current code.',
  'not_member': 'You no longer belong to this household.',
  'already_member': 'You already belong to a family. Refresh to open it.',
  'owner_only': 'Only the household owner can do that.',
  'profile_locked': 'That profile change is restricted. Check the linked account, family owner and pending invitations.',
  'owner_required': 'The owner cannot leave the household.',
  'missing': 'Cloudgate couldn’t find the Nest planner service. Check that the state workflow is available.',
  'workflow_version': 'You signed in, but this family uses an older Nest workflow. Update the workflows to open the planner.',
  'planner_response': 'You signed in, but the planner returned incomplete data. Check the Nest workflows.',
  'conflict': 'Someone updated this planner. Your change was not saved. Review the latest plan and try again.',
  'review_latest': 'The family plan changed again while saving. Check the latest plan before making another change.',
  'save_unknown': 'Nest couldn’t confirm your change. Check the latest plan before trying again. It may already be saved.',
  'duplicate': 'An event with this title, person, date and time already exists. Nothing was saved.',
  'rate': 'Too many updates. Wait a moment and refresh.',
  'local_only': 'Open this build at its original Nest address to sign in.',
  'unavailable': 'Cannot reach Nest. Check the connection and try again.',
  'native_setup': 'Mobile sign-in needs a hosted Nest service and a verified return link. Try the sample family on this build.',
  'web_only': 'Finish sign-up and use Nest in the browser. This build cannot yet return a session to the phone.',
  'return_failed': 'Sign-in didn’t finish. Start again from Nest.',
  'push_blocked': 'Allow notifications for Nest in your browser’s site settings, then check again.',
  'push_cancelled':
      'Notification permission was dismissed. Check again to retry.',
  'push_failed': 'Couldn’t confirm notification settings. Check again.',
  'push_cleanup': 'Couldn’t confirm removal. Check again or block notifications in your browser.',
};

class NestStore extends ChangeNotifier {
  NestStore({Transport? transport, this.fictionalMailbox = false})
    : assert(!fictionalMailbox || transport != null),
      _transport = transport ?? bridge.call;
  final bool fictionalMailbox;
  final Transport _transport;
  String? _invitation;
  Timer? _inviteTimer;
  bool get hasInvitation => _invitation != null;
  String? get invitation => _invitation;
  void rememberInvitation(String value) {
    if (_disposed ||
        signingOut ||
        (phase != Phase.welcome && phase != Phase.setup) ||
        busy ||
        parseInvite(value) == null ||
        hasInvitation)
      return;
    _invitation = value;
    _inviteTimer = Timer(const Duration(minutes: 10), forgetInvitation);
    notifyListeners();
  }

  String? takeInvitation() {
    final result = _invitation;
    _invitation = null;
    _inviteTimer?.cancel();
    return result;
  }

  void forgetInvitation() {
    takeInvitation();
    if (!_disposed) notifyListeners();
  }

  void expireMobile() {
    if (_disposed || demo) return;
    if (signingOut) {
      // Closing an adapter can signal expiry synchronously during sign-out.
      // Never let that callback hide an unconfirmed server result.
      if (_signOut == SignOutState.active) {
        _signOut = SignOutState.uncertain;
        notifyListeners();
      }
      return;
    }
    takeInvitation();
    _clear();
    phase = Phase.welcome;
    needsReconnect = kIsWeb;
    error = _messages['session'];
    notifyListeners();
  }

  Phase phase = Phase.opening;
  SignOutState _signOut = SignOutState.idle;
  SignOutState get signOutState => _signOut;
  bool get signingOut => _signOut != SignOutState.idle;
  bool needsReconnect = false;
  bool _retryState = false;
  int _editEpoch = 0;
  int get editEpoch => _editEpoch;
  String? _checkReason;
  bool get needsSaveCheck => _checkReason != null;
  String householdName = '', _identityName = '';
  List<String> localAgenda = const [];
  // The secure browser SDK reports session status only. In a household the
  // workflow can separately resolve a name for this signed-in actor.
  String get displayName =>
      _identityName.isNotEmpty ? _identityName : _boundName(_actorKey) ?? '';
  String? _householdId;
  String? get householdId => _householdId;
  String? _actorKey;
  String? get actorKey => _actorKey;
  String? _linkedProfileId;
  String? get linkedProfileId => _linkedProfileId;
  bool canChangePicture(String profileId) =>
      demo ||
      (profileId.isNotEmpty &&
          (_linkedProfileId == profileId ||
              (owner && !boundProfileIds.contains(profileId))));
  Map<String, String> _actorNames = {};
  Set<String> boundProfileIds = {};
  String? pendingProfileId;
  DateTime? pendingExpiresAt;
  String feedbackAuthor(Json entry) {
    if (demo) return 'Sarah (demo)';
    if (_actorKey != null && entry['actorKey'] == _actorKey) return 'You';
    // Only names provided alongside the authenticated membership are eligible.
    // Never infer the speaker from a filter, a chore target or an editable note.
    final label = _boundName(entry['actorKey']);
    if (label != null) {
      return entry['by'] == 'Family owner' ? '$label (owner)' : label;
    }
    return (entry['by'] as String?)?.isNotEmpty == true
        ? entry['by']
        : 'Family member';
  }

  String? _boundName(Object? actor) {
    final label = _actorNames[actor]?.trim();
    if (label != null &&
        label.isNotEmpty &&
        label.length <= 60 &&
        !RegExp(
          r'^(you|family owner|member [0-9a-f]{8}|[0-9]+)$|[@\x00-\x1f\u202a-\u202e\u2066-\u2069]',
          caseSensitive: false,
        ).hasMatch(label) &&
        _actorNames.values
                .where((n) => n.trim().toLowerCase() == label.toLowerCase())
                .length ==
            1) {
      return label;
    }
    return null;
  }

  int memberCount = 0;
  DateTime? lastSynced;
  String personalProfileId = '';
  int _writes = 0;
  final _preference = <String, String>{};
  bool get canPickFile => kIsWeb;
  bool get nativePreview =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  Uri? _assistant(String provider) =>
      assistantLink(provider, switch (provider) {
        'chatgpt' => const String.fromEnvironment('NEST_CHATGPT_LINK'),
        'claude' => const String.fromEnvironment('NEST_CLAUDE_LINK'),
        _ => '',
      });
  bool canOpenAssistant(String provider) => _assistant(provider) != null;
  Future<bool> openAssistant(String provider) async {
    final target = _assistant(provider);
    if (target == null) return false;
    return (await _call('assistant', {'url': target.toString()}))['ok'] == true;
  }

  void useProfile(String id) {
    if (phase != Phase.planner ||
        (id.isNotEmpty && !(_plan['people'] as List).any((p) => p['id'] == id)))
      return;
    personalProfileId = id;
    if (_householdId != null) {
      _preference[_householdId!] = id;
      unawaited(
        _call('preference', {'householdId': _householdId, 'profile': id}),
      );
    }
    notifyListeners();
  }

  void report(Json plan, String action, String subject, {String note = ''}) {
    // The server supplies the actual account, role and time. A calendar profile
    // is a target for events and reminders, never a source of authority.
    final notes = plan['notes'] as List;
    notes.insert(0, <String, dynamic>{
      'id': newId(),
      'by': demo ? 'Sarah (demo)' : '',
      'actorKey': '',
      'at': demo ? DateTime.now().toUtc().toIso8601String() : '',
      'action': action,
      'subject': subject.trim(),
      'note': note.trim(),
    });
    if (notes.length > 60) notes.removeRange(60, notes.length);
  }

  final _seen = <String>{};
  Iterable<String> get _activity => [
    ...?_plan['pending'] as List?,
    ...?_plan['notes'] as List?,
  ].map((row) => row['id'] as String);
  bool get inboxUnread => _activity.any((id) => !_seen.contains(id));
  void markInboxSeen() {
    if (!inboxUnread) return;
    _seen.addAll(_activity);
    notifyListeners();
  }

  // Cloudgate receipts belong to the signed-in account. They never travel
  // with the shared planner, member selection or the family "seen" set.
  bool get canUseAlerts => kIsWeb && !demo && phase == Phase.planner;
  bool get _alertsActive =>
      !_disposed && !signingOut && !demo && phase == Phase.planner &&
      canUseAlerts && _actorKey != null && _householdId != null;
  int _alertsEpoch = 0, _countRequest = 0, _alertSkip = 0;
  int? unreadAlerts;
  bool moreAlerts = false, loadingAlerts = false;
  String? alertsError;
  List<Json> accountAlerts = const [];

  void _forgetAlerts() {
    _alertsEpoch++;
    _countRequest++;
    _alertSkip = 0;
    unreadAlerts = null;
    alertsError = null;
    moreAlerts = loadingAlerts = false;
    accountAlerts = const [];
  }

  bool _alertSession(Json result, int epoch) {
    if (!_alertsActive || epoch != _alertsEpoch) return false;
    if (result['error'] != 'session') return true;
    expireMobile();
    return false;
  }

  Future<void> refreshAlertCount() async {
    if (!_alertsActive || loadingAlerts) return;
    final epoch = _alertsEpoch, request = ++_countRequest;
    final data = await _call('alertCount');
    if (request != _countRequest || !_alertSession(data, epoch)) return;
    final n = data['unreadCount'];
    if (data['ok'] == true && n is int && n >= 0 && n != unreadAlerts) {
      unreadAlerts = n;
      notifyListeners();
    }
  }

  Future<bool> refreshAlerts({bool more = false}) async {
    if (!_alertsActive || loadingAlerts || (more && !moreAlerts)) return false;
    final epoch = _alertsEpoch, skip = more ? _alertSkip : 0;
    loadingAlerts = true;
    alertsError = null;
    notifyListeners();
    final result = await _call('alerts', {'skip': skip});
    if (!_alertSession(result, epoch)) return false;
    final items = result['items'], total = result['totalCount'];
    if (result['ok'] == true && total is int && total >= 0 &&
        items is List && items.length <= 20 &&
        items.every((row) => row is Json && row['id'] is String &&
            row['title'] is String && row['body'] is String &&
            row['creationTime'] is String && DateTime.tryParse(row['creationTime']) != null &&
            (row['readAtUtc'] == null || row['readAtUtc'] is String))) {
      // New deliveries can move the page boundary between reads.
      final byId = <String, Json>{
        if (more) for (final row in accountAlerts) row['id']: row,
        for (final row in items.cast<Json>()) row['id']: row,
      };
      accountAlerts = List.unmodifiable(byId.values);
      _alertSkip = skip + items.length;
      moreAlerts = items.isNotEmpty && _alertSkip < total;
    } else {
      alertsError = 'Couldn’t load Cloudgate alerts. Try again.';
    }
    loadingAlerts = false;
    notifyListeners();
    if (alertsError == null) unawaited(refreshAlertCount());
    return alertsError == null;
  }

  Future<bool> markAlertRead(String id) async {
    if (!_alertsActive || loadingAlerts ||
        !accountAlerts.any((row) => row['id'] == id && row['readAtUtc'] == null &&
            row['isRead'] != true)) {
      return false;
    }
    final epoch = _alertsEpoch;
    _countRequest++;
    loadingAlerts = true;
    alertsError = null;
    notifyListeners();
    final result = await _call('alertRead', {'id': id});
    if (!_alertSession(result, epoch)) return false;
    if (result['ok'] == true && result['read'] == true) {
      // /read acknowledges the receipt but supplies no timestamp. Fetch the
      // authoritative count separately, including other apps and devices.
      accountAlerts = List.unmodifiable([
        for (final row in accountAlerts)
          if (row['id'] == id)
            {...row, 'isRead': true}
          else
            row,
      ]);
    } else {
      alertsError = 'Couldn’t confirm the read status. Refresh alerts to check.';
    }
    loadingAlerts = false;
    notifyListeners();
    unawaited(refreshAlertCount());
    return alertsError == null;
  }

  String? inviteCode, error;
  bool demo = false, busy = false, owner = false;
  int _version = 0, _generation = 0;
  int get version => _version;
  bool _checking = false;
  Json _plan = {};
  Json get plan => _plan;
  Timer? _timer;
  bool _disposed = false;
  bool _current(int gen) => !_disposed && gen == _generation;

  Future<Json> _call(String action, [Json? body]) async {
    try {
      final value = jsonDecode(
        await _transport(action, jsonEncode(body ?? {})).timeout(
          action == 'signup' || action == 'login'
              ? const Duration(minutes: 11)
              : action == 'pushEnable'
              ? const Duration(minutes: 2)
              : const Duration(seconds: 36),
        ),
      );
      if (value is Json && value['ok'] is bool) return value;
    } catch (_) {
      /* Keep tokens, workflow errors and family data out of the UI. */
    }
    return {'ok': false, 'error': 'unavailable'};
  }

  void _forgetHousehold() {
    _forgetAlerts();
    localAgenda = const [];
    _checkReason = null;
    _timer?.cancel();
    _seen.clear();
    _householdId = null;
    _actorKey = null;
    _linkedProfileId = null;
    _actorNames = {};
    boundProfileIds = {};
    pendingProfileId = null;
    pendingExpiresAt = null;
    personalProfileId = '';
    memberCount = 0;
    lastSynced = null;
    _plan = {};
    householdName = '';
    inviteCode = null;
    owner = false;
    _version = 0;
  }

  void _clear() {
    _forgetHousehold();
    needsReconnect = _retryState = false;
    error = null;
    demo = false;
    busy = false;
    _checking = false;
    _identityName = '';
    _preference.clear();
    _generation++;
  }

  Future<void> open() async {
    if (_disposed || signingOut) return;
    _clear();
    final gen = _generation;
    phase = Phase.opening;
    notifyListeners();
    final status = await _call('init');
    if (!_current(gen)) return;
    if (status['ok'] != true || status['signedIn'] != true) {
      // A retry may recheck the session before reading membership. Keep an
      // existing invitation only across a transient failure, never sign-out.
      if (hasInvitation && _retryable(status['error'])) {
        phase = Phase.failed;
      } else {
        takeInvitation();
        phase = Phase.welcome;
      }
      needsReconnect = status['ok'] != true || status['signedIn'] != false;
      error =
          _messages[status['error']] ??
          (needsReconnect ? _messages['unavailable'] : null);
      notifyListeners();
      return;
    }
    final label = status['name'] is String
        ? (status['name'] as String).trim()
        : '';
    _identityName = RegExp(r'^\d+$').hasMatch(label) || label.contains('@')
        ? ''
        : label;
    final choice = status['preference'];
    if (choice is Json &&
        choice['householdId'] is String &&
        choice['profile'] is String) {
      _preference[choice['householdId']] = choice['profile'];
    }
    _retryState = true;
    await refresh();
  }

  Future<void> retry() async {
    if (_disposed ||
        busy ||
        signingOut ||
        (phase != Phase.failed && phase != Phase.readOnly))
      return;
    if (phase == Phase.readOnly) _forgetHousehold();
    if (!_retryState) return open();
    // The SDK already has an active channel. Retrying init would be rejected.
    phase = Phase.opening;
    error = null;
    await refresh();
  }

  static bool _retryable(Object? code) =>
      code == 'unavailable' || code == 'rate';

  Future<void> login({bool register = false}) async {
    if (_disposed || busy || signingOut || needsReconnect) return;
    final gen = _generation;
    busy = true;
    error = null;
    notifyListeners();
    final result = await _call(register ? 'signup' : 'login');
    if (!_current(gen)) return;
    if (result['ok'] == true && result['reopen'] == true) {
      await open();
      return;
    }
    if (result['ok'] != true) {
      needsReconnect = result['error'] == 'session';
      error = _messages[result['error']] ?? _messages['unavailable'];
    }
    busy = false;
    notifyListeners();
  }

  void explore() {
    if (_disposed || signingOut) return;
    takeInvitation();
    _clear();
    demo = true;
    owner = true;
    _identityName = 'Sarah';
    householdName = 'Sample family';
    _plan = examplePlan(DateTime.now());
    phase = Phase.planner;
    notifyListeners();
  }

  Future<void> signOut() async {
    if (_disposed || (signingOut && _signOut != SignOutState.active)) return;
    takeInvitation();
    final revoke = !demo;
    _clear();
    final gen = _generation;
    phase = Phase.welcome;
    if (!revoke) {
      notifyListeners();
      return;
    }
    _signOut = SignOutState.waiting;
    busy = true;
    notifyListeners();
    final result = await _call('logout');
    if (!_current(gen)) return;
    busy = false;
    _signOut = result['ok'] == true && result.length == 1
        ? SignOutState.idle
        : SignOutState.uncertain;
    notifyListeners();
  }

  Future<void> checkSignOut() async {
    if (_disposed || busy || _signOut != SignOutState.uncertain) return;
    final gen = _generation;
    _signOut = SignOutState.checking;
    busy = true;
    notifyListeners();
    // Do not use open(): a shared browser might have a different account.
    // A status check must never fetch a household or sign out another user.
    final status = await _call('init');
    if (!_current(gen)) return;
    busy = false;
    if (status['ok'] != true || status['signedIn'] is! bool) {
      _signOut = SignOutState.uncertain;
    } else if (status['signedIn'] == true) {
      _signOut = SignOutState.active;
    } else {
      _signOut = SignOutState.idle;
    }
    notifyListeners();
  }

  bool _accept(Json result, {bool background = false}) {
    // Only the loopback login build receives this projection. It never has
    // the membership identifiers or edit capabilities of a current planner.
    if (const bool.fromEnvironment('NEST_LOCAL_REVIEW') &&
        phase == Phase.opening &&
        result['ok'] == true &&
        result['localAgenda'] is List &&
        result['family'] is String &&
        (result['localAgenda'] as List).every((item) => item is String)) {
      _forgetHousehold();
      takeInvitation();
      householdName = result['family'];
      localAgenda = List<String>.unmodifiable(result['localAgenda']);
      error = null;
      phase = Phase.readOnly;
      return true;
    }
    if (result['ok'] != true || !result.containsKey('household')) {
      final code = result['error'];
      if (code == 'session') {
        takeInvitation();
        _clear();
        phase = Phase.welcome;
        needsReconnect = kIsWeb;
      } else if (code == 'not_member') {
        _forgetHousehold();
        phase = Phase.setup;
      } else if (phase == Phase.opening) {
        // Retry uses the original invitation and deadline. Only a successful
        // state read can decide that this account already belongs to a family.
        if (!_retryable(code)) takeInvitation();
        phase = Phase.failed;
      }
      error = _messages[code] ?? _messages['unavailable'];
      return false;
    }
    final home = result['household'];
    if (home == null) {
      _forgetHousehold();
      phase = Phase.setup;
      error = null;
      return true;
    }
    if (home is! Json ||
        home['householdId'] is! String ||
        !RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$')
            .hasMatch(home['householdId']) ||
        home['actorKey'] is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(home['actorKey']) ||
        home['memberCount'] is! int ||
        home['memberCount'] < 1 ||
        home['version'] is! int ||
        home['name'] is! String ||
        home['plan'] is! Json ||
        home['owner'] is! bool ||
        ![
          'people',
          'events',
          'lists',
          'decks',
          'pending',
          'notes',
        ].every((k) => home['plan'][k] is List) ||
        (home['plan']['people'] as List).isEmpty) {
      error = 'The planner response was incomplete. Refresh to try again.';
      if (phase == Phase.opening) {
        takeInvitation();
        phase = Phase.failed;
      }
      return false;
    }
    final different =
        _householdId != home['householdId'] || _actorKey != home['actorKey'];
    if (!different && home['version'] < _version) {
      error = 'The planner returned an older version. Refresh to check again.';
      return false;
    }
    if (_actorKey != null && _actorKey != home['actorKey']) {
      _preference.clear();
      _identityName = '';
    }
    if (different) {
      _seen.clear();
      _forgetAlerts();
    }
    if (different || phase != Phase.planner || _version != home['version']) {
      _plan = home['plan'] as Json;
      _snapshot[_plan] = Object();
      _seen.retainAll(_activity);
      _version = home['version'] as int;
    }
    _householdId = home['householdId'];
    _actorKey = home['actorKey'];
    _linkedProfileId = home['profileId'] is String ? home['profileId'] : null;
    _actorNames = {
      if (home['actorNames'] is Json)
        for (final pair in (home['actorNames'] as Json).entries)
          if (RegExp(r'^[0-9a-f]{64}$').hasMatch(pair.key) &&
              pair.value is String)
            pair.key: pair.value as String,
    };
    boundProfileIds = home['boundProfileIds'] is List
        ? (home['boundProfileIds'] as List).whereType<String>().toSet()
        : {};
    pendingProfileId = home['owner'] && home['pendingProfileId'] is String
        ? home['pendingProfileId']
        : null;
    pendingExpiresAt = pendingProfileId == null
        ? null
        : DateTime.tryParse(home['pendingExpiresAt']?.toString() ?? '');
    final preferred = _preference[_householdId] ?? home['profileId'] ?? '';
    personalProfileId =
        (_plan['people'] as List).any((p) => p['id'] == preferred)
        ? preferred
        : '';
    memberCount = home['memberCount'];
    lastSynced = DateTime.now();
    householdName = home['name'];
    owner = home['owner'];
    inviteCode = owner ? home['inviteCode'] as String? : null;
    if (phase != Phase.planner) {
      _timer?.cancel();
      _timer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _read(background: true),
      );
    }
    takeInvitation();
    phase = Phase.planner;
    if (!background || error == _messages['unavailable']) error = null;
    return true;
  }

  Future<bool> _read({bool background = false}) async {
    if (demo) return true;
    if (background && needsSaveCheck) return false;
    if (_checking ||
        busy ||
        signingOut ||
        _disposed ||
        phase == Phase.welcome ||
        phase == Phase.readOnly)
      return false;
    _checking = true;
    final gen = _generation;
    if (!background) {
      busy = true;
      notifyListeners();
    }
    final before = _version;
    final beforeHome = _householdId;
    final beforeActor = _actorKey;
    final beforeCount = memberCount;
    final beforeMembership = jsonEncode([
      _actorNames,
      boundProfileIds.toList(),
      pendingProfileId,
      pendingExpiresAt?.toIso8601String(),
    ]);
    final beforeWrite = _writes;
    final data = await _call('state');
    if (!_current(gen)) return false;
    _checking = false;
    if (background &&
        (busy ||
            _version != before ||
            beforeHome != _householdId ||
            beforeWrite != _writes))
      return false;
    busy = false;
    final previous = error;
    final reason = _checkReason;
    final ok = _accept(data, background: background);
    if (ok && reason != null) {
      _checkReason = null;
      error = _messages[reason];
    }
    if (!background ||
        before != _version ||
        beforeHome != _householdId ||
        beforeActor != _actorKey ||
        beforeCount != memberCount ||
        beforeMembership !=
            jsonEncode([
              _actorNames,
              boundProfileIds.toList(),
              pendingProfileId,
              pendingExpiresAt?.toIso8601String(),
            ]) ||
        previous != error ||
        phase != Phase.planner)
      notifyListeners();
    return ok;
  }

  Future<bool> refresh() => _read();

  bool get canManagePush => kIsWeb && !demo;

  // A null choice only checks status. The permission request must start
  // directly from the button tap, without an intervening refresh or await.
  Future<Json> browserPush([bool? enable]) => _pushRequest(switch (enable) {
    null => 'pushStatus',
    true => 'pushEnable',
    false => 'pushDisable',
  });

  Future<Json> loginPushOffer() => _pushRequest('pushOffer');

  Future<Json> _pushRequest(String operation) async {
    if (_disposed ||
        demo ||
        !canManagePush ||
        phase != Phase.planner ||
        signingOut ||
        needsSaveCheck ||
        _actorKey == null ||
        _householdId == null) {
      throw FormatException(_messages['denied']!);
    }
    if (busy || _checking) {
      throw const FormatException(
        'Nest is refreshing. Check again in a moment.',
      );
    }
    final gen = _generation, actor = _actorKey, home = _householdId;
    busy = true;
    notifyListeners();
    final data = await _call(operation);
    if (!_current(gen)) throw FormatException(_messages['session']!);
    busy = false;
    final current = actor == _actorKey && home == _householdId;
    if (current && data['error'] == 'session') _accept(data);
    notifyListeners();
    if (!current) throw FormatException(_messages['session']!);
    if (operation == 'pushOffer' && data['ok'] == true && data['offer'] == false) {
      return data;
    }
    if (data['error'] == 'invalid') {
      throw const FormatException(
        'Couldn’t check browser notifications. Reload Nest and try again.',
      );
    }
    if (data['ok'] != true ||
        data['configured'] is! bool ||
        data['supported'] is! bool ||
        data['enabled'] is! bool ||
        data['subscribed'] is! bool ||
        !const {
          'default',
          'denied',
          'granted',
          'unsupported',
        }.contains(data['permission'])) {
      throw FormatException(
        _messages[data['error']] ?? _messages['push_failed']!,
      );
    }
    return data;
  }

  Future<bool> _change(
    String action,
    Json body, {
    void Function(Json)? onAccepted,
  }) async {
    if (busy || _disposed || demo || signingOut || needsSaveCheck) return false;
    // The SDK allows one request per channel. Never race a poll, discard its
    // reply, or silently queue a write based on the earlier snapshot.
    if (_checking) {
      error = 'Nest is refreshing. Wait for it to finish and check the plan before saving.';
      notifyListeners();
      return false;
    }
    final gen = _generation;
    _writes++;
    busy = true;
    error = null;
    notifyListeners();
    final response = await _call(action, body);
    if (!_current(gen)) return false;
    final code = response['error'];
    final uncertain =
        code == 'unavailable' ||
        (response['ok'] == true && !response.containsKey('household'));
    if (uncertain ||
        code == 'review_latest' ||
        code == 'conflict' ||
        (action == 'household' && code == 'already_member')) {
      // A timeout cannot say whether the server committed. Never replay a
      // mutation. Refresh once. If the read also fails, allow reads and
      // sign-out only. A new editor cannot reuse the previous intent.
      final reason = uncertain ? 'save_unknown' : code as String;
      final latest = await _call('state');
      if (!_current(gen)) return false;
      busy = false;
      final verified = _accept(latest);
      if (phase != Phase.welcome && latest['error'] != 'not_member') {
        if (!verified || reason != 'conflict') {
          _editEpoch++;
          _snapshot[_plan] = Object();
          takeInvitation();
        }
        if (!verified) _checkReason = reason;
        error = _messages[reason];
      }
      notifyListeners();
      return false;
    }
    busy = false;
    final ok = _accept(response);
    if (ok) onAccepted?.call(response);
    notifyListeners();
    return ok;
  }

  Future<bool> create(
    String name,
    String firstName, {
    String? avatar,
    String? photo,
  }) {
    if (phase != Phase.setup) return Future.value(false);
    final plan = initialPlan(firstName.trim());
    if (photo != null)
      plan['people'].first['photo'] = photo;
    else if (avatar != null)
      plan['people'].first['avatar'] = avatar;
    return _change('household', {
      'action': 'create',
      'name': name.trim(),
      'plan': plan,
    });
  }

  Future<({String family, String profile})?> inspectInvitation(
    String uri,
  ) async {
    final token = parseInvite(uri);
    if (token == null ||
        busy ||
        phase != Phase.setup ||
        _disposed ||
        needsSaveCheck)
      return null;
    final gen = _generation;
    busy = true;
    error = null;
    notifyListeners();
    final result = await _call('household', {
      'action': 'inspect',
      'inviteToken': token,
    });
    if (!_current(gen)) return null;
    busy = false;
    final target = result['invitation'];
    if (result['ok'] != true ||
        target is! Json ||
        target['family'] is! String ||
        target['profile'] is! String ||
        target['family'].trim().isEmpty ||
        target['profile'].trim().isEmpty) {
      _accept(
        result['ok'] == true ? {'ok': false, 'error': 'not_found'} : result,
      );
      notifyListeners();
      return null;
    }
    notifyListeners();
    return (
      family: target['family'] as String,
      profile: target['profile'] as String,
    );
  }

  Future<bool> join(String code) {
    if (phase != Phase.setup) return Future.value(false);
    final token = parseInvite(code);
    if (token != null)
      return _change('household', {'action': 'redeem', 'inviteToken': token});
    return _change('household', {
      'action': 'join',
      'inviteCode': code.trim().replaceAll(RegExp('[ -]'), '').toLowerCase(),
    });
  }

  Future<String?> issueInvite(
    String profile, {
    String? previewRecipient,
  }) async {
    if (!owner ||
        phase != Phase.planner ||
        _householdId == null ||
        boundProfileIds.contains(profile) ||
        !_hasProfile(profile))
      return null;
    if (previewRecipient != null &&
        (!fictionalMailbox ||
            !RegExp(r'^[a-z0-9._+-]+@[a-z0-9.-]+\.test$')
                .hasMatch(previewRecipient))) {
      throw const FormatException('Use a fictional address ending in .test.');
    }
    String? token;
    final ok = await _change(
      'household',
      {
        'action': 'issue',
        'householdId': _householdId,
        'profileId': profile,
        if (previewRecipient != null) 'fixtureRecipient': previewRecipient,
      },
      onAccepted: (row) {
        if (owner &&
            pendingProfileId == profile &&
            row['inviteToken'] is String &&
            RegExp(r'^[a-f0-9]{48}$').hasMatch(row['inviteToken']))
          token = row['inviteToken'];
      },
    );
    return ok ? token : null;
  }

  bool _hasProfile(String id) =>
      (_plan['people'] as List).any((p) => p['id'] == id);
  Future<bool> cancelInvite() =>
      owner ? _membership('cancel') : Future.value(false);
  Future<bool> _membership(String action) async {
    if (phase != Phase.planner || _householdId == null) return false;
    if (owner == (action == 'leave')) {
      error = _messages[owner ? 'owner_required' : 'owner_only'];
      notifyListeners();
      return false;
    }
    return _change('household', {
      'action': action,
      'householdId': _householdId,
    });
  }

  Future<bool> revokeAccess() => _membership('revoke');
  Future<bool> rotateInvite() => _membership('rotate');
  Future<bool> leave() => _membership('leave');
  Future<bool> save(Json next) async {
    if (phase != Phase.planner || busy) return false;
    if (!_validReferences(next)) {
      error = 'A profile, checklist or deck is missing. Check the latest plan and choose a current assignment.';
      notifyListeners();
      return false;
    }
    if (jsonEncode(next).length > 400000) {
      error = _messages['limit'];
      notifyListeners();
      return false;
    }
    if (demo) {
      _plan = clonePlan(next);
      _version++;
      error = null;
      notifyListeners();
      return true;
    }
    if (_householdId == null ||
        _snapshot[next] == null ||
        !identical(_snapshot[next], _snapshot[_plan])) {
      error = _messages['conflict'];
      notifyListeners();
      return false;
    }
    return _change('save', {
      'householdId': _householdId,
      'version': _version,
      'plan': next,
    });
  }

  Future<String?> pickSchedule() => _pick('schedule');
  Future<String?> pickStudy({required bool answers}) =>
      _pick(answers ? 'answers' : 'study');

  Future<String?> _pick(String kind) async {
    final raw = jsonDecode(await bridge.pick(kind)) as Json;
    if (raw['error'] != null) throw FormatException(raw['error']);
    return raw['text'] as String?;
  }

  List<Json> parseSchedule(String text, String who, int year) =>
      parseFixtures(text, who, year);
  @override
  void dispose() {
    _disposed = true;
    _forgetAlerts();
    takeInvitation();
    _timer?.cancel();
    super.dispose();
  }
}
