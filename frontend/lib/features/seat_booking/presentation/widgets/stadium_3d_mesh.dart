import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Immutable 3D vector in world or camera space.
class Vec3 {
  final double x;
  final double y;
  final double z;

  const Vec3(this.x, this.y, this.z);

  Vec3 operator +(Vec3 o) => Vec3(x + o.x, y + o.y, z + o.z);
  Vec3 operator -(Vec3 o) => Vec3(x - o.x, y - o.y, z - o.z);
  Vec3 operator *(double s) => Vec3(x * s, y * s, z * s);

  double dot(Vec3 o) => x * o.x + y * o.y + z * o.z;

  Vec3 cross(Vec3 o) =>
      Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);

  double get length => math.sqrt(x * x + y * y + z * z);

  Vec3 get normalized {
    final len = length;
    if (len < 1e-6) return const Vec3(0, 1, 0);
    return Vec3(x / len, y / len, z / len);
  }

  static Vec3 lerp(Vec3 a, Vec3 b, double t) =>
      Vec3(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t);
}

/// Represents a single solid polygon face in 3D world space.
class SolidFace3D {
  final List<Vec3> vertices;
  final Color color;
  final Color? strokeColor;
  final double strokeWidth;
  final double cx;
  final double cy;
  final double cz;
  final double radius;
  double sortDepth = 0;

  SolidFace3D._internal({
    required this.vertices,
    required this.color,
    this.strokeColor,
    this.strokeWidth = 0.6,
    required this.cx,
    required this.cy,
    required this.cz,
    required this.radius,
  });

  factory SolidFace3D({
    required List<Vec3> vertices,
    required Color color,
    Color? strokeColor,
    double strokeWidth = 0.6,
  }) {
    double sx = 0, sy = 0, sz = 0;
    for (final v in vertices) {
      sx += v.x;
      sy += v.y;
      sz += v.z;
    }
    final n = vertices.length;
    final cx = sx / n;
    final cy = sy / n;
    final cz = sz / n;
    double maxR2 = 0;
    for (final v in vertices) {
      final dx = v.x - cx;
      final dy = v.y - cy;
      final dz = v.z - cz;
      final r2 = dx * dx + dy * dy + dz * dz;
      if (r2 > maxR2) maxR2 = r2;
    }
    return SolidFace3D._internal(
      vertices: vertices,
      color: color,
      strokeColor: strokeColor,
      strokeWidth: strokeWidth,
      cx: cx,
      cy: cy,
      cz: cz,
      radius: math.sqrt(maxR2),
    );
  }

  Vec3 get centroid => Vec3(cx, cy, cz);

  Vec3 get normal {
    if (vertices.length < 3) return const Vec3(0, 1, 0);
    final a = vertices[1] - vertices[0];
    final b = vertices[2] - vertices[0];
    return a.cross(b).normalized;
  }
}

/// Computes realistic directional Lambertian + ambient shading for a face.
Color shadeFaceColor(
  Color base,
  Vec3 normal, {
  Vec3 lightDir = const Vec3(0.45, 0.82, -0.35),
  double ambient = 0.44,
  bool doubleSided = true,
}) {
  final l = lightDir.normalized;
  final rawDot = normal.dot(l);
  final ndotl = doubleSided ? rawDot.abs() : math.max(0.0, rawDot);
  // Subtle upward sky-bounce bias so upward faces read brighter than side walls
  final upBias = (normal.y.abs() * 0.14);
  final intensity = (ambient + ndotl * (1.0 - ambient) + upBias).clamp(
    0.22,
    1.12,
  );

  final a = base.a;
  final r = (base.r * intensity).clamp(0.0, 1.0);
  final g = (base.g * intensity).clamp(0.0, 1.0);
  final b = (base.b * intensity).clamp(0.0, 1.0);
  return Color.from(alpha: a, red: r, green: g, blue: b);
}

