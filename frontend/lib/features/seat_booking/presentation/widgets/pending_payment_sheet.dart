import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/stadium_models.dart';
import 'qr_matrix_widget.dart';

/// Simulated payment gateway modal displaying PENDING_PAYMENT status,
/// countdown timer, payment code/QRIS preview, and Confirm/Cancel actions.
class PendingPaymentSheet extends StatefulWidget {
  final OrderTicketEntity order;
  final String Function(int amount) formatIdr;
  final StadiumStand Function(String standId) standLookup;
  final Future<OrderTicketEntity?> Function(String bookingCode)
  onConfirmPayment;
  final Future<OrderTicketEntity?> Function(String bookingCode) onCancelOrder;
  final VoidCallback onPayLater;

  const PendingPaymentSheet({
    super.key,
    required this.order,
    required this.formatIdr,
    required this.standLookup,
    required this.onConfirmPayment,
    required this.onCancelOrder,
    required this.onPayLater,
  });

  @override
  State<PendingPaymentSheet> createState() => _PendingPaymentSheetState();
}

class _PendingPaymentSheetState extends State<PendingPaymentSheet> {
  Timer? _countdownTimer;
  late int _remainingSeconds;
  bool _processing = false;

  @override
  void initState() {
    super.initState();
    _remainingSeconds = _computeRemainingSeconds();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final next = _computeRemainingSeconds();
      if (next != _remainingSeconds) {
        setState(() => _remainingSeconds = next);
      }
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  int _computeRemainingSeconds() {
    final deadline = widget.order.paymentDeadlineAtMs;
    if (deadline == null) return 300;
    final diff = ((deadline - DateTime.now().millisecondsSinceEpoch) / 1000)
        .ceil();
    return math.max(0, diff);
  }

  String _formatCountdown(int secs) {
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _vaNumber() {
    final digits = widget.order.paymentReference.replaceAll(
      RegExp(r'[^0-9]'),
      '',
    );
    final padded = digits.padRight(10, '7');
    return '8808 ${padded.substring(0, 4)} ${padded.substring(4, 10)}';
  }

  Future<void> _confirmNow() async {
    if (_processing) return;
    setState(() => _processing = true);
    final confirmed = await widget.onConfirmPayment(widget.order.bookingCode);
    if (!mounted) return;
    if (confirmed == null) {
      setState(() => _processing = false);
      return;
    }
    Navigator.of(context).pop(confirmed);
  }

  Future<void> _cancelOrder() async {
    if (_processing) return;
    setState(() => _processing = true);
    await widget.onCancelOrder(widget.order.bookingCode);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final firstStand = widget.standLookup(order.seats.first.standId);
    final expired = _remainingSeconds <= 0;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 24, 12, 16),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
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
                const Icon(
                  Icons.hourglass_top_rounded,
                  color: AppTheme.vipGold,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Menunggu Pembayaran',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        'Selesaikan pembayaran agar E-Ticket QR terbit.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: (expired ? AppTheme.danger : AppTheme.vipGold)
                        .withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: (expired ? AppTheme.danger : AppTheme.vipGold)
                          .withValues(alpha: 0.6),
                    ),
                  ),
                  child: Text(
                    expired ? 'HABIS' : _formatCountdown(_remainingSeconds),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: expired ? AppTheme.danger : AppTheme.vipGold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Order & Bill Summary Card
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppTheme.vipGold.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Order ${order.bookingCode} • ${firstStand.shortCode}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.vipGold.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'MENUNGGU BAYAR',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            color: AppTheme.vipGold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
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
                    'Total Tagihan: ${widget.formatIdr(order.totalPriceIdr)}',
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Simulated Payment Channel Box
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              ),
              child: switch (order.paymentMethod) {
                PaymentMethod.qris => Column(
                  children: [
                    const Text(
                      'QRIS Pembayaran Simulasi',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 10),
                    QrMatrixView(
                      data:
                          'QRIS:${order.paymentReference}:${order.totalPriceIdr}',
                      size: 112,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Ref: ${order.paymentReference}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                PaymentMethod.virtualAccount => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Nomor Virtual Account (Simulasi)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _vaNumber(),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              fontFamily: 'monospace',
                              color: AppTheme.accent,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: _vaNumber()),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Nomor VA disalin'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            }
                          },
                          icon: const Icon(
                            Icons.copy_rounded,
                            size: 18,
                            color: AppTheme.accent,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'Ref: ${order.paymentReference} • Otomatis terverifikasi',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                PaymentMethod.ewallet => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Konfirmasi E-Wallet (Simulasi)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Notifikasi tagihan ${widget.formatIdr(order.totalPriceIdr)} dikirim ke ${order.customerPhoneOrEmail}.',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Kode Referensi: ${order.paymentReference}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: AppTheme.accent,
                      ),
                    ),
                  ],
                ),
              },
            ),
            const SizedBox(height: 14),

            SizedBox(
              height: 48,
              child: FilledButton.icon(
                key: const ValueKey('simulate_confirm_payment_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _processing || expired ? null : _confirmNow,
                icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _processing
                        ? 'Mengonfirmasi...'
                        : 'Simulasi Konfirmasi Bayar',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('cancel_pending_order_button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.danger,
                      side: BorderSide(
                        color: AppTheme.danger.withValues(alpha: 0.45),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _processing ? null : _cancelOrder,
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Batalkan',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('pay_later_button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.2),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _processing ? null : widget.onPayLater,
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Bayar Nanti',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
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
