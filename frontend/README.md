# Stadium Seat 3D POV — Flutter Frontend (`frontend/`)

Prototipe aplikasi mobile Flutter untuk pemesanan tempat duduk di stadion sepak bola dengan **visualisasi 3D stadion**, **pemilihan kursi 3D bertingkat**, dan **simulasi POV 3D 360°** dari masing-masing posisi kursi.

## Fitur Prototipe

1. **Interactive 3D Stadium Overview** (`Stadium3DOverview`):
   - Model 3D 2-tier lengkap dengan kanopi atap, sudut lengkung bowl, pin harga mengambang, dan 4 tribun (`VIP BARAT`, `TIMUR CAT 1`, `UTARA`, `SELATAN`).
   - Geser untuk memutar stadion 360°, zoom kontrol, dan tap langsung pada tribun/pin harga.
2. **Seat Matrix Grid** (`SeatMatrixGrid`):
   - Tampilan kursi 3D bertingkat (*3D Tier*) dan opsi *2D Grid*, dengan filter baris *Lower (A–D)* & *Upper (E–H)*.
   - Tap untuk memilih kursi (maksimal 4 kursi) atau tekan cepat **Bersebelahan (1–4)**.
3. **Interactive 3D Seat POV Viewer** (`SeatPov3DViewer`):
   - Proyeksi kamera 3D perspektif yang dihitung dinamis berdasarkan koordinat kursi `(x, y, z)` dalam ruang stadion FIFA (`105m x 68m`), lengkap dengan referensi skala pemain, kompas, mode Siang/Malam, dan Gyro/Parallax.
4. **Simulasi Seat Lock Timer & E-Ticket**:
   - Timer hitung mundur 10 menit otomatis aktif ketika kursi dipilih, serta penerbitan *Digital Pass* E-Ticket dengan QR code saat checkout.

## Cara Menjalankan

Pastikan kamu berada di dalam direktori `frontend/`:

```bash
cd frontend
flutter --no-version-check pub get
flutter --no-version-check run -d chrome
```

Untuk menjalankan unit & widget test:

```bash
cd frontend
flutter --no-version-check test
```
