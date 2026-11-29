import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/stadium_models.dart';
import 'stadium_3d_mesh.dart';

/// Orthonormal 3x3 rotation matrix supporting smooth gimbal-lock-free
/// 360-degree horizontal and vertical trackball rotation.
class _Mat3 {
  final Vec3 r0;
  final Vec3 r1;
  final Vec3 r2;

  const _Mat3(this.r0, this.r1, this.r2);

  factory _Mat3.rotX(double a) {
    final c = math.cos(a);
    final s = math.sin(a);
    return _Mat3(const Vec3(1, 0, 0), Vec3(0, c, -s), Vec3(0, s, c));
  }

  factory _Mat3.rotY(double a) {
    final c = math.cos(a);
    final s = math.sin(a);
    return _Mat3(Vec3(c, 0, -s), const Vec3(0, 1, 0), Vec3(s, 0, c));
  }

  factory _Mat3.fromPitchYaw(double pitch, double yaw) {
    return _Mat3.rotX(pitch).multiply(_Mat3.rotY(yaw));
  }

  _Mat3 multiply(_Mat3 o) {
    final c0 = Vec3(o.r0.x, o.r1.x, o.r2.x);
    final c1 = Vec3(o.r0.y, o.r1.y, o.r2.y);
    final c2 = Vec3(o.r0.z, o.r1.z, o.r2.z);
    return _Mat3(
      Vec3(r0.dot(c0), r0.dot(c1), r0.dot(c2)),
      Vec3(r1.dot(c0), r1.dot(c1), r1.dot(c2)),
      Vec3(r2.dot(c0), r2.dot(c1), r2.dot(c2)),
    );
  }

  Vec3 apply(Vec3 p) => Vec3(r0.dot(p), r1.dot(p), r2.dot(p));

  @override
  bool operator ==(Object other) {
    if (other is! _Mat3) return false;
    return r0.x == other.r0.x &&
        r0.y == other.r0.y &&
        r0.z == other.r0.z &&
        r1.x == other.r1.x &&
        r1.y == other.r1.y &&
        r1.z == other.r1.z &&
        r2.x == other.r2.x &&
        r2.y == other.r2.y &&
        r2.z == other.r2.z;
  }

  @override
  int get hashCode =>
      Object.hash(r0.x, r0.y, r0.z, r1.x, r1.y, r1.z, r2.x, r2.y, r2.z);
}

enum _FaceRole { structure, fieldDeck, ledRibbon, roofUnderPod, roof }

class _BakedFace {
  final List<Vec3> vertices;
  final Vec3 centroid;
  final Color nightColor;
  final Color dayColor;
  final Color? nightStroke;
  final Color? dayStroke;
  final double strokeWidth;
  final _FaceRole role;
  double sortDepth = 0;

  _BakedFace({
    required this.vertices,
    required this.centroid,
    required this.nightColor,
    required this.dayColor,
    this.nightStroke,
    this.dayStroke,
    this.strokeWidth = 0.6,
    this.role = _FaceRole.structure,
  });
}

/// Caches shaded 3D stadium & precinct geometry across frames so panning/fly-in
/// performs zero mesh allocations or normal lighting math per frame.
class _StadiumMeshCache {
  String _cacheKey = '';
  List<_BakedFace> _faces = const [];

  static const Vec3 _sunDir = Vec3(0.45, 0.85, -0.35);
  static const int _ringSegments = 24;
  // Offset by -45 deg so each of the 4 stands owns 6 symmetrical oval segments.
  static const double _ringStartAngle = -math.pi / 4;

  List<_BakedFace> resolve({
    required String stadiumId,
    required List<StadiumStand> stands,
    required String selectedStandId,
    required bool showPins,
    required bool showCityMap,
  }) {
    final spec = StadiumArchitectureSpec.forStadium(stadiumId);
    final key =
        '${spec.stadiumId}|$selectedStandId|$showPins|$showCityMap|${stands.length}';
    if (_cacheKey == key && _faces.isNotEmpty) {
      return _faces;
    }

    _cacheKey = key;
    final nightFaces = <SolidFace3D>[];
    final dayFaces = <SolidFace3D>[];
    final roles = <_FaceRole>[];

    void recordRange(int startIdx, int endIdx, _FaceRole role) {
      for (int i = startIdx; i < endIdx; i++) {
        roles.add(role);
      }
    }

    if (showCityMap) {
      final s0 = nightFaces.length;
      _appendCityBlocksAndTrees(nightFaces, spec: spec, daylightFactor: 0.0);
      _appendCityBlocksAndTrees(dayFaces, spec: spec, daylightFactor: 1.0);
      recordRange(s0, nightFaces.length, _FaceRole.structure);
    }

    final standMap = {for (final s in stands) s.side: s};

    final sStruct = nightFaces.length;
    _appendOvalPodiumAndStairs(nightFaces, spec: spec, daylightFactor: 0.0);
    _appendOvalPodiumAndStairs(dayFaces, spec: spec, daylightFactor: 1.0);

    _appendPitchWallAndDugoutSolids(
      nightFaces,
      spec: spec,
      daylightFactor: 0.0,
    );
    _appendPitchWallAndDugoutSolids(dayFaces, spec: spec, daylightFactor: 1.0);

    _appendOvalBowlAndFacade(
      nightFaces,
      standMap: standMap,
      selectedStandId: selectedStandId,
      showPins: showPins,
      spec: spec,
      daylightFactor: 0.0,
    );
    _appendOvalBowlAndFacade(
      dayFaces,
      standMap: standMap,
      selectedStandId: selectedStandId,
      showPins: showPins,
      spec: spec,
      daylightFactor: 1.0,
    );

    _appendGiantScoreboards(nightFaces, spec: spec, daylightFactor: 0.0);
    _appendGiantScoreboards(dayFaces, spec: spec, daylightFactor: 1.0);
    recordRange(sStruct, nightFaces.length, _FaceRole.structure);

    final sField = nightFaces.length;
    _appendFieldSurfaceSolids(nightFaces, spec: spec, daylightFactor: 0.0);
    _appendFieldSurfaceSolids(dayFaces, spec: spec, daylightFactor: 1.0);
    recordRange(sField, nightFaces.length, _FaceRole.fieldDeck);

    final sLed = nightFaces.length;
    _appendExteriorLedRibbons(nightFaces, spec: spec);
    _appendExteriorLedRibbons(dayFaces, spec: spec);
    recordRange(sLed, nightFaces.length, _FaceRole.ledRibbon);

    final sRoofPods = nightFaces.length;
    _appendRoofFloodlightPods(nightFaces, spec: spec, daylightFactor: 0.0);
    _appendRoofFloodlightPods(dayFaces, spec: spec, daylightFactor: 1.0);
    recordRange(sRoofPods, nightFaces.length, _FaceRole.roofUnderPod);

    final sRoof = nightFaces.length;
    _appendRoofRingSolids(
      nightFaces,
      standMap,
      spec: spec,
      daylightFactor: 0.0,
    );
    _appendRoofRingSolids(dayFaces, standMap, spec: spec, daylightFactor: 1.0);
    recordRange(sRoof, nightFaces.length, _FaceRole.roof);

    final baked = <_BakedFace>[];
    for (int i = 0; i < nightFaces.length; i++) {
      final nf = nightFaces[i];
      final df = dayFaces[i];
      baked.add(
        _BakedFace(
          vertices: nf.vertices,
          centroid: nf.centroid,
          nightColor: nf.color,
          dayColor: df.color,
          nightStroke: nf.strokeColor,
          dayStroke: df.strokeColor,
          strokeWidth: nf.strokeWidth,
          role: roles[i],
        ),
      );
    }

    _faces = baked;
    return _faces;
  }

  /// Evaluates a smooth rounded stadium-oval contour point around the origin.
  static Vec3 _ovalPt(
    int segIdx,
    double rx,
    double rz, {
    double y = 0.0,
    double squareness = 0.56,
  }) {
    final idx = ((segIdx % _ringSegments) + _ringSegments) % _ringSegments;
    final a = _ringStartAngle + idx * (math.pi * 2 / _ringSegments);
    final c = math.cos(a);
    final s = math.sin(a);
    final x = (c >= 0 ? 1.0 : -1.0) * math.pow(c.abs(), squareness) * rx;
    final z = (s >= 0 ? 1.0 : -1.0) * math.pow(s.abs(), squareness) * rz;
    return Vec3(x, y, z);
  }

  static StandSide _standSideForSegment(int segIdx) {
    final idx = ((segIdx % _ringSegments) + _ringSegments) % _ringSegments;
    if (idx < 6) return StandSide.east;
    if (idx < 12) return StandSide.south;
    if (idx < 18) return StandSide.west;
    return StandSide.north;
  }

  static Vec3 _faceNormal(List<Vec3> verts) {
    if (verts.length < 3) return const Vec3(0, 1, 0);
    return (verts[1] - verts[0]).cross(verts[2] - verts[0]).normalized;
  }

  static void _addShadedQuad(
    List<SolidFace3D> faces,
    List<Vec3> verts,
    Color baseColor, {
    Color? strokeColor,
    double strokeWidth = 0.5,
    double ambient = 0.44,
  }) {
    final n = _faceNormal(verts);
    faces.add(
      SolidFace3D(
        vertices: verts,
        color: shadeFaceColor(
          baseColor,
          n,
          lightDir: _sunDir,
          ambient: ambient,
        ),
        strokeColor: strokeColor,
        strokeWidth: strokeWidth,
      ),
    );
  }

  static void _appendCityBlocksAndTrees(
    List<SolidFace3D> faces, {
    required StadiumArchitectureSpec spec,
    required double daylightFactor,
  }) {
    final podiumTop = Color.lerp(
      const Color(0xFF182847),
      spec.stadiumId == 'gbla'
          ? const Color(0xFFD5E2D4)
          : const Color(0xFFE2D9C8),
      daylightFactor,
    )!;
    final podiumSide = Color.lerp(
      const Color(0xFF0F1B33),
      const Color(0xFFCBBFA9),
      daylightFactor,
    )!;
    final towerTop = Color.lerp(
      const Color(0xFF1E3256),
      const Color(0xFFD6CEC0),
      daylightFactor,
    )!;
    final towerSide = Color.lerp(
      const Color(0xFF12213C),
      const Color(0xFFBEB5A3),
      daylightFactor,
    )!;
    final accentCrown = Color.lerp(
      spec.plazaNightGlowColor,
      const Color(0xFF64748B),
      daylightFactor,
    )!;
    final strokeCol = Color.lerp(
      spec.exteriorLedBands.last.withValues(alpha: 0.18),
      Colors.white.withValues(alpha: 0.30),
      daylightFactor,
    );

    const blocks = [
      (x0: -200.0, x1: -158.0, z0: -125.0, z1: -72.0, h: 14.0, tiered: true),
      (x0: -202.0, x1: -158.0, z0: -52.0, z1: 18.0, h: 20.0, tiered: true),
      (x0: -198.0, x1: -158.0, z0: 36.0, z1: 92.0, h: 11.0, tiered: false),
      (x0: 158.0, x1: 204.0, z0: -128.0, z1: -64.0, h: 18.0, tiered: true),
      (x0: 158.0, x1: 208.0, z0: -38.0, z1: 34.0, h: 13.0, tiered: true),
      (x0: 158.0, x1: 198.0, z0: 54.0, z1: 118.0, h: 16.0, tiered: false),
      (x0: -112.0, x1: -48.0, z0: -214.0, z1: -168.0, h: 12.0, tiered: true),
      (x0: -18.0, x1: 58.0, z0: -218.0, z1: -166.0, h: 22.0, tiered: true),
      (x0: 76.0, x1: 128.0, z0: -206.0, z1: -168.0, h: 13.0, tiered: false),
      (x0: -110.0, x1: -55.0, z0: 164.0, z1: 202.0, h: 10.0, tiered: false),
      (x0: 52.0, x1: 112.0, z0: 164.0, z1: 204.0, h: 14.0, tiered: true),
    ];

    for (int idx = 0; idx < blocks.length; idx++) {
      // Gedebage (GBLA) surrounds stay low-rise & green without heavy outer skyscrapers.
      if (spec.skyscraperScale < 0.6 && idx.isEven) continue;
      final b = blocks[idx];
      final scaledH = b.h * spec.skyscraperScale;
      final bool isTiered = b.tiered && spec.skyscraperScale > 0.65;
      final podiumH = isTiered ? scaledH * 0.42 : scaledH;
      appendSolidBox(
        faces,
        minX: b.x0,
        maxX: b.x1,
        minY: -4.2,
        maxY: -4.2 + podiumH,
        minZ: b.z0,
        maxZ: b.z1,
        topColor: podiumTop,
        sideColor: podiumSide,
        topStroke: strokeCol,
        includeBottom: false,
        lightDir: _sunDir,
      );

      if (isTiered) {
        final ix = (b.x1 - b.x0) * 0.16;
        final iz = (b.z1 - b.z0) * 0.16;
        final topY = -4.2 + scaledH;
        appendSolidBox(
          faces,
          minX: b.x0 + ix,
          maxX: b.x1 - ix,
          minY: -4.2 + podiumH,
          maxY: topY,
          minZ: b.z0 + iz,
          maxZ: b.z1 - iz,
          topColor: towerTop,
          sideColor: towerSide,
          topStroke: accentCrown.withValues(alpha: 0.45),
          includeBottom: false,
          lightDir: _sunDir,
        );
        // Compact rooftop penthouse trim
        appendSolidBox(
          faces,
          minX: b.x0 + ix * 1.9,
          maxX: b.x1 - ix * 1.9,
          minY: topY,
          maxY: topY + 1.8,
          minZ: b.z0 + iz * 1.9,
          maxZ: b.z1 - iz * 1.9,
          topColor: accentCrown,
          sideColor: towerSide,
          includeBottom: false,
          lightDir: _sunDir,
        );
      }
    }

    // 3D Sculpted Park Trees lining the sports complex promenade
    final trunkCol = Color.lerp(
      const Color(0xFF1E293B),
      const Color(0xFF78350F),
      daylightFactor,
    )!;
    final canopyMain = Color.lerp(
      const Color(0xFF0F4C3A),
      const Color(0xFF15803D),
      daylightFactor,
    )!;
    final canopyAlt = Color.lerp(
      const Color(0xFF14532D),
      const Color(0xFF22C55E),
      daylightFactor,
    )!;

    // Generate trees evenly on the green park promenade between podium and ring road,
    // skipping the 4 main pedestrian gate avenues.
    const double treeRx = 88.0;
    const double treeRz = 104.5;
    int treeIdx = 0;
    for (int seg = 0; seg < _ringSegments; seg++) {
      if (seg % 6 == 0) continue; // Keep North/South/East/West avenues open
      // Gedebage GBLA has lush full-ring parkland; urban stadiums leave breathing gaps.
      if (spec.precinctGreeneryScale < 1.2 && seg % 6 == 3) continue;
      final angle =
          _ringStartAngle + (seg + 0.5) * (math.pi * 2 / _ringSegments);
      final c = math.cos(angle);
      final s = math.sin(angle);
      final tx =
          (c >= 0 ? 1.0 : -1.0) *
          math.pow(c.abs(), spec.facadeSquareness) *
          treeRx;
      final tz =
          (s >= 0 ? 1.0 : -1.0) *
          math.pow(s.abs(), spec.facadeSquareness) *
          treeRz;
      final scale =
          (0.95 + (treeIdx % 3) * 0.12) *
          (spec.precinctGreeneryScale > 1.1 ? 1.12 : 1.0);
      final r = 3.2 * scale;
      appendSolidBox(
        faces,
        minX: tx - 0.55,
        maxX: tx + 0.55,
        minY: -4.2,
        maxY: -1.8,
        minZ: tz - 0.55,
        maxZ: tz + 0.55,
        topColor: trunkCol,
        sideColor: trunkCol,
        includeBottom: false,
        lightDir: _sunDir,
      );
      appendSolidPrism(
        faces,
        bottom: [
          Vec3(tx - r, -1.8, tz),
          Vec3(tx, -1.8, tz + r),
          Vec3(tx + r, -1.8, tz),
          Vec3(tx, -1.8, tz - r),
        ],
        top: [
          Vec3(tx - r * 0.42, 2.2 * scale - 1.2, tz),
          Vec3(tx, 2.2 * scale - 1.2, tz + r * 0.42),
          Vec3(tx + r * 0.42, 2.2 * scale - 1.2, tz),
          Vec3(tx, 2.2 * scale - 1.2, tz - r * 0.42),
        ],
        topColor: treeIdx.isEven ? canopyAlt : canopyMain,
        sideColor: canopyMain,
        includeBottom: false,
        lightDir: _sunDir,
      );
      treeIdx++;
    }
  }

