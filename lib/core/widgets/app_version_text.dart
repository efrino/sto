import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Teks yang memuat versi APK terpasang, mis. "STO v1.2.0 (10200)".
///
/// Versinya dibaca dari APK, bukan ditulis di kode: dulu layar Setting
/// bertuliskan v1.1.0 sementara APK-nya 1.0.0, sehingga laporan dari
/// lapangan tidak bisa dicocokkan dengan kode mana pun.
class AppVersionText extends StatefulWidget {
  const AppVersionText({super.key, required this.builder, this.style});

  /// Menerima label versi; kosong selama belum terbaca atau bila gagal.
  final String Function(String versi) builder;
  final TextStyle? style;

  @override
  State<AppVersionText> createState() => _AppVersionTextState();
}

class _AppVersionTextState extends State<AppVersionText> {
  String _versi = '';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((p) {
      if (mounted) setState(() => _versi = 'v${p.version} (${p.buildNumber})');
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) => Text(
        widget.builder(_versi),
        textAlign: TextAlign.center,
        style: widget.style,
      );
}
