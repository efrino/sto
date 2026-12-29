import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app.dart';
import '../../data/models/pesan.dart';
import '../../features/chat/chat_room_page.dart';
import '../../state/admin_provider.dart';
import '../../state/chat_provider.dart';
import '../../state/notif_provider.dart';
import '../../state/session_provider.dart';
import 'app_navigator.dart';
import 'menu_tujuan.dart';

/// Membuka menu tujuan ketika notifikasi diketuk.
///
/// Ketukan bisa datang saat beranda belum ada: aplikasi baru dibuka dari
/// keadaan tertutup (splash masih berjalan) atau belum ada yang login. Menu
/// yang dibuka saat itu akan tertimpa perpindahan layar berikutnya, jadi
/// permintaannya disimpan dan dijalankan begitu beranda tampil.
class BukaNotif {
  BukaNotif._();

  // Dihitung, bukan bool: saat beranda diganti beranda baru, yang baru tampil
  // lebih dulu sebelum yang lama dibuang.
  static int _beranda = 0;
  static Map<String, dynamic>? _tertunda;

  /// [data] adalah payload `data` FCM: `notif_id` dan `deep_link`, atau
  /// `jenis: chat` dengan pengirimnya untuk pesan.
  static void minta(Map<String, dynamic> data) {
    final context = AppNavigator.key.currentContext;
    final sesi = context?.read<SessionProvider>();
    if (_beranda == 0 || context == null || sesi?.user == null) {
      _tertunda = data;
      return;
    }
    final id = int.tryParse('${data['notif_id'] ?? ''}');
    if (id != null) {
      unawaited(context.read<NotifProvider>().tandaiDibaca(sesi!.user!.nik, id));
    }
    // Ganti PIN wajib tidak boleh terlewati lewat notifikasi.
    if (sesi!.pinHarusGanti) return;
    final chat = _chat(data);
    if (chat == null) {
      bukaMenu(context, '${data['deep_link'] ?? ''}');
    } else if (chat == Tujuan.orang(sesi.user!.nik)) {
      _buka(AppRoutes.chat);
    } else {
      ChatRoomPage.bukaDari(AppNavigator.key.currentState!, chat);
    }
  }

  /// Percakapan yang dimaksud push, null bila bukan push pesan.
  static Tujuan? _chat(Map<String, dynamic> data) => data['jenis'] != 'chat'
      ? null
      : data['umum'] == '1'
          ? const Tujuan.umum()
          : Tujuan.orang('${data['nik'] ?? ''}');

  /// Push tiba selagi aplikasi terbuka: layar yang bersangkutan diperbarui.
  /// Membalas apakah notifikasinya masih perlu ditampilkan.
  static bool masuk(Map<String, dynamic> data) {
    final context = AppNavigator.key.currentContext;
    final nik = context?.read<SessionProvider>().user?.nik;
    final tujuan = _chat(data);
    if (context == null || nik == null) return tujuan == null || tujuan.umum;
    if (tujuan == null) {
      unawaited(context.read<NotifProvider>().muat(nik));
      return true;
    }
    final chat = context.read<ChatProvider>()..sinyal();
    // Pengumuman sampai ke semua handheld, termasuk pengirimnya sendiri.
    return !chat.milikSaya('${data['nik']}') && !chat.sedangDibuka(tujuan);
  }

  /// Buka menu berkunci [tujuan], atau daftar notifikasi bila kosong, tidak
  /// dikenal, atau tidak boleh dibuka operator ini.
  static void bukaMenu(BuildContext context, String tujuan) {
    final menu = MenuTujuan.dari(tujuan);
    final user = context.read<SessionProvider>().user;
    if (user == null) return;

    String? halangan;
    if (menu != null && !menu.boleh(user)) {
      halangan = 'Anda tidak punya akses ke menu ${menu.label}.';
    } else if (menu != null &&
        menu.butuhEvent &&
        !context.read<AdminProvider>().hasActiveEvent) {
      halangan = 'Menu ${menu.label} belum bisa dibuka: tidak ada event STO '
          'yang berjalan.';
    }
    if (halangan != null) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(halangan)));
    }
    _buka(menu == null || halangan != null ? AppRoutes.notif : menu.route);
  }

  static void _buka(String route) {
    final nav = AppNavigator.key.currentState;
    if (nav == null) return;
    String? teratas;
    nav.popUntil((r) {
      teratas = r.settings.name;
      return true;
    });
    // Sudah di menu itu: dibiarkan, supaya isian yang belum disimpan tidak
    // hilang dan layarnya tidak bertumpuk.
    if (teratas != route) nav.pushNamed(route);
  }

  /// Dipanggil beranda setelah tampil.
  static void berandaTampil() {
    _beranda++;
    final data = _tertunda;
    if (data == null) return;
    _tertunda = null;
    minta(data);
  }

  /// Dipanggil beranda saat dibuang.
  static void berandaDibuang() => _beranda--;

  @visibleForTesting
  static void reset() {
    _beranda = 0;
    _tertunda = null;
  }
}
