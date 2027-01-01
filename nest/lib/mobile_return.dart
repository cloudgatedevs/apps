import 'dart:async';
import 'dart:convert';
import 'dart:math';

const mobileHandoffEnabled = bool.fromEnvironment('NEST_ENABLE_HANDOFF');

// Browser-to-Nest is a separate session from the assistant's MCP grant.
// These are build inputs only. No host may come from an incoming link.
class MobileSites {
  const MobileSites(this.broker, this.links, this.gateway);
  final String broker, links, gateway;

  static const configured = MobileSites(
    String.fromEnvironment('NEST_HANDOFF_ORIGIN'),
    String.fromEnvironment('NEST_LINK_ORIGIN'),
    String.fromEnvironment('NEST_GATEWAY_ORIGIN'),
  );

  static bool _origin(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || value != 'https://${uri.host}' || uri.host.length > 253)
      return false;
    final labels = uri.host.split('.');
    return labels.length >= 2 &&
        RegExp(r'^[a-z]{2,63}$').hasMatch(labels.last) &&
        labels.every(
          (part) =>
              RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$').hasMatch(part),
        );
  }

  bool get valid =>
      {broker, links, gateway}.length == 3 &&
      // The version 6-M invitation holds 106 ASCII bytes including the
      // scheme, 44-byte DNS name, /join# and 48-byte invitation.
      links.length <= 52 &&
      [broker, links, gateway].every(_origin);
  String get callback => '$links/mobile/return';

  // An invitation is untrusted input to the review screen, never a session.
  String? invitation(String raw) {
    final prefix = '$links/join#';
    if (!valid || !raw.startsWith(prefix) || raw.length != prefix.length + 48)
      return null;
    final token = raw.substring(prefix.length);
    return RegExp(r'^[a-f0-9]{48}$').hasMatch(token)
        ? 'nest://join#$token'
        : null;
  }
}

typedef Request = Future<Map<String, dynamic>> Function(
  Uri endpoint,
  Map<String, dynamic>? body,
  String? bearer,
);

