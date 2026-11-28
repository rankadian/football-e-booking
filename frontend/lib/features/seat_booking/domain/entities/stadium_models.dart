import 'dart:math' as math;
import 'package:flutter/material.dart';

enum StandSide { west, east, north, south }

enum SeatStatus { available, selected, reserved, sold }

enum SeatCategory { vip, cat1, cat2, ultras }

enum PaymentMethod {
  qris('qris', 'QRIS', 'Scan via bank & e-wallet mana saja'),
  virtualAccount(
    'virtual_account',
    'Virtual Account',
    'BCA, Mandiri, BRI, BNI',
  ),
  ewallet('ewallet', 'E-Wallet', 'GoPay, OVO, DANA, ShopeePay');

  final String apiValue;
  final String label;
  final String subtitle;

  const PaymentMethod(this.apiValue, this.label, this.subtitle);

  static PaymentMethod fromApi(String? raw) {
    return PaymentMethod.values.firstWhere(
      (e) => e.apiValue == raw,
      orElse: () => PaymentMethod.qris,
    );
  }
}

class SeatPosition3D {
  /// World coordinates in meters relative to pitch center (0, 0, 0).
  /// X: across pitch width (-34 to +34 is pitch; stands are further out).
  /// Y: height above pitch level in meters.
  /// Z: along pitch length (-52.5 to +52.5 is pitch; goals are at Z = +/- 52.5).
  final double x;
  final double y;
  final double z;

  const SeatPosition3D({required this.x, required this.y, required this.z});

  factory SeatPosition3D.fromJson(Map<String, dynamic> json) {
    return SeatPosition3D(
      x: (json['x'] as num).toDouble(),
      y: (json['y'] as num).toDouble(),
      z: (json['z'] as num).toDouble(),
    );
  }
}

class MatchCountdownHelper {
  static String formatRemaining(int? kickoffAtMs, {DateTime? now}) {
    if (kickoffAtMs == null || kickoffAtMs <= 0) return 'Jadwal Resmi';
    final current = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final diffMs = kickoffAtMs - current;
    if (diffMs <= 0) return 'Matchday Live';
    final totalMins = (diffMs / 60000).ceil();
    final days = totalMins ~/ (24 * 60);
    final hours = (totalMins % (24 * 60)) ~/ 60;
    final mins = totalMins % 60;
    if (days >= 1) return 'H-$days • ${hours}j ${mins}m';
    if (hours >= 1) return '${hours}j ${mins}m lagi';
    return '${mins}m menuju kickoff';
  }
}

class MatchInfo {
  final String id;
  final String homeTeam;
  final String awayTeam;
  final String competition;
  final String stadiumId;
  final String stadiumName;
  final String venueShortCode;
  final String venueCity;
  final String venueAccentHex;
  final String kickoffLabel;
  final int? kickoffAtMs;
  final int? minPriceIdr;
  final int? availableSeatsTotal;

  const MatchInfo({
    required this.id,
    required this.homeTeam,
    required this.awayTeam,
    required this.competition,
    this.stadiumId = 'gbk',
    required this.stadiumName,
    this.venueShortCode = 'GBK',
    this.venueCity = 'Jakarta Selatan',
    this.venueAccentHex = '#10B981',
    required this.kickoffLabel,
    this.kickoffAtMs,
    this.minPriceIdr,
    this.availableSeatsTotal,
  });

  Color get venueAccentColor =>
      StadiumStand.parseHexColor(venueAccentHex, const Color(0xFF10B981));

  String get countdownLabel =>
      MatchCountdownHelper.formatRemaining(kickoffAtMs);

  Map<String, dynamic> toJson() => {
    'id': id,
    'homeTeam': homeTeam,
    'awayTeam': awayTeam,
    'competition': competition,
    'stadiumId': stadiumId,
    'stadiumName': stadiumName,
    'venueShortCode': venueShortCode,
    'venueCity': venueCity,
    'venueAccentHex': venueAccentHex,
    'kickoffLabel': kickoffLabel,
    if (kickoffAtMs != null) 'kickoffAtMs': kickoffAtMs,
    if (minPriceIdr != null) 'minPriceIdr': minPriceIdr,
    if (availableSeatsTotal != null) 'availableSeatsTotal': availableSeatsTotal,
  };

  factory MatchInfo.fromJson(Map<String, dynamic> json) {
    final name = json['stadiumName'] as String? ?? 'Stadion Utama GBK';
    final inferredId = name.toLowerCase().contains('jis')
        ? 'jis'
        : (name.toLowerCase().contains('bandung') ||
                  name.toLowerCase().contains('gbla')
              ? 'gbla'
              : 'gbk');
    return MatchInfo(
      id: json['id'] as String,
      homeTeam: json['homeTeam'] as String,
      awayTeam: json['awayTeam'] as String,
      competition: json['competition'] as String,
      stadiumId: json['stadiumId'] as String? ?? inferredId,
      stadiumName: name,
      venueShortCode:
          json['venueShortCode'] as String? ??
          (inferredId == 'jis'
              ? 'JIS'
              : (inferredId == 'gbla' ? 'GBLA' : 'GBK')),
      venueCity:
          json['venueCity'] as String? ??
          (inferredId == 'jis'
              ? 'Jakarta Utara'
              : (inferredId == 'gbla' ? 'Bandung' : 'Jakarta Selatan')),
      venueAccentHex: json['venueAccentHex'] as String? ?? '#10B981',
      kickoffLabel: json['kickoffLabel'] as String,
      kickoffAtMs: (json['kickoffAtMs'] as num?)?.toInt(),
      minPriceIdr: (json['minPriceIdr'] as num?)?.toInt(),
      availableSeatsTotal: (json['availableSeatsTotal'] as num?)?.toInt(),
    );
  }
}

class StadiumVenueInfo {
  final String id;
  final String shortCode;
  final String name;
  final String city;
  final String capacityLabel;
  final Color accentColor;
  final int minPriceIdr;

  const StadiumVenueInfo({
    required this.id,
    required this.shortCode,
    required this.name,
    required this.city,
    required this.capacityLabel,
    required this.accentColor,
    required this.minPriceIdr,
  });
}

class CrowdSimulatorStatus {
  final bool running;
  final String matchId;
  final int eventsEmitted;
  final int intervalMs;
  final int activeSimulatedLocks;

  const CrowdSimulatorStatus({
    required this.running,
    required this.matchId,
    required this.eventsEmitted,
    required this.intervalMs,
    required this.activeSimulatedLocks,
  });

