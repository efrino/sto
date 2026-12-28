import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_feedback.dart';
import '../../state/session_provider.dart';

/// Menyetel atau mengganti PIN akun admin yang sedang login.
///
/// Login STO tidak memakai kata sandi. Bagi operator itu tidak apa-apa -
/// perangkatnya terkunci ke NIK-nya. Bagi admin, NIK yang terbaca siapa pun
/// sama artinya dengan kunci penuh: ia bisa membuka event, memberi izin,
/// menyetujui pembatalan. PIN inilah yang menutup jalan itu: begitu disetel,
/// login akun ini - dan setiap panggilan admin ke server - wajib membawanya.
class PinAdminPage extends StatefulWidget {
  const PinAdminPage({super.key});

  @override
  State<PinAdminPage> createState() => _PinAdminPageState();
}

class _PinAdminPageState extends State<PinAdminPage> {
  final _formKey = GlobalKey<FormState>();
  final _lama = TextEditingController();
  final _baru = TextEditingController();
  final _ulang = TextEditingController();
  bool _menyimpan = false;

  /// Mode wajib: dibuka dari login karena PIN-nya pemberian admin lain.
  /// Tidak bisa ditinggalkan sebelum PIN baru tersimpan, dan PIN lama tidak
  /// ditanya - server menerima token sesi sebagai gantinya.
  bool get _wajib => ModalRoute.of(context)?.settings.arguments == 'wajib';

  @override
  void dispose() {
    _lama.dispose();
    _baru.dispose();
    _ulang.dispose();
    super.dispose();
  }

  Future<void> _simpan() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    setState(() => _menyimpan = true);
    final session = context.read<SessionProvider>();
    final ok = await session.setPin(
      pinBaru: _baru.text.trim(),
      pinLama: _lama.text.trim().isEmpty ? null : _lama.text.trim(),
    );
    if (!mounted) return;
    setState(() => _menyimpan = false);

    if (ok) {
      AppFeedback.success(
        context,
        'PIN tersimpan. Mulai sekarang login akun ini memerlukan PIN.',
      );
      if (_wajib) {
        Navigator.pushReplacementNamed(context, AppRoutes.home);
      } else {
        Navigator.pop(context);
      }
    } else {
      AppFeedback.error(context, session.error ?? 'PIN gagal disimpan.');
      session.clearError();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionProvider>();
    // "Belum ada" kini berarti: PIN yang ada bukan pilihan pemiliknya (mode
    // wajib), jadi PIN lama tidak ditanya dan token sesi yang dipakai.
    final belumAda = _wajib || session.pinBelumDiatur;

    return PopScope(
      // Mode wajib tidak bisa ditinggalkan lewat tombol kembali: PIN pemberian
      // orang lain harus diganti dulu, dan sesi tanpa itu tidak dianggap sah.
      canPop: !_wajib,
      child: Scaffold(
      appBar: AppBar(
        title: Text(_wajib ? 'Buat PIN Anda' : 'PIN Admin'),
        automaticallyImplyLeading: !_wajib,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: belumAda ? AppColors.warningSoft : AppColors.navySoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _wajib
                    ? 'PIN yang barusan Anda pakai diberikan admin lain. '
                        'Ganti dengan PIN pilihan Anda sendiri sebelum '
                        'melanjutkan - hanya Anda yang boleh tahu PIN ini.'
                    : belumAda
                        ? 'Akun ini belum punya PIN. Sampai disetel, siapa '
                            'pun yang tahu NIK Anda bisa masuk sebagai admin.'
                        : 'Mengganti PIN akan mengeluarkan sesi admin ini di '
                            'perangkat lain - mereka harus login ulang '
                            'dengan PIN yang baru.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: belumAda ? AppColors.warning : AppColors.navy,
                ),
              ),
            ),
            const SizedBox(height: 18),
            if (!belumAda) ...[
              _kolom(_lama, 'PIN sekarang', wajib: true),
              const SizedBox(height: 12),
            ],
            _kolom(_baru, belumAda ? 'PIN baru' : 'PIN baru', wajib: true),
            const SizedBox(height: 12),
            _kolom(
              _ulang,
              'Ulangi PIN baru',
              wajib: true,
              cocokDengan: _baru,
            ),
            const SizedBox(height: 8),
            const Text(
              '4-8 digit angka. Jangan pakai tanggal lahir atau urutan NIK.',
              style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
            ),
            const SizedBox(height: 22),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: _menyimpan ? null : _simpan,
                icon: _menyimpan
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.lock_outline),
                label: Text(belumAda ? 'SETEL PIN' : 'GANTI PIN'),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _kolom(
    TextEditingController c,
    String label, {
    required bool wajib,
    TextEditingController? cocokDengan,
  }) {
    return TextFormField(
      controller: c,
      obscureText: true,
      keyboardType: TextInputType.number,
      autocorrect: false,
      enableSuggestions: false,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(8),
      ],
      style: const TextStyle(fontSize: 18, letterSpacing: 6),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.pin_outlined),
      ),
      validator: (v) {
        final isi = v?.trim() ?? '';
        if (wajib && isi.isEmpty) return '$label wajib diisi';
        if (isi.isNotEmpty && isi.length < 4) return 'Minimal 4 digit';
        if (cocokDengan != null && isi != cocokDengan.text.trim()) {
          return 'Tidak sama dengan PIN baru';
        }
        return null;
      },
    );
  }
}
