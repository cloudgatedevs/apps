import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'mobile_return.dart';

const _browser = MethodChannel('nest/browser');
const _camera = MethodChannel('nest/camera');

/// Called from the profile editor only after the user chooses to take a photo.
Future<String?> takeProfilePhoto() async {
  const unavailable = 'No camera is available on this device.';
  const failed = 'Could not prepare the photo. Please retake it.';
  const prefix = 'data:image/jpeg;base64,';
  try {
    final photo = await _camera.invokeMethod<Object>('takeProfilePhoto');
    if (photo == null) return null;
    if (photo is! String ||
        !photo.startsWith(prefix) ||
        photo.length > prefix.length + 32768) {
      throw const FormatException(failed);
    }
    final bytes = base64Decode(photo.substring(prefix.length));
    if (bytes.length < 4 ||
        bytes.length > 24576 ||
        bytes[0] != 0xff ||
        bytes[1] != 0xd8 ||
        bytes[bytes.length - 2] != 0xff ||
        bytes.last != 0xd9) {
      throw const FormatException(failed);
    }
    return photo;
  } on MissingPluginException {
    throw const FormatException(unavailable);
  } on PlatformException catch (error) {
    throw FormatException(switch (error.code) {
      'denied' => 'Allow camera access in Settings, then try again.',
      'busy' => 'Close the current camera screen before trying again.',
      'unavailable' => unavailable,
      _ => failed,
    });
  } on FormatException {
    // Never include the encoded image in a decoder error.
    throw const FormatException(failed);
  }
}

// Explicitly disabled until the separate mobile broker and both platform
// associations have been provisioned. Never accept a hosted web token URL.
const _enabled = mobileHandoffEnabled;
final _mobile = MobileReturn(
  sites: MobileSites.configured,
  challenge: (value) => _browser.invokeMethod<String>('s256', value),
  openBrowser: (url) async =>
      await _browser.invokeMethod<bool>('open', url) == true,
  request: _request,
);

AppLifecycleListener? _lifecycle;
Future<void> listenForLinks(
  void Function(String) invitation,
  void Function() expired,
) async {
  if (!_enabled || !_mobile.sites.valid) return;
  _mobile.onExpiry = expired;
  _lifecycle?.dispose();
  _lifecycle = AppLifecycleListener(onResume: _mobile.checkExpiry);
  Future<void> accept(String raw) async {
    final invite = _mobile.sites.invitation(raw);
    if (invite != null) {
      invitation(invite);
      return;
    }
    await _mobile.receive(raw);
  }

  _browser.setMethodCallHandler((call) async {
    if (call.method == 'link' && call.arguments is String)
      await accept(call.arguments);
  });
  try {
    final pending = await _browser.invokeMethod<String>('ready');
    if (pending != null) {
      final invite = _mobile.sites.invitation(pending);
      if (invite != null) invitation(invite);
    }
  } on MissingPluginException {
    // Desktop builds do not own mobile links.
  } on PlatformException {
    // Never propagate links in platform errors.
  }
}

Future<Map<String, dynamic>> _request(
  Uri uri,
  Map<String, dynamic>? body,
  String? token,
) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  final deadline = Timer(
    Duration(seconds: token == null ? 18 : 30),
    () => client.close(force: true),
  );
  try {
    final request = await client.openUrl(body == null ? 'GET' : 'POST', uri);
    request.followRedirects = false;
    request.headers.set('Accept', 'application/json');
    request.headers.set('Cache-Control', 'no-store');
    if (token != null) request.headers.set('Authorization', 'Bearer $token');
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
    }
    final reply = await request.close().timeout(const Duration(seconds: 12));
    if (reply.statusCode != 200)
      return {
        'ok': false,
        'error': switch (reply.statusCode) {
          401 => 'session',
          403 => 'denied',
          409 => 'conflict',
          413 => 'limit',
          429 => 'rate',
          _ => 'unavailable',
        },
      };
    final bytes = <int>[];
    await for (final chunk in reply.timeout(const Duration(seconds: 8))) {
      if (bytes.length + chunk.length > (token == null ? 16384 : 4000000))
        throw const FormatException();
      bytes.addAll(chunk);
    }
    dynamic value = jsonDecode(utf8.decode(bytes));
    for (var i = 0; i < 6; i++) {
      if (value is Map<String, dynamic> && value['ok'] is bool) return value;
      if (token == null) break;
      if (value is String) {
        value = jsonDecode(value);
        continue;
      }
      if (value is List && value.length == 1) {
        value = value.single;
        continue;
      }
      if (value is! Map) break;
      value =
          value['Data'] ?? value['data'] ?? value['result'] ?? value['Result'];
    }
    throw const FormatException();
  } finally {
    deadline.cancel();
    client.close(force: true);
  }
}

Future<String> call(String operation, String input) async {
  if (_enabled && operation != 'assistant')
    return _mobile.call(operation, input);
  if (operation == 'init') return '{"ok":true,"signedIn":false}';
  if (operation == 'logout') return '{"ok":true}';
  if (operation == 'assistant' ||
      operation == 'login' ||
      operation == 'signup') {
    final target = operation == 'assistant'
        ? jsonDecode(input)['url'] as String
        : operation == 'signup'
        ? const String.fromEnvironment('NEST_WEB_SIGNUP')
        : const String.fromEnvironment('NEST_WEB_SIGNIN');
    final uri = Uri.tryParse(target);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment)
      return '{"ok":false,"error":"native_setup"}';
    final opened = await _browser.invokeMethod<bool>('open', target);
    if (opened == true)
      return operation == 'assistant'
          ? '{"ok":true}'
          : '{"ok":false,"error":"web_only"}';
  }
  return '{"ok":false,"error":"native_setup"}';
}

Future<String> pick([String kind = 'schedule']) async =>
    '{"error":"Paste text on this device."}';
