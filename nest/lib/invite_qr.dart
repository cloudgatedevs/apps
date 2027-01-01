import 'package:flutter/material.dart';

import 'mobile_return.dart';

// No hosted URL is generated until all three origins and the handoff are
// explicitly configured. Manual and stored local invitations remain readable.
const _prefix = 'nest://join#';
bool get canGenerateInvitations =>
    !mobileHandoffEnabled || MobileSites.configured.valid;
final _tokenPattern = RegExp(r'^[0-9a-f]{48}$');

bool _valid(String token) =>
    token.length == 48 && _tokenPattern.hasMatch(token);

String inviteUri(String token) {
  if (!_valid(token)) throw ArgumentError('Invalid Nest invitation code.');
  if (!mobileHandoffEnabled) return '$_prefix$token';
  const sites = MobileSites.configured;
  if (!sites.valid) throw StateError('Invalid Nest mobile link configuration.');
  return '${sites.links}/join#$token';
}

/// Match the literal invitation format without normalizing a URL, unescaping
/// its fragment or accepting a bare token from a different source.
String? parseInvite(String input) {
  final trimmed = input.trim();
  final value = mobileHandoffEnabled
      ? MobileSites.configured.invitation(trimmed) ?? trimmed
      : trimmed;
  if (value.length != _prefix.length + 48 || !value.startsWith(_prefix)) {
    return null;
  }
  final token = value.substring(_prefix.length);
  return _valid(token) ? token : null;
}

class InviteQr extends StatelessWidget {
  const InviteQr({super.key, required this.token});

  final String token;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
    label: 'Family invitation QR code',
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: SizedBox.square(
        dimension: 246,
        child: CustomPaint(
          painter: _InvitePainter(
            inviteUri(token),
            MediaQuery.devicePixelRatioOf(context),
          ),
        ),
      ),
    ),
  );
}

// Both versions have one alignment target, equal-length data blocks,
// medium error correction and seven final remainder bits.
enum _Version {
  local(33, 2, 32, 18),
  https(41, 4, 27, 16);

  const _Version(this.size, this.blocks, this.data, this.parity);
  final int size, blocks, data, parity;
}

const _quiet = 4;
typedef _Matrix = List<List<int>>;

