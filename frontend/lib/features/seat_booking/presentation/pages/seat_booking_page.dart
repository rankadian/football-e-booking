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

  const SeatBookingPage({
    super.key,
    this.enablePersistence = true,
    this.sessionStorageKey,
    this.autoConnect = true,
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
  bool _homeDaylight = true;
  int _activeStep = 0; // 0 = Peta Stadion 3D, 1 = Pilih Kursi 3D & POV

  @override
  void initState() {
    super.initState();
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

  void _openVenuePickerSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _StadiumVenuePickerSheet(
        venues: _controller.venues,
        matches: _controller.matches,
        selectedVenueId:
            _controller.selectedVenueId ?? _controller.match.stadiumId,
        isDaylight: _homeDaylight,
        formatIdr: _formatIdr,
        onSelectVenue: (venueId) async {
          Navigator.of(ctx).pop();
          await _controller.selectVenue(venueId);
          if (mounted) {
            final v = _controller.match;
            _showNotice(
              'Stadion beralih ke ${v.venueShortCode} (${v.venueCity}).',
            );
          }
        },
        onSelectAllVenues: _phase != _ExperiencePhase.booking
            ? () {
                Navigator.of(ctx).pop();
                _controller.selectVenue(null);
              }
            : null,
        onClose: () => Navigator.of(ctx).pop(),
      ),
    );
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
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Ajukan Refund Tiket?',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        content: Text(
          'Tiket ${order.bookingCode} (${order.seats.map((s) => s.displayCode).join(', ')}) akan dibatalkan, dana dikembalikan, dan kursi segera dilepas kembali ke publik.',
          style: const TextStyle(
            fontSize: 12.5,
            color: AppTheme.textSecondary,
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
              backgroundColor: AppTheme.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Ya, Refund'),
          ),
        ],
      ),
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

        if (_phase != _ExperiencePhase.booking) {
          return _buildContinuousIntroOrHome(stand);
        }

        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                // 1. Broadcast Match Header + Back to Home + Live Sync + Lock Timer + Tiket Saya
                _MatchBroadcastHeader(
                  match: _controller.match,
                  hasActiveLock: _controller.hasActiveLock,
                  remainingLockLabel: _formatTimer(
                    _controller.remainingLockSeconds,
                  ),
                  connectionStatus: _controller.connectionStatus,
                  isRealtimeConnected: _controller.isRealtimeConnected,
                  myOrdersCount: _controller.myOrdersCount,
                  onBackToHome: _returnToHome,
                  onRetrySync: _controller.syncWithBackend,
                  onOpenMyTickets: _openMyTicketsSheet,
                ),

                // 2. Clean 2-Stage Navigation Pill Switcher
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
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

                // 3. Stage Content with Smooth Animated Transition
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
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
                  onRemoveSeat: (seat) => _controller.toggleSeatSelection(seat),
                  onCheckout: _handleCheckout,
                ),
        );
      },
    );
  }

  Widget _buildContinuousIntroOrHome(StadiumStand stand) {
    final bool isHome = _phase == _ExperiencePhase.home;
    final int minPrice = _controller.stands
        .map((s) => s.priceIdr)
        .reduce(math.min);

    final double homeDaylight = _homeDaylight ? 1.0 : 0.0;
    final double homeLedGlow = _homeDaylight ? 0.0 : 0.9;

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
            isHomeDaylight: _homeDaylight,
            matches: _controller.matches,
            match: _controller.match,
            venues: _controller.venues,
            selectedVenueId: _controller.selectedVenueId,
            onSelectVenue: (venueId) => _controller.selectVenue(venueId),
            onOpenVenuePicker: _openVenuePickerSheet,
            minPriceIdr: minPrice,
            myOrdersCount: _controller.myOrdersCount,
            onSkip: _skipIntroToHome,
            onToggleDayNight: () =>
                setState(() => _homeDaylight = !_homeDaylight),
            onChooseSeats: _enterBookingFromHome,
            onChooseMatch: (selectedMatch) {
              _controller.selectMatch(selectedMatch);
              _enterBookingFromHome();
            },
            onOpenMyTickets: _openMyTicketsSheet,
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewStage(StadiumStand stand, SeatEntity? focusedSeat) {
    return SingleChildScrollView(
      key: const ValueKey('stage-overview'),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _controller.match.venueAccentColor.withValues(
                  alpha: 0.35,
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.stadium_outlined,
                  size: 16,
                  color: _controller.match.venueAccentColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _controller.match.stadiumName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        '${_controller.match.venueCity} • ${_controller.match.countdownLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: const ValueKey('stage_switch_venue_button'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.accent,
                    side: BorderSide(
                      color: AppTheme.accent.withValues(alpha: 0.45),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _openVenuePickerSheet,
                  child: const Text(
                    'Ganti Stadion',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Dramatic Interactive 3D Stadium Bowl (roof lifts open to reveal pitch!)
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _roofOpenController,
              builder: (context, _) {
                final roofAlpha =
                    (1.0 - Curves.easeOut.transform(_roofOpenController.value))
                        .clamp(0.0, 1.0);
                return Stadium3DOverview(
                  height: 248,
                  stadiumId: _controller.match.stadiumId,
                  stands: _controller.stands,
                  selectedStand: stand,
                  onStandSelected: _controller.selectStand,
                  showCityMap: true,
                  initialDaylightMap: _homeDaylight,
                  onDaylightChanged: (isDaylight) {
                    if (mounted && _homeDaylight != isDaylight) {
                      setState(() => _homeDaylight = isDaylight);
                    }
                  },
                  roofOpacity: roofAlpha,
                  ledRingIntensity: _homeDaylight ? 0.0 : 0.85,
                );
              },
            ),
          ),
          const SizedBox(height: 14),

          // Stand / Category Selector Cards
          SizedBox(
            height: 82,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _controller.stands.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final item = _controller.stands[index];
                final isSelected = item.id == stand.id;
                final available = _controller.availableCountForStand(item.id);

                return InkWell(
                  onTap: () => _controller.selectStand(item),
                  borderRadius: BorderRadius.circular(16),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 172,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? item.accentColor.withValues(alpha: 0.16)
                          : AppTheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected
                            ? item.accentColor
                            : Colors.white.withValues(alpha: 0.08),
                        width: isSelected ? 1.6 : 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: item.accentColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                item.shortCode,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                            ),
                            Icon(Icons.star, size: 11, color: item.accentColor),
                            const SizedBox(width: 2),
                            Text(
                              item.viewRating.toStringAsFixed(1),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textSecondary,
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
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: item.accentColor,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$available kursi',
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: AppTheme.textSecondary,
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
          const SizedBox(height: 14),

          // Live "View from your seat" Card for the selected stand
          if (focusedSeat != null)
            _LiveMiniPovCard(
              stand: stand,
              seat: focusedSeat,
              match: _controller.match,
              standSeats: _controller.currentStandSeats,
              formattedPrice: _formatIdr(stand.priceIdr),
              onOpenPov: () => _openPovPreview(focusedSeat),
              onComparePov: () => _openPovComparison(seatA: focusedSeat),
            ),
          const SizedBox(height: 14),

          // Drill-down Primary CTA into Step 2 (3D Seat Selector)
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: stand.accentColor,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () => setState(() => _activeStep = 1),
              icon: const Icon(Icons.event_seat_rounded, size: 19),
              label: Text(
                'Pilih Nomor Kursi di ${stand.shortCode}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _CrowdSimulatorCard(
            controller: _controller,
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
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Live "View from your seat" Card synced with hovered/tapped seat
          if (focusedSeat != null) ...[
            _LiveMiniPovCard(
              stand: stand,
              seat: focusedSeat,
              match: _controller.match,
              standSeats: _controller.currentStandSeats,
              formattedPrice: _formatIdr(stand.priceIdr),
              onOpenPov: () => _openPovPreview(focusedSeat),
              onComparePov: () => _openPovComparison(seatA: focusedSeat),
            ),
            const SizedBox(height: 10),
          ],

          // Smart Seat Finder Presets + Adjacent Pair + Compare B Pin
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
          const SizedBox(height: 10),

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
}

class _MatchBroadcastHeader extends StatelessWidget {
  final MatchInfo match;
  final bool hasActiveLock;
  final String remainingLockLabel;
  final BackendConnectionStatus connectionStatus;
  final bool isRealtimeConnected;
  final int myOrdersCount;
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
    required this.onBackToHome,
    required this.onRetrySync,
    required this.onOpenMyTickets,
  });

  @override
  Widget build(BuildContext context) {
    final (String badgeText, Color badgeColor) = switch (connectionStatus) {
      BackendConnectionStatus.connected when isRealtimeConnected => (
        'Live WS',
        AppTheme.primary,
      ),
      BackendConnectionStatus.connecting => ('Sync', AppTheme.accent),
      _ => ('Lokal', const Color(0xFFF59E0B)),
    };

    final homeCode = TeamVisualHelper.code(match.homeTeam);
    final awayCode = TeamVisualHelper.code(match.awayTeam);

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 10, 8),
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
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 16,
              color: Colors.white,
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
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary,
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
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppTheme.textSecondary,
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
                color: AppTheme.vipGold.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: AppTheme.vipGold.withValues(alpha: 0.65),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.timer_outlined,
                    size: 12.5,
                    color: AppTheme.vipGold,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    remainingLockLabel,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.vipGold,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(width: 5),
          Tooltip(
            message: 'Tiket Saya',
            child: InkWell(
              key: const ValueKey('booking_my_tickets_button'),
              onTap: onOpenMyTickets,
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: myOrdersCount > 0 ? 8 : 8,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: myOrdersCount > 0
                        ? AppTheme.primary.withValues(alpha: 0.65)
                        : Colors.white.withValues(alpha: 0.16),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.confirmation_number_outlined,
                      size: 14.5,
                      color: myOrdersCount > 0
                          ? AppTheme.primary
                          : Colors.white,
                    ),
                    if (myOrdersCount > 0) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.primary,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$myOrdersCount',
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.black,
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
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(color: AppTheme.background, width: 1.8),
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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: isActive ? AppTheme.surfaceElevated : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isActive
                ? AppTheme.accent.withValues(alpha: 0.45)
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
                color: isActive ? AppTheme.accent : Colors.white12,
                shape: BoxShape.circle,
              ),
              child: Text(
                indexLabel,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: isActive ? Colors.black : AppTheme.textSecondary,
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
                  color: isActive ? Colors.white : AppTheme.textSecondary,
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
  final VoidCallback onOpenPov;
  final VoidCallback? onComparePov;

  const _LiveMiniPovCard({
    required this.stand,
    required this.seat,
    required this.match,
    required this.standSeats,
    required this.formattedPrice,
    required this.onOpenPov,
    this.onComparePov,
  });

  @override
  Widget build(BuildContext context) {
    final p = StadiumTribuneMetrics.eyePositionForSeat(
      seat,
      stand.side,
      stadiumId: match.stadiumId,
    );
    final horiz = math.sqrt(p.x * p.x + p.z * p.z);
    final yaw = math.atan2(-p.x, -p.z);
    final pitch = math.atan2(-p.y, math.max(0.1, horiz));

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Live 3D View from your seat preview window
          GestureDetector(
            onTap: onOpenPov,
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
              child: SizedBox(
                height: 122,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    StadiumPovCanvas(
                      camPos: p,
                      yaw: yaw,
                      pitch: pitch,
                      fovDegrees: 72.0,
                      currentStandSide: stand.side,
                      currentSeat: seat,
                      standSeats: standSeats,
                      match: match,
                      isDaylight: true,
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.12),
                              Colors.black.withValues(alpha: 0.56),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 12,
                      top: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${stand.sectorCode} • ${seat.tierLabel}',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    if (onComparePov != null)
                      Positioned(
                        right: 10,
                        top: 8,
                        child: InkWell(
                          key: const ValueKey('compare_pov_button'),
                          onTap: onComparePov,
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4.5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.68),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: AppTheme.accent.withValues(alpha: 0.65),
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.compare_arrows_rounded,
                                  size: 13,
                                  color: AppTheme.accent,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Bandingkan',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      left: 12,
                      bottom: 10,
                      child: Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: AppTheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'View from your seat',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 8,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.94),
                          foregroundColor: const Color(0xFF0F172A),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        onPressed: onOpenPov,
                        icon: const Icon(Icons.threesixty, size: 15),
                        label: const Text(
                          'POV 3D',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Ticket Block / Row / Seat / Gate Metadata Row (Overflow-Safe)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        stand.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      seat.tierLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: stand.accentColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _TicketMetaCol(
                        label: 'TRIBUN',
                        value: stand.shortCode,
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: _TicketMetaCol(
                        label: 'BARIS',
                        value: seat.rowLabel,
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: _TicketMetaCol(
                        label: 'KURSI',
                        value: '${seat.seatNumber}',
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: _TicketMetaCol(
                        label: 'GATE',
                        value: stand.gateLabel,
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            formattedPrice,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.accent,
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
        ],
      ),
    );
  }
}

class _TicketMetaCol extends StatelessWidget {
  final String label;
  final String value;

  const _TicketMetaCol({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w700,
            color: AppTheme.textSecondary,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: AppTheme.textPrimary,
          ),
        ),
      ],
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
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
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
                  return InkWell(
                    onTap: () => onRemoveSeat(seat),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: st.accentColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: st.accentColor.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${st.shortCode} ${seat.displayCode}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.close,
                            size: 12,
                            color: Colors.white70,
                          ),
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
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        totalPriceFormatted,
                        style: const TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w900,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.black,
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
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 24, 12, 12),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.90,
        ),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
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
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Data Pemesan & Pembayaran',
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Lengkapi identitas untuk penerbitan E-Ticket QR.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.textSecondary,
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
                              color:
                                  (lockUrgent
                                          ? AppTheme.danger
                                          : AppTheme.vipGold)
                                      .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color:
                                    (lockUrgent
                                            ? AppTheme.danger
                                            : AppTheme.vipGold)
                                        .withValues(alpha: 0.65),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.timer_outlined,
                                  size: 13,
                                  color: lockUrgent
                                      ? AppTheme.danger
                                      : AppTheme.vipGold,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  widget.formatTimer(lockSeconds),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: lockUrgent
                                        ? AppTheme.danger
                                        : AppTheme.vipGold,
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
                        color: AppTheme.background,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.10),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${match.homeTeam} vs ${match.awayTeam}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${match.stadiumName} • ${match.kickoffLabel}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: seats.map((s) {
                              final st = widget.controller.standById(s.standId);
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.surface,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: st.accentColor.withValues(
                                      alpha: 0.55,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  '${st.shortCode} • ${s.displayCode}',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 8),
                          const Divider(height: 1, color: Colors.white12),
                          const SizedBox(height: 8),
                          _priceLine(
                            'Subtotal (${seats.length} Tiket)',
                            widget.formatIdr(subtotal),
                          ),
                          const SizedBox(height: 4),
                          _priceLine(
                            'Biaya Layanan (5%)',
                            widget.formatIdr(serviceFee),
                          ),
                          if (addOnsTotal > 0) ...[
                            const SizedBox(height: 4),
                            _priceLine(
                              'Add-On Matchday (${addOns.fold<int>(0, (s, item) => s + item.quantity)}x)',
                              widget.formatIdr(addOnsTotal),
                              valueColor: AppTheme.accent,
                            ),
                          ],
                          if (discount > 0) ...[
                            const SizedBox(height: 4),
                            _priceLine(
                              'Diskon (${activePromo ?? 'PROMO'})',
                              '-${widget.formatIdr(discount)}',
                              valueColor: AppTheme.primary,
                            ),
                          ],
                          const SizedBox(height: 6),
                          const Divider(height: 1, color: Colors.white12),
                          const SizedBox(height: 6),
                          _priceLine(
                            'Total Pembayaran',
                            totalFormatted,
                            valueColor: AppTheme.primary,
                            isTotal: true,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Identitas Pemesan',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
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
                          child: const Text(
                            'Isi Contoh',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.accent,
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
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: _fieldDecoration(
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
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: _fieldDecoration(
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
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: _fieldDecoration(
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
                    const Text(
                      'Kode Promo / Voucher',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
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
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                            decoration: _fieldDecoration(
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
                                ? AppTheme.surfaceElevated
                                : AppTheme.accent,
                            foregroundColor: activePromo != null
                                ? Colors.white
                                : Colors.black,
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
                          color: _promoError
                              ? AppTheme.danger
                              : AppTheme.primary,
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
                                  ? AppTheme.primary.withValues(alpha: 0.16)
                                  : AppTheme.background,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: isActive
                                    ? AppTheme.primary
                                    : Colors.white.withValues(alpha: 0.14),
                              ),
                            ),
                            child: Text(
                              promo.code,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: isActive
                                    ? AppTheme.primary
                                    : AppTheme.accent,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    const Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Pre-Order Add-On Matchday',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Ambil di Gate',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.accent,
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
                                ? AppTheme.accent.withValues(alpha: 0.10)
                                : AppTheme.background,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: hasQty
                                  ? AppTheme.accent.withValues(alpha: 0.65)
                                  : Colors.white.withValues(alpha: 0.10),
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
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      '${widget.formatIdr(item.priceIdr)} • ${item.description}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: AppTheme.textSecondary,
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
                                        color: AppTheme.surface,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: Colors.white.withValues(
                                            alpha: 0.14,
                                          ),
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.remove,
                                        size: 14,
                                        color: qty > 0
                                            ? Colors.white
                                            : Colors.white24,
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
                                            ? AppTheme.accent
                                            : Colors.white70,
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
                                        color: AppTheme.primary.withValues(
                                          alpha: 0.18,
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: AppTheme.primary.withValues(
                                            alpha: 0.55,
                                          ),
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.add,
                                        size: 14,
                                        color: AppTheme.primary,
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
                    const Text(
                      'Metode Pembayaran (Simulasi)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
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
                                  ? AppTheme.primary.withValues(alpha: 0.12)
                                  : AppTheme.background,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: selected
                                    ? AppTheme.primary
                                    : Colors.white.withValues(alpha: 0.12),
                                width: selected ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _methodIcon(method),
                                  size: 20,
                                  color: selected
                                      ? AppTheme.primary
                                      : AppTheme.textSecondary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        method.label,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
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
                                              ? AppTheme.primary
                                              : AppTheme.textSecondary,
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
                                  color: selected
                                      ? AppTheme.primary
                                      : AppTheme.textSecondary,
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
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: _submitting || seats.isEmpty
                            ? null
                            : _submit,
                        child: _submitting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Colors.black,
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
              color: isTotal ? Colors.white : AppTheme.textSecondary,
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
            color: valueColor ?? Colors.white,
          ),
        ),
      ],
    );
  }

  InputDecoration _fieldDecoration({
    required String label,
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
      hintStyle: TextStyle(
        color: AppTheme.textSecondary.withValues(alpha: 0.55),
        fontSize: 12,
      ),
      prefixIcon: Icon(icon, size: 18, color: AppTheme.textSecondary),
      filled: true,
      fillColor: AppTheme.background,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppTheme.primary),
      ),
    );
  }
}

class _TicketStatusChip extends StatelessWidget {
  final OrderTicketEntity order;

  const _TicketStatusChip({required this.order});

  @override
  Widget build(BuildContext context) {
    final (String label, Color color) = switch (order.paymentStatus) {
      OrderPaymentStatus.pendingPayment => ('MENUNGGU BAYAR', AppTheme.vipGold),
      OrderPaymentStatus.expired => ('KADALUWARSA', AppTheme.danger),
      OrderPaymentStatus.refunded => ('REFUND', AppTheme.textSecondary),
      OrderPaymentStatus.paid =>
        order.isCheckedIn
            ? ('CHECKED-IN', AppTheme.vipGold)
            : ('LUNAS', AppTheme.primary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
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
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 24, 12, 16),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.80,
      ),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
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
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(
                      Icons.confirmation_number_rounded,
                      color: AppTheme.primary,
                      size: 19,
                    ),
                    const SizedBox(width: 7),
                    const Expanded(
                      child: Text(
                        'Tiket Saya',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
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
                            color: AppTheme.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: AppTheme.accent.withValues(alpha: 0.5),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.qr_code_scanner_rounded,
                                size: 12.5,
                                color: AppTheme.accent,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'Scan',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.accent,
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
                        color: AppTheme.primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${orders.length} E-Ticket',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.primary,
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
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppTheme.textSecondary,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Colors.white12),
          if (orders.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 34, 24, 38),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.qr_code_2_rounded,
                    size: 46,
                    color: AppTheme.textSecondary,
                  ),
                  SizedBox(height: 10),
                  Text(
                    'Belum Ada E-Ticket Aktif',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Pilih pertandingan, kunci kursi 3D, dan selesaikan pembayaran untuk melihat E-Ticket Anda di sini.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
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
                        color: AppTheme.background,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: order.isCheckedIn
                              ? AppTheme.vipGold.withValues(alpha: 0.45)
                              : AppTheme.primary.withValues(alpha: 0.35),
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
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.accent,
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
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${order.match.kickoffLabel} • An. ${order.customerName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: order.seats.map((s) {
                              final st = standLookup(s.standId);
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.surface,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: st.accentColor.withValues(
                                      alpha: 0.45,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  '${st.shortCode} • ${s.displayCode}',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 8),
                          if (order.hasAccessibleSeat) ...[
                            const Padding(
                              padding: EdgeInsets.only(bottom: 4),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.accessible_rounded,
                                    size: 13,
                                    color: Color(0xFF67E8F9),
                                  ),
                                  SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      'Prioritas Difabel • Jalur Landai Baris A',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFFA5F3FC),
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
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.accent,
                                ),
                              ),
                            ),
                          ],
                          Text(
                            '${formatIdr(order.totalPriceIdr)} • Gate ${firstStand.gateLabel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: AppTheme.primary,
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
                                      foregroundColor: Colors.white,
                                      side: BorderSide(
                                        color: Colors.white.withValues(
                                          alpha: 0.18,
                                        ),
                                      ),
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
                                        ? AppTheme.primary
                                        : AppTheme.surfaceElevated,
                                    foregroundColor: order.isPendingPayment
                                        ? Colors.black
                                        : ((order.paymentStatus ==
                                                      OrderPaymentStatus
                                                          .expired ||
                                                  order.isRefunded)
                                              ? AppTheme.textSecondary
                                              : AppTheme.accent),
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
    final match = order.match;
    final bookedSeats = order.seats;
    final firstStand = standLookup(bookedSeats.first.standId);
    final qrValue = order.qrPayload.isNotEmpty
        ? order.qrPayload
        : order.bookingCode;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 24, 12, 16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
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
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            const CircleAvatar(
              radius: 26,
              backgroundColor: Color(0xFF064E3B),
              child: Icon(
                Icons.verified_rounded,
                color: AppTheme.primary,
                size: 32,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              isJustPurchased
                  ? 'Pemesanan Berhasil!'
                  : 'E-Ticket Resmi ${match.venueShortCode}',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'E-Ticket resmi telah diterbitkan • Kode ${order.bookingCode}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 16),

            // Digital Pass / E-Ticket Card with Perforated Tear Line & Scannable QR Code
            Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF14223D), Color(0xFF0D1526)],
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: AppTheme.primary.withValues(alpha: 0.45),
                ),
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
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.accent,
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
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${match.stadiumName} • ${match.kickoffLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${match.venueCity} • Kickoff ${match.countdownLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primary,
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
                            color: Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Pemesan: ${order.customerName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'ID: ${order.customerIdentityNumber} • ${order.customerPhoneOrEmail}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Bayar: ${order.paymentMethod.label}${order.paymentReference.isNotEmpty ? ' • ${order.paymentReference}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.accent,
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
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.background,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: st.accentColor.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Text(
                                '${st.shortCode} • ${s.displayCode}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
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
                                    color: const Color(0xFF083344),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: const Color(0xFF67E8F9),
                                    ),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.accessible_rounded,
                                        size: 12,
                                        color: Color(0xFF67E8F9),
                                      ),
                                      SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          'Prioritas Kursi Difabel',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFFA5F3FC),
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
                                    color: AppTheme.vipGold.withValues(
                                      alpha: 0.14,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: AppTheme.vipGold.withValues(
                                        alpha: 0.55,
                                      ),
                                    ),
                                  ),
                                  child: const Text(
                                    'Kepemilikan Ditransfer',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.vipGold,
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
                              color: AppTheme.accent.withValues(alpha: 0.09),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppTheme.accent.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'VOUCHER ADD-ON MATCHDAY',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.accent,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                ...order.addOns.map(
                                  (a) => Text(
                                    '• ${a.quantity}x ${a.name}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                if (order.pickupBoothLabel != null) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    'Ambil di ${order.pickupBoothLabel}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: AppTheme.textSecondary,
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
                      painter: _PerforationPainter(bgColor: AppTheme.surface),
                    ),
                  ),

                  // Lower ISO QR Stub
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Row(
                      children: [
                        QrMatrixView(data: qrValue, size: 86),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'GATE ${firstStand.gateLabel} • ${firstStand.sectorCode}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.accent,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${bookedSeats.length} Tiket Terkonfirmasi',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Total: $totalIdrFormatted',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                  color: AppTheme.primary,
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
                                        ? AppTheme.primary
                                        : AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 3),
                              Text(
                                qrValue,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontFamily: 'monospace',
                                  color: AppTheme.textSecondary,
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
                          foregroundColor: Colors.white,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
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
                          foregroundColor: AppTheme.accent,
                          side: BorderSide(
                            color: AppTheme.accent.withValues(alpha: 0.45),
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
                          foregroundColor: Colors.white,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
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
                          foregroundColor: AppTheme.danger,
                          side: BorderSide(
                            color: AppTheme.danger.withValues(alpha: 0.45),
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
                          foregroundColor: Colors.white,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.24),
                          ),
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
                          foregroundColor: AppTheme.vipGold,
                          side: BorderSide(
                            color: AppTheme.vipGold.withValues(alpha: 0.55),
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
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.black,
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
    final activePreset = controller.activeRecommendationPreset;
    final note = controller.recommendationNote;
    final focused = controller.focusedSeatForPov;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 15,
                color: AppTheme.vipGold,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Cari Kursi Cerdas',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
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
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: AppTheme.accent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.people_alt_outlined,
                        size: 12,
                        color: AppTheme.accent,
                      ),
                      SizedBox(width: 4),
                      Text(
                        '2 Berdampingan',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: SeatRecommendationPreset.values.map((preset) {
                final active = activePreset == preset;
                final isAccessiblePreset =
                    preset == SeatRecommendationPreset.accessible;
                final activeAccent = isAccessiblePreset
                    ? const Color(0xFF67E8F9)
                    : AppTheme.vipGold;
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
                        horizontal: 10,
                        vertical: 5.5,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? activeAccent.withValues(alpha: 0.18)
                            : AppTheme.background,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: active
                              ? activeAccent
                              : (isAccessiblePreset
                                    ? const Color(
                                        0xFF67E8F9,
                                      ).withValues(alpha: 0.35)
                                    : Colors.white.withValues(alpha: 0.12)),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isAccessiblePreset) ...[
                            Icon(
                              Icons.accessible_rounded,
                              size: 12,
                              color: active
                                  ? activeAccent
                                  : const Color(0xFF67E8F9),
                            ),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            preset.label,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: active
                                  ? activeAccent
                                  : (isAccessiblePreset
                                        ? const Color(0xFFA5F3FC)
                                        : AppTheme.textSecondary),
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
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppTheme.primary.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      note,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    key: const ValueKey('pin_compare_b_button'),
                    onTap: () =>
                        onPinCompare(focused, controller.selectedStand),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'Set B',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.accent,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  InkWell(
                    key: const ValueKey('select_recommended_seat_button'),
                    onTap: () => onSelectRecommendedSeat(focused),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        focused.status == SeatStatus.selected
                            ? 'Terpilih'
                            : 'Pilih',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: Colors.black,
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

  _PerforationPainter({required this.bgColor});

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final notchPaint = Paint()..color = bgColor;
    canvas.drawCircle(Offset(0, cy), 9, notchPaint);
    canvas.drawCircle(Offset(size.width, cy), 9, notchPaint);

    final dashPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1.4;
    for (double x = 14; x < size.width - 14; x += 8) {
      canvas.drawLine(Offset(x, cy), Offset(x + 4, cy), dashPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PerforationPainter oldDelegate) =>
      oldDelegate.bgColor != bgColor;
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

  Widget _buildField({
    required Key fieldKey,
    required TextEditingController controller,
    required String label,
    required String? Function(String?) validator,
  }) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      style: const TextStyle(color: Colors.white, fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 12),
        filled: true,
        fillColor: AppTheme.background,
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
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text(
        'Transfer Pemegang Tiket',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: Colors.white,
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
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              _buildField(
                fieldKey: const ValueKey('transfer_name_field'),
                controller: _nameCtrl,
                label: 'Nama Penerima',
                validator: (v) => (v == null || v.trim().length < 3)
                    ? 'Masukkan nama lengkap penerima'
                    : null,
              ),
              const SizedBox(height: 10),
              _buildField(
                fieldKey: const ValueKey('transfer_id_field'),
                controller: _idCtrl,
                label: 'NIK / ID Penerima',
                validator: (v) => (v == null || v.trim().length < 6)
                    ? 'Masukkan NIK/ID minimal 6 karakter'
                    : null,
              ),
              const SizedBox(height: 10),
              _buildField(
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
            backgroundColor: AppTheme.primary,
            foregroundColor: Colors.black,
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
    final running = controller.isCrowdSimulatorRunning;
    final events = controller.simulatedEventsCount;
    final activity =
        controller.lastSimulatorActivity ??
        'Uji rebutan kursi & kunci real-time di ${controller.match.venueShortCode}';

    return Container(
      padding: EdgeInsets.fromLTRB(12, compact ? 8 : 10, 12, compact ? 8 : 10),
      decoration: BoxDecoration(
        color: running
            ? AppTheme.vipGold.withValues(alpha: 0.08)
            : AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: running
              ? AppTheme.vipGold.withValues(alpha: 0.55)
              : Colors.white.withValues(alpha: 0.10),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                running ? Icons.sensors_rounded : Icons.groups_2_outlined,
                size: 16,
                color: running ? AppTheme.vipGold : AppTheme.accent,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Simulator Pembeli Real-Time',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      activity,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: (running ? AppTheme.vipGold : Colors.white).withValues(
                    alpha: 0.12,
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  running ? 'LIVE • $events' : '$events ev',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: running ? AppTheme.vipGold : AppTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('crowd_simulator_toggle'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: running ? AppTheme.vipGold : Colors.white,
                    side: BorderSide(
                      color: (running ? AppTheme.vipGold : Colors.white)
                          .withValues(alpha: 0.28),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: controller.toggleCrowdSimulator,
                  icon: Icon(
                    running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 15,
                  ),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      running ? 'Hentikan Demo' : 'Demo Crowd',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('crowd_simulator_burst'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.accent.withValues(alpha: 0.16),
                    foregroundColor: AppTheme.accent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () async {
                    final n = await controller.triggerCrowdBurst(count: 4);
                    onBurstFeedback?.call(n);
                  },
                  icon: const Icon(Icons.bolt_rounded, size: 15),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Simulasi Ramai +4',
                      style: TextStyle(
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
    );
  }
}

class _StadiumVenuePickerSheet extends StatelessWidget {
  final List<StadiumVenueInfo> venues;
  final List<MatchInfo> matches;
  final String? selectedVenueId;
  final bool isDaylight;
  final String Function(int amount) formatIdr;
  final ValueChanged<String> onSelectVenue;
  final VoidCallback? onSelectAllVenues;
  final VoidCallback onClose;

  const _StadiumVenuePickerSheet({
    required this.venues,
    required this.matches,
    required this.selectedVenueId,
    required this.isDaylight,
    required this.formatIdr,
    required this.onSelectVenue,
    this.onSelectAllVenues,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final Color sheetBg = isDaylight
        ? Colors.white.withValues(alpha: 0.96)
        : AppTheme.surface;
    final Color sheetBorder = isDaylight
        ? const Color(0xFFCBD5E1)
        : Colors.white.withValues(alpha: 0.14);
    final Color handleColor = isDaylight
        ? const Color(0xFFCBD5E1)
        : Colors.white24;
    final Color titleColor = isDaylight
        ? const Color(0xFF0F172A)
        : Colors.white;
    final Color headerAccent = isDaylight
        ? const Color(0xFF1D4ED8)
        : AppTheme.accent;
    final Color secondaryText = isDaylight
        ? const Color(0xFF475569)
        : AppTheme.textSecondary;
    final Color dividerColor = isDaylight
        ? const Color(0xFFE2E8F0)
        : Colors.white12;

    return Container(
      key: const ValueKey('venue_picker_sheet_container'),
      margin: const EdgeInsets.fromLTRB(12, 24, 12, 16),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.80,
      ),
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: sheetBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDaylight ? 0.18 : 0.45),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
            child: Column(
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: handleColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.stadium_outlined, color: headerAccent, size: 19),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Pilih Stadion Pertandingan',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: titleColor,
                        ),
                      ),
                    ),
                    if (onSelectAllVenues != null)
                      TextButton(
                        key: const ValueKey('venue_picker_show_all_button'),
                        onPressed: onSelectAllVenues,
                        child: Text(
                          'Semua',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: headerAccent,
                          ),
                        ),
                      ),
                    IconButton(
                      style: IconButton.styleFrom(
                        minimumSize: const Size(30, 30),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: onClose,
                      icon: Icon(
                        Icons.close_rounded,
                        color: secondaryText,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: dividerColor),
          Flexible(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              shrinkWrap: true,
              itemCount: venues.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final venue = venues[index];
                final isSelected = selectedVenueId == venue.id;
                final venueMatches = matches
                    .where((m) => m.stadiumId == venue.id)
                    .toList();
                final Color cardBg = isSelected
                    ? Color.alphaBlend(
                        venue.accentColor.withValues(
                          alpha: isDaylight ? 0.10 : 0.12,
                        ),
                        isDaylight ? Colors.white : AppTheme.surface,
                      )
                    : (isDaylight
                          ? const Color(0xFFF1F5F9)
                          : AppTheme.background);
                final Color cardBorder = isSelected
                    ? venue.accentColor
                    : (isDaylight
                          ? const Color(0xFFE2E8F0)
                          : Colors.white.withValues(alpha: 0.12));
                final Color venueStatColor = isDaylight
                    ? Color.lerp(
                        venue.accentColor,
                        const Color(0xFF0F172A),
                        0.24,
                      )!
                    : venue.accentColor;

                return InkWell(
                  key: ValueKey('venue_picker_card_${venue.id}'),
                  onTap: () => onSelectVenue(venue.id),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: cardBorder,
                        width: isSelected ? 1.5 : 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: venue.accentColor,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                venue.shortCode,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.black,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    venue.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: titleColor,
                                    ),
                                  ),
                                  Text(
                                    '${venue.city} • ${venue.capacityLabel}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: secondaryText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              isSelected
                                  ? Icons.check_circle_rounded
                                  : Icons.arrow_forward_ios_rounded,
                              size: isSelected ? 18 : 13,
                              color: isSelected
                                  ? venue.accentColor
                                  : secondaryText,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${venueMatches.length} Laga aktif • Mulai ${formatIdr(venue.minPriceIdr)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: venueStatColor,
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
