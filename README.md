# Parkiran

Aplikasi HP untuk melihat lantai dan slot parkir mall yang masih kosong, reservasi slot, dan (untuk staf) memindai QR di gerbang serta menangani laporan. Pengunjung dan staf memakai aplikasi Flutter; web hanya untuk dashboard admin. Status slot berasal dari sensor ultrasonik di atas tiap slot. Data awal: 3 lantai, 24.000 slot mobil (8.000 per lantai), dibagi ke zona berisi 60 slot (satu blok denah).

- Backend (API) + dashboard admin web: Laravel (folder ini)
- Realtime: Laravel Reverb (WebSocket, protokol Pusher)
- Aplikasi HP pengunjung dan staf: Flutter, di folder [`mobile/`](mobile/README.md)

## Cara kerja

1. Gateway di tiap lantai mengirim pembacaan sensor ke `POST /api/sensor-readings`, maksimal 500 pembacaan per permintaan.
2. Jarak di bawah `PARKIR_OCCUPIED_THRESHOLD_CM` (default 150 cm) berarti ada mobil, jadi slot terisi.
3. Hanya slot yang statusnya berubah yang disiarkan lewat Reverb, beserta ringkasan lantainya.
4. Sensor yang tidak melapor lebih dari `PARKIR_STALE_AFTER_SECONDS` (default 300 detik) ditampilkan "tidak diketahui", bukan "kosong". Perintah terjadwal `parkir:broadcast-summaries` menyiarkan ulang ringkasan tiap menit untuk menangkap perubahan ini.
5. Web dan mobile: daftar lantai, lalu pilih lantai untuk melihat zona dan tiap slot. Keduanya juga memuat ulang data penuh tiap 60 detik sebagai cadangan.

## Menjalankan secara lokal

Yang perlu terpasang: PHP 8.3+ (dengan ekstensi `pdo_sqlite`), Composer, dan Node.js (dipakai `composer dev` untuk menjalankan beberapa proses sekaligus).

```bash
composer setup   # sekali saja: .env, kunci, database SQLite, 24.000 slot, akun admin
composer dev     # web + Reverb (realtime) + scheduler + simulator sensor
```

`composer setup` mencetak email dan kata sandi admin. Lupa kata sandi? Jalankan `php artisan parkir:make-admin admin@parkiran.test` untuk mengaturnya ulang.

Lalu buka:

- http://localhost:8000/admin: dashboard admin (sensor offline, laporan pendapatan). Alamat `/` diarahkan ke sini.
- Aplikasi pengunjung dan staf: jalankan aplikasi Flutter di [`mobile/`](mobile/README.md).

Hentikan dengan Ctrl+C. Tanpa Node.js, jalankan empat proses ini di terminal terpisah:

```bash
php artisan serve
php artisan reverb:start
php artisan schedule:work
php artisan parkir:simulate
```

Perintah lain:

```bash
php artisan parkir:install --fresh   # hapus semua data lalu isi ulang 24.000 slot
php artisan test
```

## Reservasi slot

1. Pengunjung mengetuk slot hijau, mengisi nama dan plat nomor. Slot langsung ditahan (tampil biru) selama `PARKIR_RESERVATION_PAYMENT_MINUTES` (default 15 menit) sambil menunggu pembayaran.
2. Biaya admin `PARKIR_RESERVATION_FEE` (default Rp10.000) dibayar. **Pembayaran masih simulasi**: tombol "Bayar" langsung menandai lunas. Payment gateway (misalnya Midtrans) cukup memanggil `ReservationService::pay()` setelah transaksi sukses.
3. Setelah dibayar, pengunjung mendapat QR berisi kode reservasi. QR berlaku `PARKIR_RESERVATION_VALID_MINUTES` (default 120 menit). Jika belum di-scan di gerbang masuk sebelum itu, reservasi hangus dan biaya tidak dikembalikan.
4. Petugas membuka `/admin/gerbang` (perlu login admin atau petugas gerbang). Scanner QR USB mengetik kode lalu Enter; kode juga bisa diketik manual. Scan di **gerbang masuk** memulai jam parkir. Slot masih ditahan `PARKIR_RESERVATION_DRIVE_IN_MINUTES` (default 15 menit) selama pengemudi menuju slotnya. Scan di **gerbang keluar** menghentikan jam parkir dan menampilkan durasinya (dibulatkan ke atas per jam).
5. Perintah terjadwal `parkir:expire-reservations` (tiap menit) menandai reservasi yang hangus dan melepas slotnya. Jika sensor mendeteksi mobil di slot yang direservasi, slot tetap tampil terisi. Jika sensor slot yang direservasi mati, slot tetap ditahan dan tidak pernah dianggap kosong.

