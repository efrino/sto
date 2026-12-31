import 'package:flutter/foundation.dart';

import '../data/models/app_notif.dart';
import '../data/remote/notif_api.dart';

/// Daftar notifikasi milik operator yang sedang login.
class NotifProvider extends ChangeNotifier {
  NotifProvider(this._api);

  final NotifApi _api;

  List<AppNotif> _daftar = const [];
  String? _nik;
  bool _memuat = false;
  bool _gagal = false;

  /// Pencatatan "dibaca" yang sedang berjalan, dan sudah berapa kali diminta.
  Future<void> _mencatat = Future.value();
  int _catatan = 0;

  List<AppNotif> get daftar => _daftar;
  bool get memuat => _memuat;

  /// true bila pemuatan terakhir gagal. Daftar lama tetap dipertahankan.
  bool get gagal => _gagal;
  int get belumDibaca => _daftar.where((n) => !n.dibaca).length;

  Future<void> muat(String nik) async {
    if (nik != _nik) {
      // Handheld berpindah tangan: milik operator sebelumnya tidak boleh
      // sempat terlihat.
      _nik = nik;
      _daftar = const [];
    }
    _memuat = true;
    notifyListeners();
    List<AppNotif>? baru;
    try {
      // Daftar yang diambil sebelum server selesai mencatat masih berisi
      // "belum dibaca" dan akan memunculkan lagi titiknya.
      int catatan;
      do {
        catatan = _catatan;
        // Jawaban percobaan sebelumnya sudah basi; bila percobaan ini gagal,
        // jangan sampai jawaban basi itu yang dipasang.
        baru = null;
        await _mencatat;
        baru = await _api.daftar(nik);
      } while (catatan != _catatan && nik == _nik);
    } catch (e) {
      debugPrint('[Notif] gagal memuat: $e');
    }
    // Sudah ganti operator selama menunggu.
    if (nik != _nik) return;
    if (baru != null) _daftar = baru;
    _gagal = baru == null;
    _memuat = false;
    notifyListeners();
  }

  /// [id] null = semua. Tampil dibaca seketika; bila server gagal mencatat,
  /// pemuatan berikutnya menampilkannya belum dibaca lagi.
  Future<void> tandaiDibaca(String nik, [int? id]) async {
    _daftar = [
      for (final n in _daftar) id == null || n.id == id ? n.sudahDibaca() : n,
    ];
    notifyListeners();
    _catatan++;
    final sebelumnya = _mencatat;
    await (_mencatat = _catat(nik, id, sebelumnya));
  }

  Future<void> _catat(String nik, int? id, Future<void> sebelumnya) async {
    try {
      await Future.wait([sebelumnya, _api.tandaiDibaca(nik, id)]);
    } catch (e) {
      debugPrint('[Notif] gagal menandai dibaca: $e');
    }
  }

  void reset() {
    _nik = null;
    _daftar = const [];
    _memuat = false;
    _gagal = false;
    notifyListeners();
  }
}