  static void _appendOvalPodiumAndStairs(
    List<SolidFace3D> faces, {
    required StadiumArchitectureSpec spec,
    required double daylightFactor,
  }) {
    final podiumDeck = Color.lerp(
      const Color(0xFF141E33),
      const Color(0xFFD6DBE2),
      daylightFactor * 0.85,
    )!;
    final podiumWall = Color.lerp(
      const Color(0xFF0D1526),
      const Color(0xFF94A3B8),
      daylightFactor * 0.78,
    )!;
    final stairColor = Color.lerp(
      spec.stadiumId == 'gbla'
          ? const Color(0xFF1E3A8A)
          : const Color(0xFF1E293B),
      const Color(0xFFE2E8F0),
      daylightFactor * 0.8,
    )!;

    const double baseRInX = 72.5;
    const double baseRInZ = 88.5;
    const double podOutX = 79.5;
    const double podOutZ = 95.5;
    final double sq = spec.facadeSquareness;

    for (int i = 0; i < _ringSegments; i++) {
      final n = (i + 1) % _ringSegments;
      final inA = _ovalPt(i, baseRInX, baseRInZ, y: -1.4, squareness: sq);
      final inB = _ovalPt(n, baseRInX, baseRInZ, y: -1.4, squareness: sq);
      final outA = _ovalPt(i, podOutX, podOutZ, y: -1.4, squareness: sq);
      final outB = _ovalPt(n, podOutX, podOutZ, y: -1.4, squareness: sq);

      final botA = Vec3(outA.x, -4.2, outA.z);
      final botB = Vec3(outB.x, -4.2, outB.z);

      _addShadedQuad(
        faces,
        [inA, inB, outB, outA],
        podiumDeck,
        strokeColor: Colors.white.withValues(alpha: 0.08),
        strokeWidth: 0.5,
      );
      _addShadedQuad(
        faces,
        [botA, botB, outB, outA],
        podiumWall,
        strokeColor: spec.exteriorLedBands.last.withValues(alpha: 0.16),
        strokeWidth: 0.6,
      );
    }

    // 4 Entrance Approaches: Monumental sloped Pedestrian Ramps for JIS,
    // Grand Stepped Staircases for GBK and GBLA.
    if (spec.stadiumId == 'jis') {
      for (final sx in [-1.0, 1.0]) {
        final x0 = sx * 79.2;
        final x1 = sx * 90.0;
        appendSolidPrism(
          faces,
          bottom: [
            Vec3(math.min(x0, x1), -4.2, -16.0),
            Vec3(math.max(x0, x1), -4.2, -16.0),
            Vec3(math.max(x0, x1), -4.2, 16.0),
            Vec3(math.min(x0, x1), -4.2, 16.0),
          ],
          top: [
            Vec3(x0, -1.4, -14.0),
            Vec3(x1, -4.0, -14.0),
            Vec3(x1, -4.0, 14.0),
            Vec3(x0, -1.4, 14.0),
          ],
          topColor: stairColor,
          sideColor: podiumWall,
          topStroke: spec.mezzanineAccentColor.withValues(alpha: 0.45),
          includeBottom: false,
          lightDir: _sunDir,
        );
      }
      for (final sz in [-1.0, 1.0]) {
        final z0 = sz * 95.2;
        final z1 = sz * 106.0;
        appendSolidPrism(
          faces,
          bottom: [
            Vec3(-16.0, -4.2, math.min(z0, z1)),
            Vec3(16.0, -4.2, math.min(z0, z1)),
            Vec3(16.0, -4.2, math.max(z0, z1)),
            Vec3(-16.0, -4.2, math.max(z0, z1)),
          ],
          top: [
            Vec3(-14.0, -1.4, z0),
            Vec3(14.0, -1.4, z0),
            Vec3(14.0, -4.0, z1),
            Vec3(-14.0, -4.0, z1),
          ],
          topColor: stairColor,
          sideColor: podiumWall,
          topStroke: spec.mezzanineAccentColor.withValues(alpha: 0.45),
          includeBottom: false,
          lightDir: _sunDir,
        );
      }
      return;
    }

    for (int step = 0; step < 3; step++) {
      final yBot = -4.2;
      final yTop = -4.2 + (step + 1) * 0.92;
      final outOffset = (2 - step) * 2.4;

      // West & East grand stairs
      for (final sx in [-1.0, 1.0]) {
        final xIn = sx * 79.2;
        final xOut = sx * (82.0 + outOffset);
        appendSolidBox(
          faces,
          minX: math.min(xIn, xOut),
          maxX: math.max(xIn, xOut),
          minY: yBot,
          maxY: yTop,
          minZ: -14.0 - outOffset * 0.6,
          maxZ: 14.0 + outOffset * 0.6,
          topColor: stairColor,
          sideColor: podiumWall,
          topStroke: Colors.white.withValues(alpha: 0.14),
          includeBottom: false,
          lightDir: _sunDir,
        );
      }

      // North & South grand stairs
      for (final sz in [-1.0, 1.0]) {
        final zIn = sz * 95.2;
        final zOut = sz * (98.0 + outOffset);
        appendSolidBox(
          faces,
          minX: -14.0 - outOffset * 0.6,
          maxX: 14.0 + outOffset * 0.6,
          minY: yBot,
          maxY: yTop,
          minZ: math.min(zIn, zOut),
          maxZ: math.max(zIn, zOut),
          topColor: stairColor,
          sideColor: podiumWall,
          topStroke: Colors.white.withValues(alpha: 0.14),
          includeBottom: false,
          lightDir: _sunDir,
        );
      }
    }
  }

  /// Maps segment index `0..24` seamlessly along the perimeter of the FIFA pitch
  /// rectangle `[-29.5..29.5] x [-45.5..45.5]` starting from East-North (-45 deg).
  static Vec3 _pitchBoundaryPt(int segIdx, double y) {
    final idx = ((segIdx % _ringSegments) + _ringSegments) % _ringSegments;
    const double hx = 29.5;
    const double hz = 45.5;
    if (idx < 6) {
      final t = idx / 6.0;
      return Vec3(hx, y, -hz + hz * 2 * t);
    } else if (idx < 12) {
      final t = (idx - 6) / 6.0;
      return Vec3(hx - hx * 2 * t, y, hz);
    } else if (idx < 18) {
      final t = (idx - 12) / 6.0;
      return Vec3(-hx, y, hz - hz * 2 * t);
    } else {
      final t = (idx - 18) / 6.0;
      return Vec3(-hx + hx * 2 * t, y, -hz);
    }
  }

  /// Flat field deck faces (non-overlapping apron ring, stadium-authentic track
  /// or close football-only turf perimeter, and mowed turf tiles).
  static void _appendFieldSurfaceSolids(
    List<SolidFace3D> faces, {
    required StadiumArchitectureSpec spec,
    required double daylightFactor,
  }) {
    final apronColor = Color.lerp(
      const Color(0xFF0E3F29),
      const Color(0xFF15803D),
      daylightFactor * 0.72,
    )!;
    final trackColor = Color.lerp(
      spec.trackNightColor,
      spec.trackDayColor,
      daylightFactor * 0.75,
    )!;
    final trackRimColor = Color.lerp(
      spec.trackRimNightColor,
      spec.trackRimDayColor,
      daylightFactor * 0.72,
    )!;

    // 1. Non-overlapping green infield apron ring + 2. Track (or close green apron for JIS)
    final double apronOutX = spec.hasRunningTrack ? 39.8 : 35.8;
    final double apronOutZ = spec.hasRunningTrack ? 59.2 : 53.6;
    final double apronSq = spec.ovalSquareness;

    for (int i = 0; i < _ringSegments; i++) {
      final n = (i + 1) % _ringSegments;
      final pInA = _pitchBoundaryPt(i, 1.46);
      final pInB = _pitchBoundaryPt(n, 1.46);
      final tInA = _ovalPt(
        i,
        apronOutX,
        apronOutZ,
        y: 1.46,
        squareness: apronSq,
      );
      final tInB = _ovalPt(
        n,
        apronOutX,
        apronOutZ,
        y: 1.46,
        squareness: apronSq,
      );

      faces.add(
        SolidFace3D(
          vertices: [pInA, pInB, tInB, tInA],
          color: apronColor,
          strokeColor: apronColor,
          strokeWidth: 0.45,
        ),
      );

      if (spec.hasRunningTrack) {
        final tOutA = _ovalPt(
          i,
          45.4,
          65.2,
          y: 1.45,
          squareness: spec.ovalSquareness,
        );
        final tOutB = _ovalPt(
          n,
          45.4,
          65.2,
          y: 1.45,
          squareness: spec.ovalSquareness,
        );
        faces.add(
          SolidFace3D(
            vertices: [tInA, tInB, tOutB, tOutA],
            color: i.isEven ? trackColor : trackRimColor,
            strokeColor: Colors.white.withValues(alpha: 0.14),
            strokeWidth: 0.4,
          ),
        );
      }
    }

    // 3. 14 Mowed Grass Pitch Stripes split into West/East halves for crisp local depth sort
    const stripeCount = 14;
    final c1 = Color.lerp(
      const Color(0xFF13623B),
      const Color(0xFF16A34A),
      daylightFactor * 0.70,
    )!;
    final c2 = Color.lerp(
      const Color(0xFF197A4A),
      const Color(0xFF22C55E),
      daylightFactor * 0.70,
    )!;
    for (int i = 0; i < stripeCount; i++) {
      final z0 = -45.5 + (91.0 / stripeCount) * i;
      final z1 = -45.5 + (91.0 / stripeCount) * (i + 1);
      final tileCol = i.isEven ? c1 : c2;
      for (final xSpan in const [(-29.5, 0.0), (0.0, 29.5)]) {
        faces.add(
          SolidFace3D(
            vertices: [
              Vec3(xSpan.$1, 1.48, z0),
              Vec3(xSpan.$2, 1.48, z0),
              Vec3(xSpan.$2, 1.48, z1),
              Vec3(xSpan.$1, 1.48, z1),
            ],
            color: tileCol,
            strokeColor: tileCol,
            strokeWidth: 0.4,
          ),
        );
      }
    }
  }

  static void _appendPitchWallAndDugoutSolids(
    List<SolidFace3D> faces, {
    required StadiumArchitectureSpec spec,
    required double daylightFactor,
  }) {
    final wallRetaining = Color.lerp(
      const Color(0xFF1E293B),
      const Color(0xFF94A3B8),
      daylightFactor * 0.7,
    )!;

    final adColors = [
      spec.mezzanineAccentColor,
      spec.exteriorLedBands[1],
      const Color(0xFF0EA5E9),
      const Color(0xFFF59E0B),
    ];

    final double wallRx = spec.hasRunningTrack ? 45.4 : 35.8;
    final double wallRz = spec.hasRunningTrack ? 65.2 : 53.6;
    final double deckRx = spec.hasRunningTrack ? 46.8 : 37.6;
    final double deckRz = spec.hasRunningTrack ? 66.8 : 55.6;
    final double wallSq = spec.ovalSquareness;

    for (int i = 0; i < _ringSegments; i++) {
      final n = (i + 1) % _ringSegments;
      final tOutA = _ovalPt(i, wallRx, wallRz, y: 1.45, squareness: wallSq);
      final tOutB = _ovalPt(n, wallRx, wallRz, y: 1.45, squareness: wallSq);
      final wallTopA = Vec3(tOutA.x, 2.75, tOutA.z);
      final wallTopB = Vec3(tOutB.x, 2.75, tOutB.z);
      final deckEdgeA = _ovalPt(
        i,
        deckRx,
        deckRz,
        y: 2.75,
        squareness: spec.ovalSquareness,
      );
      final deckEdgeB = _ovalPt(
        n,
        deckRx,
        deckRz,
        y: 2.75,
        squareness: spec.ovalSquareness,
      );

      _addShadedQuad(
        faces,
        [tOutA, tOutB, wallTopB, wallTopA],
        adColors[i % adColors.length].withValues(
          alpha: daylightFactor > 0.5 ? 0.92 : 0.85,
        ),
        strokeColor: Colors.white.withValues(alpha: 0.18),
        strokeWidth: 0.45,
        ambient: 0.62,
      );
      _addShadedQuad(faces, [
        wallTopA,
        wallTopB,
        deckEdgeB,
        deckEdgeA,
      ], wallRetaining);
    }

    // Twin Player Dugouts / Substitution Benches along West Touchline
    final double dugoutMinX = spec.hasRunningTrack ? -34.2 : -33.0;
    final double dugoutMaxX = spec.hasRunningTrack ? -31.8 : -30.8;
    for (final zMid in [-16.0, 16.0]) {
      appendSolidBox(
        faces,
        minX: dugoutMinX,
        maxX: dugoutMaxX,
        minY: 1.48,
        maxY: 3.1,
        minZ: zMid - 4.4,
        maxZ: zMid + 4.4,
        topColor: spec.mezzanineAccentColor,
        sideColor: const Color(0xFF1E293B),
        topStroke: Colors.white.withValues(alpha: 0.45),
        includeBottom: false,
        lightDir: _sunDir,
      );
    }
  }