  factory CrowdSimulatorStatus.fromJson(Map<String, dynamic> json) {
    return CrowdSimulatorStatus(
      running: json['running'] as bool? ?? false,
      matchId: json['matchId'] as String? ?? '',
      eventsEmitted: (json['eventsEmitted'] as num?)?.toInt() ?? 0,
      intervalMs: (json['intervalMs'] as num?)?.toInt() ?? 1800,
      activeSimulatedLocks:
          (json['activeSimulatedLocks'] as num?)?.toInt() ?? 0,
    );
  }
}

class StadiumStand {
  final String id;
  final String name;
  final String shortCode;
  final StandSide side;
  final SeatCategory category;
  final int priceIdr;
  final int rowsCount;
  final int seatsPerRow;
  final Color accentColor;
  final String description;
  final String gateLabel;
  final String sectorCode;
  final double viewRating;

  const StadiumStand({
    required this.id,
    required this.name,
    required this.shortCode,
    required this.side,
    required this.category,
    required this.priceIdr,
    required this.rowsCount,
    required this.seatsPerRow,
    required this.accentColor,
    required this.description,
    this.gateLabel = 'A',
    this.sectorCode = 'SEC-101',
    this.viewRating = 4.8,
  });

  factory StadiumStand.fromJson(Map<String, dynamic> json) {
    return StadiumStand(
      id: json['id'] as String,
      name: json['name'] as String,
      shortCode: json['shortCode'] as String,
      side: StandSide.values.firstWhere(
        (e) => e.name == json['side'],
        orElse: () => StandSide.west,
      ),
      category: SeatCategory.values.firstWhere(
        (e) => e.name == json['category'],
        orElse: () => SeatCategory.vip,
      ),
      priceIdr: (json['priceIdr'] as num).toInt(),
      rowsCount: (json['rowsCount'] as num).toInt(),
      seatsPerRow: (json['seatsPerRow'] as num).toInt(),
      accentColor: parseHexColor(
        json['accentColorHex'] as String?,
        const Color(0xFFF59E0B),
      ),
      description: json['description'] as String? ?? '',
      gateLabel: json['gateLabel'] as String? ?? 'A',
      sectorCode: json['sectorCode'] as String? ?? 'SEC-101',
      viewRating: (json['viewRating'] as num?)?.toDouble() ?? 4.8,
    );
  }

  static Color parseHexColor(String? hex, Color fallback) {
    if (hex == null || hex.isEmpty) return fallback;
    final clean = hex.replaceFirst('#', '').trim();
    if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      if (val != null) return Color(val);
    } else if (clean.length == 8) {
      final val = int.tryParse(clean, radix: 16);
      if (val != null) return Color(val);
    }
    return fallback;
  }
}

class SeatEntity {
  final String id;
  final String standId;
  final int rowIndex;
  final int colIndex;
  final String rowLabel;
  final int seatNumber;
  final int priceIdr;
  final SeatStatus status;
  final bool isAccessible;
  final SeatPosition3D position3D;

  const SeatEntity({
    required this.id,
    required this.standId,
    required this.rowIndex,
    required this.colIndex,
    required this.rowLabel,
    required this.seatNumber,
    required this.priceIdr,
    required this.status,
    this.isAccessible = false,
    required this.position3D,
  });

  String get displayCode => '$rowLabel-$seatNumber';

  String get tierLabel => rowIndex < 4 ? 'Lower Tier' : 'Upper Tier';

  SeatEntity copyWith({SeatStatus? status, bool? isAccessible}) {
    return SeatEntity(
      id: id,
      standId: standId,
      rowIndex: rowIndex,
      colIndex: colIndex,
      rowLabel: rowLabel,
      seatNumber: seatNumber,
      priceIdr: priceIdr,
      status: status ?? this.status,
      isAccessible: isAccessible ?? this.isAccessible,
      position3D: position3D,
    );
  }

  factory SeatEntity.fromJson(Map<String, dynamic> json) {
    return SeatEntity(
      id: json['id'] as String,
      standId: json['standId'] as String,
      rowIndex: (json['rowIndex'] as num).toInt(),
      colIndex: (json['colIndex'] as num).toInt(),
      rowLabel: json['rowLabel'] as String,
      seatNumber: (json['seatNumber'] as num).toInt(),
      priceIdr: (json['priceIdr'] as num).toInt(),
      status: SeatStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => SeatStatus.available,
      ),
      isAccessible: json['isAccessible'] as bool? ?? false,
      position3D: SeatPosition3D.fromJson(
        json['position3D'] as Map<String, dynamic>,
      ),
    );
  }
}

class MatchdayAddOnItem {
  final String id;
  final String name;
  final String description;
  final int priceIdr;

  const MatchdayAddOnItem({
    required this.id,
    required this.name,
    required this.description,
    required this.priceIdr,
  });
}

class OrderAddOnSelection {
  final String id;
  final String name;
  final int priceIdr;
  final int quantity;

  const OrderAddOnSelection({
    required this.id,
    required this.name,
    required this.priceIdr,
    required this.quantity,
  });

  int get lineTotalIdr => priceIdr * quantity;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'priceIdr': priceIdr,
    'quantity': quantity,
  };

  factory OrderAddOnSelection.fromJson(Map<String, dynamic> json) {
    return OrderAddOnSelection(
      id: json['id'] as String,
      name: json['name'] as String? ?? '',
      priceIdr: (json['priceIdr'] as num?)?.toInt() ?? 0,
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
    );
  }
}

class MatchdayAddOnCatalog {
  static const List<MatchdayAddOnItem> items = [
    MatchdayAddOnItem(
      id: 'mineral-snack',
      name: 'Paket Minum & Snack',
      description: '2 Air Mineral 600ml + Roti/Snack Ringan',
      priceIdr: 35000,
    ),
    MatchdayAddOnItem(
      id: 'raincoat-poncho',
      name: 'Jas Hujan Stadion GBK',
      description: 'Jas hujan poncho tipis tahan angin & hujan',
      priceIdr: 25000,
    ),
    MatchdayAddOnItem(
      id: 'garuda-scarf',
      name: 'Syal Resmi Suporter',
      description: 'Syal rajut edisi matchday tribun GBK',
      priceIdr: 120000,
    ),
    MatchdayAddOnItem(
      id: 'vip-jersey-pack',
      name: 'Voucher Jersey Matchday',
      description: 'Tukar jersey edisi spesial di booth Gate',
      priceIdr: 350000,
    ),
  ];

  static MatchdayAddOnItem? byId(String id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }
}

