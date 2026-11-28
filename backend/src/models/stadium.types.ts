export type StandSide = 'west' | 'east' | 'north' | 'south';

export type SeatStatus = 'available' | 'selected' | 'reserved' | 'sold';

export type SeatCategory = 'vip' | 'cat1' | 'cat2' | 'ultras';

export interface SeatPosition3D {
  x: number;
  y: number;
  z: number;
}

export type PaymentMethod = 'qris' | 'virtual_account' | 'ewallet';

export type VenueId = 'gbk' | 'jis' | 'gbla';

export interface MatchInfo {
  id: string;
  homeTeam: string;
  awayTeam: string;
  competition: string;
  stadiumId: VenueId;
  stadiumName: string;
  venueShortCode: string;
  venueCity: string;
  venueAccentHex: string;
  kickoffLabel: string;
  kickoffAtMs: number;
  minPriceIdr?: number;
  availableSeatsTotal?: number;
}

export interface CrowdSimulatorStatus {
  running: boolean;
  matchId: string;
  eventsEmitted: number;
  intervalMs: number;
  activeSimulatedLocks: number;
}

export interface StadiumStand {
  id: string;
  name: string;
  shortCode: string;
  side: StandSide;
  category: SeatCategory;
  priceIdr: number;
  rowsCount: number;
  seatsPerRow: number;
  accentColorHex: string;
  description: string;
  gateLabel: string;
  sectorCode: string;
  viewRating: number;
}

export interface SeatEntity {
  id: string;
  standId: string;
  rowIndex: number;
  colIndex: number;
  rowLabel: string;
  seatNumber: number;
  priceIdr: number;
  status: SeatStatus;
  isAccessible?: boolean;
  position3D: SeatPosition3D;
  lockedBy?: string | null;
  lockExpiresAt?: number | null;
}

export interface MatchdayAddOnItem {
  id: string;
  name: string;
  description: string;
  priceIdr: number;
}

export interface OrderAddOnSelection {
  id: string;
  name: string;
  priceIdr: number;
  quantity: number;
}

export interface LockRecord {
  matchId: string;
  seatId: string;
  standId: string;
  userId: string;
  lockedAt: number;
  expiresAt: number;
}

export interface PromoQuote {
  code: string;
  description: string;
  subtotalIdr: number;
  serviceFeeIdr: number;
  discountIdr: number;
  totalPriceIdr: number;
}

export type GateCheckInStatus = 'NOT_USED' | 'CHECKED_IN';

export type OrderPaymentStatus =
  | 'PENDING_PAYMENT'
  | 'PAID'
  | 'EXPIRED'
  | 'REFUNDED';

export interface GateVerificationResult {
  valid: boolean;
  alreadyUsed: boolean;
  message: string;
  order?: OrderTicket;
}

export interface OrderTicket {
  bookingCode: string;
  matchId: string;
  match: MatchInfo;
  seats: SeatEntity[];
  subtotalIdr: number;
  serviceFeeIdr: number;
  addOns?: OrderAddOnSelection[];
  addOnsTotalIdr?: number;
  pickupBoothLabel?: string;
  discountIdr: number;
  promoCode?: string;
  totalPriceIdr: number;
  userId: string;
  customerName: string;
  customerIdentityNumber: string;
  customerPhoneOrEmail: string;
  paymentMethod: PaymentMethod;
  paymentReference: string;
  paymentStatus: OrderPaymentStatus;
  paymentDeadlineAt?: number | null;
  checkInStatus: GateCheckInStatus;
  checkedInAt?: string | null;
  refundedAt?: string | null;
  transferredAt?: string | null;
  qrPayload: string;
  createdAt: string;
}

export type SeatWsEvent =
  | {
      type: 'CONNECTED';
      timestamp: string;
      lockTtlSeconds: number;
    }
  | {
      type: 'SEAT_LOCKED';
      payload: {
        matchId: string;
        standId: string;
        seatIds: string[];
        userId: string;
        expiresAt: number;
      };
    }
  | {
      type: 'SEAT_UNLOCKED';
      payload: {
        matchId: string;
        standId: string;
        seatIds: string[];
        reason: 'released' | 'expired';
      };
    }
  | {
      type: 'SEATS_SOLD';
      payload: {
        matchId: string;
        standId: string;
        seatIds: string[];
        bookingCode: string;
      };
    };