  static void _appendOvalBowlAndFacade(
    List<SolidFace3D> faces, {
    required Map<StandSide, StadiumStand> standMap,
    required String selectedStandId,
    required bool showPins,
    required StadiumArchitectureSpec spec,
    required double daylightFactor,
  }) {
    final concreteColor = Color.lerp(
      const Color(0xFF172033),
      const Color(0xFF64748B),
      daylightFactor * 0.55,
    )!;
    final facadePanelA = Color.lerp(
      spec.facadeNightA,
      spec.facadeDayA,
      daylightFactor * 0.72,
    )!;
    final facadePanelB = Color.lerp(
      spec.facadeNightB,
      spec.facadeDayB,
      daylightFactor * 0.72,
    )!;
    final finCol = Color.lerp(
      spec.finNightColor,
      spec.finDayColor,
      daylightFactor * 0.80,
    )!;
    final skyboxGlass = Color.lerp(
      spec.mezzanineAccentColor.withValues(alpha: 0.72),
      const Color(0xFF38BDF8).withValues(alpha: 0.82),
      daylightFactor,
    )!;

    final double rxIn = spec.hasRunningTrack ? 46.8 : 37.6;
    final double rzIn = spec.hasRunningTrack ? 66.8 : 55.6;
    const double rxOut = 73.5;
    const double rzOut = 89.5;
    final double rimHeight = spec.threeTierBowl ? 29.2 : 27.6;

    for (int i = 0; i < _ringSegments; i++) {
      final n = (i + 1) % _ringSegments;
      final stand = standMap[_standSideForSegment(i)]!;
      final accent = stand.accentColor;
      final bool isHighlighted = stand.id == selectedStandId && showPins;
      final bool isDay = daylightFactor > 0.5;

      Color seatToneForStep(int stepIdx) {
        if (isHighlighted) {
          return Color.lerp(accent, Colors.white, stepIdx * 0.08)!;
        }
        return spec.seatMosaicColor(
          segmentIndex: i,
          stepIndex: stepIdx,
          isDaylight: isDay,
        );
      }

      final bandColor = isHighlighted
          ? Colors.white
          : spec.mezzanineAccentColor;

      Vec3 ringPt(int idx, double f, double y) {
        final rx = rxIn + (rxOut - rxIn) * f;
        final rz = rzIn + (rzOut - rzIn) * f;
        final sq =
            spec.ovalSquareness +
            (spec.facadeSquareness - spec.ovalSquareness) * f;
        return _ovalPt(idx, rx, rz, y: y, squareness: sq);
      }

      if (spec.threeTierBowl) {
        // JIS Real-World 3-Tier Parabolic Bowl (Lower, Middle, Upper + Twin Concourses)
        const lowerSteps = 3;
        for (int s = 0; s < lowerSteps; s++) {
          final f0 = 0.34 * (s / lowerSteps);
          final f1 = 0.34 * ((s + 1) / lowerSteps);
          final yBot = s == 0 ? 2.75 : 2.75 + 8.0 * (s / lowerSteps);
          final yTop = 2.75 + 8.0 * ((s + 1) / lowerSteps);
          _addShadedQuad(faces, [
            ringPt(i, f0, yBot),
            ringPt(n, f0, yBot),
            ringPt(n, f0, yTop),
            ringPt(i, f0, yTop),
          ], concreteColor);
          _addShadedQuad(
            faces,
            [
              ringPt(i, f0, yTop),
              ringPt(n, f0, yTop),
              ringPt(n, f1, yTop),
              ringPt(i, f1, yTop),
            ],
            seatToneForStep(s),
            strokeColor: Colors.white.withValues(
              alpha: isHighlighted ? 0.45 : 0.14,
            ),
            strokeWidth: isHighlighted ? 0.8 : 0.45,
          );
        }

        // First Skybox Mezzanine Ring
        _addShadedQuad(
          faces,
          [
            ringPt(i, 0.34, 10.75),
            ringPt(n, 0.34, 10.75),
            ringPt(n, 0.34, 12.25),
            ringPt(i, 0.34, 12.25),
          ],
          (i % 6 == 2 || i % 6 == 3) ? const Color(0xFF020617) : skyboxGlass,
          strokeColor: bandColor.withValues(alpha: 0.75),
        );
        _addShadedQuad(faces, [
          ringPt(i, 0.34, 12.25),
          ringPt(n, 0.34, 12.25),
          ringPt(n, 0.40, 12.75),
          ringPt(i, 0.40, 12.75),
        ], bandColor);

        // Middle Tier Bowl (steep Tier 2)
        for (int s = 0; s < 2; s++) {
          final f0 = 0.40 + 0.28 * (s / 2);
          final f1 = 0.40 + 0.28 * ((s + 1) / 2);
          final yBot = 12.75 + 7.2 * (s / 2);
          final yTop = 12.75 + 7.2 * ((s + 1) / 2);
          _addShadedQuad(faces, [
            ringPt(i, f0, yBot),
            ringPt(n, f0, yBot),
            ringPt(n, f0, yTop),
            ringPt(i, f0, yTop),
          ], concreteColor);
          _addShadedQuad(
            faces,
            [
              ringPt(i, f0, yTop),
              ringPt(n, f0, yTop),
              ringPt(n, f1, yTop),
              ringPt(i, f1, yTop),
            ],
            seatToneForStep(s + 1),
            strokeColor: Colors.white.withValues(
              alpha: isHighlighted ? 0.45 : 0.14,
            ),
            strokeWidth: isHighlighted ? 0.8 : 0.45,
          );
        }

        // Second Executive Concourse + LED Ribbon Ring
        _addShadedQuad(faces, [
          ringPt(i, 0.68, 19.95),
          ringPt(n, 0.68, 19.95),
          ringPt(n, 0.68, 21.15),
          ringPt(i, 0.68, 21.15),
        ], bandColor.withValues(alpha: 0.85));

        // Upper Tier 3 Parabolic Bowl
        for (int s = 0; s < 2; s++) {
          final f0 = 0.68 + 0.28 * (s / 2);
          final f1 = 0.68 + 0.28 * ((s + 1) / 2);
          final yBot = 21.15 + 6.6 * (s / 2);
          final yTop = 21.15 + 6.6 * ((s + 1) / 2);
          _addShadedQuad(faces, [
            ringPt(i, f0, yBot),
            ringPt(n, f0, yBot),
            ringPt(n, f0, yTop),
            ringPt(i, f0, yTop),
          ], concreteColor);
          _addShadedQuad(
            faces,
            [
              ringPt(i, f0, yTop),
              ringPt(n, f0, yTop),
              ringPt(n, f1, yTop),
              ringPt(i, f1, yTop),
            ],
            seatToneForStep(s + 2),
            strokeColor: Colors.white.withValues(
              alpha: isHighlighted ? 0.45 : 0.14,
            ),
            strokeWidth: isHighlighted ? 0.8 : 0.45,
          );
        }
      } else {
        // GBK & GBLA Classic 2-Tier Bowl + VVIP Skybox Ring
        const int lowerSteps = 3;
        for (int s = 0; s < lowerSteps; s++) {
          final f0 = 0.0 + 0.45 * (s / lowerSteps);
          final f1 = 0.0 + 0.45 * ((s + 1) / lowerSteps);
          final yBot = s == 0 ? 2.75 : 2.75 + 9.8 * (s / lowerSteps);
          final yTop = 2.75 + 9.8 * ((s + 1) / lowerSteps);

          _addShadedQuad(faces, [
            ringPt(i, f0, yBot),
            ringPt(n, f0, yBot),
            ringPt(n, f0, yTop),
            ringPt(i, f0, yTop),
          ], concreteColor);
          _addShadedQuad(
            faces,
            [
              ringPt(i, f0, yTop),
              ringPt(n, f0, yTop),
              ringPt(n, f1, yTop),
              ringPt(i, f1, yTop),
            ],
            seatToneForStep(s),
            strokeColor: Colors.white.withValues(
              alpha: isHighlighted ? 0.45 : 0.14,
            ),
            strokeWidth: isHighlighted ? 0.8 : 0.45,
          );
        }

        final mzA0Bot = ringPt(i, 0.45, 12.55);
        final mzB0Bot = ringPt(n, 0.45, 12.55);
        final mzA0Top = ringPt(i, 0.45, 14.35);
        final mzB0Top = ringPt(n, 0.45, 14.35);
        final mzA1Top = ringPt(i, 0.52, 15.10);
        final mzB1Top = ringPt(n, 0.52, 15.10);

        final bool isVomitoryBay = i % 6 == 2 || i % 6 == 3;
        _addShadedQuad(
          faces,
          [mzA0Bot, mzB0Bot, mzB0Top, mzA0Top],
          isVomitoryBay ? const Color(0xFF020617) : skyboxGlass,
          strokeColor: bandColor.withValues(alpha: 0.75),
          strokeWidth: 0.7,
          ambient: isVomitoryBay ? 0.25 : 0.65,
        );
        _addShadedQuad(
          faces,
          [mzA0Top, mzB0Top, mzB1Top, mzA1Top],
          bandColor,
          strokeColor: Colors.white.withValues(alpha: 0.22),
        );

        const int upperSteps = 3;
        for (int s = 0; s < upperSteps; s++) {
          final f0 = 0.52 + 0.44 * (s / upperSteps);
          final f1 = 0.52 + 0.44 * ((s + 1) / upperSteps);
          final yBot = 15.10 + 11.4 * (s / upperSteps);
          final yTop = 15.10 + 11.4 * ((s + 1) / upperSteps);

          _addShadedQuad(faces, [
            ringPt(i, f0, yBot),
            ringPt(n, f0, yBot),
            ringPt(n, f0, yTop),
            ringPt(i, f0, yTop),
          ], concreteColor);
          _addShadedQuad(
            faces,
            [
              ringPt(i, f0, yTop),
              ringPt(n, f0, yTop),
              ringPt(n, f1, yTop),
              ringPt(i, f1, yTop),
            ],
            seatToneForStep(s + 1),
            strokeColor: Colors.white.withValues(
              alpha: isHighlighted ? 0.45 : 0.14,
            ),
            strokeWidth: isHighlighted ? 0.8 : 0.45,
          );
        }
      }

      // Upper parapet ring walk + outer sculptural stadium drum wall
      final double innerParapetY = spec.threeTierBowl ? 27.75 : 26.5;
      final rimInA = ringPt(i, 0.96, innerParapetY);
      final rimInB = ringPt(n, 0.96, innerParapetY);
      final rimWallTopA = ringPt(i, 0.96, rimHeight);
      final rimWallTopB = ringPt(n, 0.96, rimHeight);
      final extTopA = ringPt(i, 1.0, rimHeight);
      final extTopB = ringPt(n, 1.0, rimHeight);
      final extBotA = ringPt(i, 1.0, -1.4);
      final extBotB = ringPt(n, 1.0, -1.4);

      _addShadedQuad(faces, [
        rimInA,
        rimInB,
        rimWallTopB,
        rimWallTopA,
      ], concreteColor);
      _addShadedQuad(
        faces,
        [rimWallTopA, rimWallTopB, extTopB, extTopA],
        facadePanelA,
        strokeColor: Colors.white.withValues(alpha: 0.14),
      );
      _addShadedQuad(
        faces,
        [extBotA, extBotB, extTopB, extTopA],
        i % 2 == 0 ? facadePanelA : facadePanelB,
        strokeColor: spec.betawiGigiBalangFacade
            ? spec.mezzanineAccentColor.withValues(alpha: 0.25)
            : Colors.white.withValues(alpha: 0.10),
        strokeWidth: spec.betawiGigiBalangFacade ? 0.75 : 0.5,
      );

      // Exterior Architectural Signature Fins / Gigi Balang Betawi Crown
      final aAngle = _ringStartAngle + i * (math.pi * 2 / _ringSegments);
      final finTan = Vec3(-math.sin(aAngle), 0, math.cos(aAngle));
      final pBaseMid = ringPt(i, 0.99, -1.4);
      final double outFlareBot = spec.betawiGigiBalangFacade ? 1.8 : 2.8;
      final double outFlareTop = spec.betawiGigiBalangFacade ? 3.2 : 4.4;
      final pOuterBot = _ovalPt(
        i,
        rxOut + outFlareBot,
        rzOut + outFlareBot,
        y: -1.4,
        squareness: spec.facadeSquareness,
      );
      final pTopIn = ringPt(i, 0.99, rimHeight - 0.6);
      final double crownPeak = spec.betawiGigiBalangFacade && i.isEven
          ? rimHeight + 2.2
          : rimHeight - 0.1;
      final pTopOut = _ovalPt(
        i,
        rxOut + outFlareTop,
        rzOut + outFlareTop,
        y: crownPeak,
        squareness: spec.facadeSquareness,
      );

      final wHalf = finTan * (spec.betawiGigiBalangFacade ? 1.65 : 1.15);
      appendSolidPrism(
        faces,
        bottom: [
          pBaseMid - wHalf,
          pBaseMid + wHalf,
          pOuterBot + wHalf,
          pOuterBot - wHalf,
        ],
        top: [
          pTopIn - wHalf * 0.85,
          pTopIn + wHalf * 0.85,
          pTopOut + wHalf * 0.85,
          pTopOut - wHalf * 0.85,
        ],
        topColor: spec.betawiGigiBalangFacade && i.isEven
            ? spec.mezzanineAccentColor
            : finCol,
        sideColor: facadePanelA,
        topStroke: Colors.white.withValues(alpha: 0.22),
        includeBottom: false,
        lightDir: _sunDir,
      );
    }
  }

  static void _appendGiantScoreboards(
    List<SolidFace3D> faces, {
    required StadiumArchitectureSpec spec,
    required double daylightFactor,
  }) {
    final screenCol = Color.lerp(
      spec.exteriorLedBands.last,
      const Color(0xFF0284C7),
      daylightFactor * 0.5,
    )!;
    final double sbY = spec.threeTierBowl ? 22.8 : 20.6;
    for (final zSign in [-1.0, 1.0]) {
      final zF = zSign * (spec.hasRunningTrack ? 65.0 : 54.0);
      final zB = zSign * (spec.hasRunningTrack ? 66.8 : 55.8);
      for (final px in [-9.0, 9.0]) {
        appendSolidBox(
          faces,
          minX: px - 0.65,
          maxX: px + 0.65,
          minY: sbY + 3.8,
          maxY: sbY + 6.9,
          minZ: math.min(zF, zB),
          maxZ: math.max(zF, zB),
          topColor: const Color(0xFF475569),
          sideColor: const Color(0xFF334155),
          includeBottom: false,
          lightDir: _sunDir,
        );
      }
      appendSolidBox(
        faces,
        minX: -13.8,
        maxX: 13.8,
        minY: sbY,
        maxY: sbY + 4.4,
        minZ: math.min(zF, zB),
        maxZ: math.max(zF, zB),
        topColor: const Color(0xFF1E293B),
        sideColor: const Color(0xFF0F172A),
        topStroke: Colors.white.withValues(alpha: 0.32),
        includeBottom: true,
        lightDir: _sunDir,
      );
      final zScreen = zF - zSign * 0.14;
      faces.add(
        SolidFace3D(
          vertices: [
            Vec3(-12.8, sbY + 0.5, zScreen),
            Vec3(12.8, sbY + 0.5, zScreen),
            Vec3(12.8, sbY + 3.8, zScreen),
            Vec3(-12.8, sbY + 3.8, zScreen),
          ],
          color: screenCol,
          strokeColor: Colors.white.withValues(alpha: 0.45),
          strokeWidth: 0.6,
        ),
      );
    }
  }