enum OrderPaymentStatus {
  pendingPayment('PENDING_PAYMENT', 'MENUNGGU BAYAR'),
  paid('PAID', 'LUNAS'),
  expired('EXPIRED', 'KADALUWARSA'),
  refunded('REFUNDED', 'REFUND');

  final String apiValue;
  final String label;

  const OrderPaymentStatus(this.apiValue, this.label);

  static OrderPaymentStatus fromApi(String? raw) {
    return OrderPaymentStatus.values.firstWhere(
      (e) => e.apiValue == raw,
      orElse: () => OrderPaymentStatus.paid,
    );
  }
}

class OrderTicketEntity {
  final String bookingCode;
  final MatchInfo match;
  final List<SeatEntity> seats;
  final int subtotalIdr;
  final int serviceFeeIdr;
  final List<OrderAddOnSelection> addOns;
  final int addOnsTotalIdr;
  final String? pickupBoothLabel;
  final int discountIdr;
  final String? promoCode;
  final int totalPriceIdr;
  final String customerName;
  final String customerIdentityNumber;
  final String customerPhoneOrEmail;
  final PaymentMethod paymentMethod;
  final String paymentReference;
  final OrderPaymentStatus paymentStatus;
  final int? paymentDeadlineAtMs;
  final bool isCheckedIn;
  final String? checkedInAt;
  final String? refundedAt;
  final String? transferredAt;
  final String qrPayload;
  final String createdAtIso;

  const OrderTicketEntity({
    required this.bookingCode,
    required this.match,
    required this.seats,
    this.subtotalIdr = 0,
    this.serviceFeeIdr = 0,
    this.addOns = const [],
    this.addOnsTotalIdr = 0,
    this.pickupBoothLabel,
    this.discountIdr = 0,
    this.promoCode,
    required this.totalPriceIdr,
    required this.customerName,
    this.customerIdentityNumber = '-',
    this.customerPhoneOrEmail = '-',
    this.paymentMethod = PaymentMethod.qris,
    this.paymentReference = '',
    this.paymentStatus = OrderPaymentStatus.paid,
    this.paymentDeadlineAtMs,
    this.isCheckedIn = false,
    this.checkedInAt,
    this.refundedAt,
    this.transferredAt,
    required this.qrPayload,
    this.createdAtIso = '',
  });

  bool get isPendingPayment =>
      paymentStatus == OrderPaymentStatus.pendingPayment;

  bool get isPaid => paymentStatus == OrderPaymentStatus.paid;

  bool get isRefunded => paymentStatus == OrderPaymentStatus.refunded;

  bool get hasAccessibleSeat => seats.any((s) => s.isAccessible);

  OrderTicketEntity copyWith({
    List<SeatEntity>? seats,
    String? customerName,
    String? customerIdentityNumber,
    String? customerPhoneOrEmail,
    OrderPaymentStatus? paymentStatus,
    int? paymentDeadlineAtMs,
    bool clearPaymentDeadline = false,
    bool? isCheckedIn,
    String? checkedInAt,
    String? refundedAt,
    String? transferredAt,
    String? qrPayload,
  }) {
    return OrderTicketEntity(
      bookingCode: bookingCode,
      match: match,
      seats: seats ?? this.seats,
      subtotalIdr: subtotalIdr,
      serviceFeeIdr: serviceFeeIdr,
      addOns: addOns,
      addOnsTotalIdr: addOnsTotalIdr,
      pickupBoothLabel: pickupBoothLabel,
      discountIdr: discountIdr,
      promoCode: promoCode,
      totalPriceIdr: totalPriceIdr,
      customerName: customerName ?? this.customerName,
      customerIdentityNumber:
          customerIdentityNumber ?? this.customerIdentityNumber,
      customerPhoneOrEmail: customerPhoneOrEmail ?? this.customerPhoneOrEmail,
      paymentMethod: paymentMethod,
      paymentReference: paymentReference,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paymentDeadlineAtMs: clearPaymentDeadline
          ? null
          : (paymentDeadlineAtMs ?? this.paymentDeadlineAtMs),
      isCheckedIn: isCheckedIn ?? this.isCheckedIn,
      checkedInAt: checkedInAt ?? this.checkedInAt,
      refundedAt: refundedAt ?? this.refundedAt,
      transferredAt: transferredAt ?? this.transferredAt,
      qrPayload: qrPayload ?? this.qrPayload,
      createdAtIso: createdAtIso,
    );
  }

  OrderTicketEntity copyWithCheckIn({bool? isCheckedIn, String? checkedInAt}) =>
      copyWith(isCheckedIn: isCheckedIn, checkedInAt: checkedInAt);

  OrderTicketEntity copyWithPayment({
    required OrderPaymentStatus paymentStatus,
    int? paymentDeadlineAtMs,
  }) => copyWith(
    paymentStatus: paymentStatus,
    paymentDeadlineAtMs: paymentDeadlineAtMs,
    clearPaymentDeadline: paymentDeadlineAtMs == null,
  );

  Map<String, dynamic> toJson() {
    return {
      'bookingCode': bookingCode,
      'match': match.toJson(),
      'seats': seats
          .map(
            (s) => {
              'id': s.id,
              'standId': s.standId,
              'rowIndex': s.rowIndex,
              'colIndex': s.colIndex,
              'rowLabel': s.rowLabel,
              'seatNumber': s.seatNumber,
              'priceIdr': s.priceIdr,
              'status': s.status.name,
              'isAccessible': s.isAccessible,
              'position3D': {
                'x': s.position3D.x,
                'y': s.position3D.y,
                'z': s.position3D.z,
              },
            },
          )
          .toList(),
      'subtotalIdr': subtotalIdr,
      'serviceFeeIdr': serviceFeeIdr,
      if (addOns.isNotEmpty) 'addOns': addOns.map((a) => a.toJson()).toList(),
      'addOnsTotalIdr': addOnsTotalIdr,
      if (pickupBoothLabel != null) 'pickupBoothLabel': pickupBoothLabel,
      'discountIdr': discountIdr,
      if (promoCode != null) 'promoCode': promoCode,
      'totalPriceIdr': totalPriceIdr,
      'customerName': customerName,
      'customerIdentityNumber': customerIdentityNumber,
      'customerPhoneOrEmail': customerPhoneOrEmail,
      'paymentMethod': paymentMethod.apiValue,
      'paymentReference': paymentReference,
      'paymentStatus': paymentStatus.apiValue,
      if (paymentDeadlineAtMs != null) 'paymentDeadlineAt': paymentDeadlineAtMs,
      'checkInStatus': isCheckedIn ? 'CHECKED_IN' : 'NOT_USED',
      if (checkedInAt != null) 'checkedInAt': checkedInAt,
      if (refundedAt != null) 'refundedAt': refundedAt,
      if (transferredAt != null) 'transferredAt': transferredAt,
      'qrPayload': qrPayload,
      'createdAt': createdAtIso,
    };
  }

