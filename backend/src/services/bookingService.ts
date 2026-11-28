import crypto from 'crypto';
import { env } from '../config/env';
import {
  FEATURED_MATCH,
  MATCHES,
  generateSeedSeatsByMatch,
  getStandsForMatch,
} from '../data/seedStadium';
import {
  CrowdSimulatorStatus,
  GateVerificationResult,
  MatchInfo,
  MatchdayAddOnItem,
  OrderAddOnSelection,
  OrderTicket,
  PaymentMethod,
  PromoQuote,
  SeatEntity,
  StadiumStand,
} from '../models/stadium.types';
import { WsGateway } from '../sockets/wsGateway';
import { SeatLockStore } from '../stores/seatLockStore';
import {
  PersistedStadiumSnapshot,
  StadiumPersistenceStore,
} from '../stores/persistenceStore';

export class ServiceError extends Error {
  constructor(
    public readonly statusCode: number,
    message: string
  ) {
    super(message);
  }
}

export class BookingService {
  private readonly seatsByMatch: Map<string, Map<string, SeatEntity[]>>;
  private readonly seatIndexByMatch = new Map<string, Map<string, SeatEntity>>();
  private readonly orders = new Map<string, OrderTicket>();
  private readonly orderHistory: OrderTicket[] = [];
  private readonly persistenceStore: StadiumPersistenceStore;
  private simTimer: NodeJS.Timeout | null = null;
  private simMatchId: string = FEATURED_MATCH.id;
  private simEventsEmitted = 0;
  private simIntervalMs = 1800;
  private simSeq = 0;
  private readonly simLockedSeats: Array<{
    matchId: string;
    standId: string;
    seatId: string;
    userId: string;
  }> = [];

  constructor(
    private readonly lockStore: SeatLockStore,
    private readonly wsGateway: WsGateway,
    persistenceStore?: StadiumPersistenceStore
  ) {
    this.persistenceStore = persistenceStore ?? new StadiumPersistenceStore();
    this.seatsByMatch = generateSeedSeatsByMatch();
    for (const [matchId, seatsByStand] of this.seatsByMatch.entries()) {
      const indexMap = new Map<string, SeatEntity>();
      for (const seats of seatsByStand.values()) {
        for (const seat of seats) {
          indexMap.set(seat.id, seat);
        }
      }
      this.seatIndexByMatch.set(matchId, indexMap);
    }

    this.restoreSnapshot();

    this.lockStore.startExpiryWatcher((expiredRecords) => {
      const byGroup = new Map<
        string,
        { matchId: string; standId: string; seatIds: string[] }
      >();
      const expiredSeatKeys = new Set<string>();

      for (const rec of expiredRecords) {
        expiredSeatKeys.add(`${rec.matchId}::${rec.seatId}`);
        const key = `${rec.matchId}::${rec.standId}`;
        const bucket = byGroup.get(key) ?? {
          matchId: rec.matchId,
          standId: rec.standId,
          seatIds: [],
        };
        bucket.seatIds.push(rec.seatId);
        byGroup.set(key, bucket);
      }

      let orderChanged = false;
      const now = Date.now();
      for (const order of this.orderHistory) {
        if (order.paymentStatus !== 'PENDING_PAYMENT') continue;
        const deadlineExpired =
          typeof order.paymentDeadlineAt === 'number' &&
          order.paymentDeadlineAt <= now;
        const touchesExpired = order.seats.some((s) =>
          expiredSeatKeys.has(`${order.matchId}::${s.id}`)
        );
        if (deadlineExpired || touchesExpired) {
          order.paymentStatus = 'EXPIRED';
          orderChanged = true;
        }
      }
      if (orderChanged) {
        this.saveSnapshot();
      }

      for (const { matchId, standId, seatIds } of byGroup.values()) {
        this.wsGateway.broadcast({
          type: 'SEAT_UNLOCKED',
          payload: { matchId, standId, seatIds, reason: 'expired' },
        });
      }
    });
  }

  private restoreSnapshot(): void {
    const snapshot = this.persistenceStore.load();
    if (!snapshot) return;

    for (const [matchId, soldIds] of Object.entries(snapshot.soldSeatIdsByMatch)) {
      const seatIndex = this.seatIndexByMatch.get(matchId);
      if (!seatIndex || !Array.isArray(soldIds)) continue;
      for (const seatId of soldIds) {
        const seat = seatIndex.get(seatId);
        if (seat) {
          seat.status = 'sold';
          seat.lockedBy = null;
          seat.lockExpiresAt = null;
        }
      }
    }

    const now = Date.now();
    let dirty = false;
    for (const rawOrder of snapshot.orders) {
      if (!rawOrder?.bookingCode) continue;
      const order: OrderTicket = {
        ...rawOrder,
        paymentStatus: rawOrder.paymentStatus ?? 'PAID',
        checkInStatus: rawOrder.checkInStatus ?? 'NOT_USED',
      };

      if (order.paymentStatus === 'PENDING_PAYMENT') {
        const deadline = order.paymentDeadlineAt ?? 0;
        if (deadline <= now) {
          order.paymentStatus = 'EXPIRED';
          dirty = true;
        } else {
          const ttlSeconds = Math.ceil((deadline - now) / 1000);
          const seatIndex = this.seatIndexByMatch.get(order.matchId);
          const pendingSeats = order.seats
            .map((s) => seatIndex?.get(s.id))
            .filter((s): s is SeatEntity => Boolean(s && s.status !== 'sold'));
          if (pendingSeats.length > 0) {
            this.lockStore.acquireLocks(
              order.matchId,
              pendingSeats,
              order.userId,
              ttlSeconds
            );
          }
        }
      } else if (order.paymentStatus === 'PAID') {
        const seatIndex = this.seatIndexByMatch.get(order.matchId);
        for (const s of order.seats) {
          const seat = seatIndex?.get(s.id);
          if (seat) {
            seat.status = 'sold';
            seat.lockedBy = null;
            seat.lockExpiresAt = null;
          }
        }
      }

      this.orders.set(order.bookingCode, order);
      this.orderHistory.push(order);
    }

    if (dirty) {
      this.saveSnapshot();
    }
  }

