import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../models/pesan.dart';
import 'api_client.dart';

/// Alamat bisa diganti saat build untuk uji:
/// `--dart-define=APP_CHAT_URL=http://127.0.0.1:8099/api/app/chat`
const _alamat = String.fromEnvironment(
  'APP_CHAT_URL',
  defaultValue: 'https://mspin.newarmada.biz/sto-v2/api/app/chat',
);

/// Siapa yang sedang memakai aplikasi. Admin dikenali dari token sesinya,
/// operator dari perangkat tempat NIK-nya terdaftar.
typedef Pemakai = ({String nik, String? token, String androidId});

/// Pesan antar-user.
///
/// Alamatnya tetap ke mspin, tidak mengikuti alamat server pilihan operator:
/// dua orang yang memilih alamat berbeda harus tetap bisa saling berkirim.
class PesanApi {
  PesanApi(this._pemakai, {http.Client? client})
      : _client = client ?? http.Client();

  final Future<Pemakai?> Function() _pemakai;
  final http.Client _client;

  Future<List<Percakapan>> daftar() async => [
        for (final r in (await _get('rooms'))['data'] as List)
          Percakapan.fromJson(Map<String, dynamic>.from(r as Map)),
      ];

  Future<List<Orang>> kontak() async => [
        for (final r in (await _get('contacts'))['data'] as List)
          Orang.fromJson(Map<String, dynamic>.from(r as Map)),
      ];

  /// [ruang] null berarti nomornya belum diketahui: dicari lewat [tujuan].
  Future<IsiRuang> isi(
    Tujuan tujuan, {
    int? ruang,
    int sesudah = 0,
    int sebelum = 0,
  }) async =>
      IsiRuang.fromJson(await _get('messages', {
        if (ruang != null)
          'room': '$ruang'
        else if (tujuan.umum)
          'umum': '1'
        else
          'peer': tujuan.nik,
        if (sesudah > 0) 'after_id': '$sesudah',
        if (sebelum > 0) 'before_id': '$sebelum',
      }));

  Future<Pesan> kirim(PesanTunda p, {String? foto}) async {
    final j = await _post('send', {
      if (p.tujuan.umum) 'umum': 1 else 'peer': p.tujuan.nik,
      'body': p.isi,
      'client_id': p.clientId,
      'image_url': ?foto,
      'reply_to': ?p.kutipan?.id,
    });
    return Pesan.fromJson(Map<String, dynamic>.from(j['data'] as Map));
  }

  Future<String> unggahFoto(String berkas) async {
    final p = await _wajib();
    final req = http.MultipartRequest('POST', Uri.parse('$_alamat/image'))
      ..headers.addAll(_header(p))
      ..fields['nik'] = p.nik
      ..files.add(await http.MultipartFile.fromPath('file', berkas));
    final j = await _jalankan(
      () async => http.Response.fromStream(await _client.send(req)),
      const Duration(seconds: 60),
    );
    return '${j['url']}';
  }

  Future<void> tandaiDibaca(int ruang, int sampai) =>
      _post('read', {'room': ruang, 'last_id': sampai});

  Future<void> mengetik(int ruang) => _post('typing', {'room': ruang});

  Future<void> hapus(int id) => _post('delete', {'id': id});

  Future<void> pergi() => _post('leave', const {});

  /// [menit] 0 melepas pembisuan (khusus admin).
  Future<void> bisukan(String nik, int menit) =>
      _post('mute', {'nik_user': nik, 'menit': menit});

  // ------------------------------------------------------------ pembantu

  Future<Pemakai> _wajib() async =>
      await _pemakai() ?? (throw ApiException('Belum login.', statusCode: 401));

  Map<String, String> _header(Pemakai p) => {
        'X-Android-Id': p.androidId,
        if ((p.token ?? '').isNotEmpty) 'Authorization': 'Bearer ${p.token}',
      };

  Future<Map<String, dynamic>> _get(
    String path, [
    Map<String, String> query = const {},
  ]) async {
    final p = await _wajib();
    return _jalankan(
      () => _client.get(
        Uri.parse('$_alamat/$path')
            .replace(queryParameters: {'nik': p.nik, ...query}),
        headers: _header(p),
      ),
      AppConfig.httpTimeout,
    );
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> isi,
  ) async {
    final p = await _wajib();
    return _jalankan(
      () => _client.post(
        Uri.parse('$_alamat/$path'),
        headers: {..._header(p), 'Content-Type': 'application/json'},
        body: jsonEncode({'nik': p.nik, ...isi}),
      ),
      AppConfig.httpTimeout,
    );
  }

  /// Semua kegagalan keluar sebagai [ApiException]. `body` hanya terisi bila
  /// yang menjawab memang API-nya, bukan proxy atau halaman galat server.
  Future<Map<String, dynamic>> _jalankan(
    Future<http.Response> Function() kerja,
    Duration batas,
  ) async {
    final http.Response res;
    try {
      res = await kerja().timeout(batas);
    } on FileSystemException {
      rethrow;
    } catch (_) {
      throw ApiException('Tidak ada jaringan ke server pesan.');
    }
    Object? j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      j = null;
    }
    if (j is! Map || j['status'] == null) {
      throw ApiException('Layanan pesan belum tersedia di server.',
          statusCode: res.statusCode);
    }
    final isi = Map<String, dynamic>.from(j);
    if (res.statusCode != 200 || isi['status'] != 'success') {
      throw ApiException('${isi['message'] ?? 'Permintaan ditolak server.'}',
          statusCode: res.statusCode, body: isi);
    }
    return isi;
  }
}
