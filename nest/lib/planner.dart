import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'store.dart';
import 'profile_picture.dart';
import 'invite_qr.dart' show InviteQr, canGenerateInvitations, inviteUri;

part 'planner_home.dart';
part 'planner_events.dart';
part 'planner_calendar.dart';
part 'planner_calendar_gear.dart';
part 'planner_lists.dart';
part 'planner_family.dart';
part 'planner_invites.dart';
part 'planner_review.dart';

const nestFallbacks = [
  'Nest Numerals',
  'Nest Han',
  'Noto Color Emoji',
  if (bool.fromEnvironment('NEST_WEB_ARABIC')) 'Noto Naskh Arabic',
];
const _ink = Color(0xff1b142e);
const _muted = Color(0xff675f77);
const _purple = Color(0xff6334e9);
const _pale = Color(0xfff2eeff);
const _line = Color(0xffe9e6f0);
const _green = Color(0xff11795a);
const _danger = Color(0xffb52245);
const _white = Colors.white;
const _tabs = ['Today', 'Calendar', 'Lists', 'Family'];
const _icons = [
  Icons.home_outlined,
  Icons.calendar_today_outlined,
  Icons.check_box_outlined,
  Icons.groups_outlined,
];
const _active = [
  Icons.home_rounded,
  Icons.calendar_today,
  Icons.check_box,
  Icons.groups_rounded,
];
const _tiny = SizedBox(height: 6);
const _gap = SizedBox(height: 14);
const _space = SizedBox(height: 24);
const _divider = Divider(color: _line, height: 1);
const _pad = SizedBox(width: 10);

TextStyle _type(
  double size, {
  int weight = 600,
  Color color = _ink,
  double? height,
}) => TextStyle(
  fontFamily: 'Outfit',
  fontFamilyFallback: nestFallbacks,
  color: color,
  fontSize: size,
  fontWeight: FontWeight.values[weight ~/ 100 - 1],
  height: height ?? 1.25,
  letterSpacing: size >= 24
      ? -0.7
      : size >= 18
      ? -0.3
      : 0,
);
Widget _detail(String text, {Color color = _muted}) =>
    Text(text, style: _type(15, weight: 500, color: color));
Widget _title(String text) => Text(text, style: _type(24, weight: 800));
Widget _dot(Color color, [double size = 10]) => Container(
  width: size,
  height: size,
  decoration: BoxDecoration(shape: BoxShape.circle, color: color),
);
Widget _art(
  String name, {
  double? width,
  double? height,
  BoxFit fit = BoxFit.contain,
  Alignment alignment = Alignment.center,
}) => Image.asset(
  'assets/nest/$name.webp',
  width: width,
  height: height,
  fit: fit,
  alignment: alignment,
  excludeFromSemantics: true,
);
String _count(int n, String word, [String? plural]) =>
    '$n ' + (n == 1 ? word : plural ?? word + 's');
List<Json> _rows(Json p, String field) => (p[field] as List).cast<Json>();
Json? _find(Iterable<Json> rows, String? id) =>
    rows.where((e) => e['id'] == id).firstOrNull;
String _day(DateTime d, [String pattern = 'EEE, d MMM']) =>
    DateFormat(pattern, 'en_US').format(d);
DateTime _shift(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);
String _date(Json event) => _day(DateTime.parse(event['day']), 'EEE d MMM y');
int _byDate(Json a, Json b) =>
    ('${a['day']}${a['time']}').compareTo('${b['day']}${b['time']}');
