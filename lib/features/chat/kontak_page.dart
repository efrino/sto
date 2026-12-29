import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/pesan_galat.dart';
import '../../core/widgets/empty_state.dart';
import '../../data/models/pesan.dart';
import '../../state/chat_provider.dart';
import 'chat_widgets.dart';

/// Memilih orang untuk percakapan baru; admin di atas.
class KontakPage extends StatefulWidget {
  const KontakPage({super.key});

  @override
  State<KontakPage> createState() => _KontakPageState();
}

class _KontakPageState extends State<KontakPage> {
  late Future<List<Orang>> _kontak = context.read<ChatProvider>().api.kontak();
  String _cari = '';

  void _ulangi() => setState(() {
        _kontak = context.read<ChatProvider>().api.kontak();
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pesan baru')),
      body: FutureBuilder(
        future: _kontak,
        builder: (context, hasil) {
          if (hasil.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (hasil.hasError) {
            return EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Daftar kontak belum bisa dimuat',
              message: PesanGalat.manusiawi(hasil.error!),
              actionLabel: 'Coba lagi',
              onAction: _ulangi,
            );
          }
          final cari = _cari.trim().toUpperCase();
          final orang = [
            for (final o in hasil.data!)
              if (o.nik.toUpperCase().contains(cari) ||
                  o.tim.toUpperCase().contains(cari))
                o,
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: TextField(
                  onChanged: (v) => setState(() => _cari = v),
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Cari NIK atau tim',
                  ),
                ),
              ),
              Expanded(
                child: orang.isEmpty
                    ? const EmptyState(
                        icon: Icons.person_search_outlined,
                        title: 'Tidak ditemukan',
                      )
                    : ListView.builder(
                        itemCount: orang.length,
                        itemBuilder: (context, i) => _baris(orang[i]),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _baris(Orang o) => ListTile(
        onTap: () => Navigator.pop(context, o),
        leading: AvatarOrang(tujuan: Tujuan.orang(o.nik), orang: o),
        title: Row(
          children: [
            Flexible(
              child: Text(
                o.nik,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (o.admin) ...[const SizedBox(width: 6), const LencanaAdmin()],
          ],
        ),
        subtitle: o.online || o.tim.isNotEmpty
            ? Text(
                [if (o.online) 'online', if (o.tim.isNotEmpty) 'Tim ${o.tim}']
                    .join(' · '),
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              )
            : null,
      );
}
