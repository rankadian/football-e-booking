import 'package:flutter/material.dart';
import '../domain/entities/stadium_models.dart';

class MockStadiumData {
  static const int _dayMs = 24 * 60 * 60 * 1000;
  static final int _baseSeedMs = DateTime.now().millisecondsSinceEpoch;

  static final List<MatchInfo> matches = [
    MatchInfo(
      id: 'match-gbk-001',
      homeTeam: 'Indonesia',
      awayTeam: 'Jepang',
      competition: 'Kualifikasi Piala Dunia 2026',
      stadiumId: 'gbk',
      stadiumName: 'Stadion Utama Gelora Bung Karno',
      venueShortCode: 'GBK',
      venueCity: 'Jakarta Selatan',
      venueAccentHex: '#10B981',
      kickoffLabel: 'Jum, 19:30 WIB',
      kickoffAtMs: _baseSeedMs + 2 * _dayMs + 4 * 3600 * 1000,
      minPriceIdr: 350000,
    ),
    MatchInfo(
      id: 'match-gbk-002',
      homeTeam: 'Indonesia',
      awayTeam: 'Arab Saudi',
      competition: 'Kualifikasi Piala Dunia 2026',
      stadiumId: 'gbk',
      stadiumName: 'Stadion Utama Gelora Bung Karno',
      venueShortCode: 'GBK',
      venueCity: 'Jakarta Selatan',
      venueAccentHex: '#10B981',
      kickoffLabel: 'Sel, 19:30 WIB',
      kickoffAtMs: _baseSeedMs + 6 * _dayMs + 2 * 3600 * 1000,
      minPriceIdr: 350000,
    ),
    MatchInfo(
      id: 'match-gbk-003',
      homeTeam: 'Persija',
      awayTeam: 'Persib',
      competition: 'BRI Liga 1 Classic Derby',
      stadiumId: 'jis',
      stadiumName: 'Jakarta International Stadium (JIS)',
      venueShortCode: 'JIS',
      venueCity: 'Jakarta Utara',
      venueAccentHex: '#EF4444',
      kickoffLabel: 'Min, 15:30 WIB',
      kickoffAtMs: _baseSeedMs + 4 * _dayMs + 6 * 3600 * 1000,
      minPriceIdr: 275000,
    ),
    MatchInfo(
      id: 'match-gbla-004',
      homeTeam: 'Persib',
      awayTeam: 'Bali United',
      competition: 'BRI Liga 1 Big Match',
      stadiumId: 'gbla',
      stadiumName: 'Stadion Gelora Bandung Lautan Api',
      venueShortCode: 'GBLA',
      venueCity: 'Bandung',
      venueAccentHex: '#2563EB',
      kickoffLabel: 'Sab, 19:00 WIB',
      kickoffAtMs: _baseSeedMs + 9 * _dayMs + 5 * 3600 * 1000,
      minPriceIdr: 200000,
    ),
  ];

  static MatchInfo get featuredMatch => matches.first;

  static const List<StadiumVenueInfo> venues = [
    StadiumVenueInfo(
      id: 'gbk',
      shortCode: 'GBK',
      name: 'Stadion Utama Gelora Bung Karno',
      city: 'Jakarta Selatan',
      capacityLabel: '77.193 Kursi',
      accentColor: Color(0xFF10B981),
      minPriceIdr: 350000,
    ),
    StadiumVenueInfo(
      id: 'jis',
      shortCode: 'JIS',
      name: 'Jakarta International Stadium',
      city: 'Jakarta Utara',
      capacityLabel: '82.000 Kursi',
      accentColor: Color(0xFFEF4444),
      minPriceIdr: 275000,
    ),
    StadiumVenueInfo(
      id: 'gbla',
      shortCode: 'GBLA',
      name: 'Stadion Gelora Bandung Lautan Api',
      city: 'Bandung',
      capacityLabel: '38.000 Kursi',
      accentColor: Color(0xFF2563EB),
      minPriceIdr: 200000,
    ),
  ];

