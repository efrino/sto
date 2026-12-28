import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sto_prep/data/models/sto_tag.dart';
import 'package:sto_prep/data/remote/api_client.dart';
import 'package:sto_prep/data/remote/sto_api.dart';
import 'package:sto_prep/data/repositories/count_repository.dart';

void main() {
  group('Hitungan per tim dari jawaban server', () {
    Map<String, dynamic> baris({
      String? nikA, int qtyA = 0, String? updA,
      String? nikB, int qtyB = 0, String? updB,
    }) => {
          'id_tag': 'STO260908-81', 'id_event': 8, 'area': 'IFPP',
          'part_number': '12904-06201', 'print_status': 'printed',
          'nik_a': nikA ?? '', 'qty_a': qtyA, 'updated_a': updA ?? '',
          'nik_b': nikB ?? '', 'qty_b': qtyB, 'updated_b': updB ?? '',
        };

    test('belum discan: tidak ada hitungan', () {
      final t = ScannedTag.fromJson('STO260908-81', baris());
      expect(t.hitungan, isEmpty);
      expect(t.hitunganTim('A'), isNull);
      expect(t.hitunganSatuTim, isNull);
      expect(t.eventId, 8);
    });

    test('mode 2 tim: tiap slot dibaca terpisah', () {
      final t = ScannedTag.fromJson('STO260908-81', baris(
        nikA: 'A.1', qtyA: 7, updA: '2026-09-08 08:25:19',
        nikB: 'B.2', qtyB: 9, updB: '2026-09-08 09:00:00',
      ));
      expect(t.hitungan.length, 2);
      expect(t.hitunganTim('a')!.nik, 'A.1');
      expect(t.hitunganTim('B')!.qty, 9);
    });

    test('mode 1 tim: server mengisi kedua slot, cukup satu ditampilkan', () {
      // Dari dokumentasi sto-v2: qty_a = qty_b, nik_a = nik_b, updated sama.
      final t = ScannedTag.fromJson('STO260908-81', baris(
        nikA: 'F.9964', qtyA: 7, updA: '2026-09-08 08:25:19',
        nikB: 'F.9964', qtyB: 7, updB: '2026-09-08 08:25:19',
      ));
      expect(t.hitunganSatuTim!.nik, 'F.9964');
      expect(t.hitunganSatuTim!.qty, 7);
    });

    test('qty 0 yang sah tetap dianggap hitungan bila ada waktunya', () {
      // Operator memang menghitung nol - berbeda dari "belum discan".
      final t = ScannedTag.fromJson('STO260908-81', baris(
        nikB: 'B.2', qtyB: 0, updB: '2026-09-08 09:00:00',
      ));
      expect(t.hitunganTim('B'), isNotNull);
      expect(t.hitunganTim('B')!.qty, 0);
    });
  });

  group('Tidak ada cache lokal pada pembacaan tag', () {
    test('jaringan mati: fetchTagDetail MELEMPAR, tidak dibaca "tag tidak ada"',
        () async {
      // Keadaan tag (dibatalkan, diajukan batal) hanya diketahui server.
      // fetchTagDetail melempar supaya CountRepository.lookup ikut melempar:
      // sejak cadangan lokal dibuang, tidak ada jalan masuk bagi keadaan
      // basi - mis. tag yang baru saja dibatalkan admin dari web.
      final client = MockClient((request) async {
        throw const SocketException('jaringan mati');
      });

      final api = HttpStoApi(
        ApiClient(
          baseUrlResolver: () async => 'http://contoh/api',
          client: client,
        ),
      );

      await expectLater(
        api.fetchTagDetail('STO260903-51'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('Lookup tag dari handheld / server lain', () {
    test('endpoint GET /sto/tag-detail mengembalikan detail tag secara langsung',
        () async {
      final client = MockClient((request) async {
        if (request.url.path.contains('/sto/tag-detail')) {
          expect(request.url.queryParameters['id_tag'], 'STO260903-51');
          return http.Response(
            jsonEncode({
              'status': 'success',
              'data': {
                'id_tag': 'STO260903-51',
                'id_event': 5,
                'area': 'IFPD',
                'print_status': 'printed',
                'is_canceled': 0,
                'part_number': '53801-BZ010',
                'job_number': 'JOB-2601',
                'material_description': 'PANEL SIDE OUTER RH',
                'type': 'FP',
                'created_by': 'A.10525',
                'created_at': '2026-09-04 10:00:00',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'status': 'failed', 'message': 'not found'}),
          404,
        );
      });

      final api = HttpStoApi(
        ApiClient(
          baseUrlResolver: () async => 'http://contoh/api',
          client: client,
        ),
      );

      final detail = await api.fetchTagDetail('STO260903-51');
      expect(detail, isNotNull);

      final scannedTag = ScannedTag.fromJson('STO260903-51', detail!);
      expect(scannedTag.tagNo, 'STO260903-51');
      expect(scannedTag.partNumber, '53801-BZ010');
      expect(scannedTag.jobNumber, 'JOB-2601');
      expect(scannedTag.partName, 'PANEL SIDE OUTER RH');
      expect(scannedTag.area, 'IFPD');
      expect(scannedTag.partType, 'FP');
      expect(scannedTag.status, TagStatus.printed);
      expect(scannedTag.bolehDihitung, isTrue);
    });

    test('tag-detail 404 berAMPLOP berarti tag memang tidak ada - tanpa cadangan',
        () async {
      // Server STO sendiri yang bilang tidak ada. Mencarinya lagi di riwayat
      // hanya berisiko menyodorkan tag lain yang mirip nomornya.
      var riwayatDitanya = false;
      final client = MockClient((request) async {
        if (request.url.path.contains('/sto/tag-detail')) {
          return http.Response(
            jsonEncode({'status': 'failed', 'message': 'id_tag tidak ditemukan'}),
            404,
            headers: {'content-type': 'application/json'},
          );
        }
        riwayatDitanya = true;
        return http.Response('{}', 200,
            headers: {'content-type': 'application/json'});
      });

      final api = HttpStoApi(
        ApiClient(
          baseUrlResolver: () async => 'http://contoh/api',
          client: client,
        ),
      );

      expect(await api.fetchTagDetail('STO260904-999', nik: 'A.20431'), isNull);
      expect(riwayatDitanya, isFalse);
    });

    test('jaringan mati dilaporkan sebagai galat, bukan "tag tidak ada"',
        () async {
      // Tanpa ini, tag yang sah dilaporkan tidak ditemukan tiap Wi-Fi
      // tersendat - dan pemanggil tidak pernah tahu bahwa ia sedang offline.
      final client = MockClient((request) async {
        throw http.ClientException('Connection refused', request.url);
      });
      final api = HttpStoApi(
        ApiClient(
          baseUrlResolver: () async => 'http://contoh/api',
          client: client,
        ),
      );

      await expectLater(
        api.fetchTagDetail('STO260904-550', nik: 'A.20431'),
        throwsA(isA<ApiException>()),
      );
    });

    test('endpoint tag-detail yang belum ada (HTML 404) jatuh ke print-history',
        () async {
      final client = MockClient((request) async {
        if (request.url.path.contains('/sto/tag-detail')) {
          // CodeIgniter membalas halaman HTML untuk rute yang tidak ada.
          return http.Response('<html>404 Page Not Found</html>', 404,
              headers: {'content-type': 'text/html'});
        }
        if (request.url.path.contains('/sto/print-history')) {
          expect(request.url.queryParameters['q'], 'STO260904-550');
          return http.Response(
            jsonEncode({
              'status': 'success',
              'data': [
                {
                  'id_tag': 'STO260904-550',
                  'id_event': 5,
                  'area': 'IFPD',
                  'print_status': 'printed',
                  'is_canceled': 0,
                  'part_number': '53801-BZ010',
                  'job_number': 'JOB-2601',
                  'material_description': 'PANEL SIDE OUTER RH',
                  'type': 'FP',
                  'created_by': 'A.10525',
                  'created_at': '2026-09-04 10:00:00',
                }
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'status': 'failed', 'message': 'not found'}),
          404,
        );
      });

      final api = HttpStoApi(
        ApiClient(
          baseUrlResolver: () async => 'http://contoh/api',
          client: client,
        ),
      );

      final detail = await api.fetchTagDetail('STO260904-550', nik: 'A.20431');
      expect(detail, isNotNull);

      final scannedTag = ScannedTag.fromJson('STO260904-550', detail!);
      expect(scannedTag.tagNo, 'STO260904-550');
      expect(scannedTag.partNumber, '53801-BZ010');
      expect(scannedTag.jobNumber, 'JOB-2601');
      expect(scannedTag.partName, 'PANEL SIDE OUTER RH');
      expect(scannedTag.area, 'IFPD');
      expect(scannedTag.partType, 'FP');
      expect(scannedTag.printedBy, 'A.10525');
      expect(scannedTag.status, TagStatus.printed);
      expect(scannedTag.bolehDihitung, isTrue);
    });

    test('tag yang dibatalkan di server lain ditandai dan tidak boleh dihitung',
        () async {
      final client = MockClient((request) async {
        if (request.url.path.contains('/sto/tag-detail')) {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'data': {
                'id_tag': 'STO260904-551',
                'area': 'IFPD',
                'print_status': 'printed',
                'is_canceled': 1,
                'cancel_reason': 'Salah part',
                'part_number': '53801-BZ010',
                'job_number': 'JOB-2601',
                'material_description': 'PANEL SIDE OUTER RH',
                'type': 'FP',
                'created_by': 'A.10525',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'status': 'failed'}),
          404,
        );
      });

      final api = HttpStoApi(
        ApiClient(
          baseUrlResolver: () async => 'http://contoh/api',
          client: client,
        ),
      );

      final detail = await api.fetchTagDetail('STO260904-551');
      expect(detail, isNotNull);

      final scannedTag = ScannedTag.fromJson('STO260904-551', detail!);
      expect(scannedTag.status, TagStatus.cancelled);
      expect(scannedTag.bolehDihitung, isFalse);
      expect(scannedTag.alasanTidakBolehDihitung, contains('DIBATALKAN'));
    });

    test('fallback ke scan-history jika print-history tidak menemukan baris',
        () async {
      final client = MockClient((request) async {
        if (request.url.path.contains('/sto/tag-detail') ||
            request.url.path.contains('/sto/print-history')) {
          return http.Response(
            jsonEncode({'status': 'success', 'data': []}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.contains('/sto/scan-history')) {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'data': [
                {
                  'id_tag': 'STO260904-552',
                  'area': 'IFPP',
                  'part_number': '51531-BZ010',
                  'job_number': '51531-BZ010',
                  'material_description': 'PROTECTOR, FR BUMPER',
                  'created_by': 'A.10525',
                }
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'status': 'failed'}),
          404,
        );
      });

      final api = HttpStoApi(
        ApiClient(
          baseUrlResolver: () async => 'http://contoh/api',
          client: client,
        ),
      );

      final detail = await api.fetchTagDetail('STO260904-552');
      expect(detail, isNotNull);

      final scannedTag = ScannedTag.fromJson('STO260904-552', detail!);
      expect(scannedTag.tagNo, 'STO260904-552');
      expect(scannedTag.partName, 'PROTECTOR, FR BUMPER');
      expect(scannedTag.bolehDihitung, isTrue);
    });
  });
}
