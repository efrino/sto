import 'package:flutter/foundation.dart';

import '../core/utils/pesan_galat.dart';
import '../data/models/app_user.dart';
import '../data/models/sto_count.dart';
import '../data/repositories/count_repository.dart';
import '../data/repositories/sync_repository.dart';
import '../data/repositories/tag_repository.dart';

/// Alur hitung STO (halaman Scan Tag) + riwayat scan.
class CountProvider extends ChangeNotifier {
  CountProvider({
    required CountRepository countRepository,
    required SyncRepository syncRepository,
    required TagRepository tagRepository,
  })  : _repo = countRepository,
        _syncRepo = syncRepository,
        _tagRepo = tagRepository;

  final CountRepository _repo;
  final SyncRepository _syncRepo;
  final TagRepository _tagRepo;

  List<StoCount> _history = const [];
  Map<String, int> _summary = const {};
  String _keyword = '';
  bool _loading = false;
  bool _syncing = false;
  int _pendingSync = 0;
  String? _message;

  List<StoCount> get history => _history;
  /// Gabungan angka hari ini: jumlah scan, total qty, tag tercetak, dan tag
  /// yang masuk proses pembatalan. Kartu ringkasan menampilkan hanya angka
  /// yang sesuai hak akses user.
  Map<String, int> get summary => _summary;
  String get keyword => _keyword;
  bool get loading => _loading;
  bool get syncing => _syncing;
  int get pendingSync => _pendingSync;
  String? get message => _message;

  /// Terisi bila riwayat TIDAK BISA dibaca dari server.
  ///
  /// Isinya keterangan, bukan data: tidak ada lagi riwayat cadangan dari
  /// catatan perangkat, karena catatan satu handheld tidak pernah memuat
  /// hasil hitung handheld lain.
  String? get peringatan => _peringatan;
  String? _peringatan;

  /// Pemilik riwayat yang sedang ditampilkan.
  AppUser? _user;

