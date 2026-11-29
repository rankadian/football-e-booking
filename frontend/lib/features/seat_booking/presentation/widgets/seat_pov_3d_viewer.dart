import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/stadium_models.dart';
import 'stadium_3d_mesh.dart';

/// Immutable camera orientation state used to drive high-FPS repaints without
/// triggering full widget rebuilds while dragging or zooming.
class PovCameraPose {
  final double yaw;
  final double pitch;
  final double fovDegrees;

  const PovCameraPose({
    required this.yaw,
    required this.pitch,
    required this.fovDegrees,
  });
}

/// Reusable 3D Stadium POV Canvas used by both fullscreen [SeatPov3DViewer]
/// and the embedded "View from your seat" mini preview card.
class StadiumPovCanvas extends StatelessWidget {
  final SeatPosition3D camPos;
  final double yaw;
  final double pitch;
  final double fovDegrees;
  final StandSide currentStandSide;
  final SeatEntity currentSeat;
  final List<SeatEntity> standSeats;
  final MatchInfo? match;
  final bool isDaylight;
  final ValueListenable<PovCameraPose>? poseListenable;

  const StadiumPovCanvas({
    super.key,
    required this.camPos,
    required this.yaw,
    required this.pitch,
    required this.fovDegrees,
    required this.currentStandSide,
    required this.currentSeat,
    this.standSeats = const [],
    this.match,
    this.isDaylight = false,
    this.poseListenable,
  });

  /// Builds a column-major 4x4 projective homography mapping 2D virtual plane
  /// coordinates `[0..panelW] x [0..panelH]` directly onto 3D screen space so
  /// flat videotron graphics rotate, tilt, and zoom 1-to-1 with world geometry.
  static Float64List? computePlaneProjectiveMatrix({
    required SeatPosition3D camPos,
    required double yaw,
    required double pitch,
    required double focal,
    required double halfW,
    required double halfH,
    required double originX,
    required double originY,
    required double originZ,
    required double uVecX,
    required double uVecY,
    required double uVecZ,
    required double vVecX,
    required double vVecY,
    required double vVecZ,
    required double panelW,
    required double panelH,
    double nearZ = 1.5,
  }) {
    if (panelW <= 0 || panelH <= 0 || focal <= 0) return null;
    final cosY = math.cos(yaw);
    final sinY = math.sin(yaw);
    final cosP = math.cos(pitch);
    final sinP = math.sin(pitch);

    ({double x, double y, double z}) camVec(
      double x,
      double y,
      double z, {
      required bool translate,
    }) {
      final dx = translate ? x - camPos.x : x;
      final dy = translate ? y - camPos.y : y;
      final dz = translate ? z - camPos.z : z;
      final x1 = -dx * cosY + dz * sinY;
      final z1 = dx * sinY + dz * cosY;
      final y2 = dy * cosP - z1 * sinP;
      final z2 = dy * sinP + z1 * cosP;
      return (x: x1, y: y2, z: z2);
    }

    final c0 = camVec(originX, originY, originZ, translate: true);
    final cUspan = camVec(uVecX, uVecY, uVecZ, translate: false);
    final cVspan = camVec(vVecX, vVecY, vVecZ, translate: false);

    final z00 = c0.z;
    final z10 = c0.z + cUspan.z;
    final z11 = c0.z + cUspan.z + cVspan.z;
    final z01 = c0.z + cVspan.z;
    if (math.min(math.min(z00, z10), math.min(z11, z01)) < nearZ) {
      return null;
    }

    final ux = cUspan.x / panelW;
    final uy = cUspan.y / panelW;
    final uz = cUspan.z / panelW;
    final vx = cVspan.x / panelH;
    final vy = cVspan.y / panelH;
    final vz = cVspan.z / panelH;

    final invZ0 = 1.0 / c0.z;
    final m0 = (halfW * uz + focal * ux) * invZ0;
    final m1 = (halfH * uz - focal * uy) * invZ0;
    final m3 = uz * invZ0;
    final m4 = (halfW * vz + focal * vx) * invZ0;
    final m5 = (halfH * vz - focal * vy) * invZ0;
    final m7 = vz * invZ0;
    final m12 = (halfW * c0.z + focal * c0.x) * invZ0;
    final m13 = (halfH * c0.z - focal * c0.y) * invZ0;

    final det =
        m0 * (m5 - m13 * m7) - m4 * (m1 - m13 * m3) + m12 * (m1 * m7 - m5 * m3);
    if (!det.isFinite || det.abs() < 1e-8) {
      return null;
    }

    final out = Float64List(16);
    out[0] = m0;
    out[1] = m1;
    out[3] = m3;
    out[4] = m4;
    out[5] = m5;
    out[7] = m7;
    out[10] = 1.0;
    out[12] = m12;
    out[13] = m13;
    out[15] = 1.0;
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        isComplex: true,
        willChange: poseListenable != null,
        painter: _StadiumPovPainter(
          camPos: camPos,
          yaw: yaw,
          pitch: pitch,
          fovDegrees: fovDegrees,
          currentStandSide: currentStandSide,
          currentSeat: currentSeat,
          standSeats: standSeats,
          match: match,
          isDaylight: isDaylight,
          poseListenable: poseListenable,
        ),
      ),
    );
  }
}

class SeatPov3DViewer extends StatefulWidget {
  final StadiumStand stand;
  final SeatEntity initialSeat;
  final MatchInfo? match;
  final List<SeatEntity> standSeats;
  final bool initialDaylight;
  final ValueChanged<bool>? onDaylightChanged;
  final SeatEntity? Function(SeatEntity current, {int dRow, int dCol})
  onStepSeat;
  final String? Function(SeatEntity seat) onSelectSeat;

  const SeatPov3DViewer({
    super.key,
    required this.stand,
    required this.initialSeat,
    this.match,
    this.standSeats = const [],
    this.initialDaylight = true,
    this.onDaylightChanged,
    required this.onStepSeat,
    required this.onSelectSeat,
  });

  @override
  State<SeatPov3DViewer> createState() => _SeatPov3DViewerState();
}