Color _color(Json? member) => Color(
  int.tryParse(
        'ff${(member?['color'] ?? '#6334e9').toString().replaceFirst('#', '')}',
        radix: 16,
      ) ??
      _purple.toARGB32(),
);
Widget _avatar(Json? m, {double size = 46}) => ClipOval(
  child: SizedBox.square(
    dimension: size,
    child: pictureOr(
      pictureOf(m),
      m?['id'] == 'sarah'
          ? _art('sarah', fit: BoxFit.cover)
          : ColoredBox(
              color: _color(m).withValues(alpha: 0.14),
              child: Center(
                child: m == null
                    ? Icon(
                        Icons.groups_outlined,
                        color: _purple,
                        size: size * .58,
                      )
                    : Text(
                        (m['name'] as String).characters
                            .take(1)
                            .toString()
                            .toUpperCase(),
                        style: _type(size * .47, weight: 800, color: _color(m)),
                      ),
              ),
            ),
      size,
    ),
  ),
);
Widget _button(
  String text,
  VoidCallback? onTap, {
  IconData? icon,
  bool secondary = false,
  bool danger = false,
}) {
  final color = danger ? _danger : _purple;
  return SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: secondary ? color.withValues(alpha: .09) : color,
        foregroundColor: secondary ? color : _white,
        minimumSize: const Size(44, 50),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
        // Inset the ring so it stays visible against a white panel and does
        // not change the button's size or clip at a scroll boundary.
        backgroundBuilder: (_, states, child) => Stack(
          fit: StackFit.passthrough,
          children: [
            ?child,
            if (states.contains(WidgetState.focused) &&
                !states.contains(WidgetState.disabled))
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: secondary ? color : _white,
                        width: 3,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 21), _pad],
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Outfit',
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

final _focusOutline = ButtonStyle(
  side: WidgetStateProperty.resolveWith(
    (states) =>
        states.contains(WidgetState.focused) &&
            !states.contains(WidgetState.disabled)
        ? const BorderSide(color: _purple, width: 3)
        : BorderSide.none,
  ),
);

// Draw above opaque content. A nested icon owns its own outline.
Widget _focusFrame(
  Widget child, {
  bool circle = false,
  Color color = _purple,
  bool within = false,
}) => Builder(
  builder: (context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      shape: circle ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: circle ? null : BorderRadius.circular(16),
      border:
          (within
              ? Focus.of(context).hasFocus
              : Focus.of(context).hasPrimaryFocus)
          ? Border.all(color: color, width: 3)
          : null,
    ),
    child: child,
  ),
);

Widget _tile(
  Widget leading,
  String title,
  VoidCallback? tap, {
  String? subtitle,
  Widget? trailing,
  Widget? below,
  Color? color,
  bool outlineOnFocus = false,
  bool button = true,
}) {
  final content = Padding(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 12),
    child: Row(
      children: [
        leading,
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: _type(18, weight: 700, color: color ?? _ink)),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                _detail(subtitle),
              ],
              if (below != null) ...[_tiny, below],
            ],
          ),
        ),
        if (trailing != null || tap != null) ...[
          const SizedBox(width: 4),
          trailing ?? const Icon(Icons.chevron_right_rounded, color: _muted),
        ],
      ],
    ),
  );
  final radius = BorderRadius.circular(16);
  final row = InkWell(
    onTap: tap,
    borderRadius: radius,
    child: outlineOnFocus ? _focusFrame(content) : content,
  );
  return button && tap != null ? Semantics(button: true, child: row) : row;
}

Widget _icon(IconData icon, [Color color = _purple]) => Container(
  width: 44,
  height: 44,
  decoration: BoxDecoration(
    color: color.withValues(alpha: .10),
    borderRadius: BorderRadius.circular(15),
  ),
  child: Icon(icon, color: color, size: 25),
);
Widget _tip(String message, {bool warning = false}) {
  final color = warning ? const Color(0xff884414) : _purple;
  return Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: warning ? const Color(0xfffff3dd) : _pale,
      borderRadius: BorderRadius.circular(15),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          warning ? Icons.warning_amber_rounded : Icons.info_outline,
          size: 20,
          color: color,
        ),
        _pad,
        Expanded(child: _detail(message, color: color)),
      ],
    ),
  );
}

