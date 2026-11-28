import dotenv from 'dotenv';

dotenv.config();

export const env = {
  port: Number(process.env.PORT ?? 3000),
  lockTtlSeconds: Number(process.env.LOCK_TTL_SECONDS ?? 600),
  maxSeatsPerOrder: Number(process.env.MAX_SEATS_PER_ORDER ?? 4),
  corsOrigin: process.env.CORS_ORIGIN ?? '*',
} as const;
