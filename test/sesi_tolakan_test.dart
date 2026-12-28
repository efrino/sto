import 'package:flutter_test/flutter_test.dart';
import 'package:sto_prep/data/remote/api_client.dart';
import 'package:sto_prep/state/session_provider.dart';

/// Kapan pemeriksaan sesi berkala boleh mengeluarkan orang.
///
/// Kejadian nyata: dua admin di HP pribadi (jaringan seluler, lewat CDN)
/// terlempar keluar berulang-ulang - padahal server tidak pernah menolak
/// mereka. Yang menolak adalah sesuatu di antara HP dan server, dan aplikasi
/// menyamakan 403 apa pun dengan "sesi tidak sah".
void main() {
  ApiException dariSto(int kode, String pesan) => ApiException(
        pesan,
        statusCode: kode,
        body: {'status': 'failed', 'message': pesan},
      );

  group('Penolakan sesi yang sah', () {
    test('NIK terpasang di perangkat lain (403 dari API STO)', () {
      expect(
        tolakanSesiDariServer(
          dariSto(403, 'Anda tidak terdaftar di perangkat ini'),
        ),
        isTrue,
      );
    });

    test('NIK sudah dihapus admin (404 dari API STO)', () {
      expect(
        tolakanSesiDariServer(dariSto(404, 'NIK "X.1" tidak terdaftar')),
        isTrue,
      );
    });
  });

  group('Token admin habis', () {
    test('401 berAMPLOP yang minta PIN/token = sesi harus login ulang', () {
      // Token 12 jam kedaluwarsa, atau dicabut login di perangkat lain.
      expect(
        tolakanSesiDariServer(ApiException(
          'Akun admin ini dilindungi PIN. Masukkan PIN.',
          statusCode: 401,
          body: {'status': 'failed', 'pin_diperlukan': 1},
        )),
        isTrue,
      );
      expect(
        tolakanSesiDariServer(ApiException(
          'Sesi admin tidak sah atau sudah berakhir.',
          statusCode: 401,
          body: {'status': 'failed', 'token_diperlukan': 1},
        )),
        isTrue,
      );
    });
  });

  group('Yang BUKAN penolakan sesi', () {
    test('403 telanjang tanpa amplop JSON - proxy/CDN/captive portal', () {
      // Inilah yang menerbangkan admin dari HP-nya.
      final e = ApiException(
        'Akses ditolak (HTTP 403). Anda tidak memiliki izin.',
        statusCode: 403,
      );
      expect(tolakanSesiDariServer(e), isFalse);
    });

    test('teks "akses ditolak" dari terjemahan 401 tanpa amplop', () {
      final e = ApiException(
        'Sesi login telah berakhir atau akses ditolak. Silakan login kembali.',
        statusCode: 401,
      );
      expect(tolakanSesiDariServer(e), isFalse);
    });

    test('kegagalan jaringan', () {
      expect(
        tolakanSesiDariServer(
          ApiException('Server tidak terjangkau. Periksa sambungan jaringan.'),
        ),
        isFalse,
      );
    });

    test('server sibuk (5xx) walau berbentuk JSON', () {
      expect(
        tolakanSesiDariServer(dariSto(500, 'Gagal membaca data user')),
        isFalse,
      );
    });

    test('403 dari API STO untuk sebab LAIN - mis. pencetakan ditutup', () {
      // Bukan soal sesi: jangan sampai admin yang menutup pencetakan justru
      // terlempar keluar oleh keputusannya sendiri.
      final e = ApiException(
        'Untuk saat ini belum boleh print.',
        statusCode: 403,
        body: {'status': 'failed', 'message': 'Untuk saat ini belum boleh print.', 'allow_print': 0},
      );
      expect(tolakanSesiDariServer(e), isFalse);
    });
  });
}