  private saveSnapshot(): void {
    const soldSeatIdsByMatch: Record<string, string[]> = {};
    for (const [matchId, seatsByStand] of this.seatsByMatch.entries()) {
      const soldIds: string[] = [];
      for (const seats of seatsByStand.values()) {
        for (const seat of seats) {
          if (seat.status === 'sold') {
            soldIds.push(seat.id);
          }
        }
      }
      soldSeatIdsByMatch[matchId] = soldIds;
    }

    const snapshot: PersistedStadiumSnapshot = {
      version: 1,
      soldSeatIdsByMatch,
      orders: this.orderHistory,
    };
    this.persistenceStore.save(snapshot);
  }

  private resolveMatch(matchId?: string): MatchInfo {
    const id = matchId?.trim() || FEATURED_MATCH.id;
    const match = MATCHES.find((m) => m.id === id);
    if (!match) {
      throw new ServiceError(404, `Pertandingan "${id}" tidak ditemukan.`);
    }
    return match;
  }

  listMatches(): MatchInfo[] {
    return MATCHES.map((match) => {
      const venueStands = getStandsForMatch(match);
      const minPriceIdr = Math.min(...venueStands.map((s) => s.priceIdr));
      let availableSeatsTotal = 0;
      for (const stand of venueStands) {
        const seats = this.getSeatsForStand(stand.id, undefined, match.id);
        availableSeatsTotal += seats.filter((s) => s.status === 'available').length;
      }
      return {
        ...match,
        minPriceIdr,
        availableSeatsTotal,
      };
    });
  }

  getMatchOverview(matchId?: string): {
    match: MatchInfo;
    stands: Array<StadiumStand & { availableSeats: number }>;
  } {
    const targetMatch = this.resolveMatch(matchId);
    const venueStands = getStandsForMatch(targetMatch);
    const stands = venueStands.map((stand) => {
      const seats = this.getSeatsForStand(stand.id, undefined, targetMatch.id);
      const availableSeats = seats.filter((s) => s.status === 'available').length;
      return { ...stand, availableSeats };
    });

    return {
      match: {
        ...targetMatch,
        minPriceIdr: Math.min(...venueStands.map((s) => s.priceIdr)),
        availableSeatsTotal: stands.reduce((sum, s) => sum + s.availableSeats, 0),
      },
      stands,
    };
  }

  getStand(standId: string, matchId?: string): StadiumStand {
    const venueStands = getStandsForMatch(matchId);
    const stand = venueStands.find((s) => s.id === standId);
    if (!stand) {
      throw new ServiceError(404, `Tribun "${standId}" tidak ditemukan.`);
    }
    return stand;
  }

  getSeatsForStand(
    standId: string,
    viewerUserId?: string,
    matchId?: string
  ): SeatEntity[] {
    const targetMatch = this.resolveMatch(matchId);
    this.getStand(standId, targetMatch.id);
    const seatsByStand = this.seatsByMatch.get(targetMatch.id);
    const list = seatsByStand?.get(standId) ?? [];
    return list.map((seat) => this.hydrateSeatState(targetMatch.id, seat, viewerUserId));
  }

  lockSeats(
    seatIds: string[],
    userId: string,
    matchId?: string
  ): {
    seats: SeatEntity[];
    expiresAt: number;
    lockTtlSeconds: number;
  } {
    const targetMatch = this.resolveMatch(matchId);
    const seatIndex = this.seatIndexByMatch.get(targetMatch.id);
    const cleanIds = [...new Set(seatIds.filter(Boolean))];
    if (cleanIds.length === 0) {
      throw new ServiceError(400, 'Minimal pilih 1 kursi.');
    }

    const targets = cleanIds.map((id) => {
      const seat = seatIndex?.get(id);
      if (!seat) {
        throw new ServiceError(404, `Kursi "${id}" tidak ditemukan.`);
      }
      if (seat.status === 'sold') {
        throw new ServiceError(409, `Kursi ${seat.rowLabel}-${seat.seatNumber} sudah terjual.`);
      }
      if (seat.status === 'reserved') {
        throw new ServiceError(
          409,
          `Kursi ${seat.rowLabel}-${seat.seatNumber} sedang di-hold sistem.`
        );
      }
      return seat;
    });

    // Enforce total active locked seats cap per user within the match
    const currentLocks = this.lockStore.getUserLocks(userId, targetMatch.id);
    const mergedIds = new Set([...currentLocks.map((l) => l.seatId), ...cleanIds]);
    if (mergedIds.size > env.maxSeatsPerOrder) {
      throw new ServiceError(
        400,
        `Maksimal ${env.maxSeatsPerOrder} kursi per pengguna.`
      );
    }

    const result = this.lockStore.acquireLocks(
      targetMatch.id,
      targets.map((s) => ({ id: s.id, standId: s.standId })),
      userId
    );
    if (!result.ok) {
      const conflictSeat = seatIndex?.get(result.conflictSeatId);
      const label = conflictSeat
        ? `${conflictSeat.rowLabel}-${conflictSeat.seatNumber}`
        : result.conflictSeatId;
      throw new ServiceError(
        409,
        `Kursi ${label} sedang dikunci oleh pengguna lain.`
      );
    }

    const byStand = new Map<string, string[]>();
    for (const rec of result.records) {
      const arr = byStand.get(rec.standId) ?? [];
      arr.push(rec.seatId);
      byStand.set(rec.standId, arr);
    }

    const expiresAt = result.records[0].expiresAt;
    for (const [standId, ids] of byStand.entries()) {
      this.wsGateway.broadcast({
        type: 'SEAT_LOCKED',
        payload: { matchId: targetMatch.id, standId, seatIds: ids, userId, expiresAt },
      });
    }

    return {
      seats: targets.map((s) => this.hydrateSeatState(targetMatch.id, s, userId)),
      expiresAt,
      lockTtlSeconds: env.lockTtlSeconds,
    };
  }