  static const List<StadiumStand> stands = [
    StadiumStand(
      id: 'stand-west',
      name: 'Tribun Barat (VIP)',
      shortCode: 'VIP BARAT',
      side: StandSide.west,
      category: SeatCategory.vip,
      priceIdr: 1250000,
      rowsCount: 8,
      seatsPerRow: 80,
      accentColor: Color(0xFFF59E0B),
      description:
          'Pemandangan sejajar garis tengah, akses lounge & atap penuh.',
      gateLabel: 'A',
      sectorCode: 'W-102 VIP',
      viewRating: 4.9,
    ),
    StadiumStand(
      id: 'stand-east',
      name: 'Tribun Timur (Cat 1)',
      shortCode: 'TIMUR CAT 1',
      side: StandSide.east,
      category: SeatCategory.cat1,
      priceIdr: 750000,
      rowsCount: 8,
      seatsPerRow: 80,
      accentColor: Color(0xFF38BDF8),
      description: 'Sudut pandang taktis sisi berlawanan dengan tribun VIP.',
      gateLabel: 'B',
      sectorCode: 'E-108',
      viewRating: 4.8,
    ),
    StadiumStand(
      id: 'stand-north',
      name: 'Tribun Utara (Ultras)',
      shortCode: 'UTARA',
      side: StandSide.north,
      category: SeatCategory.ultras,
      priceIdr: 350000,
      rowsCount: 8,
      seatsPerRow: 56,
      accentColor: Color(0xFF10B981),
      description:
          'Tepat di belakang gawang utara, atmosfer suporter paling meriah.',
      gateLabel: 'C',
      sectorCode: 'N-201',
      viewRating: 4.6,
    ),
    StadiumStand(
      id: 'stand-south',
      name: 'Tribun Selatan (Cat 2)',
      shortCode: 'SELATAN',
      side: StandSide.south,
      category: SeatCategory.cat2,
      priceIdr: 450000,
      rowsCount: 8,
      seatsPerRow: 56,
      accentColor: Color(0xFFA855F7),
      description: 'Di belakang gawang selatan, nyaman untuk keluarga & grup.',
      gateLabel: 'D',
      sectorCode: 'S-204',
      viewRating: 4.7,
    ),
  ];

  static const Map<String, List<StadiumStand>> standsByStadium = {
    'gbk': stands,
    'jis': [
      StadiumStand(
        id: 'stand-west',
        name: 'Tribun Barat Utama (VIP JIS)',
        shortCode: 'VIP BARAT',
        side: StandSide.west,
        category: SeatCategory.vip,
        priceIdr: 950000,
        rowsCount: 8,
        seatsPerRow: 80,
        accentColor: Color(0xFFF59E0B),
        description:
            'Skyview lounge JIS sejajar garis tengah dengan atap buka-tutup.',
        gateLabel: 'Ramp Barat',
        sectorCode: 'JIS-W1',
        viewRating: 4.9,
      ),
      StadiumStand(
        id: 'stand-east',
        name: 'Tribun Timur (Tier 1 JIS)',
        shortCode: 'TIMUR JIS',
        side: StandSide.east,
        category: SeatCategory.cat1,
        priceIdr: 550000,
        rowsCount: 8,
        seatsPerRow: 80,
        accentColor: Color(0xFFEF4444),
        description:
            'Tribun timur modern tanpa lintasan lari, sangat dekat ke rumput.',
        gateLabel: 'Ramp Timur',
        sectorCode: 'JIS-E1',
        viewRating: 4.8,
      ),
      StadiumStand(
        id: 'stand-north',
        name: 'Kurva Utara (The Jak Ultras)',
        shortCode: 'CURVA NORD',
        side: StandSide.north,
        category: SeatCategory.ultras,
        priceIdr: 275000,
        rowsCount: 8,
        seatsPerRow: 56,
        accentColor: Color(0xFFF97316),
        description: 'Zona suporter aktif The Jakmania di sisi utara JIS.',
        gateLabel: 'Ramp Utara',
        sectorCode: 'JIS-N2',
        viewRating: 4.8,
      ),
      StadiumStand(
        id: 'stand-south',
        name: 'Tribun Selatan (Cat 2 JIS)',
        shortCode: 'SELATAN',
        side: StandSide.south,
        category: SeatCategory.cat2,
        priceIdr: 325000,
        rowsCount: 8,
        seatsPerRow: 56,
        accentColor: Color(0xFF38BDF8),
        description:
            'Sudut pandang gawang selatan dengan akses concourse ramah keluarga.',
        gateLabel: 'Ramp Selatan',
        sectorCode: 'JIS-S2',
        viewRating: 4.7,
      ),
    ],
    'gbla': [
      StadiumStand(
        id: 'stand-west',
        name: 'VIP Barat Utama (GBLA)',
        shortCode: 'VIP GBLA',
        side: StandSide.west,
        category: SeatCategory.vip,
        priceIdr: 650000,
        rowsCount: 8,
        seatsPerRow: 80,
        accentColor: Color(0xFF2563EB),
        description: 'Tribun VIP beratap penuh dengan akses VVIP Gedebage.',
        gateLabel: 'Biru 1',
        sectorCode: 'GBLA-V1',
        viewRating: 4.8,
      ),
      StadiumStand(
        id: 'stand-east',
        name: 'Tribun Timur (Bobotoh Cat 1)',
        shortCode: 'TIMUR',
        side: StandSide.east,
        category: SeatCategory.cat1,
        priceIdr: 350000,
        rowsCount: 8,
        seatsPerRow: 80,
        accentColor: Color(0xFF38BDF8),
        description: 'Sisi timur strategis menghadap tribun utama Bandung.',
        gateLabel: 'Biru 2',
        sectorCode: 'GBLA-E1',
        viewRating: 4.7,
      ),
      StadiumStand(
        id: 'stand-north',
        name: 'Tribun Utara (Viking / Ultras)',
        shortCode: 'UTARA',
        side: StandSide.north,
        category: SeatCategory.ultras,
        priceIdr: 200000,
        rowsCount: 8,
        seatsPerRow: 56,
        accentColor: Color(0xFF0EA5E9),
        description: 'Zona koreografi suporter utara GBLA di belakang gawang.',
        gateLabel: 'Biru 3',
        sectorCode: 'GBLA-N1',
        viewRating: 4.6,
      ),
      StadiumStand(
        id: 'stand-south',
        name: 'Tribun Selatan (Cat 2 GBLA)',
        shortCode: 'SELATAN',
        side: StandSide.south,
        category: SeatCategory.cat2,
        priceIdr: 225000,
        rowsCount: 8,
        seatsPerRow: 56,
        accentColor: Color(0xFF6366F1),
        description:
            'Tribun selatan nyaman untuk keluarga dengan akses gerbang Gedebage.',
        gateLabel: 'Biru 4',
        sectorCode: 'GBLA-S1',
        viewRating: 4.6,
      ),
    ],
  };