/// Appends a solid 3D prism connecting a 4-point [bottom] quad to a 4-point [top] quad.
void appendSolidPrism(
  List<SolidFace3D> out, {
  required List<Vec3> bottom,
  required List<Vec3> top,
  required Color topColor,
  required Color sideColor,
  Color? bottomColor,
  Color? topStroke,
  Color? sideStroke,
  bool includeBottom = false,
  Vec3 lightDir = const Vec3(0.45, 0.82, -0.35),
}) {
  // Top face
  final topFace = SolidFace3D(
    vertices: top,
    color: shadeFaceColor(topColor, _quadNormal(top), lightDir: lightDir),
    strokeColor: topStroke,
  );
  out.add(topFace);

  // Optional bottom face (useful for overhanging roofs/ledges)
  if (includeBottom) {
    final botRev = [bottom[3], bottom[2], bottom[1], bottom[0]];
    out.add(
      SolidFace3D(
        vertices: botRev,
        color: shadeFaceColor(
          bottomColor ?? sideColor,
          _quadNormal(botRev),
          lightDir: lightDir,
          ambient: 0.32,
        ),
        strokeColor: sideStroke,
      ),
    );
  }

  // 4 extruded side walls
  for (int i = 0; i < 4; i++) {
    final next = (i + 1) % 4;
    final wallVerts = [bottom[i], bottom[next], top[next], top[i]];
    final n = _quadNormal(wallVerts);
    out.add(
      SolidFace3D(
        vertices: wallVerts,
        color: shadeFaceColor(sideColor, n, lightDir: lightDir, ambient: 0.36),
        strokeColor: sideStroke,
        strokeWidth: 0.5,
      ),
    );
  }
}

/// Appends an axis-aligned solid 3D box from min/max bounds.
void appendSolidBox(
  List<SolidFace3D> out, {
  required double minX,
  required double maxX,
  required double minY,
  required double maxY,
  required double minZ,
  required double maxZ,
  required Color topColor,
  required Color sideColor,
  Color? bottomColor,
  Color? topStroke,
  bool includeBottom = false,
  Vec3 lightDir = const Vec3(0.45, 0.82, -0.35),
}) {
  appendSolidPrism(
    out,
    bottom: [
      Vec3(minX, minY, minZ),
      Vec3(maxX, minY, minZ),
      Vec3(maxX, minY, maxZ),
      Vec3(minX, minY, maxZ),
    ],
    top: [
      Vec3(minX, maxY, minZ),
      Vec3(maxX, maxY, minZ),
      Vec3(maxX, maxY, maxZ),
      Vec3(minX, maxY, maxZ),
    ],
    topColor: topColor,
    sideColor: sideColor,
    bottomColor: bottomColor,
    topStroke: topStroke,
    includeBottom: includeBottom,
    lightDir: lightDir,
  );
}

