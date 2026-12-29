import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/empty_state.dart';
import '../../data/models/pesan.dart';
import '../../state/chat_provider.dart';
import 'chat_room_page.dart';
import 'chat_widgets.dart';
import 'kontak_page.dart';

/// Daftar percakapan: Pengumuman di atas, lalu yang terbaru.
class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  late final ChatProvider _chat;

  @override
  void initState() {
    super.initState();
    _chat = context.read<ChatProvider>()..layarDaftarTampil();
  }

  @override
  void dispose() {
    _chat.layarDaftarTutup();
    super.dispose();
  }

  Future<void> _pesanBaru() async {
    final orang = await Navigator.push<Orang>(
      context,
      MaterialPageRoute(builder: (_) => const KontakPage()),
    );
    if (orang != null && mounted) {
      ChatRoomPage.bukaDari(Navigator.of(context), Tujuan.orang(orang.nik));
    }
  }

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<ChatProvider>();
    final ada = {for (final p in chat.daftar) p.tujuan};
    // Pesan pertama ke seseorang yang belum sempat terkirim: percakapannya
    // belum ada di server, tetapi pengirim harus tetap bisa menemukannya.
    final baru = {
      for (final t in chat.tunda.reversed)
        if (!ada.contains(t.tujuan)) t.tujuan,
    };
    final baris = [
      for (final p in chat.daftar.where((p) => p.umum)) _baris(chat, p.tujuan, p),
      for (final t in baru) _baris(chat, t, null),
      for (final p in chat.daftar.where((p) => !p.umum))
        _baris(chat, p.tujuan, p),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Pesan')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Pesan baru',
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        onPressed: _pesanBaru,
        child: const Icon(Icons.chat),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (chat.termuat && chat.galat != null) PitaGalat(chat.galat!),
          Expanded(
            child: baris.isEmpty
                ? chat.galat == null
                    ? const Center(child: CircularProgressIndicator())
                    : EmptyState(
                        icon: Icons.cloud_off_outlined,
                        title: 'Pesan belum bisa dimuat',
                        message: chat.galat,
                        actionLabel: 'Coba lagi',
                        onAction: chat.segarkan,
                      )
                : RefreshIndicator(
                    onRefresh: chat.segarkan,
                    child: ListView(
                      // Ruang untuk tombol pesan baru.
                      padding: const EdgeInsets.only(bottom: 88),
                      children: baris,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _baris(ChatProvider chat, Tujuan t, Percakapan? p) {
    final tunda = chat.tundaUntuk(t).lastOrNull;
    final akhir = p?.terakhir;
    final waktu = tunda?.waktu ?? akhir?.waktu;
    final belum = p?.belumDibaca ?? 0;
    final sendiri = akhir != null && chat.milikSaya(akhir.dari);

    return ListTile(
      key: ValueKey(t),
      onTap: () => ChatRoomPage.bukaDari(Navigator.of(context), t),
      leading: AvatarOrang(tujuan: t, orang: p?.lawan),
      title: Row(
        children: [
          Flexible(
            child: Text(
              t.umum ? 'Pengumuman' : t.nik,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
            ),
          ),
          if (p?.lawan?.admin ?? false) ...[
            const SizedBox(width: 6),
            const LencanaAdmin(),
          ],
        ],
      ),
      subtitle: p?.mengetik ?? false
          ? const Text(
              'sedang mengetik…',
              style: TextStyle(
                fontSize: 12.5,
                fontStyle: FontStyle.italic,
                color: AppColors.success,
              ),
            )
          : Row(
              children: [
                if (tunda != null || (sendiri && !akhir.dihapus)) ...[
                  Centang(
                    tunda != null
                        ? tunda.galat == null
                            ? StatusKirim.menunggu
                            : StatusKirim.gagal
                        : akhir!.status(
                            dibaca: p!.batasBaca,
                            sampai: p.batasSampai,
                          ),
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: Text(
                    tunda != null
                        ? (tunda.isi.isEmpty ? 'Foto' : tunda.isi)
                        : akhir == null
                            ? 'Belum ada pengumuman'
                            : akhir
                                .sebagaiKutipan()
                                .ringkas
                                .replaceAll('\n', ' '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: belum > 0 ? FontWeight.w600 : null,
                      color: belum > 0
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (waktu != null)
            Text(
              Formatters.ringkas(waktu),
              style:
                  const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
            ),
          if (belum > 0) ...[
            const SizedBox(height: 4),
            Badge(
              label: Text(belum > 99 ? '99+' : '$belum'),
              backgroundColor: AppColors.accent,
            ),
          ],
        ],
      ),
    );
  }
}