  unlockSeats(
    seatIds: string[],
    userId: string,
    matchId?: string
  ): { unlockedSeatIds: string[] } {
    const targetMatch = this.resolveMatch(matchId);
    const cleanIds = [...new Set(seatIds.filter(Boolean))];
    const released = this.lockStore.releaseLocks(targetMatch.id, cleanIds, userId);

    const byStand = new Map<string, string[]>();
    for (const rec of released) {
      const arr = byStand.get(rec.standId) ?? [];
      arr.push(rec.seatId);
      byStand.set(rec.standId, arr);
    }

    for (const [standId, ids] of byStand.entries()) {
      this.wsGateway.broadcast({
        type: 'SEAT_UNLOCKED',
        payload: { matchId: targetMatch.id, standId, seatIds: ids, reason: 'released' },
      });
    }

    return { unlockedSeatIds: released.map((r) => r.seatId) };
  }

  findAndLockAdjacent(
    standId: string,
    count: number,
    userId: string,
    matchId?: string
  ) {
    const targetMatch = this.resolveMatch(matchId);
    if (count < 1 || count > env.maxSeatsPerOrder) {
      throw new ServiceError(
        400,
        `Jumlah kursi harus di antara 1 sampai ${env.maxSeatsPerOrder}.`
      );
    }

    const prevUserLocks = this.lockStore
      .getUserLocks(userId, targetMatch.id)
      .map((l) => l.seatId);
    if (prevUserLocks.length > 0) {
      this.unlockSeats(prevUserLocks, userId, targetMatch.id);
    }

    const seats = this.getSeatsForStand(standId, userId, targetMatch.id);
    const byRow = new Map<number, SeatEntity[]>();
    for (const s of seats) {
      const arr = byRow.get(s.rowIndex) ?? [];
      arr.push(s);
      byRow.set(s.rowIndex, arr);
    }

    const rowScore = (r: number): number => {
      switch (r) {
        case 2:
          return 0;
        case 3:
          return 1;
        case 1:
          return 2;
        case 4:
          return 3;
        case 0:
          return 4;
        default:
          return 4 + r;
      }
    };

    const sortedRows = [...byRow.keys()].sort((a, b) => rowScore(a) - rowScore(b));

    let bestSlice: SeatEntity[] | null = null;
    let bestCenterDist = Number.POSITIVE_INFINITY;

    for (const r of sortedRows) {
      const rowSeats = [...(byRow.get(r) ?? [])].sort(
        (a, b) => a.colIndex - b.colIndex
      );
      const midCol = (rowSeats.length - 1) / 2;

      for (let i = 0; i <= rowSeats.length - count; i++) {
        const slice = rowSeats.slice(i, i + count);
        if (!slice.every((s) => s.status === 'available')) continue;

        const blockMid = (slice[0].colIndex + slice[slice.length - 1].colIndex) / 2;
        const dist = Math.abs(blockMid - midCol);
        if (dist < bestCenterDist) {
          bestCenterDist = dist;
          bestSlice = slice;
        }
      }
      if (bestSlice) break;
    }

    if (!bestSlice) {
      throw new ServiceError(
        404,
        `Tidak ada ${count} kursi bersebelahan tersedia di tribun ini.`
      );
    }

    return this.lockSeats(
      bestSlice.map((s) => s.id),
      userId,
      targetMatch.id
    );
  }

  private static readonly promoRules: ReadonlyArray<{
    code: string;
    description: string;
    minSubtotalIdr: number;
    percentOff?: number;
    maxDiscountIdr?: number;
    flatDiscountIdr?: number;
  }> = [
    {
      code: 'GARUDA15',
      description: 'Diskon 15% suporter Garuda (maks. Rp 250rb)',
      minSubtotalIdr: 0,
      percentOff: 0.15,
      maxDiscountIdr: 250000,
    },
    {
      code: 'GBK50',
      description: 'Potongan langsung Rp 50rb (min. Rp 300rb)',
      minSubtotalIdr: 300000,
      flatDiscountIdr: 50000,
    },
    {
      code: 'EARLYBIRD',
      description: 'Diskon 10% early bird (min. Rp 500rb, maks. 150rb)',
      minSubtotalIdr: 500000,
      percentOff: 0.1,
      maxDiscountIdr: 150000,
    },
  ];

