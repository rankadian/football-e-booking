import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/stadium_models.dart';
import '../state/booking_controller.dart';
import 'seat_pov_3d_viewer.dart';

enum _CompareFocusTarget {
  center('Tengah Lapangan', 0.0, 0.0, 0.0),
  northGoal('Gawang Utara', 0.0, 1.0, -52.5),
  southGoal('Gawang Selatan', 0.0, 1.0, 52.5);

  final String label;
  final double tx;
  final double ty;
  final double tz;

  const _CompareFocusTarget(this.label, this.tx, this.ty, this.tz);
}

/// Interactive bottom sheet displaying two live 3D Seat POV cameras (Candidate A vs B)
/// with synchronized panning, stand/seat steppers, sightline metrics, and price difference.
class PovComparisonSheet extends StatefulWidget {
  final BookingController controller;
  final StadiumStand initialStandA;
  final SeatEntity initialSeatA;
  final StadiumStand initialStandB;
  final SeatEntity initialSeatB;
  final String Function(int amount) formatIdr;
  final void Function(StadiumStand stand, SeatEntity seat) onChooseSeat;
  final VoidCallback onClose;

  const PovComparisonSheet({
    super.key,
    required this.controller,
    required this.initialStandA,
    required this.initialSeatA,
    required this.initialStandB,
    required this.initialSeatB,
    required this.formatIdr,
    required this.onChooseSeat,
    required this.onClose,
  });

  @override
  State<PovComparisonSheet> createState() => _PovComparisonSheetState();
}

class _PovComparisonSheetState extends State<PovComparisonSheet> {
  static const double _minPitch = -0.78;
  static const double _maxPitch = 0.72;

  late StadiumStand _standA;
  late SeatEntity _seatA;
  late StadiumStand _standB;
  late SeatEntity _seatB;

  bool _isDaylight = true;
  _CompareFocusTarget _focusTarget = _CompareFocusTarget.center;
  double _panDeltaYaw = 0.0;
  double _panDeltaPitch = 0.0;

  @override
  void initState() {
    super.initState();
    _standA = widget.initialStandA;
    _seatA = widget.initialSeatA;
    _standB = widget.initialStandB;
    _seatB = widget.initialSeatB;
  }

  ({SeatPosition3D pos, double yaw, double pitch, double distMeters}) _poseFor(
    StadiumStand stand,
    SeatEntity seat,
  ) {
    final pos = StadiumTribuneMetrics.eyePositionForSeat(
      seat,
      stand.side,
      stadiumId: widget.controller.match.stadiumId,
    );
    final dx = _focusTarget.tx - pos.x;
    final dy = _focusTarget.ty - pos.y;
    final dz = _focusTarget.tz - pos.z;
    final horiz = math.sqrt(dx * dx + dz * dz);
    final baseYaw = math.atan2(dx, dz);
    final basePitch = math.atan2(dy, math.max(0.1, horiz));
    final dist = math.sqrt(pos.x * pos.x + pos.y * pos.y + pos.z * pos.z);
    return (
      pos: pos,
      yaw: baseYaw + _panDeltaYaw,
      pitch: (basePitch + _panDeltaPitch).clamp(_minPitch, _maxPitch),
      distMeters: dist,
    );
  }

  void _stepCandidate(bool isSlotA, int deltaRowOrSeat) {
    final stand = isSlotA ? _standA : _standB;
    final current = isSlotA ? _seatA : _seatB;
    final seats = widget.controller.seatsForStandId(stand.id);
    if (seats.isEmpty) return;

    // Prefer stepping along same column across rows to contrast elevation,
    // wrapping cleanly across available rows when boundary is hit.
    final sameCol = seats.where((s) => s.colIndex == current.colIndex).toList()
      ..sort((a, b) => a.rowIndex.compareTo(b.rowIndex));
    if (sameCol.length > 1) {
      final idx = sameCol.indexWhere((s) => s.id == current.id);
      if (idx != -1) {
        final next =
            sameCol[(idx + deltaRowOrSeat + sameCol.length) % sameCol.length];
        setState(() {
          if (isSlotA) {
            _seatA = next;
          } else {
            _seatB = next;
          }
        });
        return;
      }
    }

    final idx = seats.indexWhere((s) => s.id == current.id);
    final nextIdx = idx == -1
        ? 0
        : (idx + deltaRowOrSeat + seats.length) % seats.length;
    setState(() {
      if (isSlotA) {
        _seatA = seats[nextIdx];
      } else {
        _seatB = seats[nextIdx];
      }
    });
  }