InputDecoration _decoration(String label, {String? hint}) => InputDecoration(
  labelText: label,
  hintText: hint,
  alignLabelWithHint: true,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: const BorderSide(color: Color(0xffd8d3e3)),
  ),
  contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
  counterText: '',
);
// Reject the entire malformed edit before Flutter tries to shape a lone
// surrogate. Do not replace a character or truncate an otherwise valid paste.
final _safeInput = TextInputFormatter.withFunction((before, after) {
  if (!invalidPlannerCharacter(after.text)) return after;
  FocusManager.instance.primaryFocus?.context
      ?.findAncestorStateOfType<_PanelState>()
      ?.fail('Invalid text. The field was left unchanged.');
  return before;
});

Widget _input(
  String label,
  String value,
  ValueChanged<String> onChanged, {
  int? max = 120,
  int lines = 1,
  String? hint,
  Key? key,
  bool autofocus = false,
}) => TextFormField(
  key: key,
  initialValue: value,
  autofocus: autofocus,
  onChanged: onChanged,
  inputFormatters: [_safeInput],
  maxLength: max,
  minLines: lines,
  maxLines: lines == 1 ? 1 : lines + 4,
  style: _type(16, weight: 500),
  textCapitalization: TextCapitalization.sentences,
  decoration: _decoration(label, hint: hint),
);
// Family update subjects and optional completion notes use separate limits
// in the workflow. Keep the complete draft, including oversized pastes.
const _subjectLimit = 240;
const _noteLimit = 500;

Widget _updateField(
  _PanelState panel,
  String label,
  String value,
  ValueChanged<String> change, {
  bool message = false,
  String? hint,
}) {
  final limit = message ? _subjectLimit : _noteLimit;
  final text = value.trim();
  final length = text.runes.length;
  return TextFormField(
    initialValue: value,
    onChanged: (next) => panel.update(() => change(next)),
    inputFormatters: [_safeInput],
    readOnly: panel.running,
    minLines: message ? 3 : 2,
    maxLines: message ? 7 : 6,
    autofocus: message,
    textCapitalization: TextCapitalization.sentences,
    style: _type(16, weight: 500),
    decoration: _decoration(label, hint: hint).copyWith(
      counter: Text(
        '$length / $limit',
        style: _type(13, color: length > limit ? _danger : _muted),
      ),
      errorText: plannerTextProblem(
        text,
        limit,
        message ? 'your message' : 'your note',
      ),
      errorMaxLines: 3,
    ),
  );
}

Widget _select(
  String label,
  String value,
  Map<String, String> choices,
  ValueChanged<String> onChanged,
) => DropdownButtonFormField<String>(
  isExpanded: true,
  initialValue: choices.containsKey(value) ? value : null,
  decoration: _decoration(label),
  items: [
    for (final e in choices.entries)
      DropdownMenuItem(
        value: e.key,
        child: Text(
          e.value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _type(16),
        ),
      ),
  ],
  onChanged: (v) {
    if (v != null) onChanged(v);
  },
);
Widget _box(List<Widget> children) => Container(
  padding: const EdgeInsets.all(19),
  decoration: BoxDecoration(
    borderRadius: BorderRadius.circular(23),
    border: Border.all(color: _line),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  ),
);
Widget _pair(Widget left, Widget right) => Row(
  children: [
    Expanded(child: left),
    _pad,
    Expanded(child: right),
  ],
);

class PlannerScreen extends StatefulWidget {
  const PlannerScreen({
    super.key,
    required this.store,
    this.clock = DateTime.now,
  });
  final NestStore store;
  final DateTime Function() clock;
  @override
  State<PlannerScreen> createState() => _PlannerState();
}

class _PlannerState extends State<PlannerScreen> with WidgetsBindingObserver {
  NestStore get store => widget.store;
  List<Json> rows(String field) => _rows(store.plan, field);
  List<Json> get people => rows('people');
  Json? member(String? id) => _find(people, id);
  String name(String? id) => member(id)?['name'] ?? 'Everyone';
  bool visible(Json row) =>
      filter.isEmpty || row['who'] == filter || row['who'] == '';
  List<Json> get events =>
      rows('events').where(visible).toList()..sort(_byDate);
  List<Json> get pending => rows('pending').toList()..sort(_byDate);
  List<Json> onDate(DateTime d) {
    final key = dayKey(d);
    return rows('events').where((e) => e['day'] == key && visible(e)).toList()
      ..sort(_byDate);
  }