  private computeServiceFee(subtotalIdr: number): number {
    if (subtotalIdr <= 0) return 0;
    return Math.max(10000, Math.round(subtotalIdr * 0.05));
  }

  listPromos() {
    return BookingService.promoRules.map((p) => ({
      code: p.code,
      description: p.description,
      minSubtotalIdr: p.minSubtotalIdr,
    }));
  }

  validatePromo(code: string, subtotalIdr: number): PromoQuote {
    const cleanCode = code.trim().toUpperCase();
    if (!cleanCode) {
      throw new ServiceError(400, 'Kode promo wajib diisi.');
    }
    const subtotal = Math.max(0, Math.round(subtotalIdr));
    const promo = BookingService.promoRules.find((p) => p.code === cleanCode);
    if (!promo) {
      throw new ServiceError(404, `Kode promo "${cleanCode}" tidak ditemukan.`);
    }
    if (subtotal < promo.minSubtotalIdr) {
      throw new ServiceError(
        400,
        `Promo ${promo.code} memerlukan minimal subtotal Rp ${Math.round(promo.minSubtotalIdr / 1000)}rb.`
      );
    }

    const serviceFeeIdr = this.computeServiceFee(subtotal);
    let discountIdr = promo.flatDiscountIdr ?? 0;
    if (promo.percentOff !== undefined) {
      discountIdr = Math.round(subtotal * promo.percentOff);
      if (promo.maxDiscountIdr !== undefined) {
        discountIdr = Math.min(discountIdr, promo.maxDiscountIdr);
      }
    }
    discountIdr = Math.min(subtotal, Math.max(0, discountIdr));
    const totalPriceIdr = Math.max(0, subtotal + serviceFeeIdr - discountIdr);

    return {
      code: promo.code,
      description: promo.description,
      subtotalIdr: subtotal,
      serviceFeeIdr,
      discountIdr,
      totalPriceIdr,
    };
  }

  private markSeatsSoldAndBroadcast(order: OrderTicket): void {
    const targetMatch = this.resolveMatch(order.matchId);
    const seatIndex = this.seatIndexByMatch.get(targetMatch.id);
    const soldSeats: SeatEntity[] = [];

    for (const s of order.seats) {
      const seat = seatIndex?.get(s.id);
      if (seat) {
        seat.status = 'sold';
        seat.lockedBy = null;
        seat.lockExpiresAt = null;
        soldSeats.push(seat);
      }
    }

    const seatIds = order.seats.map((s) => s.id);
    this.lockStore.releaseLocks(targetMatch.id, seatIds);

    const byStand = new Map<string, string[]>();
    for (const s of order.seats) {
      const arr = byStand.get(s.standId) ?? [];
      arr.push(s.id);
      byStand.set(s.standId, arr);
    }

    for (const [standId, ids] of byStand.entries()) {
      this.wsGateway.broadcast({
        type: 'SEATS_SOLD',
        payload: {
          matchId: targetMatch.id,
          standId,
          seatIds: ids,
          bookingCode: order.bookingCode,
        },
      });
    }
    if (soldSeats.length > 0) {
      order.seats = soldSeats.map((s) => ({ ...s }));
    }
  }

  private static readonly addOnCatalog: ReadonlyArray<MatchdayAddOnItem> = [
    {
      id: 'mineral-snack',
      name: 'Paket Minum & Snack',
      description: '2 Air Mineral 600ml + Roti/Snack Ringan',
      priceIdr: 35000,
    },
    {
      id: 'raincoat-poncho',
      name: 'Jas Hujan Stadion GBK',
      description: 'Jas hujan poncho tipis tahan angin & hujan',
      priceIdr: 25000,
    },
    {
      id: 'garuda-scarf',
      name: 'Syal Resmi Suporter',
      description: 'Syal rajut edisi matchday tribun GBK',
      priceIdr: 120000,
    },
    {
      id: 'vip-jersey-pack',
      name: 'Voucher Jersey Matchday',
      description: 'Tukar jersey edisi spesial di booth Gate',
      priceIdr: 350000,
    },
  ];

  listAddOns(): MatchdayAddOnItem[] {
    return [...BookingService.addOnCatalog];
  }

  private resolveOrderAddOns(
    requested?: Array<{ id: string; quantity: number }>
  ): { selections: OrderAddOnSelection[]; totalIdr: number } {
    if (!Array.isArray(requested) || requested.length === 0) {
      return { selections: [], totalIdr: 0 };
    }
    const qtyById = new Map<string, number>();
    for (const item of requested) {
      if (!item?.id) continue;
      const qty = Math.min(5, Math.max(0, Math.floor(Number(item.quantity) || 0)));
      if (qty > 0) {
        qtyById.set(item.id, qty);
      }
    }
    const selections: OrderAddOnSelection[] = [];
    let totalIdr = 0;
    for (const catalogItem of BookingService.addOnCatalog) {
      const qty = qtyById.get(catalogItem.id);
      if (!qty) continue;
      selections.push({
        id: catalogItem.id,
        name: catalogItem.name,
        priceIdr: catalogItem.priceIdr,
        quantity: qty,
      });
      totalIdr += catalogItem.priceIdr * qty;
    }
    return { selections, totalIdr };
  }

