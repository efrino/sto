import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/app_feedback.dart';
import '../../core/widgets/empty_state.dart';
import '../../data/models/pesan.dart';
import '../../state/chat_provider.dart';
import '../../state/session_provider.dart';
import 'chat_widgets.dart';

/// Satu percakapan.
class ChatRoomPage extends StatefulWidget {
  const ChatRoomPage({super.key, required this.tujuan});

  final Tujuan tujuan;

  static const _nama = '/chat/ruang';

  /// Percakapan yang sudah di layar tidak ditumpuk, dan percakapan lain yang
  /// sedang terbuka digantikan, supaya tombol kembali selalu ke daftar.
  static void bukaDari(NavigatorState nav, Tujuan tujuan) {
    Route<dynamic>? teratas;
    nav.popUntil((r) {
      teratas = r;
      return true;
    });
    final diRuang = teratas?.settings.name == _nama;
    if (diRuang && teratas!.settings.arguments == tujuan) return;
    final route = MaterialPageRoute<void>(
      settings: RouteSettings(name: _nama, arguments: tujuan),
      builder: (_) => ChatRoomPage(tujuan: tujuan),
    );
    diRuang ? nav.pushReplacement(route) : nav.push(route);
  }

  @override
  State<ChatRoomPage> createState() => _ChatRoomPageState();
}

class _ChatRoomPageState extends State<ChatRoomPage> {
  final _tulis = TextEditingController();
  final _fokus = FocusNode();
  final _gulir = ScrollController();
  late final ChatProvider _chat = context.read<ChatProvider>();
  late final RuangChat _ruang = RuangChat(_chat, widget.tujuan);
  Pesan? _dibalas;
  bool _jauh = false;

  @override
  void initState() {
    super.initState();
    _gulir.addListener(_saatGulir);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ruang.tampil = ModalRoute.of(context)?.isCurrent ?? true;
  }

  @override
  void dispose() {
    _ruang.dispose();
    _tulis.dispose();
    _fokus.dispose();
    _gulir.dispose();
    super.dispose();
  }

  void _saatGulir() {
    // Daftarnya terbalik: nol ada di pesan terbaru.
    final p = _gulir.position;
    if (p.pixels > p.maxScrollExtent - 400) _ruang.muatLama();
    final jauh = p.pixels > 400;
    if (jauh != _jauh) setState(() => _jauh = jauh);
  }

  void _keBawah() {
    if (_gulir.hasClients) _gulir.jumpTo(0);
  }

  void _kirim({String? foto}) {
    final isi = _tulis.text;
    if (foto == null && isi.trim().isEmpty) return;
    _chat.kirim(
      widget.tujuan,
      isi: isi,
      berkasFoto: foto,
      kutipan: _dibalas?.sebagaiKutipan(),
    );
    _tulis.clear();
    setState(() => _dibalas = null);
    _keBawah();
  }