  factory OrderTicketEntity.fromJson(Map<String, dynamic> json) {
    final rawSeats = json['seats'] as List<dynamic>? ?? const [];
    final rawAddOns = json['addOns'] as List<dynamic>? ?? const [];
    final total = (json['totalPriceIdr'] as num).toInt();
    final checkedAt = json['checkedInAt'] as String?;
    return OrderTicketEntity(
      bookingCode: json['bookingCode'] as String,
      match: MatchInfo.fromJson(json['match'] as Map<String, dynamic>),
      seats: rawSeats
          .map((e) => SeatEntity.fromJson(e as Map<String, dynamic>))
          .toList(),
      subtotalIdr: (json['subtotalIdr'] as num?)?.toInt() ?? total,
      serviceFeeIdr: (json['serviceFeeIdr'] as num?)?.toInt() ?? 0,
      addOns: rawAddOns
          .map((e) => OrderAddOnSelection.fromJson(e as Map<String, dynamic>))
          .toList(),
      addOnsTotalIdr: (json['addOnsTotalIdr'] as num?)?.toInt() ?? 0,
      pickupBoothLabel: json['pickupBoothLabel'] as String?,
      discountIdr: (json['discountIdr'] as num?)?.toInt() ?? 0,
      promoCode: json['promoCode'] as String?,
      totalPriceIdr: total,
      customerName: json['customerName'] as String? ?? 'Penonton GBK',
      customerIdentityNumber: json['customerIdentityNumber'] as String? ?? '-',
      customerPhoneOrEmail: json['customerPhoneOrEmail'] as String? ?? '-',
      paymentMethod: PaymentMethod.fromApi(json['paymentMethod'] as String?),
      paymentReference: json['paymentReference'] as String? ?? '',
      paymentStatus: OrderPaymentStatus.fromApi(
        json['paymentStatus'] as String?,
      ),
      paymentDeadlineAtMs: (json['paymentDeadlineAt'] as num?)?.toInt(),
      isCheckedIn:
          json['checkInStatus'] == 'CHECKED_IN' ||
          (checkedAt != null && checkedAt.isNotEmpty),
      checkedInAt: checkedAt,
      refundedAt: json['refundedAt'] as String?,
      transferredAt: json['transferredAt'] as String?,
      qrPayload: json['qrPayload'] as String? ?? '',
      createdAtIso: json['createdAt'] as String? ?? '',
    );
  }
}

class SavedBuyerProfile {
  final String name;
  final String identityNumber;
  final String phoneOrEmail;

  const SavedBuyerProfile({
    required this.name,
    required this.identityNumber,
    required this.phoneOrEmail,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'identityNumber': identityNumber,
    'phoneOrEmail': phoneOrEmail,
  };

  factory SavedBuyerProfile.fromJson(Map<String, dynamic> json) {
    return SavedBuyerProfile(
      name: json['name'] as String? ?? '',
      identityNumber: json['identityNumber'] as String? ?? '',
      phoneOrEmail: json['phoneOrEmail'] as String? ?? '',
    );
  }
}

class GateVerificationResult {
  final bool valid;
  final bool alreadyUsed;
  final String message;
  final OrderTicketEntity? order;

  const GateVerificationResult({
    required this.valid,
    required this.alreadyUsed,
    required this.message,
    this.order,
  });

  factory GateVerificationResult.fromJson(Map<String, dynamic> json) {
    return GateVerificationResult(
      valid: json['valid'] as bool? ?? false,
      alreadyUsed: json['alreadyUsed'] as bool? ?? false,
      message: json['message'] as String? ?? '',
      order: json['order'] is Map<String, dynamic>
          ? OrderTicketEntity.fromJson(json['order'] as Map<String, dynamic>)
          : null,
    );
  }
}

class GateGuideInfo {
  final String gateTitle;
  final String accessRoute;
  final String transitHint;
  final String walkingEstimate;
  final List<String> facilities;

  const GateGuideInfo({
    required this.gateTitle,
    required this.accessRoute,
    required this.transitHint,
    required this.walkingEstimate,
    required this.facilities,
  });

