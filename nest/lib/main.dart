import 'dart:async';

import 'package:flutter/material.dart';

import 'bridge_stub.dart' if (dart.library.js_interop) 'bridge.dart' as bridge;

import 'font_licenses.dart';
import 'planner.dart';
import 'profile_picture.dart';
import 'invite_qr.dart' show parseInvite;
import 'store.dart';

const ink = Color(0xff211833);
const purple = Color(0xff6334e9);
const quiet = Color(0xff6d637d);
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerNestFontLicenses();
  final store = NestStore();
  runApp(NestApp(store: store));
  unawaited(
    store.open().then(
      (_) =>
          bridge.listenForLinks(store.rememberInvitation, store.expireMobile),
    ),
  );
}

class NestApp extends StatelessWidget {
  const NestApp({super.key, required this.store});
  final NestStore store;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (_, _) => MaterialApp(
      key: ValueKey((store.phase, store.householdId, store.actorKey, store.editEpoch)),
      title: 'Nest · Family planner',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: purple,
          primary: purple,
          surface: Colors.white,
          onSurface: ink,
        ),
        scaffoldBackgroundColor: Colors.white,
        fontFamily: 'Outfit',
        fontFamilyFallback: nestFallbacks,
        useMaterial3: true,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xfff9f8fc),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xffdfdbe9)),
          ),
        ),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: ink,
        ),
        dialogTheme: const DialogThemeData(backgroundColor: Colors.white),
      ),
      home: store.needsSaveCheck ? Entrance(store: store) : switch (store.phase) {
        Phase.opening => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
        Phase.planner => PlannerScreen(store: store),
        _ => Entrance(store: store),
      },
    ),
  );
}

class Entrance extends StatefulWidget {
  const Entrance({super.key, required this.store});
  final NestStore store;
  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> {
  final household = TextEditingController(),
      code = TextEditingController(),
      name = TextEditingController();
  final form = GlobalKey<FormState>();
  bool _join = false;
  bool get join => s.hasInvitation || _join;
  Picture picture = noPicture;
  NestStore get s => widget.store;
  @override
  void initState() {
    super.initState();
    final first = s.displayName.trim().split(' ').first;
    if (!first.contains('@') && first.length <= 60) name.text = first;
  }

  @override
  void dispose() {
    name.dispose();
    code.dispose();
    household.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (s.busy || !(form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    if (join) {
      final uri = s.invitation ?? code.text;
      if (parseInvite(uri) != null) {
        final target = await s.inspectInvitation(uri);
        if (!mounted || target == null) return;
        final approved = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text('Join ${target.family}?'),
            content: SingleChildScrollView(
              child: Text(
                'Linked profile · ${target.profile}\n\nYour updates will appear under this profile. You will be able to see and edit the entire shared planner.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Confirm and join'),
              ),
            ],
          ),
        );
        if (!mounted || approved != true || uri != (s.invitation ?? code.text))
          return;
      }
      await s.join(uri);
    } else {
      s.create(
        household.text,
        name.text,
        avatar: picture.avatar,
        photo: picture.photo,
      );
    }
  }

