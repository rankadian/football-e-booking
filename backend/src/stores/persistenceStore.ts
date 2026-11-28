import fs from 'fs';
import path from 'path';
import { OrderTicket } from '../models/stadium.types';

export interface PersistedStadiumSnapshot {
  version: 1;
  soldSeatIdsByMatch: Record<string, string[]>;
  orders: OrderTicket[];
}

/**
 * Atomic disk-backed JSON repository storing sold seats, orders, payment statuses,
 * and Gate QR check-in history so state survives backend restarts without native DB dependencies.
 */
export class StadiumPersistenceStore {
  private readonly filePath: string;

  constructor(customPath?: string) {
    this.filePath =
      customPath ?? path.resolve(process.cwd(), 'data', 'stadium-state.json');
  }

  load(): PersistedStadiumSnapshot | null {
    try {
      if (!fs.existsSync(this.filePath)) {
        return null;
      }
      const raw = fs.readFileSync(this.filePath, 'utf8');
      if (!raw.trim()) return null;
      const parsed = JSON.parse(raw) as Partial<PersistedStadiumSnapshot>;
      if (
        !parsed ||
        typeof parsed !== 'object' ||
        !Array.isArray(parsed.orders)
      ) {
        return null;
      }
      return {
        version: 1,
        soldSeatIdsByMatch:
          parsed.soldSeatIdsByMatch &&
          typeof parsed.soldSeatIdsByMatch === 'object'
            ? parsed.soldSeatIdsByMatch
            : {},
        orders: parsed.orders,
      };
    } catch (err) {
      console.warn('[Persistence] Gagal memuat snapshot, menggunakan seed:', err);
      return null;
    }
  }

  save(snapshot: PersistedStadiumSnapshot): void {
    try {
      const dir = path.dirname(this.filePath);
      if (!fs.existsSync(dir)) {
        fs.mkdirSync(dir, { recursive: true });
      }
      const tmpPath = `${this.filePath}.tmp`;
      fs.writeFileSync(tmpPath, JSON.stringify(snapshot, null, 2), 'utf8');
      fs.renameSync(tmpPath, this.filePath);
    } catch (err) {
      console.warn('[Persistence] Gagal menyimpan snapshot:', err);
    }
  }
}
