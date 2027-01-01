import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Profile data stores the short ID. Display names can change independently.
const Map<String, String> avatarChoices = {
  'fox': 'Fox',
  'panda': 'Panda',
  'koala': 'Koala',
  'cat': 'Winking cat',
  'frog': 'Frog',
  'whale': 'Whale',
  'owl': 'Owl',
  'bunny': 'Blossom bunny',
  'rocket': 'Rocket',
  'soccer': 'Soccer ball',
  'camera': 'Camera',
  'planet': 'Ringed planet',
};

const _purple = Color(0xff6334e9);
const _ink = Color(0xff302445);
const _cream = Color(0xfffff9ef);
const _pink = Color(0xffff869b);
const _yellow = Color(0xffffcf49);
const _teal = Color(0xff19c6ad);

class NestAvatar extends StatelessWidget {
  const NestAvatar({super.key, required this.id, this.size = 46});

  final String id;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: avatarChoices[id] ?? 'Family member',
    textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _AvatarPainter(id)),
    ),
  );
}

class AvatarGallery extends StatelessWidget {
  const AvatarGallery({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = avatarChoices[selected];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, space) {
            // Complete rows of 6, 4, 3 or 2. Keep the hit target at least 48
            // logical pixels wide whenever the available space allows it.
            final width = math.min(space.maxWidth, 404.0);
            const gap = 4.0;
            final columns = [
              6,
              4,
              3,
              2,
              1,
            ].firstWhere((n) => n == 1 || width >= n * 48 + (n - 1) * gap);
            final side = math.min(
              64.0,
              ((width - (columns - 1) * gap) / columns).floorToDouble(),
            );
            return SizedBox(
              width: side * columns + gap * (columns - 1),
              child: Wrap(
                spacing: gap,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  for (final choice in avatarChoices.entries)
                    _choice(choice.key, choice.value, side),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            current == null ? 'Choose an avatar' : '$current selected',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: _purple,
            ),
          ),
        ),
      ],
    );
  }

  Widget _choice(String id, String name, double side) {
    final active = selected == id;
    void select() => onChanged(id);
    return Semantics(
      container: true,
      button: true,
      selected: active,
      label: name,
      onTap: select,
      excludeSemantics: true,
      child: Tooltip(
        message: name,
        excludeFromSemantics: true,
        child: SizedBox.square(
          dimension: side,
          child: Stack(
            alignment: Alignment.center,
            children: [
              NestAvatar(id: id, size: math.max(0, side - 10)),
              if (active) ...[
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: _purple, width: 2.5),
                    ),
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _purple,
                      border: Border.all(width: 2, color: Colors.white),
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
              Positioned.fill(
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: select,
                    hoverColor: const Color(0x176334e9),
                    focusColor: const Color(0x366334e9),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AvatarPainter extends CustomPainter {
  const _AvatarPainter(this.id);
  final String id;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    if (side <= 0) return;
    canvas.save();
    canvas.translate((size.width - side) / 2, (size.height - side) / 2);
    canvas.scale(side / 100);
    _Portrait(canvas).draw(id);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_AvatarPainter oldDelegate) => id != oldDelegate.id;
}

/// All outlines share a 100-unit circular artboard, including small list icons.
class _Portrait {
  _Portrait(this.canvas);
  final Canvas canvas;
  final _fill = Paint();
  final _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void dot(double x, double y, double r, Color color) =>
      canvas.drawCircle(Offset(x, y), r, _fill..color = color);
  void oval(double x, double y, double rx, double ry, Color color) =>
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: 2 * rx, height: 2 * ry),
        _fill..color = color,
      );
  void box(
    double x,
    double y,
    double width,
    double height,
    double r,
    Color color,
  ) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(x, y, width, height),
      Radius.circular(r),
    ),
    _fill..color = color,
  );
  void shape(Path path, Color color) =>
      canvas.drawPath(path, _fill..color = color);
  void line(Path path, [Color color = _ink, double width = 3.5]) =>
      canvas.drawPath(
        path,
        _stroke
          ..color = color
          ..strokeWidth = width,
      );
  void turn(double x, double y, double angle, VoidCallback draw) {
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(angle);
    canvas.translate(-x, -y);
    draw();
    canvas.restore();
  }

  void pair(VoidCallback draw) {
    draw();
    canvas.save();
    canvas.translate(100, 0);
    canvas.scale(-1, 1);
    draw();
    canvas.restore();
  }

  void sparkle(double x, double y, double r, [Color color = Colors.white]) {
    shape(
      Path()
        ..moveTo(x, y - r)
        ..quadraticBezierTo(x + r * .1, y - r * .1, x + r, y)
        ..quadraticBezierTo(x + r * .1, y + r * .1, x, y + r)
        ..quadraticBezierTo(x - r * .1, y + r * .1, x - r, y)
        ..quadraticBezierTo(x - r * .1, y - r * .1, x, y - r),
      color,
    );
  }

  void eye(double x, double y, [double radius = 4.5]) {
    dot(x, y, radius, _ink);
    dot(x - radius * .3, y - radius * .35, radius * .32, Colors.white);
  }

  void smile(double x, double y, [double width = 6]) => line(
    Path()
      ..moveTo(x - width, y)
      ..quadraticBezierTo(x, y + width * 1.1, x + width, y),
  );

  void draw(String id) {
    final (top, bottom) = switch (id) {
      'fox' => (0xffffeea9, 0xffffce87),
      'panda' => (0xffabf2dc, 0xff61d4c0),
      'koala' => (0xffe9ddff, 0xffbfb2ff),
      'cat' => (0xffffdfec, 0xffffabca),
      'frog' => (0xffedffc1, 0xffb7ef94),
      'whale' => (0xffc5f4ff, 0xff82dcf8),
      'owl' => (0xffffe3c4, 0xffffba9d),
      'bunny' => (0xffffdae8, 0xfffba1c9),
      'rocket' => (0xffa375ff, 0xff5c36da),
      'soccer' => (0xff87e6d6, 0xff24b9a8),
      'camera' => (0xffffe696, 0xffffa466),
      'planet' => (0xff7554de, 0xff422487),
      _ => (0xffebe4ff, 0xffcbbaff),
    };
    canvas.drawCircle(
      const Offset(50, 50),
      50,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(top), Color(bottom)],
        ).createShader(const Rect.fromLTWH(0, 0, 100, 100)),
    );
    canvas.clipPath(Path()..addOval(const Rect.fromLTWH(0, 0, 100, 100)));
    switch (id) {
      case 'fox':
        fox();
      case 'panda':
        panda();
      case 'koala':
        koala();
      case 'cat':
        cat();
      case 'frog':
        frog();
      case 'whale':
        whale();
      case 'owl':
        owl();
      case 'bunny':
        bunny();
      case 'rocket':
        rocket();
      case 'soccer':
        soccer();
      case 'camera':
        camera();
      case 'planet':
        planet();
      default:
        dot(50, 35, 16, _purple);
        shape(
          Path()
            ..moveTo(20, 76)
            ..cubicTo(22, 48, 78, 48, 80, 76)
            ..quadraticBezierTo(50, 96, 20, 76),
          _purple,
        );
    }
  }

  void fox() {
    const orange = Color(0xffff782d);
    pair(() {
      shape(
        Path()
          ..moveTo(17, 51)
          ..quadraticBezierTo(10, 9, 21, 16)
          ..lineTo(44, 33),
        orange,
      );
      shape(
        Path()
          ..moveTo(22, 40)
          ..lineTo(20, 23)
          ..lineTo(34, 34),
        const Color(0xffbc4434),
      );
    });
    shape(
      Path()
        ..moveTo(11, 58)
        ..cubicTo(21, 39, 25, 26, 50, 26)
        ..cubicTo(75, 26, 79, 39, 89, 58)
        ..quadraticBezierTo(85, 77, 50, 85)
        ..quadraticBezierTo(15, 77, 11, 58),
      orange,
    );
    pair(() {
      shape(
        Path()
          ..moveTo(50, 66)
          ..quadraticBezierTo(33, 51, 11, 58)
          ..quadraticBezierTo(17, 78, 50, 85),
        _cream,
      );
      eye(34, 52);
      oval(27, 64, 6, 3.5, _pink);
    });
    shape(
      Path()
        ..moveTo(43, 64)
        ..cubicTo(41, 58, 59, 58, 57, 64)
        ..quadraticBezierTo(50, 76, 43, 64),
      _ink,
    );
    smile(50, 73, 4);
  }

  void panda() {
    pair(() => dot(26, 30, 16, _ink));
    oval(50, 55, 36, 32, _cream);
    pair(() {
      turn(34, 53, .42, () => oval(34, 53, 11.5, 14, _ink));
      dot(36, 51, 3, Colors.white);
      oval(28, 69, 6, 3, _pink);
    });
    oval(50, 63, 5, 3.5, _ink);
    smile(50, 70, 5);
    shape(
      Path()
        ..moveTo(51, 24)
        ..quadraticBezierTo(53, 8, 69, 10)
        ..quadraticBezierTo(68, 25, 51, 24),
      const Color(0xff008b75),
    );
    shape(
      Path()
        ..moveTo(52, 24)
        ..quadraticBezierTo(50, 12, 38, 14)
        ..quadraticBezierTo(40, 27, 52, 24),
      _teal,
    );
  }

  void koala() {
    const fur = Color(0xff8c82cf);
    pair(() {
      dot(22, 42, 18, fur);
      dot(22, 42, 11, _pink);
    });
    line(
      Path()
        ..moveTo(46, 29)
        ..lineTo(42, 21)
        ..moveTo(50, 27)
        ..lineTo(54, 18),
      fur,
      7,
    );
    oval(50, 55, 31, 30, fur);
    oval(50, 71, 16, 12, const Color(0xffd5ccff));
    pair(() {
      eye(32, 53);
      oval(30, 63, 5.5, 3.5, _pink);
    });
    oval(50, 58, 9, 12, _ink);
    oval(47, 53, 2, 3, const Color(0xff8a7aab));
    smile(50, 74, 4.5);
  }

  void cat() {
    const ginger = Color(0xffffae43);
    const stripe = Color(0xffef6b34);
    pair(() {
      shape(
        Path()
          ..moveTo(16, 52)
          ..quadraticBezierTo(14, 9, 24, 18)
          ..lineTo(46, 37),
        ginger,
      );
      shape(
        Path()
          ..moveTo(22, 43)
          ..lineTo(22, 26)
          ..lineTo(35, 37),
        _pink,
      );
    });
    oval(50, 57, 35, 28, ginger);
    pair(() {
      line(
        Path()
          ..moveTo(40, 33)
          ..lineTo(42, 40),
        stripe,
        4.5,
      );
      oval(29, 63, 6, 4, _pink);
      line(
        Path()
          ..moveTo(22, 59)
          ..lineTo(10, 57)
          ..moveTo(22, 65)
          ..lineTo(12, 69),
        _ink,
        2.6,
      );
      oval(44, 68, 9, 7, _cream);
    });
    line(
      Path()
        ..moveTo(50, 31)
        ..lineTo(50, 43),
      stripe,
      5,
    );
    eye(35, 54);
    line(
      Path()
        ..moveTo(60, 55)
        ..quadraticBezierTo(66, 48, 71, 55),
    );
    oval(50, 62, 4.5, 3, _ink);
    pair(
      () => line(
        Path()
          ..moveTo(50, 64)
          ..quadraticBezierTo(48, 73, 42, 68),
        _ink,
        2.5,
      ),
    );
  }

  void frog() {
    const mint = Color(0xff13b98d);
    pair(() => dot(31, 36, 18, mint));
    oval(50, 59, 38, 26, mint);
    oval(50, 69, 27, 15, const Color(0xff8ff2bf));
    pair(() {
      dot(31, 36, 12, Colors.white);
      eye(33, 37, 7);
      oval(25, 58, 7, 4, _pink);
    });
    smile(50, 58, 13);
    dot(47, 13, 3, _cream);
    sparkle(87, 22, 7);
  }

  void whale() {
    const blue = Color(0xff2981ed);
    shape(
      Path()
        ..moveTo(69, 56)
        ..quadraticBezierTo(62, 37, 74, 33)
        ..quadraticBezierTo(81, 37, 81, 44)
        ..quadraticBezierTo(86, 37, 95, 40)
        ..quadraticBezierTo(94, 55, 80, 56)
        ..quadraticBezierTo(75, 73, 60, 76),
      blue,
    );
    oval(42, 57, 32, 25, blue);
    shape(
      Path()
        ..moveTo(12, 65)
        ..quadraticBezierTo(39, 78, 70, 68)
        ..cubicTo(61, 84, 24, 91, 12, 65),
      _cream,
    );
    eye(29, 53);
    oval(39, 60, 6, 3.5, _pink);
    line(
      Path()
        ..moveTo(13, 60)
        ..quadraticBezierTo(18, 66, 24, 61),
      _ink,
      3,
    );
    shape(
      Path()
        ..moveTo(46, 61)
        ..quadraticBezierTo(48, 75, 64, 74)
        ..quadraticBezierTo(62, 60, 46, 61),
      const Color(0xff195dc7),
    );
    line(
      Path()
        ..moveTo(39, 26)
        ..quadraticBezierTo(36, 16, 28, 18)
        ..moveTo(46, 25)
        ..quadraticBezierTo(48, 15, 55, 15),
      const Color(0xff20bce3),
      5,
    );
    dot(65, 24, 4, Colors.white);
  }

  void owl() {
    const plum = Color(0xff7044cc);
    pair(() {
      box(33, 79, 11, 10, 5, _yellow);
      shape(
        Path()
          ..moveTo(18, 46)
          ..quadraticBezierTo(13, 10, 22, 18)
          ..lineTo(48, 32),
        plum,
      );
    });
    box(16, 25, 68, 59, 27, plum);
    pair(() {
      dot(34, 47, 17, _cream);
      eye(34, 47, 10);
      line(
        Path()
          ..moveTo(33, 69)
          ..lineTo(37, 73)
          ..lineTo(41, 69),
        const Color(0xffbea6ff),
        3,
      );
    });
    shape(
      Path()
        ..moveTo(42, 58)
        ..quadraticBezierTo(50, 52, 58, 58)
        ..lineTo(50, 67),
      _yellow,
    );
    sparkle(50, 15, 6);
  }

  void bunny() {
    pair(() {
      turn(34, 33, -.21, () {
        oval(34, 33, 11, 25, _cream);
        oval(34, 32, 5, 17, _pink);
      });
    });
    oval(50, 61, 33, 26, _cream);
    pair(() {
      eye(36, 59);
      oval(29, 69, 6, 3.5, _pink);
    });
    oval(50, 65, 4, 3, const Color(0xffe55085));
    smile(50, 71, 5);
    for (var i = 0; i < 5; i++) {
      final a = 2 * math.pi * i / 5;
      dot(
        69 + 7 * math.cos(a),
        37 + 7 * math.sin(a),
        5.5,
        const Color(0xfffa487e),
      );
    }
    dot(69, 37, 5, _yellow);
  }

  void rocket() {
    const coral = Color(0xffff5772);
    sparkle(24, 27, 8);
    sparkle(80, 62, 8, _yellow);
    dot(51, 13, 2.8, _cream);
    dot(46, 87, 2.6, _cream);
    turn(50, 50, .72, () {
      shape(
        Path()
          ..moveTo(40, 66)
          ..quadraticBezierTo(37, 78, 50, 94)
          ..quadraticBezierTo(63, 78, 60, 66),
        _yellow,
      );
      shape(
        Path()
          ..moveTo(45, 68)
          ..lineTo(50, 85)
          ..lineTo(55, 68),
        _cream,
      );
      pair(
        () => shape(
          Path()
            ..moveTo(38, 42)
            ..quadraticBezierTo(21, 49, 23, 74)
            ..lineTo(41, 62),
          coral,
        ),
      );
      shape(
        Path()
          ..moveTo(50, 7)
          ..cubicTo(33, 22, 27, 50, 39, 69)
          ..lineTo(61, 69)
          ..cubicTo(73, 50, 67, 22, 50, 7),
        _cream,
      );
      shape(
        Path()
          ..moveTo(50, 7)
          ..quadraticBezierTo(41, 15, 38, 25)
          ..quadraticBezierTo(50, 29, 62, 25)
          ..quadraticBezierTo(59, 15, 50, 7),
        coral,
      );
      box(37, 64, 26, 7, 3, coral);
      dot(50, 44, 12, _ink);
      dot(50, 44, 8.5, const Color(0xff45cbec));
      dot(47, 41, 3, Colors.white);
    });
  }

  void soccer() {
    sparkle(18, 26, 7);
    sparkle(82, 70, 8, _yellow);
    turn(50, 50, .2, () {
      dot(50, 50, 34, _cream);
      canvas.save();
      canvas.clipPath(Path()..addOval(const Rect.fromLTWH(16, 16, 68, 68)));
      shape(
        Path()
          ..moveTo(5, 46)
          ..quadraticBezierTo(51, 103, 87, 45)
          ..lineTo(85, 85)
          ..lineTo(5, 85),
        const Color(0xffb7def2),
      );
      final center = Path();
      for (var i = 0; i < 5; i++) {
        final a = 2 * math.pi * i / 5;
        final x = 50 + 13 * math.sin(a), y = 50 - 13 * math.cos(a);
        if (i == 0) {
          center.moveTo(x, y);
        } else {
          center.lineTo(x, y);
        }
        turn(50, 50, a, () {
          line(
            Path()
              ..moveTo(50, 38)
              ..lineTo(50, 22),
            _ink,
            2.5,
          );
          shape(
            Path()
              ..moveTo(50, 27)
              ..lineTo(39, 19)
              ..lineTo(40, 14)
              ..lineTo(60, 14)
              ..lineTo(61, 19),
            _ink,
          );
          line(
            Path()
              ..moveTo(40, 20)
              ..lineTo(26, 26)
              ..lineTo(18, 41),
            _ink,
            2,
          );
        });
      }
      shape(center, _ink);
      canvas.restore();
    });
  }

  void camera() {
    const berry = Color(0xfff34570);
    turn(50, 50, -.14, () {
      box(64, 22, 13, 10, 4, berry);
      box(25, 18, 27, 17, 6, _ink);
      box(15, 28, 70, 53, 12, _ink);
      box(15, 26, 70, 51, 12, _cream);
      box(15, 41, 70, 28, 3, berry);
      dot(50, 55, 21, _cream);
      dot(50, 55, 17, _ink);
      dot(50, 55, 12, _purple);
      dot(51, 57, 8, const Color(0xff362288));
      dot(45, 50, 4, Colors.white);
      dot(57, 60, 2.5, const Color(0xffd2cdff));
      box(23, 31, 14, 6, 2, _teal);
    });
    sparkle(75, 21, 11);
  }

  void planet() {
    const ring = Color(0xff89ecdf);
    sparkle(22, 22, 8);
    sparkle(76, 81, 7, _yellow);
    dot(69, 14, 3, _pink);
    dot(35, 87, 2.5, _cream);
    turn(50, 50, -.34, () {
      final orbit = Rect.fromCenter(
        center: const Offset(50, 50),
        width: 88,
        height: 24,
      );
      canvas.drawOval(
        orbit,
        _stroke
          ..color = ring
          ..strokeWidth = 6,
      );
      dot(50, 50, 28, const Color(0xffff9958));
      shape(
        Path()
          ..moveTo(22, 50)
          ..cubicTo(22, 15, 70, 12, 77, 45)
          ..quadraticBezierTo(51, 65, 22, 50),
        _yellow,
      );
      eye(38, 42, 4);
      eye(62, 42, 4);
      smile(50, 47, 5);
      canvas.drawArc(
        orbit,
        0,
        math.pi,
        false,
        _stroke
          ..color = ring
          ..strokeWidth = 6,
      );
    });
  }
}