Aturan tambahan:

- **1 orang 1 mobil.** Satu plat nomor hanya boleh punya satu reservasi aktif (belum dibayar, menunggu masuk, atau sedang parkir). Penulisan plat diseragamkan, jadi `b1234xyz` dan `B 1234 XYZ` dianggap sama. Reservasi kedua ditolak (API: 409). Browser yang membuat reservasi pertama diarahkan ke tiketnya; kode dan QR tidak pernah ditunjukkan ke orang lain yang mengetik plat yang sama.
- **Batal dan refund.** Reservasi bisa dibatalkan sebelum masuk gerbang; slotnya langsung dilepas. Batal dalam `PARKIR_RESERVATION_REFUND_MINUTES` (default 5 menit) setelah bayar = biaya admin dikembalikan penuh. Lewat dari itu tidak dikembalikan. Refund masih simulasi, sama seperti pembayarannya, dan laporan pendapatan sudah dikurangi refund.
- **QR sekali masuk.** Scan kedua di gerbang masuk ditolak dengan pesan "QR sudah dipakai" beserta jam masuk pertama.
- **Lapor ke security.** Dari layar tiket di aplikasi (dibayar atau sedang parkir) pengunjung bisa melapor: slot ditempati mobil lain, terhalang barang, atau lainnya. Jika ditempati mobil lain, slot kosong terdekat di lantai yang sama (zona yang sama dulu) langsung ditahan sebagai pengganti dan QR tetap sama.

Reservasi yang dibuat di satu HP bisa dibuka lagi lewat ikon tiket di daftar lantai. Layar reservasi menampilkan hitung mundur sampai batas bayar atau batas masuk, lalu lama parkir setelah masuk.

Petugas gerbang memindai QR dengan kamera HP di aplikasi (menu ⋮ → **Masuk sebagai staf**). Halaman web `/admin/gerbang` tetap ada sebagai cadangan, misalnya untuk scanner USB di pos; di sana kamera browser hanya jalan di `https://` atau `localhost`.

Ringkasan reservasi dan pendapatan biaya admin per hari ada di `/admin/laporan`.

## Akun staf

Ada tiga peran. Petugas gerbang dan security bekerja dari aplikasi HP (menu ⋮ → **Masuk sebagai staf**, pakai email dan kata sandi akunnya). Sesi tersimpan terenkripsi di HP sampai staf menekan Keluar. Admin juga bisa masuk ke web lewat `/admin/login`.

| Peran | Di aplikasi HP | Buat akun |
| --- | --- | --- |
| Admin | Tab Gerbang dan Laporan; di web juga status sensor dan laporan pendapatan | `php artisan parkir:make-admin admin@mall.test` |
| Petugas gerbang | Pindai QR masuk/keluar: hijau = buka palang, merah = jangan buka | `php artisan parkir:make-admin gerbang@mall.test --role=petugas --name="Andi"` |
| Security | Laporan pengunjung, tombol Tangani dan Tandai selesai | `php artisan parkir:make-admin satpam@mall.test --role=security --name="Budi"` |

Akun yang dibuat sebelum ada peran otomatis menjadi admin.

## Denah

Denah lantai dari pengelola (sama di tiap lantai) adalah satu **blok berisi 60 slot** di antara 8 kolom tiang. Baris atas berisi 7 bay × 3 slot, pulau tengah 6 bay × 3 slot (kolom 2-7), dan baris bawah 7 bay × 3 slot dengan CORE (lift/tangga) di kolom 8. Blok ini diulang di tiap lantai: satu zona (A, B, C, ...) = satu blok, dengan 8.000 slot per lantai (total 24.000, 134 blok per lantai; blok terakhir tidak penuh).

Susunannya ada di `config/parkir.php` → `map` dan disediakan untuk aplikasi mobile lewat `GET /api/floor-plan`. Slot dinomori kiri ke kanan, atas ke bawah: A001-A021 baris atas, A022-A039 pulau tengah, A040-A060 baris bawah.

Data lama (zona 100 slot) bisa disesuaikan dengan `php artisan db:seed`: slot yang tidak ada lagi di susunan baru dihapus beserta reservasinya.

## Tarif parkir