  static GateGuideInfo forStand(
    StadiumStand stand, {
    String stadiumId = 'gbk',
  }) {
    if (stadiumId == 'jis') {
      return switch (stand.side) {
        StandSide.west => GateGuideInfo(
          gateTitle: 'Gate ${stand.gateLabel} • Concourse VIP JIS',
          accessRoute:
              'Masuk dari Plaza Barat Jl. Danau Sunter → Skybridge Barat',
          transitHint: 'KRL Stasiun Ancol / Halte TransJakarta JIS',
          walkingEstimate: '4 menit via jalur ramp barat JIS',
          facilities: const [
            'Lift Difabel',
            'Skyview Lounge',
            'Mushola VIP',
            'F&B Booth',
          ],
        ),
        StandSide.east => GateGuideInfo(
          gateTitle: 'Gate ${stand.gateLabel} • Zona Timur Danau Cincin',
          accessRoute: 'Masuk dari Sisi Timur Papanggo → Tangga Sektor E',
          transitHint: 'Shuttle Parkir Timur / Halte TransJakarta Papanggo',
          walkingEstimate: '5 menit jalan kaki menuju Concourse Timur',
          facilities: const ['Merchandise JIS', 'Mushola', 'Toilet', 'Pos P3K'],
        ),
        StandSide.north => GateGuideInfo(
          gateTitle: 'Gate ${stand.gateLabel} • Gerbang Utara The Jak',
          accessRoute: 'Masuk lewat Boulevard Utara → Ramp Curva Nord',
          transitHint: 'Drop-off Utara / Area Parkir Motor Ancol',
          walkingEstimate: '4 menit menuju tribun belakang gawang utara',
          facilities: const [
            'Water Station',
            'Zone Suporter',
            'Mushola',
            'Pos Keamanan',
          ],
        ),
        StandSide.south => GateGuideInfo(
          gateTitle: 'Gate ${stand.gateLabel} • Plaza Selatan JIS',
          accessRoute: 'Masuk dari Ring Road Selatan JIS → Sektor Selatan',
          transitHint: 'TransJakarta Koridor 14 / Stasiun Kemayoran',
          walkingEstimate: '5 menit jalan kaki menuju gate selatan',
          facilities: const [
            'Ramah Keluarga',
            'Booth F&B',
            'Mushola',
            'Klinik Medis',
          ],
        ),
      };
    }
    if (stadiumId == 'gbla') {
      return switch (stand.side) {
        StandSide.west => GateGuideInfo(
          gateTitle: 'Gate ${stand.gateLabel} • Gerbang VVIP Gedebage',
          accessRoute: 'Masuk dari Akses Tol KM 149 Gedebage → Plaza Barat',
          transitHint: 'Stasiun Tegalluar / KA Lokal Cimekar',
          walkingEstimate: '5 menit menuju lobi utama VIP GBLA',
          facilities: const [
            'Lift Difabel',
            'VIP Gedebage Lounge',
            'Mushola',
            'F&B Booth',
          ],
        ),
        StandSide.east => GateGuideInfo(
          gateTitle: 'Gate ${stand.gateLabel} • Pintu Timur Bobotoh',
          accessRoute: 'Masuk dari Jl. Soekarno Hatta → Ring Road Timur GBLA',
          transitHint: 'Parkir Timur GBLA / Stasiun Cimekar',
          walkingEstimate: '6 menit menuju Tribun Timur',
          facilities: const [
            'Booth Merchandise',
            'Mushola',
            'Toilet',
            'Pos Medis',
          ],
        ),
        StandSide.north => GateGuideInfo(
          gateTitle: 'Gate ${stand.gateLabel} • Pintu Utara Curva Nord',
          accessRoute: 'Masuk dari Gerbang Utara GBLA → Koridor Suporter',
          transitHint: 'Area Parkir Utara Gedebage',
          walkingEstimate: '4 menit jalan kaki ke Sektor Utara',
          facilities: const [
            'Zone Suporter',
            'Water Station',
            'Mushola',
            'Pos P3K',
          ],
        ),
        StandSide.south => GateGuideInfo(
          gateTitle: 'Gate ${stand.gateLabel} • Gerbang Selatan Keluarga',
          accessRoute: 'Masuk dari Boulevard Selatan → Sektor Keluarga S',
          transitHint: 'Stasiun Cimekar / Drop-off Selatan',
          walkingEstimate: '5 menit jalan kaki menuju Tribun Selatan',
          facilities: const [
            'Ramah Keluarga',
            'Stroller Drop',
            'Booth F&B',
            'Mushola',
          ],
        ),
      };
    }

    return switch (stand.side) {
      StandSide.west => const GateGuideInfo(
        gateTitle: 'Gate A • Plaza Tenggara VIP Barat',
        accessRoute: 'Masuk lewat Pintu 10 Jl. Asia Afrika → Plaza Barat GBK',
        transitHint: 'MRT Istora Mandiri (Exit Selatan) / Drop-off VIP',
        walkingEstimate: '5 menit jalan kaki dari Ring Road Barat',
        facilities: ['Lift Difabel', 'VIP Lounge', 'Mushola Barat', 'F&B Hub'],
      ),
      StandSide.east => const GateGuideInfo(
        gateTitle: 'Gate B • Koridor Timur Istora',
        accessRoute: 'Masuk lewat Pintu 7 Jl. Jenderal Sudirman → Sisi Timur',
        transitHint: 'Halte TransJakarta GBK / MRT Istora Mandiri',
        walkingEstimate: '6 menit jalan kaki dari Parkir Timur',
        facilities: [
          'Parkir Elevated',
          'Booth Jersey',
          'Mushola Timur',
          'Pos Medis',
        ],
      ),
      StandSide.north => const GateGuideInfo(
        gateTitle: 'Gate C • Gerbang Utama Utara',
        accessRoute: 'Masuk lewat Pintu 1 / Ring Road Utara Plaza Akuatik',
        transitHint: 'MRT Istora Mandiri (Exit Utara) / Parkir Utara',
        walkingEstimate: '4 menit jalan kaki dari Gerbang Senayan',
        facilities: [
          'Water Station',
          'Zone Suporter',
          'Mushola Utara',
          'Klinik P3K',
        ],
      ),
      StandSide.south => const GateGuideInfo(
        gateTitle: 'Gate D • Plaza Selatan & Stadion Madya',
        accessRoute: 'Masuk lewat Pintu 5 Sudirman → Lorong Selatan',
        transitHint: 'MRT Senayan Mastercard / Area Parkir Selatan',
        walkingEstimate: '4 menit jalan kaki dari FX Sudirman / MRT',
        facilities: [
          'Ramah Keluarga',
          'Stroller Drop',
          'Mushola Selatan',
          'Booth F&B',
        ],
      ),
    };
  }
}

enum SeatRecommendationPreset {
  closestPitch('Terdekat Lapangan', 'Baris depan sedekat mungkin ke lapangan'),
  centerLine('Sejajar Tengah', 'Sudut pandang simetris sejajar garis tengah'),
  upperPanorama('Panorama Atas', 'Sudut tinggi untuk melihat formasi penuh'),
  bestBudget('Hemat Terbaik', 'Kursi tersedia dengan harga paling ekonomis'),
  accessible('Kursi Difabel', 'Baris A dekat jalur landai & lift kursi roda');

  final String label;
  final String subtitle;

  const SeatRecommendationPreset(this.label, this.subtitle);
}

class PromoDefinition {
  final String code;
  final String description;
  final int minSubtotalIdr;
  final double? percentOff;
  final int? maxDiscountIdr;
  final int? flatDiscountIdr;

  const PromoDefinition({
    required this.code,
    required this.description,
    this.minSubtotalIdr = 0,
    this.percentOff,
    this.maxDiscountIdr,
    this.flatDiscountIdr,
  });
}

class PromoQuote {
  final String code;
  final String description;
  final int subtotalIdr;
  final int serviceFeeIdr;
  final int discountIdr;
  final int totalPriceIdr;

  const PromoQuote({
    required this.code,
    required this.description,
    required this.subtotalIdr,
    required this.serviceFeeIdr,
    required this.discountIdr,
    required this.totalPriceIdr,
  });