String _random() {
  final random = Random.secure();
  return base64UrlEncode(List<int>.generate(32, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

class _Attempt {
  _Attempt(this.state, this.verifier, this.expires);
  final String state, verifier;
  final DateTime expires;
  final done = Completer<String>();
  bool accepting = false;
  Timer? timer;
}

class MobileReturn {
  MobileReturn({
    required this.sites,
    required this.request,
    required this.openBrowser,
    required this.challenge,
    this.random = _random,
    this.now = DateTime.now,
  });
  final MobileSites sites;
  final Request request;
  final Future<bool> Function(String url) openBrowser;
  final Future<String?> Function(String verifier) challenge;
  final String Function() random;
  final DateTime Function() now;
  _Attempt? _attempt;
  String? _bearer;
  DateTime? _expires;
  Timer? _timer;
  void Function()? onExpiry;
  void checkExpiry() {
    if (_expires == null || now().isBefore(_expires!)) return;
    clear();
    onExpiry?.call();
  }

  String _name = '';
  Map<String, dynamic>? _preference;
  static final _opaque = RegExp(r'^[a-zA-Z0-9_-]{43}$');
  static const _failed = '{"ok":false,"error":"return_failed"}';
  static const _closed = '{"ok":false,"error":"session"}';
  static const _ok = '{"ok":true}';

  void _end(_Attempt attempt, String result) {
    if (_attempt != attempt) return;
    _attempt = null;
    attempt.timer?.cancel();
    attempt.done.complete(result);
  }

  void clear() {
    final attempt = _attempt;
    if (attempt != null) _end(attempt, _failed);
    _bearer = null;
    _name = '';
    _expires = null;
    _timer?.cancel();
    _preference = null;
  }

  bool _active(_Attempt attempt) {
    if (_attempt != attempt) return false;
    if (now().isBefore(attempt.expires)) return true;
    _end(attempt, _failed);
    return false;
  }

  Future<String> _begin(bool signup) async {
    if (_attempt != null || _bearer != null) return _failed;
    final attempt = _Attempt(
      random(),
      random(),
      now().add(const Duration(minutes: 10)),
    );
    _attempt = attempt;
    attempt.timer = Timer(
      const Duration(minutes: 10),
      () => _end(attempt, _failed),
    );
    try {
      final digest = await challenge(attempt.verifier)
          .timeout(const Duration(seconds: 5));
      if (!_active(attempt)) return await attempt.done.future;
      if (digest == null ||
          !_opaque.hasMatch(digest) ||
          digest == attempt.verifier) {
        _end(attempt, _failed);
        return await attempt.done.future;
      }
      final uri =
          Uri.parse(
            '${sites.broker}/mobile/sbx/${signup ? 'signup' : 'signin'}',
          ).replace(
            queryParameters: {
              'redirect_uri': sites.callback,
              'state': attempt.state,
              'code_challenge': digest,
              'code_challenge_method': 'S256',
            },
          );
      attempt.accepting = true;
      if (!await openBrowser(uri.toString())
          .timeout(const Duration(seconds: 10)))
        _end(attempt, _failed);
    } catch (_) {
      _end(attempt, _failed);
    }
    return attempt.done.future;
  }

  Future<void> receive(String raw) async {
    final attempt = _attempt;
    if (attempt == null || !attempt.accepting || !_active(attempt)) return;
    // Compare raw path and fields before URL normalization. No fragment, token,
    // duplicate field, authority override or alternate spelling is accepted.
    final prefix = '${sites.callback}?';
    if (raw.length > 512 || !raw.startsWith(prefix)) return;
    final parts = raw.substring(prefix.length).split('&');
    if (parts.length != 2 || !parts.remove('state=${attempt.state}')) return;
    final remaining = parts.single;
    if (remaining == 'error=access_denied') {
      _end(attempt, _failed);
      return;
    }
    if (!remaining.startsWith('code=') ||
        !_opaque.hasMatch(remaining.substring(5)))
      return;
    // Consume before the first await, including failed exchanges.
    attempt.accepting = false;
    try {
      final reply = await request(
        Uri.parse('${sites.broker}/mobile/sbx/exchange'),
        {
          'code': remaining.substring(5),
          'redirect_uri': sites.callback,
          'code_verifier': attempt.verifier,
        },
        null,
      ).timeout(const Duration(seconds: 20));
      if (!_active(attempt)) return;
      final access = reply['accessToken'],
          ttl = reply['expiresIn'],
          label = reply['name'];
      if (reply['ok'] != true ||
          access is! String ||
          access.isEmpty ||
          access.length > 8192 ||
          !RegExp(r'^[A-Za-z0-9._~-]+$').hasMatch(access) ||
          ttl is! int ||
          ttl < 1 ||
          ttl > 3600 ||
          reply.keys.any(
            (key) =>
                !const {'ok', 'accessToken', 'expiresIn', 'name'}.contains(key),
          )) {
        _end(attempt, _failed);
        return;
      }
      _name = label is String && label.length <= 120 ? label.trim() : '';
      _expires = now().add(Duration(seconds: ttl));
      _timer = Timer(Duration(seconds: ttl), () {
        clear();
        onExpiry?.call();
      });
      _bearer = access;
      _end(attempt, '{"ok":true,"reopen":true}');
    } catch (_) {
      _end(attempt, _failed);
    }
  }

  Future<String> call(String op, String input) async {
    if (!sites.valid) return '{"ok":false,"error":"native_setup"}';
    if (op == 'logout') {
      clear();
      return _ok;
    }
    checkExpiry();
    if (op == 'login' || op == 'signup') return _begin(op == 'signup');
    if (op == 'init')
      return jsonEncode({
        'ok': true,
        'signedIn': _bearer != null,
        'name': _name,
        'preference': ?_preference,
      });
    final token = _bearer;
    if (token == null) return _closed;
    if (op == 'preference') {
      _preference = jsonDecode(input);
      return _ok;
    }
    if (!const {'state', 'household', 'save'}.contains(op))
      return '{"ok":false,"error":"invalid"}';
    final data = await request(
      Uri.parse('${sites.gateway}/sbx/api/nest/$op'),
      op == 'state' ? null : jsonDecode(input),
      token,
    );
    checkExpiry();
    if (token != _bearer) return _closed;
    if (data['error'] == 'session') clear();
    return jsonEncode(data);
  }
}
