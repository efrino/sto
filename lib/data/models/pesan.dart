int _int(Object? v) => int.tryParse('${v ?? 0}') ?? 0;

/// Orang yang bisa diajak bicara. Dikenal lewat NIK, termasuk admin.
class Orang {
  const Orang({
    required this.nik,
    this.admin = false,
    this.tim = '',
    this.online = false,
    this.terakhirDilihat,
  });

  factory Orang.fromJson(Map<String, dynamic> j) => Orang(
        nik: '${j['nik'] ?? ''}',
        admin: j['admin'] == true,
        tim: '${j['tim'] ?? ''}',
        online: j['online'] == true,
        terakhirDilihat: DateTime.tryParse('${j['seen_at'] ?? ''}'),
      );

  final String nik;
  final bool admin;
  final String tim;
  final bool online;
  final DateTime? terakhirDilihat;
}

/// Pesan yang dikutip sebuah balasan.
class Kutipan {
  const Kutipan({
    required this.id,
    required this.dari,
    this.isi = '',
    this.foto = false,
    this.dihapus = false,
  });

  factory Kutipan.fromJson(Map<String, dynamic> j) => Kutipan(
        id: _int(j['id']),
        dari: '${j['from'] ?? ''}',
        isi: '${j['body'] ?? ''}',
        foto: j['image'] == true,
        dihapus: j['deleted'] == true,
      );

  final int id;
  final String dari;
  final String isi;
  final bool foto;
  final bool dihapus;

  Map<String, dynamic> toJson() =>
      {'id': id, 'from': dari, 'body': isi, 'image': foto, 'deleted': dihapus};

  String get ringkas => dihapus
      ? 'Pesan dihapus'
      : isi.isEmpty && foto
          ? 'Foto'
          : isi;
}

/// Perjalanan satu pesan yang ditulis sendiri.
enum StatusKirim {
  /// Menunggu di perangkat, dikirim ulang sendiri begitu jaringan kembali.
  menunggu,

  /// Ditolak server. Tidak dicoba lagi tanpa diminta.
  gagal,

  /// Tersimpan di server.
  terkirim,

  /// Sudah diterima aplikasi lawan bicara.
  sampai,

  /// Sudah dibuka lawan bicara.
  dibaca,
}

class Pesan {
  const Pesan({
    required this.id,
    required this.dari,
    required this.waktu,
    this.clientId,
    this.isi = '',
    this.foto,
    this.dariAdmin = false,
    this.dihapus = false,
    this.kutipan,
  });

  factory Pesan.fromJson(Map<String, dynamic> j) => Pesan(
        id: _int(j['id']),
        dari: '${j['from'] ?? ''}',
        clientId: j['client_id'] as String?,
        isi: '${j['body'] ?? ''}',
        foto: j['image_url'] as String?,
        waktu: DateTime.tryParse('${j['created_at'] ?? ''}') ?? DateTime.now(),
        dariAdmin: j['from_admin'] == true,
        dihapus: j['deleted'] == true,
        kutipan: j['reply'] is Map
            ? Kutipan.fromJson(Map<String, dynamic>.from(j['reply'] as Map))
            : null,
      );

  final int id;
  final String dari;
  final String? clientId;
  final String isi;
  final String? foto;
  final DateTime waktu;
  final bool dariAdmin;
  final bool dihapus;
  final Kutipan? kutipan;

  Pesan terhapus() =>
      Pesan(id: id, dari: dari, waktu: waktu, dariAdmin: dariAdmin, dihapus: true);

  Kutipan sebagaiKutipan() =>
      Kutipan(id: id, dari: dari, isi: isi, foto: foto != null, dihapus: dihapus);

  /// [dibaca] dan [sampai] adalah batas milik lawan bicara. Pengumuman tidak
  /// punya batas itu: pembacanya banyak, dan centang biru akan terbaca
  /// sebagai "sudah dibaca semua orang".
  StatusKirim status({required int dibaca, required int sampai}) => id <= dibaca
      ? StatusKirim.dibaca
      : id <= sampai
          ? StatusKirim.sampai
          : StatusKirim.terkirim;
}

/// Tujuan sebuah percakapan: ruang Pengumuman, atau orang tertentu.
class Tujuan {
  const Tujuan.umum()
      : umum = true,
        nik = '';
  const Tujuan.orang(this.nik) : umum = false;

  final bool umum;
  final String nik;

  @override
  bool operator ==(Object other) =>
      other is Tujuan &&
      other.umum == umum &&
      other.nik.toUpperCase() == nik.toUpperCase();

  @override
  int get hashCode => Object.hash(umum, nik.toUpperCase());
}