  checkout(params: {
    matchId?: string;
    seatIds: string[];
    userId: string;
    customerName?: string;
    customerIdentityNumber?: string;
    customerPhoneOrEmail?: string;
    paymentMethod?: PaymentMethod;
    promoCode?: string;
    autoConfirm?: boolean;
    addOns?: Array<{ id: string; quantity: number }>;
  }): OrderTicket {
    const targetMatch = this.resolveMatch(params.matchId);
    const seatIndex = this.seatIndexByMatch.get(targetMatch.id);
    const cleanIds = [...new Set(params.seatIds.filter(Boolean))];
    if (cleanIds.length === 0) {
      throw new ServiceError(400, 'Minimal 1 kursi harus dipilih untuk checkout.');
    }
    if (cleanIds.length > env.maxSeatsPerOrder) {
      throw new ServiceError(
        400,
        `Maksimal ${env.maxSeatsPerOrder} kursi per transaksi.`
      );
    }

    const validPaymentMethods: PaymentMethod[] = ['qris', 'virtual_account', 'ewallet'];
    const paymentMethod: PaymentMethod = validPaymentMethods.includes(
      params.paymentMethod as PaymentMethod
    )
      ? (params.paymentMethod as PaymentMethod)
      : 'qris';

    const rawSeats: SeatEntity[] = [];
    for (const id of cleanIds) {
      const seat = seatIndex?.get(id);
      if (!seat) {
        throw new ServiceError(404, `Kursi "${id}" tidak ditemukan.`);
      }
      if (seat.status === 'sold') {
        throw new ServiceError(409, `Kursi ${seat.rowLabel}-${seat.seatNumber} sudah terjual.`);
      }
      if (seat.status === 'reserved') {
        throw new ServiceError(409, `Kursi ${seat.rowLabel}-${seat.seatNumber} tidak tersedia.`);
      }
      const lock = this.lockStore.getLock(targetMatch.id, id);
      if (lock && lock.userId !== params.userId) {
        throw new ServiceError(
          409,
          `Kursi ${seat.rowLabel}-${seat.seatNumber} sedang dikunci pengguna lain.`
        );
      }
      rawSeats.push(seat);
    }

    const autoConfirm = params.autoConfirm === true;
    const paymentWindowSecs = Math.min(300, env.lockTtlSeconds);
    const paymentDeadlineAt = autoConfirm ? null : Date.now() + paymentWindowSecs * 1000;

    if (!autoConfirm) {
      const lockRes = this.lockStore.acquireLocks(
        targetMatch.id,
        rawSeats,
        params.userId,
        paymentWindowSecs
      );
      if (!lockRes.ok) {
        throw new ServiceError(409, 'Sebagian kursi sudah dikunci pengguna lain.');
      }
      for (const s of rawSeats) {
        this.wsGateway.broadcast({
          type: 'SEAT_LOCKED',
          payload: {
            matchId: targetMatch.id,
            standId: s.standId,
            seatIds: [s.id],
            userId: params.userId,
            expiresAt: paymentDeadlineAt!,
          },
        });
      }
    }

    const bookingCode = `${targetMatch.venueShortCode}-${crypto.randomInt(1000, 9999)}`;
    const paymentReference = `PAY-${paymentMethod.toUpperCase().slice(0, 2)}-${crypto.randomInt(100000, 999999)}`;
    const subtotalIdr = rawSeats.reduce((sum, s) => sum + s.priceIdr, 0);
    let serviceFeeIdr = this.computeServiceFee(subtotalIdr);
    let discountIdr = 0;
    let appliedPromoCode: string | undefined;

    if (params.promoCode?.trim()) {
      const quote = this.validatePromo(params.promoCode, subtotalIdr);
      serviceFeeIdr = quote.serviceFeeIdr;
      discountIdr = quote.discountIdr;
      appliedPromoCode = quote.code;
    }

    const { selections: addOns, totalIdr: addOnsTotalIdr } =
      this.resolveOrderAddOns(params.addOns);
    const firstStand = this.getStand(rawSeats[0].standId, targetMatch.id);
    const pickupBoothLabel =
      addOns.length > 0
        ? `Booth Gate ${firstStand.gateLabel} • ${firstStand.sectorCode}`
        : undefined;
    const totalPriceIdr = Math.max(
      0,
      subtotalIdr + serviceFeeIdr + addOnsTotalIdr - discountIdr
    );

    const qrHash = crypto
      .createHash('sha256')
      .update(`${bookingCode}:${targetMatch.id}:${cleanIds.join(',')}:${Date.now()}`)
      .digest('hex')
      .slice(0, 18)
      .toUpperCase();

    const order: OrderTicket = {
      bookingCode,
      matchId: targetMatch.id,
      match: targetMatch,
      seats: rawSeats.map((s) => ({ ...s })),
      subtotalIdr,
      serviceFeeIdr,
      addOns: addOns.length > 0 ? addOns : undefined,
      addOnsTotalIdr,
      pickupBoothLabel,
      discountIdr,
      promoCode: appliedPromoCode,
      totalPriceIdr,
      userId: params.userId,
      customerName: params.customerName?.trim() || 'Penonton GBK',
      customerIdentityNumber: params.customerIdentityNumber?.trim() || '-',
      customerPhoneOrEmail: params.customerPhoneOrEmail?.trim() || '-',
      paymentMethod,
      paymentReference,
      paymentStatus: autoConfirm ? 'PAID' : 'PENDING_PAYMENT',
      paymentDeadlineAt,
      checkInStatus: 'NOT_USED',
      checkedInAt: null,
      refundedAt: null,
      transferredAt: null,
      qrPayload: `TICKET:${bookingCode}:${qrHash}`,
      createdAt: new Date().toISOString(),
    };

    if (autoConfirm) {
      this.markSeatsSoldAndBroadcast(order);
    }

    this.orders.set(bookingCode, order);
    this.orderHistory.unshift(order);
    this.saveSnapshot();

    return order;
  }

