import '../../app.dart';
import '../../data/models/app_user.dart';

/// Menu yang bisa dituju sebuah notifikasi.
///
/// [kunci] dikirim server sebagai `deep_link` dan harus sama dengan
/// AppNotifAdmin::TUJUAN di sto-v2.
enum MenuTujuan {
  pesan('pesan', 'Pesan', AppRoutes.chat),
  siapkan('siapkan', 'Siapkan Tag STO', AppRoutes.search),
  scan('scan', 'Scan Tag STO', AppRoutes.scan),
  batal('batal', 'Batal Tag STO', AppRoutes.cancel),
  siapkanOk('siapkan-ok', 'Siapkan Tag OK', AppRoutes.siapkanTagOk),
  scanOk('scan-ok', 'Scan Tag OK', AppRoutes.scanTagOk),
  batalOk('batal-ok', 'Batal Tag OK', AppRoutes.batalTagOk),
  riwayat('riwayat', 'Riwayat', AppRoutes.history),
  setting('setting', 'Setting', AppRoutes.settings),
  event('event', 'Event STO', AppRoutes.adminEvents);

  const MenuTujuan(this.kunci, this.label, this.route);

  final String kunci;
  final String label;
  final String route;

  /// Null untuk kunci kosong atau yang belum dikenal versi aplikasi ini.
  static MenuTujuan? dari(String? kunci) =>
      values.where((m) => m.kunci == kunci?.trim()).firstOrNull;

  /// Aturannya sama dengan kartu yang tampil di beranda.
  bool boleh(AppUser user) => switch (this) {
        pesan || riwayat => true,
        siapkan => user.canPrepare,
        scan => user.canScan,
        batal => user.canCancel,
        siapkanOk => user.canPrepareOk,
        scanOk => user.canScanOk,
        batalOk => user.canCancelOk,
        setting || event => user.isAdmin,
      };

  /// Kartu kerja hanya ada di beranda selama ada event berjalan.
  bool get butuhEvent => switch (this) {
        pesan || riwayat || setting || event => false,
        _ => true,
      };
}
