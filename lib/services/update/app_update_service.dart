import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// Lokasi manifest versi. Bisa diganti saat build:
/// `--dart-define=APP_VERSION_URL=https://host/apk/sto/version.json`
const _manifestKhusus = String.fromEnvironment('APP_VERSION_URL');
const _manifestBawaan =
    'https://mspin.newarmada.biz/sto-v2/apk/sto/version.json';

/// Isi `version.json`. Bentuknya sama dengan MIMS dan GR Scanner, boleh
/// dibungkus `{ "status": true, "data": { ... } }`.
class AppVersionInfo {
  const AppVersionInfo({
    required this.versionCode,
    required this.versionName,
    required this.minVersionCode,
    required this.urls,
    this.apkSize,
    this.apkSha256,
    this.releaseNotes,
    this.xorKey,
  });

  factory AppVersionInfo.fromJson(Map<String, dynamic> j) => AppVersionInfo(
        versionCode: (j['version_code'] as num).toInt(),
        versionName: '${j['version_name']}',
        minVersionCode: (j['min_version_code'] as num?)?.toInt() ?? 0,
        urls: {
          for (final k in ['apk_url', 'apk_url_local'])
            if ('${j[k] ?? ''}'.trim().isNotEmpty) '${j[k]}'.trim(),
        }.toList(),
        apkSize: (j['apk_size'] as num?)?.toInt(),
        apkSha256: (j['apk_sha256'] as String?)?.toLowerCase(),
        releaseNotes: j['release_notes'] as String?,
        // Inspeksi jaringan kantor memotong unduhan APK apa adanya, jadi
        // byte-nya di-XOR saat rilis dan dibalik di sini.
        xorKey: '${j['apk_encoding'] ?? ''}' == 'xor'
            ? ((j['apk_xor_key'] as num?)?.toInt() ?? 90) & 0xff
            : null,
      );

  final int versionCode;
  final String versionName;

  /// Build di bawah angka ini wajib diperbarui (tidak bisa ditunda).
  final int minVersionCode;

  /// Sumber unduhan APK, dicoba berurutan.
  final List<String> urls;
  final int? apkSize;
  final String? apkSha256;
  final String? releaseNotes;
  final int? xorKey;
}

enum UpdateKind { none, optional, required }

class UpdateCheckResult {
  const UpdateCheckResult(this.kind, this.installedName, this.latest);

  final UpdateKind kind;
  final String installedName;
  final AppVersionInfo latest;
}

/// Pembaruan APK yang dibagikan di luar Play Store.
///
/// - build terpasang < `min_version_code`: wajib, aplikasi terkunci.
/// - build terpasang < `version_code`: boleh ditunda.
///
/// Manifest yang tidak terjangkau tidak pernah mengunci aplikasi: handheld di
/// luar jaringan pabrik tetap harus bisa dipakai.
class AppUpdateService {
  AppUpdateService({
    http.Client Function()? client,
    Future<Directory> Function()? tempDir,
    this.identitas,
  })  : _client = client ?? http.Client.new,
        _tempDir = tempDir ?? getTemporaryDirectory;

  static const checkInterval = Duration(minutes: 15);

  final http.Client Function() _client;
  final Future<Directory> Function() _tempDir;

  /// `device_id`, `device_model`, dan `nik` perangkat ini. Bila diisi, tiap
  /// cek update juga melaporkan versi terpasang ke server, supaya halaman
  /// Rilis Aplikasi di MIMS tahu handheld mana yang masih memakai versi lama.
  final Future<Map<String, String>> Function()? identitas;
  DateTime? _lastCheck;

  List<String> get _manifests => {
        if (_manifestKhusus.trim().isNotEmpty) _manifestKhusus.trim(),
        _manifestBawaan,
      }.toList();