  factory PromoQuote.fromJson(Map<String, dynamic> json) {
    return PromoQuote(
      code: json['code'] as String,
      description: json['description'] as String? ?? '',
      subtotalIdr: (json['subtotalIdr'] as num).toInt(),
      serviceFeeIdr: (json['serviceFeeIdr'] as num).toInt(),
      discountIdr: (json['discountIdr'] as num).toInt(),
      totalPriceIdr: (json['totalPriceIdr'] as num).toInt(),
    );
  }
}

class BookingPricing {
  static const List<PromoDefinition> availablePromos = [
    PromoDefinition(
      code: 'GARUDA15',
      description: 'Diskon 15% suporter Garuda (maks. Rp 250rb)',
      percentOff: 0.15,
      maxDiscountIdr: 250000,
    ),
    PromoDefinition(
      code: 'GBK50',
      description: 'Potongan langsung Rp 50rb (min. Rp 300rb)',
      minSubtotalIdr: 300000,
      flatDiscountIdr: 50000,
    ),
    PromoDefinition(
      code: 'EARLYBIRD',
      description: 'Diskon 10% early bird (min. Rp 500rb, maks. 150rb)',
      minSubtotalIdr: 500000,
      percentOff: 0.10,
      maxDiscountIdr: 150000,
    ),
  ];

  static int serviceFeeFor(int subtotalIdr) {
    if (subtotalIdr <= 0) return 0;
    return math.max(10000, (subtotalIdr * 0.05).round());
  }

  static ({
    PromoQuote? quote,
    String? error,
    int subtotalIdr,
    int serviceFeeIdr,
    int discountIdr,
    int totalPriceIdr,
  })
  evaluate({required int subtotalIdr, String? promoCode}) {
    final serviceFee = serviceFeeFor(subtotalIdr);
    final rawCode = promoCode?.trim().toUpperCase() ?? '';
    if (rawCode.isEmpty) {
      return (
        quote: null,
        error: null,
        subtotalIdr: subtotalIdr,
        serviceFeeIdr: serviceFee,
        discountIdr: 0,
        totalPriceIdr: subtotalIdr + serviceFee,
      );
    }

    PromoDefinition? promo;
    for (final p in availablePromos) {
      if (p.code == rawCode) {
        promo = p;
        break;
      }
    }
    if (promo == null) {
      return (
        quote: null,
        error: 'Kode promo "$rawCode" tidak ditemukan.',
        subtotalIdr: subtotalIdr,
        serviceFeeIdr: serviceFee,
        discountIdr: 0,
        totalPriceIdr: subtotalIdr + serviceFee,
      );
    }

    if (subtotalIdr < promo.minSubtotalIdr) {
      return (
        quote: null,
        error:
            'Promo ${promo.code} memerlukan minimal subtotal Rp ${(promo.minSubtotalIdr / 1000).round()}rb.',
        subtotalIdr: subtotalIdr,
        serviceFeeIdr: serviceFee,
        discountIdr: 0,
        totalPriceIdr: subtotalIdr + serviceFee,
      );
    }

    int discount = promo.flatDiscountIdr ?? 0;
    if (promo.percentOff != null) {
      discount = (subtotalIdr * promo.percentOff!).round();
      if (promo.maxDiscountIdr != null) {
        discount = math.min(discount, promo.maxDiscountIdr!);
      }
    }
    discount = discount.clamp(0, subtotalIdr);
    final total = math.max(0, subtotalIdr + serviceFee - discount);

    final quote = PromoQuote(
      code: promo.code,
      description: promo.description,
      subtotalIdr: subtotalIdr,
      serviceFeeIdr: serviceFee,
      discountIdr: discount,
      totalPriceIdr: total,
    );

    return (
      quote: quote,
      error: null,
      subtotalIdr: subtotalIdr,
      serviceFeeIdr: serviceFee,
      discountIdr: discount,
      totalPriceIdr: total,
    );
  }
}

enum StadiumRoofStyle { temuGelangOval, retractableTruss, longSpanOval }

/// Real-world architectural, seating mosaic, running-track, roof, and urban
/// precinct profile for each Indonesian stadium (`gbk`, `jis`, `gbla`).
class StadiumArchitectureSpec {
  final String stadiumId;
  final StadiumRoofStyle roofStyle;
  final bool hasRunningTrack;
  final Color trackDayColor;
  final Color trackNightColor;
  final Color trackRimDayColor;
  final Color trackRimNightColor;
  final double frontProximityOffset;
  final double ovalSquareness;
  final double facadeSquareness;
  final bool threeTierBowl;
  final bool betawiGigiBalangFacade;
  final bool hasRetractableTrussRoof;
  final bool saddleRoofEnds;
  final Color facadeDayA;
  final Color facadeDayB;
  final Color facadeNightA;
  final Color facadeNightB;
  final Color finDayColor;
  final Color finNightColor;
  final Color roofDayA;
  final Color roofDayB;
  final Color roofNightA;
  final Color roofNightB;
  final List<Color> exteriorLedBands;
  final Color plazaNightGlowColor;
  final List<Color> seatMosaicDayColors;
  final List<Color> seatMosaicNightColors;
  final List<Color> crowdSpeckleColors;
  final Color mezzanineAccentColor;
  final double skyscraperScale;
  final double precinctGreeneryScale;
  final bool wideNorthWaterfront;

  const StadiumArchitectureSpec({
    required this.stadiumId,
    required this.roofStyle,
    required this.hasRunningTrack,
    required this.trackDayColor,
    required this.trackNightColor,
    required this.trackRimDayColor,
    required this.trackRimNightColor,
    required this.frontProximityOffset,
    required this.ovalSquareness,
    required this.facadeSquareness,
    required this.threeTierBowl,
    required this.betawiGigiBalangFacade,
    required this.hasRetractableTrussRoof,
    required this.saddleRoofEnds,
    required this.facadeDayA,
    required this.facadeDayB,
    required this.facadeNightA,
    required this.facadeNightB,
    required this.finDayColor,
    required this.finNightColor,
    required this.roofDayA,
    required this.roofDayB,
    required this.roofNightA,
    required this.roofNightB,
    required this.exteriorLedBands,
    required this.plazaNightGlowColor,
    required this.seatMosaicDayColors,
    required this.seatMosaicNightColors,
    required this.crowdSpeckleColors,
    required this.mezzanineAccentColor,
    required this.skyscraperScale,
    required this.precinctGreeneryScale,
    required this.wideNorthWaterfront,
  });

