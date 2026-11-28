import http from 'http';
import express from 'express';
import cors from 'cors';
import { env } from './config/env';
import { SeatLockStore } from './stores/seatLockStore';
import { WsGateway } from './sockets/wsGateway';
import { BookingService } from './services/bookingService';
import { createBookingRouter } from './routes/bookingRoutes';

const app = express();
const server = http.createServer(app);

app.use(
  cors({
    origin: env.corsOrigin === '*' ? true : env.corsOrigin.split(','),
  })
);
app.use(express.json());

const lockStore = new SeatLockStore(env.lockTtlSeconds);
const wsGateway = new WsGateway();
wsGateway.attach(server);

const bookingService = new BookingService(lockStore, wsGateway);
app.use('/api/v1', createBookingRouter(bookingService, lockStore, wsGateway));

server.listen(env.port, () => {
  console.log(`[Stadium Backend] REST API  : http://localhost:${env.port}/api/v1/health`);
  console.log(`[Stadium Backend] WebSocket : ws://localhost:${env.port}/ws`);
});

function shutdown() {
  bookingService.stopCrowdSimulator();
  lockStore.stopExpiryWatcher();
  wsGateway.close();
  server.close(() => process.exit(0));
}

process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
