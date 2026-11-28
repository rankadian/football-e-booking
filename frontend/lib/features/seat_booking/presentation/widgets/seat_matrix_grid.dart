import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/stadium_models.dart';
import 'stadium_3d_mesh.dart';

enum _TierFilter { all, lower, upper }

class SeatMatrixGrid extends StatefulWidget {
  final StadiumStand stand;
  final List<SeatEntity> seats;
  final SeatEntity? focusedSeat;
  final ValueChanged<SeatEntity> onSeatTapped;
  final ValueChanged<SeatEntity> onPreviewPovTapped;

  const SeatMatrixGrid({
    super.key,
    required this.stand,
    required this.seats,
    required this.focusedSeat,
    required this.onSeatTapped,
    required this.onPreviewPovTapped,
  });

  @override
  State<SeatMatrixGrid> createState() => _SeatMatrixGridState();
}

class _SeatMatrixGridState extends State<SeatMatrixGrid> {
  bool _is3DMode = true;
  _TierFilter _tierFilter = _TierFilter.all;
  double _panX = 0.0;
  double _panY = 0.0;
  double _zoom = 1.0;
  double _baseZoom = 1.0;
  double _initialPinchDist = 0.0;
  final Map<int, Offset> _touchPointers = {};
  bool _initializedZoom = false;
  final Map<String, Rect> _seatHitRects = {};