  /// Null = belum waktunya, bukan Android, atau server versi tak terjangkau.
  Future<UpdateCheckResult?> check({bool force = false}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    final now = DateTime.now();
    final last = _lastCheck;
    if (!force && last != null && now.difference(last) < checkInterval) {
      return null;
    }
    _lastCheck = now;

    for (final url in _manifests) {
      final client = _client();
      try {
        final pkg = await PackageInfo.fromPlatform();
        final installed = int.parse(pkg.buildNumber);
        final res = await client
            .get(Uri.parse(url).replace(queryParameters: {
              'v': '$installed',
              't': '${now.millisecondsSinceEpoch}',
            }))
            .timeout(const Duration(seconds: 15));
        if (res.statusCode != 200) {
          throw HttpException('HTTP ${res.statusCode}');
        }
        final body = jsonDecode(utf8.decode(res.bodyBytes));
        final data = body is Map && body['data'] is Map ? body['data'] : body;
        if (data is! Map) throw const FormatException('manifest tidak valid');
        final latest = AppVersionInfo.fromJson(Map<String, dynamic>.from(data));
        final kind = installed < latest.minVersionCode
            ? UpdateKind.required
            : installed < latest.versionCode
                ? UpdateKind.optional
                : UpdateKind.none;
        debugPrint('[AppUpdate] terpasang=$installed '
            'terbaru=${latest.versionCode} min=${latest.minVersionCode} $kind');
        unawaited(_lapor(url, installed, pkg.version));
        return UpdateCheckResult(kind, pkg.version, latest);
      } catch (e) {
        debugPrint('[AppUpdate] manifest $url gagal: $e');
      } finally {
        client.close();
      }
    }
    _lastCheck = null;
    return null;
  }

  /// Gagal melapor tidak pernah mengganggu operator, cukup dicoba lagi pada
  /// cek berikutnya.
  Future<void> _lapor(String manifest, int build, String versi) async {
    final ambil = identitas;
    const akhiran = 'apk/sto/version.json';
    if (ambil == null || !manifest.endsWith(akhiran)) return;
    final akar = manifest.substring(0, manifest.length - akhiran.length);
    final client = _client();
    try {
      final res = await client
          .post(
            Uri.parse('${akar}api/app/device'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              ...await ambil(),
              'version_code': build,
              'version_name': versi,
            }),
          )
          .timeout(const Duration(seconds: 15));
      debugPrint('[AppUpdate] lapor versi: HTTP ${res.statusCode}');
    } catch (e) {
      debugPrint('[AppUpdate] lapor versi gagal: $e');
    } finally {
      client.close();
    }
  }

  /// Mengunduh APK dari sumber pertama yang berhasil, lalu mencocokkan ukuran
  /// dan sha256-nya.
  Future<File> download(
    AppVersionInfo info, {
    void Function(double? progress)? onProgress,
  }) async {
    final dir = Directory('${(await _tempDir()).path}/update');
    // APK versi sebelumnya (puluhan MB) tidak dipakai lagi.
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final file = File('${dir.path}/sto-${info.versionCode}.apk');

    Object? lastError;
    for (final url in info.urls) {
      final client = _client();
      try {
        final res = await client
            .send(http.Request('GET', Uri.parse(url)))
            .timeout(const Duration(seconds: 20));
        if (res.statusCode != 200) {
          throw HttpException('HTTP ${res.statusCode}');
        }
        final total = res.contentLength ?? info.apkSize;
        final key = info.xorKey;
        final sink = file.openWrite();
        var received = 0;
        try {
          await for (final chunk
              in res.stream.timeout(const Duration(seconds: 30))) {
            sink.add(key == null
                ? chunk
                : Uint8List.fromList([for (final b in chunk) b ^ key]));
            received += chunk.length;
            onProgress?.call(
              total != null && total > 0 ? received / total : null,
            );
          }
        } finally {
          await sink.close();
        }
        if (info.apkSize != null && received != info.apkSize) {
          throw StateError('ukuran tidak cocok: $received / ${info.apkSize}');
        }
        if (info.apkSha256 != null) {
          final digest = await sha256.bind(file.openRead()).first;
          if ('$digest' != info.apkSha256) {
            throw StateError('sha256 tidak cocok');
          }
        }
        return file;
      } catch (e) {
        debugPrint('[AppUpdate] gagal unduh $url: $e');
        lastError = e;
        if (await file.exists()) await file.delete();
      } finally {
        client.close();
      }
    }
    throw lastError ?? StateError('tidak ada sumber unduhan');
  }

  /// Membuka installer Android. Pertama kali, Android meminta izin
  /// "Instal aplikasi tak dikenal" untuk STO.
  Future<bool> install(File apk) async {
    final r = await OpenFilex.open(
      apk.path,
      type: 'application/vnd.android.package-archive',
    );
    debugPrint('[AppUpdate] installer: ${r.type} ${r.message}');
    return r.type == ResultType.done;
  }
}