  /// GBK Senayan: Temu-Gelang 1962 colonnade, classic oval ring roof, brick-red
  /// athletic track, Red-White-Grey flag wave mosaic seats, Merah-Putih LED bands.
  static const StadiumArchitectureSpec gbk = StadiumArchitectureSpec(
    stadiumId: 'gbk',
    roofStyle: StadiumRoofStyle.temuGelangOval,
    hasRunningTrack: true,
    trackDayColor: Color(0xFFB91C1C),
    trackNightColor: Color(0xFF7F1D1D),
    trackRimDayColor: Color(0xFFDC2626),
    trackRimNightColor: Color(0xFF991B1B),
    frontProximityOffset: 0.0,
    ovalSquareness: 0.56,
    facadeSquareness: 0.58,
    threeTierBowl: false,
    betawiGigiBalangFacade: false,
    hasRetractableTrussRoof: false,
    saddleRoofEnds: false,
    facadeDayA: Color(0xFFC2C9D2),
    facadeDayB: Color(0xFFAEB7C4),
    facadeNightA: Color(0xFF1B2942),
    facadeNightB: Color(0xFF142035),
    finDayColor: Color(0xFFE2E8F0),
    finNightColor: Color(0xFF334155),
    roofDayA: Color(0xFFF8FAFC),
    roofDayB: Color(0xFFE2E8F0),
    roofNightA: Color(0xFF38475C),
    roofNightB: Color(0xFF2D3B4E),
    exteriorLedBands: [Colors.white, Color(0xFFEF4444), Color(0xFF38BDF8)],
    plazaNightGlowColor: Color(0xFFEF4444),
    seatMosaicDayColors: [
      Color(0xFFDC2626),
      Color(0xFFF1F5F9),
      Color(0xFFB91C1C),
      Color(0xFFCBD5E1),
    ],
    seatMosaicNightColors: [
      Color(0xFFB91C1C),
      Color(0xFFE2E8F0),
      Color(0xFF991B1B),
      Color(0xFF94A3B8),
    ],
    crowdSpeckleColors: [Color(0xFFEF4444), Colors.white, Color(0xFFF59E0B)],
    mezzanineAccentColor: Color(0xFFDC2626),
    skyscraperScale: 1.0,
    precinctGreeneryScale: 1.0,
    wideNorthWaterfront: false,
  );

  /// JIS Jakarta Utara: Football-only (no running track), close touchline bowl,
  /// rounded-square 3-tier bowl, Orange & Grey single-seats, Betawi Gigi Balang
  /// metallic facade & wide retractable truss roof.
  static const StadiumArchitectureSpec jis = StadiumArchitectureSpec(
    stadiumId: 'jis',
    roofStyle: StadiumRoofStyle.retractableTruss,
    hasRunningTrack: false,
    trackDayColor: Color(0xFF15803D),
    trackNightColor: Color(0xFF0B3B24),
    trackRimDayColor: Color(0xFF16A34A),
    trackRimNightColor: Color(0xFF14532D),
    frontProximityOffset: -2.45,
    // Lower exponent (< 0.56) pushes superellipse diagonals outward into a true
    // modern rounded-rectangular "box" bowl clearing pitch corners closely.
    ovalSquareness: 0.36,
    facadeSquareness: 0.34,
    threeTierBowl: true,
    betawiGigiBalangFacade: true,
    hasRetractableTrussRoof: true,
    saddleRoofEnds: false,
    facadeDayA: Color(0xFFD1D5DB),
    facadeDayB: Color(0xFF9CA3AF),
    facadeNightA: Color(0xFF1F2937),
    facadeNightB: Color(0xFF111827),
    finDayColor: Color(0xFFF3F4F6),
    finNightColor: Color(0xFF4B5563),
    roofDayA: Color(0xFFE5E7EB),
    roofDayB: Color(0xFFCBD5E1),
    roofNightA: Color(0xFF374151),
    roofNightB: Color(0xFF1F2937),
    exteriorLedBands: [Color(0xFFF97316), Color(0xFFEF4444), Colors.white],
    plazaNightGlowColor: Color(0xFFF97316),
    seatMosaicDayColors: [
      Color(0xFFF97316),
      Color(0xFF64748B),
      Color(0xFFEA580C),
      Color(0xFF94A3B8),
    ],
    seatMosaicNightColors: [
      Color(0xFFEA580C),
      Color(0xFF475569),
      Color(0xFFC2410C),
      Color(0xFF64748B),
    ],
    crowdSpeckleColors: [Color(0xFFF97316), Colors.white, Color(0xFFEF4444)],
    mezzanineAccentColor: Color(0xFFF97316),
    skyscraperScale: 0.82,
    precinctGreeneryScale: 0.85,
    wideNorthWaterfront: true,
  );

  /// GBLA Bandung: Modern oval long-span steel roof with curved saddle profile,
  /// iconic BLUE running track, Blue-White-Yellow-Red Ferco seat mosaic, and
  /// greener Gedebage low-rise surroundings.
  static const StadiumArchitectureSpec gbla = StadiumArchitectureSpec(
    stadiumId: 'gbla',
    roofStyle: StadiumRoofStyle.longSpanOval,
    hasRunningTrack: true,
    trackDayColor: Color(0xFF1D4ED8),
    trackNightColor: Color(0xFF1E3A8A),
    trackRimDayColor: Color(0xFF2563EB),
    trackRimNightColor: Color(0xFF1D4ED8),
    frontProximityOffset: 0.0,
    ovalSquareness: 0.52,
    facadeSquareness: 0.54,
    threeTierBowl: false,
    betawiGigiBalangFacade: false,
    hasRetractableTrussRoof: false,
    saddleRoofEnds: true,
    facadeDayA: Color(0xFFDBEAFE),
    facadeDayB: Color(0xFFCBD5E1),
    facadeNightA: Color(0xFF172554),
    facadeNightB: Color(0xFF1E293B),
    finDayColor: Color(0xFFF8FAFC),
    finNightColor: Color(0xFF3B82F6),
    roofDayA: Color(0xFFF8FAFC),
    roofDayB: Color(0xFFDBEAFE),
    roofNightA: Color(0xFF1E3A8A),
    roofNightB: Color(0xFF1E293B),
    exteriorLedBands: [Colors.white, Color(0xFF2563EB), Color(0xFF38BDF8)],
    plazaNightGlowColor: Color(0xFF2563EB),
    seatMosaicDayColors: [
      Color(0xFF2563EB),
      Color(0xFF1D4ED8),
      Color(0xFFF1F5F9),
      Color(0xFFEAB308),
      Color(0xFFDC2626),
    ],
    seatMosaicNightColors: [
      Color(0xFF1D4ED8),
      Color(0xFF1E40AF),
      Color(0xFFCBD5E1),
      Color(0xFFCA8A04),
      Color(0xFFB91C1C),
    ],
    crowdSpeckleColors: [Color(0xFF3B82F6), Colors.white, Color(0xFF38BDF8)],
    mezzanineAccentColor: Color(0xFF2563EB),
    skyscraperScale: 0.42,
    precinctGreeneryScale: 1.35,
    wideNorthWaterfront: false,
  );

