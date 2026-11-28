# Stadium Seat 3D POV — TypeScript Backend (`backend/`)

Backend API service & real-time WebSocket gateway menggunakan **Node.js + TypeScript + Express + ws**, lengkap dengan **Seat Lock TTL Store (10 menit)** untuk mencegah *double booking*.

## Menjalankan Server (Development)

```bash
cd backend
npm install
npm run dev
```

Server berjalan di:
- **REST API**: `http://localhost:3000/api/v1`
- **WebSocket**: `ws://localhost:3000/ws`

## Endpoint Utama

| Method | Endpoint | Fungsi |
| :--- | :--- | :--- |
| `GET` | `/api/v1/health` | Status server, jumlah lock aktif, & client WebSocket |
| `GET` | `/api/v1/stadium/match` | Info pertandingan & ringkasan seluruh tribun |
| `GET` | `/api/v1/stadium/stands/:standId/seats?userId=...` | Daftar kursi + koordinat 3D & status lock live |
| `POST` | `/api/v1/seats/lock` | Kunci kursi selama 10 menit (`{ seatIds, userId }`) |
| `POST` | `/api/v1/seats/unlock` | Lepas kunci kursi (`{ seatIds, userId }`) |
| `POST` | `/api/v1/seats/find-adjacent` | Cari & kunci kursi bersebelahan (`{ standId, count, userId }`) |
| `POST` | `/api/v1/checkout` | Konfirmasi pembelian & terbitkan E-Ticket (`{ seatIds, userId, customerName }`) |
| `GET` | `/api/v1/orders/:bookingCode` | Ambil detail E-Ticket berdasarkan kode booking |
