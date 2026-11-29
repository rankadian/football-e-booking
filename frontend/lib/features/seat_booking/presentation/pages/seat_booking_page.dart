import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/stadium_models.dart';
import '../state/booking_controller.dart';
import '../widgets/matchday_gate_sheets.dart';
import '../widgets/pending_payment_sheet.dart';
import '../widgets/pov_comparison_sheet.dart';
import '../widgets/printable_pass_sheet.dart';
import '../widgets/qr_matrix_widget.dart';
import '../widgets/seat_matrix_grid.dart';
import '../widgets/seat_pov_3d_viewer.dart';
import '../widgets/stadium_3d_overview.dart';
import '../widgets/stadium_intro_overlay.dart';

enum _ExperiencePhase { intro, home, booking }

class SeatBookingPage extends StatefulWidget {
  final bool enablePersistence;
  final String? sessionStorageKey;
  final bool autoConnect;
  final bool? isDaylight;
  final ValueChanged<bool>? onDaylightChanged;

  const SeatBookingPage({
    super.key,
    this.enablePersistence = true,
    this.sessionStorageKey,
    this.autoConnect = true,
    this.isDaylight,
    this.onDaylightChanged,
  });

  @override
  State<SeatBookingPage> createState() => _SeatBookingPageState();
}

class _SeatBookingPageState extends State<SeatBookingPage>
    with TickerProviderStateMixin {
  late final BookingController _controller;
  late final AnimationController _introController;
  late final AnimationController _roofOpenController;

  _ExperiencePhase _phase = _ExperiencePhase.intro;
  late bool _localDaylight;
  int _activeStep = 0; // 0 = Peta Stadion 3D, 1 = Pilih Kursi 3D & POV

  bool get _isDaylight => widget.isDaylight ?? _localDaylight;

  void _setDaylight(bool value) {
    if (_localDaylight != value) {
      setState(() => _localDaylight = value);
    }
    widget.onDaylightChanged?.call(value);
  }

  @override
  void initState() {
    super.initState();
    _localDaylight = widget.isDaylight ?? true;
    _controller = BookingController(
      autoConnect: widget.autoConnect,
      enablePersistence: widget.enablePersistence,
      sessionStorageKey:
          widget.sessionStorageKey ??
          BookingController.defaultSessionStorageKey,
    );
    _controller.onRemoteNotice = (msg) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
        );
    };

    _introController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 4400),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed &&
              mounted &&
              _phase == _ExperiencePhase.intro) {
            setState(() => _phase = _ExperiencePhase.home);
          }
        });

    _roofOpenController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );

    _introController.forward();
  }

  @override
  void dispose() {
    _introController.dispose();
    _roofOpenController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _skipIntroToHome() {
    _introController.stop();
    _introController.value = 1.0;
    setState(() => _phase = _ExperiencePhase.home);
  }

  void _enterBookingFromHome() {
    setState(() => _phase = _ExperiencePhase.booking);
    _roofOpenController.forward(from: 0.0);
  }

  void _returnToHome() {
    setState(() => _phase = _ExperiencePhase.home);
  }

  String _formatIdr(int amount) {
    final s = amount.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final revIdx = s.length - 1 - i;
      buf.write(s[i]);
      if (revIdx > 0 && revIdx % 3 == 0) {
        buf.write('.');
      }
    }
    return 'Rp $buf';
  }

  String _formatTimer(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _showNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  void _openPovComparison({SeatEntity? seatA}) {
    final pair = _controller.resolvePovComparisonPair(seatA: seatA);
    if (pair == null) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => PovComparisonSheet(
        controller: _controller,
        initialStandA: pair.standA,
        initialSeatA: pair.seatA,
        initialStandB: pair.standB,
        initialSeatB: pair.seatB,
        initialDaylight: _isDaylight,
        onDaylightChanged: _setDaylight,
        formatIdr: _formatIdr,
        onChooseSeat: (chosenStand, chosenSeat) {
          _controller.selectStand(chosenStand);
          if (chosenSeat.status != SeatStatus.selected) {
            final err = _controller.toggleSeatSelection(chosenSeat);
            if (err != null) _showNotice(err);
          } else {
            _controller.setFocusedSeat(chosenSeat);
          }
          setState(() => _activeStep = 1);
        },
        onClose: () => Navigator.of(ctx).pop(),
      ),
    );
  }

  void _openPovPreview(SeatEntity seat) {
    final stand = _controller.standById(seat.standId);
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => SeatPov3DViewer(
          stand: stand,
          initialSeat: seat,
          match: _controller.match,
          standSeats: _controller.currentStandSeats,
          initialDaylight: _isDaylight,
          onDaylightChanged: _setDaylight,
          onStepSeat: (current, {int dRow = 0, int dCol = 0}) =>
              _controller.findAdjacentSeat(current, dRow: dRow, dCol: dCol),
          onSelectSeat: (target) => _controller.selectSeatFromPov(target),
        ),
      ),
    );
  }

  Future<void> _handleCheckout() async {
    if (_controller.selectedSeats.isEmpty || _controller.isCheckingOut) return;

    final order = await showModalBottomSheet<OrderTicketEntity>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CheckoutPaymentModalSheet(
        controller: _controller,
        formatIdr: _formatIdr,
        formatTimer: _formatTimer,
        onConfirmPayment:
            ({
              required customerName,
              required customerIdentityNumber,
              required customerPhoneOrEmail,
              required paymentMethod,
            }) => _controller.checkoutOrder(
              customerName: customerName,
              customerIdentityNumber: customerIdentityNumber,
              customerPhoneOrEmail: customerPhoneOrEmail,
              paymentMethod: paymentMethod,
              autoConfirmPayment: false,
            ),
      ),
    );
    if (order == null || !mounted) return;
    if (order.isPendingPayment) {
      await _openPendingPaymentModal(order);
    } else {
      _showETicketModal(order, isJustPurchased: true);
    }
  }

  Future<void> _openPendingPaymentModal(OrderTicketEntity pendingOrder) async {
    final confirmedOrder = await showModalBottomSheet<OrderTicketEntity>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => PendingPaymentSheet(
        order: pendingOrder,
        formatIdr: _formatIdr,
        standLookup: _controller.standById,
        onConfirmPayment: (code) => _controller.confirmOrderPayment(code),
        onCancelOrder: (code) => _controller.cancelPendingOrder(code),
        onPayLater: () {
          Navigator.of(ctx).pop();
          _showNotice(
            'Pesanan ${pendingOrder.bookingCode} disimpan di Tiket Saya.',
          );
        },
      ),
    );
    if (confirmedOrder == null || !mounted) return;
    _showETicketModal(confirmedOrder, isJustPurchased: true);
  }

  Future<void> _copyBookingSummary(OrderTicketEntity order) async {
    final firstStand = _controller.standById(order.seats.first.standId);
    final seatsText = order.seats.map((s) => s.displayCode).join(', ');
    final summary =
        'GBK E-Ticket ${order.bookingCode} • ${order.match.homeTeam} vs ${order.match.awayTeam} • Gate ${firstStand.gateLabel} (${firstStand.shortCode}: $seatsText) • QR: ${order.qrPayload}';
    await Clipboard.setData(ClipboardData(text: summary));
    _showNotice('Kode ${order.bookingCode} disalin ke clipboard');
  }

  void _openGateWayfinder(OrderTicketEntity order) {
    final targetStand = _controller.standById(order.seats.first.standId);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GateWayfinderSheet(
        order: order,
        stands: _controller.stands,
        targetStand: targetStand,
        initialDaylight: _isDaylight,
        onDaylightChanged: _setDaylight,
        onClose: () => Navigator.of(ctx).pop(),
      ),
    );
  }

  void _openGateScanner({String? initialCode}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GateScannerSheet(
        orders: _controller.myOrders,
        standLookup: _controller.standById,
        initialCode: initialCode,
        onVerifyQr: (raw) => _controller.verifyQrTicket(raw),
        onClose: () => Navigator.of(ctx).pop(),
      ),
    );
  }

  void _openPrintablePass(OrderTicketEntity order) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => PrintablePassSheet(
        order: order,
        standLookup: _controller.standById,
        formatIdr: _formatIdr,
        onCopied: () => _showNotice(
          'Format cetak ${order.bookingCode} disalin ke clipboard.',
        ),
        onClose: () => Navigator.of(ctx).pop(),
      ),
    );
  }

  Future<void> _confirmAndRefundOrder(
    BuildContext sheetContext,
    OrderTicketEntity order,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        final p = AppTheme.of(dialogCtx);
        return AlertDialog(
          backgroundColor: p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            'Ajukan Refund Tiket?',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
          content: Text(
            'Tiket ${order.bookingCode} (${order.seats.map((s) => s.displayCode).join(', ')}) akan dibatalkan, dana dikembalikan, dan kursi segera dilepas kembali ke publik.',
            style: TextStyle(
              fontSize: 12.5,
              color: p.textSecondary,
              height: 1.4,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton(
              key: const ValueKey('confirm_refund_dialog_button'),
              style: FilledButton.styleFrom(
                backgroundColor: p.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Ya, Refund'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    final refunded = await _controller.refundPaidOrder(order.bookingCode);
    if (!mounted) return;
    if (refunded != null) {
      if (sheetContext.mounted) {
        Navigator.of(sheetContext).pop();
      }
      _showNotice('Refund ${order.bookingCode} berhasil & kursi dilepas.');
    }
  }

  Future<void> _openTransferHolderDialog(OrderTicketEntity order) async {
    final updated = await showDialog<OrderTicketEntity>(
      context: context,
      builder: (_) => _TransferHolderDialog(
        bookingCode: order.bookingCode,
        onTransfer:
            ({
              required newCustomerName,
              required newIdentityNumber,
              required newPhoneOrEmail,
            }) => _controller.transferOrderHolder(
              bookingCode: order.bookingCode,
              newCustomerName: newCustomerName,
              newIdentityNumber: newIdentityNumber,
              newPhoneOrEmail: newPhoneOrEmail,
            ),
      ),
    );
    if (!mounted || updated == null) return;
    _showNotice(
      'Tiket ${order.bookingCode} ditransfer ke ${updated.customerName} & QR diperbarui.',
    );
  }

  void _showETicketModal(
    OrderTicketEntity order, {
    bool isJustPurchased = false,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return AnimatedBuilder(
          animation: _controller,
          builder: (_, __) {
            final liveOrder = _controller.myOrders.firstWhere(
              (o) => o.bookingCode == order.bookingCode,
              orElse: () => order,
            );
            return _ETicketModalSheet(
              order: liveOrder,
              totalIdrFormatted: _formatIdr(liveOrder.totalPriceIdr),
              standLookup: _controller.standById,
              isJustPurchased: isJustPurchased,
              onCopyCode: () => _copyBookingSummary(liveOrder),
              onOpenWayfinder: () {
                Navigator.of(ctx).pop();
                _openGateWayfinder(liveOrder);
              },
              onOpenScanner: () {
                Navigator.of(ctx).pop();
                _openGateScanner(
                  initialCode: liveOrder.qrPayload.isNotEmpty
                      ? liveOrder.qrPayload
                      : liveOrder.bookingCode,
                );
              },
              onOpenPrintablePass: () {
                Navigator.of(ctx).pop();
                _openPrintablePass(liveOrder);
              },
              onRequestRefund: liveOrder.isPaid && !liveOrder.isCheckedIn
                  ? () => _confirmAndRefundOrder(ctx, liveOrder)
                  : null,
              onRequestTransfer: liveOrder.isPaid && !liveOrder.isCheckedIn
                  ? () => _openTransferHolderDialog(liveOrder)
                  : null,
              onClose: () => Navigator.of(ctx).pop(),
            );
          },
        );
      },
    );
  }

  void _openMyTicketsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return AnimatedBuilder(
          animation: _controller,
          builder: (_, __) => _MyTicketsModalSheet(
            orders: _controller.myOrders,
            standLookup: _controller.standById,
            formatIdr: _formatIdr,
            onSelectOrder: (order) {
              Navigator.of(ctx).pop();
              if (order.isPendingPayment) {
                _openPendingPaymentModal(order);
              } else if (order.isRefunded) {
                _showNotice(
                  'Tiket ${order.bookingCode} sudah di-refund & kursi dilepas.',
                );
              } else if (order.paymentStatus == OrderPaymentStatus.expired) {
                _showNotice('Pesanan ${order.bookingCode} sudah kadaluwarsa.');
              } else {
                _showETicketModal(order, isJustPurchased: false);
              }
            },
            onOpenWayfinder: (order) {
              Navigator.of(ctx).pop();
              _openGateWayfinder(order);
            },
            onOpenScanner: () {
              Navigator.of(ctx).pop();
              _openGateScanner();
            },
            onClose: () => Navigator.of(ctx).pop(),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final stand = _controller.selectedStand;
        final focusedSeat = _controller.focusedSeatForPov;

        Widget buildContent(BuildContext themedCtx) {
          if (_phase != _ExperiencePhase.booking) {
            return _buildContinuousIntroOrHome(stand);
          }

          final p = AppTheme.of(themedCtx);
          return Scaffold(
            body: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  // 1. Broadcast Match Header + Back to Home + Live Sync + Day/Night + Lock Timer + Tiket Saya
                  _MatchBroadcastHeader(
                    match: _controller.match,
                    hasActiveLock: _controller.hasActiveLock,
                    remainingLockLabel: _formatTimer(
                      _controller.remainingLockSeconds,
                    ),
                    connectionStatus: _controller.connectionStatus,
                    isRealtimeConnected: _controller.isRealtimeConnected,
                    myOrdersCount: _controller.myOrdersCount,
                    isDaylight: _isDaylight,
                    onToggleDayNight: () => _setDaylight(!_isDaylight),
                    onBackToHome: _returnToHome,
                    onRetrySync: _controller.syncWithBackend,
                    onOpenMyTickets: _openMyTicketsSheet,
                  ),

                  // 2. Clean 2-Stage Navigation Pill Switcher
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _StageTabButton(
                              indexLabel: '1',
                              title: 'Peta Stadion 3D',
                              isActive: _activeStep == 0,
                              onTap: () => setState(() => _activeStep = 0),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: _StageTabButton(
                              indexLabel: '2',
                              title: 'Kursi 3D (${stand.shortCode})',
                              isActive: _activeStep == 1,
                              onTap: () => setState(() => _activeStep = 1),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // 3. Stage Content with Smooth Top-Aligned Animated Transition
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 260),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      layoutBuilder: (currentChild, previousChildren) {
                        return Stack(
                          alignment: Alignment.topCenter,
                          children: <Widget>[
                            ...previousChildren,
                            if (currentChild != null) currentChild,
                          ],
                        );
                      },
                      child: _activeStep == 0
                          ? _buildOverviewStage(stand, focusedSeat)
                          : _buildSeatSelectorStage(stand, focusedSeat),
                    ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: _controller.selectedSeats.isEmpty
                ? null
                : _CheckoutDockBar(
                    selectedSeats: _controller.selectedSeats,
                    totalPriceFormatted: _formatIdr(_controller.totalPriceIdr),
                    lockTimerFormatted: _formatTimer(
                      _controller.remainingLockSeconds,
                    ),
                    standLookup: _controller.standById,
                    isCheckingOut: _controller.isCheckingOut,
                    onRemoveSeat: (seat) =>
                        _controller.toggleSeatSelection(seat),
                    onCheckout: _handleCheckout,
                  ),
          );
        }

        if (widget.isDaylight == null) {
          return Theme(
            data: _isDaylight ? AppTheme.lightTheme : AppTheme.darkTheme,
            child: Builder(builder: buildContent),
          );
        }
        return buildContent(context);
      },
    );
  }

  Widget _buildContinuousIntroOrHome(StadiumStand stand) {
    final bool isHome = _phase == _ExperiencePhase.home;
    final int minPrice = _controller.stands
        .map((s) => s.priceIdr)
        .reduce(math.min);

    final double homeDaylight = _isDaylight ? 1.0 : 0.0;
    final double homeLedGlow = _isDaylight ? 0.0 : 0.9;

    return Scaffold(
      backgroundColor: const Color(0xFF0A1D3D),
      body: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: Stadium3DOverview(
              height: null,
              borderRadius: 0,
              stadiumId: _controller.match.stadiumId,
              stands: _controller.stands,
              selectedStand: stand,
              onStandSelected: _controller.selectStand,
              showCityMap: true,
              daylightFactorOverride: isHome ? homeDaylight : null,
              roofOpacity: 1.0,
              ledRingIntensity: isHome ? homeLedGlow : 0.95,
              showPins: false,
              showControls: false,
              showFireworks: !isHome,
              animationProgress: isHome ? 1.0 : 0.0,
              introAnimation: isHome ? null : _introController,
              verticalCenterFraction: isHome ? 0.34 : 0.58,
            ),
          ),
          StadiumIntroOverlay(
            progress: isHome ? 1.0 : _introController.value,
            introAnimation: isHome ? null : _introController,
            isHomeSettled: isHome,
            isHomeDaylight: _isDaylight,
            matches: _controller.matches,
            match: _controller.match,
            venues: _controller.venues,
            selectedVenueId: _controller.selectedVenueId,
            onSelectVenue: (venueId) => _controller.selectVenue(venueId),
            onSelectMatch: (selectedMatch) =>
                _controller.selectMatch(selectedMatch),
            minPriceIdr: minPrice,
            myOrdersCount: _controller.myOrdersCount,
            onSkip: _skipIntroToHome,
            onToggleDayNight: () => _setDaylight(!_isDaylight),
            onChooseSeats: _enterBookingFromHome,
            onOpenMyTickets: _openMyTicketsSheet,
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewStage(StadiumStand stand, SeatEntity? focusedSeat) {
    final p = AppTheme.of(context);
    final Color ctaFill = p.buttonFillForCategory(stand.accentColor);
    final Color ctaFg = p.onColor(ctaFill);

    return SingleChildScrollView(
      key: const ValueKey('stage-overview'),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Interactive 3D Stadium Bowl
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _roofOpenController,
              builder: (context, _) {
                final roofAlpha =
                    (1.0 - Curves.easeOut.transform(_roofOpenController.value))
                        .clamp(0.0, 1.0);
                return Stadium3DOverview(
                  height: 232,
                  stadiumId: _controller.match.stadiumId,
                  stands: _controller.stands,
                  selectedStand: stand,
                  onStandSelected: _controller.selectStand,
                  showCityMap: true,
                  initialDaylightMap: _isDaylight,
                  onDaylightChanged: _setDaylight,
                  roofOpacity: roofAlpha,
                  ledRingIntensity: _isDaylight ? 0.0 : 0.85,
                );
              },
            ),
          ),
          const SizedBox(height: 10),

          // Minimalist Horizontal Stand Selector Pills
          SizedBox(
            height: 60,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _controller.stands.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final item = _controller.stands[index];
                final isSelected = item.id == stand.id;
                final available = _controller.availableCountForStand(item.id);
                final Color itemCategoryCol = p.readableCategory(
                  item.accentColor,
                );

                return InkWell(
                  onTap: () => _controller.selectStand(item),
                  borderRadius: BorderRadius.circular(14),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 150,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? Color.alphaBlend(
                              itemCategoryCol.withValues(
                                alpha: p.isDark ? 0.16 : 0.12,
                              ),
                              p.surface,
                            )
                          : p.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSelected ? itemCategoryCol : p.borderSubtle,
                        width: isSelected ? 1.5 : 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: itemCategoryCol,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                item.shortCode,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                            Icon(Icons.star, size: 10, color: itemCategoryCol),
                            const SizedBox(width: 2),
                            Text(
                              item.viewRating.toStringAsFixed(1),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  _formatIdr(item.priceIdr),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: itemCategoryCol,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$available kursi',
                              style: TextStyle(
                                fontSize: 10,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),

          // Compact Stand Summary + Quick 3D POV & Compare Access
          if (focusedSeat != null) ...[
            _LiveMiniPovCard(
              stand: stand,
              seat: focusedSeat,
              match: _controller.match,
              standSeats: _controller.currentStandSeats,
              formattedPrice: _formatIdr(stand.priceIdr),
              showSeatFocus: false,
              onOpenPov: () => _openPovPreview(focusedSeat),
              onComparePov: () => _openPovComparison(seatA: focusedSeat),
            ),
            const SizedBox(height: 10),
          ],

          // Primary CTA to Step 2 (3D Seat Selector)
          SizedBox(
            height: 48,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: ctaFill,
                foregroundColor: ctaFg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () => setState(() => _activeStep = 1),
              icon: const Icon(Icons.event_seat_rounded, size: 18),
              label: Text(
                'Pilih Nomor Kursi di ${stand.shortCode}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _CrowdSimulatorCard(
            controller: _controller,
            compact: true,
            onBurstFeedback: (count) {
              if (count > 0) {
                _showNotice(
                  'Simulasi $count kursi dikunci penonton lain di ${_controller.match.venueShortCode}.',
                );
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSeatSelectorStage(StadiumStand stand, SeatEntity? focusedSeat) {
    return SingleChildScrollView(
      key: const ValueKey('stage-seats'),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Compact Focus Seat Strip synced with tapped/recommended seat
          if (focusedSeat != null) ...[
            _LiveMiniPovCard(
              stand: stand,
              seat: focusedSeat,
              match: _controller.match,
              standSeats: _controller.currentStandSeats,
              formattedPrice: _formatIdr(stand.priceIdr),
              showSeatFocus: true,
              onOpenPov: () => _openPovPreview(focusedSeat),
              onComparePov: () => _openPovComparison(seatA: focusedSeat),
            ),
            const SizedBox(height: 8),
          ],

          // Minimalist Smart Seat Finder Presets + Adjacent Pair
          _SmartSeatFinderBar(
            controller: _controller,
            onSeatRecommended: (_, __) {},
            onSelectAdjacentPair: () {
              final err = _controller.selectAdjacentSeats(2);
              if (err != null) _showNotice(err);
            },
            onSelectRecommendedSeat: (seat) {
              final err = _controller.toggleSeatSelection(seat);
              if (err != null) _showNotice(err);
            },
            onPinCompare: (seat, st) {
              _controller.pinSeatForCompare(seat, st);
              _showNotice(
                '${st.shortCode} ${seat.displayCode} disimpan sebagai Kandidat B pembanding.',
              );
            },
          ),
          const SizedBox(height: 8),

          // Sculpted 3D Perspective Tiered Seat Grid + 2D Toggle
          SeatMatrixGrid(
            stand: stand,
            seats: _controller.currentStandSeats,
            focusedSeat: focusedSeat,
            onSeatTapped: (seat) {
              final err = _controller.toggleSeatSelection(seat);
              if (err != null) _showNotice(err);
            },
            onPreviewPovTapped: _openPovPreview,
          ),
          const SizedBox(height: 8),

          _CrowdSimulatorCard(
            controller: _controller,
            compact: true,
            onBurstFeedback: (count) {
              if (count > 0) {
                _showNotice(
                  'Simulasi $count kursi dikunci penonton lain di ${_controller.match.venueShortCode}.',
                );
              }
            },
          ),
        ],
      ),
    );
  }
}

class _MatchBroadcastHeader extends StatelessWidget {
  final MatchInfo match;
  final bool hasActiveLock;
  final String remainingLockLabel;
  final BackendConnectionStatus connectionStatus;
  final bool isRealtimeConnected;
  final int myOrdersCount;
  final bool isDaylight;
  final VoidCallback onToggleDayNight;
  final VoidCallback onBackToHome;
  final VoidCallback onRetrySync;
  final VoidCallback onOpenMyTickets;

  const _MatchBroadcastHeader({
    required this.match,
    required this.hasActiveLock,
    required this.remainingLockLabel,
    required this.connectionStatus,
    required this.isRealtimeConnected,
    required this.myOrdersCount,
    required this.isDaylight,
    required this.onToggleDayNight,
    required this.onBackToHome,
    required this.onRetrySync,
    required this.onOpenMyTickets,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final (String badgeText, Color badgeColor) = switch (connectionStatus) {
      BackendConnectionStatus.connected when isRealtimeConnected => (
        'Live WS',
        p.primary,
      ),
      BackendConnectionStatus.connecting => ('Sync', p.accent),
      _ => ('Lokal', p.vipGold),
    };

    final homeCode = TeamVisualHelper.code(match.homeTeam);
    final awayCode = TeamVisualHelper.code(match.awayTeam);

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Kembali ke Beranda Stadion',
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: const Size(30, 30),
              padding: EdgeInsets.zero,
            ),
            onPressed: onBackToHome,
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 16,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(width: 4),
          // Team Crests Dual Badge
          SizedBox(
            width: 38,
            height: 26,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: 1,
                  child: _TeamBadge(
                    code: homeCode.length > 2
                        ? homeCode.substring(0, 2)
                        : homeCode,
                    bg: TeamVisualHelper.color(match.homeTeam),
                  ),
                ),
                Positioned(
                  left: 15,
                  top: 1,
                  child: _TeamBadge(
                    code: awayCode.length > 2
                        ? awayCode.substring(0, 2)
                        : awayCode,
                    bg: TeamVisualHelper.color(match.awayTeam),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${match.homeTeam} vs ${match.awayTeam}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 1),
                Row(
                  children: [
                    Flexible(
                      child: InkWell(
                        onTap: onRetrySync,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: badgeColor.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: badgeColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  badgeText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: badgeColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      flex: 2,
                      child: Text(
                        '${match.stadiumName} • ${match.kickoffLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (hasActiveLock) ...[
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
              decoration: BoxDecoration(
                color: p.vipGold.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: p.vipGold.withValues(alpha: 0.65)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.timer_outlined, size: 12.5, color: p.vipGold),
                  const SizedBox(width: 3),
                  Text(
                    remainingLockLabel,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: p.vipGold,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(width: 4),
          Tooltip(
            message: isDaylight ? 'Mode Malam' : 'Mode Siang',
            child: InkWell(
              key: const ValueKey('booking_daylight_toggle'),
              onTap: onToggleDayNight,
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: p.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.border),
                ),
                child: Icon(
                  isDaylight ? Icons.nightlight_round : Icons.wb_sunny,
                  size: 14.5,
                  color: isDaylight ? p.textPrimary : p.vipGold,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Tooltip(
            message: 'Tiket Saya',
            child: InkWell(
              key: const ValueKey('booking_my_tickets_button'),
              onTap: onOpenMyTickets,
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: myOrdersCount > 0
                        ? p.primary.withValues(alpha: 0.65)
                        : p.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.confirmation_number_outlined,
                      size: 14.5,
                      color: myOrdersCount > 0 ? p.primary : p.textPrimary,
                    ),
                    if (myOrdersCount > 0) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: p.primaryFill,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$myOrdersCount',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            color: p.onPrimaryFill,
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
      ),
    );
  }
}

class _TeamBadge extends StatelessWidget {
  final String code;
  final Color bg;

  const _TeamBadge({required this.code, required this.bg});

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(color: p.background, width: 1.8),
      ),
      child: Text(
        code,
        style: const TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w900,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _StageTabButton extends StatelessWidget {
  final String indexLabel;
  final String title;
  final bool isActive;
  final VoidCallback onTap;

  const _StageTabButton({
    required this.indexLabel,
    required this.title,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: isActive ? p.surfaceElevated : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isActive
                ? p.accent.withValues(alpha: 0.45)
                : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isActive ? p.accentFill : p.surfaceMuted,
                shape: BoxShape.circle,
              ),
              child: Text(
                indexLabel,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: isActive ? p.onAccentFill : p.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isActive ? p.textPrimary : p.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveMiniPovCard extends StatelessWidget {
  final StadiumStand stand;
  final SeatEntity seat;
  final MatchInfo match;
  final List<SeatEntity> standSeats;
  final String formattedPrice;
  final bool showSeatFocus;
  final VoidCallback onOpenPov;
  final VoidCallback? onComparePov;

  const _LiveMiniPovCard({
    required this.stand,
    required this.seat,
    required this.match,
    required this.standSeats,
    required this.formattedPrice,
    this.showSeatFocus = true,
    required this.onOpenPov,
    this.onComparePov,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final p3 = StadiumTribuneMetrics.eyePositionForSeat(
      seat,
      stand.side,
      stadiumId: match.stadiumId,
    );
    final horiz = math.sqrt(p3.x * p3.x + p3.z * p3.z);
    final yaw = math.atan2(-p3.x, -p3.z);
    final pitch = math.atan2(-p3.y, math.max(0.1, horiz));

    final (String statusLabel, Color statusColor) = switch (seat.status) {
      SeatStatus.available => ('Tersedia', p.primary),
      SeatStatus.selected => ('Dipilih', p.primary),
      SeatStatus.reserved => ('Dikunci', p.vipGold),
      SeatStatus.sold => ('Terjual', p.textSecondary),
    };
    final Color standColor = p.readableCategory(stand.accentColor);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // Compact Live 3D View Thumbnail
              GestureDetector(
                onTap: onOpenPov,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 86,
                    height: 58,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        StadiumPovCanvas(
                          camPos: p3,
                          yaw: yaw,
                          pitch: pitch,
                          fovDegrees: 72.0,
                          currentStandSide: stand.side,
                          currentSeat: seat,
                          standSeats: standSeats,
                          match: match,
                          isDaylight: p.isLight,
                        ),
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.45),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 5,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              '360°',
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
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
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showSeatFocus) ...[
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Kursi ${seat.displayCode}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: statusColor.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              statusLabel,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: statusColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${stand.shortCode} • ${seat.tierLabel} • Gate ${stand.gateLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ] else ...[
                      Text(
                        stand.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${stand.sectorCode} • Gate ${stand.gateLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 3),
                    Text(
                      formattedPrice,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: showSeatFocus ? p.accent : standColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  showSeatFocus
                      ? 'Ketuk kursi atau intip pandangan 3D'
                      : 'Lihat sudut pandang dari tribun ini',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: p.textSecondary),
                ),
              ),
              if (onComparePov != null) ...[
                const SizedBox(width: 6),
                InkWell(
                  key: const ValueKey('compare_pov_button'),
                  onTap: onComparePov,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.compare_arrows_rounded,
                          size: 12.5,
                          color: p.accent,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Bandingkan',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: p.contrastButtonBg,
                  foregroundColor: p.contrastButtonFg,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                onPressed: onOpenPov,
                icon: const Icon(Icons.threesixty, size: 13.5),
                label: const Text(
                  'POV 3D',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 10.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CheckoutDockBar extends StatelessWidget {
  final List<SeatEntity> selectedSeats;
  final String totalPriceFormatted;
  final String lockTimerFormatted;
  final StadiumStand Function(String standId) standLookup;
  final bool isCheckingOut;
  final ValueChanged<SeatEntity> onRemoveSeat;
  final VoidCallback onCheckout;

  const _CheckoutDockBar({
    required this.selectedSeats,
    required this.totalPriceFormatted,
    required this.lockTimerFormatted,
    required this.standLookup,
    this.isCheckingOut = false,
    required this.onRemoveSeat,
    required this.onCheckout,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.border)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.45 : 0.10),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Selected seat pills strip with quick remove
            SizedBox(
              height: 28,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: selectedSeats.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (context, idx) {
                  final seat = selectedSeats[idx];
                  final st = standLookup(seat.standId);
                  final catColor = p.readableCategory(st.accentColor);
                  return InkWell(
                    onTap: () => onRemoveSeat(seat),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: catColor.withValues(
                          alpha: p.isDark ? 0.16 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: catColor.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${st.shortCode} ${seat.displayCode}',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.close, size: 12, color: p.textSecondary),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${selectedSeats.length} Kursi Terkunci • $lockTimerFormatted',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: p.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        totalPriceFormatted,
                        style: TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w900,
                          color: p.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: p.primaryFill,
                    foregroundColor: p.onPrimaryFill,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: isCheckingOut ? null : onCheckout,
                  child: Text(
                    isCheckingOut ? 'Memproses...' : 'Pesan Tiket',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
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

class _CheckoutPaymentModalSheet extends StatefulWidget {
  final BookingController controller;
  final String Function(int) formatIdr;
  final String Function(int) formatTimer;
  final Future<OrderTicketEntity?> Function({
    required String customerName,
    required String customerIdentityNumber,
    required String customerPhoneOrEmail,
    required PaymentMethod paymentMethod,
  })
  onConfirmPayment;

  const _CheckoutPaymentModalSheet({
    required this.controller,
    required this.formatIdr,
    required this.formatTimer,
    required this.onConfirmPayment,
  });

  @override
  State<_CheckoutPaymentModalSheet> createState() =>
      _CheckoutPaymentModalSheetState();
}

class _CheckoutPaymentModalSheetState
    extends State<_CheckoutPaymentModalSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _nikCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _promoCtrl = TextEditingController();

  PaymentMethod _selectedMethod = PaymentMethod.qris;
  bool _submitting = false;
  bool _applyingPromo = false;
  String? _promoFeedback;
  bool _promoError = false;

  @override
  void initState() {
    super.initState();
    final saved = widget.controller.savedBuyerProfile;
    if (saved != null) {
      _nameCtrl.text = saved.name;
      _nikCtrl.text = saved.identityNumber;
      _contactCtrl.text = saved.phoneOrEmail;
    }
    final active = widget.controller.activePromoCode;
    if (active != null && active.isNotEmpty) {
      _promoCtrl.text = active;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _nikCtrl.dispose();
    _contactCtrl.dispose();
    _promoCtrl.dispose();
    super.dispose();
  }

  void _fillDemoBuyer() {
    setState(() {
      _nameCtrl.text = 'Budi Santoso';
      _nikCtrl.text = '3174011505950004';
      _contactCtrl.text = '081234567890';
    });
  }

  Future<void> _handleApplyPromo([String? presetCode]) async {
    if (_applyingPromo) return;
    final code = (presetCode ?? _promoCtrl.text).trim().toUpperCase();
    if (presetCode != null) {
      _promoCtrl.text = code;
    }
    setState(() {
      _applyingPromo = true;
      _promoFeedback = null;
      _promoError = false;
    });
    final err = await widget.controller.applyPromoCode(code);
    if (!mounted) return;
    setState(() {
      _applyingPromo = false;
      _promoError = err != null;
      _promoFeedback = err ?? 'Kode promo $code berhasil diterapkan!';
    });
  }

  void _handleClearPromo() {
    widget.controller.clearPromoCode();
    setState(() {
      _promoCtrl.clear();
      _promoFeedback = null;
      _promoError = false;
    });
  }

  IconData _methodIcon(PaymentMethod method) {
    return switch (method) {
      PaymentMethod.qris => Icons.qr_code_2_rounded,
      PaymentMethod.virtualAccount => Icons.account_balance_rounded,
      PaymentMethod.ewallet => Icons.account_balance_wallet_rounded,
    };
  }

  String _methodNote(PaymentMethod method) {
    return switch (method) {
      PaymentMethod.qris => 'Konfirmasi instan • Scan bank & e-wallet',
      PaymentMethod.virtualAccount => 'Nomor VA otomatis aktif 10 menit',
      PaymentMethod.ewallet => 'Notifikasi bayar dikirim ke aplikasi dompet',
    };
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _submitting = true);
    final order = await widget.onConfirmPayment(
      customerName: _nameCtrl.text.trim(),
      customerIdentityNumber: _nikCtrl.text.trim(),
      customerPhoneOrEmail: _contactCtrl.text.trim(),
      paymentMethod: _selectedMethod,
    );
    if (!mounted) return;
    if (order == null) {
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Checkout gagal atau kursi sudah terlepas. Silakan coba lagi.',
          ),
        ),
      );
      return;
    }
    Navigator.of(context).pop(order);
  }

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 24, 12, 12),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.90,
        ),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: p.border),
        ),
        child: AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) {
            final match = widget.controller.match;
            final seats = widget.controller.selectedSeats;
            final subtotal = widget.controller.subtotalPriceIdr;
            final serviceFee = widget.controller.serviceFeeIdr;
            final addOns = widget.controller.selectedAddOnSelections;
            final addOnsTotal = widget.controller.addOnsTotalIdr;
            final discount = widget.controller.discountIdr;
            final activePromo = widget.controller.activePromoCode;
            final totalFormatted = widget.formatIdr(
              widget.controller.totalPriceIdr,
            );
            final lockSeconds = widget.controller.remainingLockSeconds;
            final lockUrgent = lockSeconds > 0 && lockSeconds < 60;

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: p.dragHandle,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Data Pemesan & Pembayaran',
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Lengkapi identitas untuk penerbitan E-Ticket QR.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (lockSeconds > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: (lockUrgent ? p.danger : p.vipGold)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: (lockUrgent ? p.danger : p.vipGold)
                                    .withValues(alpha: 0.65),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.timer_outlined,
                                  size: 13,
                                  color: lockUrgent ? p.danger : p.vipGold,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  widget.formatTimer(lockSeconds),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: lockUrgent ? p.danger : p.vipGold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${match.homeTeam} vs ${match.awayTeam}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${match.stadiumName} • ${match.kickoffLabel}',
                            style: TextStyle(
                              fontSize: 11,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: seats.map((s) {
                              final st = widget.controller.standById(s.standId);
                              final catCol = p.readableCategory(st.accentColor);
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: catCol.withValues(alpha: 0.55),
                                  ),
                                ),
                                child: Text(
                                  '${st.shortCode} • ${s.displayCode}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 8),
                          Divider(height: 1, color: p.divider),
                          const SizedBox(height: 8),
                          _priceLine(
                            p,
                            'Subtotal (${seats.length} Tiket)',
                            widget.formatIdr(subtotal),
                          ),
                          const SizedBox(height: 4),
                          _priceLine(
                            p,
                            'Biaya Layanan (5%)',
                            widget.formatIdr(serviceFee),
                          ),
                          if (addOnsTotal > 0) ...[
                            const SizedBox(height: 4),
                            _priceLine(
                              p,
                              'Add-On Matchday (${addOns.fold<int>(0, (s, item) => s + item.quantity)}x)',
                              widget.formatIdr(addOnsTotal),
                              valueColor: p.accent,
                            ),
                          ],
                          if (discount > 0) ...[
                            const SizedBox(height: 4),
                            _priceLine(
                              p,
                              'Diskon (${activePromo ?? 'PROMO'})',
                              '-${widget.formatIdr(discount)}',
                              valueColor: p.primary,
                            ),
                          ],
                          const SizedBox(height: 6),
                          Divider(height: 1, color: p.divider),
                          const SizedBox(height: 6),
                          _priceLine(
                            p,
                            'Total Pembayaran',
                            totalFormatted,
                            valueColor: p.primary,
                            isTotal: true,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Identitas Pemesan',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          key: const ValueKey('autofill_buyer_button'),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: _fillDemoBuyer,
                          child: Text(
                            'Isi Contoh',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: p.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: const ValueKey('buyer_name_field'),
                      controller: _nameCtrl,
                      textInputAction: TextInputAction.next,
                      style: TextStyle(color: p.textPrimary, fontSize: 13),
                      decoration: _fieldDecoration(
                        p,
                        label: 'Nama Lengkap',
                        hint: 'cth. Budi Santoso',
                        icon: Icons.person_outline_rounded,
                      ),
                      validator: (v) {
                        if (v == null || v.trim().length < 2) {
                          return 'Masukkan nama lengkap sesuai KTP/ID';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 9),
                    TextFormField(
                      key: const ValueKey('buyer_nik_field'),
                      controller: _nikCtrl,
                      textInputAction: TextInputAction.next,
                      style: TextStyle(color: p.textPrimary, fontSize: 13),
                      decoration: _fieldDecoration(
                        p,
                        label: 'NIK / Garuda ID',
                        hint: 'cth. 3174011505950004',
                        icon: Icons.badge_outlined,
                      ),
                      validator: (v) {
                        if (v == null || v.trim().length < 6) {
                          return 'Minimal 6 karakter NIK / ID Suporter';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 9),
                    TextFormField(
                      key: const ValueKey('buyer_contact_field'),
                      controller: _contactCtrl,
                      textInputAction: TextInputAction.done,
                      style: TextStyle(color: p.textPrimary, fontSize: 13),
                      decoration: _fieldDecoration(
                        p,
                        label: 'No. WhatsApp / Email',
                        hint: 'cth. 081234567890 atau email@domain.com',
                        icon: Icons.mark_email_read_outlined,
                      ),
                      validator: (v) {
                        if (v == null || v.trim().length < 5) {
                          return 'Masukkan nomor WhatsApp atau email aktif';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Kode Promo / Voucher',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('promo_code_field'),
                            controller: _promoCtrl,
                            textCapitalization: TextCapitalization.characters,
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                            decoration: _fieldDecoration(
                              p,
                              label: 'Kode Voucher',
                              hint: 'GARUDA15, GBK50, EARLYBIRD',
                              icon: Icons.confirmation_number_outlined,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          key: const ValueKey('apply_promo_button'),
                          style: FilledButton.styleFrom(
                            backgroundColor: activePromo != null
                                ? p.surfaceMuted
                                : p.accentFill,
                            foregroundColor: activePromo != null
                                ? p.textPrimary
                                : p.onAccentFill,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _applyingPromo
                              ? null
                              : (activePromo != null &&
                                    _promoCtrl.text.trim().toUpperCase() ==
                                        activePromo)
                              ? _handleClearPromo
                              : () => _handleApplyPromo(),
                          child: Text(
                            activePromo != null &&
                                    _promoCtrl.text.trim().toUpperCase() ==
                                        activePromo
                                ? 'Hapus'
                                : 'Pakai',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_promoFeedback != null) ...[
                      const SizedBox(height: 5),
                      Text(
                        _promoFeedback!,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _promoError ? p.danger : p.primary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: BookingPricing.availablePromos.map((promo) {
                        final isActive = activePromo == promo.code;
                        return InkWell(
                          key: ValueKey('promo_chip_${promo.code}'),
                          onTap: () => _handleApplyPromo(promo.code),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4.5,
                            ),
                            decoration: BoxDecoration(
                              color: isActive
                                  ? p.primary.withValues(alpha: 0.14)
                                  : p.surfaceElevated,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: isActive ? p.primary : p.border,
                              ),
                            ),
                            child: Text(
                              promo.code,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: isActive ? p.primary : p.accent,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Pre-Order Add-On Matchday',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Ambil di Gate',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: p.accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...MatchdayAddOnCatalog.items.map((item) {
                      final qty = widget.controller.addOnQuantity(item.id);
                      final hasQty = qty > 0;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: hasQty
                                ? p.accent.withValues(alpha: 0.10)
                                : p.surfaceElevated,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: hasQty
                                  ? p.accent.withValues(alpha: 0.65)
                                  : p.border,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      '${widget.formatIdr(item.priceIdr)} • ${item.description}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  InkWell(
                                    key: ValueKey('addon_dec_${item.id}'),
                                    onTap: qty > 0
                                        ? () => widget.controller
                                              .decrementAddOn(item.id)
                                        : null,
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      width: 26,
                                      height: 26,
                                      decoration: BoxDecoration(
                                        color: p.surface,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: p.border),
                                      ),
                                      child: Icon(
                                        Icons.remove,
                                        size: 14,
                                        color: qty > 0
                                            ? p.textPrimary
                                            : p.textMuted,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 24,
                                    child: Text(
                                      '$qty',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: hasQty
                                            ? p.accent
                                            : p.textSecondary,
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    key: ValueKey('addon_inc_${item.id}'),
                                    onTap: () => widget.controller
                                        .incrementAddOn(item.id),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      width: 26,
                                      height: 26,
                                      decoration: BoxDecoration(
                                        color: p.primary.withValues(
                                          alpha: 0.16,
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: p.primary.withValues(
                                            alpha: 0.55,
                                          ),
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.add,
                                        size: 14,
                                        color: p.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 10),
                    Text(
                      'Metode Pembayaran (Simulasi)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...PaymentMethod.values.map((method) {
                      final selected = _selectedMethod == method;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: InkWell(
                          key: ValueKey('payment_method_${method.name}'),
                          onTap: () => setState(() => _selectedMethod = method),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? p.primary.withValues(alpha: 0.12)
                                  : p.surfaceElevated,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: selected ? p.primary : p.border,
                                width: selected ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _methodIcon(method),
                                  size: 20,
                                  color: selected ? p.primary : p.textSecondary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        method.label,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        selected
                                            ? _methodNote(method)
                                            : method.subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: selected
                                              ? p.primary
                                              : p.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  selected
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_off,
                                  size: 18,
                                  color: selected ? p.primary : p.textSecondary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        key: const ValueKey('confirm_payment_button'),
                        style: FilledButton.styleFrom(
                          backgroundColor: p.primaryFill,
                          foregroundColor: p.onPrimaryFill,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: _submitting || seats.isEmpty
                            ? null
                            : _submit,
                        child: _submitting
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: p.onPrimaryFill,
                                ),
                              )
                            : const Text(
                                'Buat Pesanan & Bayar',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _priceLine(
    AppPalette p,
    String label,
    String value, {
    Color? valueColor,
    bool isTotal = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: isTotal ? 12.5 : 11.5,
              color: isTotal ? p.textPrimary : p.textSecondary,
              fontWeight: isTotal ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: isTotal ? 15 : 12,
            fontWeight: isTotal ? FontWeight.w900 : FontWeight.w700,
            color: valueColor ?? p.textPrimary,
          ),
        ),
      ],
    );
  }

  InputDecoration _fieldDecoration(
    AppPalette p, {
    required String label,
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(color: p.textSecondary, fontSize: 12),
      hintStyle: TextStyle(color: p.textMuted, fontSize: 12),
      prefixIcon: Icon(icon, size: 18, color: p.textSecondary),
      filled: true,
      fillColor: p.surfaceElevated,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: p.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: p.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: p.primary),
      ),
    );
  }
}

class _TicketStatusChip extends StatelessWidget {
  final OrderTicketEntity order;

  const _TicketStatusChip({required this.order});

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final (String label, Color color) = switch (order.paymentStatus) {
      OrderPaymentStatus.pendingPayment => ('MENUNGGU BAYAR', p.vipGold),
      OrderPaymentStatus.expired => ('KADALUWARSA', p.danger),
      OrderPaymentStatus.refunded => ('REFUND', p.textSecondary),
      OrderPaymentStatus.paid =>
        order.isCheckedIn ? ('CHECKED-IN', p.vipGold) : ('LUNAS', p.primary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w900,
          color: color,
        ),
      ),
    );
  }
}

class _MyTicketsModalSheet extends StatelessWidget {
  final List<OrderTicketEntity> orders;
  final StadiumStand Function(String standId) standLookup;
  final String Function(int amount) formatIdr;
  final ValueChanged<OrderTicketEntity> onSelectOrder;
  final ValueChanged<OrderTicketEntity>? onOpenWayfinder;
  final VoidCallback? onOpenScanner;
  final VoidCallback onClose;

  const _MyTicketsModalSheet({
    required this.orders,
    required this.standLookup,
    required this.formatIdr,
    required this.onSelectOrder,
    this.onOpenWayfinder,
    this.onOpenScanner,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 24, 12, 16),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.80,
      ),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: p.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
            child: Column(
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.dragHandle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      Icons.confirmation_number_rounded,
                      color: p.primary,
                      size: 19,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Tiket Saya',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    if (onOpenScanner != null) ...[
                      InkWell(
                        key: const ValueKey('open_gate_scanner_button'),
                        onTap: onOpenScanner,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: p.accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: p.accent.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.qr_code_scanner_rounded,
                                size: 12.5,
                                color: p.accent,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Scan',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: p.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${orders.length} E-Ticket',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: p.primary,
                        ),
                      ),
                    ),
                    IconButton(
                      style: IconButton.styleFrom(
                        minimumSize: const Size(30, 30),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: onClose,
                      icon: Icon(
                        Icons.close_rounded,
                        color: p.textSecondary,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.divider),
          if (orders.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 34, 24, 38),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.qr_code_2_rounded,
                    size: 46,
                    color: p.textSecondary,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Belum Ada E-Ticket Aktif',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pilih pertandingan, kunci kursi 3D, dan selesaikan pembayaran untuk melihat E-Ticket Anda di sini.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                ],
              ),
            )
          else
            Flexible(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                shrinkWrap: true,
                itemCount: orders.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final order = orders[index];
                  final firstStand = standLookup(order.seats.first.standId);
                  return InkWell(
                    key: ValueKey('my_ticket_card_${order.bookingCode}'),
                    onTap: () => onSelectOrder(order),
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: order.isCheckedIn
                              ? p.vipGold.withValues(alpha: 0.45)
                              : p.primary.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${order.bookingCode} • ${order.paymentMethod.label}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: p.accent,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              _TicketStatusChip(order: order),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '${order.match.homeTeam} vs ${order.match.awayTeam}',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${order.match.kickoffLabel} • An. ${order.customerName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: order.seats.map((s) {
                              final st = standLookup(s.standId);
                              final catCol = p.readableCategory(st.accentColor);
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: catCol.withValues(alpha: 0.50),
                                  ),
                                ),
                                child: Text(
                                  '${st.shortCode} • ${s.displayCode}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 8),
                          if (order.hasAccessibleSeat) ...[
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.accessible_rounded,
                                    size: 13,
                                    color: p.accessibleFg,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      'Prioritas Difabel • Jalur Landai Baris A',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.accessibleFg,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (order.addOns.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                'Add-On: ${order.addOns.map((a) => '${a.quantity}x ${a.name}').join(', ')}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: p.accent,
                                ),
                              ),
                            ),
                          ],
                          Text(
                            '${formatIdr(order.totalPriceIdr)} • Gate ${firstStand.gateLabel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: p.primary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              if (onOpenWayfinder != null &&
                                  !order.isRefunded &&
                                  order.paymentStatus !=
                                      OrderPaymentStatus.expired) ...[
                                Expanded(
                                  child: OutlinedButton.icon(
                                    key: ValueKey(
                                      'my_ticket_wayfinder_${order.bookingCode}',
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: p.textPrimary,
                                      side: BorderSide(color: p.border),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 8,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    onPressed: () => onOpenWayfinder!(order),
                                    icon: const Icon(
                                      Icons.directions_walk_rounded,
                                      size: 13.5,
                                    ),
                                    label: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        'Arah Gate ${firstStand.gateLabel}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: order.isPendingPayment
                                        ? p.primaryFill
                                        : p.surfaceMuted,
                                    foregroundColor: order.isPendingPayment
                                        ? p.onPrimaryFill
                                        : ((order.paymentStatus ==
                                                      OrderPaymentStatus
                                                          .expired ||
                                                  order.isRefunded)
                                              ? p.textSecondary
                                              : p.accent),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  onPressed: () => onSelectOrder(order),
                                  icon: Icon(
                                    order.isPendingPayment
                                        ? Icons.payment_rounded
                                        : (order.isRefunded
                                              ? Icons.currency_exchange_rounded
                                              : (order.paymentStatus ==
                                                        OrderPaymentStatus
                                                            .expired
                                                    ? Icons.timer_off_outlined
                                                    : Icons.qr_code_2_rounded)),
                                    size: 14,
                                  ),
                                  label: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      order.isPendingPayment
                                          ? 'Bayar Sekarang'
                                          : (order.isRefunded
                                                ? 'Sudah Refund'
                                                : (order.paymentStatus ==
                                                          OrderPaymentStatus
                                                              .expired
                                                      ? 'Kadaluwarsa'
                                                      : 'Lihat QR Gate')),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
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
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _ETicketModalSheet extends StatelessWidget {
  final OrderTicketEntity order;
  final String totalIdrFormatted;
  final StadiumStand Function(String standId) standLookup;
  final bool isJustPurchased;
  final VoidCallback? onCopyCode;
  final VoidCallback? onOpenWayfinder;
  final VoidCallback? onOpenScanner;
  final VoidCallback? onOpenPrintablePass;
  final VoidCallback? onRequestRefund;
  final VoidCallback? onRequestTransfer;
  final VoidCallback onClose;

  const _ETicketModalSheet({
    required this.order,
    required this.totalIdrFormatted,
    required this.standLookup,
    this.isJustPurchased = true,
    this.onCopyCode,
    this.onOpenWayfinder,
    this.onOpenScanner,
    this.onOpenPrintablePass,
    this.onRequestRefund,
    this.onRequestTransfer,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final match = order.match;
    final bookedSeats = order.seats;
    final firstStand = standLookup(bookedSeats.first.standId);
    final qrValue = order.qrPayload.isNotEmpty
        ? order.qrPayload
        : order.bookingCode;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 24, 12, 16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: p.border),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: p.dragHandle,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            CircleAvatar(
              radius: 26,
              backgroundColor: p.isDark
                  ? const Color(0xFF064E3B)
                  : const Color(0xFFD1FAE5),
              child: Icon(Icons.verified_rounded, color: p.primary, size: 32),
            ),
            const SizedBox(height: 12),
            Text(
              isJustPurchased
                  ? 'Pemesanan Berhasil!'
                  : 'E-Ticket Resmi ${match.venueShortCode}',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'E-Ticket resmi telah diterbitkan • Kode ${order.bookingCode}',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: p.textSecondary),
            ),
            const SizedBox(height: 16),

            // Digital Pass / E-Ticket Card with Perforated Tear Line & Scannable QR Code
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: p.isDark
                      ? const [Color(0xFF14223D), Color(0xFF0D1526)]
                      : const [Color(0xFFFFFFFF), Color(0xFFF8FAFC)],
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: p.primary.withValues(alpha: 0.45)),
                boxShadow: p.isLight
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.06),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Upper Pass Section
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${match.venueShortCode} • ${match.competition.toUpperCase()}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: p.accent,
                                  letterSpacing: 0.9,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _TicketStatusChip(order: order),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${match.homeTeam} vs ${match.awayTeam}',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${match.stadiumName} • ${match.kickoffLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${match.venueCity} • Kickoff ${match.countdownLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: p.primary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: p.surfaceElevated,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.borderSubtle),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Pemesan: ${order.customerName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'ID: ${order.customerIdentityNumber} • ${order.customerPhoneOrEmail}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Bayar: ${order.paymentMethod.label}${order.paymentReference.isNotEmpty ? ' • ${order.paymentReference}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: bookedSeats.map((s) {
                            final st = standLookup(s.standId);
                            final catCol = p.readableCategory(st.accentColor);
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: p.surface,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: catCol.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Text(
                                '${st.shortCode} • ${s.displayCode}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        if (order.hasAccessibleSeat ||
                            order.transferredAt != null) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (order.hasAccessibleSeat)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.accessibleBg,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: p.accessibleBorder,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.accessible_rounded,
                                        size: 12,
                                        color: p.accessibleFg,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          'Prioritas Kursi Difabel',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: p.accessibleFg,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (order.transferredAt != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.vipGold.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: p.vipGold.withValues(alpha: 0.55),
                                    ),
                                  ),
                                  child: Text(
                                    'Kepemilikan Ditransfer',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.vipGold,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (order.addOns.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: p.accent.withValues(alpha: 0.09),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: p.accent.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'VOUCHER ADD-ON MATCHDAY',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: p.accent,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                ...order.addOns.map(
                                  (a) => Text(
                                    '• ${a.quantity}x ${a.name}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                                if (order.pickupBoothLabel != null) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    'Ambil di ${order.pickupBoothLabel}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Perforated Divider
                  SizedBox(
                    height: 20,
                    child: CustomPaint(
                      painter: _PerforationPainter(
                        bgColor: p.surface,
                        dashColor: p.border,
                      ),
                    ),
                  ),

                  // Lower ISO QR Stub
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Row(
                      children: [
                        Container(
                          padding: p.isLight ? const EdgeInsets.all(2) : null,
                          decoration: p.isLight
                              ? BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: p.border),
                                )
                              : null,
                          child: QrMatrixView(data: qrValue, size: 86),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'GATE ${firstStand.gateLabel} • ${firstStand.sectorCode}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: p.accent,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${bookedSeats.length} Tiket Terkonfirmasi',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Total: $totalIdrFormatted',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                  color: p.primary,
                                ),
                              ),
                              if (order.discountIdr > 0 ||
                                  order.serviceFeeIdr > 0) ...[
                                const SizedBox(height: 2),
                                Text(
                                  order.discountIdr > 0
                                      ? 'Sudah termasuk layanan & promo ${order.promoCode ?? ''} (-Rp ${order.discountIdr})'
                                      : 'Termasuk biaya layanan Rp ${order.serviceFeeIdr}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: order.discountIdr > 0
                                        ? p.primary
                                        : p.textSecondary,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 3),
                              Text(
                                qrValue,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontFamily: 'monospace',
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),
            if (onOpenWayfinder != null || onCopyCode != null) ...[
              Row(
                children: [
                  if (onOpenWayfinder != null) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('open_gate_wayfinder_button'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textPrimary,
                          side: BorderSide(color: p.border),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: onOpenWayfinder,
                        icon: const Icon(
                          Icons.directions_walk_rounded,
                          size: 15,
                        ),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Arah Gate ${firstStand.gateLabel}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (onCopyCode != null) const SizedBox(width: 8),
                  ],
                  if (onCopyCode != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('copy_booking_code_button'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.accent,
                          side: BorderSide(
                            color: p.accent.withValues(alpha: 0.45),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: onCopyCode,
                        icon: const Icon(Icons.copy_rounded, size: 14),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Salin Kode',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            if (onRequestTransfer != null || onRequestRefund != null) ...[
              Row(
                children: [
                  if (onRequestTransfer != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        key: ValueKey('transfer_ticket_${order.bookingCode}'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textPrimary,
                          side: BorderSide(color: p.border),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: onRequestTransfer,
                        icon: const Icon(Icons.swap_horiz_rounded, size: 15),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Transfer Pemilik',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (onRequestTransfer != null && onRequestRefund != null)
                    const SizedBox(width: 8),
                  if (onRequestRefund != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        key: ValueKey('refund_ticket_${order.bookingCode}'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.danger,
                          side: BorderSide(
                            color: p.danger.withValues(alpha: 0.45),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: onRequestRefund,
                        icon: const Icon(
                          Icons.currency_exchange_rounded,
                          size: 14.5,
                        ),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Ajukan Refund',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            if (onOpenPrintablePass != null || onOpenScanner != null) ...[
              Row(
                children: [
                  if (onOpenPrintablePass != null) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('open_printable_pass_button'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textPrimary,
                          side: BorderSide(color: p.border),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: onOpenPrintablePass,
                        icon: const Icon(Icons.print_rounded, size: 15),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Cetak Pass',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (onOpenScanner != null) const SizedBox(width: 8),
                  ],
                  if (onOpenScanner != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('ticket_verify_scan_button'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.vipGold,
                          side: BorderSide(
                            color: p.vipGold.withValues(alpha: 0.55),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: onOpenScanner,
                        icon: const Icon(
                          Icons.qr_code_scanner_rounded,
                          size: 15,
                        ),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Uji Scan QR',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: p.primaryFill,
                  foregroundColor: p.onPrimaryFill,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: onClose,
                child: const Text(
                  'Selesai',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmartSeatFinderBar extends StatelessWidget {
  final BookingController controller;
  final void Function(SeatEntity seat, String note) onSeatRecommended;
  final VoidCallback onSelectAdjacentPair;
  final ValueChanged<SeatEntity> onSelectRecommendedSeat;
  final void Function(SeatEntity seat, StadiumStand stand) onPinCompare;

  const _SmartSeatFinderBar({
    required this.controller,
    required this.onSeatRecommended,
    required this.onSelectAdjacentPair,
    required this.onSelectRecommendedSeat,
    required this.onPinCompare,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final activePreset = controller.activeRecommendationPreset;
    final note = controller.recommendationNote;
    final focused = controller.focusedSeatForPov;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 13.5, color: p.vipGold),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  'Cari Cepat',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
              ),
              InkWell(
                key: const ValueKey('find_adjacent_pair_button'),
                onTap: onSelectAdjacentPair,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3.5,
                  ),
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: p.accent.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.people_alt_outlined,
                        size: 11.5,
                        color: p.accent,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '2 Berdampingan',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: p.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: SeatRecommendationPreset.values.map((preset) {
                final active = activePreset == preset;
                final isAccessiblePreset =
                    preset == SeatRecommendationPreset.accessible;
                final activeAccent = isAccessiblePreset
                    ? p.accessibleBorder
                    : p.vipGold;
                final accessibleTextCol = p.accessibleFg;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    key: ValueKey('smart_preset_${preset.name}'),
                    onTap: () {
                      final seat = controller.applySmartRecommendation(preset);
                      if (seat != null &&
                          controller.recommendationNote != null) {
                        onSeatRecommended(seat, controller.recommendationNote!);
                      }
                    },
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? activeAccent.withValues(alpha: 0.16)
                            : (isAccessiblePreset
                                  ? p.accessibleBg
                                  : p.surfaceElevated),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: active
                              ? activeAccent
                              : (isAccessiblePreset
                                    ? p.accessibleBorder.withValues(alpha: 0.45)
                                    : p.border),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isAccessiblePreset) ...[
                            Icon(
                              Icons.accessible_rounded,
                              size: 11.5,
                              color: accessibleTextCol,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            preset.label,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: active
                                  ? (isAccessiblePreset
                                        ? accessibleTextCol
                                        : activeAccent)
                                  : (isAccessiblePreset
                                        ? accessibleTextCol
                                        : p.textSecondary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          if (note != null && focused != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: p.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.primary.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    key: const ValueKey('pin_compare_b_button'),
                    onTap: () =>
                        onPinCompare(focused, controller.selectedStand),
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        'Set B',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: p.accent,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  InkWell(
                    key: const ValueKey('select_recommended_seat_button'),
                    onTap: () => onSelectRecommendedSeat(focused),
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.primaryFill,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        focused.status == SeatStatus.selected
                            ? 'Terpilih'
                            : 'Pilih',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                          color: p.onPrimaryFill,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PerforationPainter extends CustomPainter {
  final Color bgColor;
  final Color dashColor;

  _PerforationPainter({required this.bgColor, required this.dashColor});

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final notchPaint = Paint()..color = bgColor;
    canvas.drawCircle(Offset(0, cy), 9, notchPaint);
    canvas.drawCircle(Offset(size.width, cy), 9, notchPaint);

    final dashPaint = Paint()
      ..color = dashColor
      ..strokeWidth = 1.4;
    for (double x = 14; x < size.width - 14; x += 8) {
      canvas.drawLine(Offset(x, cy), Offset(x + 4, cy), dashPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PerforationPainter oldDelegate) =>
      oldDelegate.bgColor != bgColor || oldDelegate.dashColor != dashColor;
}

class _TransferHolderDialog extends StatefulWidget {
  final String bookingCode;
  final Future<OrderTicketEntity?> Function({
    required String newCustomerName,
    required String newIdentityNumber,
    required String newPhoneOrEmail,
  })
  onTransfer;

  const _TransferHolderDialog({
    required this.bookingCode,
    required this.onTransfer,
  });

  @override
  State<_TransferHolderDialog> createState() => _TransferHolderDialogState();
}

class _TransferHolderDialogState extends State<_TransferHolderDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _idCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _idCtrl.dispose();
    _contactCtrl.dispose();
    super.dispose();
  }

  Widget _buildField(
    AppPalette p, {
    required Key fieldKey,
    required TextEditingController controller,
    required String label,
    required String? Function(String?) validator,
  }) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      style: TextStyle(color: p.textPrimary, fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(fontSize: 12, color: p.textSecondary),
        filled: true,
        fillColor: p.surfaceElevated,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.primary),
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      validator: validator,
    );
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _submitting = true);
    final updated = await widget.onTransfer(
      newCustomerName: _nameCtrl.text,
      newIdentityNumber: _idCtrl.text,
      newPhoneOrEmail: _contactCtrl.text,
    );
    if (!mounted) return;
    if (updated != null) {
      Navigator.of(context).pop(updated);
    } else {
      setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return AlertDialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Transfer Pemegang Tiket',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: p.textPrimary,
        ),
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'QR lama akan otomatis hangus setelah kepemilikan ${widget.bookingCode} berpindah.',
                style: TextStyle(fontSize: 11.5, color: p.textSecondary),
              ),
              const SizedBox(height: 12),
              _buildField(
                p,
                fieldKey: const ValueKey('transfer_name_field'),
                controller: _nameCtrl,
                label: 'Nama Penerima',
                validator: (v) => (v == null || v.trim().length < 3)
                    ? 'Masukkan nama lengkap penerima'
                    : null,
              ),
              const SizedBox(height: 10),
              _buildField(
                p,
                fieldKey: const ValueKey('transfer_id_field'),
                controller: _idCtrl,
                label: 'NIK / ID Penerima',
                validator: (v) => (v == null || v.trim().length < 6)
                    ? 'Masukkan NIK/ID minimal 6 karakter'
                    : null,
              ),
              const SizedBox(height: 10),
              _buildField(
                p,
                fieldKey: const ValueKey('transfer_contact_field'),
                controller: _contactCtrl,
                label: 'No. WhatsApp / Email',
                validator: (v) => (v == null || v.trim().length < 5)
                    ? 'Masukkan kontak valid penerima'
                    : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const ValueKey('submit_transfer_dialog_button'),
          style: FilledButton.styleFrom(
            backgroundColor: p.primaryFill,
            foregroundColor: p.onPrimaryFill,
          ),
          onPressed: _submitting ? null : _submit,
          child: const Text('Transfer Tiket'),
        ),
      ],
    );
  }
}

class _CrowdSimulatorCard extends StatelessWidget {
  final BookingController controller;
  final bool compact;
  final ValueChanged<int>? onBurstFeedback;

  const _CrowdSimulatorCard({
    required this.controller,
    this.compact = false,
    this.onBurstFeedback,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final running = controller.isCrowdSimulatorRunning;
    final events = controller.simulatedEventsCount;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: compact ? 7 : 9),
      decoration: BoxDecoration(
        color: running ? p.vipGold.withValues(alpha: 0.08) : p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: running ? p.vipGold.withValues(alpha: 0.45) : p.borderSubtle,
        ),
      ),
      child: Row(
        children: [
          Icon(
            running ? Icons.sensors_rounded : Icons.groups_2_outlined,
            size: 14.5,
            color: running ? p.vipGold : p.textSecondary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Demo Ramai',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: p.textSecondary,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
            decoration: BoxDecoration(
              color: (running ? p.vipGold : p.textMuted).withValues(
                alpha: 0.14,
              ),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              running ? 'LIVE • $events' : '$events ev',
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                color: running ? p.vipGold : p.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton.icon(
            key: const ValueKey('crowd_simulator_toggle'),
            style: OutlinedButton.styleFrom(
              foregroundColor: running ? p.vipGold : p.textPrimary,
              side: BorderSide(color: running ? p.vipGold : p.border),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: controller.toggleCrowdSimulator,
            icon: Icon(
              running ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 13.5,
            ),
            label: Text(
              running ? 'Stop' : 'Demo',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 5),
          FilledButton.icon(
            key: const ValueKey('crowd_simulator_burst'),
            style: FilledButton.styleFrom(
              backgroundColor: p.accent.withValues(alpha: 0.14),
              foregroundColor: p.accent,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () async {
              final n = await controller.triggerCrowdBurst(count: 4);
              onBurstFeedback?.call(n);
            },
            icon: const Icon(Icons.bolt_rounded, size: 13),
            label: const Text(
              '+4',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}
