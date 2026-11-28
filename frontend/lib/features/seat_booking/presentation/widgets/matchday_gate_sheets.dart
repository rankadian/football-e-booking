import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/stadium_models.dart';
import 'stadium_3d_overview.dart';

/// Interactive 3D Stadium Gate Wayfinder highlighting the entry gate, stand sector,
/// walking route, transit options, and nearby matchday facilities for an E-Ticket.
class GateWayfinderSheet extends StatefulWidget {
  final OrderTicketEntity order;
  final List<StadiumStand> stands;
  final StadiumStand targetStand;
  final VoidCallback onClose;

  const GateWayfinderSheet({
    super.key,
    required this.order,
    required this.stands,
    required this.targetStand,
    required this.onClose,
  });

  @override
  State<GateWayfinderSheet> createState() => _GateWayfinderSheetState();
}

class _GateWayfinderSheetState extends State<GateWayfinderSheet> {
  bool _daylight = true;

  @override
  Widget build(BuildContext context) {
    final stand = widget.targetStand;
    final guide = GateGuideInfo.forStand(
      stand,
      stadiumId: widget.order.match.stadiumId,
    );
    final seatList = widget.order.seats.map((s) => s.displayCode).join(', ');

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
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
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
                Icon(
                  Icons.directions_walk_rounded,
                  color: stand.accentColor,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Arah Gate ${stand.gateLabel} • ${stand.sectorCode}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        '${stand.name} • Kursi $seatList',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: _daylight ? 'Mode Malam' : 'Mode Siang',
                  style: IconButton.styleFrom(
                    minimumSize: const Size(32, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => setState(() => _daylight = !_daylight),
                  icon: Icon(
                    _daylight ? Icons.wb_sunny : Icons.nightlight_round,
                    size: 16,
                    color: _daylight ? AppTheme.vipGold : Colors.white,
                  ),
                ),
                IconButton(
                  style: IconButton.styleFrom(
                    minimumSize: const Size(32, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: widget.onClose,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Live 3D Wayfinder View automatically centered on ticket's stand/gate
            Stack(
              children: [
                Stadium3DOverview(
                  key: ValueKey('gate_3d_${stand.id}_$_daylight'),
                  height: 215,
                  borderRadius: 18,
                  stadiumId: widget.order.match.stadiumId,
                  stands: widget.stands,
                  selectedStand: stand,
                  onStandSelected: (_) {},
                  showCityMap: true,
                  initialDaylightMap: _daylight,
                  roofOpacity: 0.40,
                  ledRingIntensity: _daylight ? 0.0 : 0.85,
                  showPins: true,
                  showControls: true,
                ),
                Positioned(
                  left: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: stand.accentColor.withValues(alpha: 0.75),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.location_on_rounded,
                          size: 13,
                          color: stand.accentColor,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'GATE ${stand.gateLabel} DISOROT',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (widget.order.hasAccessibleSeat) ...[
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: const Color(0xFF083344),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFF67E8F9).withValues(alpha: 0.65),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.accessible_rounded,
                      color: Color(0xFF67E8F9),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Prioritas Difabel & Kursi Roda',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFA5F3FC),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Prioritas Difabel: Tersedia jalur landai & lift menuju ${stand.shortCode} (Gate ${stand.gateLabel}) langsung ke Baris A.',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],

            // Access Route & Facilities Details
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: stand.accentColor.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    guide.gateTitle,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _WayfinderInfoRow(
                    icon: Icons.signpost_outlined,
                    color: AppTheme.accent,
                    text: guide.accessRoute,
                  ),
                  const SizedBox(height: 5),
                  _WayfinderInfoRow(
                    icon: Icons.directions_subway_outlined,
                    color: AppTheme.primary,
                    text: guide.transitHint,
                  ),
                  const SizedBox(height: 5),
                  _WayfinderInfoRow(
                    icon: Icons.schedule_rounded,
                    color: AppTheme.vipGold,
                    text:
                        '${guide.walkingEstimate} • Gerbang buka 3 jam sebelum ${widget.order.match.kickoffLabel}',
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: guide.facilities.map((fac) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12),
                          ),
                        ),
                        child: Text(
                          fac,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: stand.accentColor,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: widget.onClose,
                child: const Text(
                  'Tutup Panduan Gate',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WayfinderInfoRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _WayfinderInfoRow({
    required this.icon,
    required this.color,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppTheme.textSecondary,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

/// Gate Steward QR Scanner Simulator verifying ISO QR payloads / booking codes,
/// marking tickets CHECKED-IN and rejecting duplicate scans.
class GateScannerSheet extends StatefulWidget {
  final List<OrderTicketEntity> orders;
  final StadiumStand Function(String standId) standLookup;
  final Future<GateVerificationResult> Function(String codeOrPayload)
  onVerifyQr;
  final String? initialCode;
  final VoidCallback onClose;

  const GateScannerSheet({
    super.key,
    required this.orders,
    required this.standLookup,
    required this.onVerifyQr,
    this.initialCode,
    required this.onClose,
  });

  @override
  State<GateScannerSheet> createState() => _GateScannerSheetState();
}

class _GateScannerSheetState extends State<GateScannerSheet> {
  late final TextEditingController _codeCtrl;
  bool _verifying = false;
  GateVerificationResult? _result;

  @override
  void initState() {
    super.initState();
    _codeCtrl = TextEditingController(
      text:
          widget.initialCode ??
          (widget.orders.isNotEmpty ? widget.orders.first.qrPayload : ''),
    );
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _verify([String? overrideCode]) async {
    if (_verifying) return;
    final target = (overrideCode ?? _codeCtrl.text).trim();
    if (overrideCode != null) {
      _codeCtrl.text = overrideCode;
    }
    setState(() => _verifying = true);
    final res = await widget.onVerifyQr(target);
    if (!mounted) return;
    setState(() {
      _verifying = false;
      _result = res;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final res = _result;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 24, 12, 14),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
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
                    Icons.qr_code_scanner_rounded,
                    color: AppTheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Simulasi Petugas Gate QR',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          'Validasi QR / Kode Booking untuk check-in & anti duplikasi.',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    style: IconButton.styleFrom(
                      minimumSize: const Size(32, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: widget.onClose,
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              TextField(
                key: const ValueKey('gate_qr_input'),
                controller: _codeCtrl,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontFamily: 'monospace',
                ),
                decoration: InputDecoration(
                  labelText: 'Payload QR / Kode Booking',
                  hintText: 'TICKET:GBK-1234:... atau GBK-1234',
                  labelStyle: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                  ),
                  hintStyle: TextStyle(
                    color: AppTheme.textSecondary.withValues(alpha: 0.55),
                    fontSize: 11.5,
                  ),
                  prefixIcon: const Icon(
                    Icons.qr_code_2_rounded,
                    size: 18,
                    color: AppTheme.accent,
                  ),
                  filled: true,
                  fillColor: AppTheme.background,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppTheme.primary),
                  ),
                ),
              ),
              if (widget.orders.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: widget.orders.map((order) {
                    return InkWell(
                      key: ValueKey('scan_quick_chip_${order.bookingCode}'),
                      onTap: () => _verify(
                        order.qrPayload.isNotEmpty
                            ? order.qrPayload
                            : order.bookingCode,
                      ),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.background,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: order.isCheckedIn
                                ? AppTheme.vipGold.withValues(alpha: 0.65)
                                : AppTheme.accent.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Text(
                          '${order.bookingCode} (${order.isCheckedIn ? 'Checked-In' : 'Siap Scan'})',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: order.isCheckedIn
                                ? AppTheme.vipGold
                                : AppTheme.accent,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 12),

              SizedBox(
                height: 46,
                child: FilledButton.icon(
                  key: const ValueKey('verify_qr_button'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _verifying ? null : () => _verify(),
                  icon: const Icon(Icons.verified_user_outlined, size: 18),
                  label: Text(
                    _verifying ? 'Memverifikasi...' : 'Verifikasi & Check-In',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),

              if (res != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: (res.valid ? AppTheme.primary : AppTheme.danger)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: res.valid ? AppTheme.primary : AppTheme.danger,
                      width: 1.4,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            res.valid
                                ? Icons.check_circle_rounded
                                : (res.alreadyUsed
                                      ? Icons.block_rounded
                                      : Icons.error_outline_rounded),
                            color: res.valid
                                ? AppTheme.primary
                                : AppTheme.danger,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              res.valid
                                  ? 'VALID • CHECK-IN BERHASIL'
                                  : (res.alreadyUsed
                                        ? 'DITOLAK • TIKET SUDAH TERPAKAI'
                                        : 'TIKET TIDAK VALID'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: res.valid
                                    ? AppTheme.primary
                                    : AppTheme.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        res.message,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (res.order != null) ...[
                        const SizedBox(height: 8),
                        const Divider(height: 1, color: Colors.white12),
                        const SizedBox(height: 8),
                        Text(
                          '${res.order!.bookingCode} • ${res.order!.customerName}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Gate ${widget.standLookup(res.order!.seats.first.standId).gateLabel} • Kursi: ${res.order!.seats.map((s) => s.displayCode).join(', ')}',
                          style: const TextStyle(
                            fontSize: 11,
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
      ),
    );
  }
}
