import '../local/count_dao.dart';
import '../local/outbox_dao.dart';
import '../local/tag_dao.dart';
import '../models/app_user.dart';
import '../models/part_item.dart';
import '../models/sto_count.dart';
import '../models/sto_tag.dart';
import '../remote/api_client.dart';
import '../remote/api_gateway.dart';

/// Detail tag yang dipakai halaman scan: dari database lokal bila tagnya
/// dicetak di perangkat ini, atau dari server bila dicetak perangkat lain.
class ScannedTag {
  const ScannedTag({
    required this.tagNo,
    required this.partNumber,
    required this.jobNumber,
    required this.partName,
    required this.area,
    this.partType = 'FP',
    this.unit = 'PCS',
    this.printedBy = '-',
    this.status,
    this.fromServer = false,
    this.eventId,
    this.hitungan = const [],
  });

  final String tagNo;
  final String partNumber;
  final String jobNumber;
  final String partName;
  final String area;
  final String partType;
  final String unit;
  final String printedBy;

  /// Status tag bila diketahui (null untuk tag milik perangkat lain).
  final TagStatus? status;

  /// true bila detailnya diambil dari server, bukan dari database perangkat.
  final bool fromServer;

  /// Event tempat tag ini dibuat - menentukan mode 1 tim / 2 tim.
  final int? eventId;

  /// Hasil hitung yang SUDAH tersimpan di server untuk tag ini, per tim.
  ///
  /// Dibaca dari `nik_a/qty_a/updated_a` dan `nik_b/qty_b/updated_b`. Ini
  /// satu-satunya sumber kebenaran: catatan perangkat tidak tahu apa yang
  /// dicatat handheld lain, dan pada mode 1 tim server mengisi kedua slot
  /// sekaligus.
  final List<StoCount> hitungan;

  /// Hitungan milik tim [tim] (A/B), bila ada.
  StoCount? hitunganTim(String tim) {
    final t = tim.trim().toUpperCase();
    for (final h in hitungan) {
      if (h.team.toUpperCase() == t) return h;
    }
    return null;
  }

  /// Pada mode 1 tim kedua slot berisi hal yang sama - cukup satu yang
  /// ditampilkan.
  StoCount? get hitunganSatuTim => hitungan.isEmpty ? null : hitungan.first;

  /// Tag hanya boleh dihitung bila benar-benar tercetak dan tidak sedang
  /// diajukan batal / sudah dibatalkan. Status null (tag dari perangkat lain
  /// yang detailnya dari server) dianggap boleh - server yang menentukan.
  bool get bolehDihitung =>
      status == null || status == TagStatus.printed;

  /// Alasan penolakan untuk ditampilkan ke operator.
  String get alasanTidakBolehDihitung {
    switch (status) {
      case TagStatus.cancelled:
        return 'Tag ini sudah DIBATALKAN, jadi tidak boleh ikut dihitung.';
      case TagStatus.pendingCancel:
        return 'Pembatalan tag ini sedang menunggu keputusan admin, '
            'jadi belum boleh dihitung.';
      case TagStatus.draft:
        return 'Tag ini tercatat belum keluar dari printer.';
      case TagStatus.printed:
      case null:
        return '';
    }
  }