class _InvitePainter extends CustomPainter {
  _InvitePainter(this.uri, this.ratio);
  final String uri;
  final double ratio;
  late final _Version version = uri.startsWith(_prefix)
      ? _Version.local
      : _Version.https;
  late final _Matrix modules = _encode(uri, version);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = false;
    canvas.drawRect(Offset.zero & size, paint..color = Colors.white);
    paint.color = Colors.black;
    final side = version.size;
    final pitch = size.shortestSide / (side + 2 * _quiet);
    final pixels = (pitch * ratio).floor();
    final unit = pixels == 0 ? pitch : pixels / ratio;
    double origin(double span) =>
        ((span - side * unit) * ratio / 2).round() / ratio;
    final left = origin(size.width);
    final top = origin(size.height);
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        if (modules[y][x] == 1) {
          canvas.drawRect(
            Rect.fromLTWH(left + x * unit, top + y * unit, unit, unit),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_InvitePainter old) =>
      old.uri != uri || old.ratio != ratio;
}

// Reed–Solomon arithmetic over GF(256), with the QR primitive polynomial.
int _multiply(int a, int b) {
  var result = 0;
  while (b != 0) {
    if (b.isOdd) result ^= a;
    b >>= 1;
    a <<= 1;
    if (a >= 256) a ^= 0x11d;
  }
  return result;
}

List<int> _generator(int parity) {
  final coefficients = [1];
  var root = 1;
  for (var i = 0; i < parity; i++) {
    coefficients.add(0);
    for (var j = i + 1; j > 0; j--) {
      coefficients[j] ^= _multiply(coefficients[j - 1], root);
    }
    root = _multiply(root, 2);
  }
  return coefficients;
}

List<int> _block(List<int> data, List<int> generator) {
  final parity = generator.length - 1;
  final remainder = [...data, ...List.filled(parity, 0)];
  for (var i = 0; i < data.length; i++) {
    final leading = remainder[i];
    for (var j = 0; j <= parity; j++) {
      remainder[i + j] ^= _multiply(leading, generator[j]);
    }
  }
  return [...data, ...remainder.skip(data.length)];
}

List<int> _codewords(String uri, _Version version) {
  // Byte mode (0100), 8-bit ASCII length and four terminator bits.
  final capacity = version.blocks * version.data;
  if (uri.length + 2 > capacity || uri.codeUnits.any((byte) => byte > 127)) {
    throw ArgumentError('Unsupported invitation length or character.');
  }
  final data = [0x40 | (uri.length >> 4)];
  var low = uri.length & 15;
  for (final byte in uri.codeUnits) {
    data.add((low << 4) | (byte >> 4));
    low = byte & 15;
  }
  data.add(low << 4);
  for (var i = 0; data.length < capacity; i++) {
    data.add(i.isEven ? 0xec : 0x11);
  }
  final generator = _generator(version.parity);
  final blocks = [
    for (var start = 0; start < capacity; start += version.data)
      _block(data.sublist(start, start + version.data), generator),
  ];
  return [
    for (var i = 0; i < version.data + version.parity; i++)
      for (final block in blocks) block[i],
  ];
}

// Medium error correction has format prefix 00. Append the BCH remainder
// and apply the fixed format mask, then write the two redundant copies.
void _format(_Matrix grid, int mask) {
  final side = grid.length;
  var remainder = mask;
  for (var i = 0; i < 10; i++) {
    remainder = (remainder << 1) ^ ((remainder >> 9) * 0x537);
  }
  final bits = ((mask << 10) | remainder) ^ 0x5412;
  int bit(int i) => (bits >> i) & 1;
  for (var i = 0; i < 6; i++) {
    grid[i][8] = bit(i);
  }
  grid[7][8] = bit(6);
  grid[8][8] = bit(7);
  grid[8][7] = bit(8);
  for (var i = 9; i < 15; i++) {
    grid[8][14 - i] = bit(i);
  }
  for (var i = 0; i < 8; i++) {
    grid[8][side - 1 - i] = bit(i);
  }
  for (var i = 8; i < 15; i++) {
    grid[side - 15 + i][8] = bit(i);
  }
  grid[side - 8][8] = 1;
}

_Matrix _patterns(int side) {
  // -1 marks cells left for the interleaved data and remaining zero bits.
  final grid = List.generate(side, (_) => List.filled(side, -1));
  for (var i = 0; i < side; i++) {
    grid[i][6] = grid[6][i] = i.isEven ? 1 : 0;
  }
  void target(int cx, int cy, {bool alignment = false}) {
    final radius = alignment ? 2 : 4;
    for (var y = -radius; y <= radius; y++) {
      for (var x = -radius; x <= radius; x++) {
        if (cy + y < 0 || cx + x < 0 || cy + y >= side || cx + x >= side)
          continue;
        final distance = x.abs() > y.abs() ? x.abs() : y.abs();
        final white = alignment
            ? distance == 1
            : distance == 2 || distance == 4;
        grid[cy + y][cx + x] = white ? 0 : 1;
      }
    }
  }

  target(3, 3);
  target(side - 4, 3);
  target(3, side - 4);
  target(side - 7, side - 7, alignment: true);
  return grid;
}

bool _mask(int mask, int x, int y) => switch (mask) {
  0 => (x + y).isEven,
  1 => y.isEven,
  2 => x % 3 == 0,
  3 => (x + y) % 3 == 0,
  4 => (y ~/ 2 + x ~/ 3).isEven,
  5 => (x * y) % 2 + (x * y) % 3 == 0,
  6 => ((x * y) % 2 + (x * y) % 3).isEven,
  _ => ((x + y) % 2 + (x * y) % 3).isEven,
};

int _penalty(_Matrix grid) {
  final side = grid.length;
  var score = 0;
  var dark = 0;
  // Penalize long runs and finder-like sequences in either direction.
  void checkLine(List<int> line) {
    var run = 0, previous = -1, window = 0;
    for (var i = 0; i < line.length; i++) {
      final value = line[i];
      run = previous == value ? run + 1 : 1;
      if (run >= 5) score += run == 5 ? 3 : 1;
      previous = value;
      window = ((window << 1) | value) & 0x7ff;
      if (i >= 10 && (window == 0x05d || window == 0x5d0)) score += 40;
    }
  }

  for (var y = 0; y < side; y++) {
    checkLine(grid[y]);
    checkLine([for (final row in grid) row[y]]);
    for (var x = 0; x < side; x++) {
      final value = grid[y][x];
      dark += value;
      if (x > 0 &&
          y > 0 &&
          grid[y][x - 1] == value &&
          grid[y - 1][x] == value &&
          grid[y - 1][x - 1] == value)
        score += 3;
    }
  }
  final area = side * side;
  return score + 10 * ((20 * dark - 10 * area).abs() ~/ area);
}

_Matrix _encode(String uri, _Version version) {
  final side = version.size;
  final words = _codewords(uri, version);
  final base = _patterns(side);
  late _Matrix selected;
  var best = 1 << 30;
  for (var mask = 0; mask < 8; mask++) {
    final grid = [for (final row in base) row.toList()];
    _format(grid, mask);
    var index = 0;
    var up = true;
    for (var right = side - 1; right > 0; right -= 2) {
      if (right == 6) right--; // Skip the vertical timing pattern.
      for (var step = 0; step < side; step++) {
        final y = up ? side - 1 - step : step;
        for (var x = right; x > right - 2; x--) {
          if (grid[y][x] != -1) continue;
          final bit = index < words.length * 8
              ? (words[index ~/ 8] >> (7 - index % 8)) & 1
              : 0;
          grid[y][x] = bit ^ (_mask(mask, x, y) ? 1 : 0);
          index++;
        }
      }
      up = !up;
    }
    assert(index == words.length * 8 + 7);
    final score = _penalty(grid);
    if (score < best) {
      best = score;
      selected = grid;
    }
  }
  return selected;
}
