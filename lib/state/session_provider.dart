import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/navigation/app_navigator.dart';
import '../data/models/app_user.dart';
import '../data/remote/api_client.dart';
import '../data/repositories/auth_repository.dart';

enum SessionStatus { unknown, loading, authenticated, unauthenticated }

/// Apakah [e] adalah keputusan server STO bahwa sesi ini tidak sah lagi?
///
/// Hanya balasan yang membawa amplop JSON milik API STO ([ApiException.body]
/// terisi) yang dipercaya - dan hanya dua sebab: NIK terpasang di perangkat
/// lain (403) atau NIK-nya sudah dihapus admin (404).
///
/// HTTP 403 telanjang TIDAK termasuk. Itu bisa datang dari apa saja di
/// antara HP dan server - proxy kantor, halaman tantangan CDN, captive portal
/// Wi-Fi - dan tidak satu pun berarti sesinya tidak sah. Dulu setiap 403
/// dianggap penolakan, dan admin yang memakai HP di jaringan seluler
/// terlempar keluar berulang-ulang tanpa ada yang mengubah apa pun di server.
bool tolakanSesiDariServer(ApiException e) {
  final amplop = e.body;
  if (amplop == null) return false;
  if ('${amplop['status'] ?? ''}' != 'failed') return false;

  final kode = e.statusCode;
  final pesan = '${amplop['message'] ?? ''}'.toLowerCase();

  if (kode == 403 && pesan.contains('tidak terdaftar di perangkat')) {
    return true;
  }
  if (kode == 404 && pesan.contains('tidak terdaftar')) return true;

  // Token sesi admin kedaluwarsa (12 jam) atau dicabut oleh login di
  // perangkat lain: server minta PIN lagi. Itu keputusan server STO sendiri,
  // berAMPLOP - bukan 401 telanjang dari perantara.
  if (kode == 401 &&
      ('${amplop['pin_diperlukan'] ?? 0}' == '1' ||
          '${amplop['token_diperlukan'] ?? 0}' == '1')) {
    return true;
  }

  return false;
}

class SessionProvider extends ChangeNotifier {
  SessionProvider(this._repository);

  final AuthRepository _repository;

  SessionStatus _status = SessionStatus.unknown;
  AppUser? _user;
  String? _error;
  String? _pesanKeluar;
  Timer? _pemeriksaBerkala;

  SessionStatus get status => _status;
  AppUser? get user => _user;
  String? get error => _error;
  String? get pesanKeluar => _pesanKeluar;
  bool get isBusy => _status == SessionStatus.loading;

  Future<void> bootstrap() async {
    final cached = await _repository.restoreSession();
    _user = cached;
    _status = cached == null
        ? SessionStatus.unauthenticated
        : SessionStatus.authenticated;
    if (_status == SessionStatus.authenticated) {
      _mulaiPemeriksaanBerkala();
    }
    notifyListeners();
  }

