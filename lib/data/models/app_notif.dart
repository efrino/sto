/// Satu notifikasi dari MIMS (Admin > STO > Notifikasi Aplikasi).
class AppNotif {
  const AppNotif({
    required this.id,
    required this.judul,
    required this.isi,
    this.kategori = 'pengumuman',
    this.tujuan = '',
    this.gambar,
    this.labelTombol,
    this.dikirim,
    this.dibaca = false,
  });

  factory AppNotif.fromJson(Map<String, dynamic> j) => AppNotif(
        id: int.tryParse('${j['id']}') ?? 0,
        judul: '${j['title'] ?? ''}',
        isi: '${j['body'] ?? ''}',
        kategori: '${j['category'] ?? 'pengumuman'}',
        tujuan: '${j['deep_link'] ?? ''}',
        gambar: j['image_url'] as String?,
        labelTombol: j['cta_label'] as String?,
        dikirim: DateTime.tryParse('${j['sent_at'] ?? ''}'),
        dibaca: j['read_at'] != null,
      );

  final int id;
  final String judul;
  final String isi;

  /// pengumuman | pengingat | penting | sistem
  final String kategori;

  /// Kunci menu tujuan, lihat `MenuTujuan`. Kosong = tidak mengarah ke menu.
  final String tujuan;
  final String? gambar;
  final String? labelTombol;
  final DateTime? dikirim;
  final bool dibaca;

  AppNotif sudahDibaca() => AppNotif(
        id: id,
        judul: judul,
        isi: isi,
        kategori: kategori,
        tujuan: tujuan,
        gambar: gambar,
        labelTombol: labelTombol,
        dikirim: dikirim,
        dibaca: true,
      );
}