  Future<void> _foto() async {
    final sumber = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Kamera'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_outlined),
              title: const Text('Galeri'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (sumber == null) return;
    try {
      // Dikecilkan di perangkat: server menolak di atas 900 KB.
      final foto = await ImagePicker().pickImage(
        source: sumber,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 75,
      );
      if (foto != null && mounted) _kirim(foto: foto.path);
    } on PlatformException catch (e) {
      if (!mounted) return;
      AppFeedback.error(
        context,
        e.code.contains('denied')
            ? 'Izin kamera atau foto ditolak. Izinkan lewat Setelan Android.'
            : 'Foto tidak bisa diambil.',
      );
    }
  }

  Future<void> _menuPesan(Pesan p) async {
    if (p.dihapus) return;
    final pilihan = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (kunci, ikon, label) in [
              if (_bolehMenulis) ('balas', Icons.reply, 'Balas'),
              if (p.isi.isNotEmpty) ('salin', Icons.copy, 'Salin'),
              if (_chat.milikSaya(p.dari))
                ('hapus', Icons.delete_outline, 'Hapus untuk semua'),
            ])
              ListTile(
                leading: Icon(ikon),
                title: Text(label),
                onTap: () => Navigator.pop(context, kunci),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (pilihan) {
      case 'balas':
        _balas(p);
      case 'salin':
        await Clipboard.setData(ClipboardData(text: p.isi));
        if (mounted) AppFeedback.info(context, 'Pesan disalin.');
      case 'hapus':
        final ya = await AppFeedback.confirm(
          context,
          title: 'Hapus pesan?',
          message: 'Pesan ini dihapus untuk semua orang di percakapan.',
          confirmLabel: 'Hapus',
          destructive: true,
        );
        if (!ya) return;
        try {
          await _ruang.hapus(p);
        } catch (e) {
          if (mounted) AppFeedback.error(context, e);
        }
    }
  }

  void _balas(Pesan p) {
    setState(() => _dibalas = p);
    _fokus.requestFocus();
  }

  Future<void> _menuTunda(PesanTunda t) async {
    final kirimUlang = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pesan tidak terkirim'),
        content: Text(t.galat ?? 'Masih menunggu jaringan.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Buang pesan'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Kirim ulang'),
          ),
        ],
      ),
    );
    if (kirimUlang == null) return;
    kirimUlang ? _chat.ulangi(t) : _chat.buangTunda(t);
  }

  /// Admin membisukan pengirim yang menyalahgunakan pesan.
  Future<void> _bisukan() async {
    final nik = widget.tujuan.nik;
    final menit = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Bisukan $nik?'),
        children: [
          for (final (label, menit) in const [
            ('15 menit', 15),
            ('1 jam', 60),
            ('1 hari', 1440),
            ('Lepas pembisuan', 0),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, menit),
              child: Text(label),
            ),
        ],
      ),
    );
    if (menit == null) return;
    try {
      await _chat.api.bisukan(nik, menit);
      if (!mounted) return;
      AppFeedback.success(
        context,
        menit == 0 ? 'Pembisuan dilepas.' : '$nik dibisukan $menit menit.',
      );
    } catch (e) {
      if (mounted) AppFeedback.error(context, e);
    }
  }

  bool get _bolehMenulis =>
      !widget.tujuan.umum ||
      (context.read<SessionProvider>().user?.isAdmin ?? false);

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<SessionProvider>().user?.isAdmin ?? false;
    return ListenableBuilder(
      listenable: _ruang,
      builder: (context, _) => Scaffold(
        backgroundColor: const Color(0xFFEAEFF6),
        appBar: AppBar(
          titleSpacing: 0,
          title: _judul(),
          actions: [
            if (admin && !widget.tujuan.umum)
              IconButton(
                tooltip: 'Bisukan pengirim',
                onPressed: _bisukan,
                icon: const Icon(Icons.volume_off_outlined),
              ),
          ],
        ),
        body: Column(
          children: [
            if (_ruang.galat != null && _ruang.pesan.isNotEmpty)
              PitaGalat(_ruang.galat!),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: _isi()),
                  if (_jauh)
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: FloatingActionButton.small(
                        tooltip: 'Ke pesan terbaru',
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.navy,
                        onPressed: _keBawah,
                        child: const Icon(Icons.keyboard_arrow_down),
                      ),
                    ),
                ],
              ),
            ),
            if (_bolehMenulis) _kotakTulis() else _catatanBaca(),
          ],
        ),
      ),
    );
  }

  Widget _judul() {
    final o = _ruang.lawan;
    final keterangan = widget.tujuan.umum
        ? 'Dari admin untuk semua'
        : _ruang.mengetik
            ? 'sedang mengetik…'
            : o == null
                ? ''
                : o.online
                    ? 'online'
                    : o.terakhirDilihat == null
                        ? 'belum pernah membuka Pesan'
                        : 'terakhir dilihat '
                            '${Formatters.ringkas(o.terakhirDilihat!)}';
    return Row(
      children: [
        AvatarOrang(tujuan: widget.tujuan, orang: o, radius: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.tujuan.umum ? 'Pengumuman' : widget.tujuan.nik,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                  if (o?.admin ?? false) ...[
                    const SizedBox(width: 6),
                    const LencanaAdmin(),
                  ],
                ],
              ),
              if (keterangan.isNotEmpty)
                Text(
                  keterangan,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w400,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _isi() {
    final pesan = _ruang.pesan;
    final tunda = _ruang.tunda;
    final jumlah = pesan.length + tunda.length;
    if (jumlah == 0) {
      if (!_ruang.termuat) {
        return _ruang.galat == null
            ? const Center(child: CircularProgressIndicator())
            : EmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Pesan belum bisa dimuat',
                message: _ruang.galat,
                actionLabel: 'Coba lagi',
                onAction: _ruang.jemput,
              );
      }
      return EmptyState(
        icon: widget.tujuan.umum
            ? Icons.campaign_outlined
            : Icons.chat_bubble_outline,
        title: widget.tujuan.umum ? 'Belum ada pengumuman' : 'Belum ada pesan',
        message: _bolehMenulis ? 'Tulis pesan pertama di kotak bawah.' : null,
      );
    }

    DateTime waktu(int i) =>
        i < pesan.length ? pesan[i].waktu : tunda[i - pesan.length].waktu;

    return ListView.builder(
      controller: _gulir,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
      itemCount: jumlah + 1,
      itemBuilder: (context, n) {
        if (n == jumlah) {
          return _ruang.memuatLama
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: CircularProgressIndicator()),
                )
              : const SizedBox.shrink();
        }
        final i = jumlah - 1 - n;
        final gantiHari =
            i == 0 || !DateUtils.isSameDay(waktu(i), waktu(i - 1));
        final p = i < pesan.length ? pesan[i] : null;
        return Column(
          key: ValueKey(p?.id ?? tunda[i - pesan.length].clientId),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (gantiHari) _pita(_hari(waktu(i))),
            if (p != null && p.id == _ruang.batasBaru)
              _pita('Pesan belum dibaca'),
            if (p != null) _pesan(p) else _tunda(tunda[i - pesan.length]),
          ],
        );
      },
    );
  }

  static String _hari(DateTime w) {
    final kini = DateTime.now();
    if (DateUtils.isSameDay(w, kini)) return 'Hari ini';
    if (DateUtils.isSameDay(w, DateTime(kini.year, kini.month, kini.day - 1))) {
      return 'Kemarin';
    }
    return Formatters.fullDate(w);
  }

  Widget _pita(String teks) => Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            teks,
            style:
                const TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
        ),
      );

  Widget _pesan(Pesan p) {
    final sendiri = _chat.milikSaya(p.dari);
    final gelembung = _gelembung(
      sendiri: sendiri,
      dari: widget.tujuan.umum && !sendiri ? p.dari : null,
      isi: p.isi,
      waktu: p.waktu,
      dihapus: p.dihapus,
      kutipan: p.kutipan,
      foto: p.foto == null
          ? null
          : Image.network(
              p.foto!,
              fit: BoxFit.cover,
              cacheWidth: 720,
              errorBuilder: (_, _, _) => const Center(
                child: Icon(Icons.broken_image_outlined,
                    color: AppColors.textMuted),
              ),
            ),
      status: sendiri && !p.dihapus
          ? p.status(dibaca: _ruang.batasBaca, sampai: _ruang.batasSampai)
          : null,
      onTap: p.foto == null ? null : () => _lihatFoto(p.foto!),
      onLongPress: () => _menuPesan(p),
    );
    if (p.dihapus || !_bolehMenulis) return gelembung;
    // Geser ke kanan untuk membalas.
    return Dismissible(
      key: ValueKey('geser-${p.id}'),
      direction: DismissDirection.startToEnd,
      dismissThresholds: const {DismissDirection.startToEnd: 0.2},
      confirmDismiss: (_) async {
        _balas(p);
        return false;
      },
      background: const Align(
        alignment: Alignment.centerLeft,
        child: Icon(Icons.reply, color: AppColors.textSecondary),
      ),
      child: gelembung,
    );
  }

  Widget _tunda(PesanTunda t) => _gelembung(
        sendiri: true,
        isi: t.isi,
        waktu: t.waktu,
        kutipan: t.kutipan,
        foto: t.berkasFoto == null
            ? null
            : Image.file(
                File(t.berkasFoto!),
                fit: BoxFit.cover,
                cacheWidth: 720,
                errorBuilder: (_, _, _) => const Center(
                  child: Icon(Icons.broken_image_outlined,
                      color: AppColors.textMuted),
                ),
              ),
        galat: t.galat,
        status: t.galat == null ? StatusKirim.menunggu : StatusKirim.gagal,
        onTap: () => _menuTunda(t),
      );

  Widget _gelembung({
    required bool sendiri,
    required String isi,
    required DateTime waktu,
    String? dari,
    bool dihapus = false,
    Kutipan? kutipan,
    Widget? foto,
    String? galat,
    StatusKirim? status,
    VoidCallback? onTap,
    VoidCallback? onLongPress,
  }) {
    return Align(
      alignment: sendiri ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.8,
          ),
          margin: const EdgeInsets.only(bottom: 5),
          padding: const EdgeInsets.fromLTRB(9, 6, 9, 5),
          decoration: BoxDecoration(
            color: sendiri ? const Color(0xFFD3E5FA) : Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(sendiri ? 12 : 3),
              topRight: Radius.circular(sendiri ? 3 : 12),
              bottomLeft: const Radius.circular(12),
              bottomRight: const Radius.circular(12),
            ),
          ),
          child: IntrinsicWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (dari != null)
                  Text(
                    dari,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.accent,
                    ),
                  ),
                if (kutipan != null) _kutipan(kutipan),
                if (foto != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 230,
                        height: 230,
                        color: AppColors.navySoft,
                        child: foto,
                      ),
                    ),
                  ),
                if (dihapus)
                  const Text(
                    'Pesan dihapus',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontStyle: FontStyle.italic,
                      color: AppColors.textMuted,
                    ),
                  )
                else if (isi.isNotEmpty)
                  Text(isi, style: const TextStyle(fontSize: 14, height: 1.35)),
                if (galat != null)
                  Text(
                    galat,
                    style:
                        const TextStyle(fontSize: 11, color: AppColors.danger),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        Formatters.time(waktu),
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (status != null) ...[
                        const SizedBox(width: 3),
                        Centang(status),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _kutipan(Kutipan k) => Container(
        margin: const EdgeInsets.only(bottom: 4, top: 2),
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        decoration: const BoxDecoration(
          color: Color(0x14000000),
          border: Border(left: BorderSide(color: AppColors.primary, width: 3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _chat.milikSaya(k.dari) ? 'Anda' : k.dari,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
            Text(
              k.ringkas,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      );

  void _lihatFoto(String url) => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(title: const Text('Foto')),
            body: InteractiveViewer(
              maxScale: 5,
              child: Center(child: Image.network(url)),
            ),
          ),
        ),
      );

  Widget _kotakTulis() {
    return SafeArea(
      top: false,
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(4, 6, 8, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_dibalas != null)
              Row(
                children: [
                  const SizedBox(width: 8),
                  Expanded(child: _kutipan(_dibalas!.sebagaiKutipan())),
                  IconButton(
                    tooltip: 'Batal membalas',
                    onPressed: () => setState(() => _dibalas = null),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Kirim foto',
                  onPressed: _foto,
                  icon: const Icon(Icons.photo_camera_outlined),
                ),
                Expanded(
                  child: TextField(
                    controller: _tulis,
                    focusNode: _fokus,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: 2000,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (v) {
                      if (v.isNotEmpty) _ruang.sedangMengetik();
                    },
                    decoration: InputDecoration(
                      isDense: true,
                      counterText: '',
                      hintText: widget.tujuan.umum
                          ? 'Tulis pengumuman untuk semua'
                          : 'Tulis pesan',
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  tooltip: 'Kirim',
                  onPressed: _kirim,
                  icon: const Icon(Icons.send, size: 20),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _catatanBaca() => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        color: AppColors.background,
        child: const Text(
          'Hanya admin yang bisa menulis pengumuman.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      );
}