class _SeatPov3DViewerState extends State<SeatPov3DViewer>
    with SingleTickerProviderStateMixin {
  static const double _minPitch = -0.82;
  static const double _maxPitch = 0.78;

  late SeatEntity _currentSeat;
  late double _yaw;
  late double _pitch;
  double _fovDegrees = 70.0;
  late bool _isDaylight;

  late final ValueNotifier<PovCameraPose> _poseNotifier;

  // Smooth inertia & gyro/parallax tilt offsets
  late final AnimationController _ticker;
  double _velYaw = 0;
  double _velPitch = 0;
  bool _gyroMode = false;
  double _gyroOffsetYaw = 0;
  double _gyroOffsetPitch = 0;
  double _targetGyroYaw = 0;
  double _targetGyroPitch = 0;

  @override
  void initState() {
    super.initState();
    _isDaylight = widget.initialDaylight;
    _currentSeat = widget.initialSeat;
    _poseNotifier = ValueNotifier(
      const PovCameraPose(yaw: 0, pitch: 0, fovDegrees: 70.0),
    );
    _aimAtTarget(0, 0, 0);

    _ticker =
        AnimationController(vsync: this, duration: const Duration(days: 1))
          ..addListener(() {
            bool changed = false;

            if (_velYaw.abs() > 0.0001 || _velPitch.abs() > 0.0001) {
              _yaw += _velYaw;
              final nextPitch = _pitch + _velPitch;
              if (nextPitch <= _minPitch || nextPitch >= _maxPitch) {
                _pitch = nextPitch.clamp(_minPitch, _maxPitch);
                _velPitch = 0;
              } else {
                _pitch = nextPitch;
              }
              _velYaw *= 0.90;
              _velPitch *= 0.90;
              changed = true;
            }

            if (_gyroMode) {
              final dy = (_targetGyroYaw - _gyroOffsetYaw) * 0.12;
              final dp = (_targetGyroPitch - _gyroOffsetPitch) * 0.12;
              if (dy.abs() > 0.0002 || dp.abs() > 0.0002) {
                _gyroOffsetYaw += dy;
                _gyroOffsetPitch += dp;
                changed = true;
              }
            } else if (_gyroOffsetYaw.abs() > 0.0002 ||
                _gyroOffsetPitch.abs() > 0.0002) {
              _gyroOffsetYaw *= 0.84;
              _gyroOffsetPitch *= 0.84;
              changed = true;
            }

            if (!changed && !_gyroMode) {
              _ticker.stop();
            }

            if (changed && mounted) {
              _syncPoseNotifier();
            }
          });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _poseNotifier.dispose();
    super.dispose();
  }

  void _syncPoseNotifier() {
    _poseNotifier.value = PovCameraPose(
      yaw: _effectiveYaw,
      pitch: _effectivePitch,
      fovDegrees: _fovDegrees,
    );
  }

  SeatPosition3D get _effectiveEyePos =>
      StadiumTribuneMetrics.eyePositionForSeat(
        _currentSeat,
        widget.stand.side,
        stadiumId: widget.match?.stadiumId ?? 'gbk',
      );

  void _aimAtTarget(double tx, double ty, double tz) {
    final pos = _effectiveEyePos;
    final dx = tx - pos.x;
    final dy = ty - pos.y;
    final dz = tz - pos.z;
    final horizDist = math.sqrt(dx * dx + dz * dz);
    _yaw = math.atan2(dx, dz);
    _pitch = math.atan2(dy, math.max(0.1, horizDist));
    _velYaw = 0;
    _velPitch = 0;
    _syncPoseNotifier();
  }

  void _stepSeat({int dRow = 0, int dCol = 0}) {
    final next = widget.onStepSeat(_currentSeat, dRow: dRow, dCol: dCol);
    if (next == null) return;
    setState(() {
      _currentSeat = next;
      _aimAtTarget(0, 0, 0);
    });
  }

  double get _effectiveYaw => _yaw + _gyroOffsetYaw;
  double get _effectivePitch =>
      (_pitch + _gyroOffsetPitch).clamp(_minPitch, _maxPitch);

  double get _distanceToCenterMeters {
    final p = _effectiveEyePos;
    return math.sqrt(p.x * p.x + p.y * p.y + p.z * p.z);
  }

  int _compassDegreesForYaw(double yaw) {
    // True North (-Z, yaw = pi) = 0 deg; East (+X, yaw = pi/2) = 90 deg.
    final raw = 180.0 - (yaw * 180 / math.pi);
    final norm = ((raw % 360) + 360) % 360;
    return norm.round() % 360;
  }

  String _compassCardinalForDegrees(int d) {
    if (d >= 337 || d < 23) return 'N';
    if (d < 68) return 'NE';
    if (d < 113) return 'E';
    if (d < 158) return 'SE';
    if (d < 203) return 'S';
    if (d < 248) return 'SW';
    if (d < 293) return 'W';
    return 'NW';
  }

  double _pitchCenterAngleDeltaForYaw(double yaw) {
    final pos = _effectiveEyePos;
    final targetYaw = math.atan2(-pos.x, -pos.z);
    var diff = (targetYaw - yaw) % (2 * math.pi);
    if (diff > math.pi) diff -= 2 * math.pi;
    if (diff < -math.pi) diff += 2 * math.pi;
    return diff;
  }

  @override
  Widget build(BuildContext context) {
    final isSelected = _currentSeat.status == SeatStatus.selected;
    final isBlocked =
        _currentSeat.status == SeatStatus.sold ||
        _currentSeat.status == SeatStatus.reserved;

    return Theme(
      data: _isDaylight ? AppTheme.lightTheme : AppTheme.darkTheme,
      child: Builder(
        builder: (themedContext) {
          final p = AppTheme.of(themedContext);
          return Scaffold(
            backgroundColor: _isDaylight
                ? const Color(0xFF87CEEB)
                : const Color(0xFF030712),
            body: Stack(
              children: [
                // 1. Fullscreen 360° Interactive Stadium POV Panorama (zero widget rebuilds during pan)
                MouseRegion(
                  onHover: (event) {
                    if (!_gyroMode) return;
                    final size = MediaQuery.of(themedContext).size;
                    final nx = (event.position.dx / size.width - 0.5) * 2;
                    final ny = (event.position.dy / size.height - 0.5) * 2;
                    _targetGyroYaw = nx * 0.42;
                    _targetGyroPitch = -ny * 0.25;
                  },
                  child: Listener(
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent) {
                        _fovDegrees =
                            (_fovDegrees + event.scrollDelta.dy * 0.04).clamp(
                              28.0,
                              84.0,
                            );
                        _syncPoseNotifier();
                      }
                    },
                    child: GestureDetector(
                      onPanStart: (_) {
                        _velYaw = 0;
                        _velPitch = 0;
                      },
                      onPanUpdate: (details) {
                        _yaw += details.delta.dx * 0.0055;
                        _pitch = (_pitch + details.delta.dy * 0.0045).clamp(
                          _minPitch,
                          _maxPitch,
                        );
                        _syncPoseNotifier();
                      },
                      onPanEnd: (details) {
                        final vx = details.velocity.pixelsPerSecond.dx;
                        final vy = details.velocity.pixelsPerSecond.dy;
                        _velYaw = (vx * 0.000045).clamp(-0.045, 0.045);
                        _velPitch = (vy * 0.000035).clamp(-0.035, 0.035);
                        if (_velYaw.abs() > 0.0001 ||
                            _velPitch.abs() > 0.0001) {
                          if (!_ticker.isAnimating) {
                            _ticker.repeat();
                          }
                        }
                      },
                      child: StadiumPovCanvas(
                        camPos: _effectiveEyePos,
                        yaw: _effectiveYaw,
                        pitch: _effectivePitch,
                        fovDegrees: _fovDegrees,
                        currentStandSide: widget.stand.side,
                        currentSeat: _currentSeat,
                        standSeats: widget.standSeats,
                        match: widget.match,
                        isDaylight: _isDaylight,
                        poseListenable: _poseNotifier,
                      ),
                    ),
                  ),
                ),

                // 2. Top HUD: Back button, Seat badge, Day/Night & Gyro toggles + Compass
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            IconButton.filled(
                              style: IconButton.styleFrom(
                                backgroundColor: p.surfaceOverlay,
                                side: BorderSide(color: p.border),
                              ),
                              onPressed: () =>
                                  Navigator.of(themedContext).pop(),
                              icon: Icon(
                                Icons.arrow_back,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: p.surfaceOverlay,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: p.border),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: p.readableCategory(
                                          widget.stand.accentColor,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            'POV Kursi ${_currentSeat.displayCode} • ${widget.stand.shortCode} (360°)',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                          Text(
                                            '${_currentSeat.tierLabel} • Jarak ${_distanceToCenterMeters.toStringAsFixed(0)} m • Tinggi ${_effectiveEyePos.y.toStringAsFixed(1)} m',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: p.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Tooltip(
                              message: _isDaylight
                                  ? 'Mode Malam (Floodlight)'
                                  : 'Mode Siang (Daylight)',
                              child: InkWell(
                                key: const ValueKey('pov_daylight_toggle'),
                                onTap: () {
                                  setState(() => _isDaylight = !_isDaylight);
                                  widget.onDaylightChanged?.call(_isDaylight);
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: p.surfaceOverlay,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _isDaylight ? p.vipGold : p.border,
                                    ),
                                  ),
                                  child: Icon(
                                    _isDaylight
                                        ? Icons.wb_sunny
                                        : Icons.nightlight_round,
                                    size: 16,
                                    color: _isDaylight
                                        ? p.vipGold
                                        : p.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Tooltip(
                              message: _gyroMode
                                  ? 'Gyro / Parallax Aktif'
                                  : 'Aktifkan Mode Gyro / Parallax',
                              child: InkWell(
                                onTap: () {
                                  setState(() {
                                    _gyroMode = !_gyroMode;
                                    if (_gyroMode) {
                                      if (!_ticker.isAnimating) {
                                        _ticker.repeat();
                                      }
                                    } else {
                                      _targetGyroYaw = 0;
                                      _targetGyroPitch = 0;
                                    }
                                  });
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _gyroMode
                                        ? p.accent.withValues(
                                            alpha: p.isDark ? 0.24 : 0.14,
                                          )
                                        : p.surfaceOverlay,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _gyroMode ? p.accent : p.border,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.screen_rotation_alt,
                                        size: 16,
                                        color: _gyroMode
                                            ? p.accent
                                            : p.textPrimary,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        'Gyro',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: _gyroMode
                                              ? p.accent
                                              : p.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ValueListenableBuilder<PovCameraPose>(
                          valueListenable: _poseNotifier,
                          builder: (context, pose, _) {
                            final deg = _compassDegreesForYaw(pose.yaw);
                            final cardinal = _compassCardinalForDegrees(deg);
                            final pitchDelta = _pitchCenterAngleDeltaForYaw(
                              pose.yaw,
                            );
                            final lookingAway = pitchDelta.abs() > 0.78;
                            return Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.surfaceOverlay,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: p.border),
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.explore_outlined,
                                            size: 14,
                                            color: p.accent,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            '$cardinal • $deg°',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                          if (lookingAway) ...[
                                            const SizedBox(width: 8),
                                            GestureDetector(
                                              onTap: () =>
                                                  _aimAtTarget(0, 0, 0),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: p.primary.withValues(
                                                    alpha: p.isDark
                                                        ? 0.25
                                                        : 0.14,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        999,
                                                      ),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      pitchDelta > 0
                                                          ? Icons.turn_left
                                                          : Icons.turn_right,
                                                      size: 12,
                                                      color: p.primary,
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Text(
                                                      'Ke Lapangan',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: p.primary,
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
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                // 3. Zoom Slider (Right edge)
                Positioned(
                  right: 14,
                  top: MediaQuery.of(themedContext).size.height * 0.25,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 6,
                    ),
                    decoration: BoxDecoration(
                      color: p.surfaceOverlay,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.zoom_in, size: 16, color: p.textSecondary),
                        RotatedBox(
                          quarterTurns: 3,
                          child: SizedBox(
                            width: 130,
                            child: ValueListenableBuilder<PovCameraPose>(
                              valueListenable: _poseNotifier,
                              builder: (context, pose, _) => Slider(
                                value: (112 - pose.fovDegrees).clamp(
                                  28.0,
                                  84.0,
                                ),
                                min: 28,
                                max: 84,
                                activeColor: p.accent,
                                inactiveColor: p.border,
                                onChanged: (v) {
                                  _fovDegrees = 112 - v;
                                  _syncPoseNotifier();
                                },
                              ),
                            ),
                          ),
                        ),
                        Icon(Icons.zoom_out, size: 16, color: p.textSecondary),
                      ],
                    ),
                  ),
                ),

                // 4. Bottom Controls: Camera presets + Step Adjacent Seats + Select CTA
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 20,
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _LookChip(
                                label: 'Tengah Lapangan',
                                icon: Icons.center_focus_strong,
                                onTap: () => _aimAtTarget(0, 0, 0),
                              ),
                              const SizedBox(width: 8),
                              _LookChip(
                                label: 'Gawang Utara',
                                icon: Icons.sports_soccer,
                                onTap: () => _aimAtTarget(0, 1.5, -52.5),
                              ),
                              const SizedBox(width: 8),
                              _LookChip(
                                label: 'Gawang Selatan',
                                icon: Icons.sports_soccer,
                                onTap: () => _aimAtTarget(0, 1.5, 52.5),
                              ),
                              const SizedBox(width: 8),
                              _LookChip(
                                label: 'Atap & Lampu',
                                icon: Icons.wb_sunny_outlined,
                                onTap: () => _aimAtTarget(0, 26, 0),
                              ),
                              const SizedBox(width: 8),
                              _LookChip(
                                label: 'Belakang 180°',
                                icon: Icons.threesixty,
                                onTap: () {
                                  _yaw += math.pi;
                                  _velYaw = 0;
                                  _syncPoseNotifier();
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),

                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: p.surface.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: _StepButton(
                                      icon: Icons.arrow_downward,
                                      label: 'Lebih Depan',
                                      onTap:
                                          widget.onStepSeat(
                                                _currentSeat,
                                                dRow: -1,
                                              ) !=
                                              null
                                          ? () => _stepSeat(dRow: -1)
                                          : null,
                                    ),
                                  ),
                                  Expanded(
                                    child: _StepButton(
                                      icon: Icons.arrow_upward,
                                      label: 'Lebih Tinggi',
                                      onTap:
                                          widget.onStepSeat(
                                                _currentSeat,
                                                dRow: 1,
                                              ) !=
                                              null
                                          ? () => _stepSeat(dRow: 1)
                                          : null,
                                    ),
                                  ),
                                  Expanded(
                                    child: _StepButton(
                                      icon: Icons.arrow_back,
                                      label: 'Geser Kiri',
                                      onTap:
                                          widget.onStepSeat(
                                                _currentSeat,
                                                dCol: -1,
                                              ) !=
                                              null
                                          ? () => _stepSeat(dCol: -1)
                                          : null,
                                    ),
                                  ),
                                  Expanded(
                                    child: _StepButton(
                                      icon: Icons.arrow_forward,
                                      label: 'Geser Kanan',
                                      onTap:
                                          widget.onStepSeat(
                                                _currentSeat,
                                                dCol: 1,
                                              ) !=
                                              null
                                          ? () => _stepSeat(dCol: 1)
                                          : null,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                height: 46,
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: isSelected
                                        ? p.surfaceElevated
                                        : (isBlocked
                                              ? p.occupied
                                              : p.primaryFill),
                                    foregroundColor: isSelected
                                        ? p.textPrimary
                                        : (isBlocked
                                              ? p.textSecondary
                                              : p.onPrimaryFill),
                                    side: isSelected
                                        ? BorderSide(color: p.border)
                                        : null,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: isBlocked
                                      ? null
                                      : () {
                                          final err = widget.onSelectSeat(
                                            _currentSeat,
                                          );
                                          if (err != null) {
                                            ScaffoldMessenger.of(
                                              themedContext,
                                            ).showSnackBar(
                                              SnackBar(content: Text(err)),
                                            );
                                            return;
                                          }
                                          setState(() {
                                            _currentSeat = _currentSeat
                                                .copyWith(
                                                  status: SeatStatus.selected,
                                                );
                                          });
                                          Navigator.of(themedContext).pop();
                                        },
                                  icon: Icon(
                                    isSelected
                                        ? Icons.check_circle
                                        : (isBlocked
                                              ? Icons.lock
                                              : Icons.event_seat),
                                  ),
                                  label: Text(
                                    isSelected
                                        ? 'Kursi ${_currentSeat.displayCode} Sudah Dipilih'
                                        : (isBlocked
                                              ? 'Kursi Tidak Tersedia'
                                              : 'Pilih Kursi ${_currentSeat.displayCode}'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LookChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _LookChip({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return ActionChip(
      backgroundColor: p.surfaceOverlay,
      side: BorderSide(color: p.border),
      avatar: Icon(icon, size: 15, color: p.accent),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
        ),
      ),
      onPressed: onTap,
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _StepButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final enabled = onTap != null;
    final disabledColor = p.textMuted.withValues(alpha: 0.45);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: enabled ? p.accent : disabledColor),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10,
                  color: enabled ? p.textPrimary : disabledColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _P3 {
  final double x, y, z;
  const _P3(this.x, this.y, this.z);
}

class _BakedAisleData {
  final double ax;
  final List<SolidFace3D> facesEyeBelow;
  final List<SolidFace3D> facesEyeAbove;
  final List<SolidFace3D> facesSorted;
  final Vec3 badgePos;
  final String rowLabel;

  const _BakedAisleData({
    required this.ax,
    required this.facesEyeBelow,
    required this.facesEyeAbove,
    required this.facesSorted,
    required this.badgePos,
    required this.rowLabel,
  });
}

class _BakedRowItem {
  final double lat;
  final double cx;
  final double cy;
  final double cz;
  final bool isHandrail;
  final int? seatNumber;
  final Color labelColor;
  final Vec3? labelPos;
  final List<SolidFace3D> highFaces;
  final List<SolidFace3D> farFaces;

  const _BakedRowItem({
    required this.lat,
    required this.cx,
    required this.cy,
    required this.cz,
    required this.isHandrail,
    required this.seatNumber,
    this.labelColor = Colors.white,
    required this.labelPos,
    required this.highFaces,
    required this.farFaces,
  });
}

class _BakedRowData {
  final int rowIndex;
  final double floorY;
  final double minSetback;
  final double maxSetback;
  final List<SolidFace3D> wingWalls;
  final List<SolidFace3D> seatingRisersAndNosing;
  final List<SolidFace3D> seatingTreads;
  final List<SolidFace3D> seatingRailBeam;
  final List<_BakedAisleData> aisles;
  final List<_BakedRowItem> sortedItems;

  const _BakedRowData({
    required this.rowIndex,
    required this.floorY,
    required this.minSetback,
    required this.maxSetback,
    required this.wingWalls,
    required this.seatingRisersAndNosing,
    required this.seatingTreads,
    required this.seatingRailBeam,
    required this.aisles,
    required this.sortedItems,
  });
}

class _CachedTextPainterPool {
  static final Map<String, TextPainter> _pool = {};

  static TextPainter get(
    String text,
    double rawSize,
    Color color,
    FontWeight weight, {
    double letterSpacing = 0.0,
  }) {
    final px = rawSize.round().clamp(6, 40);
    final key = '$text|$px|${color.toARGB32()}|${weight.value}|$letterSpacing';
    final cached = _pool[key];
    if (cached != null) return cached;

    if (_pool.length >= 160) {
      _pool.clear();
    }
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: px.toDouble(),
          fontWeight: weight,
          letterSpacing: letterSpacing,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _pool[key] = tp;
    return tp;
  }
}

class _CachedStadiumScene {
  static final Map<String, _CachedStadiumScene> _cache = {};
  static const Vec3 _sunDir = Vec3(0.42, 0.86, -0.35);

  final List<SolidFace3D> surroundingFaces;
  final List<SolidFace3D> dugoutFaces;
  final List<SolidFace3D> floodlightFaces;
  final List<SolidFace3D> upperCols;
  final List<SolidFace3D> upperTierSteps;
  final List<SolidFace3D> concourseWall;
  final List<SolidFace3D> concourseFloor;
  final List<SolidFace3D> pitchWallAndRail;
  final List<List<_P3>> glassPaneQuads;
  final List<_BakedRowData> rows;

  const _CachedStadiumScene({
    required this.surroundingFaces,
    required this.dugoutFaces,
    required this.floodlightFaces,
    required this.upperCols,
    required this.upperTierSteps,
    required this.concourseWall,
    required this.concourseFloor,
    required this.pitchWallAndRail,
    required this.glassPaneQuads,
    required this.rows,
  });

  static _CachedStadiumScene obtain({
    required String stadiumId,
    required StandSide standSide,
    required SeatEntity currentSeat,
    required SeatPosition3D eyePos,
    required List<SeatEntity> standSeats,
    required bool isDaylight,
  }) {
    final spec = StadiumArchitectureSpec.forStadium(stadiumId);
    int statusHash = 17;
    for (final s in standSeats) {
      statusHash = (statusHash * 31 + s.status.index) & 0x3fffffff;
    }
    final key =
        '${spec.stadiumId}|${standSide.name}|${currentSeat.id}|${isDaylight ? 1 : 0}|$statusHash';
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit;
    }
    if (_cache.length >= 4) {
      _cache.remove(_cache.keys.first);
    }
    final built = _build(
      spec: spec,
      standSide: standSide,
      currentSeat: currentSeat,
      eyePos: eyePos,
      standSeats: standSeats,
      isDaylight: isDaylight,
    );
    _cache[key] = built;
    return built;
  }

  static bool _isEW(StandSide side) =>
      side == StandSide.west || side == StandSide.east;

  static double _halfSpan(StandSide side) =>
      StadiumTribuneMetrics.halfSpanForSide(side);

  static List<double> _aisles(StandSide side) =>
      StadiumTribuneMetrics.aislesForSide(side);

  static double _lateralOf(StandSide side, double x, double z) {
    switch (side) {
      case StandSide.west:
        return z;
      case StandSide.east:
        return -z;
      case StandSide.north:
        return -x;
      case StandSide.south:
        return x;
    }
  }

  static Vec3 _standVec(
    StandSide side,
    double setback,
    double y,
    double lateral,
  ) {
    switch (side) {
      case StandSide.west:
        return Vec3(-(34.0 + setback), y, lateral);
      case StandSide.east:
        return Vec3(34.0 + setback, y, -lateral);
      case StandSide.north:
        return Vec3(-lateral, y, -(52.5 + setback));
      case StandSide.south:
        return Vec3(lateral, y, 52.5 + setback);
    }
  }

  static _P3 _standP3(
    StandSide side,
    double setback,
    double y,
    double lateral,
  ) {
    switch (side) {
      case StandSide.west:
        return _P3(-(34.0 + setback), y, lateral);
      case StandSide.east:
        return _P3(34.0 + setback, y, -lateral);
      case StandSide.north:
        return _P3(-lateral, y, -(52.5 + setback));
      case StandSide.south:
        return _P3(lateral, y, 52.5 + setback);
    }
  }

  static Vec3 _frontDir(StandSide side) {
    switch (side) {
      case StandSide.west:
        return const Vec3(1, 0, 0);
      case StandSide.east:
        return const Vec3(-1, 0, 0);
      case StandSide.north:
        return const Vec3(0, 0, 1);
      case StandSide.south:
        return const Vec3(0, 0, -1);
    }
  }

  static Vec3 _rightDir(StandSide side) {
    switch (side) {
      case StandSide.west:
        return const Vec3(0, 0, 1);
      case StandSide.east:
        return const Vec3(0, 0, -1);
      case StandSide.north:
        return const Vec3(-1, 0, 0);
      case StandSide.south:
        return const Vec3(1, 0, 0);
    }
  }

  static void _addQuadFace(
    List<SolidFace3D> out,
    Vec3 p0,
    Vec3 p1,
    Vec3 p2,
    Vec3 p3,
    Color baseColor, {
    Color? strokeColor,
    double strokeWidth = 0.5,
    double ambient = 0.44,
  }) {
    final normal = (p1 - p0).cross(p2 - p0).normalized;
    out.add(
      SolidFace3D(
        vertices: [p0, p1, p2, p3],
        color: shadeFaceColor(
          baseColor,
          normal,
          lightDir: _sunDir,
          ambient: ambient,
        ),
        strokeColor: strokeColor,
        strokeWidth: strokeWidth,
      ),
    );
  }

  static List<({double l0, double l1, bool isAisle, double? aisleCenter})>
  _buildLateralSegments(double halfSpan, List<double> aisles, double camLat) {
    const aisleHalf = 0.85;
    final segments =
        <({double l0, double l1, bool isAisle, double? aisleCenter})>[];

    void addSeatSpan(double start, double end) {
      if (end - start < 0.05) return;
      double cursor = start;
      while (cursor < end - 0.01) {
        final mid = (cursor + end) * 0.5;
        final maxStep = (mid - camLat).abs() < 26.0 ? 3.2 : 6.4;
        final next = math.min(end, cursor + maxStep);
        segments.add((l0: cursor, l1: next, isAisle: false, aisleCenter: null));
        cursor = next;
      }
    }

    double prev = -halfSpan;
    for (final ax in aisles) {
      final aStart = math.max(-halfSpan, ax - aisleHalf);
      final aEnd = math.min(halfSpan, ax + aisleHalf);
      addSeatSpan(prev, aStart);
      segments.add((l0: aStart, l1: aEnd, isAisle: true, aisleCenter: ax));
      prev = aEnd;
    }
    addSeatSpan(prev, halfSpan);
    return segments;
  }

  static _CachedStadiumScene _build({
    required StadiumArchitectureSpec spec,
    required StandSide standSide,
    required SeatEntity currentSeat,
    required SeatPosition3D eyePos,
    required List<SeatEntity> standSeats,
    required bool isDaylight,
  }) {
    final surroundingFaces = _buildSurroundingFaces(
      spec: spec,
      standSide: standSide,
      isDaylight: isDaylight,
    );
    final dugoutFaces = _buildDugoutFaces(spec: spec);
    final floodlightFaces = _buildFloodlightFaces(
      spec: spec,
      isDaylight: isDaylight,
    );

    final isEW = _isEW(standSide);
    final halfSpan = _halfSpan(standSide);
    final aisles = _aisles(standSide);
    final camLat = _lateralOf(standSide, eyePos.x, eyePos.z);
    final rCam = currentSeat.rowIndex.clamp(0, 7);
    final segments = _buildLateralSegments(halfSpan, aisles, camLat);
    final fDir = _frontDir(standSide);
    final rDir = _rightDir(standSide);

    final treadColor = isDaylight
        ? const Color(0xFF64748B)
        : const Color(0xFF283548);
    final noseColor = isDaylight
        ? const Color(0xFF94A3B8)
        : const Color(0xFF3B4A62);
    final riserColor = isDaylight
        ? const Color(0xFF334155)
        : const Color(0xFF0F172A);
    final wallColor = isDaylight
        ? const Color(0xFF475569)
        : const Color(0xFF172033);
    final beamColor = isDaylight
        ? const Color(0xFF1E293B)
        : const Color(0xFF0B1220);
    final stairTreadColor = isDaylight
        ? const Color(0xFF78869B)
        : const Color(0xFF334155);
    final handrailMetal = isDaylight
        ? const Color(0xFFE2E8F0)
        : const Color(0xFF94A3B8);
    final handrailPost = isDaylight
        ? const Color(0xFF64748B)
        : const Color(0xFF475569);

    final prox = spec.frontProximityOffset;
    final maxBack = (isEW ? 31.5 : 30.0) + prox;
    final concourseFront = 19.875 + prox;
    final concourseBack = 23.60 + prox;
    final concourseY = StadiumTribuneMetrics.floorYForRow(7);
    final upperStepRise = isEW ? 2.1 : 1.75;

    final upperCols = <SolidFace3D>[];
    final colLats = isEW
        ? const [-46.0, -30.0, -14.0, 14.0, 30.0, 46.0]
        : const [-34.0, -22.0, 22.0, 34.0];
    for (final cx in colLats) {
      appendOrientedBox(
        upperCols,
        origin: _standVec(standSide, maxBack - 0.85, 0.0, cx),
        frontDir: fDir,
        rightDir: rDir,
        frontStart: -0.45,
        frontEnd: 0.45,
        rightStart: -0.45,
        rightEnd: 0.45,
        yBottom: 11.4 + 4 * upperStepRise - 0.5,
        yTop: spec.threeTierBowl ? 27.6 : 24.4,
        topColor: const Color(0xFF334155),
        sideColor: const Color(0xFF1E293B),
        lightDir: _sunDir,
      );
    }

    final upperTierSteps = <SolidFace3D>[];
    final upperSteps = spec.threeTierBowl ? 5 : 4;
    for (int t = upperSteps - 1; t >= 0; t--) {
      final f0 = concourseBack + (maxBack - concourseBack) * (t / upperSteps);
      final f1 =
          concourseBack + (maxBack - concourseBack) * ((t + 1) / upperSteps);
      final yBot = t == 0 ? concourseY + 2.4 : 11.4 + t * upperStepRise;
      final yTop = 11.4 + (t + 1) * upperStepRise;
      for (int b = 0; b < 12; b++) {
        final l0 = -halfSpan + (halfSpan * 2) * (b / 12);
        final l1 = -halfSpan + (halfSpan * 2) * ((b + 1) / 12);
        final tierStepCol = spec.seatMosaicColor(
          segmentIndex: b,
          stepIndex: t,
          isDaylight: isDaylight,
        );
        _addQuadFace(
          upperTierSteps,
          _standVec(standSide, f0, yTop, l0),
          _standVec(standSide, f0, yTop, l1),
          _standVec(standSide, f1, yTop, l1),
          _standVec(standSide, f1, yTop, l0),
          tierStepCol,
          strokeColor: Colors.white.withValues(alpha: 0.12),
        );
        _addQuadFace(
          upperTierSteps,
          _standVec(standSide, f0, yBot, l0),
          _standVec(standSide, f0, yBot, l1),
          _standVec(standSide, f0, yTop, l1),
          _standVec(standSide, f0, yTop, l0),
          riserColor,
          ambient: 0.36,
        );
      }
    }

    final concourseWall = <SolidFace3D>[];
    final concourseFloor = <SolidFace3D>[];
    double prevVom = -halfSpan;
    final vomSegments = <({double l0, double l1, bool isTunnel})>[];
    for (final ax in aisles) {
      final t0 = math.max(-halfSpan, ax - 1.35);
      final t1 = math.min(halfSpan, ax + 1.35);
      vomSegments.add((l0: prevVom, l1: t0, isTunnel: false));
      vomSegments.add((l0: t0, l1: t1, isTunnel: true));
      prevVom = t1;
    }
    vomSegments.add((l0: prevVom, l1: halfSpan, isTunnel: false));

    for (final vs in vomSegments) {
      _addQuadFace(
        concourseWall,
        _standVec(standSide, concourseBack - 0.15, concourseY + 2.55, vs.l0),
        _standVec(standSide, concourseBack - 0.15, concourseY + 2.55, vs.l1),
        _standVec(standSide, concourseBack - 0.15, concourseY + 3.25, vs.l1),
        _standVec(standSide, concourseBack - 0.15, concourseY + 3.25, vs.l0),
        spec.mezzanineAccentColor,
      );
      if (vs.isTunnel) {
        _addQuadFace(
          concourseWall,
          _standVec(standSide, concourseBack + 1.8, concourseY, vs.l0),
          _standVec(standSide, concourseBack + 1.8, concourseY, vs.l1),
          _standVec(standSide, concourseBack + 1.8, concourseY + 2.55, vs.l1),
          _standVec(standSide, concourseBack + 1.8, concourseY + 2.55, vs.l0),
          const Color(0xFF020617),
          ambient: 0.25,
        );
        for (final edge in [vs.l0, vs.l1]) {
          _addQuadFace(
            concourseWall,
            _standVec(standSide, concourseBack, concourseY, edge),
            _standVec(standSide, concourseBack + 1.8, concourseY, edge),
            _standVec(standSide, concourseBack + 1.8, concourseY + 2.55, edge),
            _standVec(standSide, concourseBack, concourseY + 2.55, edge),
            riserColor,
          );
        }
      } else {
        _addQuadFace(
          concourseWall,
          _standVec(standSide, concourseBack, concourseY, vs.l0),
          _standVec(standSide, concourseBack, concourseY, vs.l1),
          _standVec(standSide, concourseBack, concourseY + 2.55, vs.l1),
          _standVec(standSide, concourseBack, concourseY + 2.55, vs.l0),
          wallColor,
        );
      }
      _addQuadFace(
        concourseFloor,
        _standVec(standSide, concourseFront, concourseY, vs.l0),
        _standVec(standSide, concourseFront, concourseY, vs.l1),
        _standVec(standSide, concourseBack, concourseY, vs.l1),
        _standVec(standSide, concourseBack, concourseY, vs.l0),
        treadColor,
        strokeColor: Colors.white.withValues(alpha: 0.10),
      );
    }

    final railSetback = StadiumTribuneMetrics.baseFrontSetbackFor(
      spec.stadiumId,
    );
    const floorA = StadiumTribuneMetrics.frontPitchWallHeight;
    final pitchWallAndRail = <SolidFace3D>[];
    final glassPaneQuads = <List<_P3>>[];
    for (final seg in segments) {
      _addQuadFace(
        pitchWallAndRail,
        _standVec(standSide, railSetback - 0.12, 0.0, seg.l0),
        _standVec(standSide, railSetback - 0.12, 0.0, seg.l1),
        _standVec(standSide, railSetback - 0.12, floorA, seg.l1),
        _standVec(standSide, railSetback - 0.12, floorA, seg.l0),
        wallColor,
      );
      appendSolidPrism(
        pitchWallAndRail,
        bottom: [
          _standVec(standSide, railSetback - 0.08, floorA + 0.68, seg.l0),
          _standVec(standSide, railSetback - 0.08, floorA + 0.68, seg.l1),
          _standVec(standSide, railSetback + 0.06, floorA + 0.68, seg.l1),
          _standVec(standSide, railSetback + 0.06, floorA + 0.68, seg.l0),
        ],
        top: [
          _standVec(standSide, railSetback - 0.08, floorA + 0.77, seg.l0),
          _standVec(standSide, railSetback - 0.08, floorA + 0.77, seg.l1),
          _standVec(standSide, railSetback + 0.06, floorA + 0.77, seg.l1),
          _standVec(standSide, railSetback + 0.06, floorA + 0.77, seg.l0),
        ],
        topColor: const Color(0xFFCBD5E1),
        sideColor: noseColor,
        includeBottom: true,
        lightDir: _sunDir,
      );
      glassPaneQuads.add([
        _standP3(standSide, railSetback, floorA, seg.l0),
        _standP3(standSide, railSetback, floorA, seg.l1),
        _standP3(standSide, railSetback, floorA + 0.68, seg.l1),
        _standP3(standSide, railSetback, floorA + 0.68, seg.l0),
      ]);
    }
    for (double lat = -halfSpan; lat <= halfSpan; lat += 6.0) {
      appendOrientedBox(
        pitchWallAndRail,
        origin: _standVec(standSide, railSetback, floorA, lat),
        frontDir: fDir,
        rightDir: rDir,
        frontStart: -0.05,
        frontEnd: 0.05,
        rightStart: -0.05,
        rightEnd: 0.05,
        yBottom: 0.0,
        yTop: 0.68,
        topColor: const Color(0xFF94A3B8),
        sideColor: const Color(0xFF475569),
        lightDir: _sunDir,
      );
    }

    final seatsByRow = <int, List<SeatEntity>>{};
    for (final s in standSeats) {
      seatsByRow.putIfAbsent(s.rowIndex, () => []).add(s);
    }

    final orderedAisles = List<double>.from(aisles)
      ..sort((a, b) => (b - camLat).abs().compareTo((a - camLat).abs()));

    final rows = <_BakedRowData>[];
    for (int r = 0; r < 8; r++) {
      final fS = StadiumTribuneMetrics.frontSetbackForRow(
        r,
        stadiumId: spec.stadiumId,
      );
      final bS = StadiumTribuneMetrics.backSetbackForRow(
        r,
        stadiumId: spec.stadiumId,
      );
      final seatS = StadiumTribuneMetrics.seatSetbackForRow(
        r,
        stadiumId: spec.stadiumId,
      );
      final floorY = StadiumTribuneMetrics.floorYForRow(r);
      final prevY = r == 0 ? 0.0 : StadiumTribuneMetrics.floorYForRow(r - 1);

      final wingWalls = <SolidFace3D>[];
      for (final sideSign in [-1.0, 1.0]) {
        final lIn = sideSign * halfSpan;
        final lOut = sideSign * (halfSpan + 0.65);
        appendSolidPrism(
          wingWalls,
          bottom: [
            _standVec(standSide, fS, prevY, math.min(lIn, lOut)),
            _standVec(standSide, fS, prevY, math.max(lIn, lOut)),
            _standVec(standSide, bS, prevY, math.max(lIn, lOut)),
            _standVec(standSide, bS, prevY, math.min(lIn, lOut)),
          ],
          top: [
            _standVec(standSide, fS, floorY + 0.85, math.min(lIn, lOut)),
            _standVec(standSide, fS, floorY + 0.85, math.max(lIn, lOut)),
            _standVec(standSide, bS, floorY + 0.85, math.max(lIn, lOut)),
            _standVec(standSide, bS, floorY + 0.85, math.min(lIn, lOut)),
          ],
          topColor: noseColor,
          sideColor: wallColor,
          lightDir: _sunDir,
        );
      }

      final seatingRisersAndNosing = <SolidFace3D>[];
      final seatingTreads = <SolidFace3D>[];
      final seatingRailBeam = <SolidFace3D>[];
      for (final seg in segments) {
        if (seg.isAisle) continue;
        _addQuadFace(
          seatingRisersAndNosing,
          _standVec(standSide, fS, prevY, seg.l0),
          _standVec(standSide, fS, prevY, seg.l1),
          _standVec(standSide, fS, floorY - 0.10, seg.l1),
          _standVec(standSide, fS, floorY - 0.10, seg.l0),
          riserColor,
          ambient: 0.36,
        );
        appendSolidPrism(
          seatingRisersAndNosing,
          bottom: [
            _standVec(standSide, fS - 0.06, floorY - 0.10, seg.l0),
            _standVec(standSide, fS - 0.06, floorY - 0.10, seg.l1),
            _standVec(standSide, fS, floorY - 0.10, seg.l1),
            _standVec(standSide, fS, floorY - 0.10, seg.l0),
          ],
          top: [
            _standVec(standSide, fS - 0.06, floorY, seg.l0),
            _standVec(standSide, fS - 0.06, floorY, seg.l1),
            _standVec(standSide, fS, floorY, seg.l1),
            _standVec(standSide, fS, floorY, seg.l0),
          ],
          topColor: noseColor,
          sideColor: noseColor,
          includeBottom: true,
          lightDir: _sunDir,
        );
        _addQuadFace(
          seatingTreads,
          _standVec(standSide, fS - 0.06, floorY, seg.l0),
          _standVec(standSide, fS - 0.06, floorY, seg.l1),
          _standVec(standSide, bS, floorY, seg.l1),
          _standVec(standSide, bS, floorY, seg.l0),
          treadColor,
          strokeColor: Colors.white.withValues(alpha: isDaylight ? 0.12 : 0.07),
        );
        appendSolidPrism(
          seatingRailBeam,
          bottom: [
            _standVec(standSide, seatS - 0.14, floorY, seg.l0),
            _standVec(standSide, seatS - 0.14, floorY, seg.l1),
            _standVec(standSide, seatS + 0.14, floorY, seg.l1),
            _standVec(standSide, seatS + 0.14, floorY, seg.l0),
          ],
          top: [
            _standVec(standSide, seatS - 0.14, floorY + 0.04, seg.l0),
            _standVec(standSide, seatS - 0.14, floorY + 0.04, seg.l1),
            _standVec(standSide, seatS + 0.14, floorY + 0.04, seg.l1),
            _standVec(standSide, seatS + 0.14, floorY + 0.04, seg.l0),
          ],
          topColor: beamColor,
          sideColor: beamColor,
          lightDir: _sunDir,
        );
      }

      final bakedAisles = <_BakedAisleData>[];
      for (final ax in orderedAisles) {
        final a0 = ax - 0.85;
        final a1 = ax + 0.85;
        final facesEyeBelow = <SolidFace3D>[];
        final facesEyeAbove = <SolidFace3D>[];
        final facesSorted = <SolidFace3D>[];

        if (r == 0) {
          void addRow0(List<SolidFace3D> out) {
            _addQuadFace(
              out,
              _standVec(standSide, fS, prevY, a0),
              _standVec(standSide, fS, prevY, a1),
              _standVec(standSide, fS, floorY, a1),
              _standVec(standSide, fS, floorY, a0),
              riserColor,
              ambient: 0.36,
            );
            _addQuadFace(
              out,
              _standVec(standSide, fS, floorY, a0),
              _standVec(standSide, fS, floorY, a1),
              _standVec(standSide, bS, floorY, a1),
              _standVec(standSide, bS, floorY, a0),
              stairTreadColor,
            );
          }

          addRow0(facesEyeBelow);
          addRow0(facesEyeAbove);
          addRow0(facesSorted);
        } else {
          final double farCheek = (a0 - camLat).abs() >= (a1 - camLat).abs()
              ? a0
              : a1;
          final double nearCheek = farCheek == a0 ? a1 : a0;

          void populateStair(
            List<SolidFace3D> out,
            List<int> kOrder,
            bool eyeBelow,
          ) {
            _addQuadFace(
              out,
              _standVec(standSide, fS, prevY, farCheek),
              _standVec(standSide, bS, prevY, farCheek),
              _standVec(standSide, bS, floorY, farCheek),
              _standVec(standSide, fS, floorY, farCheek),
              wallColor,
              ambient: 0.36,
            );
            const subSteps = 3;
            for (final k in kOrder) {
              final s0 = fS + (bS - fS) * (k / subSteps);
              final s1 = fS + (bS - fS) * ((k + 1) / subSteps);
              final y0 = prevY + (floorY - prevY) * (k / subSteps);
              final y1 = prevY + (floorY - prevY) * ((k + 1) / subSteps);

              void addRiser() => _addQuadFace(
                out,
                _standVec(standSide, s0, y0, a0),
                _standVec(standSide, s0, y0, a1),
                _standVec(standSide, s0, y1, a1),
                _standVec(standSide, s0, y1, a0),
                riserColor,
                ambient: 0.36,
              );

              void addTread() {
                _addQuadFace(
                  out,
                  _standVec(standSide, s0, y1, a0),
                  _standVec(standSide, s0, y1, a1),
                  _standVec(standSide, s1, y1, a1),
                  _standVec(standSide, s1, y1, a0),
                  stairTreadColor,
                  strokeColor: Colors.white.withValues(alpha: 0.08),
                );
                _addQuadFace(
                  out,
                  _standVec(standSide, s0 - 0.02, y1 + 0.015, a0 + 0.04),
                  _standVec(standSide, s0 - 0.02, y1 + 0.015, a1 - 0.04),
                  _standVec(standSide, s0 + 0.13, y1 + 0.015, a1 - 0.04),
                  _standVec(standSide, s0 + 0.13, y1 + 0.015, a0 + 0.04),
                  const Color(0xFFF59E0B),
                );
              }

              if (eyeBelow && eyePos.y < y1 - 0.01) {
                addTread();
                addRiser();
              } else {
                addRiser();
                addTread();
              }
            }
            _addQuadFace(
              out,
              _standVec(standSide, fS, prevY, nearCheek),
              _standVec(standSide, bS, prevY, nearCheek),
              _standVec(standSide, bS, floorY, nearCheek),
              _standVec(standSide, fS, floorY, nearCheek),
              wallColor,
              ambient: 0.36,
            );
          }

          populateStair(facesEyeBelow, const [2, 1, 0], true);
          populateStair(
            facesEyeAbove,
            r > rCam ? const [2, 1, 0] : const [0, 1, 2],
            false,
          );
          populateStair(facesSorted, const [0, 1, 2], false);
        }

        bakedAisles.add(
          _BakedAisleData(
            ax: ax,
            facesEyeBelow: facesEyeBelow,
            facesEyeAbove: facesEyeAbove,
            facesSorted: facesSorted,
            badgePos: _standVec(standSide, fS + 0.35, floorY + 0.18, a0 - 0.25),
            rowLabel: String.fromCharCode(65 + r),
          ),
        );
      }

      final items = <_BakedRowItem>[];
      if (r >= 1) {
        for (final ax in aisles) {
          final railFaces = <SolidFace3D>[];
          for (final post in [
            (s: fS + 0.28, yBase: prevY + 0.30),
            (s: bS - 0.28, yBase: floorY),
          ]) {
            appendOrientedBox(
              railFaces,
              origin: _standVec(standSide, post.s, post.yBase, ax),
              frontDir: fDir,
              rightDir: rDir,
              frontStart: -0.03,
              frontEnd: 0.03,
              rightStart: -0.03,
              rightEnd: 0.03,
              yBottom: 0.0,
              yTop: 0.88,
              topColor: handrailMetal,
              sideColor: handrailPost,
              lightDir: _sunDir,
            );
          }
          appendSolidPrism(
            railFaces,
            bottom: [
              _standVec(standSide, fS + 0.16, prevY + 1.16, ax - 0.04),
              _standVec(standSide, fS + 0.16, prevY + 1.16, ax + 0.04),
              _standVec(standSide, bS - 0.16, floorY + 0.86, ax + 0.04),
              _standVec(standSide, bS - 0.16, floorY + 0.86, ax - 0.04),
            ],
            top: [
              _standVec(standSide, fS + 0.16, prevY + 1.22, ax - 0.04),
              _standVec(standSide, fS + 0.16, prevY + 1.22, ax + 0.04),
              _standVec(standSide, bS - 0.16, floorY + 0.92, ax + 0.04),
              _standVec(standSide, bS - 0.16, floorY + 0.92, ax - 0.04),
            ],
            topColor: handrailMetal,
            sideColor: handrailPost,
            includeBottom: true,
            lightDir: _sunDir,
          );
          final anchor = _standVec(standSide, seatS, floorY + 0.45, ax);
          items.add(
            _BakedRowItem(
              lat: ax,
              cx: anchor.x,
              cy: anchor.y,
              cz: anchor.z,
              isHandrail: true,
              seatNumber: null,
              labelPos: null,
              highFaces: railFaces,
              farFaces: railFaces,
            ),
          );
        }
      }

      final seatSpan = halfSpan - 1.4;
      final rowEntities = seatsByRow[r] ?? const <SeatEntity>[];

      void addChairUnit({
        required double lat,
        required SeatStatus status,
        int? seatNumber,
        required bool isSelf,
      }) {
        final colors = _chairPalette(
          status,
          isDaylight,
          spec: spec,
          rowIndex: r,
          lateral: lat,
        );
        final floorCenter = _standVec(standSide, seatS, floorY, lat);
        final highFaces = <SolidFace3D>[];
        appendSolidStadiumChair(
          highFaces,
          floorCenter: floorCenter,
          frontDir: fDir,
          rightDir: rDir,
          seatColor: colors.seat,
          cushionColor: colors.cushion,
          shellColor: colors.shell,
          rimHighlight: colors.rim,
          scale: 1.04,
          includeArmrests: true,
          includePedestal: true,
          includeBackrest: !isSelf,
          highDetail: true,
          lightDir: _sunDir,
        );

        final farFaces = <SolidFace3D>[];
        appendSolidStadiumChair(
          farFaces,
          floorCenter: floorCenter,
          frontDir: fDir,
          rightDir: rDir,
          seatColor: colors.seat,
          cushionColor: colors.cushion,
          shellColor: colors.shell,
          rimHighlight: colors.rim,
          scale: 1.04,
          includeArmrests: false,
          includePedestal: false,
          includeBackrest: !isSelf,
          highDetail: false,
          lightDir: _sunDir,
        );

        final labelCol =
            ThemeData.estimateBrightnessForColor(colors.seat) ==
                Brightness.light
            ? const Color(0xFF0F172A)
            : Colors.white;
        final anchor = _standVec(standSide, seatS, floorY + 0.48, lat);
        items.add(
          _BakedRowItem(
            lat: lat,
            cx: anchor.x,
            cy: anchor.y,
            cz: anchor.z,
            isHandrail: false,
            seatNumber: isSelf ? null : seatNumber,
            labelColor: labelCol,
            labelPos: isSelf
                ? null
                : _standVec(standSide, seatS + 0.14, floorY + 0.74, lat),
            highFaces: highFaces,
            farFaces: farFaces,
          ),
        );
      }

      if (rowEntities.length >= 24) {
        // True 1-to-1 seat rendering matching seat selection matrix count & numbers
        for (final ent in rowEntities) {
          final lat = _lateralOf(standSide, ent.position3D.x, ent.position3D.z);
          final bool isSelf = (r == rCam) && ent.id == currentSeat.id;
          addChairUnit(
            lat: lat,
            status: ent.status,
            seatNumber: ent.seatNumber,
            isSelf: isSelf,
          );
        }
      } else {
        // Fallback when connected to legacy reduced-capacity data
        const chairSpacing = 1.25;
        for (double lat = -seatSpan; lat <= seatSpan; lat += chairSpacing) {
          bool inAisle = false;
          for (final ax in aisles) {
            if ((lat - ax).abs() < 1.05) {
              inAisle = true;
              break;
            }
          }
          if (inAisle) continue;

          SeatEntity? matchedEntity;
          double bestDist = 0.68;
          for (final ent in rowEntities) {
            final entLat = _lateralOf(
              standSide,
              ent.position3D.x,
              ent.position3D.z,
            );
            final d = (entLat - lat).abs();
            if (d < bestDist) {
              bestDist = d;
              matchedEntity = ent;
            }
          }

          final bool isSelf =
              (r == rCam) && matchedEntity?.id == currentSeat.id;
          final SeatStatus status;
          if (matchedEntity != null) {
            status = matchedEntity.status;
          } else {
            final hash = ((r * 13 + (lat * 10).round().abs()) % 17);
            status = hash == 0 || hash == 7
                ? SeatStatus.sold
                : SeatStatus.available;
          }

          addChairUnit(
            lat: lat,
            status: status,
            seatNumber: matchedEntity?.seatNumber,
            isSelf: isSelf,
          );
        }
      }

      items.sort(
        (a, b) => (b.lat - camLat).abs().compareTo((a.lat - camLat).abs()),
      );

      rows.add(
        _BakedRowData(
          rowIndex: r,
          floorY: floorY,
          minSetback: fS,
          maxSetback: bS,
          wingWalls: wingWalls,
          seatingRisersAndNosing: seatingRisersAndNosing,
          seatingTreads: seatingTreads,
          seatingRailBeam: seatingRailBeam,
          aisles: bakedAisles,
          sortedItems: items,
        ),
      );
    }

    return _CachedStadiumScene(
      surroundingFaces: surroundingFaces,
      dugoutFaces: dugoutFaces,
      floodlightFaces: floodlightFaces,
      upperCols: upperCols,
      upperTierSteps: upperTierSteps,
      concourseWall: concourseWall,
      concourseFloor: concourseFloor,
      pitchWallAndRail: pitchWallAndRail,
      glassPaneQuads: glassPaneQuads,
      rows: rows,
    );
  }

  static ({Color seat, Color cushion, Color rim, Color shell}) _chairPalette(
    SeatStatus status,
    bool isDaylight, {
    required StadiumArchitectureSpec spec,
    required int rowIndex,
    required double lateral,
  }) {
    switch (status) {
      case SeatStatus.available:
        final palette = isDaylight
            ? spec.seatMosaicDayColors
            : spec.seatMosaicNightColors;
        final blockIdx = (lateral / 9.5).floor().abs() + (rowIndex ~/ 2);
        final seat = palette[blockIdx % palette.length];
        return (
          seat: seat,
          cushion: Color.lerp(seat, const Color(0xFF0F172A), 0.28)!,
          rim: Color.lerp(seat, Colors.white, 0.32)!,
          shell: const Color(0xFF0F172A),
        );
      case SeatStatus.selected:
        return (
          seat: AppTheme.primary,
          cushion: const Color(0xFF047857),
          rim: const Color(0xFFA7F3D0),
          shell: const Color(0xFF064E3B),
        );
      case SeatStatus.reserved:
        return (
          seat: const Color(0xFFD97706),
          cushion: const Color(0xFF92400E),
          rim: const Color(0xFFFDE68A),
          shell: const Color(0xFF451A03),
        );
      case SeatStatus.sold:
        return (
          seat: isDaylight ? const Color(0xFF64748B) : const Color(0xFF334155),
          cushion: isDaylight
              ? const Color(0xFF475569)
              : const Color(0xFF1E293B),
          rim: const Color(0xFF94A3B8),
          shell: const Color(0xFF0F172A),
        );
    }
  }

  static List<SolidFace3D> _buildDugoutFaces({
    required StadiumArchitectureSpec spec,
  }) {
    final faces = <SolidFace3D>[];
    final double xBack = spec.hasRunningTrack ? -38.4 : -35.8;
    final double xFront = spec.hasRunningTrack ? -36.2 : -34.25;
    final double xSeat = (xBack + xFront) * 0.5;
    final Color dugoutTrim = spec.mezzanineAccentColor;
    for (final zCenter in [-18.0, 18.0]) {
      appendSolidBox(
        faces,
        minX: xBack,
        maxX: xFront,
        minY: 0.0,
        maxY: 0.25,
        minZ: zCenter - 5.2,
        maxZ: zCenter + 5.2,
        topColor: const Color(0xFF334155),
        sideColor: const Color(0xFF1E293B),
        lightDir: _sunDir,
      );
      appendSolidBox(
        faces,
        minX: xBack,
        maxX: xBack + 0.3,
        minY: 0.25,
        maxY: 2.05,
        minZ: zCenter - 5.0,
        maxZ: zCenter + 5.0,
        topColor: const Color(0xFF1E293B),
        sideColor: const Color(0xFF0F172A),
        lightDir: _sunDir,
      );
      appendSolidBox(
        faces,
        minX: xBack - 0.1,
        maxX: xFront - 0.1,
        minY: 2.05,
        maxY: 2.24,
        minZ: zCenter - 5.1,
        maxZ: zCenter + 5.1,
        topColor: const Color(0xFF475569),
        sideColor: dugoutTrim,
        includeBottom: true,
        lightDir: _sunDir,
      );
      for (int s = 0; s < 4; s++) {
        final sz = zCenter - 3.3 + s * 2.2;
        appendSolidStadiumChair(
          faces,
          floorCenter: Vec3(xSeat, 0.25, sz),
          frontDir: const Vec3(1, 0, 0),
          rightDir: const Vec3(0, 0, -1),
          seatColor: dugoutTrim,
          cushionColor: Color.lerp(dugoutTrim, const Color(0xFF0F172A), 0.32)!,
          shellColor: const Color(0xFF0F172A),
          rimHighlight: Colors.white70,
          scale: 0.85,
          includeArmrests: false,
          highDetail: false,
          lightDir: _sunDir,
        );
      }
    }
    return faces;
  }

  static List<({double x, double y, double z, double tx, double tz})>
  floodlightRigsFor(StadiumArchitectureSpec spec) {
    final double prox = spec.frontProximityOffset;
    final double liftY = spec.threeTierBowl ? 2.4 : 0.0;
    final double y = 23.2 + liftY;
    final double ex = 41.0 + prox;
    final double ez = 59.0 + prox;
    return [
      (x: -ex, y: y, z: -ez, tx: -0.71, tz: 0.71),
      (x: ex, y: y, z: -ez, tx: 0.71, tz: 0.71),
      (x: -ex, y: y, z: ez, tx: -0.71, tz: -0.71),
      (x: ex, y: y, z: ez, tx: 0.71, tz: -0.71),
      (x: -(41.6 + prox), y: y, z: 0.0, tx: 0.0, tz: 1.0),
      (x: (41.6 + prox), y: y, z: 0.0, tx: 0.0, tz: 1.0),
      (x: 0.0, y: y, z: -(59.6 + prox), tx: 1.0, tz: 0.0),
      (x: 0.0, y: y, z: (59.6 + prox), tx: 1.0, tz: 0.0),
    ];
  }

  /// Mounts architectural stadium floodlight pods flush beneath the inner roof catwalk rim.
  static List<SolidFace3D> _buildFloodlightFaces({
    required StadiumArchitectureSpec spec,
    required bool isDaylight,
  }) {
    final housingSide = isDaylight
        ? const Color(0xFF475569)
        : const Color(0xFF1E293B);
    final bracketCol = isDaylight
        ? const Color(0xFF94A3B8)
        : const Color(0xFF334155);
    final emitterCol = isDaylight ? const Color(0xFFE2E8F0) : Colors.white;
    final emitterTrim = isDaylight
        ? const Color(0xFF64748B).withValues(alpha: 0.55)
        : spec.exteriorLedBands.last.withValues(alpha: 0.8);

    final faces = <SolidFace3D>[];
    for (final rig in floodlightRigsFor(spec)) {
      final horizLen = math.sqrt(rig.x * rig.x + rig.z * rig.z);
      final inX = -rig.x / horizLen;
      final inZ = -rig.z / horizLen;

      final pBack = Vec3(rig.x - inX * 1.4, rig.y - 0.1, rig.z - inZ * 1.4);
      final pFront = Vec3(rig.x + inX * 0.35, rig.y - 0.45, rig.z + inZ * 0.35);
      final tangent = Vec3(rig.tx * 2.4, 0.0, rig.tz * 2.4);

      appendSolidPrism(
        faces,
        bottom: [
          pFront - tangent,
          pFront + tangent,
          pBack + tangent,
          pBack - tangent,
        ],
        top: [
          Vec3(pFront.x, pFront.y + 0.8, pFront.z) - tangent * 0.92,
          Vec3(pFront.x, pFront.y + 0.8, pFront.z) + tangent * 0.92,
          Vec3(pBack.x, pBack.y + 0.55, pBack.z) + tangent * 0.92,
          Vec3(pBack.x, pBack.y + 0.55, pBack.z) - tangent * 0.92,
        ],
        topColor: bracketCol,
        sideColor: housingSide,
        topStroke: Colors.white.withValues(alpha: 0.14),
        includeBottom: true,
        lightDir: _sunDir,
      );

      faces.add(
        SolidFace3D(
          vertices: [
            Vec3(pFront.x, pFront.y + 0.82, pFront.z) - tangent * 0.86,
            Vec3(pFront.x, pFront.y + 0.82, pFront.z) + tangent * 0.86,
            Vec3(pFront.x, pFront.y - 0.08, pFront.z) + tangent * 0.86,
            Vec3(pFront.x, pFront.y - 0.08, pFront.z) - tangent * 0.86,
          ],
          color: emitterCol,
          strokeColor: emitterTrim,
          strokeWidth: 0.7,
        ),
      );
    }
    return faces;
  }

  static List<SolidFace3D> _buildSurroundingFaces({
    required StadiumArchitectureSpec spec,
    required StandSide standSide,
    required bool isDaylight,
  }) {
    final faces = <SolidFace3D>[];

    final concreteCol = isDaylight
        ? const Color(0xFF64748B)
        : const Color(0xFF172033);
    final wallCol = isDaylight
        ? const Color(0xFF475569)
        : const Color(0xFF0F172A);
    final roofTopCol = isDaylight ? spec.roofDayA : spec.roofNightA;
    final roofSideCol = isDaylight ? spec.roofDayB : spec.roofNightB;

    final prox = spec.frontProximityOffset;
    final double adX = spec.hasRunningTrack ? 38.0 : 35.15;
    final double adZ = spec.hasRunningTrack ? 56.0 : 53.75;
    final adColors = [
      spec.mezzanineAccentColor,
      spec.exteriorLedBands[1],
      const Color(0xFFF59E0B),
    ];

    for (int i = 0; i < 6; i++) {
      final x0 = -adX + (adX * 2 / 6) * i;
      final x1 = -adX + (adX * 2 / 6) * (i + 1);
      final col = adColors[i % adColors.length];
      appendSolidBox(
        faces,
        minX: x0,
        maxX: x1,
        minY: 0,
        maxY: 1.15,
        minZ: -(adZ + 0.55),
        maxZ: -adZ,
        topColor: const Color(0xFF0F172A),
        sideColor: col,
        lightDir: _sunDir,
      );
      appendSolidBox(
        faces,
        minX: x0,
        maxX: x1,
        minY: 0,
        maxY: 1.15,
        minZ: adZ,
        maxZ: adZ + 0.55,
        topColor: const Color(0xFF0F172A),
        sideColor: col,
        lightDir: _sunDir,
      );
    }
    for (int i = 0; i < 8; i++) {
      final z0 = -adZ + (adZ * 2 / 8) * i;
      final z1 = -adZ + (adZ * 2 / 8) * (i + 1);
      final col = adColors[(i + 1) % adColors.length];
      // Leave touchline gap near west midfield for dugouts when football-specific (JIS)
      final bool isDugoutSlot = !spec.hasRunningTrack && i >= 2 && i <= 5;
      if (!isDugoutSlot) {
        appendSolidBox(
          faces,
          minX: -(adX + 0.55),
          maxX: -adX,
          minY: 0,
          maxY: 1.15,
          minZ: z0,
          maxZ: z1,
          topColor: const Color(0xFF0F172A),
          sideColor: col,
          lightDir: _sunDir,
        );
      }
      appendSolidBox(
        faces,
        minX: adX,
        maxX: adX + 0.55,
        minY: 0,
        maxY: 1.15,
        minZ: z0,
        maxZ: z1,
        topColor: const Color(0xFF0F172A),
        sideColor: col,
        lightDir: _sunDir,
      );
    }

    final int tierCount = spec.threeTierBowl ? 3 : 2;
    final double xBaseStart = 40.0 + prox;
    final double zBaseStart = 58.5 + prox;
    final double roofLiftY = spec.threeTierBowl ? 2.6 : 0.0;

    void addSteppedStand({
      required bool isXSide,
      required double sign,
      required bool skipSeats,
    }) {
      if (!skipSeats) {
        const stepsPerTier = 3;
        for (int tier = 0; tier < tierCount; tier++) {
          final double baseH = tier == 0
              ? 2.2
              : (spec.threeTierBowl ? (tier == 1 ? 10.2 : 18.6) : 12.2);
          final double tierH = spec.threeTierBowl
              ? (tier == 0 ? 7.4 : (tier == 1 ? 7.6 : 7.8))
              : (tier == 0 ? 9.4 : 10.2);
          final double fStart = spec.threeTierBowl
              ? (tier == 0 ? 0.0 : (tier == 1 ? 0.36 : 0.70))
              : (tier == 0 ? 0.0 : 0.52);
          final double fEnd = spec.threeTierBowl
              ? (tier == 0 ? 0.34 : (tier == 1 ? 0.67 : 1.0))
              : (tier == 0 ? 0.48 : 1.0);

          for (int s = 0; s < stepsPerTier; s++) {
            final f0 = fStart + (fEnd - fStart) * (s / stepsPerTier);
            final f1 = fStart + (fEnd - fStart) * ((s + 1) / stepsPerTier);
            final yTop = baseH + tierH * ((s + 1) / stepsPerTier);
            final yBot = s == 0 && tier == 0
                ? 0.0
                : baseH + tierH * (s / stepsPerTier) - 1.5;

            const blockSegs = 4;
            for (int blk = 0; blk < blockSegs; blk++) {
              final double bT0 = blk / blockSegs;
              final double bT1 = (blk + 1) / blockSegs;
              final seatCol = spec.seatMosaicColor(
                segmentIndex: blk + (isXSide ? 0 : 2) + (sign > 0 ? 1 : 0),
                stepIndex: s + tier,
                isDaylight: isDaylight,
              );

              if (isXSide) {
                final x0 = sign * (xBaseStart + f0 * 26.0);
                final x1 = sign * (xBaseStart + f1 * 26.0);
                final spanIn = 56.0 + f0 * 6.0;
                final spanOut = 56.0 + f1 * 6.0;
                final z0 = -spanIn + spanIn * 2 * bT0;
                final z1 = -spanIn + spanIn * 2 * bT1;
                final z0Out = -spanOut + spanOut * 2 * bT0;
                final z1Out = -spanOut + spanOut * 2 * bT1;
                appendSolidPrism(
                  faces,
                  bottom: [
                    Vec3(x0, yBot, z0),
                    Vec3(x0, yBot, z1),
                    Vec3(x1, yBot, z1Out),
                    Vec3(x1, yBot, z0Out),
                  ],
                  top: [
                    Vec3(x0, yTop, z0),
                    Vec3(x0, yTop, z1),
                    Vec3(x1, yTop, z1Out),
                    Vec3(x1, yTop, z0Out),
                  ],
                  topColor: seatCol,
                  sideColor: concreteCol,
                  topStroke: Colors.white.withValues(alpha: 0.14),
                  lightDir: _sunDir,
                );
              } else {
                final z0 = sign * (zBaseStart + f0 * 24.5);
                final z1 = sign * (zBaseStart + f1 * 24.5);
                final spanIn = 38.0 + f0 * 7.0;
                final spanOut = 38.0 + f1 * 7.0;
                final x0 = -spanIn + spanIn * 2 * bT0;
                final x1 = -spanIn + spanIn * 2 * bT1;
                final x0Out = -spanOut + spanOut * 2 * bT0;
                final x1Out = -spanOut + spanOut * 2 * bT1;
                appendSolidPrism(
                  faces,
                  bottom: [
                    Vec3(x0, yBot, z0),
                    Vec3(x1, yBot, z0),
                    Vec3(x1Out, yBot, z1),
                    Vec3(x0Out, yBot, z1),
                  ],
                  top: [
                    Vec3(x0, yTop, z0),
                    Vec3(x1, yTop, z0),
                    Vec3(x1Out, yTop, z1),
                    Vec3(x0Out, yTop, z1),
                  ],
                  topColor: seatCol,
                  sideColor: concreteCol,
                  topStroke: Colors.white.withValues(alpha: 0.14),
                  lightDir: _sunDir,
                );
              }
            }
          }

          if (tier < tierCount - 1) {
            final double fBand0 = spec.threeTierBowl
                ? (tier == 0 ? 0.34 : 0.67)
                : 0.48;
            final double fBand1 = spec.threeTierBowl
                ? (tier == 0 ? 0.36 : 0.70)
                : 0.52;
            final double bandY0 = baseH + tierH - 0.2;
            final double bandY1 = bandY0 + 1.25;
            if (isXSide) {
              final xm0 = sign * (xBaseStart + fBand0 * 26.0);
              final xm1 = sign * (xBaseStart + fBand1 * 26.0);
              appendSolidBox(
                faces,
                minX: math.min(xm0, xm1),
                maxX: math.max(xm0, xm1),
                minY: bandY0,
                maxY: bandY1,
                minZ: -58.8,
                maxZ: 58.8,
                topColor: spec.exteriorLedBands.last,
                sideColor: spec.mezzanineAccentColor,
                lightDir: _sunDir,
              );
            } else {
              final zm0 = sign * (zBaseStart + fBand0 * 24.5);
              final zm1 = sign * (zBaseStart + fBand1 * 24.5);
              appendSolidBox(
                faces,
                minX: -41.5,
                maxX: 41.5,
                minY: bandY0,
                maxY: bandY1,
                minZ: math.min(zm0, zm1),
                maxZ: math.max(zm0, zm1),
                topColor: spec.exteriorLedBands.last,
                sideColor: spec.mezzanineAccentColor,
                lightDir: _sunDir,
              );
            }
          }
        }
      }

      final double wallTopY = 25.0 + roofLiftY;
      final double gblaEndDrop = spec.saddleRoofEnds && !isXSide ? -1.4 : 0.0;
      if (isXSide) {
        final xBackIn = sign * (65.5 + prox);
        final xBackOut = sign * (67.2 + prox);
        appendSolidBox(
          faces,
          minX: math.min(xBackIn, xBackOut),
          maxX: math.max(xBackIn, xBackOut),
          minY: 0,
          maxY: wallTopY,
          minZ: -63,
          maxZ: 63,
          topColor: wallCol,
          sideColor: wallCol,
          lightDir: _sunDir,
        );
        appendSolidPrism(
          faces,
          bottom: [
            Vec3(sign * (42 + prox), 24.0 + roofLiftY, -58 - prox),
            Vec3(sign * (42 + prox), 24.0 + roofLiftY, 58 + prox),
            Vec3(sign * (68 + prox), 25.2 + roofLiftY, 64),
            Vec3(sign * (68 + prox), 25.2 + roofLiftY, -64),
          ],
          top: [
            Vec3(sign * (42 + prox), 25.6 + roofLiftY, -58 - prox),
            Vec3(sign * (42 + prox), 25.6 + roofLiftY, 58 + prox),
            Vec3(sign * (68 + prox), 27.0 + roofLiftY, 64),
            Vec3(sign * (68 + prox), 27.0 + roofLiftY, -64),
          ],
          topColor: roofTopCol,
          sideColor: roofSideCol,
          bottomColor: const Color(0xFF0B1220),
          topStroke: Colors.white.withValues(alpha: 0.16),
          includeBottom: true,
          lightDir: _sunDir,
        );
      } else {
        final zBackIn = sign * (82.5 + prox);
        final zBackOut = sign * (84.2 + prox);
        appendSolidBox(
          faces,
          minX: -46,
          maxX: 46,
          minY: 0,
          maxY: wallTopY + gblaEndDrop,
          minZ: math.min(zBackIn, zBackOut),
          maxZ: math.max(zBackIn, zBackOut),
          topColor: wallCol,
          sideColor: wallCol,
          lightDir: _sunDir,
        );
        appendSolidPrism(
          faces,
          bottom: [
            Vec3(
              -40 - prox,
              24.0 + roofLiftY + gblaEndDrop,
              sign * (60 + prox),
            ),
            Vec3(40 + prox, 24.0 + roofLiftY + gblaEndDrop, sign * (60 + prox)),
            Vec3(47, 25.2 + roofLiftY + gblaEndDrop, sign * (85 + prox)),
            Vec3(-47, 25.2 + roofLiftY + gblaEndDrop, sign * (85 + prox)),
          ],
          top: [
            Vec3(
              -40 - prox,
              25.6 + roofLiftY + gblaEndDrop,
              sign * (60 + prox),
            ),
            Vec3(40 + prox, 25.6 + roofLiftY + gblaEndDrop, sign * (60 + prox)),
            Vec3(47, 27.0 + roofLiftY + gblaEndDrop, sign * (85 + prox)),
            Vec3(-47, 27.0 + roofLiftY + gblaEndDrop, sign * (85 + prox)),
          ],
          topColor: roofTopCol,
          sideColor: roofSideCol,
          bottomColor: const Color(0xFF0B1220),
          topStroke: Colors.white.withValues(alpha: 0.16),
          includeBottom: true,
          lightDir: _sunDir,
        );
      }
    }

    addSteppedStand(
      isXSide: false,
      sign: -1,
      skipSeats: standSide == StandSide.north,
    );
    addSteppedStand(
      isXSide: false,
      sign: 1,
      skipSeats: standSide == StandSide.south,
    );
    addSteppedStand(
      isXSide: true,
      sign: -1,
      skipSeats: standSide == StandSide.west,
    );
    addSteppedStand(
      isXSide: true,
      sign: 1,
      skipSeats: standSide == StandSide.east,
    );

    // Seamless corner seating bowl tiers grounded to y = 0 + enclosed corner back walls
    for (final sx in [-1.0, 1.0]) {
      for (final sz in [-1.0, 1.0]) {
        const stepsPerTier = 3;
        for (int tier = 0; tier < tierCount; tier++) {
          final double baseH = tier == 0
              ? 2.2
              : (spec.threeTierBowl ? (tier == 1 ? 10.2 : 18.6) : 12.2);
          final double tierH = spec.threeTierBowl
              ? (tier == 0 ? 7.4 : (tier == 1 ? 7.6 : 7.8))
              : (tier == 0 ? 9.4 : 10.2);
          final double fStart = spec.threeTierBowl
              ? (tier == 0 ? 0.0 : (tier == 1 ? 0.36 : 0.70))
              : (tier == 0 ? 0.0 : 0.52);
          final double fEnd = spec.threeTierBowl
              ? (tier == 0 ? 0.34 : (tier == 1 ? 0.67 : 1.0))
              : (tier == 0 ? 0.48 : 1.0);

          for (int s = 0; s < stepsPerTier; s++) {
            final f0 = fStart + (fEnd - fStart) * (s / stepsPerTier);
            final f1 = fStart + (fEnd - fStart) * ((s + 1) / stepsPerTier);
            final yTop = baseH + tierH * ((s + 1) / stepsPerTier);
            final yBot = s == 0 && tier == 0
                ? 0.0
                : baseH + tierH * (s / stepsPerTier) - 1.5;

            final xA0 = sx * (xBaseStart + f0 * 26.0);
            final zA0 = sz * (56.0 + f0 * 6.0);
            final xB0 = sx * (38.0 + f0 * 7.0);
            final zB0 = sz * (zBaseStart + f0 * 24.5);
            final xA1 = sx * (xBaseStart + f1 * 26.0);
            final zA1 = sz * (56.0 + f1 * 6.0);
            final xB1 = sx * (38.0 + f1 * 7.0);
            final zB1 = sz * (zBaseStart + f1 * 24.5);

            final cornerSeatCol = spec.seatMosaicColor(
              segmentIndex: (sx > 0 ? 1 : 0) + (sz > 0 ? 2 : 0),
              stepIndex: s + tier,
              isDaylight: isDaylight,
            );

            appendSolidPrism(
              faces,
              bottom: [
                Vec3(xA0, yBot, zA0),
                Vec3(xB0, yBot, zB0),
                Vec3(xB1, yBot, zB1),
                Vec3(xA1, yBot, zA1),
              ],
              top: [
                Vec3(xA0, yTop, zA0),
                Vec3(xB0, yTop, zB0),
                Vec3(xB1, yTop, zB1),
                Vec3(xA1, yTop, zA1),
              ],
              topColor: cornerSeatCol,
              sideColor: concreteCol,
              topStroke: Colors.white.withValues(alpha: 0.12),
              lightDir: _sunDir,
            );
          }

          if (tier == 0) {
            final mxA0 = sx * (xBaseStart + 0.48 * 26.0);
            final mzA0 = sz * (56.0 + 0.48 * 6.0);
            final mxB0 = sx * (38.0 + 0.48 * 7.0);
            final mzB0 = sz * (zBaseStart + 0.48 * 24.5);
            final mxA1 = sx * (xBaseStart + 0.52 * 26.0);
            final mzA1 = sz * (56.0 + 0.52 * 6.0);
            final mxB1 = sx * (38.0 + 0.52 * 7.0);
            final mzB1 = sz * (zBaseStart + 0.52 * 24.5);
            appendSolidPrism(
              faces,
              bottom: [
                Vec3(mxA0, 11.4, mzA0),
                Vec3(mxB0, 11.4, mzB0),
                Vec3(mxB1, 11.4, mzB1),
                Vec3(mxA1, 11.4, mzA1),
              ],
              top: [
                Vec3(mxA0, 12.8, mzA0),
                Vec3(mxB0, 12.8, mzB0),
                Vec3(mxB1, 12.8, mzB1),
                Vec3(mxA1, 12.8, mzA1),
              ],
              topColor: spec.exteriorLedBands.last,
              sideColor: spec.mezzanineAccentColor,
              lightDir: _sunDir,
            );
          }
        }

        // Solid corner enclosure back wall linking East/West & North/South rear walls
        appendSolidPrism(
          faces,
          bottom: [
            Vec3(sx * (65.5 + prox), 0.0, sz * 62.0),
            Vec3(sx * 45.0, 0.0, sz * (82.5 + prox)),
            Vec3(sx * 46.5, 0.0, sz * (84.0 + prox)),
            Vec3(sx * (67.2 + prox), 0.0, sz * 63.2),
          ],
          top: [
            Vec3(sx * (65.5 + prox), 25.0 + roofLiftY, sz * 62.0),
            Vec3(sx * 45.0, 25.0 + roofLiftY, sz * (82.5 + prox)),
            Vec3(sx * 46.5, 25.0 + roofLiftY, sz * (84.0 + prox)),
            Vec3(sx * (67.2 + prox), 25.0 + roofLiftY, sz * 63.2),
          ],
          topColor: wallCol,
          sideColor: wallCol,
          lightDir: _sunDir,
        );

        appendSolidPrism(
          faces,
          bottom: [
            Vec3(sx * (40 + prox), 24.0 + roofLiftY, sz * (60 + prox)),
            Vec3(sx * (42 + prox), 24.0 + roofLiftY, sz * (58 + prox)),
            Vec3(sx * (68 + prox), 25.2 + roofLiftY, sz * 64),
            Vec3(sx * 47, 25.2 + roofLiftY, sz * (85 + prox)),
          ],
          top: [
            Vec3(sx * (40 + prox), 25.6 + roofLiftY, sz * (60 + prox)),
            Vec3(sx * (42 + prox), 25.6 + roofLiftY, sz * (58 + prox)),
            Vec3(sx * (68 + prox), 27.0 + roofLiftY, sz * 64),
            Vec3(sx * 47, 27.0 + roofLiftY, sz * (85 + prox)),
          ],
          topColor: roofTopCol,
          sideColor: roofSideCol,
          bottomColor: const Color(0xFF0B1220),
          includeBottom: true,
          lightDir: _sunDir,
        );
      }
    }

    for (final zSign in [-1.0, 1.0]) {
      final zFront = zSign * (78.6 + prox);
      final zBack = zSign * (80.2 + prox);
      for (final px in [-9.0, 9.0]) {
        appendSolidBox(
          faces,
          minX: px - 0.8,
          maxX: px + 0.8,
          minY: 16.0 + roofLiftY * 0.5,
          maxY: 20.0 + roofLiftY * 0.5,
          minZ: math.min(zFront, zBack),
          maxZ: math.max(zFront, zBack),
          topColor: const Color(0xFF475569),
          sideColor: const Color(0xFF334155),
          lightDir: _sunDir,
        );
      }
      appendSolidBox(
        faces,
        minX: -16.2,
        maxX: 16.2,
        minY: 19.6 + roofLiftY * 0.5,
        maxY: 26.0 + roofLiftY * 0.5,
        minZ: math.min(zFront, zBack),
        maxZ: math.max(zFront, zBack),
        topColor: const Color(0xFF1E293B),
        sideColor: const Color(0xFF0F172A),
        includeBottom: true,
        lightDir: _sunDir,
      );
    }

    // JIS Overhead Wide-Span Retractable Roof Steel Box Trusses visible when looking up
    if (spec.hasRetractableTrussRoof) {
      final girderTop = isDaylight
          ? const Color(0xFFE2E8F0)
          : const Color(0xFF334155);
      final girderSide = isDaylight
          ? const Color(0xFF64748B)
          : const Color(0xFF1F2937);
      for (final xPos in [-20.0, 20.0]) {
        appendSolidBox(
          faces,
          minX: xPos - 1.2,
          maxX: xPos + 1.2,
          minY: 26.8,
          maxY: 28.4,
          minZ: -56.0,
          maxZ: 56.0,
          topColor: girderTop,
          sideColor: girderSide,
          includeBottom: true,
          lightDir: _sunDir,
        );
      }
    }

    return faces;
  }
}

class _StadiumPovPainter extends CustomPainter {
  final SeatPosition3D camPos;
  final double yaw;
  final double pitch;
  final double fovDegrees;
  final StandSide currentStandSide;
  final SeatEntity currentSeat;
  final List<SeatEntity> standSeats;
  final MatchInfo? match;
  final bool isDaylight;
  final ValueListenable<PovCameraPose>? poseListenable;

  static final List<_P3> _stars = List.generate(70, (i) {
    final theta = (i * 2.399963) % (2 * math.pi);
    final phi = 0.25 + ((i * 37) % 100) / 140.0;
    const r = 420.0;
    return _P3(
      r * math.cos(phi) * math.cos(theta),
      r * math.sin(phi) + 30,
      r * math.cos(phi) * math.sin(theta),
    );
  });

  // Precomputed 22 player positions in 4-3-3 formations (for match scale reference)
  static const List<_P3> _homePlayers = [
    _P3(0, 0, -48),
    _P3(-14, 0, -34),
    _P3(-5, 0, -36),
    _P3(5, 0, -36),
    _P3(14, 0, -34),
    _P3(-9, 0, -18),
    _P3(0, 0, -21),
    _P3(9, 0, -18),
    _P3(-16, 0, -6),
    _P3(0, 0, -4),
    _P3(16, 0, -6),
  ];

  static const List<_P3> _awayPlayers = [
    _P3(0, 0, 48),
    _P3(-14, 0, 34),
    _P3(-5, 0, 36),
    _P3(5, 0, 36),
    _P3(14, 0, 34),
    _P3(-9, 0, 18),
    _P3(0, 0, 21),
    _P3(9, 0, 18),
    _P3(-16, 0, 6),
    _P3(0, 0, 8),
    _P3(16, 0, 6),
  ];

  // Reusable zero-allocation scratch buffers per painter instance
  final Float64List _camX = Float64List(16);
  final Float64List _camY = Float64List(16);
  final Float64List _camZ = Float64List(16);
  final Float64List _clipX = Float64List(16);
  final Float64List _clipY = Float64List(16);
  final Float64List _clipZ = Float64List(16);
  final Path _scratchPath = Path();
  final Paint _fillPaint = Paint();
  final Paint _strokePaint = Paint()..style = PaintingStyle.stroke;
  final List<SolidFace3D> _visibleScratch = <SolidFace3D>[];

  // Per-frame cached projection constants
  double _frameCosY = 1.0;
  double _frameSinY = 0.0;
  double _frameCosP = 1.0;
  double _frameSinP = 0.0;
  double _frameFocal = 500.0;
  double _frameHalfW = 200.0;
  double _frameHalfH = 200.0;
  double _frameWidth = 400.0;
  double _frameHeight = 400.0;
  double _frameMaxSlopeX = 1.2;
  double _frameMaxSlopeY = 1.0;

  _StadiumPovPainter({
    required this.camPos,
    required this.yaw,
    required this.pitch,
    required this.fovDegrees,
    required this.currentStandSide,
    required this.currentSeat,
    required this.standSeats,
    this.match,
    this.isDaylight = false,
    this.poseListenable,
  }) : super(repaint: poseListenable);

  void _initFrameCamera(Size size) {
    final pose = poseListenable?.value;
    final activeYaw = pose?.yaw ?? yaw;
    final activePitch = pose?.pitch ?? pitch;
    final activeFov = pose?.fovDegrees ?? fovDegrees;

    _frameCosY = math.cos(activeYaw);
    _frameSinY = math.sin(activeYaw);
    _frameCosP = math.cos(activePitch);
    _frameSinP = math.sin(activePitch);
    _frameWidth = size.width;
    _frameHeight = size.height;
    _frameHalfW = size.width * 0.5;
    _frameHalfH = size.height * 0.5;
    final tanHalfFovY = math.tan((activeFov * math.pi / 180.0) * 0.5);
    _frameFocal = _frameHalfH / math.max(0.05, tanHalfFovY);
    _frameMaxSlopeY = tanHalfFovY;
    _frameMaxSlopeX = tanHalfFovY * (size.width / math.max(1.0, size.height));
  }

  _P3 _toCameraSpace(_P3 world) {
    final dx = world.x - camPos.x;
    final dy = world.y - camPos.y;
    final dz = world.z - camPos.z;

    final x1 = -dx * _frameCosY + dz * _frameSinY;
    final z1 = dx * _frameSinY + dz * _frameCosY;

    final y2 = dy * _frameCosP - z1 * _frameSinP;
    final z2 = dy * _frameSinP + z1 * _frameCosP;

    return _P3(x1, y2, z2);
  }

  Offset _projectCam(_P3 c, Size size, double f) {
    final invZ = f / c.z;
    return Offset(_frameHalfW + c.x * invZ, _frameHalfH - c.y * invZ);
  }

  Rect? _prepareProjectedPoly(List<_P3> worldPts, {double nearZ = 0.65}) {
    final n = worldPts.length;
    if (n < 3 || n > 12) return null;

    bool allBehind = true;
    for (int i = 0; i < n; i++) {
      final w = worldPts[i];
      final dx = w.x - camPos.x;
      final dy = w.y - camPos.y;
      final dz = w.z - camPos.z;
      final x1 = -dx * _frameCosY + dz * _frameSinY;
      final z1 = dx * _frameSinY + dz * _frameCosY;
      final y2 = dy * _frameCosP - z1 * _frameSinP;
      final z2 = dy * _frameSinP + z1 * _frameCosP;
      _camX[i] = x1;
      _camY[i] = y2;
      _camZ[i] = z2;
      if (z2 >= nearZ) allBehind = false;
    }
    if (allBehind) return null;

    int clipCount = 0;
    for (int i = 0; i < n; i++) {
      final prev = i == 0 ? n - 1 : i - 1;
      final cz = _camZ[i];
      final pz = _camZ[prev];
      final currIn = cz >= nearZ;
      final prevIn = pz >= nearZ;
      if (currIn != prevIn) {
        final t = (nearZ - pz) / (cz - pz);
        _clipX[clipCount] = _camX[prev] + t * (_camX[i] - _camX[prev]);
        _clipY[clipCount] = _camY[prev] + t * (_camY[i] - _camY[prev]);
        _clipZ[clipCount] = nearZ;
        clipCount++;
      }
      if (currIn) {
        _clipX[clipCount] = _camX[i];
        _clipY[clipCount] = _camY[i];
        _clipZ[clipCount] = cz;
        clipCount++;
      }
    }
    if (clipCount < 3) return null;

    double minSx = double.infinity, maxSx = -double.infinity;
    double minSy = double.infinity, maxSy = -double.infinity;
    final path = _scratchPath..reset();
    for (int i = 0; i < clipCount; i++) {
      final invZ = _frameFocal / _clipZ[i];
      final sx = _frameHalfW + _clipX[i] * invZ;
      final sy = _frameHalfH - _clipY[i] * invZ;
      if (sx < minSx) minSx = sx;
      if (sx > maxSx) maxSx = sx;
      if (sy < minSy) minSy = sy;
      if (sy > maxSy) maxSy = sy;
      if (i == 0) {
        path.moveTo(sx, sy);
      } else {
        path.lineTo(sx, sy);
      }
    }
    if (maxSx < 0 || minSx > _frameWidth || maxSy < 0 || minSy > _frameHeight) {
      return null;
    }
    path.close();
    return Rect.fromLTRB(minSx, minSy, maxSx, maxSy);
  }

  void _drawPoly(Canvas canvas, Size size, List<_P3> worldPts, Paint paint) {
    if (_prepareProjectedPoly(worldPts) != null) {
      canvas.drawPath(_scratchPath, paint);
    }
  }

  void _drawLine3D(Canvas canvas, Size size, _P3 a, _P3 b, Paint paint) {
    const nearZ = 0.8;
    var ca = _toCameraSpace(a);
    var cb = _toCameraSpace(b);
    if (ca.z < nearZ && cb.z < nearZ) return;

    if (ca.z < nearZ) {
      final t = (nearZ - ca.z) / (cb.z - ca.z);
      ca = _P3(ca.x + t * (cb.x - ca.x), ca.y + t * (cb.y - ca.y), nearZ);
    } else if (cb.z < nearZ) {
      final t = (nearZ - cb.z) / (ca.z - cb.z);
      cb = _P3(cb.x + t * (ca.x - cb.x), cb.y + t * (ca.y - cb.y), nearZ);
    }

    canvas.drawLine(
      _projectCam(ca, size, _frameFocal),
      _projectCam(cb, size, _frameFocal),
      paint,
    );
  }

  void _drawFaceFast(
    Canvas canvas,
    SolidFace3D face,
    double nearZ,
    bool allowStroke,
  ) {
    final verts = face.vertices;
    final n = verts.length;
    if (n < 3 || n > 12) return;

    bool allBehind = true;
    for (int i = 0; i < n; i++) {
      final v = verts[i];
      final dx = v.x - camPos.x;
      final dy = v.y - camPos.y;
      final dz = v.z - camPos.z;
      final x1 = -dx * _frameCosY + dz * _frameSinY;
      final z1 = dx * _frameSinY + dz * _frameCosY;
      final y2 = dy * _frameCosP - z1 * _frameSinP;
      final z2 = dy * _frameSinP + z1 * _frameCosP;
      _camX[i] = x1;
      _camY[i] = y2;
      _camZ[i] = z2;
      if (z2 >= nearZ) allBehind = false;
    }
    if (allBehind) return;

    int clipCount = 0;
    for (int i = 0; i < n; i++) {
      final prev = i == 0 ? n - 1 : i - 1;
      final cz = _camZ[i];
      final pz = _camZ[prev];
      final currIn = cz >= nearZ;
      final prevIn = pz >= nearZ;
      if (currIn != prevIn) {
        final t = (nearZ - pz) / (cz - pz);
        _clipX[clipCount] = _camX[prev] + t * (_camX[i] - _camX[prev]);
        _clipY[clipCount] = _camY[prev] + t * (_camY[i] - _camY[prev]);
        _clipZ[clipCount] = nearZ;
        clipCount++;
      }
      if (currIn) {
        _clipX[clipCount] = _camX[i];
        _clipY[clipCount] = _camY[i];
        _clipZ[clipCount] = cz;
        clipCount++;
      }
    }
    if (clipCount < 3) return;

    double minSx = double.infinity, maxSx = -double.infinity;
    double minSy = double.infinity, maxSy = -double.infinity;
    final path = _scratchPath..reset();
    for (int i = 0; i < clipCount; i++) {
      final invZ = _frameFocal / _clipZ[i];
      final sx = _frameHalfW + _clipX[i] * invZ;
      final sy = _frameHalfH - _clipY[i] * invZ;
      if (sx < minSx) minSx = sx;
      if (sx > maxSx) maxSx = sx;
      if (sy < minSy) minSy = sy;
      if (sy > maxSy) maxSy = sy;
      if (i == 0) {
        path.moveTo(sx, sy);
      } else {
        path.lineTo(sx, sy);
      }
    }
    if (maxSx < 0 || minSx > _frameWidth || maxSy < 0 || minSy > _frameHeight) {
      return;
    }
    path.close();

    _fillPaint.color = face.color;
    canvas.drawPath(path, _fillPaint);
    if (allowStroke && face.strokeColor != null && face.sortDepth < 625.0) {
      _strokePaint
        ..color = face.strokeColor!
        ..strokeWidth = face.strokeWidth;
      canvas.drawPath(path, _strokePaint);
    }
  }

  /// Frustum-culls, depth-sorts back-to-front by true 3D Euclidean distance, and renders solid faces.
  void _renderSolidFaces(
    Canvas canvas,
    List<SolidFace3D> faces, {
    double nearZ = 0.45,
    bool sort = true,
  }) {
    if (faces.isEmpty) return;

    final visible = _visibleScratch..clear();
    for (int i = 0; i < faces.length; i++) {
      final f = faces[i];
      final dx = f.cx - camPos.x;
      final dy = f.cy - camPos.y;
      final dz = f.cz - camPos.z;
      final x1 = -dx * _frameCosY + dz * _frameSinY;
      final z1 = dx * _frameSinY + dz * _frameCosY;
      final y2 = dy * _frameCosP - z1 * _frameSinP;
      final z2 = dy * _frameSinP + z1 * _frameCosP;

      final r = f.radius;
      if (z2 + r < nearZ) continue;
      if (z2 > r &&
          ((x1.abs() - r) > z2 * _frameMaxSlopeX + 1.0 ||
              (y2.abs() - r) > z2 * _frameMaxSlopeY + 1.0)) {
        continue;
      }

      f.sortDepth = x1 * x1 + y2 * y2 + z2 * z2;
      visible.add(f);
    }
    if (visible.isEmpty) return;

    if (sort && visible.length > 1) {
      visible.sort((a, b) => b.sortDepth.compareTo(a.sortDepth));
    }

    for (int i = 0; i < visible.length; i++) {
      _drawFaceFast(canvas, visible[i], nearZ, true);
    }
  }

  StadiumArchitectureSpec get _spec =>
      StadiumArchitectureSpec.forStadium(match?.stadiumId);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty ||
        size.shortestSide <= 0 ||
        !size.width.isFinite ||
        !size.height.isFinite) {
      return;
    }
    _initFrameCamera(size);

    final spec = _spec;
    final scene = _CachedStadiumScene.obtain(
      stadiumId: spec.stadiumId,
      standSide: currentStandSide,
      currentSeat: currentSeat,
      eyePos: camPos,
      standSeats: standSeats,
      isDaylight: isDaylight,
    );

    // 1. Sky gradient (Daylight or Night)
    final skyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDaylight
            ? const [Color(0xFF0EA5E9), Color(0xFF38BDF8), Color(0xFFBAE6FD)]
            : const [Color(0xFF020617), Color(0xFF0B162C), Color(0xFF152542)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, skyPaint);

    if (!isDaylight) {
      _drawSkyStars(canvas, size);
    }

    // 2. Outer Stadium Bowl Concrete Surround
    _fillPaint.color = isDaylight
        ? const Color(0xFF94A3B8)
        : const Color(0xFF0F172A);
    _drawPoly(canvas, size, const [
      _P3(-74, -0.2, -94),
      _P3(74, -0.2, -94),
      _P3(74, -0.2, 94),
      _P3(-74, -0.2, 94),
    ], _fillPaint);

    // 3. Running Track Oval (GBK Red / GBLA Blue) or Close Football-Only Apron (JIS)
    _drawTrackOvalAndApron(canvas, size, spec);

    // 4. Pitch Grass Stripes (14 strips along Z)
    const strips = 14;
    for (int i = 0; i < strips; i++) {
      final z0 = -52.5 + (105.0 / strips) * i;
      final z1 = -52.5 + (105.0 / strips) * (i + 1);
      final isEven = i % 2 == 0;
      _fillPaint.color = isDaylight
          ? (isEven ? const Color(0xFF16A34A) : const Color(0xFF22C55E))
          : (isEven ? const Color(0xFF146C3E) : const Color(0xFF19804A));
      _drawPoly(canvas, size, [
        _P3(-34, 0, z0),
        _P3(34, 0, z0),
        _P3(34, 0, z1),
        _P3(-34, 0, z1),
      ], _fillPaint);
    }

    // 5. Crisp White Pitch Markings + Penalty Arcs + Night Floodlight Turf Glow
    _drawPitchMarkings(canvas, size);
    if (!isDaylight) {
      final midCam = _toCameraSpace(const _P3(0, 0.02, 0));
      if (midCam.z > 2.0) {
        final midPt = _projectCam(midCam, size, _frameFocal);
        final double glowR = (_frameFocal * 28.0 / midCam.z).clamp(36.0, 260.0);
        if (midPt.dx.isFinite && midPt.dy.isFinite && glowR > 2.0) {
          final glowRect = Rect.fromCircle(center: midPt, radius: glowR);
          _fillPaint.shader = RadialGradient(
            stops: const [0.0, 0.55, 1.0],
            colors: [
              const Color(0xFFBAE6FD).withValues(alpha: 0.08),
              const Color(0xFF6EE7B7).withValues(alpha: 0.03),
              Colors.transparent,
            ],
          ).createShader(glowRect);
          canvas.drawCircle(midPt, glowR, _fillPaint);
          _fillPaint.shader = null;
        }
      }
    }

    // 6. Match Ball & Team Formation Scale Markers
    _drawPlayersAndBall(canvas, size);

    // 7. Cached Surrounding 360° Stadium Stands + Roof Trusses + Scoreboards
    _renderSolidFaces(canvas, scene.surroundingFaces, nearZ: 0.75);
    _drawSurroundingDecor(canvas, size, spec);

    // 8. Cached Team Dugouts along West Touchline
    _renderSolidFaces(canvas, scene.dugoutFaces, nearZ: 0.75);

    // 9. 3D Football Goals & Corner Flags
    _drawGoal(canvas, size, zPos: -52.5, backDir: -1);
    _drawGoal(canvas, size, zPos: 52.5, backDir: 1);
    _drawCornerFlags(canvas, size);

    // 10. Corner Floodlight Towers anchored above roof rim
    _drawFloodlights(canvas, size, scene.floodlightFaces, spec);

    // 11. Cached BSP-Ordered Current Tribune Concrete Tiers, Stairs, Glass & 3D Chairs
    _drawCachedCurrentStand(canvas, size, scene);
  }

  void _drawTrackOvalAndApron(
    Canvas canvas,
    Size size,
    StadiumArchitectureSpec spec,
  ) {
    List<_P3> chamferRect(double hx, double hz, double chamfer, double y) {
      return [
        _P3(-hx + chamfer, y, -hz),
        _P3(hx - chamfer, y, -hz),
        _P3(hx, y, -hz + chamfer),
        _P3(hx, y, hz - chamfer),
        _P3(hx - chamfer, y, hz),
        _P3(-hx + chamfer, y, hz),
        _P3(-hx, y, hz - chamfer),
        _P3(-hx, y, -hz + chamfer),
      ];
    }

    if (spec.hasRunningTrack) {
      // Stadium-specific tartan running track (Brick-Red GBK / Royal Blue GBLA)
      _fillPaint.color = isDaylight ? spec.trackDayColor : spec.trackNightColor;
      _drawPoly(canvas, size, chamferRect(38.0, 56.0, 2.2, -0.05), _fillPaint);

      final trackLanePaint = Paint()
        ..color = Colors.white.withValues(alpha: isDaylight ? 0.55 : 0.35)
        ..strokeWidth = 1.0;
      for (final inset in [0.9, 1.8]) {
        final pts = chamferRect(38.0 - inset, 56.0 - inset, 2.0, -0.04);
        for (int i = 0; i < pts.length; i++) {
          _drawLine3D(
            canvas,
            size,
            pts[i],
            pts[(i + 1) % pts.length],
            trackLanePaint,
          );
        }
      }
    }

    // Inner deep green turf apron outside the mowed pitch
    _fillPaint.color = isDaylight
        ? const Color(0xFF15803D)
        : const Color(0xFF0B3B24);
    final double apronHx = spec.hasRunningTrack ? 35.3 : 35.5;
    final double apronHz = spec.hasRunningTrack ? 53.6 : 53.9;
    _drawPoly(
      canvas,
      size,
      chamferRect(apronHx, apronHz, 1.0, -0.025),
      _fillPaint,
    );
  }

  void _drawSkyStars(Canvas canvas, Size size) {
    _fillPaint.color = Colors.white.withValues(alpha: 0.55);
    for (int i = 0; i < _stars.length; i++) {
      final c = _toCameraSpace(_stars[i]);
      if (c.z < 5.0) continue;
      final pt = _projectCam(c, size, _frameFocal);
      if (pt.dx < 0 || pt.dx > size.width || pt.dy < 0 || pt.dy > size.height) {
        continue;
      }
      canvas.drawCircle(pt, i % 4 == 0 ? 1.5 : 0.9, _fillPaint);
    }
  }

  void _drawPitchMarkings(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.94)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    _drawLine3D(
      canvas,
      size,
      const _P3(-34, 0.02, -52.5),
      const _P3(34, 0.02, -52.5),
      linePaint,
    );
    _drawLine3D(
      canvas,
      size,
      const _P3(34, 0.02, -52.5),
      const _P3(34, 0.02, 52.5),
      linePaint,
    );
    _drawLine3D(
      canvas,
      size,
      const _P3(34, 0.02, 52.5),
      const _P3(-34, 0.02, 52.5),
      linePaint,
    );
    _drawLine3D(
      canvas,
      size,
      const _P3(-34, 0.02, 52.5),
      const _P3(-34, 0.02, -52.5),
      linePaint,
    );
    _drawLine3D(
      canvas,
      size,
      const _P3(-34, 0.02, 0),
      const _P3(34, 0.02, 0),
      linePaint,
    );

    const segs = 32;
    for (int i = 0; i < segs; i++) {
      final a0 = (i / segs) * math.pi * 2;
      final a1 = ((i + 1) / segs) * math.pi * 2;
      _drawLine3D(
        canvas,
        size,
        _P3(math.cos(a0) * 9.15, 0.02, math.sin(a0) * 9.15),
        _P3(math.cos(a1) * 9.15, 0.02, math.sin(a1) * 9.15),
        linePaint,
      );
    }

    final centerCam = _toCameraSpace(const _P3(0, 0.03, 0));
    if (centerCam.z >= 1.0) {
      _fillPaint.color = Colors.white;
      canvas.drawCircle(
        _projectCam(centerCam, size, _frameFocal),
        3.0,
        _fillPaint,
      );
    }

    for (final sign in [-1.0, 1.0]) {
      final zEnd = sign * 52.5;
      final zPen = sign * (52.5 - 16.5);
      final zSix = sign * (52.5 - 5.5);

      _drawLine3D(
        canvas,
        size,
        _P3(-20.16, 0.02, zEnd),
        _P3(-20.16, 0.02, zPen),
        linePaint,
      );
      _drawLine3D(
        canvas,
        size,
        _P3(-20.16, 0.02, zPen),
        _P3(20.16, 0.02, zPen),
        linePaint,
      );
      _drawLine3D(
        canvas,
        size,
        _P3(20.16, 0.02, zPen),
        _P3(20.16, 0.02, zEnd),
        linePaint,
      );

      _drawLine3D(
        canvas,
        size,
        _P3(-9.16, 0.02, zEnd),
        _P3(-9.16, 0.02, zSix),
        linePaint,
      );
      _drawLine3D(
        canvas,
        size,
        _P3(-9.16, 0.02, zSix),
        _P3(9.16, 0.02, zSix),
        linePaint,
      );
      _drawLine3D(
        canvas,
        size,
        _P3(9.16, 0.02, zSix),
        _P3(9.16, 0.02, zEnd),
        linePaint,
      );

      final spotZ = sign * (52.5 - 11.0);
      const arcSegs = 12;
      for (int i = 0; i < arcSegs; i++) {
        final t0 = -0.92 + (1.84 / arcSegs) * i;
        final t1 = -0.92 + (1.84 / arcSegs) * (i + 1);
        final a0 = sign < 0 ? math.pi / 2 + t0 : -math.pi / 2 + t0;
        final a1 = sign < 0 ? math.pi / 2 + t1 : -math.pi / 2 + t1;
        _drawLine3D(
          canvas,
          size,
          _P3(math.cos(a0) * 9.15, 0.02, spotZ + math.sin(a0) * 9.15),
          _P3(math.cos(a1) * 9.15, 0.02, spotZ + math.sin(a1) * 9.15),
          linePaint,
        );
      }
    }
  }

  void _drawPlayersAndBall(Canvas canvas, Size size) {
    final shadowPaint = Paint()..color = Colors.black.withValues(alpha: 0.35);
    final whiteTrim = Paint()..color = Colors.white;

    void drawTeam(List<_P3> positions, Color jerseyColor) {
      final jerseyPaint = Paint()..color = jerseyColor;
      for (final p in positions) {
        final baseCam = _toCameraSpace(p);
        if (baseCam.z < 2.0) continue;
        final headCam = _toCameraSpace(_P3(p.x, 1.75, p.z));
        if (headCam.z < 2.0) continue;

        final bPt = _projectCam(baseCam, size, _frameFocal);
        final hPt = _projectCam(headCam, size, _frameFocal);
        if (bPt.dx < -30 ||
            bPt.dx > size.width + 30 ||
            bPt.dy < -30 ||
            bPt.dy > size.height + 30) {
          continue;
        }
        final h = math.max(2.0, bPt.dy - hPt.dy);
        final w = math.max(1.2, h * 0.38);

        canvas.drawOval(
          Rect.fromCenter(center: bPt, width: w * 1.4, height: w * 0.6),
          shadowPaint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(
              bPt.dx - w / 2,
              hPt.dy + h * 0.25,
              bPt.dx + w / 2,
              bPt.dy,
            ),
            Radius.circular(w * 0.35),
          ),
          jerseyPaint,
        );
        canvas.drawCircle(
          Offset(bPt.dx, hPt.dy + h * 0.14),
          math.max(0.9, w * 0.36),
          whiteTrim,
        );
      }
    }

    drawTeam(_homePlayers, const Color(0xFFDC2626));
    drawTeam(_awayPlayers, const Color(0xFF2563EB));

    final ballCam = _toCameraSpace(const _P3(0, 0.2, 0));
    if (ballCam.z >= 1.5) {
      final bPos = _projectCam(ballCam, size, _frameFocal);
      final r = (18.0 / ballCam.z).clamp(1.6, 5.0);
      canvas.drawCircle(bPos, r, whiteTrim);
    }
  }

  void _drawCornerFlags(Canvas canvas, Size size) {
    final polePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.6;
    final flagPaint = Paint()..color = const Color(0xFFEF4444);

    for (final sx in [-34.0, 34.0]) {
      for (final sz in [-52.5, 52.5]) {
        _drawLine3D(canvas, size, _P3(sx, 0, sz), _P3(sx, 1.5, sz), polePaint);
        _drawPoly(canvas, size, [
          _P3(sx, 1.5, sz),
          _P3(sx - (sx > 0 ? 0.8 : -0.8), 1.35, sz),
          _P3(sx, 1.15, sz),
        ], flagPaint);
      }
    }
  }

  void _drawGoal(
    Canvas canvas,
    Size size, {
    required double zPos,
    required double backDir,
  }) {
    final postPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke;

    final netPaint = Paint()
      ..color = Colors.white.withValues(alpha: isDaylight ? 0.55 : 0.35)
      ..strokeWidth = 1.0;

    final zBack = zPos + backDir * 2.2;
    const h = 2.44;
    const w = 3.66;

    _drawLine3D(canvas, size, _P3(-w, 0, zPos), _P3(-w, h, zPos), postPaint);
    _drawLine3D(canvas, size, _P3(w, 0, zPos), _P3(w, h, zPos), postPaint);
    _drawLine3D(canvas, size, _P3(-w, h, zPos), _P3(w, h, zPos), postPaint);

    _drawLine3D(
      canvas,
      size,
      _P3(-w, h, zPos),
      _P3(-w, h * 0.9, zBack),
      netPaint,
    );
    _drawLine3D(
      canvas,
      size,
      _P3(w, h, zPos),
      _P3(w, h * 0.9, zBack),
      netPaint,
    );
    _drawLine3D(
      canvas,
      size,
      _P3(-w, h * 0.9, zBack),
      _P3(w, h * 0.9, zBack),
      netPaint,
    );
    _drawLine3D(canvas, size, _P3(-w, 0, zPos), _P3(-w, 0, zBack), netPaint);
    _drawLine3D(canvas, size, _P3(w, 0, zPos), _P3(w, 0, zBack), netPaint);
    _drawLine3D(
      canvas,
      size,
      _P3(-w, 0, zBack),
      _P3(-w, h * 0.9, zBack),
      netPaint,
    );
    _drawLine3D(
      canvas,
      size,
      _P3(w, 0, zBack),
      _P3(w, h * 0.9, zBack),
      netPaint,
    );
  }

  void _drawSurroundingDecor(
    Canvas canvas,
    Size size,
    StadiumArchitectureSpec spec,
  ) {
    final double prox = spec.frontProximityOffset;
    final double liftY = spec.threeTierBowl ? 2.6 : 0.0;
    final double endDrop = spec.saddleRoofEnds ? -1.4 : 0.0;

    final trussPaint = Paint()
      ..color = (isDaylight ? const Color(0xFF94A3B8) : const Color(0xFF475569))
          .withValues(alpha: 0.4)
      ..strokeWidth = 1.2;
    for (int i = -3; i <= 3; i++) {
      final x = i * 12.0;
      _drawLine3D(
        canvas,
        size,
        _P3(x, 25.0 + liftY + endDrop, -(84 + prox)),
        _P3(x * 0.9, 23.9 + liftY + endDrop, -(60 + prox)),
        trussPaint,
      );
      _drawLine3D(
        canvas,
        size,
        _P3(x, 25.0 + liftY + endDrop, 84 + prox),
        _P3(x * 0.9, 23.9 + liftY + endDrop, 60 + prox),
        trussPaint,
      );
    }
    for (int i = -4; i <= 4; i++) {
      final z = i * 14.0;
      _drawLine3D(
        canvas,
        size,
        _P3(-(66 + prox), 25.0 + liftY, z),
        _P3(-(42 + prox), 23.9 + liftY, z * 0.9),
        trussPaint,
      );
      _drawLine3D(
        canvas,
        size,
        _P3(66 + prox, 25.0 + liftY, z),
        _P3(42 + prox, 23.9 + liftY, z * 0.9),
        trussPaint,
      );
    }

    final roofLedPaint = Paint()
      ..color = spec.exteriorLedBands.last.withValues(
        alpha: isDaylight ? 0.45 : 0.72,
      )
      ..strokeWidth = 1.8;
    _drawLine3D(
      canvas,
      size,
      _P3(-(40 + prox), 23.9 + liftY + endDrop, -(60 + prox)),
      _P3(40 + prox, 23.9 + liftY + endDrop, -(60 + prox)),
      roofLedPaint,
    );
    _drawLine3D(
      canvas,
      size,
      _P3(-(40 + prox), 23.9 + liftY + endDrop, 60 + prox),
      _P3(40 + prox, 23.9 + liftY + endDrop, 60 + prox),
      roofLedPaint,
    );
    _drawLine3D(
      canvas,
      size,
      _P3(-(42 + prox), 23.9 + liftY, -(58 + prox)),
      _P3(-(42 + prox), 23.9 + liftY, 58 + prox),
      roofLedPaint,
    );
    _drawLine3D(
      canvas,
      size,
      _P3(42 + prox, 23.9 + liftY, -(58 + prox)),
      _P3(42 + prox, 23.9 + liftY, 58 + prox),
      roofLedPaint,
    );

    _drawCrowdSpeckles(canvas, size, spec);
    _drawScoreboardScreen(
      canvas,
      size,
      spec: spec,
      zSign: -1.0,
      insetZ: -(78.45 + prox),
      yLift: liftY * 0.5,
    );
    _drawScoreboardScreen(
      canvas,
      size,
      spec: spec,
      zSign: 1.0,
      insetZ: 78.45 + prox,
      yLift: liftY * 0.5,
    );
  }

  void _drawCrowdSpeckles(
    Canvas canvas,
    Size size,
    StadiumArchitectureSpec spec,
  ) {
    final p0 = Paint()
      ..color = spec.crowdSpeckleColors[0].withValues(alpha: 0.55);
    final p1 = Paint()
      ..color = spec.crowdSpeckleColors[1].withValues(alpha: 0.45);
    final p2 = Paint()
      ..color = spec.crowdSpeckleColors[2].withValues(alpha: 0.45);
    final prox = spec.frontProximityOffset;

    void drawSpeckle(_P3 p, int seed) {
      final c = _toCameraSpace(p);
      if (c.z < 12.0) return;
      final pt = _projectCam(c, size, _frameFocal);
      if (pt.dx < 0 || pt.dx > size.width || pt.dy < 0 || pt.dy > size.height) {
        return;
      }
      final paint = seed % 5 == 0 ? p2 : (seed % 2 == 0 ? p0 : p1);
      canvas.drawCircle(pt, (75.0 / c.z).clamp(1.0, 2.2), paint);
    }

    for (int i = 0; i < 42; i++) {
      final t = (i % 7) / 7.0;
      final u = ((i * 19) % 100) / 100.0;
      final y = 3.5 + t * (spec.threeTierBowl ? 21.0 : 17.5);
      drawSpeckle(_P3(-34 + u * 68, y, -(60 + prox) - t * 20), i);
      drawSpeckle(_P3(-34 + u * 68, y, (60 + prox) + t * 20), i + 1);
      drawSpeckle(_P3(-(42 + prox) - t * 20, y, -50 + u * 100), i + 2);
      drawSpeckle(_P3((42 + prox) + t * 20, y, -50 + u * 100), i + 3);
    }
  }

  void _drawScoreboardScreen(
    Canvas canvas,
    Size size, {
    required StadiumArchitectureSpec spec,
    required double zSign,
    required double insetZ,
    double yLift = 0.0,
  }) {
    // Only render LED display when camera is in front (pitch-side) of this videotron
    final double facingDist = (camPos.z - insetZ) * (-zSign);
    if (facingDist < 1.5) return;

    const double halfWidthMeters = 15.4;
    const double yBotBase = 20.05;
    const double yTopBase = 25.55;
    const double panelW = 560.0;
    const double panelH = 100.0;

    final double yBot = yBotBase + yLift;
    final double yTop = yTopBase + yLift;
    // Flip horizontal tangent (+X for North -Z, -X for South +Z) so match schedule reads un-mirrored.
    final double originX = zSign < 0 ? -halfWidthMeters : halfWidthMeters;
    final double spanX = zSign < 0
        ? halfWidthMeters * 2.0
        : -halfWidthMeters * 2.0;
    final double spanY = yBot - yTop; // -5.5m downwards along +v

    final pose = poseListenable?.value;
    final activeYaw = pose?.yaw ?? yaw;
    final activePitch = pose?.pitch ?? pitch;
    final m = StadiumPovCanvas.computePlaneProjectiveMatrix(
      camPos: camPos,
      yaw: activeYaw,
      pitch: activePitch,
      focal: _frameFocal,
      halfW: _frameHalfW,
      halfH: _frameHalfH,
      originX: originX,
      originY: yTop,
      originZ: insetZ,
      uVecX: spanX,
      uVecY: 0.0,
      uVecZ: 0.0,
      vVecX: 0.0,
      vVecY: spanY,
      vVecZ: 0.0,
      panelW: panelW,
      panelH: panelH,
    );

    if (m == null) {
      _fillPaint.color = const Color(0xFF071329);
      _drawPoly(canvas, size, [
        _P3(-halfWidthMeters, yBot, insetZ),
        _P3(halfWidthMeters, yBot, insetZ),
        _P3(halfWidthMeters, yTop, insetZ),
        _P3(-halfWidthMeters, yTop, insetZ),
      ], _fillPaint);
      return;
    }

    // Frustum cull whole 3D LED board in screen space
    Offset mapPt(double u, double v) {
      final w = m[3] * u + m[7] * v + m[15];
      final x = (m[0] * u + m[4] * v + m[12]) / w;
      final y = (m[1] * u + m[5] * v + m[13]) / w;
      return Offset(x, y);
    }

    final tl = mapPt(0, 0);
    final tr = mapPt(panelW, 0);
    final br = mapPt(panelW, panelH);
    final bl = mapPt(0, panelH);
    final minSx = math.min(math.min(tl.dx, tr.dx), math.min(br.dx, bl.dx));
    final maxSx = math.max(math.max(tl.dx, tr.dx), math.max(br.dx, bl.dx));
    final minSy = math.min(math.min(tl.dy, tr.dy), math.min(br.dy, bl.dy));
    final maxSy = math.max(math.max(tl.dy, tr.dy), math.max(br.dy, bl.dy));
    if (maxSx < -30 ||
        minSx > size.width + 30 ||
        maxSy < -30 ||
        minSy > size.height + 30 ||
        (tr - tl).distance < 6.0) {
      return;
    }

    canvas.save();
    canvas.transform(m);
    canvas.clipRect(const Rect.fromLTWH(0, 0, panelW, panelH));
    _paintVideotronContent(canvas, spec: spec, panelW: panelW, panelH: panelH);
    canvas.restore();
  }

  void _paintVideotronContent(
    Canvas canvas, {
    required StadiumArchitectureSpec spec,
    required double panelW,
    required double panelH,
  }) {
    final MatchInfo? activeMatch = match;
    final String venueCode =
        activeMatch?.venueShortCode ?? spec.stadiumId.toUpperCase();
    final String venueCity = activeMatch?.venueCity.toUpperCase() ?? 'NASIONAL';
    final String competition =
        activeMatch?.competition.toUpperCase() ?? 'PERTANDINGAN RESMI';
    final String homeTeam = activeMatch?.homeTeam.toUpperCase() ?? 'TUAN RUMAH';
    final String awayTeam = activeMatch?.awayTeam.toUpperCase() ?? 'TIM TAMU';
    final String kickoff = activeMatch?.kickoffLabel.toUpperCase() ?? 'SOON';
    final String countdown =
        activeMatch?.countdownLabel.toUpperCase() ?? 'MATCHDAY';
    final String stadiumFull =
        activeMatch?.stadiumName.toUpperCase() ?? 'STADION NASIONAL';
    final Color brandAccent =
        activeMatch?.venueAccentColor ?? spec.mezzanineAccentColor;

    // 1. Deep LED obsidian matrix backing
    const rect = Rect.fromLTWH(0, 0, 560, 100);
    _fillPaint.shader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF040B1B), Color(0xFF0B1833), Color(0xFF050D20)],
    ).createShader(rect);
    canvas.drawRect(rect, _fillPaint);
    _fillPaint.shader = null;

    // 2. Subtle stadium-colored LED bezel glow & modular hardware grid seams
    _strokePaint
      ..color = Colors.white.withValues(alpha: 0.045)
      ..strokeWidth = 1.0;
    for (int col = 1; col < 8; col++) {
      final gx = col * 70.0;
      canvas.drawLine(Offset(gx, 0), Offset(gx, panelH), _strokePaint);
    }
    canvas.drawLine(const Offset(0, 24), Offset(panelW, 24), _strokePaint);
    canvas.drawLine(const Offset(0, 80), Offset(panelW, 80), _strokePaint);

    // Helper for uniform horizontal fit inside any virtual videotron zone
    void drawFittedText({
      required String text,
      required double fontSize,
      required Color color,
      required FontWeight weight,
      required double boxLeft,
      required double boxWidth,
      required double centerY,
      double letterSpacing = 0.4,
      int align = 0, // -1 = left, 0 = center, 1 = right
    }) {
      final tp = _CachedTextPainterPool.get(
        text,
        fontSize,
        color,
        weight,
        letterSpacing: letterSpacing,
      );
      final double scale = tp.width > boxWidth && boxWidth > 0
          ? (boxWidth / tp.width).clamp(0.42, 1.0)
          : 1.0;
      final double drawW = tp.width * scale;
      final double drawH = tp.height * scale;
      final double xPos = switch (align) {
        -1 => boxLeft,
        1 => boxLeft + boxWidth - drawW,
        _ => boxLeft + (boxWidth - drawW) * 0.5,
      };
      final double yPos = centerY - drawH * 0.5;
      canvas.save();
      canvas.translate(xPos, yPos);
      if (scale < 0.999) {
        canvas.scale(scale, scale);
      }
      tp.paint(canvas, Offset.zero);
      canvas.restore();
    }

    // 3. Top Header Strip: Stadium Badge + Competition + Live Countdown
    _fillPaint.color = const Color(0xFF09142B);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 560, 24), _fillPaint);

    final venueRRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(8, 3, 156, 18),
      const Radius.circular(4),
    );
    _fillPaint.color = brandAccent;
    canvas.drawRRect(venueRRect, _fillPaint);

    drawFittedText(
      text: '$venueCode • $venueCity',
      fontSize: 9.5,
      color:
          ThemeData.estimateBrightnessForColor(brandAccent) == Brightness.light
          ? const Color(0xFF060A13)
          : Colors.white,
      weight: FontWeight.w900,
      boxLeft: 13,
      boxWidth: 146,
      centerY: 12,
      letterSpacing: 0.4,
    );

    drawFittedText(
      text: competition,
      fontSize: 9.5,
      color: const Color(0xFFBAE6FD),
      weight: FontWeight.w800,
      boxLeft: 170,
      boxWidth: 234,
      centerY: 12,
      letterSpacing: 0.6,
    );

    // Live pulsing dot + Kickoff Countdown pill on top-right
    final liveRRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(412, 3, 140, 18),
      const Radius.circular(4),
    );
    _fillPaint.color = const Color(0xFF132240);
    canvas.drawRRect(liveRRect, _fillPaint);
    _fillPaint.color = const Color(0xFFEF4444);
    canvas.drawCircle(const Offset(423, 12), 3.2, _fillPaint);

    drawFittedText(
      text: countdown,
      fontSize: 9.0,
      color: const Color(0xFFFDE68A),
      weight: FontWeight.w800,
      boxLeft: 431,
      boxWidth: 115,
      centerY: 12,
      letterSpacing: 0.3,
      align: -1,
    );

    // 4. Hero Matchup Stage: Home Crest + Team | Schedule Box | Away Team + Crest
    void drawTeamCrest(double cx, double cy, String teamName) {
      final col = TeamVisualHelper.color(teamName);
      final code = TeamVisualHelper.code(teamName);
      _fillPaint.color = col;
      canvas.drawCircle(Offset(cx, cy), 17, _fillPaint);
      _strokePaint
        ..color = Colors.white.withValues(alpha: 0.72)
        ..strokeWidth = 1.6;
      canvas.drawCircle(Offset(cx, cy), 17, _strokePaint);
      drawFittedText(
        text: code,
        fontSize: 10.5,
        color: Colors.white,
        weight: FontWeight.w900,
        boxLeft: cx - 13,
        boxWidth: 26,
        centerY: cy,
        letterSpacing: 0.4,
      );
    }

    drawTeamCrest(33, 52, activeMatch?.homeTeam ?? homeTeam);
    drawFittedText(
      text: homeTeam,
      fontSize: 20.0,
      color: Colors.white,
      weight: FontWeight.w900,
      boxLeft: 58,
      boxWidth: 156,
      centerY: 52,
      letterSpacing: 0.6,
      align: -1,
    );

    // Center Match Schedule Plate
    final centerPlate = RRect.fromRectAndRadius(
      const Rect.fromLTWH(222, 29, 116, 46),
      const Radius.circular(6),
    );
    _fillPaint.color = const Color(0xFF0E1D3B);
    canvas.drawRRect(centerPlate, _fillPaint);
    _strokePaint
      ..color = brandAccent.withValues(alpha: 0.78)
      ..strokeWidth = 1.2;
    canvas.drawRRect(centerPlate, _strokePaint);

    drawFittedText(
      text: 'VS',
      fontSize: 13.0,
      color: const Color(0xFF38BDF8),
      weight: FontWeight.w900,
      boxLeft: 226,
      boxWidth: 108,
      centerY: 39,
      letterSpacing: 1.2,
    );
    drawFittedText(
      text: kickoff,
      fontSize: 10.5,
      color: const Color(0xFFFDE68A),
      weight: FontWeight.w800,
      boxLeft: 226,
      boxWidth: 108,
      centerY: 56,
      letterSpacing: 0.3,
    );
    drawFittedText(
      text: 'JADWAL RESMI',
      fontSize: 7.5,
      color: const Color(0xFF94A3B8),
      weight: FontWeight.w700,
      boxLeft: 226,
      boxWidth: 108,
      centerY: 68,
      letterSpacing: 0.8,
    );

    drawFittedText(
      text: awayTeam,
      fontSize: 20.0,
      color: Colors.white,
      weight: FontWeight.w900,
      boxLeft: 346,
      boxWidth: 156,
      centerY: 52,
      letterSpacing: 0.6,
      align: 1,
    );
    drawTeamCrest(527, 52, activeMatch?.awayTeam ?? awayTeam);

    // 5. Bottom Official Stadium Venue Banner
    _fillPaint.color = const Color(0xFF040916);
    canvas.drawRect(const Rect.fromLTWH(0, 80, 560, 20), _fillPaint);
    drawFittedText(
      text: stadiumFull,
      fontSize: 8.5,
      color: const Color(0xFFE0F2FE),
      weight: FontWeight.w700,
      boxLeft: 12,
      boxWidth: panelW - 24,
      centerY: 90,
      letterSpacing: 0.8,
    );

    // Crisp illuminated LED bezel border
    _strokePaint
      ..color = brandAccent.withValues(alpha: 0.85)
      ..strokeWidth = 2.0;
    canvas.drawRect(const Rect.fromLTWH(1, 1, 558, 98), _strokePaint);
  }

  void _drawCachedCurrentStand(
    Canvas canvas,
    Size size,
    _CachedStadiumScene scene,
  ) {
    final rCam = currentSeat.rowIndex.clamp(0, 7);

    void drawAisles(
      List<_BakedAisleData> aisles,
      int orderMode,
      bool eyeBelow,
    ) {
      for (int i = 0; i < aisles.length; i++) {
        final a = aisles[i];
        if (orderMode == 0) {
          _renderSolidFaces(canvas, a.facesSorted);
        } else {
          final list = eyeBelow ? a.facesEyeBelow : a.facesEyeAbove;
          for (int j = 0; j < list.length; j++) {
            final face = list[j];
            final dx = face.cx - camPos.x;
            final dy = face.cy - camPos.y;
            final dz = face.cz - camPos.z;
            final x1 = -dx * _frameCosY + dz * _frameSinY;
            final z1 = dx * _frameSinY + dz * _frameCosY;
            final y2 = dy * _frameCosP - z1 * _frameSinP;
            final z2 = dy * _frameSinP + z1 * _frameCosP;
            final r = face.radius;
            if (z2 + r < 0.45) continue;
            if (z2 > r &&
                ((x1.abs() - r) > z2 * _frameMaxSlopeX + 1.0 ||
                    (y2.abs() - r) > z2 * _frameMaxSlopeY + 1.0)) {
              continue;
            }
            face.sortDepth = x1 * x1 + y2 * y2 + z2 * z2;
            _drawFaceFast(canvas, face, 0.45, true);
          }
        }

        final bc = _toCameraSpace(
          _P3(a.badgePos.x, a.badgePos.y, a.badgePos.z),
        );
        if (bc.z > 1.0 &&
            bc.z < 20.0 &&
            bc.x.abs() <= bc.z * _frameMaxSlopeX + 0.5) {
          final pt = _projectCam(bc, size, _frameFocal);
          final tp = _CachedTextPainterPool.get(
            a.rowLabel,
            (110.0 / bc.z).clamp(7.0, 13.0),
            Colors.amber.shade300.withValues(alpha: 0.92),
            FontWeight.w900,
          );
          tp.paint(canvas, Offset(pt.dx - tp.width / 2, pt.dy - tp.height / 2));
        }
      }
    }

    void drawRowItems(List<_BakedRowItem> items) {
      for (int i = 0; i < items.length; i++) {
        final item = items[i];
        final dx = item.cx - camPos.x;
        final dy = item.cy - camPos.y;
        final dz = item.cz - camPos.z;
        final x1 = -dx * _frameCosY + dz * _frameSinY;
        final z1 = dx * _frameSinY + dz * _frameCosY;
        final y2 = dy * _frameCosP - z1 * _frameSinP;
        final z2 = dy * _frameSinP + z1 * _frameCosP;

        if (z2 < -0.9 || z2 > 36.0) continue;
        if (z2 > 0.6 &&
            ((x1.abs() - 1.2) > z2 * _frameMaxSlopeX + 0.5 ||
                (y2.abs() - 1.2) > z2 * _frameMaxSlopeY + 0.5)) {
          continue;
        }

        final faces = z2 < 12.0 ? item.highFaces : item.farFaces;
        _renderSolidFaces(canvas, faces);

        if (!item.isHandrail &&
            item.seatNumber != null &&
            item.labelPos != null &&
            z2 >= 0.85 &&
            z2 < 13.5) {
          final lp = item.labelPos!;
          final lc = _toCameraSpace(_P3(lp.x, lp.y, lp.z));
          if (lc.z >= 0.85) {
            final pt = _projectCam(lc, size, _frameFocal);
            if (pt.dx >= -20 &&
                pt.dx <= _frameWidth + 20 &&
                pt.dy >= -20 &&
                pt.dy <= _frameHeight + 20) {
              final tp = _CachedTextPainterPool.get(
                '${item.seatNumber}',
                (64.0 / z2).clamp(7.0, 13.0),
                item.labelColor.withValues(alpha: 0.94),
                FontWeight.w800,
              );
              tp.paint(
                canvas,
                Offset(pt.dx - tp.width / 2, pt.dy - tp.height / 2),
              );
            }
          }
        }
      }
    }

    // (0) Upper Tier Columns, Upper Tier Steps, Concourse Wall & Floor (strictly behind Row 7)
    _renderSolidFaces(canvas, scene.upperCols);
    _renderSolidFaces(canvas, scene.upperTierSteps);
    _renderSolidFaces(canvas, scene.concourseWall);
    _renderSolidFaces(canvas, scene.concourseFloor);

    // (a) Upper rows r = 7 down to rCam + 1 (behind viewer, outer-to-inner)
    for (int r = 7; r > rCam; r--) {
      final row = scene.rows[r];
      final bool eyeBelowFloor = camPos.y < row.floorY - 0.02;
      _renderSolidFaces(canvas, row.wingWalls);
      if (eyeBelowFloor) {
        drawRowItems(row.sortedItems);
        _renderSolidFaces(canvas, row.seatingTreads);
        drawAisles(row.aisles, 1, true);
        _renderSolidFaces(canvas, row.seatingRisersAndNosing);
      } else {
        _renderSolidFaces(canvas, row.seatingRisersAndNosing);
        drawAisles(row.aisles, 1, false);
        _renderSolidFaces(canvas, row.seatingTreads);
        _renderSolidFaces(canvas, row.seatingRailBeam);
        drawRowItems(row.sortedItems);
      }
    }

    // (b) Pitch retaining wall + front tempered glass balustrade at Row A
    _renderSolidFaces(canvas, scene.pitchWallAndRail);
    _fillPaint.color = const Color(0xFF38BDF8).withValues(alpha: 0.14);
    for (int i = 0; i < scene.glassPaneQuads.length; i++) {
      _drawPoly(canvas, size, scene.glassPaneQuads[i], _fillPaint);
    }

    // (c) Lower rows r = 0 up to rCam - 1 (pitch-side, far-to-near)
    for (int r = 0; r < rCam; r++) {
      final row = scene.rows[r];
      _renderSolidFaces(canvas, row.wingWalls);
      _renderSolidFaces(canvas, row.seatingRisersAndNosing);
      drawAisles(row.aisles, -1, false);
      _renderSolidFaces(canvas, row.seatingTreads);
      _renderSolidFaces(canvas, row.seatingRailBeam);
      drawRowItems(row.sortedItems);
    }

    // (d) Camera's own row rCam
    final camRow = scene.rows[rCam];
    _renderSolidFaces(canvas, camRow.wingWalls);
    _renderSolidFaces(canvas, camRow.seatingRisersAndNosing);
    drawAisles(camRow.aisles, 0, false);
    _renderSolidFaces(canvas, camRow.seatingTreads);
    _renderSolidFaces(canvas, camRow.seatingRailBeam);
    drawRowItems(camRow.sortedItems);
  }

  void _drawFloodlights(
    Canvas canvas,
    Size size,
    List<SolidFace3D> towerFaces,
    StadiumArchitectureSpec spec,
  ) {
    _renderSolidFaces(canvas, towerFaces, nearZ: 0.75);

    if (isDaylight) return;

    for (final rig in _CachedStadiumScene.floodlightRigsFor(spec)) {
      final horizLen = math.sqrt(rig.x * rig.x + rig.z * rig.z);
      final inX = -rig.x / horizLen;
      final inZ = -rig.z / horizLen;
      final podWorld = _P3(rig.x + inX * 1.4, rig.y + 0.35, rig.z + inZ * 1.4);
      final c = _toCameraSpace(podWorld);
      if (c.z < 10.0) continue; // Ignore overhead/behind-seat pods

      final pt = _projectCam(c, size, _frameFocal);
      if (!pt.dx.isFinite || !pt.dy.isFinite) continue;

      // Soft feathered volumetric cone descending toward midfield without stiff hard edges
      final targetMid = _P3(rig.x * 0.14, 0.0, rig.z * 0.14);
      final cEnd = _toCameraSpace(targetMid);
      if (cEnd.z >= 1.5) {
        final endPt = _projectCam(cEnd, size, _frameFocal);
        final span = 18.0;
        final beamPoly = [
          podWorld,
          _P3(targetMid.x - rig.tx * span, 0.0, targetMid.z - rig.tz * span),
          _P3(targetMid.x + rig.tx * span, 0.0, targetMid.z + rig.tz * span),
        ];
        final polyBounds = _prepareProjectedPoly(beamPoly);
        if (polyBounds != null &&
            endPt.dx.isFinite &&
            endPt.dy.isFinite &&
            (endPt - pt).distance > 8.0) {
          final beamRect = Rect.fromPoints(pt, endPt).inflate(2.0);
          if (!beamRect.isEmpty &&
              beamRect.width.isFinite &&
              beamRect.height.isFinite) {
            Alignment alignInRect(Offset p, Rect r) => Alignment(
              ((p.dx - r.left) / r.width) * 2.0 - 1.0,
              ((p.dy - r.top) / r.height) * 2.0 - 1.0,
            );
            _fillPaint.shader = LinearGradient(
              begin: alignInRect(pt, beamRect),
              end: alignInRect(endPt, beamRect),
              stops: const [0.0, 0.28, 0.65, 0.96],
              colors: [
                const Color(0xFFE0F2FE).withValues(alpha: 0.11),
                const Color(0xFFBAE6FD).withValues(alpha: 0.045),
                const Color(0xFF7DD3FC).withValues(alpha: 0.012),
                Colors.transparent,
              ],
            ).createShader(beamRect);
            canvas.drawPath(_scratchPath, _fillPaint);
            _fillPaint.shader = null;
          }
        }
      }

      // Smooth RadialGradient glare bloom replacing concentric hard circles
      if (pt.dx < -45 ||
          pt.dx > size.width + 45 ||
          pt.dy < -45 ||
          pt.dy > size.height + 45) {
        continue;
      }
      final double flareR = (540.0 / c.z).clamp(11.0, 34.0);
      final flareRect = Rect.fromCircle(center: pt, radius: flareR);
      _fillPaint.shader = RadialGradient(
        stops: const [0.0, 0.22, 0.56, 1.0],
        colors: [
          Colors.white.withValues(alpha: 0.88),
          const Color(0xFFE0F2FE).withValues(alpha: 0.30),
          const Color(0xFF38BDF8).withValues(alpha: 0.08),
          Colors.transparent,
        ],
      ).createShader(flareRect);
      canvas.drawCircle(pt, flareR, _fillPaint);
      _fillPaint.shader = null;
    }
  }

  @override
  bool shouldRepaint(covariant _StadiumPovPainter oldDelegate) {
    return oldDelegate.camPos.x != camPos.x ||
        oldDelegate.camPos.y != camPos.y ||
        oldDelegate.camPos.z != camPos.z ||
        oldDelegate.yaw != yaw ||
        oldDelegate.pitch != pitch ||
        oldDelegate.fovDegrees != fovDegrees ||
        oldDelegate.currentSeat.id != currentSeat.id ||
        oldDelegate.isDaylight != isDaylight ||
        oldDelegate.standSeats != standSeats ||
        oldDelegate.poseListenable != poseListenable ||
        oldDelegate.match?.id != match?.id ||
        (oldDelegate.match?.stadiumId ?? 'gbk') != (match?.stadiumId ?? 'gbk');
  }
}