  double get _defaultZoom {
    final width = MediaQuery.sizeOf(context).width;
    return width < 520 ? 1.55 : 0.95;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedZoom) {
      _zoom = _defaultZoom;
      _initializedZoom = true;
    }
  }

  @override
  void didUpdateWidget(covariant SeatMatrixGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stand.id != widget.stand.id) {
      _panX = 0.0;
      _panY = 0.0;
      _tierFilter = _TierFilter.all;
    }
  }

  List<int> get _visibleRowIndices {
    final maxR = widget.stand.rowsCount;
    return [
      for (int r = 0; r < maxR; r++)
        if (_tierFilter == _TierFilter.all ||
            (_tierFilter == _TierFilter.lower && r < 4) ||
            (_tierFilter == _TierFilter.upper && r >= 4))
          r,
    ];
  }

  SeatEntity? _hitTestSeat(Offset localPos) {
    String? bestId;
    double bestDistSq = double.infinity;

    for (final entry in _seatHitRects.entries.toList().reversed) {
      if (entry.value.inflate(5.5).contains(localPos)) {
        final distSq = (entry.value.center - localPos).distanceSquared;
        if (distSq < bestDistSq) {
          bestDistSq = distSq;
          bestId = entry.key;
        }
      }
    }

    if (bestId != null) {
      for (final seat in widget.seats) {
        if (seat.id == bestId) return seat;
      }
    }
    return null;
  }

  String _formatShortIdr(int amount) {
    if (amount >= 1000000) {
      final jt = amount / 1000000;
      return 'Rp ${jt.toStringAsFixed(jt % 1 == 0 ? 0 : 2)}jt';
    }
    return 'Rp ${(amount / 1000).round()}rb';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Toolbar: Tier Switcher + 3D/2D Mode Switch
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _TierChip(
                        label: 'Semua Baris',
                        isSelected: _tierFilter == _TierFilter.all,
                        onTap: () => setState(() {
                          _tierFilter = _TierFilter.all;
                          _panX = 0;
                          _panY = 0;
                        }),
                      ),
                      const SizedBox(width: 6),
                      _TierChip(
                        label: 'Lower (A–D)',
                        isSelected: _tierFilter == _TierFilter.lower,
                        onTap: () => setState(() {
                          _tierFilter = _TierFilter.lower;
                          _panX = 0;
                          _panY = 0;
                        }),
                      ),
                      const SizedBox(width: 6),
                      _TierChip(
                        label: 'Upper (E–H)',
                        isSelected: _tierFilter == _TierFilter.upper,
                        onTap: () => setState(() {
                          _tierFilter = _TierFilter.upper;
                          _panX = 0;
                          _panY = 0;
                        }),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () => setState(() => _is3DMode = !_is3DMode),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceElevated,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppTheme.accent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _is3DMode ? Icons.view_in_ar : Icons.grid_view_rounded,
                        size: 14,
                        color: AppTheme.accent,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _is3DMode ? '3D Tier' : '2D Grid',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (_is3DMode)
            _build3DPerspectiveStand()
          else
            _build2DMatrixFallback(),

          const SizedBox(height: 12),

          // Legend
          const Wrap(
            spacing: 14,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              _LegendItem(
                color: AppTheme.seatBlue,
                border: AppTheme.seatBlueRim,
                label: 'Tersedia',
              ),
              _LegendItem(
                color: AppTheme.primary,
                border: Color(0xFF6EE7B7),
                label: 'Dipilih',
              ),
              _LegendItem(
                color: AppTheme.vipGold,
                border: Color(0xFFFDE68A),
                label: 'Fokus POV',
              ),
              _LegendItem(color: Color(0xFF92400E), label: 'Dikunci'),
              _LegendItem(color: AppTheme.occupied, label: 'Terjual'),
              _LegendItem(
                color: Color(0xFF0891B2),
                border: Color(0xFF67E8F9),
                label: 'Kursi Difabel',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _build3DPerspectiveStand() {
    final visibleRows = _visibleRowIndices;
    final activeSeat = widget.focusedSeat;
    final totalCols = widget.stand.seatsPerRow;
    final quarterCols = math.max(1, totalCols ~/ 4);
    const double quickPanOffset = 148.0;
    String rowLabelForIdx(int rowIdx) {
      for (final s in widget.seats) {
        if (s.rowIndex == rowIdx) return s.rowLabel;
      }
      return String.fromCharCode(65 + rowIdx);
    }

    final topRowLabel = visibleRows.isEmpty
        ? 'H'
        : rowLabelForIdx(visibleRows.last);
    final bottomRowLabel = visibleRows.isEmpty
        ? 'A'
        : rowLabelForIdx(visibleRows.first);
    final String statusLabel = switch (activeSeat?.status) {
      SeatStatus.available => 'Tersedia',
      SeatStatus.selected => 'Dipilih',
      SeatStatus.reserved => 'Dikunci',
      SeatStatus.sold => 'Terjual',
      null => '',
    };
    final Color statusDotColor = switch (activeSeat?.status) {
      SeatStatus.available => const Color(0xFF10B981),
      SeatStatus.selected => AppTheme.primary,
      SeatStatus.reserved => const Color(0xFFF97316),
      SeatStatus.sold => const Color(0xFF64748B),
      null => AppTheme.accent,
    };

    return Container(
      height: 476,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF091224), Color(0xFF0E1B33), Color(0xFF081421)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Column(
          children: [
            // Docked Top Seat Info Bar (0% obstruction over 3D seats)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF0A1222),
                border: Border(
                  bottom: BorderSide(
                    color: widget.stand.accentColor.withValues(alpha: 0.72),
                    width: 2.0,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: statusDotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: activeSeat != null
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Baris ${activeSeat.rowLabel} • Kursi ${activeSeat.seatNumber}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                '${widget.stand.sectorCode} • $statusLabel • ${_formatShortIdr(widget.stand.priceIdr)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          )
                        : Text(
                            '${widget.stand.sectorCode} • MODEL KURSI 3D',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                  ),
                  if (activeSeat != null) ...[
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: () => widget.onPreviewPovTapped(activeSeat),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppTheme.accent.withValues(alpha: 0.6),
                          ),
                        ),
                        child: const Text(
                          'POV ↗',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.accent,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Dedicated Pan & Zoom Toolbar Strip (never overlaps seats)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF0D172B),
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _PanQuickBtn(
                            label: '▲ $topRowLabel',
                            isActive: _panY > 36,
                            onTap: () => setState(() => _panY = 105.0),
                          ),
                          const SizedBox(width: 5),
                          _PanQuickBtn(
                            label: '▼ $bottomRowLabel',
                            isActive: _panY < -36,
                            onTap: () => setState(() => _panY = -105.0),
                          ),
                          const SizedBox(width: 6),
                          _PanQuickBtn(
                            label: '◀ 1–$quarterCols',
                            isActive: _panX > 24,
                            onTap: () => setState(() => _panX = quickPanOffset),
                          ),
                          const SizedBox(width: 5),
                          _PanQuickBtn(
                            label:
                                '${totalCols - quarterCols + 1}–$totalCols ▶',
                            isActive: _panX < -24,
                            onTap: () =>
                                setState(() => _panX = -quickPanOffset),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (_panX.abs() > 8 ||
                      _panY.abs() > 8 ||
                      (_zoom - _defaultZoom).abs() > 0.12) ...[
                    Tooltip(
                      message: 'Tengahkan tampilan kursi',
                      child: InkWell(
                        onTap: () => setState(() {
                          _panX = 0;
                          _panY = 0;
                          _zoom = _defaultZoom;
                        }),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: AppTheme.accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppTheme.accent.withValues(alpha: 0.45),
                            ),
                          ),
                          child: const Icon(
                            Icons.center_focus_strong,
                            size: 14,
                            color: AppTheme.accent,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Container(
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceElevated,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ZoomBtn(
                          icon: Icons.remove,
                          tooltip: 'Perkecil kursi',
                          onTap: () => setState(
                            () => _zoom = (_zoom - 0.25).clamp(0.45, 2.8),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            '${_zoom.toStringAsFixed(1)}×',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                        _ZoomBtn(
                          icon: Icons.add,
                          tooltip: 'Perbesar kursi',
                          onTap: () => setState(
                            () => _zoom = (_zoom + 0.25).clamp(0.45, 2.8),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Strictly Clipped Unobstructed 3D Tiered Stand Canvas + Right Vertical Scrollbar
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: ClipRect(
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (event) {
                          _touchPointers[event.pointer] = event.position;
                          if (_touchPointers.length == 2) {
                            final pts = _touchPointers.values.toList();
                            _initialPinchDist = (pts[0] - pts[1]).distance;
                            _baseZoom = _zoom;
                          }
                        },
                        onPointerMove: (event) {
                          if (_touchPointers.containsKey(event.pointer)) {
                            _touchPointers[event.pointer] = event.position;
                            if (_touchPointers.length == 2 &&
                                _initialPinchDist > 12.0) {
                              final pts = _touchPointers.values.toList();
                              final dist = (pts[0] - pts[1]).distance;
                              setState(() {
                                _zoom = (_baseZoom * (dist / _initialPinchDist))
                                    .clamp(0.45, 2.8);
                              });
                            }
                          }
                        },
                        onPointerUp: (event) =>
                            _touchPointers.remove(event.pointer),
                        onPointerCancel: (event) =>
                            _touchPointers.remove(event.pointer),
                        onPointerSignal: (event) {
                          if (event is PointerScrollEvent) {
                            final colsCount = widget.stand.seatsPerRow;
                            final panXSens = colsCount >= 64
                                ? 0.36
                                : (colsCount >= 24 ? 0.50 : 1.0);
                            final isCtrl =
                                HardwareKeyboard.instance.isControlPressed;
                            if (isCtrl) {
                              final nextZoom =
                                  (_zoom - event.scrollDelta.dy * 0.0018).clamp(
                                    0.45,
                                    2.8,
                                  );
                              if ((nextZoom - _zoom).abs() > 0.001) {
                                GestureBinding.instance.pointerSignalResolver
                                    .register(event, (_) {
                                      if (mounted) {
                                        setState(() => _zoom = nextZoom);
                                      }
                                    });
                              }
                            } else if (event.scrollDelta.dx.abs() >=
                                    event.scrollDelta.dy.abs() * 0.7 &&
                                event.scrollDelta.dx.abs() > 0.5) {
                              final nextPanX =
                                  (_panX -
                                          event.scrollDelta.dx *
                                              (panXSens / _zoom))
                                      .clamp(-165.0, 165.0);
                              if ((nextPanX - _panX).abs() > 0.01) {
                                GestureBinding.instance.pointerSignalResolver
                                    .register(event, (_) {
                                      if (mounted) {
                                        setState(() => _panX = nextPanX);
                                      }
                                    });
                              }
                            } else if (event.scrollDelta.dy.abs() > 0.5) {
                              final nextPanY =
                                  (_panY -
                                          event.scrollDelta.dy * (0.55 / _zoom))
                                      .clamp(-120.0, 120.0);
                              if ((nextPanY - _panY).abs() > 0.01) {
                                GestureBinding.instance.pointerSignalResolver
                                    .register(event, (_) {
                                      if (mounted) {
                                        setState(() => _panY = nextPanY);
                                      }
                                    });
                              }
                            }
                          }
                        },
                        child: RawGestureDetector(
                          behavior: HitTestBehavior.opaque,
                          gestures: <Type, GestureRecognizerFactory>{
                            _CanvasPanGestureRecognizer:
                                GestureRecognizerFactoryWithHandlers<
                                  _CanvasPanGestureRecognizer
                                >(() => _CanvasPanGestureRecognizer(), (
                                  instance,
                                ) {
                                  instance.onUpdate = (details) {
                                    if (_touchPointers.length >= 2) return;
                                    final colsCount = widget.stand.seatsPerRow;
                                    final panXSens = colsCount >= 64
                                        ? 0.36
                                        : (colsCount >= 24 ? 0.50 : 1.1);
                                    setState(() {
                                      _panX =
                                          (_panX +
                                                  details.delta.dx *
                                                      (panXSens / _zoom))
                                              .clamp(-165.0, 165.0);
                                      _panY =
                                          (_panY +
                                                  details.delta.dy *
                                                      (1.35 / _zoom))
                                              .clamp(-120.0, 120.0);
                                    });
                                  };
                                }),
                            TapGestureRecognizer:
                                GestureRecognizerFactoryWithHandlers<
                                  TapGestureRecognizer
                                >(() => TapGestureRecognizer(), (instance) {
                                  instance.onTapUp = (details) {
                                    final hit = _hitTestSeat(
                                      details.localPosition,
                                    );
                                    if (hit != null) {
                                      widget.onSeatTapped(hit);
                                    }
                                  };
                                }),
                            LongPressGestureRecognizer:
                                GestureRecognizerFactoryWithHandlers<
                                  LongPressGestureRecognizer
                                >(() => LongPressGestureRecognizer(), (
                                  instance,
                                ) {
                                  instance.onLongPressStart = (details) {
                                    final hit = _hitTestSeat(
                                      details.localPosition,
                                    );
                                    if (hit != null) {
                                      widget.onPreviewPovTapped(hit);
                                    }
                                  };
                                }),
                          },
                          child: CustomPaint(
                            size: Size.infinite,
                            painter: _TieredStand3DPainter(
                              stand: widget.stand,
                              seats: widget.seats,
                              focusedSeat: widget.focusedSeat,
                              visibleRowIndices: visibleRows,
                              colsCount: widget.stand.seatsPerRow,
                              panX: _panX,
                              panY: _panY,
                              zoom: _zoom,
                              hitRectsOut: _seatHitRects,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Interactive Right-Edge Vertical Scrollbar (Top Row H <-> Bottom Row A)
                  Container(
                    width: 15,
                    color: const Color(0xFF091322),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final trackH = math.max(1.0, constraints.maxHeight);
                        final thumbH =
                            (trackH * (0.46 / math.max(1.0, _zoom * 0.8)))
                                .clamp(34.0, trackH * 0.72);
                        final tY = ((120.0 - _panY) / 240.0).clamp(0.0, 1.0);
                        final topPx = (trackH - thumbH) * tY;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (details) {
                            final ratio = (details.localPosition.dy / trackH)
                                .clamp(0.0, 1.0);
                            setState(() => _panY = 120.0 - ratio * 240.0);
                          },
                          onVerticalDragUpdate: (details) {
                            final maxTravel = math.max(1.0, trackH - thumbH);
                            final deltaPan =
                                (details.delta.dy / maxTravel) * 240.0;
                            setState(
                              () => _panY = (_panY - deltaPan).clamp(
                                -120.0,
                                120.0,
                              ),
                            );
                          },
                          child: Center(
                            child: SizedBox(
                              width: 6,
                              height: trackH,
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.08,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: topPx,
                                    left: 0,
                                    right: 0,
                                    height: thumbH,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: AppTheme.accent.withValues(
                                          alpha: 0.78,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),

            // Interactive Horizontal Pan Scrollbar Track (never overlaps seats)
            Container(
              height: 14,
              color: const Color(0xFF091322),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final trackW = math.max(1.0, constraints.maxWidth);
                  final thumbW = (trackW * (0.42 / math.max(1.0, _zoom))).clamp(
                    36.0,
                    trackW * 0.72,
                  );
                  final t = ((-_panX + 165.0) / 330.0).clamp(0.0, 1.0);
                  final leftPx = (trackW - thumbW) * t;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) {
                      final ratio = (details.localPosition.dx / trackW).clamp(
                        0.0,
                        1.0,
                      );
                      setState(() => _panX = 165.0 - ratio * 330.0);
                    },
                    onHorizontalDragUpdate: (details) {
                      final maxTravel = math.max(1.0, trackW - thumbW);
                      final deltaPan = (details.delta.dx / maxTravel) * 330.0;
                      setState(
                        () => _panX = (_panX - deltaPan).clamp(-165.0, 165.0),
                      );
                    },
                    child: Center(
                      child: SizedBox(
                        height: 6,
                        width: trackW,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                            Positioned(
                              left: leftPx,
                              top: 0,
                              bottom: 0,
                              width: thumbW,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: AppTheme.accent.withValues(
                                    alpha: 0.72,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // Docked Pitch Direction Footer (never overlaps Row A)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF0E4A2E), Color(0xFF146C3E)],
                ),
                border: Border(
                  top: BorderSide(color: Colors.white70, width: 1.2),
                ),
              ),
              child: const Text(
                '▲  ARAH LAPANGAN • BARIS A PALING DEPAN  ▲',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _build2DMatrixFallback() {
    final rows = <int, List<SeatEntity>>{};
    for (final seat in widget.seats) {
      if (_visibleRowIndices.contains(seat.rowIndex)) {
        rows.putIfAbsent(seat.rowIndex, () => []).add(seat);
      }
    }
    final sortedRowKeys = rows.keys.toList()..sort();

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: sortedRowKeys.map((rowIdx) {
              final rowSeats = rows[rowIdx]!
                ..sort((a, b) => a.colIndex.compareTo(b.colIndex));
              final rowLabel = rowSeats.first.rowLabel;
              final colsLen = rowSeats.length;
              final aisleIndices = colsLen >= 24
                  ? <int>{colsLen ~/ 4, colsLen ~/ 2, (colsLen * 3) ~/ 4}
                  : <int>{colsLen ~/ 2};
              return Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        rowLabel,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    for (int i = 0; i < rowSeats.length; i++) ...[
                      if (aisleIndices.contains(i)) const SizedBox(width: 14),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2.5),
                        child: _SeatTile(
                          seat: rowSeats[i],
                          standColor: widget.stand.accentColor,
                          isFocused: widget.focusedSeat?.id == rowSeats[i].id,
                          onTap: () => widget.onSeatTapped(rowSeats[i]),
                          onLongPress: () =>
                              widget.onPreviewPovTapped(rowSeats[i]),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppTheme.primary.withValues(alpha: 0.06),
                AppTheme.primary.withValues(alpha: 0.24),
                AppTheme.primary.withValues(alpha: 0.06),
              ],
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppTheme.primary.withValues(alpha: 0.35)),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.sports_soccer, size: 13, color: AppTheme.primary),
              SizedBox(width: 6),
              Flexible(
                child: Text(
                  'ARAH LAPANGAN (BARIS A PALING DEPAN)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.primary,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TierChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _TierChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.accent.withValues(alpha: 0.18)
              : AppTheme.surfaceElevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: isSelected
                ? AppTheme.accent
                : Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _PanQuickBtn extends StatelessWidget {
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  const _PanQuickBtn({
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isActive
              ? AppTheme.accent.withValues(alpha: 0.18)
              : AppTheme.surfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isActive
                ? AppTheme.accent
                : Colors.white.withValues(alpha: 0.12),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: isActive ? Colors.white : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _ZoomBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _ZoomBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 15, color: Colors.white),
        ),
      ),
    );
  }
}

class _TieredStand3DPainter extends CustomPainter {
  final StadiumStand stand;
  final List<SeatEntity> seats;
  final SeatEntity? focusedSeat;
  final List<int> visibleRowIndices;
  final int colsCount;
  final double panX;
  final double panY;
  final double zoom;
  final Map<String, Rect> hitRectsOut;

  static const Vec3 _lightDir = Vec3(0.35, 0.88, -0.45);

  _TieredStand3DPainter({
    required this.stand,
    required this.seats,
    required this.focusedSeat,
    required this.visibleRowIndices,
    required this.colsCount,
    required this.panX,
    required this.panY,
    required this.zoom,
    required this.hitRectsOut,
  });

  @override
  void paint(Canvas canvas, Size size) {
    hitRectsOut.clear();

    final sortedAscRows = List<int>.from(visibleRowIndices)..sort();
    if (sortedAscRows.isEmpty) return;

    final byRow = <int, List<SeatEntity>>{};
    for (final s in seats) {
      byRow.putIfAbsent(s.rowIndex, () => []).add(s);
    }

    // 2. True 3D Perspective Camera looking diagonally down into the tiered stand
    const rowDepth = 1.42;
    const rowHeight = 1.06;
    const colSpacing = 1.06;
    const aisleWidth = 1.15;

    final int aisleCount = colsCount >= 24 ? 3 : 1;
    final int blockCols = colsCount >= 24
        ? math.max(1, colsCount ~/ 4)
        : math.max(1, colsCount ~/ 2);
    final double totalSeatsSpan =
        colsCount * colSpacing + aisleCount * aisleWidth;
    final double halfStandWidth = totalSeatsSpan * 0.5 + 1.2;

    final minRow = sortedAscRows.first;
    final maxRow = sortedAscRows.last;
    final rowSpan = math.max(1, maxRow - minRow);
    final midRow = (minRow + maxRow) * 0.5;
    final vRatio = (panY / 120.0).clamp(-1.0, 1.0);
    final maxRowShift = rowSpan * 0.52;
    final focusRow = midRow + vRatio * maxRowShift;
    final focusZ = focusRow * rowDepth;
    final focusY = focusRow * rowHeight;

    final camOffsetZ = rowSpan <= 3 ? 10.6 : 14.5;
    final camOffsetY = rowSpan <= 3 ? 7.6 : 10.6;
    final maxShiftX = math.max(9.0, halfStandWidth - 5.5);
    final shiftX = -(panX / 165.0) * maxShiftX;
    final camPos = Vec3(shiftX, focusY + camOffsetY, focusZ - camOffsetZ);
    final target = Vec3(shiftX * 0.92, focusY + 0.3, focusZ + 0.25);

    final forward = (target - camPos).normalized;
    const worldUp = Vec3(0, 1, 0);
    final rightAxis = worldUp.cross(forward).normalized;
    final upAxis = forward.cross(rightAxis).normalized;

    // Frame vertically so rows A..H fill the canvas height without empty top gap,
    // and scale with user zoom so phone users get larger, finger-friendly chairs.
    final fByWidth = (size.width * 0.46) / math.tan(30.0 * math.pi / 180.0);
    final halfVFovDeg = rowSpan <= 3 ? 20.0 : 27.5;
    final fByHeight =
        (size.height * 0.47) / math.tan(halfVFovDeg * math.pi / 180.0);
    final baseFocal = size.width < 520
        ? fByHeight
        : math.min(fByWidth, fByHeight);
    final f = baseFocal * zoom;

    Vec3 toCam(Vec3 w) {
      final d = w - camPos;
      return Vec3(d.dot(rightAxis), d.dot(upAxis), d.dot(forward));
    }

    Offset? projectWorld(Vec3 w) {
      final c = toCam(w);
      if (c.z < 0.6) return null;
      return Offset(
        size.width * 0.5 + (c.x / c.z) * f,
        size.height * 0.52 - (c.y / c.z) * f,
      );
    }

    final reusablePath = Path();
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()..style = PaintingStyle.stroke;

    void drawFace(SolidFace3D face) {
      final pts = <Offset>[];
      for (final v in face.vertices) {
        final o = projectWorld(v);
        if (o == null) return;
        pts.add(o);
      }
      reusablePath
        ..reset()
        ..addPolygon(pts, true);
      fillPaint.color = face.color;
      canvas.drawPath(reusablePath, fillPaint);
      if (face.strokeColor != null) {
        strokePaint
          ..color = face.strokeColor!
          ..strokeWidth = face.strokeWidth;
        canvas.drawPath(reusablePath, strokePaint);
      }
    }

    // 3. Build Solid 3D Tiered Concrete Stand, Stairs, Railings & Chairs (back-to-front)
    final rowScreenAnchors = <int, Offset>{};
    Rect? calloutAnchorRect;
    SeatEntity? calloutSeat;
    final selectedInRow = <int, List<Rect>>{};

    final visibleHalfX = math.max(
      18.0,
      (size.width * 0.65 / math.max(120.0, f)) * 28.0 + 4.0,
    );
    final stepMinX = math.max(-halfStandWidth, shiftX - visibleHalfX);
    final stepMaxX = math.min(halfStandWidth, shiftX + visibleHalfX);

    // Front glass balustrade & parapet wall in front of earliest visible row
    final frontWallZ = minRow * rowDepth - 1.1;
    final frontWallY = minRow * rowHeight - 0.6;
    final wallFaces = <SolidFace3D>[];
    if (stepMaxX > stepMinX) {
      appendSolidBox(
        wallFaces,
        minX: stepMinX,
        maxX: stepMaxX,
        minY: frontWallY - 1.2,
        maxY: frontWallY + 0.55,
        minZ: frontWallZ - 0.35,
        maxZ: frontWallZ,
        topColor: const Color(0xFF334155),
        sideColor: const Color(0xFF1E293B),
        lightDir: _lightDir,
      );
    }

    // Draw back row down to front row so closer rows naturally occlude further rows
    for (int i = sortedAscRows.length - 1; i >= 0; i--) {
      final r = sortedAscRows[i];
      final floorY = r * rowHeight;
      final rowCenterZ = r * rowDepth;
      final zFront = rowCenterZ - rowDepth * 0.48;
      final zBack = rowCenterZ + rowDepth * 0.52;
      final baseBotY = math.max(-1.4, floorY - rowHeight * 1.1);

      // Solid 3D concrete tier step (tread + riser + left/right side walls)
      final stepFaces = <SolidFace3D>[];
      if (stepMaxX > stepMinX) {
        appendSolidBox(
          stepFaces,
          minX: stepMinX,
          maxX: stepMaxX,
          minY: baseBotY,
          maxY: floorY,
          minZ: zFront,
          maxZ: zBack,
          topColor: const Color(0xFF131D31),
          sideColor: const Color(0xFF0B1220),
          topStroke: Colors.white.withValues(alpha: 0.08),
          lightDir: _lightDir,
        );
      }

      // Solid 3D stair aisle steps + yellow safety nosing lips (3 aisles across 4 blocks)
      for (int a = 0; a < aisleCount; a++) {
        final aisleX =
            ((a + 1) * blockCols) * colSpacing +
            (a + 0.5) * aisleWidth -
            totalSeatsSpan * 0.5;
        if (aisleX < stepMinX - 1.5 || aisleX > stepMaxX + 1.5) continue;
        appendSolidBox(
          stepFaces,
          minX: aisleX - aisleWidth * 0.45,
          maxX: aisleX + aisleWidth * 0.45,
          minY: floorY,
          maxY: floorY + 0.04,
          minZ: zFront,
          maxZ: zBack,
          topColor: const Color(0xFF334155),
          sideColor: const Color(0xFF1E293B),
          lightDir: _lightDir,
        );
        appendSolidBox(
          stepFaces,
          minX: aisleX - aisleWidth * 0.44,
          maxX: aisleX + aisleWidth * 0.44,
          minY: floorY + 0.03,
          maxY: floorY + 0.07,
          minZ: zFront,
          maxZ: zFront + 0.12,
          topColor: const Color(0xFFF59E0B),
          sideColor: const Color(0xFFB45309),
          lightDir: _lightDir,
        );
      }

      // Mid-tier glass divider wall between Row D (3) and Row E (4)
      if (r == 4 && sortedAscRows.contains(3) && stepMaxX > stepMinX) {
        appendSolidBox(
          stepFaces,
          minX: stepMinX,
          maxX: stepMaxX,
          minY: floorY,
          maxY: floorY + 0.52,
          minZ: zFront - 0.12,
          maxZ: zFront,
          topColor: stand.accentColor,
          sideColor: const Color(0xFF283854),
          lightDir: _lightDir,
        );
      }

      for (final fce in stepFaces) {
        fce.sortDepth = toCam(fce.centroid).z;
      }
      stepFaces.sort((a, b) => b.sortDepth.compareTo(a.sortDepth));
      for (final fce in stepFaces) {
        drawFace(fce);
      }

      // Row chairs on this concrete step (sort left/right outside-in toward camera X)
      final rowSeats = List<SeatEntity>.from(byRow[r] ?? const [])
        ..sort((a, b) => a.colIndex.compareTo(b.colIndex));

      double seatXForCol(int colIdx) {
        final blockIdx = (colIdx ~/ blockCols).clamp(0, aisleCount);
        return (colIdx + 0.5) * colSpacing +
            blockIdx * aisleWidth -
            totalSeatsSpan * 0.5;
      }

      // Coarse X bounds filter before sorting back-to-front so wide 80-seat rows stay fast
      final visibleRowSeats = <SeatEntity>[];
      for (final s in rowSeats) {
        final sx = seatXForCol(s.colIndex);
        if (sx >= stepMinX - 1.5 && sx <= stepMaxX + 1.5) {
          visibleRowSeats.add(s);
        }
      }

      // Sort chairs by camera distance back-to-front so side cheeks overlap accurately
      visibleRowSeats.sort((a, b) {
        final ca = toCam(
          Vec3(seatXForCol(a.colIndex), floorY + 0.4, rowCenterZ),
        );
        final cb = toCam(
          Vec3(seatXForCol(b.colIndex), floorY + 0.4, rowCenterZ),
        );
        return cb.z.compareTo(ca.z);
      });

      final bool showChairDetail = zoom >= 0.72;
      for (final seat in visibleRowSeats) {
        final sx = seatXForCol(seat.colIndex);
        final chairCenterCam = toCam(Vec3(sx, floorY + 0.45, rowCenterZ));
        if (chairCenterCam.z < 0.8) continue;
        final approxScreenX =
            size.width * 0.5 + (chairCenterCam.x / chairCenterCam.z) * f;
        final cullPad = (f / chairCenterCam.z) * 1.15 + 24.0;
        if (approxScreenX + cullPad < -16.0 ||
            approxScreenX - cullPad > size.width + 16.0) {
          continue;
        }

        final seatFaces = <SolidFace3D>[];

        final bool isSelected = seat.status == SeatStatus.selected;
        final bool isFocused = focusedSeat?.id == seat.id;
        final bool isSold = seat.status == SeatStatus.sold;
        final bool isReserved = seat.status == SeatStatus.reserved;

        final Color seatCol;
        final Color cushionCol;
        final Color shellCol;
        final Color rimCol;

        if (isSelected) {
          seatCol = AppTheme.primary;
          cushionCol = const Color(0xFF059669);
          shellCol = const Color(0xFF064E3B);
          rimCol = isFocused
              ? const Color(0xFFFDE68A)
              : const Color(0xFFA7F3D0);
        } else if (isFocused) {
          seatCol = AppTheme.vipGold;
          cushionCol = const Color(0xFFD97706);
          shellCol = const Color(0xFF78350F);
          rimCol = const Color(0xFFFEF3C7);
        } else if (isSold) {
          seatCol = const Color(0xFF475569);
          cushionCol = const Color(0xFF334155);
          shellCol = const Color(0xFF1E293B);
          rimCol = const Color(0xFF64748B);
        } else if (isReserved) {
          seatCol = const Color(0xFFB45309);
          cushionCol = const Color(0xFF92400E);
          shellCol = const Color(0xFF451A03);
          rimCol = const Color(0xFFFBBF24);
        } else if (seat.isAccessible) {
          seatCol = const Color(0xFF0891B2);
          cushionCol = const Color(0xFF0E7490);
          shellCol = const Color(0xFF164E63);
          rimCol = const Color(0xFF67E8F9);
        } else {
          seatCol = AppTheme.seatBlue;
          cushionCol = const Color(0xFF1D4ED8);
          shellCol = const Color(0xFF0F172A);
          rimCol = AppTheme.seatBlueRim;
        }

        appendSolidStadiumChair(
          seatFaces,
          floorCenter: Vec3(sx, floorY, rowCenterZ),
          frontDir: const Vec3(0, 0, -1), // faces toward pitch (-Z)
          rightDir: const Vec3(1, 0, 0),
          seatColor: seatCol,
          cushionColor: cushionCol,
          shellColor: shellCol,
          rimHighlight: rimCol,
          scale: 0.94,
          includeArmrests: showChairDetail,
          includePedestal: true,
          highDetail: showChairDetail,
          lightDir: _lightDir,
        );

        // Compute screen bounding rect of chair for hit testing & callout anchor
        double minSX = double.infinity,
            minSY = double.infinity,
            maxSX = -double.infinity,
            maxSY = -double.infinity;
        for (final fce in seatFaces) {
          fce.sortDepth = toCam(fce.centroid).z;
          for (final v in fce.vertices) {
            final p = projectWorld(v);
            if (p != null) {
              if (p.dx < minSX) minSX = p.dx;
              if (p.dy < minSY) minSY = p.dy;
              if (p.dx > maxSX) maxSX = p.dx;
              if (p.dy > maxSY) maxSY = p.dy;
            }
          }
        }
        seatFaces.sort((a, b) => b.sortDepth.compareTo(a.sortDepth));

        if (minSX.isFinite && maxSX > minSX) {
          final chairRect = Rect.fromLTRB(minSX, minSY, maxSX, maxSY);
          if ((Offset.zero & size).overlaps(chairRect)) {
            hitRectsOut[seat.id] = chairRect;
          }

          if (seat.isAccessible && !isSold && !isReserved) {
            canvas.drawCircle(
              Offset(chairRect.center.dx, chairRect.bottom - 1.5),
              chairRect.width * 0.56,
              Paint()
                ..color = const Color(0xFF67E8F9).withValues(alpha: 0.55)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.4,
            );
          }

          if (isSelected || isFocused) {
            canvas.drawCircle(
              Offset(chairRect.center.dx, chairRect.bottom - 2),
              chairRect.width * 0.72,
              Paint()
                ..color =
                    (isSelected && !isFocused
                            ? AppTheme.primary
                            : AppTheme.vipGold)
                        .withValues(alpha: 0.35)
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
            );
          }

          if (isSelected) {
            selectedInRow.putIfAbsent(r, () => []).add(chairRect);
          }
          if (isFocused || (calloutSeat == null && isSelected)) {
            calloutAnchorRect = chairRect;
            calloutSeat = seat;
          }
        }

        for (final fce in seatFaces) {
          drawFace(fce);
        }

        // Seat number on backrest (skip intermediate text layout when zoomed far out)
        final bool drawNumber =
            zoom >= 0.65 || isSelected || isFocused || seat.seatNumber % 2 == 1;
        if (drawNumber) {
          final labelAnchor = projectWorld(
            Vec3(sx, floorY + 0.68, rowCenterZ + 0.14),
          );
          if (labelAnchor != null) {
            final camDist = toCam(Vec3(sx, floorY + 0.68, rowCenterZ + 0.14)).z;
            final fontSize = (112.0 / math.max(5.0, camDist)).clamp(6.0, 9.5);
            final tp = TextPainter(
              text: TextSpan(
                text: isSold ? '×' : '${seat.seatNumber}',
                style: TextStyle(
                  color: (isSelected || isFocused)
                      ? Colors.black
                      : Colors.white.withValues(alpha: isSold ? 0.35 : 0.88),
                  fontSize: fontSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            tp.paint(
              canvas,
              Offset(
                labelAnchor.dx - tp.width / 2,
                labelAnchor.dy - tp.height / 2,
              ),
            );
          }
        }
      }

      // Row left anchor for row badge (projected at current camera X so height stays aligned across wide blocks)
      final leftAnchor = projectWorld(
        Vec3(shiftX * 0.92, floorY + 0.5, rowCenterZ),
      );
      if (leftAnchor != null) {
        rowScreenAnchors[r] = leftAnchor;
      }
    }

    // Draw front balustrade wall after rows so it cleanly sits in front of Row A
    for (final wf in wallFaces) {
      wf.sortDepth = toCam(wf.centroid).z;
    }
    wallFaces.sort((a, b) => b.sortDepth.compareTo(a.sortDepth));
    for (final wf in wallFaces) {
      drawFace(wf);
    }

    // Group floor link strip if multiple seats selected in same row
    for (final rects in selectedInRow.values) {
      if (rects.length > 1) {
        rects.sort((a, b) => a.left.compareTo(b.left));
        final groupBar = RRect.fromRectAndRadius(
          Rect.fromLTRB(
            rects.first.left + 2,
            rects.first.bottom - 1,
            rects.last.right - 2,
            rects.last.bottom + 2.5,
          ),
          const Radius.circular(99),
        );
        canvas.drawRRect(
          groupBar,
          Paint()..color = AppTheme.primary.withValues(alpha: 0.78),
        );
      }
    }

    // 4. Row indicator pills on left edge
    for (int idx = 0; idx < sortedAscRows.length; idx++) {
      final r = sortedAscRows[idx];
      if (sortedAscRows.length <= 4 ||
          zoom >= 1.35 ||
          idx == 0 ||
          idx == sortedAscRows.length - 1 ||
          r % 2 == 1) {
        final anchor = rowScreenAnchors[r];
        if (anchor == null ||
            anchor.dy < 12.0 ||
            anchor.dy > size.height - 12.0) {
          continue;
        }
        final rowSeats = byRow[r] ?? const [];
        final rowLabel = rowSeats.isNotEmpty
            ? 'Baris ${rowSeats.first.rowLabel}'
            : 'Baris ${r + 1}';
        _drawRowPill(
          canvas,
          Offset(8, anchor.dy),
          rowLabel,
          isHighlighted: focusedSeat?.rowIndex == r,
        );
      }
    }

    // 5. Slim vertical spotlight beam over the focused/selected seat (never obscures neighboring seats)
    if (calloutAnchorRect != null && calloutSeat != null) {
      final beamTop = math.max(6.0, calloutAnchorRect.top - 48);
      final beamRect = Rect.fromLTWH(
        calloutAnchorRect.center.dx - 1.8,
        beamTop,
        3.6,
        math.max(0, calloutAnchorRect.top - beamTop),
      );
      if (!beamRect.isEmpty) {
        canvas.drawRect(
          beamRect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                AppTheme.vipGold.withValues(alpha: 0.85),
                const Color(0xFFFDE68A).withValues(alpha: 0.0),
              ],
            ).createShader(beamRect),
        );
      }
    }
  }

  void _drawRowPill(
    Canvas canvas,
    Offset leftCenter,
    String text, {
    required bool isHighlighted,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: isHighlighted ? Colors.black : Colors.white,
          fontSize: 9.0,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        leftCenter.dx,
        leftCenter.dy - (tp.height + 5) / 2,
        tp.width + 11,
        tp.height + 5,
      ),
      const Radius.circular(999),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = isHighlighted
            ? AppTheme.vipGold
            : Colors.black.withValues(alpha: 0.72),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = isHighlighted
            ? const Color(0xFFFDE68A)
            : Colors.white.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    tp.paint(
      canvas,
      Offset(leftCenter.dx + 5.5, leftCenter.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _TieredStand3DPainter oldDelegate) {
    return oldDelegate.stand.id != stand.id ||
        oldDelegate.focusedSeat?.id != focusedSeat?.id ||
        oldDelegate.focusedSeat?.status != focusedSeat?.status ||
        !listEquals(oldDelegate.visibleRowIndices, visibleRowIndices) ||
        oldDelegate.panX != panX ||
        oldDelegate.panY != panY ||
        oldDelegate.zoom != zoom ||
        oldDelegate.seats != seats;
  }
}

class _SeatTile extends StatelessWidget {
  final SeatEntity seat;
  final Color standColor;
  final bool isFocused;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _SeatTile({
    required this.seat,
    required this.standColor,
    required this.isFocused,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    Color bgColor;
    Color borderColor;
    Color textColor;

    switch (seat.status) {
      case SeatStatus.available:
        if (seat.isAccessible) {
          bgColor = const Color(0xFF083344);
          borderColor = const Color(0xFF67E8F9);
          textColor = const Color(0xFFA5F3FC);
        } else {
          bgColor = AppTheme.surfaceElevated;
          borderColor = standColor.withValues(alpha: 0.55);
          textColor = AppTheme.textPrimary;
        }
        break;
      case SeatStatus.selected:
        bgColor = AppTheme.primary;
        borderColor = Colors.white;
        textColor = Colors.black;
        break;
      case SeatStatus.reserved:
        bgColor = const Color(0xFF92400E).withValues(alpha: 0.55);
        borderColor = AppTheme.vipGold.withValues(alpha: 0.5);
        textColor = Colors.white70;
        break;
      case SeatStatus.sold:
        bgColor = AppTheme.occupied.withValues(alpha: 0.45);
        borderColor = Colors.transparent;
        textColor = Colors.white30;
        break;
    }

    return InkWell(
      key: ValueKey('seat_tile_${seat.id}'),
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(6),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 33,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(7),
            topRight: Radius.circular(7),
            bottomLeft: Radius.circular(4),
            bottomRight: Radius.circular(4),
          ),
          border: Border.all(
            color: isFocused ? AppTheme.vipGold : borderColor,
            width: isFocused ? 2.0 : 1.0,
          ),
          boxShadow: seat.status == SeatStatus.selected
              ? [
                  BoxShadow(
                    color: AppTheme.primary.withValues(alpha: 0.4),
                    blurRadius: 8,
                  ),
                ]
              : null,
        ),
        child: seat.status == SeatStatus.sold
            ? Icon(Icons.close, size: 12, color: textColor)
            : Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    '${seat.seatNumber}',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                    ),
                  ),
                  if (seat.isAccessible)
                    Positioned(
                      top: 1,
                      right: 1,
                      child: Icon(
                        Icons.accessible_rounded,
                        size: 8.5,
                        color: seat.status == SeatStatus.selected
                            ? Colors.black87
                            : const Color(0xFF67E8F9),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final Color? border;
  final String label;

  const _LegendItem({required this.color, this.border, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
            border: border != null ? Border.all(color: border!) : null,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
        ),
      ],
    );
  }
}

class _CanvasPanGestureRecognizer extends PanGestureRecognizer {
  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    // Use computeHitSlop (18px touch / 1px mouse) instead of computePanSlop (2x)
    // so horizontal/diagonal swipes aren't stolen by the parent vertical ListView.
    return globalDistanceMoved.abs() >
        computeHitSlop(pointerDeviceKind, gestureSettings);
  }
}