  refundPaidOrder(bookingCode: string, userId?: string): OrderTicket {
    const cleanCode = bookingCode.trim().toUpperCase();
    const order = this.orders.get(cleanCode);
    if (!order) {
      throw new ServiceError(404, `Order "${cleanCode}" tidak ditemukan.`);
    }
    if (userId && order.userId !== userId) {
      throw new ServiceError(403, 'Anda tidak berhak mengajukan refund pesanan ini.');
    }
    if (order.paymentStatus !== 'PAID') {
      throw new ServiceError(
        409,
        'Hanya tiket berstatus LUNAS yang dapat diajukan refund.'
      );
    }
    if (order.checkInStatus === 'CHECKED_IN') {
      throw new ServiceError(
        409,
        'Tiket yang sudah check-in di gate tidak dapat di-refund.'
      );
    }

    const seatIndex = this.seatIndexByMatch.get(order.matchId);
    const byStand = new Map<string, string[]>();
    for (const s of order.seats) {
      const seat = seatIndex?.get(s.id);
      if (seat) {
        seat.status = 'available';
        seat.lockedBy = null;
        seat.lockExpiresAt = null;
      }
      const arr = byStand.get(s.standId) ?? [];
      arr.push(s.id);
      byStand.set(s.standId, arr);
    }
    this.lockStore.releaseLocks(
      order.matchId,
      order.seats.map((s) => s.id)
    );

    order.paymentStatus = 'REFUNDED';
    order.refundedAt = new Date().toISOString();
    order.seats = order.seats.map((s) => ({ ...s, status: 'available' }));

    for (const [standId, seatIds] of byStand.entries()) {
      this.wsGateway.broadcast({
        type: 'SEAT_UNLOCKED',
        payload: { matchId: order.matchId, standId, seatIds, reason: 'released' },
      });
    }

    this.saveSnapshot();
    return order;
  }

  transferOrderHolder(params: {
    bookingCode: string;
    userId?: string;
    newCustomerName: string;
    newIdentityNumber: string;
    newPhoneOrEmail: string;
  }): OrderTicket {
    const cleanCode = params.bookingCode.trim().toUpperCase();
    const order = this.orders.get(cleanCode);
    if (!order) {
      throw new ServiceError(404, `Order "${cleanCode}" tidak ditemukan.`);
    }
    if (params.userId && order.userId !== params.userId) {
      throw new ServiceError(403, 'Anda tidak berhak mentransfer tiket ini.');
    }
    if (order.paymentStatus !== 'PAID') {
      throw new ServiceError(
        409,
        'Transfer pemilik hanya tersedia untuk tiket berstatus LUNAS.'
      );
    }
    if (order.checkInStatus === 'CHECKED_IN') {
      throw new ServiceError(
        409,
        'Tiket yang sudah check-in tidak dapat ditransfer.'
      );
    }

    const name = params.newCustomerName.trim();
    const identity = params.newIdentityNumber.trim();
    const contact = params.newPhoneOrEmail.trim();
    if (name.length < 2 || identity.length < 6 || contact.length < 5) {
      throw new ServiceError(
        400,
        'Data penerima tiket baru (nama, NIK/ID, kontak) belum lengkap.'
      );
    }

    const rotatedHash = crypto
      .createHash('sha256')
      .update(`${order.bookingCode}:${identity}:${Date.now()}`)
      .digest('hex')
      .slice(0, 18)
      .toUpperCase();

    order.customerName = name;
    order.customerIdentityNumber = identity;
    order.customerPhoneOrEmail = contact;
    order.transferredAt = new Date().toISOString();
    order.qrPayload = `TICKET:${order.bookingCode}:${rotatedHash}`;
    this.saveSnapshot();
    return order;
  }

  confirmOrderPayment(bookingCode: string, userId?: string): OrderTicket {
    const cleanCode = bookingCode.trim().toUpperCase();
    const order = this.orders.get(cleanCode);
    if (!order) {
      throw new ServiceError(404, `Order "${cleanCode}" tidak ditemukan.`);
    }
    if (userId && order.userId !== userId) {
      throw new ServiceError(403, 'Anda tidak berhak mengonfirmasi pesanan ini.');
    }
    if (order.paymentStatus === 'PAID') {
      return order;
    }
    if (
      order.paymentStatus === 'EXPIRED' ||
      (typeof order.paymentDeadlineAt === 'number' &&
        order.paymentDeadlineAt <= Date.now())
    ) {
      order.paymentStatus = 'EXPIRED';
      this.saveSnapshot();
      throw new ServiceError(410, 'Batas waktu pembayaran untuk pesanan ini telah habis.');
    }

    const seatIndex = this.seatIndexByMatch.get(order.matchId);
    for (const s of order.seats) {
      const current = seatIndex?.get(s.id);
      if (!current || current.status === 'sold') {
        throw new ServiceError(
          409,
          `Kursi ${s.rowLabel}-${s.seatNumber} tidak lagi tersedia.`
        );
      }
      const lock = this.lockStore.getLock(order.matchId, s.id);
      if (lock && lock.userId !== order.userId) {
        throw new ServiceError(
          409,
          `Kursi ${s.rowLabel}-${s.seatNumber} telah dikunci pengguna lain.`
        );
      }
    }

    order.paymentStatus = 'PAID';
    order.paymentDeadlineAt = null;
    this.markSeatsSoldAndBroadcast(order);
    this.saveSnapshot();
    return order;
  }

