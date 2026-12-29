import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models/pesan.dart';
import '../data/remote/api_client.dart';
import '../data/remote/pesan_api.dart';

/// Daftar percakapan, kotak keluar, dan irama penyegaran.
///
/// Pesan baru sampai lewat dua jalan. Push menjadi sinyal seketika
/// ([sinyal]), dan server tetap ditanya berkala karena push tidak dijamin
/// sampai di jaringan pabrik. Isi satu percakapan dipegang [RuangChat].
class ChatProvider extends ChangeNotifier with WidgetsBindingObserver {
  ChatProvider(this.api, {this.saatDibaca});

  final PesanApi api;

  /// Dipanggil setelah satu ruang dibaca, untuk menghapus notifikasinya.
  final void Function(int ruang)? saatDibaca;

  /// Jeda selama layar daftar atau isi percakapan terbuka.
  static const jedaAktif = Duration(seconds: 2);

  /// Jeda di layar lain. Harus di bawah batas online server (45 detik).
  static const jedaSantai = Duration(seconds: 15);

  String? _nik;
  List<Percakapan> _daftar = const [];
  List<PesanTunda> _tunda = const [];
  bool _termuat = false;
  String? _galat;
  bool _aktif = true;
  int _layarDaftar = 0;
  Timer? _denyut;
  bool _menjemput = false;
  bool _lagi = false;
  bool _mengirim = false;
  bool _pengamat = false;

  final List<RuangChat> _ruang = [];

  /// Isi percakapan yang pernah dibuka, supaya membukanya lagi seketika.
  final Map<Tujuan, List<Pesan>> _simpanan = {};

  String get nik => _nik ?? '';
  List<Percakapan> get daftar => _daftar;

  /// False sampai daftar pertama kali diterima dari server.
  bool get termuat => _termuat;

  /// Sebab gagalnya penyegaran terakhir; null bila berhasil.
  String? get galat => _galat;

  int get belumDibaca => _daftar.fold(0, (n, p) => n + p.belumDibaca);

  bool milikSaya(String nik) => nik.toUpperCase() == this.nik.toUpperCase();

  /// Seluruh kotak keluar, urut ditulisnya.
  List<PesanTunda> get tunda => _tunda;

  List<PesanTunda> tundaUntuk(Tujuan t) =>
      [for (final p in _tunda) if (p.tujuan == t) p];

  Percakapan? percakapan(Tujuan t) =>
      _daftar.where((p) => p.tujuan == t).firstOrNull;

  // --------------------------------------------------------------- sesi

  /// Samakan dengan user yang login; null = keluar. Aman dipanggil berulang.
  void ikutiUser(String? nik) {
    if (nik == _nik) return;
    _nik = nik;
    _daftar = const [];
    _tunda = const [];
    _simpanan.clear();
    _termuat = false;
    _galat = null;
    _denyut?.cancel();
    notifyListeners();
    if (nik == null) return;
    if (!_pengamat) {
      _pengamat = true;
      WidgetsBinding.instance.addObserver(this);
    }
    _pulih = _pulihkanTunda(nik);
    unawaited(_pulih.then((_) => segarkan()));
  }

