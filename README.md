# Kasir Matcha Boy

Aplikasi kasir offline satu perangkat untuk usaha Matcha Boy, dibuat dengan
Flutter dan Dart.

Tampilan dan alur aplikasi berada di `lib/main.dart`. Model, akses SQLite,
dan penyimpanan PIN berada di `lib/sqlite.dart`.

## Fitur

- Mengelola nama menu, harga, dan stok.
- Mencatat transaksi dengan pemeriksaan serta pengurangan stok otomatis.
- Melihat daftar transaksi hari ini dan rincian item per transaksi.
- Melihat ringkasan penjualan harian dan bulanan.
- Menutup kasir harian menggunakan PIN empat angka.
- Menyimpan menu, transaksi, dan laporan secara lokal menggunakan SQLite.
- Menyimpan PIN pada penyimpanan aman perangkat.

Saat kasir ditutup, rincian transaksi hari itu dihapus setelah total dan jumlah
transaksi disimpan sebagai ringkasan penutupan. Laporan harian dan bulanan tetap
menghitung ringkasan tersebut.

## Menjalankan

Pastikan Flutter SDK tersedia, lalu jalankan:

```shell
flutter pub get
flutter run
```

Validasi:

```shell
flutter analyze
flutter test
```
