import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../models/app_notif.dart';

/// Alamat bisa diganti saat build untuk uji:
/// `--dart-define=APP_NOTIF_URL=http://127.0.0.1:8099/api/app/notif`
const _alamat = String.fromEnvironment(
  'APP_NOTIF_URL',
  defaultValue: 'https://mspin.newarmada.biz/sto-v2/api/app/notif',
);

/// Daftar notifikasi operator.
///
/// Alamatnya tetap ke mspin, tidak mengikuti alamat server pilihan operator:
/// hanya di sanalah notifikasi dibuat, sama seperti manifest pembaruan.
class NotifApi {
  NotifApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<List<AppNotif>> daftar(String nik) async {
    final res = await _client
        .get(Uri.parse(_alamat).replace(queryParameters: {'nik': nik}))
        .timeout(AppConfig.httpTimeout);
    final data = _periksa(res)['data'];
    if (data is! List) throw const FormatException('Balasan tidak dikenali');
    return [
      for (final n in data)
        if (n is Map) AppNotif.fromJson(Map<String, dynamic>.from(n)),
    ];
  }

  /// [id] null = semua.
  Future<void> tandaiDibaca(String nik, int? id) async {
    _periksa(await _client
        .post(
          Uri.parse('$_alamat/read'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'nik': nik, if (id == null) 'semua': 1 else 'id': id}),
        )
        .timeout(AppConfig.httpTimeout));
  }

  Map<String, dynamic> _periksa(http.Response res) {
    if (res.statusCode != 200) {
      throw http.ClientException('HTTP ${res.statusCode}');
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is! Map || body['status'] != 'success') {
      throw const FormatException('Balasan tidak dikenali');
    }
    return Map<String, dynamic>.from(body);
  }
}
