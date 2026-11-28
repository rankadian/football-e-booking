# Stadium Seat 3D POV — Monorepo (`frontend/` & `backend/`)

Aplikasi pemesanan tiket kursi stadion sepak bola dengan visualisasi **3D Stadium Bowl**, **3D Tiered Seat Selector**, dan **Interactive 360° Seat POV**, dipisah menjadi dua folder mandiri:

```text
anomali/
├── frontend/    # Aplikasi Mobile & Web Flutter (3D Stadium, Seat Grid, POV 360°, E-Ticket)
└── backend/     # API Service & WebSocket Gateway Node.js + TypeScript (Seat Locking TTL + Real-Time Sync)
```

---

## 1. Menjalankan Backend (`backend/`)

```bash
cd backend
npm install
npm run dev
```

Secara default server berjalan di `http://localhost:3000` (REST API) dan `ws://localhost:3000/ws` (WebSocket real-time).

---

## 2. Menjalankan Frontend Flutter (`frontend/`)

```bash
cd frontend
flutter --no-version-check pub get
flutter --no-version-check test
flutter --no-version-check run -d chrome
```