  void _mulaiPemeriksaanBerkala() {
    _pemeriksaBerkala?.cancel();
    // Periksa status sesi ke server setiap 15 detik untuk memastikan NIK tidak login di perangkat lain
    _pemeriksaBerkala = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_status == SessionStatus.authenticated) {
        refresh();
      }
    });
  }

  void _hentikanPemeriksaanBerkala() {
    _pemeriksaBerkala?.cancel();
    _pemeriksaBerkala = null;
  }

  /// Menyegarkan identitas user yang sedang login dari server.
  ///
  /// Dipanggil secara berkala, saat kembali ke Home, dan setelah admin menyunting akun,
  /// supaya perubahan izin/area langsung berlaku dan klaim perangkat lain segera terdeteksi.
  /// Penjaga supaya layar ganti PIN tidak ditumpuk berkali-kali oleh
  /// penyegaran 15 detik selama admin masih mengetik di sana.
  bool _sedangDiLayarPin = false;

  /// Berapa kali berturut-turut server STO menolak sesi ini.
  ///
  /// Satu penolakan saja belum cukup untuk mengeluarkan orang: di jaringan
  /// seluler, satu balasan aneh dari perantara (proxy, CDN, captive portal)
  /// bisa lewat sesekali. Dua kali berturut-turut, 15 detik terpisah, baru
  /// bisa dipercaya sebagai keputusan server.
  int _penolakanBeruntun = 0;

  Future<void> refresh() async {
    if (_status != SessionStatus.authenticated) return;
    try {
      final segar = await _repository.refreshSession();
      if (segar == null) return;
      _penolakanBeruntun = 0;
      _user = segar;
      notifyListeners();

      // PIN pemberian orang lain yang belum diganti: diantar ke layar ganti
      // PIN sekarang juga. Tanpa ini, menutup dan membuka ulang aplikasi
      // cukup untuk melewati kewajiban itu.
      if (_repository.pinHarusGanti) {
        final nav = AppNavigator.key.currentState;
        if (nav != null && !_sedangDiLayarPin) {
          _sedangDiLayarPin = true;
          nav.pushNamed('/settings/pin-admin', arguments: 'wajib').then((_) {
            _sedangDiLayarPin = false;
          });
        }
      }
    } on ApiException catch (e) {
      if (!tolakanSesiDariServer(e)) {
        // Bukan keputusan server STO - jaringan, proxy, atau server sibuk.
        // Sesi yang ada dipertahankan.
        return;
      }
      _penolakanBeruntun++;
      if (_penolakanBeruntun < 2) return;

      _penolakanBeruntun = 0;
      _pesanKeluar = 'Sesi Anda telah berakhir. Silahkan login kembali.';
      await logout();
      AppNavigator.key.currentState?.pushNamedAndRemoveUntil('/login', (_) => false);
    } catch (_) {
      // Jaringan bermasalah - pakai sesi yang ada.
    }
  }

  /// Terisi sekali setelah login yang memindahkan pemasangan perangkat.
  String? catatanPindahPerangkat;

  Future<bool> login(String nik, {String? password}) async {
    _status = SessionStatus.loading;
    _error = null;
    _pesanKeluar = null;
    _pinDiperlukan = false;
    notifyListeners();
    try {
      _user = await _repository.login(nik, password: password);
      _status = SessionStatus.authenticated;
      _mulaiPemeriksaanBerkala();
      // Bukan galat: kabar bahwa pemasangan perangkat baru saja berpindah
      // ke perangkat ini. Layar login yang menampilkannya.
      catatanPindahPerangkat = _repository.catatanPindahPerangkat;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      // Server minta PIN: bukan kegagalan, melainkan langkah berikutnya.
      // Layar login membuka kolom PIN-nya, dan operator biasa tidak pernah
      // melihat kolom itu karena server tidak pernah memintanya dari mereka.
      _pinDiperlukan = e.statusCode == 401 &&
          '${e.body?['pin_diperlukan'] ?? 0}' == '1';
      _error = _pinDiperlukan ? null : e.toString();
      _status = SessionStatus.unauthenticated;
      _hentikanPemeriksaanBerkala();
      notifyListeners();
      return false;
    } catch (e) {
      _error = e.toString();
      _status = SessionStatus.unauthenticated;
      _hentikanPemeriksaanBerkala();
      notifyListeners();
      return false;
    }
  }

  /// true bila percobaan login terakhir dijawab server dengan "masukkan PIN".
  bool get pinDiperlukan => _pinDiperlukan;
  bool _pinDiperlukan = false;

  /// true bila admin yang baru masuk belum menyetel PIN-nya.
  bool get pinBelumDiatur => _repository.pinBelumDiatur;

  /// true bila PIN yang dipakai masuk adalah pemberian admin lain dan belum
  /// diganti - layar ganti PIN wajib dilewati sebelum apa pun.
  bool get pinHarusGanti => _repository.pinHarusGanti;

  /// Menyetel/mengganti PIN admin yang sedang login; token sesi ikut diganti.
  Future<bool> setPin({required String pinBaru, String? pinLama}) async {
    final user = _user;
    if (user == null) return false;
    try {
      _user = await _repository.setPin(user, pinBaru: pinBaru, pinLama: pinLama);
      _error = null;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<void> logout() async {
    _hentikanPemeriksaanBerkala();
    await _repository.logout();
    _user = null;
    _status = SessionStatus.unauthenticated;
    notifyListeners();
  }

  void clearError() {
    if (_error == null && _pesanKeluar == null) return;
    _error = null;
    _pesanKeluar = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _hentikanPemeriksaanBerkala();
    super.dispose();
  }
}
