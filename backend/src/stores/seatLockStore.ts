import { LockRecord } from '../models/stadium.types';

export type LockExpiredHandler = (expired: LockRecord[]) => void;

/**
 * In-memory distributed lock store replicating Redis `SET key value NX EX <ttl>`.
 * Can be swapped cleanly with an `ioredis` adapter for multi-instance production scaling.
 */
export class SeatLockStore {
  private readonly locks = new Map<string, LockRecord>();
  private sweepInterval: NodeJS.Timeout | null = null;
  private onExpired?: LockExpiredHandler;

  constructor(private readonly defaultTtlSeconds: number) {}

  startExpiryWatcher(onExpired: LockExpiredHandler): void {
    this.onExpired = onExpired;
    if (this.sweepInterval) return;

    this.sweepInterval = setInterval(() => {
      this.purgeExpired();
    }, 1000);
  }

  stopExpiryWatcher(): void {
    if (this.sweepInterval) {
      clearInterval(this.sweepInterval);
      this.sweepInterval = null;
    }
  }

  private static lockKey(matchId: string, seatId: string): string {
    return `${matchId}::${seatId}`;
  }

  getLock(matchId: string, seatId: string): LockRecord | undefined {
    const key = SeatLockStore.lockKey(matchId, seatId);
    const existing = this.locks.get(key);
    if (!existing) return undefined;
    if (existing.expiresAt <= Date.now()) {
      this.locks.delete(key);
      this.onExpired?.([existing]);
      return undefined;
    }
    return existing;
  }

  getUserLocks(userId: string, matchId?: string): LockRecord[] {
    const now = Date.now();
    const result: LockRecord[] = [];
    for (const lock of this.locks.values()) {
      if (
        lock.expiresAt > now &&
        lock.userId === userId &&
        (matchId === undefined || lock.matchId === matchId)
      ) {
        result.push(lock);
      }
    }
    return result;
  }

  getAllActiveCount(): number {
    this.purgeExpired();
    return this.locks.size;
  }

  /**
   * Attempts atomic lock acquisition for all requested seat IDs within a match.
   * Succeeds only if every seat is unlocked or already locked by the same [userId].
   */
  acquireLocks(
    matchId: string,
    seats: Array<{ id: string; standId: string }>,
    userId: string,
    ttlSeconds?: number
  ): { ok: true; records: LockRecord[] } | { ok: false; conflictSeatId: string } {
    const now = Date.now();
    const effectiveTtl = Math.max(1, ttlSeconds ?? this.defaultTtlSeconds);
    const expiresAt = now + effectiveTtl * 1000;

    for (const seat of seats) {
      const existing = this.getLock(matchId, seat.id);
      if (existing && existing.userId !== userId) {
        return { ok: false, conflictSeatId: seat.id };
      }
    }

    const records: LockRecord[] = [];
    for (const seat of seats) {
      const record: LockRecord = {
        matchId,
        seatId: seat.id,
        standId: seat.standId,
        userId,
        lockedAt: now,
        expiresAt,
      };
      this.locks.set(SeatLockStore.lockKey(matchId, seat.id), record);
      records.push(record);
    }

    return { ok: true, records };
  }

  releaseLocks(matchId: string, seatIds: string[], userId?: string): LockRecord[] {
    const released: LockRecord[] = [];
    for (const seatId of seatIds) {
      const key = SeatLockStore.lockKey(matchId, seatId);
      const existing = this.locks.get(key);
      if (!existing) continue;
      if (userId && existing.userId !== userId) continue;
      this.locks.delete(key);
      released.push(existing);
    }
    return released;
  }

  private purgeExpired(): void {
    const now = Date.now();
    const expired: LockRecord[] = [];
    for (const [key, record] of this.locks.entries()) {
      if (record.expiresAt <= now) {
        this.locks.delete(key);
        expired.push(record);
      }
    }
    if (expired.length > 0) {
      this.onExpired?.(expired);
    }
  }
}
