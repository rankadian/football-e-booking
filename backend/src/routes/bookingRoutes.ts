import { Router, Request, Response, NextFunction } from 'express';
import { BookingService, ServiceError } from '../services/bookingService';
import { PaymentMethod } from '../models/stadium.types';
import { SeatLockStore } from '../stores/seatLockStore';
import { WsGateway } from '../sockets/wsGateway';
import { env } from '../config/env';

export function createBookingRouter(
  bookingService: BookingService,
  lockStore: SeatLockStore,
  wsGateway: WsGateway
): Router {
  const router = Router();

  const handleError = (err: unknown, _req: Request, res: Response, _next: NextFunction) => {
    if (err instanceof ServiceError) {
      res.status(err.statusCode).json({ error: err.message });
      return;
    }
    console.error('[API Error]', err);
    res.status(500).json({ error: 'Terjadi kesalahan internal pada server.' });
  };

  router.get('/health', (_req, res) => {
    res.json({
      status: 'ok',
      service: 'stadium-seat-3d-backend',
      lockTtlSeconds: env.lockTtlSeconds,
      activeLocks: lockStore.getAllActiveCount(),
      wsClients: wsGateway.clientCount,
    });
  });

  router.get('/stadium/matches', (_req, res, next) => {
    try {
      res.json({ matches: bookingService.listMatches() });
    } catch (err) {
      next(err);
    }
  });

  router.get('/stadium/match', (req, res, next) => {
    try {
      const matchId = typeof req.query.matchId === 'string' ? req.query.matchId : undefined;
      res.json(bookingService.getMatchOverview(matchId));
    } catch (err) {
      next(err);
    }
  });

  router.get('/stadium/stands/:standId/seats', (req, res, next) => {
    try {
      const standId = String(req.params.standId);
      const userId = typeof req.query.userId === 'string' ? req.query.userId : undefined;
      const matchId = typeof req.query.matchId === 'string' ? req.query.matchId : undefined;
      const stand = bookingService.getStand(standId, matchId);
      const seats = bookingService.getSeatsForStand(standId, userId, matchId);
      res.json({ stand, seats });
    } catch (err) {
      next(err);
    }
  });

  router.post('/seats/lock', (req, res, next) => {
    try {
      const body = req.body as {
        matchId?: string;
        seatId?: string;
        seatIds?: string[];
        userId?: string;
      };
      const userId = body.userId?.trim();
      if (!userId) {
        throw new ServiceError(400, 'Field "userId" wajib diisi.');
      }
      const seatIds = Array.isArray(body.seatIds)
        ? body.seatIds
        : body.seatId
          ? [body.seatId]
          : [];
      const result = bookingService.lockSeats(seatIds, userId, body.matchId);
      res.json(result);
    } catch (err) {
      next(err);
    }
  });

  router.post('/seats/unlock', (req, res, next) => {
    try {
      const body = req.body as {
        matchId?: string;
        seatId?: string;
        seatIds?: string[];
        userId?: string;
      };
      const userId = body.userId?.trim();
      if (!userId) {
        throw new ServiceError(400, 'Field "userId" wajib diisi.');
      }
      const seatIds = Array.isArray(body.seatIds)
        ? body.seatIds
        : body.seatId
          ? [body.seatId]
          : [];
      const result = bookingService.unlockSeats(seatIds, userId, body.matchId);
      res.json(result);
    } catch (err) {
      next(err);
    }
  });

  router.post('/seats/find-adjacent', (req, res, next) => {
    try {
      const body = req.body as {
        matchId?: string;
        standId?: string;
        count?: number;
        userId?: string;
      };
      if (!body.standId || !body.userId) {
        throw new ServiceError(400, 'Field "standId" dan "userId" wajib diisi.');
      }
      const result = bookingService.findAndLockAdjacent(
        body.standId,
        Number(body.count ?? 2),
        body.userId.trim(),
        body.matchId
      );
      res.json(result);
    } catch (err) {
      next(err);
    }
  });

  router.get('/stadium/promos', (_req, res) => {
    res.json({ promos: bookingService.listPromos() });
  });

  router.get('/stadium/addons', (_req, res) => {
    res.json({ addOns: bookingService.listAddOns() });
  });

  router.post('/promo/validate', (req, res, next) => {
    try {
      const body = req.body as { code?: string; subtotalIdr?: number };
      const promo = bookingService.validatePromo(
        String(body.code ?? ''),
        Number(body.subtotalIdr ?? 0)
      );
      res.json({ promo });
    } catch (err) {
      next(err);
    }
  });

  router.post('/checkout', (req, res, next) => {
    try {
      const body = req.body as {
        matchId?: string;
        seatIds?: string[];
        userId?: string;
        customerName?: string;
        customerIdentityNumber?: string;
        customerPhoneOrEmail?: string;
        paymentMethod?: PaymentMethod;
        promoCode?: string;
        autoConfirm?: boolean;
        addOns?: Array<{ id: string; quantity: number }>;
      };
      if (!body.userId?.trim()) {
        throw new ServiceError(400, 'Field "userId" wajib diisi.');
      }
      const order = bookingService.checkout({
        matchId: body.matchId,
        seatIds: Array.isArray(body.seatIds) ? body.seatIds : [],
        userId: body.userId.trim(),
        customerName: body.customerName,
        customerIdentityNumber: body.customerIdentityNumber,
        customerPhoneOrEmail: body.customerPhoneOrEmail,
        paymentMethod: body.paymentMethod,
        promoCode: body.promoCode,
        autoConfirm: body.autoConfirm,
        addOns: Array.isArray(body.addOns) ? body.addOns : undefined,
      });
      res.status(201).json({ order });
    } catch (err) {
      next(err);
    }
  });

  router.post('/orders/:bookingCode/confirm-payment', (req, res, next) => {
    try {
      const body = (req.body ?? {}) as { userId?: string };
      const order = bookingService.confirmOrderPayment(
        String(req.params.bookingCode),
        body.userId?.trim()
      );
      res.json({ order });
    } catch (err) {
      next(err);
    }
  });

  router.post('/orders/:bookingCode/cancel', (req, res, next) => {
    try {
      const body = (req.body ?? {}) as { userId?: string };
      const order = bookingService.cancelPendingOrder(
        String(req.params.bookingCode),
        body.userId?.trim()
      );
      res.json({ order });
    } catch (err) {
      next(err);
    }
  });

  router.post('/orders/:bookingCode/refund', (req, res, next) => {
    try {
      const body = (req.body ?? {}) as { userId?: string };
      const order = bookingService.refundPaidOrder(
        String(req.params.bookingCode),
        body.userId?.trim()
      );
      res.json({ order });
    } catch (err) {
      next(err);
    }
  });

  router.post('/orders/:bookingCode/transfer', (req, res, next) => {
    try {
      const body = (req.body ?? {}) as {
        userId?: string;
        newCustomerName?: string;
        newIdentityNumber?: string;
        newPhoneOrEmail?: string;
      };
      const order = bookingService.transferOrderHolder({
        bookingCode: String(req.params.bookingCode),
        userId: body.userId?.trim(),
        newCustomerName: String(body.newCustomerName ?? ''),
        newIdentityNumber: String(body.newIdentityNumber ?? ''),
        newPhoneOrEmail: String(body.newPhoneOrEmail ?? ''),
      });
      res.json({ order });
    } catch (err) {
      next(err);
    }
  });

  router.get('/orders', (req, res, next) => {
    try {
      const userId = typeof req.query.userId === 'string' ? req.query.userId : undefined;
      res.json({ orders: bookingService.listOrders(userId) });
    } catch (err) {
      next(err);
    }
  });

  router.post('/orders/verify-qr', (req, res, next) => {
    try {
      const body = req.body as {
        codeOrPayload?: string;
        qrPayload?: string;
        code?: string;
        dryRun?: boolean;
      };
      const raw = body.codeOrPayload ?? body.qrPayload ?? body.code ?? '';
      res.json(bookingService.verifyAndCheckIn(String(raw), Boolean(body.dryRun)));
    } catch (err) {
      next(err);
    }
  });

  router.post('/orders/:bookingCode/check-in', (req, res, next) => {
    try {
      res.json(bookingService.verifyAndCheckIn(String(req.params.bookingCode), false));
    } catch (err) {
      next(err);
    }
  });

  router.get('/orders/:bookingCode', (req, res, next) => {
    try {
      const order = bookingService.getOrder(String(req.params.bookingCode));
      res.json({ order });
    } catch (err) {
      next(err);
    }
  });

  router.get('/simulator/status', (_req, res) => {
    res.json({ simulator: bookingService.getCrowdSimulatorStatus() });
  });

  router.post('/simulator/start', (req, res, next) => {
    try {
      const body = (req.body ?? {}) as { matchId?: string; intervalMs?: number };
      const simulator = bookingService.startCrowdSimulator({
        matchId: body.matchId,
        intervalMs: body.intervalMs,
      });
      res.json({ simulator });
    } catch (err) {
      next(err);
    }
  });

  router.post('/simulator/stop', (_req, res) => {
    const simulator = bookingService.stopCrowdSimulator();
    res.json({ simulator });
  });

  router.post('/simulator/burst', (req, res, next) => {
    try {
      const body = (req.body ?? {}) as { matchId?: string; count?: number };
      const result = bookingService.triggerCrowdBurst({
        matchId: body.matchId,
        count: body.count,
      });
      res.json(result);
    } catch (err) {
      next(err);
    }
  });

  router.use(handleError);
  return router;
}
