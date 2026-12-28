import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../services/update/app_update_service.dart';
import '../theme/app_colors.dart';

/// Lapisan di atas seluruh aplikasi (`MaterialApp.builder`): mengecek versi
/// saat dibuka, saat kembali ke depan, dan tiap 15 menit.
///
/// Berupa lapisan Stack, bukan dialog: dialog adalah route, jadi ikut tertutup
/// saat halaman di bawahnya diganti. Tombol back pun tidak bisa menutupnya.
class UpdateGate extends StatefulWidget {
  const UpdateGate({super.key, required this.child, this.service});

  final Widget child;
  final AppUpdateService? service;

  static _UpdateGateState? _active;

  /// Cek sekarang (Setting > Cek pembaruan). Versi yang tadi ditunda
  /// ditawarkan lagi. Null = server versi tidak terjangkau.
  static Future<UpdateKind?> checkNow() async {
    final s = _active;
    if (s == null) return null;
    s._snoozed = null;
    return s._check(force: true);
  }

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

enum _Phase { prompt, downloading, ready, failed }

class _UpdateGateState extends State<UpdateGate> with WidgetsBindingObserver {
  late final AppUpdateService _service = widget.service ?? AppUpdateService();
  UpdateCheckResult? _result;
  _Phase _phase = _Phase.prompt;
  double? _progress;
  int? _snoozed;
  File? _apk;
  Timer? _timer;
  bool _gagalBuka = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    UpdateGate._active = this;
    _check(force: true);
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (UpdateGate._active == this) UpdateGate._active = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(
      AppUpdateService.checkInterval,
      (_) => _check(force: true),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startTimer();
      _check();
    } else if (state == AppLifecycleState.paused) {
      _timer?.cancel();
    }
  }

  Future<UpdateKind?> _check({bool force = false}) async {
    final r = await _service.check(force: force);
    if (r == null || !mounted || _phase == _Phase.downloading) return r?.kind;
    if (r.kind == UpdateKind.none) {
      setState(() => _result = null);
      return r.kind;
    }
    if (r.kind == UpdateKind.optional && r.latest.versionCode == _snoozed) {
      return r.kind;
    }
    setState(() {
      // Rilis yang lebih baru terbit sebelum unduhan lama dipasang.
      if (_result?.latest.versionCode != r.latest.versionCode) {
        _phase = _Phase.prompt;
        _apk = null;
      }
      _result = r;
    });
    return r.kind;
  }

  Future<void> _start() async {
    final siap = _apk;
    if (_phase == _Phase.ready && siap != null) return _install(siap);

    setState(() {
      _phase = _Phase.downloading;
      _progress = 0;
    });
    try {
      final apk = await _service.download(
        _result!.latest,
        onProgress: (p) {
          // Cukup per persen: potongan unduhannya ribuan.
          final berubah = p == null ||
              _progress == null ||
              (p * 100).floor() != (_progress! * 100).floor();
          if (mounted && berubah) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _apk = apk;
        _phase = _Phase.ready;
      });
      await _install(apk);
    } catch (_) {
      if (mounted) setState(() => _phase = _Phase.failed);
    }
  }

  Future<void> _install(File apk) async {
    // Cache bisa dibersihkan Android selagi menunggu; unduh ulang saja.
    if (!await apk.exists()) {
      if (mounted) setState(() => _phase = _Phase.failed);
      return;
    }
    final ok = await _service.install(apk);
    if (mounted) setState(() => _gagalBuka = !ok);
  }

  void _later() => setState(() {
        _snoozed = _result?.latest.versionCode;
        _result = null;
        _phase = _Phase.prompt;
      });

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final wajib = r?.kind == UpdateKind.required;
    return Stack(
      children: [
        // Selama tertutup, kolom isian di bawahnya tidak boleh menerima
        // ketikan - termasuk dari tombol scan fisik handheld.
        ExcludeFocus(excluding: r != null, child: widget.child),
        if (r != null) ...[
          Positioned.fill(
            child: ModalBarrier(
              dismissible: false,
              color: Colors.black.withValues(alpha: wajib ? 0.85 : 0.5),
            ),
          ),
          SafeArea(child: Center(child: _card(r, wajib))),
        ],
      ],
    );
  }

  Widget _card(UpdateCheckResult r, bool wajib) {
    final notes = (r.latest.releaseNotes ?? '').trim();
    final warna = wajib ? AppColors.danger : AppColors.primary;
    return Container(
      margin: const EdgeInsets.all(20),
      constraints: const BoxConstraints(maxWidth: 420),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.system_update, color: warna, size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          wajib ? 'Update Wajib' : 'Versi Baru Tersedia',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                          ),
                        ),
                        Text(
                          '${r.installedName} ke ${r.latest.versionName}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (wajib) ...[
                const SizedBox(height: 12),
                _teks('Versi ini sudah tidak didukung. Perbarui untuk '
                    'melanjutkan memakai STO.'),
              ],
              if (notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                // Catatan panjang digulir, supaya tombolnya tidak terdorong
                // keluar layar handheld.
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SingleChildScrollView(child: _teks(notes)),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              ..._isiFase(wajib),
            ],
          ),
        ),
      ),
    );
  }

  Widget _teks(String isi, {Color color = AppColors.textPrimary}) => Text(
        isi,
        style: TextStyle(fontSize: 13, height: 1.45, color: color),
      );

  List<Widget> _isiFase(bool wajib) => switch (_phase) {
        _Phase.prompt => [_tombol('Update Sekarang', wajib)],
        _Phase.downloading => [
            LinearProgressIndicator(value: _progress),
            const SizedBox(height: 8),
            _teks(
              _progress == null
                  ? 'Mengunduh...'
                  : 'Mengunduh ${(_progress! * 100).floor()}%',
              color: AppColors.textSecondary,
            ),
          ],
        _Phase.ready => [
            _teks(
              _gagalBuka
                  ? 'Installer tidak terbuka. Izinkan "Instal aplikasi tak '
                      'dikenal" untuk STO, lalu coba lagi.'
                  : 'Unduhan selesai. Ikuti layar instalasi Android. Bila '
                      'diminta, izinkan "Instal aplikasi tak dikenal" untuk '
                      'STO.',
              color: _gagalBuka ? AppColors.danger : AppColors.textPrimary,
            ),
            const SizedBox(height: 12),
            _tombol('Buka Installer', wajib),
          ],
        _Phase.failed => [
            _teks(
              'Unduhan gagal. Pastikan handheld terhubung ke WiFi pabrik, '
              'lalu coba lagi.',
              color: AppColors.danger,
            ),
            const SizedBox(height: 12),
            _tombol('Coba Lagi', wajib),
          ],
      };

  Widget _tombol(String utama, bool wajib) => Row(
        children: [
          if (!wajib) ...[
            Expanded(
              child: TextButton(onPressed: _later, child: const Text('Nanti')),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            flex: 2,
            child: ElevatedButton(onPressed: _start, child: Text(utama)),
          ),
        ],
      );
}
