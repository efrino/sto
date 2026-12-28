import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sto_prep/core/widgets/update_gate.dart';
import 'package:sto_prep/services/update/app_update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => PackageInfo.setMockInitialValues(
        appName: 'STO',
        packageName: 'com.maj.sto_prep',
        version: '1.2.0',
        buildNumber: '10200',
        buildSignature: '',
      ));

  final apk = List<int>.generate(5000, (i) => i % 256);

  Map<String, dynamic> manifest({int code = 10201, int min = 10201}) => {
        'version_code': code,
        'version_name': '1.2.1',
        'min_version_code': min,
        'apk_url': 'http://server/sto.apkx',
        'apk_size': apk.length,
        'apk_sha256': '${sha256.convert(apk)}',
        'apk_encoding': 'xor',
        'apk_xor_key': 90,
        'release_notes': '- Login lebih stabil',
      };

  AppUpdateService layanan(Object? isi, {int status = 200}) => AppUpdateService(
        client: () => MockClient(
          (_) async => http.Response(
            isi is String ? isi : jsonEncode(isi),
            status,
          ),
        ),
      );

  group('Keputusan update', () {
    Future<UpdateKind?> cek(Object? isi, {int status = 200}) async =>
        (await layanan(isi, status: status).check())?.kind;

    test('di bawah min_version_code berarti wajib', () async {
      expect(await cek(manifest()), UpdateKind.required);
    });
    test('di bawah version_code saja boleh ditunda', () async {
      expect(await cek(manifest(min: 1)), UpdateKind.optional);
    });
    test('build sama tidak ditawari apa pun', () async {
      expect(await cek(manifest(code: 10200, min: 10200)), UpdateKind.none);
    });
    test('bentuk terbungkus data diterima', () async {
      expect(
        await cek({'status': true, 'data': manifest()}),
        UpdateKind.required,
      );
    });
    test('404 dan halaman HTML tidak mengunci aplikasi', () async {
      expect(await cek('<html></html>', status: 404), isNull);
      expect(await cek('<html></html>'), isNull);
    });
  });

  group('Laporan versi', () {
    Future<List<http.Request>> kirim({int statusLapor = 200}) async {
      final masuk = <http.Request>[];
      final hasil = await AppUpdateService(
        client: () => MockClient((r) async {
          masuk.add(r);
          return r.method == 'GET'
              ? http.Response(jsonEncode(manifest()), 200)
              : http.Response('{}', statusLapor);
        }),
        identitas: () async => {'device_id': 'abc12345', 'nik': 'M.1'},
      ).check();
      await pumpEventQueue();
      expect(hasil?.kind, UpdateKind.required);
      return masuk;
    }

    test('dikirim ke server manifest beserta build terpasang', () async {
      final lapor = (await kirim()).last;
      expect(lapor.method, 'POST');
      expect(lapor.url.path, '/sto-v2/api/app/device');
      expect(jsonDecode(lapor.body), {
        'device_id': 'abc12345',
        'nik': 'M.1',
        'version_code': 10200,
        'version_name': '1.2.0',
      });
    });
    test('server lama yang belum punya endpoint tidak berpengaruh', () async {
      expect(await kirim(statusLapor: 404), hasLength(2));
    });
  });

  group('Unduhan', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('sto_update'));
    tearDown(() => dir.deleteSync(recursive: true));

    AppUpdateService unduh(List<int> kirim) => AppUpdateService(
          client: () => MockClient((_) async => http.Response.bytes(kirim, 200)),
          tempDir: () async => dir,
        );
    final info = AppVersionInfo.fromJson(manifest());

    test('XOR dibalik menjadi APK asli', () async {
      final f = await unduh([for (final b in apk) b ^ 90]).download(info);
      expect(await f.readAsBytes(), apk);
    });
    test('isi yang rusak ditolak dan berkasnya dihapus', () async {
      await expectLater(
        unduh(List.filled(apk.length, 1)).download(info),
        throwsStateError,
      );
      expect(Directory('${dir.path}/update').listSync(), isEmpty);
    });
    test('unduhan terpotong ditolak', () async {
      await expectLater(unduh([1, 2, 3]).download(info), throwsStateError);
    });
  });

  group('Lapisan update', () {
    Future<void> tampil(WidgetTester tester, Object? isi) async {
      tester.view.physicalSize = const Size(720, 1344);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) =>
              UpdateGate(service: layanan(isi), child: child!),
          home: const Text('beranda'),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('wajib: tidak ada tombol Nanti', (tester) async {
      await tampil(tester, manifest());
      expect(find.text('Update Wajib'), findsOneWidget);
      expect(find.text('Update Sekarang'), findsOneWidget);
      expect(find.text('Nanti'), findsNothing);
    });

    testWidgets('opsional: bisa ditunda, lalu ditawarkan lagi', (tester) async {
      await tampil(tester, manifest(min: 1));
      expect(find.text('Versi Baru Tersedia'), findsOneWidget);
      await tester.tap(find.text('Nanti'));
      await tester.pumpAndSettle();
      expect(find.text('Versi Baru Tersedia'), findsNothing);

      expect(await UpdateGate.checkNow(), UpdateKind.optional);
      await tester.pumpAndSettle();
      expect(find.text('Versi Baru Tersedia'), findsOneWidget);
    });

    testWidgets('catatan panjang tidak mendorong tombol keluar', (tester) async {
      await tampil(
        tester,
        manifest()..['release_notes'] = List.filled(80, '- Baris').join('\n'),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Update Sekarang').hitTestable(), findsOneWidget);
    });

    testWidgets('versi terbaru: layar bersih', (tester) async {
      await tampil(tester, manifest(code: 10200, min: 10200));
      expect(find.byType(ModalBarrier).hitTestable(), findsNothing);
      expect(find.text('Update Wajib'), findsNothing);
    });
  });
}
