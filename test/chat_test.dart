import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sto_prep/app.dart';
import 'package:sto_prep/core/navigation/app_navigator.dart';
import 'package:sto_prep/core/navigation/buka_notif.dart';
import 'package:sto_prep/data/models/app_user.dart';
import 'package:sto_prep/data/models/pesan.dart';
import 'package:sto_prep/data/remote/pesan_api.dart';
import 'package:sto_prep/features/chat/chat_page.dart';
import 'package:sto_prep/features/chat/chat_widgets.dart';
import 'package:sto_prep/state/chat_provider.dart';
import 'package:sto_prep/state/session_provider.dart';

class _Sesi extends Fake with ChangeNotifier implements SessionProvider {
  @override
  AppUser? user = const AppUser(
    nik: 'M.1',
    name: 'Operator',
    department: '',
    section: '',
    role: UserRole.operator,
  );

  @override
  bool pinHarusGanti = false;
}

/// Tiruan api/app/chat: ruang 1 = Pengumuman, ruang 2 = M.1 dengan E.9948.
class _Server {
  final pesan = <Map<String, Object?>>[];
  final permintaan = <http.Request>[];
  bool putus = false;
  (int, String)? tolak;
  int dibaca = 0;
  int sampai = 0;
  int belum = 0;

  /// Sebanyak ini permintaan isi percakapan berikutnya gagal di jaringan.
  int gagalIsi = 0;

  /// Selama terisi, jawaban daftar percakapan tertahan di jalan.
  Completer<void>? tahanDaftar;

  /// Dijalankan tepat sebelum pesan baru dicatat.
  void Function()? sebelumSimpan;

  Map<String, Object?> tambah(String dari, String isi,
      {int ruang = 2, String? clientId}) {
    final p = {
      'id': pesan.length + 1, 'room': ruang, 'from': dari, //
      'client_id': clientId, 'body': isi, 'image_url': null,
      'created_at': '2026-12-29 08:0${pesan.length % 10}:00',
      'deleted': false, 'from_admin': dari == 'E.9948', 'reply': null,
    };
    pesan.add(p);
    return p;
  }

  static const lawan = {
    'nik': 'E.9948', 'admin': true, 'tim': '', 'online': true, //
    'seen_at': '2026-12-29 08:00:00',
  };

  Future<http.Response> layani(http.Request r) async {
    permintaan.add(r);
    if (putus) throw http.ClientException('putus');
    http.Response jawab(Map<String, Object?> j, [int kode = 200]) =>
        http.Response(jsonEncode(j), kode,
            headers: {'content-type': 'application/json; charset=utf-8'});
    final q = r.url.queryParameters;
    final b = r.method == 'POST'
        ? jsonDecode(r.body) as Map<String, dynamic>
        : const <String, dynamic>{};
    switch (r.url.pathSegments.last) {
      case 'rooms':
        final jawaban = jawab({
          'status': 'success',
          'data': [
            if (pesan.any((p) => p['room'] == 2))
              {
                'room': 2, 'umum': false, 'peer': lawan, 'unread': belum, //
                'last': pesan.lastWhere((p) => p['room'] == 2),
                'typing': false, 'read_id': dibaca, 'deliver_id': sampai,
              },
            {'room': 1, 'umum': true, 'peer': null, 'last': null, 'unread': 0},
          ],
        });
        await tahanDaftar?.future;
        return jawaban;
      case 'messages':
        if (gagalIsi > 0) {
          gagalIsi--;
          throw http.ClientException('putus');
        }
        final ruang = q['umum'] == '1' || q['room'] == '1' ? 1 : 2;
        final sesudah = int.parse(q['after_id'] ?? '0');
        return jawab({
          'status': 'success',
          'room': pesan.isEmpty && ruang == 2 ? null : ruang,
          'peer': ruang == 1 ? null : lawan,
          'typing': false, 'read_id': dibaca, 'deliver_id': sampai, //
          'deleted': <int>[],
          'data': [
            for (final p in pesan)
              if (p['room'] == ruang && (p['id']! as int) > sesudah) p,
          ],
        });
      case 'send':
        if (tolak case (final kode, final sebab)) {
          return jawab({'status': 'failed', 'message': sebab}, kode);
        }
        sebelumSimpan?.call();
        final lama =
            pesan.where((p) => p['client_id'] == b['client_id']).firstOrNull;
        return jawab({
          'status': 'success',
          'data': lama ??
              tambah('M.1', '${b['body']}',
                  ruang: b['umum'] == 1 ? 1 : 2,
                  clientId: b['client_id'] as String),
        });
      default:
        return jawab({'status': 'success'});
    }
  }