  cancelPendingOrder(bookingCode: string, userId?: string): OrderTicket {
    const cleanCode = bookingCode.trim().toUpperCase();
    const order = this.orders.get(cleanCode);
    if (!order) {
      throw new ServiceError(404, `Order "${cleanCode}" tidak ditemukan.`);
    }
    if (userId && order.userId !== userId) {
      throw new ServiceError(403, 'Anda tidak berhak membatalkan pesanan ini.');
    }
    if (order.paymentStatus === 'PAID') {
      throw new ServiceError(409, 'Pesanan yang sudah lunas tidak dapat dibatalkan di sini.');
    }

    order.paymentStatus = 'EXPIRED';
    order.paymentDeadlineAt = null;
    const seatIds = order.seats.map((s) => s.id);
    const released = this.lockStore.releaseLocks(order.matchId, seatIds, order.userId);

    const byStand = new Map<string, string[]>();
    for (const rec of released) {
      const arr = byStand.get(rec.standId) ?? [];
      arr.push(rec.seatId);
      byStand.set(rec.standId, arr);
    }
    for (const [standId, ids] of byStand.entries()) {
      this.wsGateway.broadcast({
        type: 'SEAT_UNLOCKED',
        payload: { matchId: order.matchId, standId, seatIds: ids, reason: 'released' },
      });
    }

    this.saveSnapshot();
    return order;
  }

  verifyAndCheckIn(codeOrPayload: string, dryRun = false): GateVerificationResult {
    const raw = codeOrPayload.trim();
    if (!raw) {
      return {
        valid: false,
        alreadyUsed: false,
        message: 'Masukkan kode booking atau payload QR terlebih dahulu.',
      };
    }

    let bookingCode = raw.toUpperCase();
    let qrSuffix: string | null = null;
    if (bookingCode.startsWith('TICKET:')) {
      const parts = raw.split(':');
      bookingCode = (parts[1] ?? '').trim().toUpperCase();
      qrSuffix = parts.slice(2).join(':').trim().toUpperCase();
    }

    if (!bookingCode) {
      return {
        valid: false,
        alreadyUsed: false,
        message: 'Format QR E-Ticket tidak valid.',
      };
    }

    const order = this.orders.get(bookingCode);
    if (!order) {
      return {
        valid: false,
        alreadyUsed: false,
        message: `Tiket "${bookingCode}" tidak ditemukan atau QR tidak terdaftar.`,
      };
    }

    if (qrSuffix !== null) {
      const expectedParts = order.qrPayload.split(':');
      const expectedSuffix = expectedParts.slice(2).join(':').trim().toUpperCase();
      if (
        qrSuffix.length === 0 ||
        (qrSuffix !== expectedSuffix &&
          (Boolean(order.transferredAt) || qrSuffix !== order.matchId.toUpperCase()))
      ) {
        return {
          valid: false,
          alreadyUsed: false,
          message: 'Tanda tangan QR tidak cocok dengan E-Ticket resmi.',
          order,
        };
      }
    }

    if (order.paymentStatus !== 'PAID') {
      return {
        valid: false,
        alreadyUsed: false,
        message:
          order.paymentStatus === 'PENDING_PAYMENT'
            ? `DITOLAK: Tiket ${order.bookingCode} masih menunggu pembayaran.`
            : `DITOLAK: Tiket ${order.bookingCode} sudah kadaluwarsa.`,
        order,
      };
    }

    if (order.checkInStatus === 'CHECKED_IN') {
      return {
        valid: false,
        alreadyUsed: true,
        message: `DITOLAK: Tiket ${order.bookingCode} sudah dipakai check-in.`,
        order,
      };
    }

    if (!dryRun) {
      order.checkInStatus = 'CHECKED_IN';
      order.checkedInAt = new Date().toISOString();
      this.saveSnapshot();
    }

    return {
      valid: true,
      alreadyUsed: false,
      message: dryRun
        ? `Tiket ${order.bookingCode} valid dan siap digunakan.`
        : `Check-in berhasil! Gate dibuka untuk ${order.customerName}.`,
      order,
    };
  }

  getOrder(bookingCode: string): OrderTicket {
    const order = this.orders.get(bookingCode);
    if (!order) {
      throw new ServiceError(404, `Order "${bookingCode}" tidak ditemukan.`);
    }
    return order;
  }

  listOrders(userId?: string): OrderTicket[] {
    if (!userId?.trim()) {
      return [...this.orderHistory];
    }
    const cleanUser = userId.trim();
    return this.orderHistory.filter((o) => o.userId === cleanUser);
  }

