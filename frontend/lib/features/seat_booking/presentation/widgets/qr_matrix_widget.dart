import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Pure-Dart ISO/IEC 18004 QR Code encoder (Version 3-L, 29x29 modules, Byte mode)
/// with Reed-Solomon GF(256) error correction so E-Tickets render real scannable QR codes
/// without requiring external dependencies.
class QrMatrixEncoder {
  static const int versionSize = 29; // Version 3 (4 * 3 + 17)
  static const int _dataCodewords = 55; // Version 3-L capacity
  static const int _ecCodewords = 15; // Version 3-L EC count

  static final List<int> _exp = _buildExpTable();
  static final List<int> _log = _buildLogTable(_exp);
  static final List<int> _rsGen = _buildRsGenerator(_ecCodewords);

  static List<int> _buildExpTable() {
    final exp = List<int>.filled(512, 0);
    int v = 1;
    for (int i = 0; i < 255; i++) {
      exp[i] = v;
      v <<= 1;
      if ((v & 0x100) != 0) {
        v ^= 0x11D; // Primitive polynomial x^8 + x^4 + x^3 + x^2 + 1
      }
    }
    for (int i = 255; i < 512; i++) {
      exp[i] = exp[i - 255];
    }
    return exp;
  }

  static List<int> _buildLogTable(List<int> exp) {
    final log = List<int>.filled(256, 0);
    for (int i = 0; i < 255; i++) {
      log[exp[i]] = i;
    }
    return log;
  }

  static int _gfMul(int a, int b) {
    if (a == 0 || b == 0) return 0;
    return _exp[_log[a] + _log[b]];
  }

  static List<int> _buildRsGenerator(int degree) {
    var gen = <int>[1];
    for (int i = 0; i < degree; i++) {
      final factor = [1, _exp[i]];
      final next = List<int>.filled(gen.length + 1, 0);
      for (int a = 0; a < gen.length; a++) {
        for (int b = 0; b < 2; b++) {
          next[a + b] ^= _gfMul(gen[a], factor[b]);
        }
      }
      gen = next;
    }
    return gen;
  }

  static List<int> _computeRsEcc(List<int> data) {
    final ecc = List<int>.filled(_ecCodewords, 0);
    for (final byte in data) {
      final factor = byte ^ ecc[0];
      for (int i = 0; i < _ecCodewords - 1; i++) {
        ecc[i] = ecc[i + 1] ^ _gfMul(_rsGen[i + 1], factor);
      }
      ecc[_ecCodewords - 1] = _gfMul(_rsGen[_ecCodewords], factor);
    }
    return ecc;
  }