  void _changeStand(bool isSlotA, StadiumStand nextStand) {
    final seats = widget.controller.seatsForStandId(nextStand.id);
    if (seats.isEmpty) return;
    final midCol = (nextStand.seatsPerRow ~/ 2) - 1;
    final sorted = List<SeatEntity>.from(seats)
      ..sort((a, b) {
        final aScore =
            (a.status == SeatStatus.available ? 0 : 100) +
            (a.colIndex - midCol).abs() +
            (a.rowIndex - (isSlotA ? 1 : 5)).abs();
        final bScore =
            (b.status == SeatStatus.available ? 0 : 100) +
            (b.colIndex - midCol).abs() +
            (b.rowIndex - (isSlotA ? 1 : 5)).abs();
        return aScore.compareTo(bScore);
      });
    setState(() {
      if (isSlotA) {
        _standA = nextStand;
        _seatA = sorted.first;
      } else {
        _standB = nextStand;
        _seatB = sorted.first;
      }
    });
  }

  String _priceDiffSummary() {
    final diff = (_standA.priceIdr - _standB.priceIdr).abs();
    if (diff == 0) return 'Harga sama (${widget.formatIdr(_standA.priceIdr)})';
    if (_standA.priceIdr < _standB.priceIdr) {
      return 'A lebih hemat ${widget.formatIdr(diff)}';
    }
    return 'B lebih hemat ${widget.formatIdr(diff)}';
  }