/// Appends a solid 3D oriented box along [frontDir] and [rightDir] bases.
void appendOrientedBox(
  List<SolidFace3D> out, {
  required Vec3 origin,
  required Vec3 frontDir,
  required Vec3 rightDir,
  required double frontStart,
  required double frontEnd,
  required double rightStart,
  required double rightEnd,
  required double yBottom,
  required double yTop,
  required Color topColor,
  required Color sideColor,
  Color? frontColor,
  Color? topStroke,
  bool includeBottom = false,
  Vec3 lightDir = const Vec3(0.45, 0.82, -0.35),
}) {
  Vec3 pt(double f, double r, double y) => Vec3(
    origin.x + frontDir.x * f + rightDir.x * r,
    origin.y + y,
    origin.z + frontDir.z * f + rightDir.z * r,
  );

  final bottom = [
    pt(frontStart, rightStart, yBottom),
    pt(frontStart, rightEnd, yBottom),
    pt(frontEnd, rightEnd, yBottom),
    pt(frontEnd, rightStart, yBottom),
  ];
  final top = [
    pt(frontStart, rightStart, yTop),
    pt(frontStart, rightEnd, yTop),
    pt(frontEnd, rightEnd, yTop),
    pt(frontEnd, rightStart, yTop),
  ];

  // Top face
  out.add(
    SolidFace3D(
      vertices: top,
      color: shadeFaceColor(topColor, _quadNormal(top), lightDir: lightDir),
      strokeColor: topStroke,
    ),
  );

  if (includeBottom) {
    final botRev = [bottom[3], bottom[2], bottom[1], bottom[0]];
    out.add(
      SolidFace3D(
        vertices: botRev,
        color: shadeFaceColor(
          sideColor,
          _quadNormal(botRev),
          lightDir: lightDir,
          ambient: 0.3,
        ),
      ),
    );
  }

  for (int i = 0; i < 4; i++) {
    final next = (i + 1) % 4;
    final wall = [bottom[i], bottom[next], top[next], top[i]];
    // i == 2 is the frontEnd face (facing toward pitch/viewer when frontEnd > frontStart)
    final baseCol = (i == 2 && frontColor != null) ? frontColor : sideColor;
    out.add(
      SolidFace3D(
        vertices: wall,
        color: shadeFaceColor(baseCol, _quadNormal(wall), lightDir: lightDir),
        strokeWidth: 0.4,
      ),
    );
  }
}

