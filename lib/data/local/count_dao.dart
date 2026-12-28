import 'package:sqflite/sqflite.dart';

import '../models/sto_count.dart';
import '../models/sto_tag.dart';
import 'app_database.dart';

class CountRuleException implements Exception {
  CountRuleException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Hasil hitung STO: satu baris per (tag, tim).
class CountDao {
  CountDao(this._db);

  final AppDatabase _db;

  Future<StoCount?> findByTagAndTeam(String tagNo, String team) async {
    final db = await _db.database;
    final rows = await db.query(
      AppDatabase.tableCounts,
      where: 'tag_no = ? AND UPPER(team) = ?',
      whereArgs: [tagNo, team.trim().toUpperCase()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return StoCount.fromMap(rows.first);
  }

  /// Semua catatan untuk satu tag (bisa lebih dari satu bila beda tim).
  Future<List<StoCount>> byTag(String tagNo) async {
    final db = await _db.database;
    final rows = await db.query(
      AppDatabase.tableCounts,
      where: 'tag_no = ?',
      whereArgs: [tagNo],
      orderBy: 'counted_at ASC',
    );
    return rows.map(StoCount.fromMap).toList();
  }

  Future<StoCount> save(StoCount count) async {
    final db = await _db.database;
    if (count.id == null) {
      final id = await db.insert(
        AppDatabase.tableCounts,
        count.toMap(),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      return count.copyWith(id: id);
    }
    await db.update(
      AppDatabase.tableCounts,
      count.toMap(),
      where: 'id = ?',
      whereArgs: [count.id],
    );
    return count;
  }


  Future<List<StoCount>> pendingSync({int limit = 200}) async {
    final db = await _db.database;
    final rows = await db.query(
      AppDatabase.tableCounts,
      where: 'sync_status != ?',
      whereArgs: [SyncStatus.synced.name],
      orderBy: 'id ASC',
      limit: limit,
    );
    return rows.map(StoCount.fromMap).toList();
  }

  Future<void> markSynced(Iterable<String> tagNos) async {
    if (tagNos.isEmpty) return;
    final db = await _db.database;
    final batch = db.batch();
    for (final tagNo in tagNos) {
      batch.update(
        AppDatabase.tableCounts,
        {'sync_status': SyncStatus.synced.name},
        where: 'tag_no = ?',
        whereArgs: [tagNo],
      );
    }
    await batch.commit(noResult: true);
  }

  /// Menandai kiriman yang DITOLAK server - bukan yang belum sampai.
  ///
  /// Dipakai saat server menjawab dengan penolakan tetap (4xx): mengulang
  /// kirimannya tidak akan pernah berhasil, jadi barisnya diberi tanda dan
  /// dikeluarkan dari antrean. Tanpa ini lencana "belum sinkron" menyala
  /// selamanya dan operator tidak tahu apa yang salah.
  Future<void> markFailed(String tagNo) async {
    final db = await _db.database;
    await db.update(
      AppDatabase.tableCounts,
      {'sync_status': SyncStatus.failed.name},
      where: 'tag_no = ?',
      whereArgs: [tagNo],
    );
  }

}
