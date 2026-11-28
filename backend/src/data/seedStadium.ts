import {
  MatchInfo,
  SeatEntity,
  SeatPosition3D,
  SeatStatus,
  StadiumStand,
  StandSide,
  VenueId,
} from '../models/stadium.types';

const DAY_MS = 24 * 60 * 60 * 1000;
const BASE_SEED_TIME_MS = Date.now();

export const MATCHES: MatchInfo[] = [
  {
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
    kickoffAtMs: BASE_SEED_TIME_MS + 2 * DAY_MS + 4 * 3600 * 1000,
  },
  {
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
    kickoffAtMs: BASE_SEED_TIME_MS + 6 * DAY_MS + 2 * 3600 * 1000,
  },
  {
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
    kickoffAtMs: BASE_SEED_TIME_MS + 4 * DAY_MS + 6 * 3600 * 1000,
  },
  {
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
    kickoffAtMs: BASE_SEED_TIME_MS + 9 * DAY_MS + 5 * 3600 * 1000,
  },
];

export const FEATURED_MATCH: MatchInfo = MATCHES[0];

export const STADIUM_STANDS: StadiumStand[] = [
  {
    id: 'stand-west',
    name: 'Tribun Barat (VIP)',
    shortCode: 'VIP BARAT',
    side: 'west',
    category: 'vip',
    priceIdr: 1250000,
    rowsCount: 8,
    seatsPerRow: 80,
    accentColorHex: '#F59E0B',
    description: 'Pemandangan sejajar garis tengah, akses lounge & atap penuh.',
    gateLabel: 'A',
    sectorCode: 'W-102 VIP',
    viewRating: 4.9,
  },
  {
    id: 'stand-east',
    name: 'Tribun Timur (Cat 1)',
    shortCode: 'TIMUR CAT 1',
    side: 'east',
    category: 'cat1',
    priceIdr: 750000,
    rowsCount: 8,
    seatsPerRow: 80,
    accentColorHex: '#38BDF8',
    description: 'Sudut pandang taktis sisi berlawanan dengan tribun VIP.',
    gateLabel: 'B',
    sectorCode: 'E-108',
    viewRating: 4.8,
  },
  {
    id: 'stand-north',
    name: 'Tribun Utara (Ultras)',
    shortCode: 'UTARA',
    side: 'north',
    category: 'ultras',
    priceIdr: 350000,
    rowsCount: 8,
    seatsPerRow: 56,
    accentColorHex: '#10B981',
    description: 'Tepat di belakang gawang utara, atmosfer suporter paling meriah.',
    gateLabel: 'C',
    sectorCode: 'N-201',
    viewRating: 4.6,
  },
  {
    id: 'stand-south',
    name: 'Tribun Selatan (Cat 2)',
    shortCode: 'SELATAN',
    side: 'south',
    category: 'cat2',
    priceIdr: 450000,
    rowsCount: 8,
    seatsPerRow: 56,
    accentColorHex: '#A855F7',
    description: 'Di belakang gawang selatan, nyaman untuk keluarga & grup.',
    gateLabel: 'D',
    sectorCode: 'S-204',
    viewRating: 4.7,
  },
];