  String get scope => filter.isEmpty ? 'Family' : name(filter);
  late DateTime today = DateUtils.dateOnly(widget.clock());
  late DateTime day = today;
  bool showMonth = false;
  late final ValueNotifier<DateTime> clock = ValueNotifier(widget.clock());
  int tab = 0;
  String filter = '';
  String _viewing = '';
  void viewMember(String id) {
    if (!store.owner || (id.isNotEmpty && member(id) == null)) return;
    _viewing = id;
    _personal = id.isEmpty ? store.personalProfileId : id;
    go(0, person: _personal);
  }

  void switchMember() => panel(
    'Switch member view',
    (p) => [
      _detail(
        'See a member’s plans and shared items. Account permissions and feedback stay yours.',
      ),
      _tile(_icon(Icons.home_outlined), 'My planner', () {
        p.close();
        viewMember('');
      }),
      for (final m in people)
        _tile(_avatar(m), m['name'], () {
          p.close();
          viewMember(m['id']);
        }, subtitle: m['role']),
    ],
  );
  late String _personal;
  List<Json> get personalEvents =>
      rows('events')
          .where(
            (e) => _personal.isEmpty || e['who'] == '' || e['who'] == _personal,
          )
          .toList()
        ..sort(_byDate);
  late Timer _timer;
  final _scroll = ScrollController();
  final _addFocus = FocusNode(debugLabel: 'Add to planner');
  @override
  void initState() {
    super.initState();
    filter = _personal = store.personalProfileId;
    WidgetsBinding.instance.addObserver(this);
    _scheduleClock();
    if (store.canUseAlerts) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshBell();
      });
    }
    if (store.canManagePush) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _offerNotifications());
    }
  }

  void _refreshBell() {
    if (store.canUseAlerts && !store.demo) unawaited(store.refreshAlertCount());
  }

  void _scheduleClock() {
    final now = widget.clock();
    final delay =
        const Duration(minutes: 1) -
        Duration(seconds: now.second, milliseconds: now.millisecond);
    _timer = Timer(delay, () {
      _checkDate();
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _refreshBell();
      }
      _scheduleClock();
    });
  }

  void _checkDate() {
    clock.value = widget.clock();
    final next = DateUtils.dateOnly(clock.value);
    if (next != today)
      setState(() {
        if (day == today && tab == 0) day = next;
        today = next;
      });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _timer.cancel();
      _checkDate();
      _refreshBell();
      _scheduleClock();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    clock.dispose();
    _addFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void change(VoidCallback fn) => setState(fn);
  void go(int target, {DateTime? date, String? person}) {
    if (!mounted) return;
    setState(() {
      tab = target;
      showMonth = false;
      if (date != null || tab == 0) day = date ?? today;
      if (person != null) filter = person;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> panel(
    String title,
    List<Widget> Function(_PanelState) content, {
    bool Function()? hasDraft,
  }) async {
    if (!mounted) return;
    final phone = MediaQuery.sizeOf(context).width < 620;
    // Web bottom sheets otherwise inherit leaveFlutterView from Navigator.
    // Keep Close and the scrollable body in the same closed traversal loop.
    final child = FocusScope(
      child: FocusTraversalGroup(
        policy: WidgetOrderTraversalPolicy(),
        child: _Panel(
          title: title,
          phone: phone,
          content: content,
          hasDraft: hasDraft,
          store: store,
        ),
      ),
    );
    if (phone) {
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        // A closing drag can pop a bottom sheet directly, bypassing maybePop.
        enableDrag: hasDraft == null,
        isScrollControlled: true,
        backgroundColor: _white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (ctx) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: SafeArea(top: false, child: child),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: _white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          constraints: const BoxConstraints(maxWidth: 530),
          child: child,
        ),
      );
    }
  }

  Future<bool> confirm(
    BuildContext ctx,
    String title,
    String details,
    String action, {
    bool danger = true,
  }) async {
    // Two semantic activations can arrive before the outgoing dialog
    // repaints. Only the first may pop, and only its own route.
    var answered = false;
    void answer(BuildContext dialog, bool result) {
      if (answered || ModalRoute.of(dialog)?.isCurrent != true) return;
      answered = true;
      Navigator.pop(dialog, result);
    }

    return await showDialog<bool>(
          context: ctx,
          builder: (d) => AlertDialog(
            backgroundColor: _white,
            title: Text(title, style: _type(23, weight: 800)),
            content: _detail(details),
            actions: [
              TextButton(
                onPressed: () => answer(d, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: danger ? _danger : _purple,
                ),
                onPressed: () => answer(d, true),
                child: Text(action),
              ),
            ],
          ),
        ) ??
        false;
  }

  Widget personField(String who, ValueChanged<String> set) => _select(
    'For',
    who,
    {'': 'Everyone', for (final m in people) m['id']: m['name']},
    set,
  );
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (ctx, _) {
      if (store.phase != Phase.planner) return const SizedBox.shrink();
      final width = MediaQuery.sizeOf(ctx).width;
      final wide = width >= 840;
      if (!store.owner || member(_viewing) == null) _viewing = '';
      final currentProfile = _viewing.isEmpty
          ? store.personalProfileId
          : _viewing;
      if (_viewing.isNotEmpty) filter = _viewing;
      if (_personal != currentProfile) filter = _personal = currentProfile;
      if (filter.isNotEmpty && member(filter) == null) filter = '';
      return Scaffold(
        backgroundColor: _white,
        bottomNavigationBar: wide ? null : bottomBar(),
        body: SafeArea(
          bottom: wide,
          child: Column(
            children: [
              if (wide) ...[
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1180),
                    child: header(true),
                  ),
                ),
                _divider,
              ],
              if (store.busy)
                const LinearProgressIndicator(minHeight: 2, color: _purple),
              if (_viewing.isNotEmpty)
                Container(
                  color: _pale,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      _avatar(member(_viewing), size: 28),
                      _pad,
                      Expanded(
                        child: Text(
                          'Viewing ${name(_viewing)}',
                          style: _type(15),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: switchMember,
                        style: _focusOutline,
                        child: const Text('Switch'),
                      ),
                      IconButton(
                        tooltip: 'Back to my planner',
                        style: _focusOutline,
                        onPressed: () => viewMember(''),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
              if (MediaQuery.viewInsetsOf(ctx).bottom == 0 &&
                  MediaQuery.sizeOf(ctx).height >= 380)
                _liveReminders(),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    await store.refresh();
                  },
                  child: FocusTraversalGroup(
                    child: SingleChildScrollView(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: wide ? 1180 : 590,
                          ),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              wide ? 30 : 15,
                              wide ? 26 : 4,
                              wide ? 30 : 15,
                              40,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (!wide) header(false),
                                if (store.error != null) ...[
                                  InkWell(
                                    onTap: store.refresh,
                                    child: _tip(
                                      '${store.error}  Tap to refresh.',
                                      warning: true,
                                    ),
                                  ),
                                  _gap,
                                ],
                                switch (tab) {
                                  0 => todayPage(wide),
                                  1 => calendarPage(wide),
                                  2 => listsPage(wide),
                                  _ => familyPage(wide),
                                },
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Panel extends StatefulWidget {
  const _Panel({
    required this.title,
    required this.hasDraft,
    required this.phone,
    required this.content,
    required this.store,
  });
  final String title;
  final bool Function()? hasDraft;
  final bool phone;
  final NestStore store;
  final List<Widget> Function(_PanelState) content;
  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> {
  String? error;
  String? Function()? _textProblem;
  bool running = false;
  bool _asking = false;
  void update(VoidCallback fn) {
    if (mounted)
      setState(() {
        error = null;
        _textProblem = null;
        fn();
      });
  }

  void fail(String reason) {
    _textProblem = null;
    if (mounted) setState(() => error = reason);
  }

  // Recheck only the field that failed. Editing a different field must
  // neither hide a length warning nor clear a save or conflict error.
  bool invalidText(String Function() read, int limit, String label) {
    String? check() => plannerTextProblem(read().trim(), limit, label);
    final problem = check();
    if (problem == null) return false;
    fail(problem);
    _textProblem = check;
    return true;
  }

  void editText(VoidCallback edit) {
    edit();
    final check = _textProblem;
    if (check == null) return;
    final problem = check();
    if (problem == null) {
      update(() {});
    } else if (problem != error && mounted) {
      setState(() => error = problem);
    }
  }

  void close() {
    if (mounted) Navigator.pop(context);
  }

  // Check the actual draft on dismissal, including fields which do not
  // rebuild the panel as the user types. A successful save closes directly.
  Future<void> requestClose({VoidCallback? afterClose}) async {
    if (running ||
        _asking ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    void finish() {
      close();
      afterClose?.call();
    }

    if (widget.hasDraft?.call() != true) return finish();
    _asking = true;
    final focus = FocusManager.instance.primaryFocus;
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your unsaved changes will be lost.'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    _asking = false;
    if (!mounted ||
        ModalRoute.of(context)?.isCurrent != true ||
        widget.store.phase != Phase.planner)
      return;
    if (discard == true) {
      finish();
    } else if (focus?.context?.mounted == true && focus!.canRequestFocus) {
      focus.requestFocus();
    }
  }

  bool unchanged(Json plan, String key, Json? old) {
    if (old == null ||
        jsonEncode(old) == jsonEncode(_find(_rows(plan, key), old['id'])))
      return true;
    fail(
      'This item changed while you were editing it. Close and reopen to see the latest version.',
    );
    return false;
  }

  Future<bool> run(
    Future<bool> Function() action, {
    bool dismiss = false,
  }) async {
    if (!mounted || running) return false;
    update(() => running = true);
    try {
      final ok = await action();
      if (!mounted) return ok;
      if (!ok)
        fail(widget.store.error ?? 'Unable to save changes. Please try again.');
      if (ok && dismiss) close();
      return ok;
    } on FormatException catch (e) {
      fail(e.message);
    } catch (_) {
      fail('Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => running = false);
    }
    return false;
  }

  Future<bool> save(Json plan, {bool dismiss = true}) =>
      run(() => widget.store.save(plan), dismiss: dismiss);
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (ctx, _) => widget.store.phase != Phase.planner
        ? const SizedBox.shrink()
        : PopScope(
            canPop: !running && widget.hasDraft == null,
            onPopInvokedWithResult: (popped, _) {
              if (!popped) requestClose();
            },
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                widget.phone ? 18 : 26,
                widget.phone ? 8 : 18,
                widget.phone ? 18 : 26,
                0,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.phone && widget.hasDraft == null)
                    Center(
                      child: Container(
                        height: 4,
                        width: 42,
                        decoration: BoxDecoration(
                          color: _line,
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          namesRoute: true,
                          child: Text(
                            widget.title,
                            style: _type(25, weight: 800),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: running ? null : requestClose,
                        style: _focusOutline,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  if (running)
                    const LinearProgressIndicator(minHeight: 2, color: _purple),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Semantics(
                        liveRegion: true,
                        child: _detail(error!, color: _danger),
                      ),
                    ),
                  Flexible(
                    child: AbsorbPointer(
                      absorbing: running,
                      child: ExcludeFocus(
                        excluding: running,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.only(top: 14, bottom: 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: widget.content(this),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
  );
}
