import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/stadium_models.dart';
import 'qr_matrix_widget.dart';

/// High-contrast printable Matchday Boarding Pass view for E-Ticket printout,
/// screenshot archiving, or gate inspection.
class PrintablePassSheet extends StatelessWidget {
  final OrderTicketEntity order;
  final StadiumStand Function(String standId) standLookup;
  final String Function(int amount) formatIdr;
  final VoidCallback onCopied;
  final VoidCallback onClose;

  const PrintablePassSheet({
    super.key,
    required this.order,
    required this.standLookup,
    required this.formatIdr,
    required this.onCopied,
    required this.onClose,
  });

  String _buildPrintableText(StadiumStand firstStand) {
    final buf = StringBuffer()
      ..writeln('========================================')
      ..writeln('  BOARDING PASS STADION (${order.match.venueShortCode})')
      ..writeln('========================================')
      ..writeln('Kode Booking : ${order.bookingCode}')
      ..writeln(
        'Pertandingan : ${order.match.homeTeam} vs ${order.match.awayTeam}',
      )
      ..writeln('Kompetisi    : ${order.match.competition}')
      ..writeln(
        'Stadion      : ${order.match.stadiumName} (${order.match.venueCity})',
      )
      ..writeln(
        'Kickoff      : ${order.match.kickoffLabel} (${order.match.countdownLabel})',
      )
      ..writeln(
        'Pemegang     : ${order.customerName} (${order.customerIdentityNumber})',
      )
      ..writeln(
        'Gate/Sektor  : Gate ${firstStand.gateLabel} • ${firstStand.sectorCode}',
      )
      ..writeln(
        'Kursi        : ${order.seats.map((s) => '${standLookup(s.standId).shortCode} ${s.displayCode}').join(', ')}',
      );
    if (order.hasAccessibleSeat) {
      buf.writeln('Aksesibilitas: Prioritas Difabel & Jalur Landai Baris A');
    }
    if (order.addOns.isNotEmpty) {
      buf.writeln(
        'Add-On       : ${order.addOns.map((a) => '${a.quantity}x ${a.name}').join(', ')}',
      );
      if (order.pickupBoothLabel != null) {
        buf.writeln('Ambil Booth  : ${order.pickupBoothLabel}');
      }
    }
    buf
      ..writeln(
        'Total Bayar  : ${formatIdr(order.totalPriceIdr)} (${order.paymentStatus.label})',
      )
      ..writeln('QR Payload   : ${order.qrPayload}')
      ..writeln('========================================');
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final firstStand = standLookup(order.seats.first.standId);
    final match = order.match;
    final qrValue = order.qrPayload.isNotEmpty
        ? order.qrPayload
        : order.bookingCode;
    final venueColor = match.venueAccentColor;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 20, 12, 14),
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
                Icon(Icons.print_rounded, color: venueColor, size: 19),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Boarding Pass Siap Cetak',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                IconButton(
                  style: IconButton.styleFrom(
                    minimumSize: const Size(30, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
            const SizedBox(height: 8),

            // High-Contrast Light Paper Pass Card
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(18),
                      ),
                      border: Border(
                        bottom: BorderSide(color: venueColor, width: 3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: venueColor,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                match.venueShortCode,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.black,
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                '${match.stadiumName} • ${match.venueCity}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        Text(
                          '${match.homeTeam} vs ${match.awayTeam}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${match.competition} • ${match.kickoffLabel}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFFCBD5E1),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                match.countdownLabel,
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF6EE7B7),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _PaperMetric(
                                label: 'KODE BOOKING',
                                value: order.bookingCode,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _PaperMetric(
                                label: 'GERBANG & SEKTOR',
                                value:
                                    'Gate ${firstStand.gateLabel} • ${firstStand.sectorCode}',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        Row(
                          children: [
                            Expanded(
                              child: _PaperMetric(
                                label: 'PEMEGANG TIKET',
                                value: order.customerName,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _PaperMetric(
                                label: 'NO. IDENTITAS',
                                value: order.customerIdentityNumber,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: order.seats.map((s) {
                            final st = standLookup(s.standId);
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFCBD5E1),
                                ),
                              ),
                              child: Text(
                                '${st.shortCode} • ${s.displayCode}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        if (order.hasAccessibleSeat) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFECFEFF),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0xFF06B6D4),
                              ),
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.accessible_rounded,
                                  size: 14,
                                  color: Color(0xFF0E7490),
                                ),
                                SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    'Prioritas Difabel • Jalur Landai Baris A',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0E7490),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (order.addOns.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'KUPON ADD-ON MATCHDAY',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF0284C7),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                ...order.addOns.map(
                                  (a) => Text(
                                    '• ${a.quantity}x ${a.name}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                ),
                                if (order.pickupBoothLabel != null)
                                  Text(
                                    'Lokasi: ${order.pickupBoothLabel}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        const Divider(height: 1, color: Color(0xFFCBD5E1)),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            QrMatrixView(data: qrValue, size: 86),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'STATUS: ${order.isCheckedIn ? 'CHECKED-IN' : order.paymentStatus.label}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF059669),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Total: ${formatIdr(order.totalPriceIdr)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    qrValue,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      fontFamily: 'monospace',
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('copy_printable_pass_button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.accent,
                      side: BorderSide(
                        color: AppTheme.accent.withValues(alpha: 0.5),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: _buildPrintableText(firstStand)),
                      );
                      onCopied();
                    },
                    icon: const Icon(Icons.copy_all_rounded, size: 15),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Salin Format Cetak',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('close_printable_pass_button'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: onClose,
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Tutup Pass',
                        style: TextStyle(
                          fontSize: 12.5,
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
  }
}

class _PaperMetric extends StatelessWidget {
  final String label;
  final String value;

  const _PaperMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 8.5,
            fontWeight: FontWeight.w800,
            color: Color(0xFF64748B),
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: Color(0xFF0F172A),
          ),
        ),
      ],
    );
  }
}
