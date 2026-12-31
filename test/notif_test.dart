import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:sto_prep/app.dart';
import 'package:sto_prep/core/navigation/app_navigator.dart';
import 'package:sto_prep/core/navigation/buka_notif.dart';
import 'package:sto_prep/core/navigation/menu_tujuan.dart';
import 'package:sto_prep/data/models/app_user.dart';
import 'package:sto_prep/data/remote/notif_api.dart';
import 'package:sto_prep/features/notif/notif_page.dart';
import 'package:sto_prep/services/push/push_service.dart';
import 'package:sto_prep/state/admin_provider.dart';
import 'package:sto_prep/state/notif_provider.dart';
import 'package:sto_prep/state/session_provider.dart';

class _Sesi extends Fake with ChangeNotifier implements SessionProvider {
  _Sesi(this.user);

  @override
  AppUser? user;

  @override
  bool pinHarusGanti = false;
}

class _Admin extends Fake with ChangeNotifier implements AdminProvider {
  @override
  bool hasActiveEvent = true;
}

AppUser _operator([List<AppPermission> izin = const [AppPermission.scan]]) =>
    AppUser(
      nik: 'M.1',
      name: 'Operator',
      department: '',
      section: '',
      role: UserRole.operator,
      permissions: izin,
    );

void main() {
  late _Sesi sesi;
  late _Admin admin;
  late List<http.Request> permintaan;
  late Map<String, List<Map<String, Object?>>> server;

  setUp(() {
    BukaNotif.reset();
    sesi = _Sesi(_operator());
    admin = _Admin();
    permintaan = [];
    server = {
      'M.1': [
        {
          'id': 7, 'title': 'Mulai scan', 'body': 'Area WELD', //
          'category': 'penting', 'deep_link': 'scan', 'cta_label': null,
          'image_url': null, 'sent_at': '2026-12-29 08:00:00', 'read_at': null,
        },
        {
          'id': 6, 'title': 'Info', 'body': 'Tanpa menu', //
          'category': 'pengumuman', 'deep_link': null, 'cta_label': null,
          'image_url': null, 'sent_at': '2026-12-28 08:00:00',
          'read_at': '2026-12-28 09:00:00',
        },
      ],
      'M.2': [],
    };
  });

  NotifApi api() => NotifApi(
        client: MockClient((r) async {
          permintaan.add(r);
          return http.Response(
            jsonEncode({
              'status': 'success',
              'data': server[r.url.queryParameters['nik']],
            }),
            200,
          );
        }),
      );

  Future<NotifProvider> pasang(
    WidgetTester tester, {
    String awal = AppRoutes.home,
  }) async {
    final notif = NotifProvider(api());
    Widget layar(String teks) => Scaffold(body: Text(teks));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SessionProvider>.value(value: sesi),
          ChangeNotifierProvider<AdminProvider>.value(value: admin),
          ChangeNotifierProvider.value(value: notif),
        ],
        child: MaterialApp(
          navigatorKey: AppNavigator.key,
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute(
              settings: RouteSettings(name: awal),
              builder: (_) => layar(awal),
            ),
          ],
          routes: {
            AppRoutes.home: (_) => layar(AppRoutes.home),
            AppRoutes.notif: (_) => const NotifPage(),
            for (final m in MenuTujuan.values) m.route: (_) => layar(m.route),
          },
        ),
      ),
    );
    return notif;
  }

  test('kunci menu sama dengan AppNotifAdmin::TUJUAN di sto-v2', () {
    expect(MenuTujuan.values.map((m) => m.kunci), [
      'pesan', 'siapkan', 'scan', 'batal', 'siapkan-ok', 'scan-ok', //
      'batal-ok', 'riwayat', 'setting', 'event',
    ]);
  });

  test('topik operator sama dengan Fcm::topikUser di sto-v2', () {
    expect(PushService.topikUser('e.9948'), 'sto-user-E.9948');
    expect(PushService.topikUser('UJI 5'), 'sto-user-UJI5');
  });

  testWidgets('diketuk: menu tujuan terbuka dan ditandai dibaca',
      (tester) async {
    await pasang(tester);
    BukaNotif.berandaTampil();
    BukaNotif.minta({'notif_id': '7', 'deep_link': 'scan'});
    await tester.pumpAndSettle();
    expect(find.text(AppRoutes.scan), findsOneWidget);
    expect(jsonDecode(permintaan.single.body), {'nik': 'M.1', 'id': 7});
  });

  testWidgets('ketukan saat splash menunggu beranda, sekali saja',
      (tester) async {
    await pasang(tester, awal: AppRoutes.splash);
    BukaNotif.minta({'deep_link': 'pesan'});
    await tester.pumpAndSettle();
    expect(find.text(AppRoutes.chat), findsNothing);

    AppNavigator.key.currentState!.pushReplacementNamed(AppRoutes.home);
    await tester.pumpAndSettle();
    BukaNotif.berandaTampil();
    await tester.pumpAndSettle();
    expect(find.text(AppRoutes.chat), findsOneWidget);

    AppNavigator.key.currentState!.pop();
    await tester.pumpAndSettle();
    // Beranda baru tampil sebelum yang lama dibuang.
    BukaNotif.berandaTampil();
    BukaNotif.berandaDibuang();
    await tester.pumpAndSettle();
    expect(find.text(AppRoutes.home), findsOneWidget);
  });

  testWidgets('menu yang sudah terbuka tidak ditumpuk atau dibuka ulang',
      (tester) async {
    await pasang(tester);
    BukaNotif.berandaTampil();
    BukaNotif.minta({'deep_link': 'scan'});
    await tester.pumpAndSettle();
    final elemen = tester.element(find.text(AppRoutes.scan));
    BukaNotif.minta({'deep_link': 'scan'});
    await tester.pumpAndSettle();
    expect(tester.element(find.text(AppRoutes.scan)), same(elemen));
    AppNavigator.key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text(AppRoutes.home), findsOneWidget);
  });

  testWidgets('tanpa izin: daftar notifikasi dengan keterangan',
      (tester) async {
    await pasang(tester);
    BukaNotif.berandaTampil();
    BukaNotif.minta({'deep_link': 'setting'});
    await tester.pumpAndSettle();
    expect(find.byType(NotifPage), findsOneWidget);
    expect(find.textContaining('tidak punya akses ke menu Setting'),
        findsOneWidget);
  });

  testWidgets('menu kerja tanpa event berjalan tidak dibuka', (tester) async {
    admin.hasActiveEvent = false;
    await pasang(tester);
    BukaNotif.berandaTampil();
    BukaNotif.minta({'deep_link': 'scan'});
    await tester.pumpAndSettle();
    expect(find.byType(NotifPage), findsOneWidget);
    expect(find.textContaining('tidak ada event STO'), findsOneWidget);
  });

  testWidgets('tujuan kosong atau tidak dikenal: daftar notifikasi',
      (tester) async {
    await pasang(tester);
    BukaNotif.berandaTampil();
    BukaNotif.minta({'deep_link': 'menu-masa-depan'});
    await tester.pumpAndSettle();
    expect(find.byType(NotifPage), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('ganti PIN wajib tidak terlewati lewat notifikasi',
      (tester) async {
    sesi.pinHarusGanti = true;
    await pasang(tester);
    BukaNotif.berandaTampil();
    BukaNotif.minta({'deep_link': 'pesan'});
    await tester.pumpAndSettle();
    expect(find.text(AppRoutes.home), findsOneWidget);
  });

  testWidgets('daftar: buka rincian, dibaca, lalu ke menu', (tester) async {
    final notif = await pasang(tester);
    BukaNotif.berandaTampil();
    AppNavigator.key.currentState!.pushNamed(AppRoutes.notif);
    await tester.pumpAndSettle();
    expect(notif.belumDibaca, 1);

    await tester.tap(find.text('Mulai scan'));
    await tester.pumpAndSettle();
    expect(notif.belumDibaca, 0);
    await tester.tap(find.text('Buka Scan Tag STO'));
    await tester.pumpAndSettle();
    expect(find.text(AppRoutes.scan), findsOneWidget);

    AppNavigator.key.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Info'));
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton), findsNothing);
  });

  test('ganti operator: milik operator lama tidak terbawa', () async {
    final notif = NotifProvider(api());
    await notif.muat('M.1');
    expect(notif.daftar, hasLength(2));
    final tunggu = notif.muat('M.2');
    expect(notif.daftar, isEmpty);
    await tunggu;
    expect(notif.daftar, isEmpty);
  });

  test('ditandai dibaca selagi daftar dimuat: tidak kembali belum dibaca',
      () async {
    final notif = NotifProvider(NotifApi(
      client: MockClient((r) async {
        if (r.method == 'POST') {
          await Future<void>.delayed(const Duration(milliseconds: 40));
          server['M.1']!.first['read_at'] = '2026-12-29 10:00:00';
          return http.Response(jsonEncode({'status': 'success'}), 200);
        }
        // Isi dibaca saat permintaan tiba, jawabannya sampai belakangan.
        final isi = jsonEncode({'status': 'success', 'data': server['M.1']});
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return http.Response(isi, 200);
      }),
    ));
    await notif.muat('M.1');
    expect(notif.belumDibaca, 1);
    final sebelum = notif.muat('M.1');
    final tanda = notif.tandaiDibaca('M.1', 7);
    final sesudah = notif.muat('M.1');
    await Future.wait([sebelum, tanda, sesudah]);
    expect(notif.belumDibaca, 0);
  });

  test('ulang muat gagal: jawaban basi tidak memunculkan titik lagi',
      () async {
    var ambil = 0;
    final notif = NotifProvider(NotifApi(
      client: MockClient((r) async {
        if (r.method == 'POST') {
          await Future<void>.delayed(const Duration(milliseconds: 40));
          return http.Response(jsonEncode({'status': 'success'}), 200);
        }
        ambil++;
        // Pengambilan pertama dan kedua berhasil dengan isi "belum dibaca",
        // pengambilan ulang setelah pencatatan gagal.
        if (ambil >= 3) return http.Response('gangguan', 503);
        final isi = jsonEncode({'status': 'success', 'data': server['M.1']});
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return http.Response(isi, 200);
      }),
    ));
    await notif.muat('M.1');
    expect(notif.belumDibaca, 1);
    final muat = notif.muat('M.1');
    final tanda = notif.tandaiDibaca('M.1', 7);
    await Future.wait([muat, tanda]);
    expect(ambil, 3);
    expect(notif.belumDibaca, 0);
    expect(notif.gagal, isTrue);
  });

  test('gagal memuat: daftar lama dipertahankan', () async {
    var hidup = true;
    final notif = NotifProvider(NotifApi(
      client: MockClient((_) async => hidup
          ? http.Response(
              jsonEncode({'status': 'success', 'data': server['M.1']}), 200)
          : http.Response('gangguan', 503)),
    ));
    await notif.muat('M.1');
    hidup = false;
    await notif.muat('M.1');
    expect(notif.gagal, isTrue);
    expect(notif.daftar, hasLength(2));
  });
}
