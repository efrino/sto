import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/navigation/buka_notif.dart';
import '../../core/navigation/menu_tujuan.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/empty_state.dart';
import '../../data/models/app_notif.dart';
import '../../state/notif_provider.dart';
import '../../state/session_provider.dart';

/// Daftar notifikasi operator. Isinya tetap lengkap walau push tidak sampai,
/// misalnya handheld mati atau izin notifikasinya ditolak.
class NotifPage extends StatefulWidget {
  const NotifPage({super.key});

  @override
  State<NotifPage> createState() => _NotifPageState();
}

class _NotifPageState extends State<NotifPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _muat();
    });
  }

  String? get _nik => context.read<SessionProvider>().user?.nik;

  Future<void> _muat() async {
    final nik = _nik;
    if (nik != null) await context.read<NotifProvider>().muat(nik);
  }

  Future<void> _buka(AppNotif n) async {
    final nik = _nik;
    if (nik != null && !n.dibaca) {
      context.read<NotifProvider>().tandaiDibaca(nik, n.id);
    }
    final ke = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _Rincian(n),
    );
    if (ke == true && mounted) BukaNotif.bukaMenu(context, n.tujuan);
  }

  @override
  Widget build(BuildContext context) {
    final notif = context.watch<NotifProvider>();
    final daftar = notif.daftar;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifikasi'),
        actions: [
          if (notif.belumDibaca > 0)
            IconButton(
              tooltip: 'Tandai semua dibaca',
              icon: const Icon(Icons.done_all),
              onPressed: () {
                final nik = _nik;
                if (nik != null) notif.tandaiDibaca(nik);
              },
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _muat,
        child: daftar.isEmpty
            ? notif.memuat
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    children: [
                      notif.gagal
                          ? EmptyState(
                              icon: Icons.cloud_off_outlined,
                              title: 'Notifikasi gagal dimuat',
                              message: 'Periksa jaringan, lalu coba lagi.',
                              actionLabel: 'Coba lagi',
                              onAction: _muat,
                            )
                          : const EmptyState(
                              icon: Icons.notifications_none,
                              title: 'Belum ada notifikasi',
                              message: 'Pengumuman dan pengingat dari kantor '
                                  'tampil di sini.',
                            ),
                    ],
                  )
            : ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: daftar.length,
                separatorBuilder: (_, _) => const Divider(
                  height: 1,
                  indent: 72,
                  color: AppColors.border,
                ),
                itemBuilder: (_, i) => _baris(daftar[i]),
              ),
      ),
    );
  }

  Widget _baris(AppNotif n) {
    final (ikon, warna, latar) = _gaya(n.kategori);
    return ListTile(
      onTap: () => _buka(n),
      leading: CircleAvatar(
        radius: 22,
        backgroundColor: latar,
        child: Icon(ikon, color: warna),
      ),
      title: Text(
        n.judul,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: n.dibaca ? FontWeight.w500 : FontWeight.w800,
        ),
      ),
      subtitle: Text(
        n.isi,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (n.dikirim != null)
            Text(
              Formatters.ringkas(n.dikirim!),
              style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
            ),
          if (!n.dibaca) ...[
            const SizedBox(height: 6),
            Semantics(
              label: 'Belum dibaca',
              child: const CircleAvatar(
                radius: 5,
                backgroundColor: AppColors.accent,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

(IconData, Color, Color) _gaya(String kategori) => switch (kategori) {
      'penting' => (
          Icons.priority_high,
          AppColors.accent,
          AppColors.accentSoft
        ),
      'pengingat' => (
          Icons.alarm,
          AppColors.warning,
          AppColors.warningSoft
        ),
      'sistem' => (
          Icons.settings_suggest_outlined,
          AppColors.navy,
          AppColors.navySoft
        ),
      _ => (Icons.campaign_outlined, AppColors.info, AppColors.infoSoft),
    };

class _Rincian extends StatelessWidget {
  const _Rincian(this.n);

  final AppNotif n;

  @override
  Widget build(BuildContext context) {
    final menu = MenuTujuan.dari(n.tujuan);
    final label = (n.labelTombol ?? '').trim();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if ((n.gambar ?? '').isNotEmpty) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          n.gambar!,
                          width: double.infinity,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    Text(
                      n.judul,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (n.dikirim != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        Formatters.ringkas(n.dikirim!),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      n.isi,
                      style: const TextStyle(
                        fontSize: 14.5,
                        height: 1.5,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (menu != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(label.isEmpty ? 'Buka ${menu.label}' : label),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