  /// [user] menentukan riwayat siapa yang dibaca - server menyaring per NIK.
  Future<void> load({AppUser? user}) async {
    _user = user ?? _user;
    _loading = true;
    notifyListeners();
    try {
      _history = await _repo.history(keyword: _keyword, user: _user);
      final scan = await _repo.todaySummary(user: _user);
      final tag = await _tagRepo.todayActivity(_user?.nik ?? '');
      _summary = {...scan, ...tag};
      _peringatan = null;
      _pendingSync = await _syncRepo.pendingCount();
    } catch (e) {
      // Server tidak terjangkau. Daftar dikosongkan, bukan diisi catatan
      // perangkat: riwayat yang setengah - hanya hasil handheld ini - lebih
      // menyesatkan daripada daftar kosong yang menyebutkan sebabnya.
      _history = const [];
      _summary = const {};
      _peringatan = PesanGalat.manusiawi(e);
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> setKeyword(String keyword) async {
    _keyword = keyword;
    // Pencariannya dilakukan server (parameter `q`), jadi seluruh riwayat
    // NIK ini ikut tercari - bukan hanya 100 baris yang kebetulan terambil.
    await load();
  }

  /// Detail tag hasil scan: dari database lokal, atau dari server bila tagnya
  /// dicetak perangkat lain.
  Future<ScannedTag?> lookup(String tagNo, {AppUser? user}) =>
      _repo.lookup(tagNo, nik: (user ?? _user)?.nik);

  /// Catatan hitung tim user untuk tag tersebut (null bila belum ada).
  Future<StoCount?> myTeamCount(String tagNo, AppUser user) =>
      _repo.myTeamCount(tagNo, user);

  /// Catatan tim lain - ditampilkan sebagai informasi, tidak bisa diubah.
  Future<List<StoCount>> otherTeamCounts(String tagNo, AppUser user) async {
    final semua = await _repo.countsForTag(tagNo);
    return semua
        .where((c) => c.team.toUpperCase() != user.team.toUpperCase())
        .toList();
  }

  /// Menyimpan hasil hitung, lalu mengantre POST { nik, tag_no, tim, qty }.
  Future<StoCount?> submit({
    required ScannedTag tag,
    required AppUser user,
    required int qty,
  }) async {
    try {
      final saved = await _repo.submit(tag: tag, user: user, qty: qty);

      // Langsung didorong ke server, bukan menunggu operator menekan
      // Sinkronkan. Antrean lokal tinggal jaring pengaman saat jaringan mati -
      // sisanya akan ikut terkirim pada dorongan berikutnya.
      final ditolak = _penolakan(await _dorongKeServer());
      await load();

      // Ditolak server, mis. angka tim ini sudah dicatat rekan lewat handheld
      // lain. Dikabarkan sebagai GAGAL: barisnya sudah ditandai gagal dan
      // dikeluarkan dari antrean, jadi mengatakan "tersimpan" berarti
      // operator meninggalkan tag yang angkanya tidak pernah masuk.
      if (ditolak != null) {
        _message = ditolak;
        notifyListeners();
        return null;
      }

      _message = 'Qty ${saved.qty} ${saved.unit} untuk ${saved.tagNo} '
          'tersimpan (${saved.team}).';
      return saved;
    } catch (e) {
      _message = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Mengoreksi angka sebuah baris riwayat.
  ///
  /// Mengembalikan null bila ditolak - alasannya ada di [message].
  Future<StoCount?> ubahQty({
    required StoCount lama,
    required AppUser user,
    required int qty,
  }) async {
    try {
      final saved = await _repo.ubahQty(lama: lama, user: user, qty: qty);
      final ditolak = _penolakan(await _dorongKeServer());
      await load();

      if (ditolak != null) {
        _message = ditolak;
        notifyListeners();
        return null;
      }

      _message = 'Qty ${saved.tagNo} diubah ${lama.qty} -> ${saved.qty} '
          '${saved.unit}.';
      return saved;
    } catch (e) {
      _message = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Memuat ulang tanpa memasang tanda memuat.
  ///
  /// Dipakai penyegaran berkala di layar Riwayat: menyalakan [loading] akan
  /// membuat daftar berkedip jadi spinner tiap beberapa detik, dan baris
  /// yang sedang dibaca operator hilang di tengah jalan.
  Future<void> refreshDiam() async {
    if (_loading) return;
    try {
      final riwayat = await _repo.history(keyword: _keyword, user: _user);
      _peringatan = null;

      // Daftar yang isinya sama tidak perlu memicu pembangunan ulang -
      // itulah yang membuat layar terasa berat saat penyegaran berjalan.
      if (_samaDengan(riwayat, _history)) return;

      _history = riwayat;
      _pendingSync = await _syncRepo.pendingCount();
      notifyListeners();
    } catch (_) {
      // Penyegaran diam: kegagalan jaringan tidak perlu mengganggu layar,
      // daftar yang lama tetap ditampilkan.
    }
  }

  static bool _samaDengan(List<StoCount> a, List<StoCount> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].tagNo != b[i].tagNo ||
          a[i].team != b[i].team ||
          a[i].qty != b[i].qty ||
          a[i].syncStatus != b[i].syncStatus) {
        return false;
      }
    }
    return true;
  }

  /// Mengirim antrean sekarang juga.
  ///
  /// Kegagalan JARINGAN didiamkan - datanya sudah aman di antrean dan akan
  /// terkirim sendiri. PENOLAKAN server (4xx) tidak boleh didiamkan: itu
  /// keputusan tetap, dan kirimannya sudah dikeluarkan dari antrean. Karena
  /// itu hasilnya dikembalikan, supaya pemanggil tidak mengabarkan sukses
  /// untuk angka yang justru ditolak.
  Future<SyncResult?> _dorongKeServer() async {
    try {
      return await _syncRepo.flush();
    } catch (_) {
      // Offline - tetap di antrean, terkirim pada kesempatan berikutnya.
      return null;
    }
  }

  /// Pesan penolakan server, atau null bila tidak ada yang ditolak.
  String? _penolakan(SyncResult? hasil) {
    if (hasil == null || hasil.rejected == 0) return null;
    return hasil.rejectionMessage ??
        'Kiriman ditolak server. Angkanya TIDAK tersimpan.';
  }

  Future<SyncResult> sync() async {
    _syncing = true;
    notifyListeners();
    try {
      final result = await _syncRepo.flush();
      // Penolakan server disebut apa adanya - itu keputusan yang perlu
      // diketahui operator (mis. angka milik rekan setim), bukan sekadar
      // "gagal" yang menyuruhnya mencoba lagi tanpa hasil.
      if (result.rejected > 0 && result.rejectionMessage != null) {
        _message = '${result.rejected} kiriman ditolak server: '
            '${result.rejectionMessage}';
      } else if (result.hasError) {
        _message = 'Terkirim ${result.sent}, gagal ${result.failed} - akan '
            'dicoba lagi otomatis.';
      } else {
        _message = 'Sinkronisasi selesai: ${result.sent} data terkirim.';
      }
      await load();
      return result;
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  void clearMessage() => _message = null;
}
