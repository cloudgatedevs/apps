import 'dart:convert';
import 'dart:js_interop';

@JS('nestSessionEnded')
external set _sessionEnded(JSFunction callback);

Future<void> listenForLinks(
  void Function(String) invitation,
  void Function() expired,
) async {
  // The browser SDK drops its channel on expiry and page-cache restoration.
  // Clear the mounted planner too, without reloading into another session.
  _sessionEnded = (() => expired()).toJS;
}

@JS('nestCall')
external JSPromise<JSString> _call(JSString operation, JSString payload);
@JS('nestPick')
external JSPromise<JSString> _pick(JSString kind);
Future<String> call(String operation, String input) async =>
    (await _call(operation.toJS, input.toJS).toDart).toDart;
Future<String> pick([String kind = 'schedule']) async =>
    (await _pick(kind.toJS).toDart).toDart;

@JS('nestTakeProfilePhoto')
external JSPromise<JSString> _photo();
Future<String?> takeProfilePhoto() async {
  final response = jsonDecode((await _photo().toDart).toDart);
  if (response['error'] != null) throw FormatException(response['error']);
  return response['photo'];
}