  Iterable<Map<String, dynamic>> badan(String path) => permintaan
      .where((r) => r.url.pathSegments.last == path && r.method == 'POST')
      .map((r) => jsonDecode(r.body) as Map<String, dynamic>);
}

Future<void> _tenang() => Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const e = Tujuan.orang('E.9948');
  late _Server server;
  late ChatProvider chat;

  ChatProvider buat() => ChatProvider(PesanApi(
        () async => (nik: 'M.1', token: null, androidId: 'and-1'),
        client: MockClient(server.layani),
      ));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    BukaNotif.reset();
    server = _Server();
    chat = buat();
  });

  group('kotak keluar', () {
    test('jaringan putus: pesan disimpan, lalu dikirim ulang sekali saja',
        () async {
      server.putus = true;
      chat.ikutiUser('M.1');
      await _tenang();
      chat.kirim(e, isi: '  halo  ');
      await _tenang();
      expect(chat.tundaUntuk(e).single.isi, 'halo');
      expect(chat.tundaUntuk(e).single.galat, isNull);
      chat.dispose();

      // Aplikasi dibuka lagi setelah jaringan kembali.
      server.putus = false;
      final lagi = buat()..ikutiUser('M.1');
      await _tenang();
      expect(lagi.tunda, isEmpty);
      expect(server.pesan.single['body'], 'halo');
      expect({for (final b in server.badan('send')) b['client_id']},
          hasLength(1));
      lagi.dispose();
    });

    test('pesan yang ditulis sebelum pemulihan tidak menimpa yang tersimpan',
        () async {
      server.putus = true;
      chat.ikutiUser('M.1');
      await _tenang();
      chat.kirim(e, isi: 'lama');
      await _tenang();
      chat.dispose();
      final lagi = buat()
        ..ikutiUser('M.1')
        ..kirim(e, isi: 'baru');
      await _tenang();
      lagi.dispose();
      final akhir = buat()..ikutiUser('M.1');
      await _tenang();
      expect([for (final p in akhir.tunda) p.isi], ['lama', 'baru']);
      akhir.dispose();
    });

    test('milik operator lain tidak ikut terkirim', () async {
      server.putus = true;
      chat.ikutiUser('M.1');
      await _tenang();
      chat.kirim(e, isi: 'rahasia');
      await _tenang();
      server.putus = false;
      chat.ikutiUser('M.2');
      await _tenang();
      expect(chat.tunda, isEmpty);
      expect(server.pesan, isEmpty);
      chat.dispose();
    });

    test('ditolak server: alasannya ditampilkan dan tidak diulang sendiri',
        () async {
      server.tolak = (403, 'Akun ini dibisukan admin.');
      chat.ikutiUser('M.1');
      chat.kirim(e, isi: 'a');
      await _tenang();
      expect(chat.tunda.single.galat, 'Akun ini dibisukan admin.');
      final n = server.badan('send').length;
      await chat.segarkan();
      await _tenang();
      expect(server.badan('send'), hasLength(n));

      server.tolak = null;
      chat.ulangi(chat.tunda.single);
      await _tenang();
      expect(chat.tunda, isEmpty);
      expect(server.pesan, hasLength(1));
      chat.dispose();
    });

    test('terlalu cepat (429): menunggu, bukan gagal', () async {
      server.tolak = (429, 'Tunggu sebentar.');
      chat.ikutiUser('M.1');
      chat.kirim(e, isi: 'a');
      await _tenang();
      expect(chat.tunda.single.galat, isNull);
      chat.dispose();
    });
  });

  group('isi percakapan', () {
    test('pesan lawan yang bernomor lebih kecil tidak terlewat', () async {
      server.tambah('E.9948', 'satu');
      chat.ikutiUser('M.1');
      await _tenang();
      final r = RuangChat(chat, e);
      await _tenang();
      // Lawan menulis tepat sebelum pesan kita dicatat server.
      server.sebelumSimpan = () {
        server.sebelumSimpan = null;
        server.tambah('E.9948', 'dua');
      };
      chat.kirim(e, isi: 'tiga');
      await _tenang();
      expect([for (final p in r.pesan) p.isi], ['satu', 'dua', 'tiga']);
      r.dispose();
      chat.dispose();
    });

    test('percakapan kosong: pesan lawan yang mendahului juga tidak terlewat',
        () async {
      chat.ikutiUser('M.1');
      await _tenang();
      final r = RuangChat(chat, e);
      await _tenang();
      server.sebelumSimpan = () {
        server.sebelumSimpan = null;
        server.tambah('E.9948', 'satu');
      };
      chat.kirim(e, isi: 'dua');
      await _tenang();
      expect([for (final p in r.pesan) p.isi], ['satu', 'dua']);
      r.dispose();
      chat.dispose();
    });

    test('celah tetap ditutup walau penjemputannya gagal berkali-kali',
        () async {
      server.tambah('E.9948', 'satu');
      chat.ikutiUser('M.1');
      await _tenang();
      final r = RuangChat(chat, e);
      await _tenang();
      server.sebelumSimpan = () {
        server.sebelumSimpan = null;
        server.tambah('E.9948', 'dua');
        server.gagalIsi = 2;
      };
      chat.kirim(e, isi: 'tiga');
      await _tenang();
      await r.jemput();
      expect(server.gagalIsi, 0);
      await r.jemput();
      expect([for (final p in r.pesan) p.isi], ['satu', 'dua', 'tiga']);
      r.dispose();
      chat.dispose();
    });

    test('daftar yang diambil sebelum dibaca tidak memunculkan lagi angkanya',
        () async {
      server
        ..tambah('E.9948', 'satu')
        ..belum = 1;
      chat.ikutiUser('M.1');
      await _tenang();
      final r = RuangChat(chat, e)..tampil = false;
      await _tenang();
      expect(chat.belumDibaca, 1);

      server.tahanDaftar = Completer();
      unawaited(chat.segarkan());
      await _tenang();
      r.tampil = true;
      server.belum = 0;
      await _tenang();
      server.tahanDaftar!.complete();
      server.tahanDaftar = null;
      await _tenang();
      expect(chat.belumDibaca, 0);
      r.dispose();
      chat.dispose();
    });

    test('dibaca hanya selama layarnya terlihat', () async {
      server.tambah('E.9948', 'satu');
      chat.ikutiUser('M.1');
      await _tenang();
      final r = RuangChat(chat, e)..tampil = false;
      await _tenang();
      expect(server.badan('read'), isEmpty);
      expect(chat.sedangDibuka(e), isFalse);
      r.tampil = true;
      await _tenang();
      expect(server.badan('read').single, containsPair('last_id', 1));
      expect(chat.sedangDibuka(const Tujuan.orang('e.9948')), isTrue);
      r.dispose();
      chat.dispose();
    });

    test('perangkat dan token ikut di setiap permintaan', () async {
      await PesanApi(
        () async => (nik: 'E.9948', token: 'abc', androidId: 'and-9'),
        client: MockClient(server.layani),
      ).daftar();
      final h = server.permintaan.single.headers;
      expect(h['X-Android-Id'], 'and-9');
      expect(h['Authorization'], 'Bearer abc');
    });

    test('status: sampai, dibaca', () {
      final p = Pesan(id: 5, dari: 'M.1', waktu: DateTime(2026));
      expect(p.status(dibaca: 4, sampai: 4), StatusKirim.terkirim);
      expect(p.status(dibaca: 4, sampai: 5), StatusKirim.sampai);
      expect(p.status(dibaca: 5, sampai: 5), StatusKirim.dibaca);
    });
  });

  group('layar', () {
    Future<void> pasang(WidgetTester t) async {
      await t.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<SessionProvider>(create: (_) => _Sesi()),
          ChangeNotifierProvider(create: (_) => chat..ikutiUser('M.1')),
        ],
        child: MaterialApp(
          navigatorKey: AppNavigator.key,
          routes: {
            '/': (_) => const Scaffold(body: Text('beranda')),
            AppRoutes.chat: (_) => const ChatPage(),
          },
        ),
      ));
      await t.pump(const Duration(milliseconds: 50));
    }

    Future<void> maju(WidgetTester t) async {
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> bongkar(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 20));
    }

    testWidgets('admin tampil dengan NIK; buka, kirim, centang biru',
        (t) async {
      server
        ..tambah('E.9948', 'Tolong cek area WELD')
        ..belum = 1;
      await pasang(t);
      unawaited(AppNavigator.key.currentState!.pushNamed(AppRoutes.chat));
      await maju(t);
      expect(find.text('E.9948'), findsOneWidget);
      expect(find.text('Pengumuman'), findsOneWidget);
      expect(t.getTopLeft(find.text('Pengumuman')).dy,
          lessThan(t.getTopLeft(find.text('E.9948')).dy));

      await t.tap(find.text('E.9948'));
      await maju(t);
      expect(find.text('Pesan belum dibaca'), findsOneWidget);
      expect(find.text('online'), findsOneWidget);

      await t.enterText(find.byType(TextField), 'Siap');
      await t.tap(find.byTooltip('Kirim'));
      await maju(t);
      expect(find.text('Siap'), findsOneWidget);
      expect(server.badan('typing'), hasLength(1));

      server
        ..sampai = 2
        ..dibaca = 2;
      await t.pump(const Duration(seconds: 2));
      await maju(t);
      expect(t.widget<Centang>(find.byType(Centang)).status,
          StatusKirim.dibaca);
      await bongkar(t);
    });

    testWidgets('push: diketuk membuka percakapannya, tidak bertumpuk',
        (t) async {
      server.tambah('E.9948', 'Halo');
      await pasang(t);
      const push = {'jenis': 'chat', 'room': '2', 'nik': 'E.9948', 'umum': '0'};
      expect(BukaNotif.masuk(push), isTrue);
      // Beranda belum tampil: ditunda, lalu dibuka.
      BukaNotif.minta(push);
      await maju(t);
      expect(find.text('Halo'), findsNothing);
      BukaNotif.berandaTampil();
      await maju(t);
      expect(find.text('Halo'), findsOneWidget);
      expect(BukaNotif.masuk(push), isFalse, reason: 'sedang dilihat');

      BukaNotif.minta(push);
      await maju(t);
      BukaNotif.minta(
          const {'jenis': 'chat', 'room': '1', 'nik': 'E.9948', 'umum': '1'});
      await maju(t);
      expect(find.text('Hanya admin yang bisa menulis pengumuman.'),
          findsOneWidget);
      expect(BukaNotif.masuk(push), isTrue);
      expect(
          BukaNotif.masuk(
              const {'jenis': 'chat', 'room': '1', 'nik': 'M.1', 'umum': '1'}),
          isFalse,
          reason: 'pengumuman sendiri');
      AppNavigator.key.currentState!.pop();
      await maju(t);
      expect(find.text('beranda'), findsOneWidget);
      await bongkar(t);
    });
  });
}