Saat QR di-scan di gerbang keluar, biaya parkir dihitung `PARKIR_HOURLY_RATE` (default Rp5.000) × jumlah jam (dibulatkan ke atas, minimal 1 jam) dan disimpan di reservasi, jadi perubahan tarif nanti tidak mengubah riwayat. Selama mobil masih parkir, halaman reservasi menampilkan perkiraan biaya sejauh ini. Pembayaran (biaya admin maupun parkir) masih simulasi.

## API

| Metode | Path | Keterangan |
| --- | --- | --- |
| GET | `/api/floors` | Ringkasan tiap lantai: total, kosong, terisi, direservasi, tidak diketahui |
| GET | `/api/floors/{id}` | Ringkasan lantai dan per zona |
| GET | `/api/floors/{id}/slots?zone=A` | Status slot di lantai, bisa disaring per zona |
| GET | `/api/floor-plan` | Denah satu blok (kolom, bay, CORE) untuk menggambar zona |
| GET | `/api/realtime` | Alamat WebSocket Reverb untuk klien |
| POST | `/api/reservations` | Buat reservasi: `slot_id`, `name`, `plate_number`. Balas 409 jika slot tidak tersedia atau plat sudah punya reservasi aktif |
| GET | `/api/reservations/{kode}` | Status reservasi, batas waktu, lama parkir, dan `qr_svg_url` |
| POST | `/api/reservations/{kode}/pay` | Bayar biaya admin (simulasi) |
| POST | `/api/reservations/{kode}/cancel` | Batalkan sebelum masuk gerbang; `refund_amount` terisi jika dalam 5 menit setelah bayar |
| POST | `/api/reservations/{kode}/reports` | Lapor ke security: `type` (`occupied`, `blocked`, `other`) dan `note` opsional. Balasan berisi laporan dan reservasi terbaru (slot bisa sudah pindah ke pengganti) |
| GET | `/api/reservations/{kode}/qr.svg` | Gambar QR tiket |
| POST | `/api/sensor-readings` | Untuk gateway sensor, wajib header `X-Sensor-Token` |

API staf (aplikasi HP). Semua kecuali login wajib header `Authorization: Bearer {token}`. Satu akun satu token: masuk di HP baru mengeluarkan HP lama.

| Metode | Alamat | Peran | Keterangan |
| --- | --- | --- | --- |
| POST | `/api/staff/login` | semua | `email`, `password`. Balas `token` dan data akun; 422 jika salah. Maksimal 5 kali per menit |
| GET | `/api/staff/me` | semua | Data akun; 401 jika token tidak berlaku |
| POST | `/api/staff/logout` | semua | Cabut token |
| POST | `/api/staff/gate/scan` | admin, petugas | `code`, `direction` (`masuk`/`keluar`). 200 = buka palang, 409 = tolak (pesan di `message`) |
| GET | `/api/staff/reports` | admin, security | Laporan `open` (baru dulu) dan 20 `done` terakhir, lengkap dengan plat pelapor |
| POST | `/api/staff/reports/{id}/handle` | admin, security | Tandai sedang ditangani |
| POST | `/api/staff/reports/{id}/resolve` | admin, security | Tandai selesai |

Contoh kiriman gateway:

```json
{
  "readings": [
    { "sensor_id": "US-P1-A001", "distance_cm": 82, "measured_at": "2026-10-24T08:50:00+07:00" },
    { "sensor_id": "US-P1-A002", "distance_cm": 255 }
  ]
}
```

Balasan berisi jumlah pembacaan yang diterima (`accepted`), jumlah slot yang berubah status (`changed`), dan `unknown_sensors` (ID sensor yang belum terdaftar ke slot mana pun).

## Event realtime

| Channel | Event | Isi |
| --- | --- | --- |
| `floors` | `floor.summary` | Ringkasan satu lantai |
| `floor.{id}` | `floor.summary` | Ringkasan lantai itu |
| `floor.{id}` | `slots.changed` | Daftar slot yang berubah (`id`, `code`, `zone`, `status`), maksimal 100 per pesan |

## Belum dikerjakan

- Login pengunjung dengan OTP nomor HP (riwayat dan tiket masih tersimpan per HP).

- Payment gateway sungguhan untuk biaya admin reservasi.
- Penyesuaian kode slot dan ID sensor dengan instalasi asli di mall (susunan blok sudah mengikuti denah asli).
- Notifikasi push ("lantai hampir penuh") di aplikasi mobile.