/// Satu baris daftar percakapan.
class Percakapan {
  const Percakapan({
    required this.ruang,
    required this.umum,
    this.lawan,
    this.terakhir,
    this.belumDibaca = 0,
    this.mengetik = false,
    this.batasBaca = 0,
    this.batasSampai = 0,
  });

  factory Percakapan.fromJson(Map<String, dynamic> j) => Percakapan(
        ruang: _int(j['room']),
        umum: j['umum'] == true,
        lawan: j['peer'] is Map
            ? Orang.fromJson(Map<String, dynamic>.from(j['peer'] as Map))
            : null,
        terakhir: j['last'] is Map
            ? Pesan.fromJson(Map<String, dynamic>.from(j['last'] as Map))
            : null,
        belumDibaca: _int(j['unread']),
        mengetik: j['typing'] == true,
        batasBaca: _int(j['read_id']),
        batasSampai: _int(j['deliver_id']),
      );

  final int ruang;
  final bool umum;
  final Orang? lawan;
  final Pesan? terakhir;
  final int belumDibaca;
  final bool mengetik;
  final int batasBaca;
  final int batasSampai;

  Tujuan get tujuan =>
      umum ? const Tujuan.umum() : Tujuan.orang(lawan?.nik ?? '');

  Percakapan sudahDibaca() => Percakapan(
        ruang: ruang,
        umum: umum,
        lawan: lawan,
        terakhir: terakhir,
        mengetik: mengetik,
        batasBaca: batasBaca,
        batasSampai: batasSampai,
      );
}

/// Balasan server untuk isi satu percakapan.
class IsiRuang {
  const IsiRuang({
    this.ruang,
    this.lawan,
    this.mengetik = false,
    this.batasBaca = 0,
    this.batasSampai = 0,
    this.dihapus = const [],
    this.pesan = const [],
  });

  factory IsiRuang.fromJson(Map<String, dynamic> j) => IsiRuang(
        ruang: j['room'] == null ? null : _int(j['room']),
        lawan: j['peer'] is Map
            ? Orang.fromJson(Map<String, dynamic>.from(j['peer'] as Map))
            : null,
        mengetik: j['typing'] == true,
        batasBaca: _int(j['read_id']),
        batasSampai: _int(j['deliver_id']),
        dihapus: [
          for (final id in j['deleted'] as List? ?? const []) _int(id),
        ],
        pesan: [
          for (final p in j['data'] as List? ?? const [])
            Pesan.fromJson(Map<String, dynamic>.from(p as Map)),
        ],
      );

  /// Null selama kedua orang ini belum pernah berkirim pesan.
  final int? ruang;
  final Orang? lawan;
  final bool mengetik;
  final int batasBaca;
  final int batasSampai;
  final List<int> dihapus;
  final List<Pesan> pesan;
}

/// Pesan yang belum diterima server, tersimpan di perangkat.
class PesanTunda {
  const PesanTunda({
    required this.clientId,
    required this.tujuan,
    required this.waktu,
    this.isi = '',
    this.berkasFoto,
    this.kutipan,
    this.galat,
  });

  factory PesanTunda.fromJson(Map<String, dynamic> j) => PesanTunda(
        clientId: '${j['client_id']}',
        tujuan: j['umum'] == true
            ? const Tujuan.umum()
            : Tujuan.orang('${j['peer']}'),
        waktu: DateTime.tryParse('${j['waktu']}') ?? DateTime.now(),
        isi: '${j['isi'] ?? ''}',
        berkasFoto: j['foto'] as String?,
        kutipan: j['kutipan'] is Map
            ? Kutipan.fromJson(Map<String, dynamic>.from(j['kutipan'] as Map))
            : null,
        galat: j['galat'] as String?,
      );

  /// Nomor buatan perangkat. Server memakainya supaya kiriman ulang tidak
  /// menggandakan pesan.
  final String clientId;
  final Tujuan tujuan;
  final DateTime waktu;
  final String isi;
  final String? berkasFoto;
  final Kutipan? kutipan;

  /// Terisi bila server menolak pesannya.
  final String? galat;

  Map<String, dynamic> toJson() => {
        'client_id': clientId,
        'umum': tujuan.umum,
        'peer': tujuan.nik,
        'waktu': waktu.toIso8601String(),
        'isi': isi,
        'foto': berkasFoto,
        'kutipan': kutipan?.toJson(),
        'galat': galat,
      };

  PesanTunda denganGalat(String? galat) => PesanTunda(
        clientId: clientId,
        tujuan: tujuan,
        waktu: waktu,
        isi: isi,
        berkasFoto: berkasFoto,
        kutipan: kutipan,
        galat: galat,
      );
}
