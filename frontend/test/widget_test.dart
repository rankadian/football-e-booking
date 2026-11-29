import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stadium_seat_3d/core/theme/app_theme.dart';
import 'package:stadium_seat_3d/features/seat_booking/domain/entities/stadium_models.dart';
import 'package:stadium_seat_3d/features/seat_booking/presentation/state/booking_controller.dart';
import 'package:stadium_seat_3d/features/seat_booking/presentation/widgets/qr_matrix_widget.dart';
import 'package:stadium_seat_3d/features/seat_booking/presentation/widgets/seat_pov_3d_viewer.dart';
import 'package:stadium_seat_3d/main.dart';

void main() {
  test(
    'BookingController selects seats, finds adjacent pairs, switches matches, and handles PENDING_PAYMENT to PAID',
    () async {
      final controller = BookingController(
        autoConnect: false,
        enablePersistence: false,
      );
      expect(controller.matches.length, greaterThanOrEqualTo(3));

      final availableSeats = controller.currentStandSeats
          .where((s) => s.status == SeatStatus.available)
          .toList();

      expect(availableSeats.length, greaterThanOrEqualTo(5));

      for (int i = 0; i < BookingController.maxSelectableSeats; i++) {
        final err = controller.toggleSeatSelection(availableSeats[i]);
        expect(err, isNull);
      }

      expect(
        controller.selectedSeats.length,
        BookingController.maxSelectableSeats,
      );
      expect(controller.hasActiveLock, isTrue);

      // 5th seat should be rejected
      final fifthErr = controller.toggleSeatSelection(availableSeats[4]);
      expect(fifthErr, isNotNull);

      // Adjacent auto-picker should lock 2 contiguous seats in the same row
      final adjErr = controller.selectAdjacentSeats(2);
      expect(adjErr, isNull);
      expect(controller.selectedSeats.length, 2);
      expect(
        controller.selectedSeats[0].rowIndex,
        controller.selectedSeats[1].rowIndex,
      );
      expect(
        (controller.selectedSeats[1].colIndex -
                controller.selectedSeats[0].colIndex)
            .abs(),
        1,
      );

      // Checkout defaults to PENDING_PAYMENT until user confirms payment
      final pendingOrder = await controller.checkoutOrder(
        customerName: 'Raka Pratama',
        customerIdentityNumber: '3174012004980001',
        customerPhoneOrEmail: '081234567890',
        paymentMethod: PaymentMethod.ewallet,
      );
      expect(pendingOrder, isNotNull);
      expect(pendingOrder!.isPendingPayment, isTrue);
      expect(pendingOrder.customerName, 'Raka Pratama');
      expect(pendingOrder.paymentMethod, PaymentMethod.ewallet);
      expect(pendingOrder.paymentReference, isNotEmpty);
      expect(controller.myOrdersCount, 1);

      // Unpaid ticket must be rejected by Gate QR scanner
      final unpaidScan = await controller.verifyQrTicket(
        pendingOrder.bookingCode,
      );
      expect(unpaidScan.valid, isFalse);

      // Confirming payment transitions to PAID and unlocks QR check-in
      final paidOrder = await controller.confirmOrderPayment(
        pendingOrder.bookingCode,
      );
      expect(paidOrder, isNotNull);
      expect(paidOrder!.isPaid, isTrue);

      // Simulate another controller confirming promo & smart seat presets cleanly
      final smartCtrl = BookingController(
        autoConnect: false,
        enablePersistence: false,
      );
      final closest = smartCtrl.applySmartRecommendation(
        SeatRecommendationPreset.closestPitch,
      );
      expect(closest, isNotNull);
      expect(closest!.rowIndex, 0);
      expect(smartCtrl.recommendationNote, isNotNull);

      final budget = smartCtrl.applySmartRecommendation(
        SeatRecommendationPreset.bestBudget,
      );
      expect(budget, isNotNull);
      expect(smartCtrl.selectedStand.priceIdr, 350000);

      final pair = smartCtrl.resolvePovComparisonPair();
      expect(pair, isNotNull);
      expect(pair!.seatA.id, isNot(pair.seatB.id));

      final vipStand = smartCtrl.stands.first;
      smartCtrl.selectStand(vipStand);
      final vipSeat = smartCtrl.currentStandSeats.firstWhere(
        (s) => s.status == SeatStatus.available,
      );
      expect(smartCtrl.toggleSeatSelection(vipSeat), isNull);
      expect(smartCtrl.subtotalPriceIdr, 1250000);
      expect(smartCtrl.serviceFeeIdr, 62500);
      expect(await smartCtrl.applyPromoCode('INVALID'), isNotNull);
      expect(await smartCtrl.applyPromoCode('GBK50'), isNull);
      expect(smartCtrl.discountIdr, 50000);
      expect(smartCtrl.totalPriceIdr, 1262500);

      final promoOrder = await smartCtrl.checkoutOrder(
        customerName: 'Siti Aminah',
        customerIdentityNumber: '3174010203',
        customerPhoneOrEmail: '081111111',
        paymentMethod: PaymentMethod.qris,
        autoConfirmPayment: true,
      );
      expect(promoOrder, isNotNull);
      expect(promoOrder!.subtotalIdr, 1250000);
      expect(promoOrder.serviceFeeIdr, 62500);
      expect(promoOrder.discountIdr, 50000);
      expect(promoOrder.promoCode, 'GBK50');
      expect(promoOrder.totalPriceIdr, 1262500);
      expect(smartCtrl.savedBuyerProfile?.name, 'Siti Aminah');

      final scan1 = await smartCtrl.verifyQrTicket(promoOrder.qrPayload);
      expect(scan1.valid, isTrue);
      expect(scan1.alreadyUsed, isFalse);
      expect(smartCtrl.myOrders.first.isCheckedIn, isTrue);

      final scanDup = await smartCtrl.verifyQrTicket(promoOrder.bookingCode);
      expect(scanDup.valid, isFalse);
      expect(scanDup.alreadyUsed, isTrue);

      final scanBad = await smartCtrl.verifyQrTicket('GBK-0000');
      expect(scanBad.valid, isFalse);
      expect(scanBad.alreadyUsed, isFalse);

      expect(GateGuideInfo.forStand(vipStand).facilities, isNotEmpty);
      smartCtrl.dispose();

      // Switching match updates active fixture cleanly
      await controller.selectMatch(controller.matches[2]);
      expect(controller.match.id, controller.matches[2].id);
      expect(controller.selectedSeats, isEmpty);

      controller.dispose();
    },
  );

  test(
    'BookingController persists userId, buyer profile, orders, and check-in state across reload',
    () async {
      const sessionKey = 'test_isolated_session_v1';
      final ctrl1 = BookingController(
        autoConnect: false,
        userId: 'usr-persist-001',
        enablePersistence: true,
        sessionStorageKey: sessionKey,
      );
      final targetSeat = ctrl1.currentStandSeats.firstWhere(
        (s) => s.status == SeatStatus.available,
      );
      expect(ctrl1.toggleSeatSelection(targetSeat), isNull);
      final order = await ctrl1.checkoutOrder(
        customerName: 'Andi Wijaya',
        customerIdentityNumber: '31740199990001',
        customerPhoneOrEmail: '081999888777',
        paymentMethod: PaymentMethod.qris,
        autoConfirmPayment: true,
      );
      expect(order, isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      ctrl1.dispose();

      // Simulate browser/app reload with fresh controller instance
      final ctrl2 = BookingController(
        autoConnect: false,
        enablePersistence: true,
        sessionStorageKey: sessionKey,
      );
      await ctrl2.restoreLocalSession();
      expect(ctrl2.userId, 'usr-persist-001');
      expect(ctrl2.savedBuyerProfile?.name, 'Andi Wijaya');
      expect(ctrl2.myOrdersCount, 1);
      expect(ctrl2.myOrders.first.bookingCode, order!.bookingCode);
      final restoredSeat = ctrl2.currentStandSeats.firstWhere(
        (s) => s.id == targetSeat.id,
      );
      expect(restoredSeat.status, SeatStatus.sold);
      ctrl2.dispose();
    },
  );

  test(
    'QrMatrixEncoder generates valid Version 3 29x29 matrix with finder patterns',
    () {
      final matrix = QrMatrixEncoder.encode(
        'TICKET:GBK-1234:match-gbk-001:stand-west-A2',
      );
      expect(matrix.length, 29);
      for (final row in matrix) {
        expect(row.length, 29);
      }
      // Top-left, top-right, bottom-left finder corners and centers
      expect(matrix[0][0], isTrue);
      expect(matrix[3][3], isTrue);
      expect(matrix[1][1], isFalse);
      expect(matrix[0][28], isTrue);
      expect(matrix[3][25], isTrue);
      expect(matrix[28][0], isTrue);
      expect(matrix[25][3], isTrue);
    },
  );

  testWidgets(
    'StadiumSeat3DApp renders cleanly on phone viewport, supports smart finder, POV compare, promo checkout, and Tiket Saya',
    (WidgetTester tester) async {
      // Simulate narrow mobile phone viewport (360x800) to guard against overflow
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const StadiumSeat3DApp());

      // Starts on continuous intro experience ("Loading the stadium" + Skip)
      expect(find.text('Loading the stadium'), findsOneWidget);
      final skipBtn = find.byKey(const ValueKey('intro_skip_button'));
      expect(skipBtn, findsOneWidget);

      await tester.tap(skipBtn);
      await tester.pumpAndSettle();

      // Aerial Home Screen with minimalist Stadium & Match Dropdowns (default GBK)
      expect(find.text('Upcoming matches'), findsOneWidget);
      expect(find.text('GBK • 2 Laga'), findsOneWidget);
      expect(find.text('Jepang'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('match_dropdown_button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('match_dropdown_item_match-gbk-002')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Arab Saudi'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('match_dropdown_button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('match_dropdown_item_match-gbk-001')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Jepang'), findsOneWidget);

      final chooseSeatsBtn = find.byKey(const ValueKey('choose_seats_button'));
      expect(chooseSeatsBtn, findsOneWidget);

      await tester.tap(chooseSeatsBtn);
      await tester.pumpAndSettle();

      expect(find.text('Indonesia vs Jepang'), findsOneWidget);
      expect(find.text('POV 3D'), findsOneWidget);

      // Open Synchronized 2-Seat POV Comparison Modal
      final compareBtn = find.byKey(const ValueKey('compare_pov_button'));
      await tester.ensureVisible(compareBtn);
      await tester.tap(compareBtn);
      await tester.pumpAndSettle();
      expect(find.text('Bandingkan POV 3D (A vs B)'), findsOneWidget);
      expect(find.text('Jarak Tengah'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // Drill down into Stage 2 (3D Tiered Seat Selector + Smart Seat Finder)
      final enterSeatsBtn = find.text('Pilih Nomor Kursi di VIP BARAT');
      await tester.ensureVisible(enterSeatsBtn);
      await tester.pumpAndSettle();
      await tester.tap(enterSeatsBtn);
      await tester.pumpAndSettle();

      final centerPreset = find.byKey(
        const ValueKey('smart_preset_centerLine'),
      );
      await tester.ensureVisible(centerPreset);
      await tester.tap(centerPreset);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('select_recommended_seat_button')),
        findsOneWidget,
      );

      // Select a seat via 2D matrix view & verify checkout dock appears
      final toggle2dBtn = find.text('3D Tier');
      await tester.ensureVisible(toggle2dBtn);
      await tester.pumpAndSettle();
      await tester.tap(toggle2dBtn);
      await tester.pumpAndSettle();

      final seatTileBtn = find.byKey(const ValueKey('seat_tile_stand-west-A2'));
      await tester.ensureVisible(seatTileBtn);
      await tester.pumpAndSettle();
      await tester.tap(seatTileBtn);
      await tester.pumpAndSettle();
      expect(find.text('Pesan Tiket'), findsOneWidget);

      // Open Customer Details, Cost Breakdown & Payment Sheet
      await tester.tap(find.text('Pesan Tiket'));
      await tester.pumpAndSettle();
      expect(find.text('Data Pemesan & Pembayaran'), findsOneWidget);
      expect(find.text('Biaya Layanan (5%)'), findsOneWidget);

      // Apply GBK50 promo chip
      final gbkPromoChip = find.byKey(const ValueKey('promo_chip_GBK50'));
      await tester.ensureVisible(gbkPromoChip);
      await tester.tap(gbkPromoChip);
      await tester.pumpAndSettle();
      expect(find.text('Diskon (GBK50)'), findsOneWidget);

      // Autofill buyer form & select Virtual Account
      final autofillBtn = find.byKey(const ValueKey('autofill_buyer_button'));
      await tester.ensureVisible(autofillBtn);
      await tester.tap(autofillBtn);
      await tester.pumpAndSettle();

      final vaOption = find.byKey(
        const ValueKey('payment_method_virtualAccount'),
      );
      await tester.ensureVisible(vaOption);
      await tester.tap(vaOption);
      await tester.pumpAndSettle();

      final confirmPayBtn = find.byKey(
        const ValueKey('confirm_payment_button'),
      );
      await tester.ensureVisible(confirmPayBtn);
      await tester.tap(confirmPayBtn);
      await tester.pumpAndSettle();

      // Enters PENDING_PAYMENT waiting modal with live timer & payment details
      expect(find.text('Menunggu Pembayaran'), findsOneWidget);
      expect(find.text('MENUNGGU BAYAR'), findsOneWidget);

      final simConfirmBtn = find.byKey(
        const ValueKey('simulate_confirm_payment_button'),
      );
      await tester.ensureVisible(simConfirmBtn);
      await tester.tap(simConfirmBtn);
      await tester.pumpAndSettle();

      // Verify E-Ticket with ISO QR code, promo savings, and matchday actions
      expect(find.text('Pemesanan Berhasil!'), findsOneWidget);
      expect(find.textContaining('Budi Santoso'), findsAtLeastNWidgets(1));
      expect(find.textContaining('Virtual Account'), findsAtLeastNWidgets(1));
      expect(find.textContaining('GBK50'), findsAtLeastNWidgets(1));
      expect(find.byType(QrMatrixView), findsOneWidget);
      expect(
        find.byKey(const ValueKey('open_gate_wayfinder_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('copy_booking_code_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ticket_verify_scan_button')),
        findsOneWidget,
      );

      final doneBtn = find.text('Selesai');
      await tester.ensureVisible(doneBtn);
      await tester.tap(doneBtn);
      await tester.pumpAndSettle();

      // Open "Tiket Saya" and launch Gate Steward QR Scanner Simulator
      final myTicketsBtn = find.byKey(
        const ValueKey('booking_my_tickets_button'),
      );
      expect(myTicketsBtn, findsOneWidget);
      await tester.tap(myTicketsBtn);
      await tester.pumpAndSettle();

      expect(find.text('Tiket Saya'), findsOneWidget);
      expect(find.text('1 E-Ticket'), findsOneWidget);
      expect(
        AppTheme.of(
          tester.element(find.text('1 E-Ticket')),
        ).surface.computeLuminance(),
        greaterThan(0.7),
      );

      await tester.tap(find.byKey(const ValueKey('open_gate_scanner_button')));
      await tester.pumpAndSettle();
      expect(find.text('Simulasi Petugas Gate QR'), findsOneWidget);

      // First scan succeeds -> second scan rejects duplicate check-in
      final verifyBtn = find.byKey(const ValueKey('verify_qr_button'));
      await tester.ensureVisible(verifyBtn);
      await tester.tap(verifyBtn);
      await tester.pumpAndSettle();
      expect(find.text('VALID • CHECK-IN BERHASIL'), findsOneWidget);

      await tester.ensureVisible(verifyBtn);
      await tester.tap(verifyBtn);
      await tester.pumpAndSettle();
      expect(find.text('DITOLAK • TIKET SUDAH TERPAKAI'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // Verify CHECKED-IN badge updated in Tiket Saya and open 3D Gate Wayfinder
      await tester.tap(myTicketsBtn);
      await tester.pumpAndSettle();
      expect(find.text('CHECKED-IN'), findsOneWidget);

      final wayfinderBtn = find.textContaining('Arah Gate');
      await tester.ensureVisible(wayfinderBtn);
      await tester.tap(wayfinderBtn);
      await tester.pumpAndSettle();

      expect(find.text('GATE A DISOROT'), findsOneWidget);
      final closeWayfinderBtn = find.text('Tutup Panduan Gate');
      await tester.ensureVisible(closeWayfinderBtn);
      await tester.tap(closeWayfinderBtn);
      await tester.pumpAndSettle();

      // Open Fullscreen 360° Seat POV Viewer & verify Light <-> Dark sync
      final povBtn = find.text('POV 3D');
      await tester.ensureVisible(povBtn);
      await tester.pumpAndSettle();
      await tester.tap(povBtn);
      await tester.pumpAndSettle();

      expect(find.text('Tengah Lapangan'), findsOneWidget);
      expect(find.textContaining('POV Kursi'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsAtLeastNWidgets(1));
      expect(
        AppTheme.of(tester.element(find.text('Tengah Lapangan'))).isDark,
        isFalse,
      );

      final povToggle = find.byKey(const ValueKey('pov_daylight_toggle'));
      await tester.tap(povToggle);
      await tester.pumpAndSettle();
      expect(
        AppTheme.of(tester.element(find.text('Tengah Lapangan'))).isDark,
        isTrue,
      );

      await tester.tap(povToggle);
      await tester.pumpAndSettle();
      expect(
        AppTheme.of(tester.element(find.text('Tengah Lapangan'))).isDark,
        isFalse,
      );
    },
  );

  test(
    'BookingController handles backend WebSocket events and JSON models cleanly',
    () {
      final controller = BookingController(
        autoConnect: false,
        enablePersistence: false,
        userId: 'usr-local-test',
      );
      final targetSeat = controller.currentStandSeats.firstWhere(
        (s) => s.status == SeatStatus.available,
      );

      controller.handleWsEvent({
        'type': 'CONNECTED',
        'timestamp': '2026-11-26T00:00:00Z',
        'lockTtlSeconds': 600,
      });

      // Simulate another user locking targetSeat via WebSocket
      controller.handleWsEvent({
        'type': 'SEAT_LOCKED',
        'payload': {
          'standId': targetSeat.standId,
          'seatIds': [targetSeat.id],
          'userId': 'usr-other-user',
          'expiresAt': DateTime.now().millisecondsSinceEpoch + 600000,
        },
      });
      final afterOtherLock = controller.currentStandSeats.firstWhere(
        (s) => s.id == targetSeat.id,
      );
      expect(afterOtherLock.status, SeatStatus.reserved);
      expect(controller.toggleSeatSelection(afterOtherLock), isNotNull);

      // Simulate expiry/unlock via WebSocket
      controller.handleWsEvent({
        'type': 'SEAT_UNLOCKED',
        'payload': {
          'standId': targetSeat.standId,
          'seatIds': [targetSeat.id],
          'reason': 'expired',
        },
      });
      final afterUnlock = controller.currentStandSeats.firstWhere(
        (s) => s.id == targetSeat.id,
      );
      expect(afterUnlock.status, SeatStatus.available);

      // Simulate another client completing checkout via WebSocket
      controller.handleWsEvent({
        'type': 'SEATS_SOLD',
        'payload': {
          'standId': targetSeat.standId,
          'seatIds': [targetSeat.id],
          'bookingCode': 'GBK-9999',
        },
      });
      final afterSold = controller.currentStandSeats.firstWhere(
        (s) => s.id == targetSeat.id,
      );
      expect(afterSold.status, SeatStatus.sold);

      final parsedStand = StadiumStand.fromJson({
        'id': 'stand-west',
        'name': 'Tribun Barat (VIP)',
        'shortCode': 'VIP BARAT',
        'side': 'west',
        'category': 'vip',
        'priceIdr': 1250000,
        'rowsCount': 8,
        'seatsPerRow': 14,
        'accentColorHex': '#F59E0B',
      });
      expect(parsedStand.accentColor, const Color(0xFFF59E0B));

      controller.dispose();
    },
  );

  test(
    'BookingController Opsi 5: Kursi Difabel, Pre-Order Add-On, Transfer holder & Refund seat release',
    () async {
      final controller = BookingController(
        autoConnect: false,
        enablePersistence: false,
      );

      final rec = controller.applySmartRecommendation(
        SeatRecommendationPreset.accessible,
      );
      expect(rec, isNotNull);
      expect(rec!.isAccessible, isTrue);
      expect(rec.rowIndex, 0);
      expect(controller.toggleSeatSelection(rec), isNull);

      controller.incrementAddOn('mineral-snack');
      controller.incrementAddOn('mineral-snack');
      controller.incrementAddOn('raincoat-poncho');
      expect(controller.addOnsTotalIdr, 95000);
      expect(
        controller.totalPriceIdr,
        controller.subtotalPriceIdr + controller.serviceFeeIdr + 95000,
      );

      final order = await controller.checkoutOrder(
        customerName: 'Pemilik Awal',
        customerIdentityNumber: '3174010011223344',
        customerPhoneOrEmail: '081211112222',
        autoConfirmPayment: true,
      );
      expect(order, isNotNull);
      expect(order!.isPaid, isTrue);
      expect(order.hasAccessibleSeat, isTrue);
      expect(order.addOns.length, 2);
      expect(order.addOnsTotalIdr, 95000);
      expect(order.pickupBoothLabel, contains('Booth Gate'));
      expect(controller.addOnsTotalIdr, 0);

      final oldQr = order.qrPayload;
      final transferred = await controller.transferOrderHolder(
        bookingCode: order.bookingCode,
        newCustomerName: 'Penerima Baru',
        newIdentityNumber: '3174099988887777',
        newPhoneOrEmail: '081299990000',
      );
      expect(transferred, isNotNull);
      expect(transferred!.customerName, 'Penerima Baru');
      expect(transferred.transferredAt, isNotNull);
      expect(transferred.qrPayload, isNot(equals(oldQr)));

      final oldQrCheck = await controller.verifyQrTicket(oldQr, dryRun: true);
      expect(oldQrCheck.valid, isFalse);

      final newQrCheck = await controller.verifyQrTicket(
        transferred.qrPayload,
        dryRun: true,
      );
      expect(newQrCheck.valid, isTrue);

      final refunded = await controller.refundPaidOrder(order.bookingCode);
      expect(refunded, isNotNull);
      expect(refunded!.paymentStatus, OrderPaymentStatus.refunded);
      expect(refunded.isRefunded, isTrue);

      final releasedSeat = controller
          .seatsForStandId(rec.standId)
          .firstWhere((s) => s.id == rec.id);
      expect(releasedSeat.status, SeatStatus.available);

      final refundTwice = await controller.refundPaidOrder(order.bookingCode);
      expect(refundTwice, isNull);

      // Checked-in ticket cannot be refunded
      expect(controller.toggleSeatSelection(releasedSeat), isNull);
      final checkedOrder = await controller.checkoutOrder(
        customerName: 'Penonton Gate',
        customerIdentityNumber: '3174019999888877',
        customerPhoneOrEmail: '081277776666',
        autoConfirmPayment: true,
      );
      expect(checkedOrder, isNotNull);
      final gateRes = await controller.verifyQrTicket(checkedOrder!.qrPayload);
      expect(gateRes.valid, isTrue);
      expect(
        await controller.refundPaidOrder(checkedOrder.bookingCode),
        isNull,
      );

      controller.dispose();
    },
  );

  testWidgets(
    'Opsi 5 UI on phone viewport: Kursi Difabel, Pre-Order Add-On, Transfer Pemilik & Refund',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const StadiumSeat3DApp(enablePersistence: false, autoConnect: false),
      );
      await tester.pump(const Duration(milliseconds: 250));

      final skipBtn = find.byKey(const ValueKey('intro_skip_button'));
      if (skipBtn.evaluate().isNotEmpty) {
        await tester.tap(skipBtn);
        await tester.pumpAndSettle();
      }

      final chooseSeatsBtn = find.byKey(const ValueKey('choose_seats_button'));
      await tester.ensureVisible(chooseSeatsBtn);
      await tester.tap(chooseSeatsBtn);
      await tester.pumpAndSettle();

      final enterSeatsBtn = find.text('Pilih Nomor Kursi di VIP BARAT');
      await tester.ensureVisible(enterSeatsBtn);
      await tester.pumpAndSettle();
      await tester.tap(enterSeatsBtn);
      await tester.pumpAndSettle();

      // Scroll horizontal Smart Seat Finder bar to Kursi Difabel preset
      final accessiblePreset = find.byKey(
        const ValueKey('smart_preset_accessible'),
      );
      await tester.ensureVisible(accessiblePreset);
      await tester.pumpAndSettle();
      await tester.tap(accessiblePreset);
      await tester.pumpAndSettle();

      final selectRecBtn = find.byKey(
        const ValueKey('select_recommended_seat_button'),
      );
      await tester.ensureVisible(selectRecBtn);
      await tester.pumpAndSettle();
      await tester.tap(selectRecBtn);
      await tester.pumpAndSettle();

      // Proceed to Checkout sheet
      final orderBtn = find.text('Pesan Tiket');
      await tester.ensureVisible(orderBtn);
      await tester.tap(orderBtn);
      await tester.pumpAndSettle();

      final autofillBtn = find.byKey(const ValueKey('autofill_buyer_button'));
      await tester.ensureVisible(autofillBtn);
      await tester.tap(autofillBtn);
      await tester.pumpAndSettle();

      // Pre-order 1 Add-On Matchday
      final addOnIncBtn = find.byKey(const ValueKey('addon_inc_mineral-snack'));
      await tester.ensureVisible(addOnIncBtn);
      await tester.tap(addOnIncBtn);
      await tester.pumpAndSettle();
      expect(find.text('Add-On Matchday (1x)'), findsOneWidget);

      final confirmPayBtn = find.byKey(
        const ValueKey('confirm_payment_button'),
      );
      await tester.ensureVisible(confirmPayBtn);
      await tester.tap(confirmPayBtn);
      await tester.pumpAndSettle();

      final simConfirmBtn = find.byKey(
        const ValueKey('simulate_confirm_payment_button'),
      );
      await tester.ensureVisible(simConfirmBtn);
      await tester.tap(simConfirmBtn);
      await tester.pumpAndSettle();

      // Verify E-Ticket displays Kursi Difabel badge and Add-On Voucher
      expect(find.text('Prioritas Kursi Difabel'), findsOneWidget);
      expect(find.text('VOUCHER ADD-ON MATCHDAY'), findsOneWidget);
      expect(find.textContaining('Paket Minum & Snack'), findsOneWidget);

      // Transfer ticket holder identity
      final transferBtn = find.text('Transfer Pemilik');
      await tester.ensureVisible(transferBtn);
      await tester.pumpAndSettle();
      await tester.tap(transferBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('transfer_name_field')),
        'Raka Pratama',
      );
      await tester.enterText(
        find.byKey(const ValueKey('transfer_id_field')),
        '3174011122223333',
      );
      await tester.enterText(
        find.byKey(const ValueKey('transfer_contact_field')),
        '081355556666',
      );
      await tester.tap(
        find.byKey(const ValueKey('submit_transfer_dialog_button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pemesan: Raka Pratama'), findsOneWidget);
      expect(find.text('Kepemilikan Ditransfer'), findsOneWidget);

      // Refund ticket and verify status in Tiket Saya
      final refundBtn = find.text('Ajukan Refund');
      await tester.ensureVisible(refundBtn);
      await tester.pumpAndSettle();
      await tester.tap(refundBtn);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('confirm_refund_dialog_button')),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('berhasil & kursi dilepas'), findsOneWidget);

      final myTicketsBtn = find.byKey(
        const ValueKey('booking_my_tickets_button'),
      );
      await tester.tap(myTicketsBtn);
      await tester.pumpAndSettle();
      expect(find.text('REFUND'), findsOneWidget);
      expect(find.text('Sudah Refund'), findsOneWidget);
    },
  );

  test(
    'BookingController Opsi 6: Multi-Stadion GBK/JIS/GBLA, Crowd Simulator & Countdown',
    () async {
      final controller = BookingController(
        autoConnect: false,
        enablePersistence: false,
      );
      expect(controller.matches.length, 4);
      expect(controller.venues.length, 3);
      expect(controller.selectedVenueId, 'gbk');
      expect(controller.match.stadiumId, 'gbk');
      expect(controller.venueFilteredMatches.length, 2);

      await controller.selectVenue('jis');
      expect(controller.selectedVenueId, 'jis');
      expect(controller.match.stadiumId, 'jis');
      expect(controller.venueFilteredMatches.length, 1);

      await controller.selectVenue(null);
      expect(controller.selectedVenueId, isNull);
      expect(controller.venueFilteredMatches.length, 4);

      // Switch to Match #3 (JIS - Jakarta International Stadium)
      await controller.selectMatch(controller.matches[2]);
      expect(controller.match.stadiumId, 'jis');
      expect(controller.match.venueShortCode, 'JIS');
      expect(controller.match.venueCity, 'Jakarta Utara');
      expect(controller.stands.first.gateLabel, 'Ramp Barat');
      expect(controller.stands.first.priceIdr, 950000);
      expect(controller.match.countdownLabel, isNotEmpty);
      expect(
        GateGuideInfo.forStand(
          controller.stands.first,
          stadiumId: 'jis',
        ).gateTitle,
        contains('Ramp Barat'),
      );

      // Switch to Match #4 (GBLA - Gelora Bandung Lautan Api)
      await controller.selectMatch(controller.matches[3]);
      expect(controller.match.stadiumId, 'gbla');
      expect(controller.match.venueShortCode, 'GBLA');
      expect(controller.match.venueCity, 'Bandung');
      expect(controller.stands.first.gateLabel, 'Biru 1');
      expect(controller.stands.first.priceIdr, 650000);

      // Start & test Crowd Simulator + burst lock + clean stop release
      await controller.startCrowdSimulator();
      expect(controller.isCrowdSimulatorRunning, isTrue);
      expect(controller.simulatedEventsCount, greaterThanOrEqualTo(1));
      expect(controller.lastSimulatorActivity, isNotNull);

      final burstCount = await controller.triggerCrowdBurst(count: 4);
      expect(burstCount, 4);

      await controller.stopCrowdSimulator();
      expect(controller.isCrowdSimulatorRunning, isFalse);

      // Verify real-world architectural differentiation across GBK, JIS, and GBLA
      final gbkSpec = StadiumArchitectureSpec.forStadium('gbk');
      final jisSpec = StadiumArchitectureSpec.forStadium('jis');
      final gblaSpec = StadiumArchitectureSpec.forStadium('gbla');

      expect(gbkSpec.hasRunningTrack, isTrue);
      expect(gbkSpec.roofStyle, StadiumRoofStyle.temuGelangOval);
      expect(gbkSpec.frontProximityOffset, 0.0);

      expect(jisSpec.hasRunningTrack, isFalse);
      expect(jisSpec.threeTierBowl, isTrue);
      expect(jisSpec.betawiGigiBalangFacade, isTrue);
      expect(jisSpec.hasRetractableTrussRoof, isTrue);
      expect(jisSpec.frontProximityOffset, lessThan(0.0));

      expect(gblaSpec.hasRunningTrack, isTrue);
      expect(gblaSpec.trackDayColor, const Color(0xFF1D4ED8));
      expect(gblaSpec.saddleRoofEnds, isTrue);
      expect(gblaSpec.precinctGreeneryScale, greaterThan(1.0));

      // Verify JIS seats sit physically closer to the pitch than track stadiums (GBK)
      await controller.selectMatch(controller.matches[2]); // JIS
      final jisSeat = controller.currentStandSeats.first;
      final jisEye = StadiumTribuneMetrics.eyePositionForSeat(
        jisSeat,
        StandSide.west,
        stadiumId: 'jis',
      );
      await controller.selectMatch(controller.matches[0]); // GBK
      final gbkSeat = controller.currentStandSeats.first;
      final gbkEye = StadiumTribuneMetrics.eyePositionForSeat(
        gbkSeat,
        StandSide.west,
        stadiumId: 'gbk',
      );
      expect(jisEye.x.abs(), lessThan(gbkEye.x.abs()));

      controller.dispose();
    },
  );

  testWidgets(
    'Opsi 6 UI on phone viewport: Multi-Stadion GBLA, Crowd Simulator & Printable Pass',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const StadiumSeat3DApp(enablePersistence: false, autoConnect: false),
      );
      await tester.pump(const Duration(milliseconds: 250));

      final skipBtn = find.byKey(const ValueKey('intro_skip_button'));
      if (skipBtn.evaluate().isNotEmpty) {
        await tester.tap(skipBtn);
        await tester.pumpAndSettle();
      }

      // Verify default opening stadium is GBK and Stadium Dropdown follows Pagi -> Malam colors
      expect(find.text('GBK • Jakarta Selatan'), findsOneWidget);
      expect(find.text('GBK • 2 Laga'), findsOneWidget);

      BoxDecoration stadiumPillDecoration() {
        final btn = find.byKey(const ValueKey('stadium_dropdown_button'));
        final anim = tester.widget<AnimatedContainer>(
          find.descendant(of: btn, matching: find.byType(AnimatedContainer)),
        );
        return anim.decoration! as BoxDecoration;
      }

      PopupMenuButton<String> stadiumPopupBtn() =>
          tester.widget<PopupMenuButton<String>>(
            find.byKey(const ValueKey('stadium_dropdown_button')),
          );

      expect(
        stadiumPillDecoration().color!.computeLuminance(),
        greaterThan(0.7),
      );
      expect(stadiumPopupBtn().color!.computeLuminance(), greaterThan(0.7));

      // Open Stadium Dropdown in Pagi mode
      await tester.tap(find.byKey(const ValueKey('stadium_dropdown_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('stadium_dropdown_item_jis')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('stadium_dropdown_item_gbk')));
      await tester.pumpAndSettle();

      // Switch to Malam (night) mode and verify Stadium Dropdown pill & popup menu adapt to dark
      await tester.tap(find.byKey(const ValueKey('home_daylight_toggle')));
      await tester.pumpAndSettle();
      expect(stadiumPillDecoration().color!.computeLuminance(), lessThan(0.15));
      expect(stadiumPopupBtn().color!.computeLuminance(), lessThan(0.15));

      // Switch back to Pagi (daylight), preview JIS via dropdown, then select GBLA
      await tester.tap(find.byKey(const ValueKey('home_daylight_toggle')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('stadium_dropdown_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('stadium_dropdown_item_jis')));
      await tester.pumpAndSettle();
      expect(find.text('JIS • Jakarta Utara'), findsOneWidget);
      expect(find.text('JIS • 1 Laga'), findsOneWidget);

      // Select GBLA venue from Stadium Dropdown and enter seat booking stage
      await tester.tap(find.byKey(const ValueKey('stadium_dropdown_button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('stadium_dropdown_item_gbla')),
      );
      await tester.pumpAndSettle();

      expect(find.text('GBLA • Bandung'), findsOneWidget);
      expect(find.text('GBLA • 1 Laga'), findsOneWidget);
      expect(find.text('Bali United'), findsOneWidget);

      final chooseGblaBtn = find.byKey(const ValueKey('choose_seats_button'));
      await tester.ensureVisible(chooseGblaBtn);
      await tester.tap(chooseGblaBtn);
      await tester.pumpAndSettle();

      expect(find.text('Persib vs Bali United'), findsOneWidget);
      expect(find.text('VIP GBLA'), findsAtLeastNWidgets(1));

      // Verify Stage 1 Pagi <-> Malam theme toggle updates full scaffold palette
      expect(
        AppTheme.of(
          tester.element(find.text('Persib vs Bali United')),
        ).background.computeLuminance(),
        greaterThan(0.7),
      );
      final bookingDayToggle = find.byKey(
        const ValueKey('booking_daylight_toggle'),
      );
      await tester.tap(bookingDayToggle);
      await tester.pumpAndSettle();
      expect(
        AppTheme.of(
          tester.element(find.text('Persib vs Bali United')),
        ).background.computeLuminance(),
        lessThan(0.15),
      );

      // Return to Pagi before triggering Crowd Simulator in Stage 1
      await tester.tap(bookingDayToggle);
      await tester.pumpAndSettle();
      expect(
        AppTheme.of(
          tester.element(find.text('Persib vs Bali United')),
        ).background.computeLuminance(),
        greaterThan(0.7),
      );

      // Trigger +4 crowd burst in Stage 1
      final burstBtn = find.byKey(const ValueKey('crowd_simulator_burst'));
      await tester.ensureVisible(burstBtn);
      await tester.pumpAndSettle();
      await tester.tap(burstBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('Simulasi 4 kursi dikunci'), findsOneWidget);

      // Let SnackBar dismiss so it does not obscure Stage 2 bottom controls
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      // Drill down into Stage 2 (GBLA seats) & verify Kursi 3D adapts Pagi <-> Malam
      final enterSeatsBtn = find.text('Pilih Nomor Kursi di VIP GBLA');
      await tester.ensureVisible(enterSeatsBtn);
      await tester.pumpAndSettle();
      await tester.tap(enterSeatsBtn);
      await tester.pumpAndSettle();

      expect(
        AppTheme.of(
          tester.element(find.text('3D Tier')),
        ).surface.computeLuminance(),
        greaterThan(0.7),
      );
      await tester.tap(bookingDayToggle);
      await tester.pumpAndSettle();
      expect(
        AppTheme.of(
          tester.element(find.text('3D Tier')),
        ).surface.computeLuminance(),
        lessThan(0.15),
      );
      await tester.tap(bookingDayToggle);
      await tester.pumpAndSettle();
      expect(
        AppTheme.of(
          tester.element(find.text('3D Tier')),
        ).surface.computeLuminance(),
        greaterThan(0.7),
      );

      final simToggleBtn = find.byKey(const ValueKey('crowd_simulator_toggle'));
      await tester.ensureVisible(simToggleBtn);
      await tester.pumpAndSettle();
      await tester.tap(simToggleBtn);
      await tester.pump();
      expect(find.textContaining('LIVE •'), findsOneWidget);

      // Stop live simulator cleanly before checkout
      await tester.tap(simToggleBtn);
      await tester.pumpAndSettle();

      // Pick accessible seat & complete checkout for Printable Pass check
      final accessiblePreset = find.byKey(
        const ValueKey('smart_preset_accessible'),
      );
      await tester.ensureVisible(accessiblePreset);
      await tester.pumpAndSettle();
      await tester.tap(accessiblePreset);
      await tester.pumpAndSettle();

      final selectRecBtn = find.byKey(
        const ValueKey('select_recommended_seat_button'),
      );
      await tester.ensureVisible(selectRecBtn);
      await tester.pumpAndSettle();
      await tester.tap(selectRecBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pesan Tiket'));
      await tester.pumpAndSettle();

      final autofillBtn = find.byKey(const ValueKey('autofill_buyer_button'));
      await tester.ensureVisible(autofillBtn);
      await tester.tap(autofillBtn);
      await tester.pumpAndSettle();

      final confirmPayBtn = find.byKey(
        const ValueKey('confirm_payment_button'),
      );
      await tester.ensureVisible(confirmPayBtn);
      await tester.tap(confirmPayBtn);
      await tester.pumpAndSettle();

      final simConfirmBtn = find.byKey(
        const ValueKey('simulate_confirm_payment_button'),
      );
      await tester.ensureVisible(simConfirmBtn);
      await tester.tap(simConfirmBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('Bandung • Kickoff'), findsOneWidget);

      final printPassBtn = find.byKey(
        const ValueKey('open_printable_pass_button'),
      );
      await tester.ensureVisible(printPassBtn);
      await tester.pumpAndSettle();
      await tester.tap(printPassBtn);
      await tester.pumpAndSettle();

      expect(find.text('Boarding Pass Siap Cetak'), findsOneWidget);
      expect(find.text('Gate Biru 1 • GBLA-V1'), findsOneWidget);
      expect(find.text('STATUS: LUNAS'), findsOneWidget);

      final copyPrintBtn = find.byKey(
        const ValueKey('copy_printable_pass_button'),
      );
      await tester.ensureVisible(copyPrintBtn);
      await tester.pumpAndSettle();
      await tester.tap(copyPrintBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('Format cetak GBLA-'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('close_printable_pass_button')),
      );
      await tester.pumpAndSettle();

      // Switch to Malam mode and verify "Tiket Saya" modal follows Dark Mode
      await tester.ensureVisible(bookingDayToggle);
      await tester.tap(bookingDayToggle);
      await tester.pumpAndSettle();

      final ticketsDarkBtn = find.byKey(
        const ValueKey('booking_my_tickets_button'),
      );
      await tester.ensureVisible(ticketsDarkBtn);
      await tester.tap(ticketsDarkBtn);
      await tester.pumpAndSettle();

      expect(find.text('Tiket Saya'), findsOneWidget);
      expect(
        AppTheme.of(
          tester.element(find.text('Tiket Saya')),
        ).surface.computeLuminance(),
        lessThan(0.15),
      );
    },
  );

  test(
    'StadiumPovCanvas projective homography pins videotron 1-to-1 with 360 rotation and zoom',
    () {
      const camPos = SeatPosition3D(x: -38.0, y: 6.0, z: 25.0);
      const yaw = math.pi * 0.85; // Looking Northeast toward North videotron
      const pitch = 0.16;
      const halfW = 180.0;
      const halfH = 400.0;
      const panelW = 560.0;
      const panelH = 100.0;

      Offset projectWorld(double x, double y, double z, double focal) {
        final dx = x - camPos.x;
        final dy = y - camPos.y;
        final dz = z - camPos.z;
        final x1 = -dx * math.cos(yaw) + dz * math.sin(yaw);
        final z1 = dx * math.sin(yaw) + dz * math.cos(yaw);
        final y2 = dy * math.cos(pitch) - z1 * math.sin(pitch);
        final z2 = dy * math.sin(pitch) + z1 * math.cos(pitch);
        final invZ = focal / z2;
        return Offset(halfW + x1 * invZ, halfH - y2 * invZ);
      }

      Offset applyM(List<double> m, double u, double v) {
        final w = m[3] * u + m[7] * v + m[15];
        final x = (m[0] * u + m[4] * v + m[12]) / w;
        final y = (m[1] * u + m[5] * v + m[13]) / w;
        return Offset(x, y);
      }

      final wideFocal = halfH / math.tan(36.0 * math.pi / 180.0);
      final zoomedFocal = halfH / math.tan(16.0 * math.pi / 180.0);

      for (final focal in [wideFocal, zoomedFocal]) {
        final m = StadiumPovCanvas.computePlaneProjectiveMatrix(
          camPos: camPos,
          yaw: yaw,
          pitch: pitch,
          focal: focal,
          halfW: halfW,
          halfH: halfH,
          originX: -15.4,
          originY: 25.55,
          originZ: -76.0,
          uVecX: 30.8,
          uVecY: 0.0,
          uVecZ: 0.0,
          vVecX: 0.0,
          vVecY: -5.5,
          vVecZ: 0.0,
          panelW: panelW,
          panelH: panelH,
        );
        expect(m, isNotNull);

        // Top-Left, Top-Right, Bottom-Right, Bottom-Left corners match exact 3D world projection
        final tlExpected = projectWorld(-15.4, 25.55, -76.0, focal);
        final trExpected = projectWorld(15.4, 25.55, -76.0, focal);
        final brExpected = projectWorld(15.4, 20.05, -76.0, focal);
        final blExpected = projectWorld(-15.4, 20.05, -76.0, focal);

        final tlActual = applyM(m!, 0, 0);
        final trActual = applyM(m, panelW, 0);
        final brActual = applyM(m, panelW, panelH);
        final blActual = applyM(m, 0, panelH);

        expect((tlActual - tlExpected).distance, lessThan(1e-6));
        expect((trActual - trExpected).distance, lessThan(1e-6));
        expect((brActual - brExpected).distance, lessThan(1e-6));
        expect((blActual - blExpected).distance, lessThan(1e-6));
        // Left-to-right text orientation stays un-mirrored
        expect(trActual.dx, greaterThan(tlActual.dx));
      }

      // Zoomed FOV widens projected videotron screen width & height proportionally
      final wideM = StadiumPovCanvas.computePlaneProjectiveMatrix(
        camPos: camPos,
        yaw: yaw,
        pitch: pitch,
        focal: wideFocal,
        halfW: halfW,
        halfH: halfH,
        originX: -15.4,
        originY: 25.55,
        originZ: -76.0,
        uVecX: 30.8,
        uVecY: 0.0,
        uVecZ: 0.0,
        vVecX: 0.0,
        vVecY: -5.5,
        vVecZ: 0.0,
        panelW: panelW,
        panelH: panelH,
      )!;
      final zoomM = StadiumPovCanvas.computePlaneProjectiveMatrix(
        camPos: camPos,
        yaw: yaw,
        pitch: pitch,
        focal: zoomedFocal,
        halfW: halfW,
        halfH: halfH,
        originX: -15.4,
        originY: 25.55,
        originZ: -76.0,
        uVecX: 30.8,
        uVecY: 0.0,
        uVecZ: 0.0,
        vVecX: 0.0,
        vVecY: -5.5,
        vVecZ: 0.0,
        panelW: panelW,
        panelH: panelH,
      )!;
      final wideWidth =
          (applyM(wideM, panelW, 0) - applyM(wideM, 0, 0)).distance;
      final zoomWidth =
          (applyM(zoomM, panelW, 0) - applyM(zoomM, 0, 0)).distance;
      expect(zoomWidth, greaterThan(wideWidth * 1.8));

      // Verify South videotron (+Z, looking South) remains un-mirrored (left-to-right +dx)
      final southM = StadiumPovCanvas.computePlaneProjectiveMatrix(
        camPos: const SeatPosition3D(x: 0.0, y: 6.0, z: -20.0),
        yaw: 0.15,
        pitch: 0.12,
        focal: wideFocal,
        halfW: halfW,
        halfH: halfH,
        originX: 15.4,
        originY: 25.55,
        originZ: 76.0,
        uVecX: -30.8,
        uVecY: 0.0,
        uVecZ: 0.0,
        vVecX: 0.0,
        vVecY: -5.5,
        vVecZ: 0.0,
        panelW: panelW,
        panelH: panelH,
      );
      expect(southM, isNotNull);
      expect(
        applyM(southM!, panelW, 0).dx,
        greaterThan(applyM(southM, 0, 0).dx),
      );
    },
  );
}
