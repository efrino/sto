import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:sto_prep/data/local/app_database.dart';
import 'package:sto_prep/data/local/count_dao.dart';
import 'package:sto_prep/data/local/outbox_dao.dart';
import 'package:sto_prep/data/local/prefs_store.dart';
import 'package:sto_prep/data/local/tag_dao.dart';
import 'package:sto_prep/data/models/app_user.dart';
import 'package:sto_prep/data/models/sto_count.dart';
import 'package:sto_prep/data/remote/api_client.dart';
import 'package:sto_prep/data/remote/api_gateway.dart';
import 'package:sto_prep/data/repositories/count_repository.dart';

/// Database perangkat yang KOSONG: rekan setim menghitung lewat handheld
/// lain, jadi perangkat ini memang tidak pernah melihat angkanya.
class _CountDaoKosong extends CountDao {
  _CountDaoKosong() : super(AppDatabase.instance);

  @override
  Future<StoCount?> findByTagAndTeam(String tagNo, String team) async => null;
}

void main() {
  // Penjaga harus menolak SEBELUM menyentuh database atau jaringan. Klien
  // yang gagal bila dipanggil membuktikan tidak ada kiriman yang lolos.
  final repo = CountRepository(
    countDao: _CountDaoKosong(),
    tagDao: TagDao(AppDatabase.instance),
    outboxDao: OutboxDao(AppDatabase.instance),
    api: ApiGateway(
      prefs: PrefsStore.instance,
      client: ApiClient(
        baseUrlResolver: () async => 'http://contoh/api',
        client: MockClient((_) async => fail('tidak boleh ada kiriman')),
      ),
    ),
  );

  Map<String, dynamic> baris({String nikA = '', String updA = ''}) => {
        'id_tag': 'STO260908-81',
        'id_event': 8,
        'area': 'IFPP',
        'part_number': '12904-06201',
        'print_status': 'printed',
        'is_canceled': 0,
        'nik_a': nikA,
        'qty_a': nikA.isEmpty ? 0 : 7,
        'updated_a': updA,
        'nik_b': '',
        'qty_b': 0,
        'updated_b': '',
      };

  group('Satu tim satu angka - pemiliknya dari jawaban server', () {
    test('rekan setim sudah scan lewat HP lain: operator kedua DITOLAK', () {
      final tag = ScannedTag.fromJson(
        'STO260908-81',
        baris(nikA: 'A.1001', updA: '2026-09-27 08:00:00'),
      );
      const kedua = AppUser(nik: 'A.2002', name: 'OPERATOR', team: 'A');

      expect(
        () => repo.submit(tag: tag, user: kedua, qty: 9),
        throwsA(
          isA<CountRuleException>().having(
            (e) => e.toString(),
            'pesan',
            contains('A.1001'),
          ),
        ),
      );
    });

    test('tim lain tidak terhalang angka tim A', () {
      final tag = ScannedTag.fromJson(
        'STO260908-81',
        baris(nikA: 'A.1001', updA: '2026-09-27 08:00:00'),
      );
      // Tim B belum punya angka - penjaga tidak boleh menolaknya. Yang
      // dibuktikan di sini hanya bahwa penolakan tim A tidak ikut menimpa
      // tim B; kiriman sungguhannya tidak diuji (butuh database).
      expect(tag.hitunganTim('B'), isNull);
      expect(tag.hitunganTim('A')!.nik, 'A.1001');
    });
  });
}