  static void _appendExteriorLedRibbons(
    List<SolidFace3D> faces, {
    required StadiumArchitectureSpec spec,
  }) {
    void addOvalBand(double y0, double y1, Color color, double expand) {
      for (int i = 0; i < _ringSegments; i++) {
        final n = (i + 1) % _ringSegments;
        final a = _ovalPt(
          i,
          73.5 + expand,
          89.5 + expand,
          y: y0,
          squareness: spec.facadeSquareness,
        );
        final b = _ovalPt(
          n,
          73.5 + expand,
          89.5 + expand,
          y: y0,
          squareness: spec.facadeSquareness,
        );
        faces.add(
          SolidFace3D(
            vertices: [a, b, Vec3(b.x, y1, b.z), Vec3(a.x, y1, a.z)],
            color: color,
          ),
        );
      }
    }

    // Stadium Identity Exterior Bands: Merah-Putih (GBK), Oranye-Merah (JIS), Biru-Putih (GBLA)
    addOvalBand(7.4, 11.4, spec.exteriorLedBands[0], 0.7);
    addOvalBand(11.8, 16.2, spec.exteriorLedBands[1], 0.7);
    addOvalBand(
      spec.threeTierBowl ? 25.0 : 23.4,
      spec.threeTierBowl ? 26.4 : 24.8,
      spec.exteriorLedBands[2],
      0.75,
    );
  }

  static void _appendRoofRingSolids(
    List<SolidFace3D> faces,
    Map<StandSide, StadiumStand> standMap, {
    required StadiumArchitectureSpec spec,
    required double daylightFactor,
  }) {
    final roofPanelA = Color.lerp(
      spec.roofNightA,
      spec.roofDayA,
      daylightFactor * 0.78,
    )!;
    final roofPanelB = Color.lerp(
      spec.roofNightB,
      spec.roofDayB,
      daylightFactor * 0.78,
    )!;
    final ribColor = Color.lerp(
      const Color(0xFF64748B),
      const Color(0xFFCBD5E1),
      daylightFactor * 0.85,
    )!;
    final innerRingCol = Color.lerp(
      spec.stadiumId == 'gbla'
          ? const Color(0xFF60A5FA)
          : (spec.stadiumId == 'jis'
                ? const Color(0xFFFB923C)
                : const Color(0xFF93C5FD)),
      const Color(0xFFFFFFFF),
      daylightFactor,
    )!;
    final outerFasciaCol = Color.lerp(
      spec.stadiumId == 'gbla' ? const Color(0xFF1D4ED8) : ribColor,
      spec.stadiumId == 'gbla' ? const Color(0xFF2563EB) : ribColor,
      daylightFactor * 0.6,
    )!;

    final double inRx = spec.hasRunningTrack ? 42.2 : 36.2;
    final double inRz = spec.hasRunningTrack ? 60.2 : 53.6;
    final double midRx = spec.hasRunningTrack ? 59.5 : 56.5;
    final double midRz = spec.hasRunningTrack ? 76.0 : 73.0;
    final double baseY = spec.threeTierBowl ? 29.4 : 27.8;

    double saddleOffset(int idx) {
      if (!spec.saddleRoofEnds) return 0.0;
      final a = _ringStartAngle + idx * (math.pi * 2 / _ringSegments);
      // Higher arch along West/East main stands, graceful lower dip behind goals
      return 2.4 * math.cos(2 * a);
    }

    for (int i = 0; i < _ringSegments; i++) {
      final n = (i + 1) % _ringSegments;
      final accent = standMap[_standSideForSegment(i)]!.accentColor;

      final double ridgeA = spec.roofStyle == StadiumRoofStyle.temuGelangOval
          ? (i.isEven ? 1.15 : 0.0)
          : saddleOffset(i);
      final double ridgeB = spec.roofStyle == StadiumRoofStyle.temuGelangOval
          ? (n.isEven ? 1.15 : 0.0)
          : saddleOffset(n);

      final inA = _ovalPt(
        i,
        inRx,
        inRz,
        y: baseY + ridgeA * 0.4,
        squareness: spec.ovalSquareness,
      );
      final inB = _ovalPt(
        n,
        inRx,
        inRz,
        y: baseY + ridgeB * 0.4,
        squareness: spec.ovalSquareness,
      );
      final midA = _ovalPt(
        i,
        midRx,
        midRz,
        y: baseY + 2.4 + ridgeA,
        squareness: (spec.ovalSquareness + spec.facadeSquareness) * 0.5,
      );
      final midB = _ovalPt(
        n,
        midRx,
        midRz,
        y: baseY + 2.4 + ridgeB,
        squareness: (spec.ovalSquareness + spec.facadeSquareness) * 0.5,
      );
      final outA = _ovalPt(
        i,
        76.2,
        92.2,
        y: baseY + 1.4 + ridgeA * 0.5,
        squareness: spec.facadeSquareness,
      );
      final outB = _ovalPt(
        n,
        76.2,
        92.2,
        y: baseY + 1.4 + ridgeB * 0.5,
        squareness: spec.facadeSquareness,
      );

      // Inner tension bay & outer curved membrane bay
      _addShadedQuad(
        faces,
        [inA, inB, midB, midA],
        i.isEven ? roofPanelA : roofPanelB,
        strokeColor: ribColor.withValues(alpha: 0.55),
        strokeWidth: 0.65,
      );
      _addShadedQuad(
        faces,
        [midA, midB, outB, outA],
        i.isEven ? roofPanelB : roofPanelA,
        strokeColor:
            (spec.stadiumId == 'jis' ? spec.mezzanineAccentColor : accent)
                .withValues(alpha: 0.45),
        strokeWidth: 0.65,
      );

      // Inner Oculus Tension Ring Halo / Sky View Deck Fascia
      final haloA = _ovalPt(
        i,
        inRx,
        inRz,
        y: baseY - 1.0 + ridgeA * 0.4,
        squareness: spec.ovalSquareness,
      );
      final haloB = _ovalPt(
        n,
        inRx,
        inRz,
        y: baseY - 1.0 + ridgeB * 0.4,
        squareness: spec.ovalSquareness,
      );
      _addShadedQuad(
        faces,
        [haloA, haloB, inB, inA],
        innerRingCol,
        strokeColor: Colors.white.withValues(alpha: 0.45),
        strokeWidth: 0.5,
        ambient: 0.72,
      );

      // Outer Eave Fascia Lip
      final eaveBotA = _ovalPt(
        i,
        76.2,
        92.2,
        y: baseY - 0.2 + ridgeA * 0.5,
        squareness: spec.facadeSquareness,
      );
      final eaveBotB = _ovalPt(
        n,
        76.2,
        92.2,
        y: baseY - 0.2 + ridgeB * 0.5,
        squareness: spec.facadeSquareness,
      );
      _addShadedQuad(
        faces,
        [eaveBotA, eaveBotB, outB, outA],
        outerFasciaCol,
        strokeColor: accent.withValues(alpha: 0.4),
      );
    }

    // Signature JIS Wide-Span Retractable Steel Roof Trusses + Partial Sliding Canopy
    if (spec.hasRetractableTrussRoof) {
      final trussSteel = Color.lerp(
        const Color(0xFF475569),
        const Color(0xFFE2E8F0),
        daylightFactor * 0.78,
      )!;
      final trussSide = Color.lerp(
        const Color(0xFF1F2937),
        const Color(0xFF94A3B8),
        daylightFactor * 0.75,
      )!;
      for (final xPos in [-22.0, 22.0]) {
        appendSolidBox(
          faces,
          minX: xPos - 1.8,
          maxX: xPos + 1.8,
          minY: baseY - 0.6,
          maxY: baseY + 2.4,
          minZ: -54.0,
          maxZ: 54.0,
          topColor: trussSteel,
          sideColor: trussSide,
          topStroke: Colors.white.withValues(alpha: 0.35),
          includeBottom: true,
          lightDir: _sunDir,
        );
      }
      // Partially deployed retractable roof panels near North & South goal zones
      for (final zBand in const [(-52.0, -32.0), (32.0, 52.0)]) {
        appendSolidBox(
          faces,
          minX: -34.0,
          maxX: 34.0,
          minY: baseY + 0.1,
          maxY: baseY + 0.9,
          minZ: zBand.$1,
          maxZ: zBand.$2,
          topColor: roofPanelB.withValues(alpha: 0.88),
          sideColor: trussSide,
          topStroke: spec.mezzanineAccentColor.withValues(alpha: 0.45),
          includeBottom: true,
          lightDir: _sunDir,
        );
      }
    }
  }

  /// Mounts architectural stadium floodlight pods flush beneath the inner roof tension ring.
  static void _appendRoofFloodlightPods(
    List<SolidFace3D> faces, {
    required StadiumArchitectureSpec spec,
    required double daylightFactor,
  }) {
    final frameDark = Color.lerp(
      const Color(0xFF1E293B),
      const Color(0xFF475569),
      daylightFactor * 0.7,
    )!;
    final mountSteel = Color.lerp(
      const Color(0xFF334155),
      const Color(0xFF94A3B8),
      daylightFactor * 0.7,
    )!;
    final emitterFace = daylightFactor > 0.5
        ? const Color(0xFFE2E8F0)
        : Colors.white;
    final emitterTrim = daylightFactor > 0.5
        ? const Color(0xFF64748B).withValues(alpha: 0.55)
        : spec.exteriorLedBands.last.withValues(alpha: 0.8);

    final double outRx = spec.hasRunningTrack ? 43.4 : 37.6;
    final double outRz = spec.hasRunningTrack ? 61.4 : 54.8;
    final double inRx = spec.hasRunningTrack ? 41.9 : 36.2;
    final double inRz = spec.hasRunningTrack ? 59.9 : 53.5;
    final double basePodY = spec.threeTierBowl ? 27.6 : 26.15;

    const podIndices = [0, 3, 6, 9, 12, 15, 18, 21];
    for (final i in podIndices) {
      final aAngle = _ringStartAngle + i * (math.pi * 2 / _ringSegments);
      final tangent = Vec3(-math.sin(aAngle), 0, math.cos(aAngle));
      final saddleLift = spec.saddleRoofEnds ? 0.9 * math.cos(2 * aAngle) : 0.0;
      final pOuter = _ovalPt(
        i,
        outRx,
        outRz,
        y: basePodY + saddleLift,
        squareness: spec.ovalSquareness,
      );
      final pInner = _ovalPt(
        i,
        inRx,
        inRz,
        y: basePodY - 0.8 + saddleLift,
        squareness: spec.ovalSquareness,
      );
      final halfW = tangent * 2.3;

      appendSolidPrism(
        faces,
        bottom: [
          pInner - halfW,
          pInner + halfW,
          pOuter + halfW,
          pOuter - halfW,
        ],
        top: [
          Vec3(pInner.x, pInner.y + 0.95, pInner.z) - halfW * 0.9,
          Vec3(pInner.x, pInner.y + 0.95, pInner.z) + halfW * 0.9,
          Vec3(pOuter.x, pOuter.y + 0.55, pOuter.z) + halfW * 0.9,
          Vec3(pOuter.x, pOuter.y + 0.55, pOuter.z) - halfW * 0.9,
        ],
        topColor: mountSteel,
        sideColor: frameDark,
        topStroke: Colors.white.withValues(alpha: 0.14),
        includeBottom: true,
        lightDir: _sunDir,
      );

      final bankTopL = Vec3(pInner.x, pInner.y + 0.85, pInner.z) - halfW * 0.84;
      final bankTopR = Vec3(pInner.x, pInner.y + 0.85, pInner.z) + halfW * 0.84;
      final bankBotR = Vec3(pInner.x, pInner.y - 0.12, pInner.z) + halfW * 0.84;
      final bankBotL = Vec3(pInner.x, pInner.y - 0.12, pInner.z) - halfW * 0.84;
      faces.add(
        SolidFace3D(
          vertices: [bankTopL, bankTopR, bankBotR, bankBotL],
          color: emitterFace,
          strokeColor: emitterTrim,
          strokeWidth: 0.65,
        ),
      );
    }
  }

  /// Exposed rectangular stand quad helper kept for interactive hit-path projection.
  static (List<Vec3>, List<Vec3>) _standSectionQuad({
    required bool isXSide,
    required double sign,
    required double fInner,
    required double fOuter,
    required double yBottom,
    required double yTop,
  }) {
    if (isXSide) {
      final x0 = sign * (45.0 + fInner * 28.0);
      final x1 = sign * (45.0 + fOuter * 28.0);
      final z0 = -(54.0 + fInner * 4.0);
      final z1 = 54.0 + fInner * 4.0;
      final z0Out = -(54.0 + fOuter * 4.0);
      final z1Out = 54.0 + fOuter * 4.0;
      return (
        [
          Vec3(x0, yBottom, z0),
          Vec3(x0, yBottom, z1),
          Vec3(x1, yBottom, z1Out),
          Vec3(x1, yBottom, z0Out),
        ],
        [
          Vec3(x0, yTop, z0),
          Vec3(x0, yTop, z1),
          Vec3(x1, yTop, z1Out),
          Vec3(x1, yTop, z0Out),
        ],
      );
    } else {
      final z0 = sign * (64.0 + fInner * 25.0);
      final z1 = sign * (64.0 + fOuter * 25.0);
      final x0 = -(38.0 + fInner * 12.0);
      final x1 = 38.0 + fInner * 12.0;
      final x0Out = -(38.0 + fOuter * 12.0);
      final x1Out = 38.0 + fOuter * 12.0;
      return (
        [
          Vec3(x0, yBottom, z0),
          Vec3(x1, yBottom, z0),
          Vec3(x1Out, yBottom, z1),
          Vec3(x0Out, yBottom, z1),
        ],
        [
          Vec3(x0, yTop, z0),
          Vec3(x1, yTop, z0),
          Vec3(x1Out, yTop, z1),
          Vec3(x0Out, yTop, z1),
        ],
      );
    }
  }
}