  factory ScannedTag.fromJson(String tagNo, Map<String, dynamic> json) {
    TagStatus? status;
    final isCanceled = '${json['is_canceled'] ?? 0}' == '1';
    final isPendingCancel = !isCanceled &&
        (json['cancel_requested_at'] != null &&
            '${json['cancel_requested_at']}'.trim().isNotEmpty);
    final printStatus = '${json['print_status'] ?? ''}'.trim().toLowerCase();

    if (isCanceled) {
      status = TagStatus.cancelled;
    } else if (isPendingCancel) {
      status = TagStatus.pendingCancel;
    } else if (printStatus == 'draft' || printStatus == 'error') {
      status = TagStatus.draft;
    } else if (printStatus == 'printed') {
      status = TagStatus.printed;
    }

    return ScannedTag(
      tagNo: (json['tag_no'] ?? json['id_tag'] ?? tagNo).toString(),
      partNumber: (json['part_number'] ?? json['partno'] ?? '-').toString(),
      jobNumber: (json['job_number'] ?? json['job_no'] ?? '-').toString(),
      partName: (json['part_name'] ??
              json['material_description'] ??
              json['part_description'] ??
              '-')
          .toString(),
      area: (json['area'] ?? '-').toString(),
      partType: PartItem.normalizeType(
        (json['part_type'] ?? json['type'] ?? 'FP').toString(),
      ),
      unit: (json['unit'] ?? json['uom'] ?? 'PCS').toString(),
      // NIK dulu, id belakangan: server mengirim keduanya, dan yang berguna
      // di layar operator adalah NIK - "dicetak 57" tidak bisa ditanyakan
      // ke siapa pun. NIK kosong (tag yang pencetaknya sudah dihapus) jatuh
      // ke nomor id-nya, karena itu satu-satunya jejak yang tersisa.
      printedBy: [
        json['created_by_nik'],
        json['printed_by'],
        json['created_by'],
      ].map((v) => '${v ?? ''}'.trim()).firstWhere(
            (v) => v.isNotEmpty,
            orElse: () => '-',
          ),
      status: status,
      fromServer: true,
      eventId: int.tryParse('${json['id_event'] ?? ''}'),
      hitungan: _hitunganDari(tagNo, json),
    );
  }

  static List<StoCount> _hitunganDari(String tagNo, Map<String, dynamic> json) {
    final hasil = <StoCount>[];
    for (final tim in const ['a', 'b']) {
      final nik = '${json['nik_$tim'] ?? ''}'.trim();
      final waktu = '${json['updated_$tim'] ?? ''}'.trim();
      // Slot dianggap terisi bila ada waktunya - qty 0 yang sah tetap
      // hitungan, sedangkan qty 0 tanpa waktu berarti belum pernah discan.
      if (waktu.isEmpty && nik.isEmpty) continue;
      hasil.add(StoCount(
        tagNo: tagNo,
        nik: nik.isEmpty ? '-' : nik,
        team: tim.toUpperCase(),
        qty: int.tryParse('${json['qty_$tim'] ?? 0}') ?? 0,
        partNumber: '${json['part_number'] ?? '-'}',
        jobNumber: '${json['job_number'] ?? '-'}',
        partName: '${json['material_description'] ?? '-'}',
        area: '${json['area'] ?? '-'}',
        countedAt: DateTime.tryParse(waktu) ?? DateTime.now(),
        syncStatus: SyncStatus.synced,
      ));
    }
    return hasil;
  }
}

/// Alur hitung STO: scan tag -> ambil detail part -> operator mengisi qty ->
/// simpan lokal + antre POST { nik, tag_no, tim, qty }.
class CountRepository {
  CountRepository({
    required this.countDao,
    required this.tagDao,
    required this.outboxDao,
    required this.api,
  });

  final CountDao countDao;
  final TagDao tagDao;
  final OutboxDao outboxDao;
  final ApiGateway api;

  /// Detail tag untuk halaman scan - SELALU dari server.
  ///
  /// Keadaan tag (tercetak, diajukan batal, dibatalkan) diputuskan di server
  /// dan berubah tanpa sepengetahuan perangkat ini: admin menolak pengajuan
  /// dari web, sementara baris lokal masih menulis "diajukan batal"
  /// selamanya. Karena itu TIDAK ADA cadangan lokal di sini - jaringan mati
  /// melempar [ApiException], dan layar mengatakannya apa adanya. Menghitung
  /// tag dengan keadaan yang sudah basi jauh lebih mahal daripada menyuruh
  /// operator menunggu jaringan.
  ///
  /// null hanya berarti satu hal: server menjawab, dan tagnya tidak ada.
  Future<ScannedTag?> lookup(String tagNo, {String? nik}) async {
    final json = await api.fetchTagDetail(tagNo, nik: nik);
    if (json == null) return null;

    final dariServer = ScannedTag.fromJson(tagNo, json);
    await _samakanCatatanLokal(dariServer);
    return dariServer;
  }