/// Builds a multi-part solid 3D stadium chair (contact shadow + bolted floor baseplate + pedestal + cushion box + reclined backrest + armrests).
void appendSolidStadiumChair(
  List<SolidFace3D> out, {
  required Vec3 floorCenter,
  required Vec3 frontDir,
  required Vec3 rightDir,
  required Color seatColor,
  required Color cushionColor,
  required Color shellColor,
  required Color rimHighlight,
  double scale = 1.0,
  bool includeArmrests = true,
  bool includePedestal = true,
  bool includeBackrest = true,
  bool highDetail = true,
  Vec3 lightDir = const Vec3(0.45, 0.82, -0.35),
}) {
  final hw = 0.40 * scale;
  final panFront = 0.28 * scale;
  final panBack = -0.18 * scale;
  final panBot = 0.34 * scale;
  final panTop = 0.44 * scale;
  final backTop = 1.02 * scale;
  final backLean = 0.09 * scale;

  Vec3 pt(double f, double r, double y) => Vec3(
    floorCenter.x + frontDir.x * f + rightDir.x * r,
    floorCenter.y + y,
    floorCenter.z + frontDir.z * f + rightDir.z * r,
  );

  // 1. Concrete Contact Shadow + Bolted Cast-Steel Floor Flange Baseplate
  if (includePedestal) {
    if (highDetail) {
      out.add(
        SolidFace3D(
          vertices: [
            pt(-0.24 * scale, -0.34 * scale, 0.008),
            pt(-0.24 * scale, 0.34 * scale, 0.008),
            pt(0.24 * scale, 0.34 * scale, 0.008),
            pt(0.24 * scale, -0.34 * scale, 0.008),
          ],
          color: Colors.black.withValues(alpha: 0.28),
        ),
      );
      appendOrientedBox(
        out,
        origin: floorCenter,
        frontDir: frontDir,
        rightDir: rightDir,
        frontStart: -0.16 * scale,
        frontEnd: 0.16 * scale,
        rightStart: -0.16 * scale,
        rightEnd: 0.16 * scale,
        yBottom: 0.0,
        yTop: 0.045 * scale,
        topColor: const Color(0xFF1E293B),
        sideColor: const Color(0xFF0F172A),
        lightDir: lightDir,
      );
    }
    appendOrientedBox(
      out,
      origin: floorCenter,
      frontDir: frontDir,
      rightDir: rightDir,
      frontStart: -0.09 * scale,
      frontEnd: 0.09 * scale,
      rightStart: -0.09 * scale,
      rightEnd: 0.09 * scale,
      yBottom: highDetail ? 0.04 * scale : 0.0,
      yTop: panBot,
      topColor: shellColor,
      sideColor: shellColor,
      lightDir: lightDir,
    );
  }

  // 2. Solid 3D Seat Cushion Box (closed underneath for upward views)
  appendOrientedBox(
    out,
    origin: floorCenter,
    frontDir: frontDir,
    rightDir: rightDir,
    frontStart: panBack,
    frontEnd: panFront,
    rightStart: -hw,
    rightEnd: hw,
    yBottom: panBot,
    yTop: panTop,
    topColor: cushionColor,
    sideColor: shellColor,
    frontColor: cushionColor,
    topStroke: highDetail ? rimHighlight.withValues(alpha: 0.25) : null,
    includeBottom: highDetail,
    lightDir: lightDir,
  );

  // 3. Solid 3D Reclined Contoured Backrest Prism (with rear shell, side cheeks & top crest)
  if (includeBackrest) {
    final backBot = [
      pt(panBack - 0.11 * scale, -hw, panTop - 0.02 * scale),
      pt(panBack - 0.11 * scale, hw, panTop - 0.02 * scale),
      pt(panBack + 0.02 * scale, hw, panTop - 0.02 * scale),
      pt(panBack + 0.02 * scale, -hw, panTop - 0.02 * scale),
    ];
    final backTopVerts = [
      pt(panBack - 0.11 * scale - backLean, -hw * 0.94, backTop),
      pt(panBack - 0.11 * scale - backLean, hw * 0.94, backTop),
      pt(panBack + 0.02 * scale - backLean, hw * 0.94, backTop),
      pt(panBack + 0.02 * scale - backLean, -hw * 0.94, backTop),
    ];

    // Top crest cap of backrest
    out.add(
      SolidFace3D(
        vertices: backTopVerts,
        color: shadeFaceColor(
          rimHighlight,
          _quadNormal(backTopVerts),
          lightDir: lightDir,
        ),
        strokeColor: highDetail ? rimHighlight.withValues(alpha: 0.55) : null,
        strokeWidth: 0.8,
      ),
    );

    // Rear shell (i == 0), right cheek (i == 1), front upholstered face (i == 2), left cheek (i == 3)
    for (int i = 0; i < 4; i++) {
      final next = (i + 1) % 4;
      final wall = [
        backBot[i],
        backBot[next],
        backTopVerts[next],
        backTopVerts[i],
      ];
      final Color col = i == 2 ? seatColor : shellColor;
      out.add(
        SolidFace3D(
          vertices: wall,
          color: shadeFaceColor(col, _quadNormal(wall), lightDir: lightDir),
          strokeColor: (highDetail && i == 2)
              ? rimHighlight.withValues(alpha: 0.35)
              : null,
          strokeWidth: 0.6,
        ),
      );
    }
  }

  // 4. Solid 3D Armrests
  if (includeArmrests && highDetail) {
    final armTopY = panTop + 0.21 * scale;
    final armBotY = panTop + 0.13 * scale;
    for (final sideSign in [-1.0, 1.0]) {
      final rIn = sideSign * (hw - 0.06 * scale);
      final rOut = sideSign * (hw + 0.05 * scale);
      appendOrientedBox(
        out,
        origin: floorCenter,
        frontDir: frontDir,
        rightDir: rightDir,
        frontStart: panBack - 0.02 * scale,
        frontEnd: panFront - 0.04 * scale,
        rightStart: math.min(rIn, rOut),
        rightEnd: math.max(rIn, rOut),
        yBottom: armBotY,
        yTop: armTopY,
        topColor: shellColor,
        sideColor: shellColor,
        includeBottom: true,
        lightDir: lightDir,
      );
    }
  }
}

Vec3 _quadNormal(List<Vec3> pts) {
  if (pts.length < 3) return const Vec3(0, 1, 0);
  return (pts[1] - pts[0]).cross(pts[2] - pts[0]).normalized;
}