class Stadium3DOverview extends StatefulWidget {
  final String stadiumId;
  final List<StadiumStand> stands;
  final StadiumStand selectedStand;
  final ValueChanged<StadiumStand> onStandSelected;
  final double? height;
  final double borderRadius;
  final bool showCityMap;
  final double? daylightFactorOverride;
  final double roofOpacity;
  final double ledRingIntensity;
  final bool showPins;
  final bool showControls;
  final bool showFireworks;
  final double animationProgress;
  final Animation<double>? introAnimation;
  final double? controlledPitch;
  final double? controlledYaw;
  final double? controlledZoom;
  final double verticalCenterFraction;
  final bool initialDaylightMap;
  final ValueChanged<bool>? onDaylightChanged;

  const Stadium3DOverview({
    super.key,
    this.stadiumId = 'gbk',
    required this.stands,
    required this.selectedStand,
    required this.onStandSelected,
    this.height = 290,
    this.borderRadius = 22,
    this.showCityMap = true,
    this.daylightFactorOverride,
    this.roofOpacity = 0.25,
    this.ledRingIntensity = 0.0,
    this.showPins = true,
    this.showControls = true,
    this.showFireworks = false,
    this.animationProgress = 0.0,
    this.introAnimation,
    this.controlledPitch,
    this.controlledYaw,
    this.controlledZoom,
    this.verticalCenterFraction = 0.54,
    this.initialDaylightMap = false,
    this.onDaylightChanged,
  });

  @override
  State<Stadium3DOverview> createState() => _Stadium3DOverviewState();
}