  /// Menyamakan status baris lokal dengan keadaan server, bila barisnya ada.
  ///
  /// Hanya statusnya yang disamakan - bukti cetak (nomor batch, waktu cetak)
  /// tetap milik perangkat. Baris yang belum terkirim ke server (masih di
  /// antrean) tidak disentuh: keadaannya memang belum sampai ke sana.
  Future<void> _samakanCatatanLokal(ScannedTag dariServer) async {
    final lokal = await tagDao.findByTagNo(dariServer.tagNo);
    if (lokal == null) return;
    if (lokal.syncStatus != SyncStatus.synced) return;
    final status = dariServer.status;
    if (status == null || status == lokal.status) return;

    await tagDao.timpaDariServer(
      lokal.copyWith(
        status: status,
        // Pengajuan yang ditolak admin: jejaknya di server sudah kosong,
        // jadi di sini pun dikosongkan - kalau tidak, layar riwayat masih
        // menyebut alasan pengajuan yang sudah tidak berlaku.
        cancelReason: status == TagStatus.printed ? '' : lokal.cancelReason,
      ),
    );
  }

  /// Catatan hitung yang TERSIMPAN DI PERANGKAT INI untuk [tagNo].
  ///
  /// BUKAN sumber tampilan: angka yang ditampilkan layar scan diambil dari
  /// `hitungan` pada jawaban server ([ScannedTag.hitungan]), karena tim lain
  /// memakai handheld lain. Keduanya di bawah ini hanya dipakai aturan tulis
  /// (siapa yang boleh mengoreksi) sebelum kiriman dibuat.
  Future<List<StoCount>> countsForTag(String tagNo) => countDao.byTag(tagNo);

  Future<StoCount?> myTeamCount(String tagNo, AppUser user) =>
      countDao.findByTagAndTeam(tagNo, user.team);

  /// Menyimpan hasil hitung.
  ///
  /// Aturan:
  /// - tim lain boleh menghitung tag yang sama (baris terpisah);
  /// - dalam satu tim hanya pencatat pertama yang boleh mengoreksi angkanya.
  Future<StoCount> submit({
    required ScannedTag tag,
    required AppUser user,
    required int qty,
  }) async {
    if (!user.hasTeam) {
      throw CountRuleException(
        'Tim untuk NIK ${user.nik} belum diatur admin. Minta admin '
        'mengisinya lewat menu Setting > User.',
      );
    }
    if (qty < 0) {
      throw CountRuleException('Qty tidak boleh negatif.');
    }
    if (!tag.bolehDihitung) {
      throw CountRuleException(tag.alasanTidakBolehDihitung);
    }

    final now = DateTime.now();

    // Pemilik angka diputuskan dari jawaban SERVER, bukan dari catatan
    // perangkat ini. Rekan setim memakai handheld lain, jadi database lokal
    // tidak pernah memuat angkanya - memeriksa lokal saja membuat penjaga ini
    // selalu lolos, dan penolakannya baru terasa setelah kiriman ditolak
    // server. Catatan lokal tetap dicari, tapi hanya untuk menemukan baris
    // yang akan diperbarui.
    final milikServer = tag.fromServer ? tag.hitunganTim(user.team) : null;
    final lokal = await countDao.findByTagAndTeam(tag.tagNo, user.team);
    final pemilik = milikServer ?? lokal;

    if (pemilik != null && pemilik.nik != user.nik) {
      throw CountRuleException(
        'Tag ${tag.tagNo} sudah dihitung ${pemilik.nik} dari ${pemilik.team}. '
        'Koreksi hanya boleh oleh pencatatnya.',
      );
    }

    // Angka yang sudah ada di server tapi belum pernah tercatat di perangkat
    // ini (operator yang sama, handheld berbeda) tetap ditulis sebagai baris
    // baru - id milik server tidak boleh dipakai sebagai id lokal.
    final existing = lokal;

    final record = existing == null
        ? StoCount(
            tagNo: tag.tagNo,
            nik: user.nik,
            team: user.team,
            qty: qty,
            partNumber: tag.partNumber,
            jobNumber: tag.jobNumber,
            partName: tag.partName,
            area: tag.area,
            unit: tag.unit,
            countedAt: now,
          )
        : existing.copyWith(
            qty: qty,
            updatedAt: now,
            syncStatus: SyncStatus.pending,
          );

    final saved = await countDao.save(record);
    await outboxDao.enqueue(
      OutboxType.countSubmitted,
      saved.tagNo,
      saved.toApiJson(),
    );
    return saved;
  }