  static List<StadiumStand> standsForStadium(String stadiumId) =>
      standsByStadium[stadiumId] ?? stands;

  static List<StadiumStand> standsForMatch(String matchId) {
    for (final m in matches) {
      if (m.id == matchId) {
        return standsForStadium(m.stadiumId);
      }
    }
    return stands;
  }

  static bool isAccessibleSlot({
    required int rowIndex,
    required int colIndex,
    required int seatsPerRow,
  }) {
    if (rowIndex != 0) return false;
    final mid = seatsPerRow ~/ 2;
    return colIndex == 2 ||
        colIndex == mid - 1 ||
        colIndex == mid ||
        colIndex == seatsPerRow - 3;
  }

  /// Generates realistic seat matrix and accurate 3D eye coordinates per seat.
  static Map<String, List<SeatEntity>> generateAllSeats({
    int matchOffset = 0,
    String stadiumId = 'gbk',
    List<StadiumStand> venueStands = stands,
  }) {
    final Map<String, List<SeatEntity>> result = {};

    for (final stand in venueStands) {
      final List<SeatEntity> seats = [];
      for (int r = 0; r < stand.rowsCount; r++) {
        final rowLabel = String.fromCharCode(65 + r); // A, B, C...
        for (int c = 0; c < stand.seatsPerRow; c++) {
          final seatNum = c + 1;
          final status = _deterministicStatus(stand.side, r, c, matchOffset);
          final pos3d = _computeSeatPosition3D(
            stand: stand,
            rowIndex: r,
            colIndex: c,
            stadiumId: stadiumId,
          );

          seats.add(
            SeatEntity(
              id: '${stand.id}-$rowLabel$seatNum',
              standId: stand.id,
              rowIndex: r,
              colIndex: c,
              rowLabel: rowLabel,
              seatNumber: seatNum,
              priceIdr: stand.priceIdr,
              status: status,
              isAccessible: isAccessibleSlot(
                rowIndex: r,
                colIndex: c,
                seatsPerRow: stand.seatsPerRow,
              ),
              position3D: pos3d,
            ),
          );
        }
      }
      result[stand.id] = seats;
    }

    return result;
  }

  static Map<String, List<SeatEntity>> generateAllSeatsForMatch(
    String matchId,
  ) {
    final idx = matches.indexWhere((m) => m.id == matchId);
    final stadiumId = idx < 0 ? 'gbk' : matches[idx].stadiumId;
    final venueStands = standsForMatch(matchId);
    return generateAllSeats(
      matchOffset: idx < 0 ? 0 : idx,
      stadiumId: stadiumId,
      venueStands: venueStands,
    );
  }

  static SeatStatus _deterministicStatus(
    StandSide side,
    int row,
    int col, [
    int matchOffset = 0,
  ]) {
    final hash = (side.index * 31 + row * 17 + col * 13 + matchOffset * 7) % 19;
    if (hash == 0 || hash == 5 || hash == 11) return SeatStatus.sold;
    if (hash == 3 || hash == 14) return SeatStatus.reserved;
    return SeatStatus.available;
  }

  static SeatPosition3D _computeSeatPosition3D({
    required StadiumStand stand,
    required int rowIndex,
    required int colIndex,
    required String stadiumId,
  }) {
    final lateral = StadiumTribuneMetrics.lateralForCol(
      stand.side,
      colIndex,
      stand.seatsPerRow,
    );
    final elevationY = StadiumTribuneMetrics.eyeYForRow(rowIndex);
    final setback = StadiumTribuneMetrics.seatSetbackForRow(
      rowIndex,
      stadiumId: stadiumId,
    );

    switch (stand.side) {
      case StandSide.west:
        return SeatPosition3D(x: -(34.0 + setback), y: elevationY, z: lateral);
      case StandSide.east:
        return SeatPosition3D(x: 34.0 + setback, y: elevationY, z: -lateral);
      case StandSide.north:
        return SeatPosition3D(x: -lateral, y: elevationY, z: -(52.5 + setback));
      case StandSide.south:
        return SeatPosition3D(x: lateral, y: elevationY, z: 52.5 + setback);
    }
  }
}