export const STANDS_BY_STADIUM: Record<VenueId, StadiumStand[]> = {
  gbk: STADIUM_STANDS,
  jis: [
    {
      id: 'stand-west',
      name: 'Tribun Barat Utama (VIP JIS)',
      shortCode: 'VIP BARAT',
      side: 'west',
      category: 'vip',
      priceIdr: 950000,
      rowsCount: 8,
      seatsPerRow: 80,
      accentColorHex: '#F59E0B',
      description: 'Skyview lounge JIS sejajar garis tengah dengan atap buka-tutup.',
      gateLabel: 'Ramp Barat',
      sectorCode: 'JIS-W1',
      viewRating: 4.9,
    },
    {
      id: 'stand-east',
      name: 'Tribun Timur (Tier 1 JIS)',
      shortCode: 'TIMUR JIS',
      side: 'east',
      category: 'cat1',
      priceIdr: 550000,
      rowsCount: 8,
      seatsPerRow: 80,
      accentColorHex: '#EF4444',
      description: 'Tribun timur modern tanpa lintasan lari, sangat dekat ke rumput.',
      gateLabel: 'Ramp Timur',
      sectorCode: 'JIS-E1',
      viewRating: 4.8,
    },
    {
      id: 'stand-north',
      name: 'Kurva Utara (The Jak Ultras)',
      shortCode: 'CURVA NORD',
      side: 'north',
      category: 'ultras',
      priceIdr: 275000,
      rowsCount: 8,
      seatsPerRow: 56,
      accentColorHex: '#F97316',
      description: 'Zona suporter aktif The Jakmania di sisi utara JIS.',
      gateLabel: 'Ramp Utara',
      sectorCode: 'JIS-N2',
      viewRating: 4.8,
    },
    {
      id: 'stand-south',
      name: 'Tribun Selatan (Cat 2 JIS)',
      shortCode: 'SELATAN',
      side: 'south',
      category: 'cat2',
      priceIdr: 325000,
      rowsCount: 8,
      seatsPerRow: 56,
      accentColorHex: '#38BDF8',
      description: 'Sudut pandang gawang selatan dengan akses concourse ramah keluarga.',
      gateLabel: 'Ramp Selatan',
      sectorCode: 'JIS-S2',
      viewRating: 4.7,
    },
  ],
  gbla: [
    {
      id: 'stand-west',
      name: 'VIP Barat Utama (GBLA)',
      shortCode: 'VIP GBLA',
      side: 'west',
      category: 'vip',
      priceIdr: 650000,
      rowsCount: 8,
      seatsPerRow: 80,
      accentColorHex: '#2563EB',
      description: 'Tribun VIP beratap penuh dengan akses VVIP Gedebage.',
      gateLabel: 'Biru 1',
      sectorCode: 'GBLA-V1',
      viewRating: 4.8,
    },
    {
      id: 'stand-east',
      name: 'Tribun Timur (Bobotoh Cat 1)',
      shortCode: 'TIMUR',
      side: 'east',
      category: 'cat1',
      priceIdr: 350000,
      rowsCount: 8,
      seatsPerRow: 80,
      accentColorHex: '#38BDF8',
      description: 'Sisi timur strategis menghadap tribun utama Bandung.',
      gateLabel: 'Biru 2',
      sectorCode: 'GBLA-E1',
      viewRating: 4.7,
    },
    {
      id: 'stand-north',
      name: 'Tribun Utara (Viking / Ultras)',
      shortCode: 'UTARA',
      side: 'north',
      category: 'ultras',
      priceIdr: 200000,
      rowsCount: 8,
      seatsPerRow: 56,
      accentColorHex: '#0EA5E9',
      description: 'Zona koreografi suporter utara GBLA di belakang gawang.',
      gateLabel: 'Biru 3',
      sectorCode: 'GBLA-N1',
      viewRating: 4.6,
    },
    {
      id: 'stand-south',
      name: 'Tribun Selatan (Cat 2 GBLA)',
      shortCode: 'SELATAN',
      side: 'south',
      category: 'cat2',
      priceIdr: 225000,
      rowsCount: 8,
      seatsPerRow: 56,
      accentColorHex: '#6366F1',
      description: 'Tribun selatan nyaman untuk keluarga dengan akses gerbang Gedebage.',
      gateLabel: 'Biru 4',
      sectorCode: 'GBLA-S1',
      viewRating: 4.6,
    },
  ],
};

export function getStandsForMatch(matchOrId?: MatchInfo | string): StadiumStand[] {
  if (!matchOrId) return STADIUM_STANDS;
  const match =
    typeof matchOrId === 'string'
      ? MATCHES.find((m) => m.id === matchOrId) ?? FEATURED_MATCH
      : matchOrId;
  return STANDS_BY_STADIUM[match.stadiumId] ?? STADIUM_STANDS;
}

const STAND_SIDE_INDEX: Record<StandSide, number> = {
  west: 0,
  east: 1,
  north: 2,
  south: 3,
};

function deterministicStatus(
  side: StandSide,
  row: number,
  col: number,
  matchOffset = 0
): SeatStatus {
  const hash = (STAND_SIDE_INDEX[side] * 31 + row * 17 + col * 13 + matchOffset * 7) % 19;
  if (hash === 0 || hash === 5 || hash === 11) return 'sold';
  if (hash === 3 || hash === 14) return 'reserved';
  return 'available';
}