  /// Mengoreksi angka sebuah catatan yang sudah ada di riwayat.
  ///
  /// Berbeda dengan [submit] yang berangkat dari hasil scan, koreksi ini
  /// berangkat dari baris riwayat - yang bisa saja dicatat lewat handheld
  /// lain, sehingga tidak ada padanannya di database perangkat ini. Karena
  /// itu barisnya dicari dulu; kalau tidak ada, dibuat sebagai catatan baru
  /// dengan waktu asli yang tetap dipertahankan.
  ///
  /// Aturan pemiliknya sama dengan di server: hanya NIK pencatat yang boleh
  /// mengubah angkanya. Penjagaan di sini hanya supaya penolakannya terasa
  /// seketika - server tetap memeriksa ulang.
  Future<StoCount> ubahQty({
    required StoCount lama,
    required AppUser user,
    required int qty,
  }) async {
    if (lama.nik != user.nik) {
      throw CountRuleException(
        'Angka ${lama.tagNo} dicatat ${lama.nik}. Koreksi hanya boleh '
        'oleh pencatatnya.',
      );
    }
    if (qty < 0) {
      throw CountRuleException('Qty tidak boleh negatif.');
    }
    if (qty == lama.qty) {
      throw CountRuleException('Angkanya sama dengan yang tersimpan.');
    }

    final lokal = await countDao.findByTagAndTeam(lama.tagNo, lama.team);
    final sekarang = DateTime.now();

    // Baris riwayat membawa id milik SERVER. Kalau catatannya belum pernah
    // ada di perangkat ini, id itu tidak boleh ikut: nomornya akan mengarah
    // ke baris lokal milik tag lain yang kebetulan bernomor sama.
    final record = lokal != null
        ? lokal.copyWith(
            qty: qty,
            updatedAt: sekarang,
            syncStatus: SyncStatus.pending,
          )
        : StoCount(
            tagNo: lama.tagNo,
            nik: lama.nik,
            team: lama.team,
            qty: qty,
            partNumber: lama.partNumber,
            jobNumber: lama.jobNumber,
            partName: lama.partName,
            area: lama.area,
            unit: lama.unit,
            countedAt: lama.countedAt,
            updatedAt: sekarang,
          );

    final saved = await countDao.save(record);
    await outboxDao.enqueue(
      OutboxType.countSubmitted,
      saved.tagNo,
      saved.toApiJson(),
    );
    return saved;
  }

  /// Riwayat scan dari server. Melempar [ApiException] bila server diam.
  ///
  /// Hasil hitung tim A dan tim B datang dari handheld berbeda, jadi catatan
  /// satu perangkat TIDAK PERNAH utuh - menampilkannya sebagai "riwayat"
  /// hanya memberi rasa lengkap yang keliru. Tidak ada cadangan lokal.
  Future<List<StoCount>> history({
    int limit = 200,
    String? keyword,
    AppUser? user,
  }) {
    // Operator hanya melihat hasil hitungnya sendiri - ia hanya bertanggung
    // jawab atas angkanya, dan daftar bercampur menyulitkan saat mencari
    // catatan yang mau dikoreksi. Admin melihat semuanya, karena dialah yang
    // memeriksa jalannya STO.
    return api.fetchScanHistory(
      nik: (user?.isAdmin ?? false) ? null : user?.nik,
      keyword: keyword,
      limit: limit,
    );
  }

  /// Ringkasan hari ini, dihitung dari riwayat server.
  ///
  /// Angkanya harus sama di semua handheld; menghitungnya dari catatan lokal
  /// membuat tiap perangkat melaporkan angka yang berbeda.
  Future<Map<String, int>> todaySummary({AppUser? user}) async {
    final semua = await api.fetchScanHistory(
      nik: (user?.isAdmin ?? false) ? null : user?.nik,
      limit: 500,
    );
    final kini = DateTime.now();
    final hariIni = semua.where(
      (c) =>
          c.countedAt.year == kini.year &&
          c.countedAt.month == kini.month &&
          c.countedAt.day == kini.day,
    );

    return {
      'scan': hariIni.length,
      'qty': hariIni.fold<int>(0, (jumlah, c) => jumlah + c.qty),
    };
  }
}