  private hydrateSeatState(
    matchId: string,
    seat: SeatEntity,
    viewerUserId?: string
  ): SeatEntity {
    if (seat.status === 'sold' || seat.status === 'reserved') {
      return { ...seat, lockedBy: null, lockExpiresAt: null };
    }

    const lock = this.lockStore.getLock(matchId, seat.id);
    if (!lock) {
      return { ...seat, status: 'available', lockedBy: null, lockExpiresAt: null };
    }

    const status = viewerUserId && lock.userId === viewerUserId ? 'selected' : 'reserved';
    return {
      ...seat,
      status,
      lockedBy: lock.userId,
      lockExpiresAt: lock.expiresAt,
    };
  }

  getCrowdSimulatorStatus(): CrowdSimulatorStatus {
    this.pruneExpiredSimLocks();
    return {
      running: this.simTimer !== null,
      matchId: this.simMatchId,
      eventsEmitted: this.simEventsEmitted,
      intervalMs: this.simIntervalMs,
      activeSimulatedLocks: this.simLockedSeats.length,
    };
  }

  startCrowdSimulator(params?: {
    matchId?: string;
    intervalMs?: number;
  }): CrowdSimulatorStatus {
    const targetMatch = this.resolveMatch(params?.matchId);
    const rawInterval = Number(params?.intervalMs ?? 1800);
    this.simIntervalMs = Math.max(900, Math.min(5000, rawInterval));
    this.simMatchId = targetMatch.id;

    if (this.simTimer) {
      clearInterval(this.simTimer);
      this.simTimer = null;
    }

    this.runCrowdStep(targetMatch.id);
    this.simTimer = setInterval(() => {
      this.runCrowdStep(this.simMatchId);
    }, this.simIntervalMs);

    return this.getCrowdSimulatorStatus();
  }

  stopCrowdSimulator(): CrowdSimulatorStatus {
    if (this.simTimer) {
      clearInterval(this.simTimer);
      this.simTimer = null;
    }

    const toRelease = this.simLockedSeats.splice(0, this.simLockedSeats.length);
    for (const item of toRelease) {
      const released = this.lockStore.releaseLocks(
        item.matchId,
        [item.seatId],
        item.userId
      );
      if (released.length > 0) {
        this.wsGateway.broadcast({
          type: 'SEAT_UNLOCKED',
          payload: {
            matchId: item.matchId,
            standId: item.standId,
            seatIds: [item.seatId],
            reason: 'released',
          },
        });
      }
    }
    return this.getCrowdSimulatorStatus();
  }

  triggerCrowdBurst(params?: { matchId?: string; count?: number }): {
    status: CrowdSimulatorStatus;
    lockedCount: number;
  } {
    const targetMatch = this.resolveMatch(params?.matchId);
    const count = Math.max(1, Math.min(6, Math.round(params?.count ?? 4)));
    let lockedCount = 0;
    for (let i = 0; i < count; i++) {
      if (this.lockRandomSeatForCrowd(targetMatch.id, 14)) {
        lockedCount++;
      }
    }
    return { status: this.getCrowdSimulatorStatus(), lockedCount };
  }

  private pruneExpiredSimLocks(): void {
    for (let i = this.simLockedSeats.length - 1; i >= 0; i--) {
      const item = this.simLockedSeats[i];
      if (!this.lockStore.getLock(item.matchId, item.seatId)) {
        this.simLockedSeats.splice(i, 1);
      }
    }
  }

  private runCrowdStep(matchId: string): void {
    this.pruneExpiredSimLocks();
    if (this.simLockedSeats.length >= 4 && Math.random() < 0.45) {
      const oldest = this.simLockedSeats.shift();
      if (oldest) {
        const released = this.lockStore.releaseLocks(
          oldest.matchId,
          [oldest.seatId],
          oldest.userId
        );
        if (released.length > 0) {
          this.simEventsEmitted++;
          this.wsGateway.broadcast({
            type: 'SEAT_UNLOCKED',
            payload: {
              matchId: oldest.matchId,
              standId: oldest.standId,
              seatIds: [oldest.seatId],
              reason: 'released',
            },
          });
          return;
        }
      }
    }
    this.lockRandomSeatForCrowd(matchId, 14);
  }

  private lockRandomSeatForCrowd(matchId: string, ttlSeconds: number): boolean {
    const stands = getStandsForMatch(matchId);
    const seatsByStand = this.seatsByMatch.get(matchId);
    if (!seatsByStand || stands.length === 0) return false;

    const candidates: SeatEntity[] = [];
    for (const stand of stands) {
      const list = seatsByStand.get(stand.id) ?? [];
      for (const s of list) {
        if (s.status !== 'available') continue;
        if (!this.lockStore.getLock(matchId, s.id)) {
          candidates.push(s);
        }
      }
    }
    if (candidates.length === 0) return false;

    const pick = candidates[crypto.randomInt(0, candidates.length)];
    const botUserId = `sim-crowd-${++this.simSeq}`;
    const res = this.lockStore.acquireLocks(
      matchId,
      [{ id: pick.id, standId: pick.standId }],
      botUserId,
      ttlSeconds
    );
    if (!res.ok) return false;

    const expiresAt = res.records[0].expiresAt;
    this.simLockedSeats.push({
      matchId,
      standId: pick.standId,
      seatId: pick.id,
      userId: botUserId,
    });
    this.simEventsEmitted++;
    this.wsGateway.broadcast({
      type: 'SEAT_LOCKED',
      payload: {
        matchId,
        standId: pick.standId,
        seatIds: [pick.id],
        userId: botUserId,
        expiresAt,
      },
    });
    return true;
  }
}