  Widget logo() => Image.asset(
    'assets/nest/logo.webp',
    height: 48,
    fit: BoxFit.contain,
    semanticLabel: 'Nest',
  );
  Widget button(
    String label,
    VoidCallback onTap, {
    bool light = false,
    IconData? icon,
  }) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: s.busy ? null : onTap,
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
        foregroundColor: light ? purple : Colors.white,
        backgroundColor: light ? const Color(0xfff2efff) : purple,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              label,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
          if (icon != null) ...[
            const SizedBox(width: 10),
            Icon(icon, size: 20),
          ],
        ],
      ),
    ),
  );

  Widget art(bool wide) => LayoutBuilder(
    builder: (context, c) {
      final w = c.maxWidth;
      final h = wide ? w * 1.04 : w * .53;
      return Semantics(
        excludeSemantics: true,
        label: 'Nest family planner',
        child: SizedBox(
          height: h,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                top: h * .055,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(wide ? 48 : 30),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xff8551ff),
                        Color(0xff5924df),
                        Color(0xff4a18bb),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: w * .08,
                top: h * (wide ? .135 : .18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: List.generate(
                        4,
                        (i) => Container(
                          margin: const EdgeInsets.only(right: 5),
                          width: wide ? 14 : 10,
                          height: wide ? 14 : 10,
                          decoration: BoxDecoration(
                            color: const [
                              Color(0xffffffff),
                              Color(0xffffb6e1),
                              Color(0xffffd451),
                              Color(0xffff8b55),
                            ][i],
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: h * .05),
                    Text(
                      wide
                          ? 'A little less\nto remember.'
                          : 'One busy\nfamily.',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        height: 1.02,
                        fontSize: wide ? w * .082 : w * .077,
                        letterSpacing: -1,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                right: w * .014,
                bottom: h * .015,
                width: wide ? w * .69 : w * .53,
                height: wide ? h * .59 : h * 1.02,
                child: Image.asset(
                  'assets/nest/flower.webp',
                  fit: BoxFit.contain,
                ),
              ),
              if (wide)
                Positioned(
                  left: w * .07,
                  bottom: h * .08,
                  child: Transform.rotate(
                    angle: -.12,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(w * .06),
                      child: Image.asset(
                        'assets/nest/swim.webp',
                        width: w * .23,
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

  Widget setup() => Form(
    key: form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          expandedInsets: EdgeInsets.zero,
          segments: const [
            ButtonSegment(value: false, label: Text('Create a family')),
            ButtonSegment(value: true, label: Text('Join a family')),
          ],
          selected: {join},
          onSelectionChanged: s.busy
              ? null
              : (v) => setState(() {
                  _join = v.single;
                  if (!_join && s.hasInvitation) s.forgetInvitation();
                  form.currentState?.reset();
                }),
        ),
        const SizedBox(height: 22),
        if (s.hasInvitation)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Private invitation ready'),
            subtitle: const Text(
              'Review your family and profile before joining.',
            ),
            trailing: TextButton(
              onPressed: s.busy ? null : s.forgetInvitation,
              child: const Text('Remove'),
            ),
          )
        else if (join)
          TextFormField(
            key: const ValueKey('code'),
            controller: code,
            enabled: !s.busy,
            maxLength: 128,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Family invite code',
              hintText: 'Paste an invitation link or code',
              counterText: '',
            ),
            validator: (v) =>
                parseInvite(v ?? '') != null ||
                    RegExp(r'^[a-fA-F0-9]{16}$')
                        .hasMatch((v ?? '').replaceAll(RegExp('[ -]'), ''))
                ? null
                : 'Use a Nest invitation link or family code.',
            onFieldSubmitted: (_) => submit(),
          )
        else ...[
          TextFormField(
            key: const ValueKey('family'),
            controller: household,
            maxLength: 60,
            enabled: !s.busy,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Family name',
              hintText: 'The Martins',
              counterText: '',
            ),
            textInputAction: TextInputAction.next,
            validator: (v) => v!.trim().isEmpty ? 'Enter a family name.' : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const ValueKey('name'),
            controller: name,
            enabled: !s.busy,
            maxLength: 60,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Your first name',
              counterText: '',
            ),
            validator: (v) =>
                v!.trim().isEmpty ? 'Enter a name for your calendar.' : null,
            onFieldSubmitted: (_) => submit(),
          ),
          const SizedBox(height: 14),
          PicturePicker(
            value: picture,
            onChanged: (v) => setState(() => picture = v),
          ),
        ],
        const SizedBox(height: 18),
        button(
          join ? 'Join family' : 'Create planner',
          submit,
          icon: Icons.arrow_forward_rounded,
        ),
        const SizedBox(height: 12),
        const Text(
          'Everyone who joins can see and edit the shared planner.',
          style: TextStyle(fontSize: 14, color: quiet),
        ),
        Center(
          child: TextButton(
            onPressed: s.busy ? null : s.signOut,
            child: const Text('Sign out'),
          ),
        ),
      ],
    ),
  );

  Widget panel(bool wide) {
    if (const bool.fromEnvironment('NEST_LOCAL_REVIEW') &&
        s.phase == Phase.readOnly) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (wide) ...[logo(), const SizedBox(height: 28)],
          const Text('Signed in · Local Sandbox',
              style: TextStyle(color: purple, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Semantics(
            header: true,
            child: Text(s.householdName,
                style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 10),
          const Text(
            'Read-only calendar. This local family uses older Nest workflows. Editing requires the updated workflows.',
            style: TextStyle(color: quiet, fontSize: 16, height: 1.4),
          ),
          const SizedBox(height: 20),
          const Text('Coming up', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
          if (s.localAgenda.isEmpty)
            const Padding(padding: EdgeInsets.only(top: 8), child: Text('No upcoming events.')),
          for (final row in s.localAgenda)
            Padding(padding: const EdgeInsets.only(top: 12), child: Text(row)),
          const SizedBox(height: 22),
          button('Refresh calendar', s.retry, icon: Icons.refresh),
          Center(child: TextButton(onPressed: s.signOut, child: const Text('Sign out'))),
        ],
      );
    }
    if (s.needsSaveCheck) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (wide) ...[logo(), const SizedBox(height: 38)],
          Semantics(
            header: true,
            liveRegion: true,
            child: const Text('Check the latest plan',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 12),
          const Text(
            'The planner couldn’t refresh after a change. Edits are paused. Check what was saved before trying again.',
            style: TextStyle(color: quiet, fontSize: 17, height: 1.4),
          ),
          const SizedBox(height: 22),
          if (s.busy)
            const LinearProgressIndicator()
          else ...[
            button('Check latest', s.refresh, icon: Icons.refresh),
            TextButton(onPressed: s.signOut, child: const Text('Sign out')),
          ],
        ],
      );
    }
    if (s.signingOut) {
      final active = s.signOutState == SignOutState.active;
      final message = switch (s.signOutState) {
        SignOutState.waiting => 'Signing out…',
        SignOutState.checking => 'Checking this session…',
        SignOutState.active => 'An account is still signed in',
        _ => 'Sign-out couldn’t be confirmed',
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (wide) ...[logo(), const SizedBox(height: 38)],
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(message,
                style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 14),
          Text(
            s.busy
                ? 'Your planner is closed on this device.'
                : active
                ? 'Your planner is hidden. Sign out of Nest in this browser before sharing the device.'
                : 'Your planner is hidden, but the session may still be active. Check again before sharing this device.',
            style: const TextStyle(fontSize: 17, height: 1.4, color: quiet),
          ),
          const SizedBox(height: 22),
          if (s.busy)
            const LinearProgressIndicator()
          else if (active)
            button('Sign out here', s.signOut)
          else
            button('Check sign-out', s.checkSignOut),
        ],
      );
    }
    final welcome = s.phase == Phase.welcome;
    final failure = s.phase == Phase.failed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (wide) ...[logo(), const SizedBox(height: 38)],
        Semantics(
          header: true,
          child: Text(
            welcome
                ? 'Everyone’s week,\nin one place.'
                : failure
                ? 'Let’s reconnect.'
                : 'Set up your Nest',
            style: TextStyle(
              fontSize: wide ? 47 : 36,
              height: 1.03,
              letterSpacing: -1.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          welcome
              ? 'Share a calendar, turn fixtures into plans and tick off the packing list together.'
              : failure
              ? 'Your family’s planner could not be loaded.'
              : s.hasInvitation
              ? 'Your invitation is ready to review.'
              : join
              ? 'Paste your private invitation from the family owner. Each one-time link expires after 10 minutes.'
              : 'Start a shared planner, then invite others from the Family tab.',
          style: const TextStyle(fontSize: 17, height: 1.4, color: quiet),
        ),
        const SizedBox(height: 22),
        if (s.error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Semantics(
              liveRegion: true,
              child: Text(
                s.error!,
                style: const TextStyle(color: Color(0xffb62547), fontSize: 15),
              ),
            ),
          ),
        if (s.busy)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: LinearProgressIndicator(),
          ),
        if (welcome && s.needsReconnect) ...[
          const Text(
            'Check the session to reopen your planner or sign in again.',
            style: TextStyle(color: quiet, fontSize: 16),
          ),
          const SizedBox(height: 12),
          button('Check session', s.open, icon: Icons.refresh),
        ] else if (welcome) ...[
          if (s.hasInvitation)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Invitation ready'),
              subtitle: const Text(
                'Sign in or register to review the family and profile before joining.',
              ),
              trailing: TextButton(
                onPressed: s.busy ? null : s.forgetInvitation,
                child: const Text('Remove'),
              ),
            ),
          if (s.busy && s.nativePreview)
            Center(
              child: TextButton(
                onPressed: s.signOut,
                child: const Text('Cancel sign-in'),
              ),
            ),
          button(
            'Continue with Cloudgate',
            s.login,
            icon: Icons.arrow_forward_rounded,
          ),
          Center(
            child: TextButton(
              onPressed: s.busy ? null : () => s.login(register: true),
              child: const Text('Create an account'),
            ),
          ),
          if (s.nativePreview &&
              !const bool.fromEnvironment('NEST_ENABLE_HANDOFF'))
            const Text(
              'Mobile preview · Try the sample family. Live accounts need a configured Nest service.',
              style: TextStyle(color: quiet),
            ),
          const SizedBox(height: 12),
          button('Explore the sample family', s.explore, light: true),
          const SizedBox(height: 15),
          const Text(
            'Sample changes last until you leave the demo.',
            style: TextStyle(color: quiet, fontSize: 14),
          ),
        ] else if (failure) ...[
          button('Try again', s.retry, icon: Icons.refresh),
          Center(
            child: TextButton(
              onPressed: s.signOut,
              child: const Text('Sign out'),
            ),
          ),
        ] else
          setup(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 880;
          final inset = wide ? 44.0 : 24.0;
          return SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: inset, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: maxHeight(c.maxHeight)),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 1080 : 460),
                  child: wide
                      ? Row(
                          children: [
                            Expanded(flex: 11, child: art(true)),
                            const SizedBox(width: 72),
                            Expanded(flex: 10, child: panel(true)),
                            const SizedBox(width: 18),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            logo(),
                            if (s.phase == Phase.welcome) ...[
                              const SizedBox(height: 20),
                              art(false),
                            ],
                            const SizedBox(height: 26),
                            panel(false),
                          ],
                        ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
  double maxHeight(double h) => h > 48 ? h - 48 : 0;
}