  static const Map<String, StadiumArchitectureSpec> _specs = {
    'gbk': gbk,
    'jis': jis,
    'gbla': gbla,
  };

  static StadiumArchitectureSpec forStadium(String? stadiumId) =>
      _specs[stadiumId] ?? gbk;

  Color seatMosaicColor({
    required int segmentIndex,
    required int stepIndex,
    required bool isDaylight,
  }) {
    final palette = isDaylight ? seatMosaicDayColors : seatMosaicNightColors;
    final idx = (segmentIndex + stepIndex * 2) % palette.length;
    return palette[idx];
  }
}

/// Shared physical stadium tribune dimensions (single source of truth
/// between booking coordinates, mini POV card, and 3D grandstand geometry).
class StadiumTribuneMetrics {
  static const double frontPitchWallHeight = 2.40;
  static const double rowRise = 0.92;
  static const double rowRun = 1.85;
  static const double eyeHeightAboveFloor = 1.22;
  static const double baseFrontSetback = 5.075;
  static const double baseSeatSetback = 6.00;

  static double frontProximityOffsetFor(String stadiumId) =>
      StadiumArchitectureSpec.forStadium(stadiumId).frontProximityOffset;

  static double baseFrontSetbackFor(String stadiumId) =>
      baseFrontSetback + frontProximityOffsetFor(stadiumId);

  static double baseSeatSetbackFor(String stadiumId) =>
      baseSeatSetback + frontProximityOffsetFor(stadiumId);

  static double floorYForRow(int rowIndex) =>
      frontPitchWallHeight + rowIndex * rowRise;

  static double eyeYForRow(int rowIndex) =>
      floorYForRow(rowIndex) + eyeHeightAboveFloor;

  static double frontSetbackForRow(int rowIndex, {String stadiumId = 'gbk'}) =>
      baseFrontSetbackFor(stadiumId) + rowIndex * rowRun;

  static double seatSetbackForRow(int rowIndex, {String stadiumId = 'gbk'}) =>
      baseSeatSetbackFor(stadiumId) + rowIndex * rowRun;

  static double backSetbackForRow(int rowIndex, {String stadiumId = 'gbk'}) =>
      frontSetbackForRow(rowIndex, stadiumId: stadiumId) + rowRun;

  static double halfSpanForSide(StandSide side) =>
      (side == StandSide.west || side == StandSide.east) ? 55.5 : 37.5;

  static List<double> aislesForSide(StandSide side) =>
      (side == StandSide.west || side == StandSide.east)
      ? const [-27.75, 0.0, 27.75]
      : const [-18.75, 0.0, 18.75];

  /// Computes symmetric lateral position across 4 blocks separated by 3 stair aisles
  /// so every selectable seat aligns 1-to-1 with 3D POV geometry.
  static double lateralForCol(StandSide side, int colIndex, int seatsPerRow) {
    final halfSpan = halfSpanForSide(side);
    final aisles = aislesForSide(side);
    final blockCount = aisles.length + 1;
    final blockCols = math.max(1, seatsPerRow ~/ blockCount);
    final blockIndex = (colIndex ~/ blockCols).clamp(0, blockCount - 1);
    final localCol = colIndex - blockIndex * blockCols;
    final localColsInBlock = (blockIndex == blockCount - 1)
        ? (seatsPerRow - blockIndex * blockCols)
        : blockCols;

    const aisleHalf = 0.85;
    const edgeMargin = 1.45;
    final blockStart = blockIndex == 0
        ? -halfSpan + edgeMargin
        : aisles[blockIndex - 1] + aisleHalf + 0.65;
    final blockEnd = blockIndex == blockCount - 1
        ? halfSpan - edgeMargin
        : aisles[blockIndex] - aisleHalf - 0.65;

    if (localColsInBlock <= 1) return (blockStart + blockEnd) * 0.5;
    final t = localCol / (localColsInBlock - 1);
    return blockStart + t * (blockEnd - blockStart);
  }

  /// Normalizes any [seat.position3D] onto exact current tribune step height
  /// and stadium-specific setback while preserving lateral position along the stand.
  static SeatPosition3D eyePositionForSeat(
    SeatEntity seat,
    StandSide side, {
    String stadiumId = 'gbk',
  }) {
    final setback = seatSetbackForRow(seat.rowIndex, stadiumId: stadiumId);
    final eyeY = eyeYForRow(seat.rowIndex);
    switch (side) {
      case StandSide.west:
        return SeatPosition3D(
          x: -(34.0 + setback),
          y: eyeY,
          z: seat.position3D.z,
        );
      case StandSide.east:
        return SeatPosition3D(x: 34.0 + setback, y: eyeY, z: seat.position3D.z);
      case StandSide.north:
        return SeatPosition3D(
          x: seat.position3D.x,
          y: eyeY,
          z: -(52.5 + setback),
        );
      case StandSide.south:
        return SeatPosition3D(x: seat.position3D.x, y: eyeY, z: 52.5 + setback);
    }
  }
}

/// Shared visual code & badge color lookup for match team crests.
class TeamVisualHelper {
  static String code(String teamName) {
    final upper = teamName.trim().toUpperCase();
    if (upper.startsWith('INDONESIA')) return 'IDN';
    if (upper.startsWith('JEPANG') || upper.startsWith('JAPAN')) return 'JPN';
    if (upper.contains('ARAB') || upper.contains('SAUDI')) return 'KSA';
    if (upper.startsWith('PERSIJA')) return 'PSJ';
    if (upper.startsWith('PERSIB')) return 'PSB';
    if (upper.startsWith('BALI')) return 'BAL';
    final clean = upper.replaceAll(RegExp(r'[^A-Z]'), '');
    if (clean.length >= 3) return clean.substring(0, 3);
    return clean.isEmpty ? 'TM' : clean;
  }

  static Color color(String teamName) {
    final upper = teamName.trim().toUpperCase();
    if (upper.startsWith('INDONESIA') || upper.startsWith('PERSIJA')) {
      return const Color(0xFFDC2626);
    }
    if (upper.contains('ARAB') || upper.contains('SAUDI')) {
      return const Color(0xFF059669);
    }
    if (upper.startsWith('JEPANG') ||
        upper.startsWith('JAPAN') ||
        upper.startsWith('PERSIB')) {
      return const Color(0xFF1D4ED8);
    }
    return const Color(0xFF334155);
  }
}