  /// Generates a 29x29 boolean QR matrix (`true` = dark module).
  static List<List<bool>> encode(String payload) {
    final utf8Bytes = utf8.encode(payload);
    final maxBytes =
        _dataCodewords -
        2; // 4-bit mode + 8-bit length + 4-bit term = 2 bytes overhead
    final usableLen = math.min(utf8Bytes.length, maxBytes);

    final bits = <int>[];
    void pushBits(int val, int count) {
      for (int i = count - 1; i >= 0; i--) {
        bits.add((val >> i) & 1);
      }
    }

    // Byte mode indicator (0100) + 8-bit char count
    pushBits(0x4, 4);
    pushBits(usableLen, 8);
    for (int i = 0; i < usableLen; i++) {
      pushBits(utf8Bytes[i] & 0xFF, 8);
    }
    // Terminator (up to 4 zeros)
    final termLen = math.min(4, _dataCodewords * 8 - bits.length);
    for (int i = 0; i < termLen; i++) {
      bits.add(0);
    }
    while (bits.length % 8 != 0) {
      bits.add(0);
    }

    final codewords = <int>[];
    for (int i = 0; i < bits.length; i += 8) {
      int b = 0;
      for (int j = 0; j < 8; j++) {
        b = (b << 1) | bits[i + j];
      }
      codewords.add(b);
    }
    const padBytes = [0xEC, 0x11];
    int padIdx = 0;
    while (codewords.length < _dataCodewords) {
      codewords.add(padBytes[padIdx % 2]);
      padIdx++;
    }

    final allCodewords = [...codewords, ..._computeRsEcc(codewords)];
    final streamBits = <int>[];
    for (final cw in allCodewords) {
      for (int i = 7; i >= 0; i--) {
        streamBits.add((cw >> i) & 1);
      }
    }
    // Version 3 has 7 remainder zero bits
    for (int i = 0; i < 7; i++) {
      streamBits.add(0);
    }

    final modules = List.generate(
      versionSize,
      (_) => List<bool>.filled(versionSize, false),
    );
    final isFunction = List.generate(
      versionSize,
      (_) => List<bool>.filled(versionSize, false),
    );

    void setMod(int r, int c, bool dark, {bool fn = true}) {
      if (r < 0 || r >= versionSize || c < 0 || c >= versionSize) return;
      modules[r][c] = dark;
      if (fn) isFunction[r][c] = true;
    }

    // 1. Finder patterns + 1px white separators
    void drawFinder(int top, int left) {
      for (int dr = -1; dr <= 7; dr++) {
        for (int dc = -1; dc <= 7; dc++) {
          final r = top + dr;
          final c = left + dc;
          if (r < 0 || r >= versionSize || c < 0 || c >= versionSize) continue;
          final isSep = dr == -1 || dr == 7 || dc == -1 || dc == 7;
          final dist = math.max((dr - 3).abs(), (dc - 3).abs());
          setMod(r, c, !isSep && dist != 2);
        }
      }
    }

    drawFinder(0, 0);
    drawFinder(0, versionSize - 7);
    drawFinder(versionSize - 7, 0);

    // 2. Version 3 single alignment pattern centered at (22, 22)
    for (int dr = -2; dr <= 2; dr++) {
      for (int dc = -2; dc <= 2; dc++) {
        final dist = math.max(dr.abs(), dc.abs());
        setMod(22 + dr, 22 + dc, dist != 1);
      }
    }

    // 3. Timing patterns along row 6 and col 6
    for (int i = 8; i < versionSize - 8; i++) {
      setMod(6, i, i.isEven);
      setMod(i, 6, i.isEven);
    }

    // 4. Reserve & write format info (Error Correction L = 01, Mask 0 = 000 -> 0x77C4)
    const int formatBits = 0x77C4; // MSB 14 -> LSB 0: 111011111000100
    bool fmtBit(int bitIdxFromLsb) => ((formatBits >> bitIdxFromLsb) & 1) == 1;

    // Horizontal top-left (bits 14..9 -> col 0..5, bit 8 -> col 7, bit 7 -> col 8)
    for (int i = 0; i < 6; i++) {
      setMod(8, i, fmtBit(14 - i));
    }
    setMod(8, 7, fmtBit(8));
    setMod(8, 8, fmtBit(7));
    setMod(7, 8, fmtBit(6));
    // Vertical top-left (bits 5..0 -> row 5..0)
    for (int i = 0; i < 6; i++) {
      setMod(5 - i, 8, fmtBit(5 - i));
    }

    // Bottom-left vertical (bits 14..8) & Top-right horizontal (bits 7..0)
    for (int i = 0; i < 7; i++) {
      setMod(versionSize - 1 - i, 8, fmtBit(14 - i));
    }
    setMod(versionSize - 8, 8, true); // Mandatory dark module at (4*V+9, 8)
    for (int i = 0; i < 8; i++) {
      setMod(8, versionSize - 8 + i, fmtBit(7 - i));
    }

    // 5. Zig-zag data + ECC module placement with Mask 0 ((r + c) % 2 == 0)
    int bitIdx = 0;
    bool goingUp = true;
    for (int right = versionSize - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5; // Skip vertical timing col
      for (int vert = 0; vert < versionSize; vert++) {
        final r = goingUp ? versionSize - 1 - vert : vert;
        for (int dx = 0; dx < 2; dx++) {
          final c = right - dx;
          if (isFunction[r][c]) continue;
          final rawBit = bitIdx < streamBits.length ? streamBits[bitIdx++] : 0;
          final masked = ((r + c) & 1) == 0 ? (rawBit ^ 1) : rawBit;
          setMod(r, c, masked == 1, fn: false);
        }
      }
      goingUp = !goingUp;
    }

    return modules;
  }
}

/// Renders a crisp scannable ISO QR code widget with white quiet zone.
class QrMatrixView extends StatelessWidget {
  final String data;
  final double size;

  const QrMatrixView({super.key, required this.data, this.size = 84});

  @override
  Widget build(BuildContext context) {
    final matrix = QrMatrixEncoder.encode(data);
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: CustomPaint(painter: _QrMatrixPainter(matrix: matrix)),
    );
  }
}

class _QrMatrixPainter extends CustomPainter {
  final List<List<bool>> matrix;
  final Paint _darkPaint = Paint()..color = const Color(0xFF0F172A);

  _QrMatrixPainter({required this.matrix});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || matrix.isEmpty) return;
    final n = matrix.length;
    final cell = size.width / n;
    for (int r = 0; r < n; r++) {
      final row = matrix[r];
      for (int c = 0; c < n; c++) {
        if (!row[c]) continue;
        canvas.drawRect(
          Rect.fromLTWH(c * cell, r * cell, cell + 0.15, cell + 0.15),
          _darkPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrMatrixPainter oldDelegate) =>
      oldDelegate.matrix != matrix;
}