function lateralForCol(
  side: StandSide,
  colIndex: number,
  seatsPerRow: number
): number {
  const isEW = side === 'west' || side === 'east';
  const halfSpan = isEW ? 55.5 : 37.5;
  const aisles = isEW ? [-27.75, 0.0, 27.75] : [-18.75, 0.0, 18.75];
  const blockCount = aisles.length + 1;
  const blockCols = Math.max(1, Math.floor(seatsPerRow / blockCount));
  const blockIndex = Math.min(blockCount - 1, Math.floor(colIndex / blockCols));
  const localCol = colIndex - blockIndex * blockCols;
  const localColsInBlock =
    blockIndex === blockCount - 1
      ? seatsPerRow - blockIndex * blockCols
      : blockCols;

  const aisleHalf = 0.85;
  const edgeMargin = 1.45;
  const blockStart =
    blockIndex === 0
      ? -halfSpan + edgeMargin
      : aisles[blockIndex - 1] + aisleHalf + 0.65;
  const blockEnd =
    blockIndex === blockCount - 1
      ? halfSpan - edgeMargin
      : aisles[blockIndex] - aisleHalf - 0.65;

  if (localColsInBlock <= 1) return (blockStart + blockEnd) * 0.5;
  const t = localCol / (localColsInBlock - 1);
  return blockStart + t * (blockEnd - blockStart);
}

function computeSeatPosition3D(
  stand: StadiumStand,
  rowIndex: number,
  colIndex: number
): SeatPosition3D {
  const lateral = lateralForCol(stand.side, colIndex, stand.seatsPerRow);
  const elevationY = 3.62 + rowIndex * 0.92;
  const setback = 6.0 + rowIndex * 1.85;

  switch (stand.side) {
    case 'west':
      return {
        x: -(34.0 + setback),
        y: elevationY,
        z: lateral,
      };
    case 'east':
      return {
        x: 34.0 + setback,
        y: elevationY,
        z: -lateral,
      };
    case 'north':
      return {
        x: -lateral,
        y: elevationY,
        z: -(52.5 + setback),
      };
    case 'south':
      return {
        x: lateral,
        y: elevationY,
        z: 52.5 + setback,
      };
  }
}

function isAccessibleSeatSlot(
  rowIndex: number,
  colIndex: number,
  seatsPerRow: number
): boolean {
  if (rowIndex !== 0) return false;
  const mid = Math.floor(seatsPerRow / 2);
  return (
    colIndex === 2 ||
    colIndex === mid - 1 ||
    colIndex === mid ||
    colIndex === seatsPerRow - 3
  );
}

export function generateSeedSeats(
  matchOffset = 0,
  stands: StadiumStand[] = STADIUM_STANDS
): Map<string, SeatEntity[]> {
  const map = new Map<string, SeatEntity[]>();

  for (const stand of stands) {
    const seats: SeatEntity[] = [];
    for (let r = 0; r < stand.rowsCount; r++) {
      const rowLabel = String.fromCharCode(65 + r);
      for (let c = 0; c < stand.seatsPerRow; c++) {
        const seatNumber = c + 1;
        const accessible = isAccessibleSeatSlot(r, c, stand.seatsPerRow);
        seats.push({
          id: `${stand.id}-${rowLabel}${seatNumber}`,
          standId: stand.id,
          rowIndex: r,
          colIndex: c,
          rowLabel,
          seatNumber,
          priceIdr: stand.priceIdr,
          status: deterministicStatus(stand.side, r, c, matchOffset),
          isAccessible: accessible,
          position3D: computeSeatPosition3D(stand, r, c),
        });
      }
    }
    map.set(stand.id, seats);
  }

  return map;
}

export function generateSeedSeatsByMatch(): Map<string, Map<string, SeatEntity[]>> {
  const byMatch = new Map<string, Map<string, SeatEntity[]>>();
  MATCHES.forEach((m, index) => {
    byMatch.set(m.id, generateSeedSeats(index, getStandsForMatch(m)));
  });
  return byMatch;
}