  /// Dipanggil sebelum logout, selagi tokennya masih berlaku.
  Future<void> pamit() async {
    if (_nik == null) return;
    try {
      await api.pergi().timeout(const Duration(seconds: 3));
    } catch (_) {
      // Tanpa ini pun server menganggapnya offline setelah 45 detik.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_nik == null) return;
    if (state == AppLifecycleState.resumed) {
      _aktif = true;
      unawaited(segarkan());
      for (final r in _ruang) {
        unawaited(r.jemput());
      }
    } else if (state == AppLifecycleState.paused) {
      _aktif = false;
      _denyut?.cancel();
      unawaited(pamit());
    }
  }

  bool get aktif => _aktif;

  bool _dibuang = false;

  @override
  void notifyListeners() {
    if (!_dibuang) super.notifyListeners();
  }

  @override
  void dispose() {
    _dibuang = true;
    _nik = null;
    _denyut?.cancel();
    if (_pengamat) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // ------------------------------------------------------------- daftar

  void layarDaftarTampil() {
    _layarDaftar++;
    unawaited(segarkan());
  }

  void layarDaftarTutup() => _layarDaftar--;

  void _jadwalkan() {
    _denyut?.cancel();
    if (_nik == null || !_aktif) return;
    _denyut = Timer(
      _layarDaftar > 0 && _ruang.isEmpty ? jedaAktif : jedaSantai,
      segarkan,
    );
  }

  Future<void> segarkan() async {
    final nik = _nik;
    if (nik == null) return;
    // Jawaban yang sedang ditunggu bisa lebih tua dari kejadian yang memicu
    // panggilan ini (pesan baru, baru dibaca), jadi ditanyakan sekali lagi.
    if (_menjemput) {
      _lagi = true;
      return;
    }
    _menjemput = true;
    try {
      final baru = await api.daftar();
      if (nik != _nik) return;
      // Pengumuman selalu di atas; sisanya sudah urut dari server.
      _daftar = [
        ...baru.where((p) => p.umum),
        ...baru.where((p) => !p.umum),
      ];
      _termuat = true;
      _galat = null;
      unawaited(_kuras());
    } catch (e) {
      if (nik != _nik) return;
      _galat = '$e';
    } finally {
      _menjemput = false;
      // User berganti selama menunggu: miliknya belum sempat dijemput.
      final ulang = _lagi || nik != _nik;
      _lagi = false;
      if (nik == _nik) notifyListeners();
      if (ulang) {
        unawaited(segarkan());
      } else {
        _jadwalkan();
      }
    }
  }

  /// Push pesan baru tiba.
  void sinyal() {
    if (!_aktif) return;
    unawaited(segarkan());
    for (final r in _ruang) {
      unawaited(r.jemput());
    }
  }

  /// Percakapan ini sedang dilihat, jadi notifikasinya tidak perlu tampil.
  bool sedangDibuka(Tujuan t) => _ruang.any((r) => r.tampil && r.tujuan == t);

  void _tandaiTerbaca(Tujuan t, int ruang) {
    saatDibaca?.call(ruang);
    _daftar = [for (final p in _daftar) p.tujuan == t ? p.sudahDibaca() : p];
    if (_menjemput) _lagi = true;
    notifyListeners();
  }

  // ------------------------------------------------------- kotak keluar

  /// Selesai ketika kotak keluar yang tersimpan sudah dibaca. Menyimpan
  /// sebelum itu akan menimpa pesan yang belum sempat dibaca.
  Future<void> _pulih = Future.value();

  String _kunciTunda(String nik) => 'chat_tunda_$nik';

  Future<void> _pulihkanTunda(String nik) async {
    final prefs = await SharedPreferences.getInstance();
    if (nik != _nik) return;
    try {
      final j = jsonDecode(prefs.getString(_kunciTunda(nik)) ?? '[]') as List;
      _tunda = [
        for (final p in j)
          PesanTunda.fromJson(Map<String, dynamic>.from(p as Map)),
        ..._tunda,
      ];
    } catch (e) {
      debugPrint('[Pesan] kotak keluar rusak: $e');
    }
    notifyListeners();
  }

  Future<void> _simpanTunda() async {
    final nik = _nik;
    if (nik == null) return;
    await _pulih;
    final prefs = await SharedPreferences.getInstance();
    if (nik != _nik) return;
    await prefs.setString(
      _kunciTunda(nik),
      jsonEncode([for (final p in _tunda) p.toJson()]),
    );
  }

  static final _acak = Random.secure();

  void kirim(
    Tujuan tujuan, {
    String isi = '',
    String? berkasFoto,
    Kutipan? kutipan,
  }) {
    final teks = isi.trim();
    if (_nik == null || (teks.isEmpty && berkasFoto == null)) return;
    _tunda = [
      ..._tunda,
      PesanTunda(
        clientId: '${DateTime.now().microsecondsSinceEpoch}-'
            '${_acak.nextInt(1 << 32).toRadixString(16)}',
        tujuan: tujuan,
        waktu: DateTime.now(),
        isi: teks,
        berkasFoto: berkasFoto,
        kutipan: kutipan,
      ),
    ];
    _tundaBerubah();
    unawaited(_kuras());
  }

  void ulangi(PesanTunda p) {
    _gantiTunda(p.clientId, p.denganGalat(null));
    unawaited(_kuras());
  }

  void buangTunda(PesanTunda p) => _gantiTunda(p.clientId, null);

  void _gantiTunda(String clientId, PesanTunda? baru) {
    _tunda = [
      for (final x in _tunda) if (x.clientId != clientId) x else ?baru,
    ];
    _tundaBerubah();
  }

  void _tundaBerubah() {
    notifyListeners();
    for (final r in _ruang) {
      r._beritahu();
    }
    unawaited(_simpanTunda());
  }

  /// Kirim isi kotak keluar satu per satu, sesuai urutan ditulisnya.
  Future<void> _kuras() async {
    if (_mengirim) return;
    _mengirim = true;
    final nik = _nik;
    try {
      while (nik != null && nik == _nik) {
        final p = _tunda.where((x) => x.galat == null).firstOrNull;
        if (p == null) return;
        try {
          final foto = p.berkasFoto;
          final terkirim = await api.kirim(
            p,
            foto: foto == null ? null : await api.unggahFoto(foto),
          );
          if (nik != _nik) return;
          // Dibuang dari kotak keluar dan masuk percakapan dalam satu
          // langkah, supaya gelembungnya tidak sempat hilang atau ganda.
          for (final r in _ruang) {
            if (r.tujuan == p.tujuan) r._terima([terkirim]);
          }
          _gantiTunda(p.clientId, null);
          unawaited(segarkan());
        } on FileSystemException {
          _gantiTunda(p.clientId,
              p.denganGalat('Fotonya sudah tidak ada di perangkat.'));
        } on ApiException catch (e) {
          // Ditolak API dengan alasan tetap: mengulang tidak akan mengubah
          // jawabannya. Selain itu dicoba lagi pada denyut berikutnya.
          if (e.body == null || !{403, 404, 422}.contains(e.statusCode)) return;
          if (nik != _nik) return;
          _gantiTunda(p.clientId, p.denganGalat(e.message));
        }
      }
    } finally {
      _mengirim = false;
    }
  }
}

/// Isi satu percakapan selama layarnya terbuka.
class RuangChat extends ChangeNotifier {
  RuangChat(this._induk, this.tujuan)
      : _pesan = _induk._simpanan[tujuan] ?? const [] {
    final p = _induk.percakapan(tujuan);
    ruang = p?.ruang;
    lawan = p?.lawan;
    batasBaca = p?.batasBaca ?? 0;
    batasSampai = p?.batasSampai ?? 0;
    belumDibacaAwal = p?.belumDibaca ?? 0;
    _induk._ruang.add(this);
    unawaited(jemput());
  }

  final ChatProvider _induk;
  final Tujuan tujuan;

  int? ruang;
  Orang? lawan;
  bool mengetik = false;
  int batasBaca = 0;
  int batasSampai = 0;

  /// Jumlah belum dibaca saat layar dibuka, untuk garis pemisah.
  int belumDibacaAwal = 0;

  /// Nomor pesan pertama yang belum dibaca saat layar dibuka.
  int? batasBaru;

  List<Pesan> _pesan;
  bool _dibuang = false;
  bool _menjemput = false;
  bool _lagi = false;
  bool _penuh = false;
  bool _tampil = true;
  bool termuat = false;
  bool habis = false;
  bool memuatLama = false;
  String? galat;
  int _dibacaSampai = 0;
  DateTime? _berhasil;
  DateTime? _kabarKetik;
  Timer? _denyut;

  /// Lama ke baru.
  List<Pesan> get pesan => _pesan;
  List<PesanTunda> get tunda => _induk.tundaUntuk(tujuan);

  /// Layar lain menutupi percakapan ini: pesannya belum bisa dianggap dibaca.
  set tampil(bool v) {
    if (_tampil == v) return;
    _tampil = v;
    if (v) unawaited(_tandaiDibaca());
  }

  bool get tampil => _tampil && _induk.aktif;

  void _beritahu() {
    if (!_dibuang) notifyListeners();
  }

  @override
  void dispose() {
    _dibuang = true;
    _denyut?.cancel();
    _induk._ruang.remove(this);
    if (_pesan.isNotEmpty) {
      // Cukup yang terbaru; sisanya diambil lagi saat digulir.
      _induk._simpanan[tujuan] =
          _pesan.length > 100 ? _pesan.sublist(_pesan.length - 100) : _pesan;
    }
    unawaited(_induk.segarkan());
    super.dispose();
  }

  Future<void> jemput() async {
    if (_dibuang || !_induk.aktif) return;
    // Push yang tiba di tengah permintaan bisa mengabarkan pesan yang belum
    // termasuk jawabannya, jadi langsung ditanyakan sekali lagi.
    if (_menjemput) {
      _lagi = true;
      return;
    }
    _menjemput = true;
    _denyut?.cancel();
    final penuh = _penuh;
    _penuh = false;
    try {
      // Setelah lama terputus, daftar pesan terhapus dari server tidak lagi
      // lengkap: percakapannya dimuat ulang seluruhnya.
      final segar = termuat &&
          !penuh &&
          _berhasil != null &&
          DateTime.now().difference(_berhasil!) < const Duration(minutes: 5);
      final j = await _induk.api.isi(
        tujuan,
        ruang: ruang,
        sesudah: segar && _pesan.isNotEmpty ? _pesan.last.id : 0,
      );
      if (_dibuang) return;
      if (!segar) {
        _pesan = const [];
        habis = j.pesan.length < 50;
      }
      ruang = j.ruang;
      lawan = j.lawan ?? lawan;
      mengetik = j.mengetik;
      batasBaca = j.batasBaca;
      batasSampai = j.batasSampai;
      _gabung(j.pesan);
      if (j.dihapus.isNotEmpty) {
        final hapus = j.dihapus.toSet();
        _pesan = [
          for (final p in _pesan)
            hapus.contains(p.id) && !p.dihapus ? p.terhapus() : p,
        ];
      }
      if (!termuat) _cariBatasBaru();
      termuat = true;
      galat = null;
      _berhasil = DateTime.now();
      unawaited(_tandaiDibaca());
      unawaited(_induk._kuras());
    } catch (e) {
      // Celahnya belum tertutup: tetap dimuat penuh pada percobaan berikutnya.
      _penuh = _penuh || penuh;
      galat = '$e';
      mengetik = false;
    } finally {
      _menjemput = false;
      if (!_dibuang) {
        notifyListeners();
        if (_lagi) {
          _lagi = false;
          unawaited(jemput());
        } else if (_induk.aktif) {
          _denyut = Timer(ChatProvider.jedaAktif, jemput);
        }
      }
    }
  }

  void _cariBatasBaru() {
    var sisa = belumDibacaAwal;
    for (final p in _pesan.reversed) {
      if (sisa == 0) return;
      if (p.dihapus || _induk.milikSaya(p.dari)) continue;
      batasBaru = p.id;
      sisa--;
    }
  }

  void _gabung(List<Pesan> baru) {
    if (baru.isEmpty) return;
    final ada = {for (final p in _pesan) p.id};
    _pesan = [..._pesan, for (final p in baru) if (!ada.contains(p.id)) p]
      ..sort((a, b) => a.id.compareTo(b.id));
  }

  /// Pesan sendiri yang baru diterima server. Nomornya bisa melompati pesan
  /// lawan yang belum dijemput, jadi yang di tengah diambil lewat penjemputan
  /// penuh berikutnya.
  void _terima(List<Pesan> baru) {
    final akhir = _pesan.isEmpty ? 0 : _pesan.last.id;
    _gabung(baru);
    unawaited(_tutupCelah(akhir));
  }

  Future<void> _tutupCelah(int sesudah) async {
    if (sesudah == 0) {
      _penuh = true;
      await jemput();
      return;
    }
    try {
      final j =
          await _induk.api.isi(tujuan, ruang: ruang, sesudah: sesudah);
      if (_dibuang) return;
      ruang = j.ruang;
      _gabung(j.pesan);
      notifyListeners();
    } catch (_) {
      // Paksa muat ulang penuh pada denyut berikutnya.
      _penuh = true;
    }
  }

  Future<void> muatLama() async {
    if (memuatLama || habis || !termuat || _pesan.isEmpty || ruang == null) {
      return;
    }
    memuatLama = true;
    final teratas = _pesan.first.id;
    notifyListeners();
    try {
      final j = await _induk.api.isi(tujuan, ruang: ruang, sebelum: teratas);
      // Dimuat ulang selagi menunggu: menyambungnya akan meninggalkan celah.
      if (_dibuang || _pesan.isEmpty || _pesan.first.id != teratas) return;
      habis = j.pesan.length < 50;
      _gabung(j.pesan);
    } catch (_) {
      // Dicoba lagi saat digulir berikutnya.
    } finally {
      memuatLama = false;
      _beritahu();
    }
  }

  Future<void> _tandaiDibaca() async {
    final id = _pesan.isEmpty ? 0 : _pesan.last.id;
    final r = ruang;
    if (!tampil || !termuat || r == null || id <= _dibacaSampai) return;
    _dibacaSampai = id;
    try {
      await _induk.api.tandaiDibaca(r, id);
      _induk._tandaiTerbaca(tujuan, r);
    } catch (_) {
      _dibacaSampai = 0;
    }
  }

  /// Dipanggil tiap ketikan; kabarnya cukup sekali per tiga detik.
  void sedangMengetik() {
    final r = ruang;
    final kini = DateTime.now();
    if (r == null ||
        tujuan.umum ||
        (_kabarKetik != null &&
            kini.difference(_kabarKetik!) < const Duration(seconds: 3))) {
      return;
    }
    _kabarKetik = kini;
    unawaited(_induk.api.mengetik(r).catchError((_) {}));
  }

  Future<void> hapus(Pesan p) async {
    await _induk.api.hapus(p.id);
    _pesan = [for (final x in _pesan) x.id == p.id ? x.terhapus() : x];
    _beritahu();
    unawaited(_induk.segarkan());
  }
}
