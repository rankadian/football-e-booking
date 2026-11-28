import { WebSocket, WebSocketServer } from 'ws';
import type { Server as HttpServer } from 'http';
import { SeatWsEvent } from '../models/stadium.types';
import { env } from '../config/env';

export class WsGateway {
  private wss: WebSocketServer | null = null;

  attach(server: HttpServer): void {
    this.wss = new WebSocketServer({ server, path: '/ws' });

    this.wss.on('connection', (socket) => {
      const hello: SeatWsEvent = {
        type: 'CONNECTED',
        timestamp: new Date().toISOString(),
        lockTtlSeconds: env.lockTtlSeconds,
      };
      socket.send(JSON.stringify(hello));
    });
  }

  get clientCount(): number {
    if (!this.wss) return 0;
    let count = 0;
    for (const client of this.wss.clients) {
      if (client.readyState === WebSocket.OPEN) {
        count++;
      }
    }
    return count;
  }

  broadcast(event: SeatWsEvent): void {
    if (!this.wss) return;
    const payload = JSON.stringify(event);
    for (const client of this.wss.clients) {
      if (client.readyState === WebSocket.OPEN) {
        client.send(payload);
      }
    }
  }

  close(): void {
    this.wss?.close();
  }
}