  @override
  Widget build(BuildContext context) {
    final poseA = _poseFor(_standA, _seatA);
    final poseB = _poseFor(_standB, _seatB);

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 20, 10, 12),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.90,
      ),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.compare_arrows_rounded,
                  color: AppTheme.accent,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Bandingkan POV 3D (A vs B)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => setState(() => _isDaylight = !_isDaylight),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: AppTheme.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Icon(
                      _isDaylight ? Icons.wb_sunny : Icons.nightlight_round,
                      size: 15,
                      color: _isDaylight ? AppTheme.vipGold : Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  style: IconButton.styleFrom(
                    minimumSize: const Size(32, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: widget.onClose,
                  icon: const Icon(
                    Icons.close_rounded,
                    color: AppTheme.textSecondary,
                    size: 20,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Synchronized Camera Target Chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _CompareFocusTarget.values.map((target) {
                  final active = _focusTarget == target;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: InkWell(
                      onTap: () => setState(() {
                        _focusTarget = target;
                        _panDeltaYaw = 0.0;
                        _panDeltaPitch = 0.0;
                      }),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: active
                              ? AppTheme.accent.withValues(alpha: 0.18)
                              : AppTheme.background,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: active
                                ? AppTheme.accent
                                : Colors.white.withValues(alpha: 0.12),
                          ),
                        ),
                        child: Text(
                          target.label,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: active
                                ? AppTheme.accent
                                : AppTheme.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 10),

            _PovCandidateViewportCard(
              slotLabel: 'A',
              badgeColor: AppTheme.primary,
              stands: widget.controller.stands,
              stand: _standA,
              seat: _seatA,
              standSeats: widget.controller.seatsForStandId(_standA.id),
              match: widget.controller.match,
              camPos: poseA.pos,
              yaw: poseA.yaw,
              pitch: poseA.pitch,
              distMeters: poseA.distMeters,
              isDaylight: _isDaylight,
              formattedPrice: widget.formatIdr(_standA.priceIdr),
              onSelectStand: (st) => _changeStand(true, st),
              onStepSeat: (delta) => _stepCandidate(true, delta),
              onPanCamera: (d) => setState(() {
                _panDeltaYaw += d.dx * 0.005;
                _panDeltaPitch = (_panDeltaPitch + d.dy * 0.004).clamp(
                  -0.45,
                  0.45,
                );
              }),
            ),
            const SizedBox(height: 10),

            _PovCandidateViewportCard(
              slotLabel: 'B',
              badgeColor: AppTheme.accent,
              stands: widget.controller.stands,
              stand: _standB,
              seat: _seatB,
              standSeats: widget.controller.seatsForStandId(_standB.id),
              match: widget.controller.match,
              camPos: poseB.pos,
              yaw: poseB.yaw,
              pitch: poseB.pitch,
              distMeters: poseB.distMeters,
              isDaylight: _isDaylight,
              formattedPrice: widget.formatIdr(_standB.priceIdr),
              onSelectStand: (st) => _changeStand(false, st),
              onStepSeat: (delta) => _stepCandidate(false, delta),
              onPanCamera: (d) => setState(() {
                _panDeltaYaw += d.dx * 0.005;
                _panDeltaPitch = (_panDeltaPitch + d.dy * 0.004).clamp(
                  -0.45,
                  0.45,
                );
              }),
            ),
            const SizedBox(height: 10),

            // Side-by-Side Comparison Metrics Table
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Expanded(
                        flex: 3,
                        child: Text(
                          'Metrik',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          'A (${_seatA.displayCode})',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primary,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          'B (${_seatB.displayCode})',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Divider(height: 1, color: Colors.white12),
                  const SizedBox(height: 6),
                  _CompareMetricRow(
                    label: 'Jarak Tengah',
                    valueA: '${poseA.distMeters.toStringAsFixed(0)} m',
                    valueB: '${poseB.distMeters.toStringAsFixed(0)} m',
                  ),
                  _CompareMetricRow(
                    label: 'Tinggi Mata',
                    valueA: '${poseA.pos.y.toStringAsFixed(1)} m',
                    valueB: '${poseB.pos.y.toStringAsFixed(1)} m',
                  ),
                  _CompareMetricRow(
                    label: 'Rating Tribun',
                    valueA: '★ ${_standA.viewRating.toStringAsFixed(1)}',
                    valueB: '★ ${_standB.viewRating.toStringAsFixed(1)}',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _priceDiffSummary(),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.vipGold,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Pick Either Candidate A or B
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('compare_pick_a_button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.primary,
                      side: BorderSide(
                        color: AppTheme.primary.withValues(alpha: 0.7),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed:
                        _seatA.status == SeatStatus.sold ||
                            _seatA.status == SeatStatus.reserved
                        ? null
                        : () {
                            widget.onClose();
                            widget.onChooseSeat(_standA, _seatA);
                          },
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Pilih A • ${_seatA.displayCode}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('compare_pick_b_button'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed:
                        _seatB.status == SeatStatus.sold ||
                            _seatB.status == SeatStatus.reserved
                        ? null
                        : () {
                            widget.onClose();
                            widget.onChooseSeat(_standB, _seatB);
                          },
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Pilih B • ${_seatB.displayCode}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PovCandidateViewportCard extends StatelessWidget {
  final String slotLabel;
  final Color badgeColor;
  final List<StadiumStand> stands;
  final StadiumStand stand;
  final SeatEntity seat;
  final List<SeatEntity> standSeats;
  final MatchInfo match;
  final SeatPosition3D camPos;
  final double yaw;
  final double pitch;
  final double distMeters;
  final bool isDaylight;
  final String formattedPrice;
  final ValueChanged<StadiumStand> onSelectStand;
  final ValueChanged<int> onStepSeat;
  final ValueChanged<Offset> onPanCamera;

  const _PovCandidateViewportCard({
    required this.slotLabel,
    required this.badgeColor,
    required this.stands,
    required this.stand,
    required this.seat,
    required this.standSeats,
    required this.match,
    required this.camPos,
    required this.yaw,
    required this.pitch,
    required this.distMeters,
    required this.isDaylight,
    required this.formattedPrice,
    required this.onSelectStand,
    required this.onStepSeat,
    required this.onPanCamera,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: badgeColor.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
            child: Row(
              children: [
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: badgeColor,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    slotLabel,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                      color: Colors.black,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: PopupMenuButton<StadiumStand>(
                    onSelected: onSelectStand,
                    color: AppTheme.surfaceElevated,
                    itemBuilder: (_) => stands
                        .map(
                          (st) => PopupMenuItem<StadiumStand>(
                            value: st,
                            child: Text(
                              '${st.shortCode} (${st.category.name.toUpperCase()})',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              stand.shortCode,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.arrow_drop_down_rounded,
                            size: 16,
                            color: AppTheme.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: () => onStepSeat(-1),
                  borderRadius: BorderRadius.circular(8),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      Icons.chevron_left_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ),
                Text(
                  seat.displayCode,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: badgeColor,
                  ),
                ),
                InkWell(
                  onTap: () => onStepSeat(1),
                  borderRadius: BorderRadius.circular(8),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  formattedPrice,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          ClipRRect(
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(15),
            ),
            child: GestureDetector(
              onPanUpdate: (details) => onPanCamera(details.delta),
              child: SizedBox(
                height: 118,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    StadiumPovCanvas(
                      camPos: camPos,
                      yaw: yaw,
                      pitch: pitch,
                      fovDegrees: 72.0,
                      currentStandSide: stand.side,
                      currentSeat: seat,
                      standSeats: standSeats,
                      match: match,
                      isDaylight: isDaylight,
                    ),
                    Positioned(
                      left: 8,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.60),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${seat.tierLabel} • ${distMeters.toStringAsFixed(0)} m • ↑${camPos.y.toStringAsFixed(1)} m',
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompareMetricRow extends StatelessWidget {
  final String label;
  final String valueA;
  final String valueB;

  const _CompareMetricRow({
    required this.label,
    required this.valueA,
    required this.valueB,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 10.5,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              valueA,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              valueB,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
