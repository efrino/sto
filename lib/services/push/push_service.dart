import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Pesan saat aplikasi tertutup. Android sudah menampilkannya sendiri dari
/// payload `notification`, jadi di sini cukup kosong.
@pragma('vm:entry-point')
Future<void> _pesanLatar(RemoteMessage pesan) async {}

/// Push notification dari MIMS (Admin > STO > Notifikasi Aplikasi).
///
/// Tanpa registri token di server. Handheld berlangganan topik [topikSemua],
/// dan topik milik operator selama operator itu login di sini. Isi yang sama
/// selalu ada di layar Notifikasi, jadi handheld tanpa Google Play Services
/// atau tanpa internet tetap bisa membacanya di sana.
class PushService {
  PushService._();

  /// Sama dengan Fcm::TOPIC di sto-v2.
  static const topikSemua = 'sto-app';

  /// Topik satu operator. Aturannya sama dengan Fcm::topikUser di sto-v2.
  static String topikUser(String nik) =>
      'sto-user-${nik.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9\-_.~%]'), '')}';

  static const _kTopik = 'push_topik_user';

  /// Satu saluran per kategori, supaya operator bisa mematikan salah satunya
  /// di pengaturan Android. Id-nya `sto_<kategori>`, sama dengan sto-v2.
  static const _saluran = [
    AndroidNotificationChannel(
      'sto_pesan',
      'Pesan',
      description: 'Pesan pribadi dan pengumuman di menu Pesan',
      importance: Importance.high,
    ),
    AndroidNotificationChannel(
      'sto_penting',
      'Penting',
      description: 'Pemberitahuan mendesak',
      importance: Importance.max,
    ),
    AndroidNotificationChannel(
      'sto_pengingat',
      'Pengingat',
      description: 'Pengingat rutin',
      importance: Importance.high,
    ),
    AndroidNotificationChannel(
      'sto_pengumuman',
      'Pengumuman',
      description: 'Pengumuman dari kantor',
      importance: Importance.high,
    ),
    AndroidNotificationChannel(
      'sto_sistem',
      'Sistem',
      description: 'Pemeliharaan dan pembaruan aplikasi',
    ),
  ];

  static final _lokal = FlutterLocalNotificationsPlugin();
  static bool _mulai = false;
  static final _siap = Completer<bool>();

  /// [saatDiketuk] menerima payload `data` notifikasi yang diketuk;
  /// [saatMasuk] dipanggil ketika push tiba selagi aplikasi terbuka, dan
  /// membalas apakah notifikasinya perlu ditampilkan.
  ///
  /// Kegagalan apa pun didiamkan: tanpa push aplikasi tetap jalan normal.
  static Future<void> mulai({
    required void Function(Map<String, dynamic> data) saatDiketuk,
    required bool Function(Map<String, dynamic> data) saatMasuk,
  }) async {
    if (_mulai) return;
    _mulai = true;
    try {
      // Gagal bila APK dibangun tanpa android/app/google-services.json.
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(_pesanLatar);

      await _lokal.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notifikasi'),
        ),
        onDidReceiveNotificationResponse: (r) =>
            saatDiketuk(_dariPayload(r.payload)),
      );
      final android = _lokal.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      for (final s in _saluran) {
        await android?.createNotificationChannel(s);
      }

      FirebaseMessaging.onMessage.listen((pesan) {
        if (saatMasuk(pesan.data)) unawaited(_tampilkan(pesan));
      });
      FirebaseMessaging.onMessageOpenedApp
          .listen((pesan) => saatDiketuk(pesan.data));
      _siap.complete(true);

      final pembuka = await _notifPembuka();
      if (pembuka != null) saatDiketuk(pembuka);

      // Langganan tidak menunggu jawaban izin: dialognya bisa dibiarkan lama.
      unawaited(_langganan());
      await android?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('[Push] tidak aktif: $e');
      if (!_siap.isCompleted) _siap.complete(false);
    }
  }

  static Map<String, dynamic> _dariPayload(String? payload) {
    try {
      final d = jsonDecode(payload ?? '');
      return d is Map ? Map<String, dynamic>.from(d) : const {};
    } on FormatException {
      return const {};
    }
  }

  /// Payload notifikasi yang membuka aplikasi dari keadaan tertutup total,
  /// null bila aplikasi dibuka biasa. Yang ditampilkan Android dan yang
  /// ditampilkan [_tampilkan] dilaporkan lewat jalur berbeda.
  static Future<Map<String, dynamic>?> _notifPembuka() async {
    try {
      final pesan = await FirebaseMessaging.instance.getInitialMessage();
      if (pesan != null) return pesan.data;
      final d = await _lokal.getNotificationAppLaunchDetails();
      return d?.didNotificationLaunchApp ?? false
          ? _dariPayload(d!.notificationResponse?.payload)
          : null;
    } catch (e) {
      debugPrint('[Push] gagal membaca notifikasi pembuka: $e');
      return null;
    }
  }

  static Future<void> _langganan() async {
    try {
      await FirebaseMessaging.instance.subscribeToTopic(topikSemua);
      debugPrint('[Push] berlangganan $topikSemua');
    } catch (e) {
      debugPrint('[Push] gagal berlangganan: $e');
    }
  }

  // ------------------------------------------------------- topik operator

  static String? _diminta;
  static bool _menyamakan = false;
  static bool _beres = false;

  /// Samakan langganan dengan operator yang login; null = tidak ada.
  ///
  /// Boleh dipanggil sesering apa pun: tanpa perubahan tidak ada yang
  /// dikerjakan, dan yang tadinya gagal (jaringan putus) dicoba lagi.
  static Future<void> ikutiUser(String? nik) async {
    final topik = nik == null || nik.isEmpty ? null : topikUser(nik);
    if (topik != _diminta) _beres = false;
    _diminta = topik;
    if (_beres || _menyamakan) return;
    _menyamakan = true;
    try {
      if (!await _siap.future) return;
      while (!_beres) {
        final tujuan = _diminta;
        await _samakan(tujuan);
        _beres = tujuan == _diminta;
      }
    } catch (e) {
      debugPrint('[Push] gagal menyamakan topik operator: $e');
    } finally {
      _menyamakan = false;
    }
  }

  static Future<void> _samakan(String? tujuan) async {
    const batas = Duration(seconds: 30);
    final prefs = await SharedPreferences.getInstance();
    // Topik dicatat sebelum berlangganan dan dihapus sesudah berhenti. Yang
    // tersisa karena aplikasi mati di tengah jalan dibereskan berikutnya,
    // supaya handheld tidak terus menerima milik operator lama.
    final tercatat = prefs.getStringList(_kTopik) ?? const [];
    for (final lama in tercatat.where((t) => t != tujuan)) {
      await FirebaseMessaging.instance
          .unsubscribeFromTopic(lama)
          .timeout(batas);
    }
    await prefs.setStringList(_kTopik, [?tujuan]);
    if (tujuan == null) return;
    await FirebaseMessaging.instance.subscribeToTopic(tujuan).timeout(batas);
    debugPrint('[Push] berlangganan topik operator');
  }

  // ---------------------------------------------------------- menampilkan

  /// Saat aplikasi terbuka Android tidak menampilkan pesan FCM, jadi
  /// ditampilkan sendiri.
  static Future<void> _tampilkan(RemoteMessage pesan) async {
    final n = pesan.notification;
    if (n == null) return;
    try {
      final s = _saluran.firstWhere(
        (s) => s.id == n.android?.channelId,
        orElse: () => _saluran.firstWhere((s) => s.id == 'sto_pengumuman'),
      );
      final gambar = await _unduh(n.android?.imageUrl);
      // Notifikasi pesan memakai id dan tag yang sama dengan yang dipasang
      // Android saat aplikasi tertutup: satu percakapan satu notifikasi.
      final tag = pesan.data['jenis'] == 'chat'
          ? _tagChat('${pesan.data['room']}')
          : null;
      await _lokal.show(
        id: tag != null
            ? 0
            : (pesan.data['notif_id'] ?? pesan.messageId).hashCode &
                0x7fffffff,
        title: n.title,
        body: n.body,
        payload: jsonEncode(pesan.data),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            s.id,
            s.name,
            tag: tag,
            channelDescription: s.description,
            importance: s.importance,
            priority: Priority.high,
            largeIcon: gambar,
            styleInformation: gambar == null
                ? BigTextStyleInformation(n.body ?? '')
                : BigPictureStyleInformation(gambar, hideExpandedLargeIcon: true),
          ),
        ),
      );
    } catch (e) {
      debugPrint('[Push] gagal menampilkan: $e');
    }
  }

  static String _tagChat(String ruang) => 'chat-$ruang';

  /// Percakapan [ruang] sudah dibaca: notifikasinya tidak perlu tersisa.
  static Future<void> hapusNotifChat(int ruang) =>
      _hapus(() => _lokal.cancel(id: 0, tag: _tagChat('$ruang')));

  /// Handheld dipakai bergantian: pesan milik operator sebelumnya tidak boleh
  /// tetap terbaca di layar notifikasi.
  static Future<void> hapusSemuaNotif() => _hapus(_lokal.cancelAll);

  static Future<void> _hapus(Future<void> Function() kerja) async {
    if (!_mulai) return;
    try {
      if (await _siap.future) await kerja();
    } catch (e) {
      debugPrint('[Push] gagal menghapus notifikasi: $e');
    }
  }

  static Future<ByteArrayAndroidBitmap?> _unduh(String? url) async {
    if (url == null || url.isEmpty) return null;
    try {
      final res =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 8));
      return res.statusCode == 200 && res.bodyBytes.length < 2 * 1024 * 1024
          ? ByteArrayAndroidBitmap(res.bodyBytes)
          : null;
    } catch (e) {
      debugPrint('[Push] gambar gagal diunduh: $e');
      return null;
    }
  }
}