class _Stadium3DOverviewState extends State<Stadium3DOverview>
    with SingleTickerProviderStateMixin {
  static const double _defaultPitch = -0.58;
  // Ground-locked elevation limits: keep camera strictly above the stadium plaza (-4.28)
  // between aerial top-down (~75 deg) and low architectural horizon (~12.6 deg).
  static const double _minPitch = -1.32;
  static const double _maxPitch = -0.22;

  late double _pitch;
  late double _yaw;
  late double _targetPitch;
  late double _targetYaw;
  late _Mat3 _rot;
  double _zoom = 1.05;
  late bool _isDaylightMap;

  late final AnimationController _animController;
  final _StadiumMeshCache _meshCache = _StadiumMeshCache();
  double _velYaw = 0;
  double _velPitch = 0;
  bool _animatingToTarget = false;

  final Map<StandSide, Path> _standHitPaths = {};
  final Map<StandSide, Rect> _pillHitRects = {};

  @override
  void initState() {
    super.initState();
    _isDaylightMap = widget.initialDaylightMap;
    _pitch = _defaultPitch;
    _yaw = _idealYawForStand(widget.selectedStand.side);
    _targetPitch = _pitch;
    _targetYaw = _yaw;
    _rot = _Mat3.fromPitchYaw(_pitch, _yaw);

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(days: 1),
    )..addListener(_onTick);
  }

  @override
  void didUpdateWidget(covariant Stadium3DOverview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedStand.id != widget.selectedStand.id &&
        widget.controlledYaw == null &&
        widget.introAnimation == null) {
      _animateTowardStand(widget.selectedStand.side);
    }
    if (oldWidget.initialDaylightMap != widget.initialDaylightMap) {
      _isDaylightMap = widget.initialDaylightMap;
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  double _wrapAngle(double angle) {
    var a = angle % (math.pi * 2);
    if (a > math.pi) a -= math.pi * 2;
    if (a < -math.pi) a += math.pi * 2;
    return a;
  }

  double _shortestAngleDiff(double from, double to) => _wrapAngle(to - from);

  double _idealYawForStand(StandSide side) {
    switch (side) {
      case StandSide.west:
        return -0.62;
      case StandSide.east:
        return 0.62;
      case StandSide.north:
        return -math.pi + 0.48;
      case StandSide.south:
        return -0.45;
    }
  }

  void _animateTowardStand(StandSide side) {
    _targetPitch = _defaultPitch;
    _targetYaw = _idealYawForStand(side);
    _velPitch = 0;
    _velYaw = 0;
    _animatingToTarget = true;
    if (!_animController.isAnimating) {
      _animController.repeat();
    }
  }

  void _onTick() {
    bool changed = false;

    if (_animatingToTarget) {
      final dPitch = _targetPitch - _pitch;
      final dYaw = _shortestAngleDiff(_yaw, _targetYaw);
      if (dPitch.abs() < 0.006 && dYaw.abs() < 0.006) {
        _pitch = _targetPitch;
        _yaw = _targetYaw;
        _rot = _Mat3.fromPitchYaw(_pitch, _yaw);
        _animatingToTarget = false;
        changed = true;
      } else {
        _pitch = (_pitch + dPitch * 0.16).clamp(_minPitch, _maxPitch);
        _yaw = _wrapAngle(_yaw + dYaw * 0.16);
        _rot = _Mat3.fromPitchYaw(_pitch, _yaw);
        changed = true;
      }
    } else if (_velYaw.abs() > 0.0002 || _velPitch.abs() > 0.0002) {
      _yaw = _wrapAngle(_yaw + _velYaw);
      final nextPitch = _pitch + _velPitch;
      if (nextPitch <= _minPitch || nextPitch >= _maxPitch) {
        _pitch = nextPitch.clamp(_minPitch, _maxPitch);
        _velPitch = 0;
      } else {
        _pitch = nextPitch;
      }
      _rot = _Mat3.fromPitchYaw(_pitch, _yaw);
      _velYaw *= 0.92;
      _velPitch *= 0.92;
      changed = true;
    }

    if (!_animatingToTarget &&
        _velYaw.abs() <= 0.0002 &&
        _velPitch.abs() <= 0.0002) {
      _animController.stop();
    }

    if (changed && mounted) {
      setState(() {});
    }
  }

  void _handleTapUp(TapUpDetails details) {
    if (!widget.showPins) return;
    final pos = details.localPosition;

    for (final entry in _pillHitRects.entries.toList().reversed) {
      if (entry.value.inflate(6).contains(pos)) {
        final match = widget.stands.firstWhere((s) => s.side == entry.key);
        widget.onStandSelected(match);
        return;
      }
    }

    for (final entry in _standHitPaths.entries.toList().reversed) {
      if (entry.value.contains(pos)) {
        final match = widget.stands.firstWhere((s) => s.side == entry.key);
        widget.onStandSelected(match);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final double daylightFactor =
        widget.daylightFactorOverride ?? (_isDaylightMap ? 1.0 : 0.0);

    final _Mat3 activeRot =
        (widget.controlledPitch != null || widget.controlledYaw != null)
        ? _Mat3.fromPitchYaw(
            widget.controlledPitch ?? _defaultPitch,
            widget.controlledYaw ??
                _idealYawForStand(widget.selectedStand.side),
          )
        : _rot;
    final double activeZoom = widget.controlledZoom ?? _zoom;

    final Color bgTop = Color.lerp(
      const Color(0xFF071329),
      const Color(0xFFCFDDE9),
      daylightFactor,
    )!;
    final Color bgBottom = Color.lerp(
      AppTheme.background,
      const Color(0xFFE7E1D3),
      daylightFactor,
    )!;

    final bool isCameraDriven =
        widget.introAnimation != null ||
        widget.controlledPitch != null ||
        widget.controlledYaw != null;
    final bool isDayOverlay = daylightFactor > 0.5;
    final Color hudFill = isDayOverlay
        ? Colors.white.withValues(alpha: 0.88)
        : Colors.black.withValues(alpha: 0.62);
    final Color hudBorder = isDayOverlay
        ? const Color(0xFFCBD5E1)
        : Colors.white.withValues(alpha: 0.14);
    final Color hudText = isDayOverlay ? const Color(0xFF0F172A) : Colors.white;
    final Color hudAccent = isDayOverlay
        ? const Color(0xFF0369A1)
        : AppTheme.accent;
    final Color hudDivider = isDayOverlay
        ? const Color(0xFFCBD5E1)
        : Colors.white.withValues(alpha: 0.12);
    final Color standBadgeAccent = isDayOverlay
        ? Color.lerp(
            widget.selectedStand.accentColor,
            const Color(0xFF0F172A),
            0.25,
          )!
        : widget.selectedStand.accentColor;

    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [bgTop, bgBottom],
        ),
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: widget.borderRadius > 0 ? Border.all(color: hudBorder) : null,
        boxShadow: widget.borderRadius > 0
            ? [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: isDayOverlay ? 0.14 : 0.45,
                  ),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: Listener(
                  onPointerSignal: isCameraDriven
                      ? null
                      : (event) {
                          if (event is PointerScrollEvent) {
                            setState(() {
                              _zoom = (_zoom - event.scrollDelta.dy * 0.0012)
                                  .clamp(0.75, 1.45);
                            });
                          }
                        },
                  child: GestureDetector(
                    onPanStart: isCameraDriven
                        ? null
                        : (_) {
                            _animatingToTarget = false;
                            _velYaw = 0;
                            _velPitch = 0;
                          },
                    onPanUpdate: isCameraDriven
                        ? null
                        : (details) {
                            setState(() {
                              _pitch = (_pitch - details.delta.dy * 0.0085)
                                  .clamp(_minPitch, _maxPitch);
                              _yaw = _wrapAngle(
                                _yaw + details.delta.dx * 0.0095,
                              );
                              _rot = _Mat3.fromPitchYaw(_pitch, _yaw);
                            });
                          },
                    onPanEnd: isCameraDriven
                        ? null
                        : (details) {
                            final vx = details.velocity.pixelsPerSecond.dx;
                            final vy = details.velocity.pixelsPerSecond.dy;
                            _velYaw = (vx * 0.000042).clamp(-0.055, 0.055);
                            _velPitch = (-vy * 0.000038).clamp(-0.045, 0.045);
                            if ((_velYaw.abs() > 0.0005 ||
                                    _velPitch.abs() > 0.0005) &&
                                !_animController.isAnimating) {
                              _animController.repeat();
                            }
                          },
                    onTapUp: isCameraDriven ? null : _handleTapUp,
                    child: CustomPaint(
                      size: Size.infinite,
                      isComplex: true,
                      willChange: isCameraDriven || _animController.isAnimating,
                      painter: _StadiumOverviewPainter(
                        stadiumId: widget.stadiumId,
                        meshCache: _meshCache,
                        rot: activeRot,
                        zoom: activeZoom,
                        verticalCenterFraction: widget.verticalCenterFraction,
                        stands: widget.stands,
                        selectedStand: widget.selectedStand,
                        showCityMap: widget.showCityMap,
                        daylightFactor: daylightFactor,
                        roofOpacity: widget.roofOpacity,
                        ledRingIntensity: widget.ledRingIntensity,
                        showPins: widget.showPins,
                        showFireworks: widget.showFireworks,
                        animationProgress: widget.animationProgress,
                        introAnimation: widget.introAnimation,
                        hitPathsOut: _standHitPaths,
                        pillRectsOut: _pillHitRects,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            if (widget.showControls) ...[
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: hudFill,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: hudBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.threed_rotation,
                              size: 14,
                              color: hudAccent,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Putar 360° • Tap Tribun',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: hudText,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (widget.daylightFactorOverride == null)
                      Tooltip(
                        message: _isDaylightMap
                            ? 'Mode Malam LED'
                            : 'Mode Peta Siang',
                        child: InkWell(
                          onTap: () {
                            setState(() => _isDaylightMap = !_isDaylightMap);
                            widget.onDaylightChanged?.call(_isDaylightMap);
                          },
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: hudFill,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: hudBorder),
                            ),
                            child: Icon(
                              _isDaylightMap
                                  ? Icons.nightlight_round
                                  : Icons.wb_sunny,
                              size: 14,
                              color: _isDaylightMap
                                  ? const Color(0xFF1E293B)
                                  : AppTheme.vipGold,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              Positioned(
                bottom: 12,
                right: 12,
                child: Container(
                  decoration: BoxDecoration(
                    color: hudFill,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: hudBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MiniIconBtn(
                        icon: Icons.remove,
                        tooltip: 'Perkecil',
                        color: hudText,
                        onTap: () => setState(
                          () => _zoom = (_zoom - 0.12).clamp(0.75, 1.45),
                        ),
                      ),
                      Container(width: 1, height: 18, color: hudDivider),
                      _MiniIconBtn(
                        icon: Icons.add,
                        tooltip: 'Perbesar',
                        color: hudText,
                        onTap: () => setState(
                          () => _zoom = (_zoom + 0.12).clamp(0.75, 1.45),
                        ),
                      ),
                      Container(width: 1, height: 18, color: hudDivider),
                      _MiniIconBtn(
                        icon: Icons.my_location,
                        tooltip: 'Reset sudut stadion',
                        color: hudText,
                        onTap: () {
                          setState(() => _zoom = 1.05);
                          _animateTowardStand(widget.selectedStand.side);
                        },
                      ),
                    ],
                  ),
                ),
              ),

              Positioned(
                bottom: 12,
                left: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: hudFill,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: standBadgeAccent.withValues(alpha: 0.75),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: standBadgeAccent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        widget.selectedStand.sectorCode,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: hudText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  const _MiniIconBtn({
    required this.icon,
    required this.tooltip,
    this.color = Colors.white,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, size: 15, color: color),
        ),
      ),
    );
  }
}

class _PinSpec {
  final StadiumStand stand;
  final Vec3 anchor;
  const _PinSpec({required this.stand, required this.anchor});
}

class _StadiumOverviewPainter extends CustomPainter {
  final String stadiumId;
  final _StadiumMeshCache meshCache;
  final _Mat3 rot;
  final double zoom;
  final double verticalCenterFraction;
  final List<StadiumStand> stands;
  final StadiumStand selectedStand;
  final bool showCityMap;
  final double daylightFactor;
  final double roofOpacity;
  final double ledRingIntensity;
  final bool showPins;
  final bool showFireworks;
  final double animationProgress;
  final Animation<double>? introAnimation;
  final Map<StandSide, Path> hitPathsOut;
  final Map<StandSide, Rect> pillRectsOut;

  // Dynamic per-frame pose resolved either from static fields or introAnimation
  late _Mat3 _activeRot;
  late double _activeZoom;
  late double _activeVerticalCenter;
  late double _activeDaylight;
  late double _activeLed;
  late bool _activeFireworks;
  late double _activeAnimProgress;

  // Reusable Paint/Path objects avoid thousands of GC allocations per second
  final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _strokePaint = Paint()..style = PaintingStyle.stroke;
  final Path _workPath = Path();

  _StadiumOverviewPainter({
    this.stadiumId = 'gbk',
    required this.meshCache,
    required this.rot,
    required this.zoom,
    required this.verticalCenterFraction,
    required this.stands,
    required this.selectedStand,
    required this.showCityMap,
    required this.daylightFactor,
    required this.roofOpacity,
    required this.ledRingIntensity,
    required this.showPins,
    required this.showFireworks,
    required this.animationProgress,
    this.introAnimation,
    required this.hitPathsOut,
    required this.pillRectsOut,
  }) : super(repaint: introAnimation);

  StadiumArchitectureSpec get _spec =>
      StadiumArchitectureSpec.forStadium(stadiumId);

  void _resolveFramePose() {
    final anim = introAnimation;
    if (anim == null) {
      _activeRot = rot;
      _activeZoom = zoom;
      _activeVerticalCenter = verticalCenterFraction;
      _activeDaylight = daylightFactor;
      _activeLed = ledRingIntensity;
      _activeFireworks = showFireworks;
      _activeAnimProgress = animationProgress;
      return;
    }

    final t = anim.value;
    _activeAnimProgress = t;

    double pitch;
    double yaw;
    if (t < 0.68) {
      final flyT = Curves.easeInOutCubic.transform(
        ((t - 0.16) / 0.52).clamp(0.0, 1.0),
      );
      pitch = -0.24 + (-0.42 - (-0.24)) * flyT;
      yaw = -1.22 + (-0.54 - (-1.22)) * flyT;
      _activeZoom = 0.80 + (1.12 - 0.80) * flyT;
      _activeVerticalCenter = 0.58 - 0.04 * flyT;
      _activeDaylight = 0.0;
      _activeLed = 0.95;
      _activeFireworks = showFireworks && t >= 0.16;
    } else {
      final mapT = Curves.easeInOutCubic
          .transform(((t - 0.68) / 0.32).clamp(0.0, 1.0))
          .clamp(0.0, 1.0);
      pitch = -0.42 + (-0.58 - (-0.42)) * mapT;
      yaw = -0.54 + (-0.62 - (-0.54)) * mapT;
      _activeZoom = 1.12 + (1.05 - 1.12) * mapT;
      _activeVerticalCenter = 0.54 + (0.34 - 0.54) * mapT;
      _activeDaylight = mapT;
      _activeLed = (1.0 - mapT).clamp(0.0, 1.0);
      _activeFireworks = false;
    }
    _activeRot = _Mat3.fromPitchYaw(pitch, yaw);
  }

  Vec3 _toCam(Vec3 p) {
    final t = _activeRot.apply(p);
    return Vec3(t.x, t.y, 242.0 + t.z);
  }

  Offset? _project(Vec3 p, Size size, {double yShift = 0.0}) {
    final c = yShift == 0.0 ? _toCam(p) : _toCam(Vec3(p.x, p.y + yShift, p.z));
    if (c.z < 14.0) return null;
    final scale = (size.shortestSide * 1.46 * _activeZoom) / c.z;
    return Offset(
      size.width / 2 + c.x * scale,
      size.height * _activeVerticalCenter - c.y * scale,
    );
  }

  bool _populateWorkPath(List<Vec3> pts, Size size, {double yShift = 0.0}) {
    _workPath.reset();
    for (int i = 0; i < pts.length; i++) {
      final o = _project(pts[i], size, yShift: yShift);
      if (o == null) return false;
      if (i == 0) {
        _workPath.moveTo(o.dx, o.dy);
      } else {
        _workPath.lineTo(o.dx, o.dy);
      }
    }
    _workPath.close();
    return true;
  }

  bool _populateClippedGroundPath(List<Vec3> pts, Size size) {
    const nearZ = 14.0;
    final camPts = pts.map(_toCam).toList();
    final clipped = <Vec3>[];

    for (int i = 0; i < camPts.length; i++) {
      final curr = camPts[i];
      final prev = camPts[(i - 1 + camPts.length) % camPts.length];
      final currIn = curr.z >= nearZ;
      final prevIn = prev.z >= nearZ;
      if (currIn != prevIn) {
        final t = (nearZ - prev.z) / (curr.z - prev.z);
        clipped.add(
          Vec3(
            prev.x + t * (curr.x - prev.x),
            prev.y + t * (curr.y - prev.y),
            nearZ,
          ),
        );
      }
      if (currIn) clipped.add(curr);
    }

    if (clipped.length < 3) return false;
    _workPath.reset();
    for (int i = 0; i < clipped.length; i++) {
      final c = clipped[i];
      final scale = (size.shortestSide * 1.46 * _activeZoom) / c.z;
      final ox = size.width / 2 + c.x * scale;
      final oy = size.height * _activeVerticalCenter - c.y * scale;
      if (i == 0) {
        _workPath.moveTo(ox, oy);
      } else {
        _workPath.lineTo(ox, oy);
      }
    }
    _workPath.close();
    return true;
  }

  double _transformedZ(Vec3 p) => _activeRot.apply(p).z;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty ||
        size.shortestSide <= 0 ||
        !size.width.isFinite ||
        !size.height.isFinite) {
      return;
    }
    _resolveFramePose();
    hitPathsOut.clear();
    pillRectsOut.clear();

    if (introAnimation != null) {
      final Color bgTop = Color.lerp(
        const Color(0xFF071329),
        const Color(0xFFCFDDE9),
        _activeDaylight,
      )!;
      final Color bgBottom = Color.lerp(
        AppTheme.background,
        const Color(0xFFE7E1D3),
        _activeDaylight,
      )!;
      _fillPaint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [bgTop, bgBottom],
      ).createShader(Offset.zero & size);
      canvas.drawRect(Offset.zero & size, _fillPaint);
      _fillPaint.shader = null;
    }

    if (_activeDaylight < 0.85) {
      _drawNightAtmosphere(
        canvas,
        size,
        (1.0 - _activeDaylight).clamp(0.0, 1.0),
      );
    }

    final worldUpCam = _activeRot.apply(const Vec3(0, 1, 0));
    final bool cameraSeesPitchTop = worldUpCam.z < 0.14;

    if (showCityMap && cameraSeesPitchTop) {
      _drawGroundCityMap(canvas, size, _activeDaylight, _activeLed);
    }

    // Retrieve pre-shaded cached 3D stadium + city blocks
    final allFaces = meshCache.resolve(
      stadiumId: stadiumId,
      stands: stands,
      selectedStandId: selectedStand.id,
      showPins: showPins,
      showCityMap: showCityMap,
    );

    final double effectiveLed = math.max(
      _activeLed,
      _activeDaylight < 0.4 ? 0.85 : 0.0,
    );
    final bool renderLed = effectiveLed > 0.02;
    final bool renderRoof = roofOpacity > 0.02;
    final double roofLift = renderRoof ? (1.0 - roofOpacity) * 14.0 : 0.0;

    final baseFaces = <_BakedFace>[];
    final roofPodFaces = <_BakedFace>[];
    final roofFaces = <_BakedFace>[];
    int remainingFieldFaces = 0;

    for (final f in allFaces) {
      if (f.role == _FaceRole.ledRibbon && !renderLed) continue;
      if ((f.role == _FaceRole.roof || f.role == _FaceRole.roofUnderPod) &&
          !renderRoof) {
        continue;
      }
      f.sortDepth = _transformedZ(f.centroid);
      if (f.role == _FaceRole.roof) {
        roofFaces.add(f);
      } else if (f.role == _FaceRole.roofUnderPod) {
        roofPodFaces.add(f);
      } else {
        if (f.role == _FaceRole.fieldDeck) remainingFieldFaces++;
        baseFaces.add(f);
      }
    }
    baseFaces.sort((a, b) => b.sortDepth.compareTo(a.sortDepth));
    roofPodFaces.sort((a, b) => b.sortDepth.compareTo(a.sortDepth));
    roofFaces.sort((a, b) => b.sortDepth.compareTo(a.sortDepth));

    void drawBakedFace(_BakedFace face, double yShift) {
      if (!_populateWorkPath(face.vertices, size, yShift: yShift)) return;

      final bool isRoofLayer =
          face.role == _FaceRole.roof || face.role == _FaceRole.roofUnderPod;
      Color fillCol = _activeDaylight <= 0.001
          ? face.nightColor
          : (_activeDaylight >= 0.999
                ? face.dayColor
                : Color.lerp(face.nightColor, face.dayColor, _activeDaylight)!);

      if (isRoofLayer && roofOpacity < 0.99) {
        fillCol = fillCol.withValues(
          alpha: (fillCol.a * roofOpacity).clamp(0.0, 1.0),
        );
      } else if (face.role == _FaceRole.ledRibbon && effectiveLed < 0.99) {
        fillCol = fillCol.withValues(
          alpha: (fillCol.a * effectiveLed).clamp(0.0, 1.0),
        );
      }

      _fillPaint.color = fillCol;
      canvas.drawPath(_workPath, _fillPaint);

      final nStroke = face.nightStroke;
      final dStroke = face.dayStroke;
      if (nStroke != null || dStroke != null) {
        Color strokeCol = Color.lerp(
          nStroke ?? Colors.transparent,
          dStroke ?? Colors.transparent,
          _activeDaylight,
        )!;
        if (isRoofLayer && roofOpacity < 0.99) {
          strokeCol = strokeCol.withValues(
            alpha: (strokeCol.a * roofOpacity).clamp(0.0, 1.0),
          );
        }
        _strokePaint
          ..color = strokeCol
          ..strokeWidth = face.strokeWidth;
        canvas.drawPath(_workPath, _strokePaint);
      }
    }

    bool pitchMarkingsDrawn = false;
    for (final face in baseFaces) {
      drawBakedFace(face, 0.0);
      if (face.role == _FaceRole.fieldDeck) {
        remainingFieldFaces--;
        if (cameraSeesPitchTop &&
            !pitchMarkingsDrawn &&
            remainingFieldFaces == 0) {
          _drawPitchMarkingsAndGoals(canvas, size);
          pitchMarkingsDrawn = true;
        }
      }
    }
    if (cameraSeesPitchTop && !pitchMarkingsDrawn) {
      _drawPitchMarkingsAndGoals(canvas, size);
    }

    // Pass 2a: Draw under-oculus floodlight pods strictly below the roof membrane
    for (final face in roofPodFaces) {
      drawBakedFace(face, roofLift);
    }

    // Soft under-roof perimeter shadows & feathered volumetric floodlight rays inside the bowl
    if (_activeDaylight < 0.65) {
      _drawNightBowlShadowAndBeams(canvas, size, roofLift: roofLift);
    }

    // Pass 2b: Draw tensile roof canopy cleanly over mounting brackets & under-rim
    for (final face in roofFaces) {
      drawBakedFace(face, roofLift);
    }

    // Soft luminaire halos on exposed roof projector pods after roof draw
    if (_activeDaylight < 0.65 && renderRoof) {
      _drawRoofPodHalos(canvas, size, roofLift: roofLift);
    }

    if (showPins) {
      _recordStandHitPath(size, StandSide.west, isXSide: true, sign: -1);
      _recordStandHitPath(size, StandSide.east, isXSide: true, sign: 1);
      _recordStandHitPath(size, StandSide.north, isXSide: false, sign: -1);
      _recordStandHitPath(size, StandSide.south, isXSide: false, sign: 1);

      final standMap = {for (final s in stands) s.side: s};
      final double ewPinX = _spec.hasRunningTrack ? 56 : 49;
      final double nsPinZ = _spec.hasRunningTrack ? 73 : 64;
      final double pinY = _spec.threeTierBowl ? 34 : 32;
      final pins =
          [
            _PinSpec(
              stand: standMap[StandSide.west]!,
              anchor: Vec3(-ewPinX, pinY, 0),
            ),
            _PinSpec(
              stand: standMap[StandSide.east]!,
              anchor: Vec3(ewPinX, pinY, 0),
            ),
            _PinSpec(
              stand: standMap[StandSide.north]!,
              anchor: Vec3(0, pinY, -nsPinZ),
            ),
            _PinSpec(
              stand: standMap[StandSide.south]!,
              anchor: Vec3(0, pinY, nsPinZ),
            ),
          ]..sort(
            (a, b) =>
                _transformedZ(b.anchor).compareTo(_transformedZ(a.anchor)),
          );

      for (final pin in pins) {
        _drawFloatingPin(canvas, size, pin);
      }
    }
  }

  void _drawNightAtmosphere(Canvas canvas, Size size, double nightAlpha) {
    final double clampedNight = nightAlpha.clamp(0.0, 1.0);
    if (clampedNight <= 0.001) return;

    final horizonGlowRect = Rect.fromLTWH(
      0,
      size.height * 0.18,
      size.width,
      size.height * 0.45,
    );
    if (!horizonGlowRect.isEmpty) {
      _fillPaint.shader = RadialGradient(
        center: const Alignment(0, 0.25),
        radius: 0.9,
        colors: [
          _spec.plazaNightGlowColor.withValues(alpha: 0.16 * clampedNight),
          _spec.exteriorLedBands.last.withValues(alpha: 0.12 * clampedNight),
          Colors.transparent,
        ],
      ).createShader(horizonGlowRect);
      canvas.drawRect(horizonGlowRect, _fillPaint);
      _fillPaint.shader = null;
    }

    for (int i = 0; i < 28; i++) {
      final x = ((i * 73 + 19) % 100) / 100.0 * size.width;
      final y = size.height * (0.14 + ((i * 31) % 36) / 100.0);
      final isWarm = i % 3 != 0;
      _fillPaint.color =
          (isWarm ? const Color(0xFFFDE68A) : const Color(0xFF93C5FD))
              .withValues(
                alpha: ((0.25 + (i % 5) * 0.08) * clampedNight).clamp(0.0, 1.0),
              );
      canvas.drawCircle(Offset(x, y), i % 4 == 0 ? 1.5 : 0.9, _fillPaint);
    }

    if (_activeFireworks && clampedNight > 0.15) {
      const bursts = [
        (cx: 0.22, cy: 0.28, color: Color(0xFFF59E0B), phase: 0.0),
        (cx: 0.78, cy: 0.24, color: Color(0xFFEF4444), phase: 0.28),
        (cx: 0.62, cy: 0.19, color: Color(0xFF38BDF8), phase: 0.52),
      ];

      _strokePaint
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;

      for (final b in bursts) {
        final localT = ((_activeAnimProgress * 1.8 - b.phase) % 1.0).clamp(
          0.0,
          1.0,
        );
        final fade = ((1.0 - localT) * clampedNight).clamp(0.0, 1.0);
        if (fade <= 0.02) continue;

        final center = Offset(size.width * b.cx, size.height * b.cy);
        final maxR = 24.0 + localT * 36.0;
        _strokePaint.color = b.color.withValues(alpha: fade * 0.85);
        _fillPaint.color = Colors.white.withValues(alpha: fade * 0.9);

        for (int s = 0; s < 12; s++) {
          final ang = (s / 12.0) * math.pi * 2;
          final r = maxR * (0.65 + (s % 3) * 0.15);
          final p0 =
              center +
              Offset(math.cos(ang) * r * 0.45, math.sin(ang) * r * 0.45);
          final p1 =
              center +
              Offset(math.cos(ang) * r, math.sin(ang) * r + localT * 10);
          canvas.drawLine(p0, p1, _strokePaint);
          canvas.drawCircle(p1, 1.7, _fillPaint);
        }
      }
      _strokePaint.strokeCap = StrokeCap.butt;
    }
  }

  void _drawGroundCityMap(
    Canvas canvas,
    Size size,
    double daylight,
    double ledGlow,
  ) {
    const double groundY = -4.28;

    // 1. Base City Terrain
    if (_populateClippedGroundPath(const [
      Vec3(-240, groundY, -240),
      Vec3(240, groundY, -240),
      Vec3(240, groundY, 240),
      Vec3(-240, groundY, 240),
    ], size)) {
      _fillPaint.color = Color.lerp(
        _spec.stadiumId == 'gbla'
            ? const Color(0xFF091926)
            : const Color(0xFF0A1426),
        _spec.stadiumId == 'gbla'
            ? const Color(0xFFDCE7D5)
            : const Color(0xFFE7E0D0),
        daylight,
      )!;
      canvas.drawPath(_workPath, _fillPaint);
    }

    // 2. Curved Canal / Lake Sunter Embankment (wider waterfront near JIS North Jakarta)
    final canalPoly = _spec.wideNorthWaterfront
        ? const [
            Vec3(-240, groundY, 15),
            Vec3(-95, groundY, 118),
            Vec3(90, groundY, 185),
            Vec3(240, groundY, 165),
            Vec3(240, groundY, 235),
            Vec3(80, groundY, 245),
            Vec3(-135, groundY, 175),
            Vec3(-240, groundY, 105),
          ]
        : const [
            Vec3(-240, groundY, 45),
            Vec3(-85, groundY, 130),
            Vec3(90, groundY, 195),
            Vec3(240, groundY, 175),
            Vec3(240, groundY, 225),
            Vec3(85, groundY, 245),
            Vec3(-115, groundY, 175),
            Vec3(-240, groundY, 95),
          ];
    if (_populateClippedGroundPath(canalPoly, size)) {
      _fillPaint.color = Color.lerp(
        const Color(0xFF0E2344),
        const Color(0xFF93C5FD),
        daylight,
      )!;
      canvas.drawPath(_workPath, _fillPaint);
    }

    // 3. Landscaped Sports Complex Park Precinct
    final double parkScale = _spec.precinctGreeneryScale > 1.1 ? 1.10 : 1.0;
    final parkVerts = <Vec3>[
      for (int i = 0; i < _StadiumMeshCache._ringSegments; i++)
        _StadiumMeshCache._ovalPt(
          i,
          122.0 * parkScale,
          134.0 * parkScale,
          y: groundY,
          squareness: _spec.facadeSquareness,
        ),
    ];
    if (_populateClippedGroundPath(parkVerts, size)) {
      _fillPaint.color = Color.lerp(
        const Color(0xFF0B2226),
        _spec.stadiumId == 'gbla'
            ? const Color(0xFFA7D9A1)
            : const Color(0xFFBCE0B6),
        daylight,
      )!;
      canvas.drawPath(_workPath, _fillPaint);
    }

    // 4. Outer Sports Complex Ring Road Oval
    final ringRoadOut = <Vec3>[
      for (int i = 0; i < _StadiumMeshCache._ringSegments; i++)
        _StadiumMeshCache._ovalPt(
          i,
          115.0,
          129.0,
          y: groundY,
          squareness: _spec.facadeSquareness,
        ),
    ];
    final ringRoadIn = <Vec3>[
      for (int i = 0; i < _StadiumMeshCache._ringSegments; i++)
        _StadiumMeshCache._ovalPt(
          i,
          99.0,
          114.0,
          y: groundY,
          squareness: _spec.facadeSquareness,
        ),
    ];

    final roadColor = Color.lerp(
      const Color(0xFF18294A),
      const Color(0xFFFFFFFF),
      daylight,
    )!;
    final roadTrimColor = Color.lerp(
      const Color(0xFF38BDF8).withValues(alpha: 0.25),
      const Color(0xFFCBD5E1),
      daylight,
    )!;

    _fillPaint.color = roadColor;
    _strokePaint
      ..color = roadTrimColor
      ..strokeWidth = 1.0;

    for (int i = 0; i < _StadiumMeshCache._ringSegments; i++) {
      final n = (i + 1) % _StadiumMeshCache._ringSegments;
      if (_populateClippedGroundPath([
        ringRoadIn[i],
        ringRoadIn[n],
        ringRoadOut[n],
        ringRoadOut[i],
      ], size)) {
        canvas.drawPath(_workPath, _fillPaint);
      }
    }

    // 5. Arterial Boulevards & 4 Gate Plaza Walkways
    const roadBands = [
      [
        Vec3(-152, groundY, -240),
        Vec3(-132, groundY, -240),
        Vec3(-132, groundY, 240),
        Vec3(-152, groundY, 240),
      ],
      [
        Vec3(132, groundY, -240),
        Vec3(152, groundY, -240),
        Vec3(152, groundY, 240),
        Vec3(132, groundY, 240),
      ],
      [
        Vec3(-240, groundY, -162),
        Vec3(240, groundY, -162),
        Vec3(240, groundY, -142),
        Vec3(-240, groundY, -142),
      ],
      [
        Vec3(-240, groundY, 138),
        Vec3(240, groundY, 138),
        Vec3(240, groundY, 158),
        Vec3(-240, groundY, 158),
      ],
    ];

    for (final rb in roadBands) {
      if (!_populateClippedGroundPath(rb, size)) continue;
      canvas.drawPath(_workPath, _fillPaint);
      canvas.drawPath(_workPath, _strokePaint);
    }

    // Paved pedestrian boulevards into North/South/West/East stadium gates
    final plazaColor = Color.lerp(
      const Color(0xFF1E293B),
      const Color(0xFFE2DFD7),
      daylight,
    )!;
    _fillPaint.color = plazaColor;
    for (final pathQuad in const [
      [
        Vec3(-140, groundY, -18),
        Vec3(140, groundY, -18),
        Vec3(140, groundY, 18),
        Vec3(-140, groundY, 18),
      ],
      [
        Vec3(-18, groundY, -152),
        Vec3(18, groundY, -152),
        Vec3(18, groundY, 150),
        Vec3(-18, groundY, 150),
      ],
    ]) {
      if (_populateClippedGroundPath(pathQuad, size)) {
        canvas.drawPath(_workPath, _fillPaint);
      }
    }

    // North Gate Reflection Pond & VIP Forecourt
    if (_populateClippedGroundPath(const [
      Vec3(-44, groundY, -138),
      Vec3(-22, groundY, -138),
      Vec3(-22, groundY, -118),
      Vec3(-44, groundY, -118),
    ], size)) {
      _fillPaint.color = Color.lerp(
        const Color(0xFF0E3A5C),
        const Color(0xFF7DD3FC),
        daylight,
      )!;
      canvas.drawPath(_workPath, _fillPaint);
    }

    // Soft stadium architectural ground shadow + warm-red night plaza glow
    final plazaCenter = _project(const Vec3(0, groundY, 0), size);
    final shadowR = size.shortestSide * 0.42;
    if (plazaCenter != null &&
        plazaCenter.dx.isFinite &&
        plazaCenter.dy.isFinite &&
        shadowR > 1.0) {
      final double shadowAlpha =
          (0.36 + (0.14 - 0.36) * daylight.clamp(0.0, 1.0)).clamp(0.0, 1.0);
      final shadowRect = Rect.fromCircle(center: plazaCenter, radius: shadowR);
      _fillPaint.shader = RadialGradient(
        stops: const [0.0, 0.58, 0.86, 1.0],
        colors: [
          const Color(0xFF020617).withValues(alpha: shadowAlpha),
          const Color(0xFF020617).withValues(alpha: shadowAlpha * 0.65),
          const Color(0xFF020617).withValues(alpha: shadowAlpha * 0.18),
          Colors.transparent,
        ],
      ).createShader(shadowRect);
      canvas.drawCircle(plazaCenter, shadowR, _fillPaint);
      _fillPaint.shader = null;
    }

    if (ledGlow > 0.05 || daylight < 0.35) {
      final spillAlpha = (math.max(ledGlow, 0.7) * (1.0 - daylight)).clamp(
        0.0,
        1.0,
      );
      final r = size.shortestSide * 0.44;
      if (plazaCenter != null &&
          plazaCenter.dx.isFinite &&
          plazaCenter.dy.isFinite &&
          r > 1.0 &&
          spillAlpha > 0.01) {
        final rect = Rect.fromCircle(center: plazaCenter, radius: r);
        _fillPaint.shader = RadialGradient(
          stops: const [0.0, 0.55, 1.0],
          colors: [
            _spec.plazaNightGlowColor.withValues(alpha: 0.20 * spillAlpha),
            _spec.plazaNightGlowColor.withValues(alpha: 0.07 * spillAlpha),
            Colors.transparent,
          ],
        ).createShader(rect);
        canvas.drawCircle(plazaCenter, r, _fillPaint);
        _fillPaint.shader = null;
      }
    }
  }

  void _drawNightBowlShadowAndBeams(
    Canvas canvas,
    Size size, {
    required double roofLift,
  }) {
    final nightT = ((0.65 - _activeDaylight) / 0.65).clamp(0.0, 1.0);
    if (nightT <= 0.01) return;

    // 1. Soft non-rigid night ambient shadow under roof overhang & illuminated pitch pool
    final centerPt = _project(const Vec3(0, 1.48, 0), size);
    final rimPt = _project(const Vec3(45.4, 1.48, 0), size);
    final endPt = _project(const Vec3(0, 1.48, 65.2), size);
    if (centerPt != null &&
        centerPt.dx.isFinite &&
        centerPt.dy.isFinite &&
        (rimPt != null || endPt != null)) {
      final double d1 = rimPt != null ? (rimPt - centerPt).distance : 0.0;
      final double d2 = endPt != null ? (endPt - centerPt).distance : 0.0;
      final double fieldRadius = math.max(d1, d2) * 1.18;
      if (fieldRadius.isFinite && fieldRadius > 6.0) {
        final shadowRect = Rect.fromCircle(
          center: centerPt,
          radius: fieldRadius,
        );
        // Soft central stadium floodlight pool + smooth radial roof-overhang shadow falloff
        _fillPaint.shader = RadialGradient(
          stops: const [0.0, 0.42, 0.66, 0.88, 1.0],
          colors: [
            const Color(0xFFBAE6FD).withValues(alpha: 0.09 * nightT),
            Colors.transparent,
            const Color(0xFF040A18).withValues(alpha: 0.14 * nightT),
            const Color(0xFF020617).withValues(alpha: 0.34 * nightT),
            Colors.transparent,
          ],
        ).createShader(shadowRect);
        canvas.drawCircle(centerPt, fieldRadius, _fillPaint);
        _fillPaint.shader = null;
      }
    }

    // 2. Feathered multi-stop LinearGradient floodlight cones dissolving softly into night air
    const podIndices = [0, 3, 6, 9, 12, 15, 18, 21];
    final targetCenter = _project(const Vec3(0, 1.5, 0), size);
    if (targetCenter == null ||
        !targetCenter.dx.isFinite ||
        !targetCenter.dy.isFinite) {
      return;
    }

    final double beamRx = _spec.hasRunningTrack ? 41.0 : 35.8;
    final double beamRz = _spec.hasRunningTrack ? 59.0 : 53.0;
    final double beamY = (_spec.threeTierBowl ? 27.6 : 26.0) + roofLift;

    for (final idx in podIndices) {
      final base = _StadiumMeshCache._ovalPt(
        idx,
        beamRx,
        beamRz,
        y: beamY,
        squareness: _spec.ovalSquareness,
      );
      final headPt = _project(base, size);
      if (headPt == null || !headPt.dx.isFinite || !headPt.dy.isFinite) {
        continue;
      }

      // Fade beams gracefully according to camera view angle
      final facing = _activeRot.apply(Vec3(-base.x, 0, -base.z)).z;
      final double facingWeight = facing < 0 ? 1.0 : 0.35;
      final double alphaScale = (nightT * facingWeight).clamp(0.0, 1.0);
      if (alphaScale <= 0.02) continue;

      final aAngle =
          _StadiumMeshCache._ringStartAngle +
          idx * (math.pi * 2 / _StadiumMeshCache._ringSegments);
      final tangent = Vec3(-math.sin(aAngle), 0, math.cos(aAngle));
      // Target fades cleanly across midfield without hard triangle cutoff edges
      final targetMid = Vec3(base.x * 0.18, 1.6, base.z * 0.18);
      final wideL = _project(targetMid - tangent * 20.0, size);
      final wideR = _project(targetMid + tangent * 20.0, size);
      final coreL = _project(targetMid - tangent * 9.5, size);
      final coreR = _project(targetMid + tangent * 9.5, size);
      final endCenter = _project(targetMid, size);

      if (wideL == null ||
          wideR == null ||
          endCenter == null ||
          (endCenter - headPt).distance < 6.0) {
        continue;
      }

      final beamRect = Rect.fromPoints(headPt, endCenter).inflate(1.0);
      if (beamRect.isEmpty ||
          !beamRect.width.isFinite ||
          !beamRect.height.isFinite) {
        continue;
      }

      Alignment alignInRect(Offset p, Rect r) => Alignment(
        ((p.dx - r.left) / r.width) * 2.0 - 1.0,
        ((p.dy - r.top) / r.height) * 2.0 - 1.0,
      );
      final gradBegin = alignInRect(headPt, beamRect);
      final gradEnd = alignInRect(endCenter, beamRect);

      // Wide outer soft volumetric mist cone
      _workPath
        ..reset()
        ..moveTo(headPt.dx, headPt.dy)
        ..lineTo(wideL.dx, wideL.dy)
        ..lineTo(wideR.dx, wideR.dy)
        ..close();
      _fillPaint.shader = LinearGradient(
        begin: gradBegin,
        end: gradEnd,
        stops: const [0.0, 0.32, 0.68, 0.96],
        colors: [
          const Color(0xFFE0F2FE).withValues(alpha: 0.13 * alphaScale),
          const Color(0xFFBAE6FD).withValues(alpha: 0.055 * alphaScale),
          const Color(0xFF7DD3FC).withValues(alpha: 0.015 * alphaScale),
          Colors.transparent,
        ],
      ).createShader(beamRect);
      canvas.drawPath(_workPath, _fillPaint);

      // Narrow inner luminous core fading naturally mid-flight
      if (coreL != null && coreR != null) {
        _workPath
          ..reset()
          ..moveTo(headPt.dx, headPt.dy)
          ..lineTo(coreL.dx, coreL.dy)
          ..lineTo(coreR.dx, coreR.dy)
          ..close();
        _fillPaint.shader = LinearGradient(
          begin: gradBegin,
          end: gradEnd,
          stops: const [0.0, 0.35, 0.78],
          colors: [
            Colors.white.withValues(alpha: 0.12 * alphaScale),
            const Color(0xFFE0F2FE).withValues(alpha: 0.035 * alphaScale),
            Colors.transparent,
          ],
        ).createShader(beamRect);
        canvas.drawPath(_workPath, _fillPaint);
      }
      _fillPaint.shader = null;
    }
  }

  void _drawRoofPodHalos(Canvas canvas, Size size, {required double roofLift}) {
    final nightT = ((0.65 - _activeDaylight) / 0.65).clamp(0.0, 1.0);
    if (nightT <= 0.02) return;

    const podIndices = [0, 3, 6, 9, 12, 15, 18, 21];
    final double podRx = _spec.hasRunningTrack ? 40.8 : 35.6;
    final double podRz = _spec.hasRunningTrack ? 58.8 : 52.8;
    final double podY = (_spec.threeTierBowl ? 27.8 : 26.3) + roofLift;
    for (final idx in podIndices) {
      final head = _StadiumMeshCache._ovalPt(
        idx,
        podRx,
        podRz,
        y: podY,
        squareness: _spec.ovalSquareness,
      );
      // Only flare pods whose pitch-facing LED banks point toward camera or roof is translucent
      final inwardZ = _activeRot.apply(Vec3(-head.x, 0, -head.z)).z;
      if (inwardZ >= -4.0 && roofOpacity > 0.55) continue;

      final pt = _project(head, size);
      if (pt == null || !pt.dx.isFinite || !pt.dy.isFinite) continue;

      const double flareR = 11.0;
      final flareRect = Rect.fromCircle(center: pt, radius: flareR);
      _fillPaint.shader = RadialGradient(
        stops: const [0.0, 0.4, 1.0],
        colors: [
          Colors.white.withValues(alpha: 0.62 * nightT),
          const Color(0xFF7DD3FC).withValues(alpha: 0.18 * nightT),
          Colors.transparent,
        ],
      ).createShader(flareRect);
      canvas.drawCircle(pt, flareR, _fillPaint);
      _fillPaint.shader = null;
    }
  }

  void _drawPitchMarkingsAndGoals(Canvas canvas, Size size) {
    // 1. Concentric White Running Track Lane Markings along Tartan Oval (GBK & GBLA only)
    if (_spec.hasRunningTrack) {
      _strokePaint
        ..color = Colors.white.withValues(alpha: 0.42)
        ..strokeWidth = 0.85;
      for (final frac in [0.22, 0.52, 0.82]) {
        final rx = 39.8 + (45.4 - 39.8) * frac;
        final rz = 59.2 + (65.2 - 59.2) * frac;
        final lanePts = <Vec3>[
          for (int i = 0; i < _StadiumMeshCache._ringSegments; i++)
            _StadiumMeshCache._ovalPt(
              i,
              rx,
              rz,
              y: 1.47,
              squareness: _spec.ovalSquareness,
            ),
        ];
        if (_populateWorkPath(lanePts, size)) {
          canvas.drawPath(_workPath, _strokePaint);
        }
      }
    }

    // 2. Crisp FIFA Pitch Boundaries
    const double px = 29.5;
    const double pz = 45.5;
    const pitchCorners = [
      Vec3(-px, 1.50, -pz),
      Vec3(px, 1.50, -pz),
      Vec3(px, 1.50, pz),
      Vec3(-px, 1.50, pz),
    ];

    if (!_populateWorkPath(pitchCorners, size)) return;

    final centerPt = _project(const Vec3(0, 1.50, 0), size);
    if (centerPt != null && centerPt.dx.isFinite && centerPt.dy.isFinite) {
      final glowRect = Rect.fromCircle(center: centerPt, radius: 38);
      _fillPaint.shader = RadialGradient(
        colors: [
          const Color(0xFF6EE7B7).withValues(alpha: 0.16),
          Colors.transparent,
        ],
      ).createShader(glowRect);
      canvas.drawCircle(centerPt, 38, _fillPaint);
      _fillPaint.shader = null;
    }

    _strokePaint
      ..color = Colors.white.withValues(alpha: 0.88)
      ..strokeWidth = 1.25;
    canvas.drawPath(_workPath, _strokePaint);

    // Halfway line
    final h1 = _project(const Vec3(-px, 1.50, 0), size);
    final h2 = _project(const Vec3(px, 1.50, 0), size);
    if (h1 != null && h2 != null) {
      canvas.drawLine(h1, h2, _strokePaint);
    }

    // Center circle & center spot
    _workPath.reset();
    bool hasStart = false;
    for (int i = 0; i <= 24; i++) {
      final a = (i / 24) * math.pi * 2;
      final pt = _project(
        Vec3(math.cos(a) * 8.2, 1.50, math.sin(a) * 8.2),
        size,
      );
      if (pt != null) {
        if (!hasStart) {
          _workPath.moveTo(pt.dx, pt.dy);
          hasStart = true;
        } else {
          _workPath.lineTo(pt.dx, pt.dy);
        }
      }
    }
    if (hasStart) {
      _workPath.close();
      canvas.drawPath(_workPath, _strokePaint);
    }
    if (centerPt != null) {
      _fillPaint.color = Colors.white;
      canvas.drawCircle(centerPt, 1.8, _fillPaint);
    }

    // Penalty Boxes, 6-Yard Goal Boxes, Penalty Arcs, 3D Goals & Nets
    for (final sign in [-1.0, 1.0]) {
      // 18-yard penalty area
      if (_populateWorkPath([
        Vec3(-17.5, 1.50, sign * pz),
        Vec3(17.5, 1.50, sign * pz),
        Vec3(17.5, 1.50, sign * (pz - 14.5)),
        Vec3(-17.5, 1.50, sign * (pz - 14.5)),
      ], size)) {
        canvas.drawPath(_workPath, _strokePaint);
      }

      // 6-yard goal box
      if (_populateWorkPath([
        Vec3(-8.2, 1.50, sign * pz),
        Vec3(8.2, 1.50, sign * pz),
        Vec3(8.2, 1.50, sign * (pz - 5.0)),
        Vec3(-8.2, 1.50, sign * (pz - 5.0)),
      ], size)) {
        canvas.drawPath(_workPath, _strokePaint);
      }

      // Penalty arc ("D")
      _workPath.reset();
      bool arcStart = false;
      final spotZ = sign * (pz - 10.0);
      for (int i = 0; i <= 10; i++) {
        final t = -0.88 + 1.76 * (i / 10);
        final ang = sign < 0 ? math.pi / 2 + t : -math.pi / 2 + t;
        final pt = _project(
          Vec3(math.cos(ang) * 7.8, 1.50, spotZ + math.sin(ang) * 7.8),
          size,
        );
        if (pt != null) {
          if (!arcStart) {
            _workPath.moveTo(pt.dx, pt.dy);
            arcStart = true;
          } else {
            _workPath.lineTo(pt.dx, pt.dy);
          }
        }
      }
      if (arcStart) {
        canvas.drawPath(_workPath, _strokePaint);
      }

      // 3D Goalposts + Net Depth
      final gL0 = _project(Vec3(-3.6, 1.50, sign * pz), size);
      final gL1 = _project(Vec3(-3.6, 4.0, sign * pz), size);
      final gR0 = _project(Vec3(3.6, 1.50, sign * pz), size);
      final gR1 = _project(Vec3(3.6, 4.0, sign * pz), size);
      final gLB0 = _project(Vec3(-3.6, 1.50, sign * (pz + 2.0)), size);
      final gLB1 = _project(Vec3(-3.6, 3.6, sign * (pz + 2.0)), size);
      final gRB0 = _project(Vec3(3.6, 1.50, sign * (pz + 2.0)), size);
      final gRB1 = _project(Vec3(3.6, 3.6, sign * (pz + 2.0)), size);

      if (gL0 != null && gL1 != null && gR0 != null && gR1 != null) {
        if (gLB0 != null && gLB1 != null && gRB0 != null && gRB1 != null) {
          _strokePaint
            ..color = Colors.white.withValues(alpha: 0.45)
            ..strokeWidth = 0.8;
          canvas.drawLine(gL1, gLB1, _strokePaint);
          canvas.drawLine(gR1, gRB1, _strokePaint);
          canvas.drawLine(gLB1, gRB1, _strokePaint);
          canvas.drawLine(gL0, gLB0, _strokePaint);
          canvas.drawLine(gR0, gRB0, _strokePaint);
          canvas.drawLine(gLB0, gLB1, _strokePaint);
          canvas.drawLine(gRB0, gRB1, _strokePaint);
        }
        _strokePaint
          ..color = Colors.white
          ..strokeWidth = 1.65;
        canvas.drawLine(gL0, gL1, _strokePaint);
        canvas.drawLine(gR0, gR1, _strokePaint);
        canvas.drawLine(gL1, gR1, _strokePaint);
        _strokePaint
          ..color = Colors.white.withValues(alpha: 0.85)
          ..strokeWidth = 1.25;
      }
    }

    // 3. Corner Flags & Miniature Scale Players
    for (final sx in [-px, px]) {
      for (final sz in [-pz, pz]) {
        final fBot = _project(Vec3(sx, 1.50, sz), size);
        final fTop = _project(Vec3(sx, 3.10, sz), size);
        if (fBot != null && fTop != null) {
          _strokePaint
            ..color = Colors.white
            ..strokeWidth = 1.1;
          canvas.drawLine(fBot, fTop, _strokePaint);
          _fillPaint.color = const Color(0xFFEF4444);
          canvas.drawCircle(fTop, 1.6, _fillPaint);
        }
      }
    }

    const homeDots = [
      Vec3(0, 1.55, -39),
      Vec3(-13, 1.55, -24),
      Vec3(13, 1.55, -24),
      Vec3(-20, 1.55, -14),
      Vec3(20, 1.55, -14),
      Vec3(-6, 1.55, -11),
      Vec3(6, 1.55, -11),
      Vec3(-15, 1.55, -3),
      Vec3(15, 1.55, -3),
      Vec3(-5, 1.55, -2),
      Vec3(5, 1.55, -2),
    ];
    const awayDots = [
      Vec3(0, 1.55, 39),
      Vec3(-13, 1.55, 24),
      Vec3(13, 1.55, 24),
      Vec3(-20, 1.55, 14),
      Vec3(20, 1.55, 14),
      Vec3(-6, 1.55, 11),
      Vec3(6, 1.55, 11),
      Vec3(-15, 1.55, 3),
      Vec3(15, 1.55, 3),
      Vec3(-5, 1.55, 2),
      Vec3(5, 1.55, 2),
    ];

    void drawPlayerDots(List<Vec3> pts, Color kitColor) {
      for (final p in pts) {
        final o = _project(p, size);
        if (o == null) continue;
        _fillPaint.color = Colors.black.withValues(alpha: 0.35);
        canvas.drawCircle(Offset(o.dx + 0.7, o.dy + 0.9), 2.0, _fillPaint);
        _fillPaint.color = kitColor;
        canvas.drawCircle(o, 1.85, _fillPaint);
      }
    }

    drawPlayerDots(homeDots, const Color(0xFFEF4444));
    drawPlayerDots(awayDots, const Color(0xFF38BDF8));
    if (centerPt != null) {
      _fillPaint.color = Colors.white;
      canvas.drawCircle(centerPt, 1.5, _fillPaint);
    }
  }

  void _recordStandHitPath(
    Size size,
    StandSide side, {
    required bool isXSide,
    required double sign,
  }) {
    final (_, topQuad) = _StadiumMeshCache._standSectionQuad(
      isXSide: isXSide,
      sign: sign,
      fInner: 0.0,
      fOuter: 1.0,
      yBottom: 1.25,
      yTop: 15.0,
    );
    final projected = <Offset>[];
    for (final p in topQuad) {
      final o = _project(p, size);
      if (o == null) return;
      projected.add(o);
    }
    hitPathsOut[side] = Path()..addPolygon(projected, true);
  }

  void _drawFloatingPin(Canvas canvas, Size size, _PinSpec pin) {
    final isSelected = pin.stand.id == selectedStand.id;
    final accent = pin.stand.accentColor;

    final baseScreen = _project(Vec3(pin.anchor.x, 18.0, pin.anchor.z), size);
    final pinScreen = _project(pin.anchor, size);
    if (pinScreen == null || baseScreen == null) return;

    _strokePaint
      ..color = isSelected
          ? Colors.white.withValues(alpha: 0.9)
          : accent.withValues(alpha: 0.65)
      ..strokeWidth = isSelected ? 1.6 : 1.0;
    canvas.drawLine(baseScreen, pinScreen, _strokePaint);

    _fillPaint.color = isSelected ? Colors.white : accent;
    canvas.drawCircle(baseScreen, isSelected ? 3.5 : 2.2, _fillPaint);

    final shortPrice = _formatCompactIdr(pin.stand.priceIdr);
    final labelText = isSelected
        ? '${pin.stand.shortCode} • $shortPrice'
        : shortPrice;

    final tp = TextPainter(
      text: TextSpan(
        text: labelText,
        style: TextStyle(
          color: isSelected ? const Color(0xFF060A13) : Colors.white,
          fontSize: isSelected ? 10.5 : 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final rect = Rect.fromCenter(
      center: pinScreen,
      width: tp.width + 16,
      height: tp.height + 8,
    );
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(999));

    if (isSelected) {
      _fillPaint.color = accent.withValues(alpha: 0.35);
      canvas.drawRRect(rrect.inflate(2.5), _fillPaint);
    }

    _fillPaint.color = isSelected
        ? Colors.white
        : const Color(0xFF0F172A).withValues(alpha: 0.88);
    canvas.drawRRect(rrect, _fillPaint);

    _strokePaint
      ..color = isSelected ? accent : accent.withValues(alpha: 0.65)
      ..strokeWidth = isSelected ? 1.6 : 1.0;
    canvas.drawRRect(rrect, _strokePaint);

    tp.paint(
      canvas,
      Offset(pinScreen.dx - tp.width / 2, pinScreen.dy - tp.height / 2),
    );

    pillRectsOut[pin.stand.side] = rect;
  }

  String _formatCompactIdr(int amount) {
    if (amount >= 1000000) {
      final jt = amount / 1000000;
      return 'Rp ${jt.toStringAsFixed(jt % 1 == 0 ? 0 : 2)}jt';
    }
    return 'Rp ${(amount / 1000).round()}rb';
  }

  @override
  bool shouldRepaint(covariant _StadiumOverviewPainter oldDelegate) {
    return oldDelegate.stadiumId != stadiumId ||
        oldDelegate.introAnimation != introAnimation ||
        oldDelegate.rot != rot ||
        oldDelegate.zoom != zoom ||
        oldDelegate.verticalCenterFraction != verticalCenterFraction ||
        oldDelegate.selectedStand.id != selectedStand.id ||
        oldDelegate.daylightFactor != daylightFactor ||
        oldDelegate.roofOpacity != roofOpacity ||
        oldDelegate.ledRingIntensity != ledRingIntensity ||
        oldDelegate.showPins != showPins ||
        oldDelegate.showFireworks != showFireworks ||
        oldDelegate.animationProgress != animationProgress;
  }
}
