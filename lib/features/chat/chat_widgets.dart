import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/pesan_galat.dart';
import '../../data/models/pesan.dart';

/// Tanda di sudut pesan sendiri: jam (menunggu), satu centang (tersimpan di
/// server), dua centang (sampai), dua centang biru (dibaca).
class Centang extends StatelessWidget {
  const Centang(this.status, {super.key});

  final StatusKirim status;

  @override
  Widget build(BuildContext context) {
    final (ikon, warna, arti) = switch (status) {
      StatusKirim.menunggu => (Icons.schedule, AppColors.textMuted, 'Menunggu'),
      StatusKirim.gagal => (Icons.error_outline, AppColors.danger, 'Gagal'),
      StatusKirim.terkirim => (Icons.check, AppColors.textMuted, 'Terkirim'),
      StatusKirim.sampai => (Icons.done_all, AppColors.textMuted, 'Sampai'),
      StatusKirim.dibaca => (Icons.done_all, Color(0xFF1E9BF0), 'Dibaca'),
    };
    return Icon(ikon, size: 15, color: warna, semanticLabel: arti);
  }
}

class LencanaAdmin extends StatelessWidget {
  const LencanaAdmin({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: AppColors.accentSoft,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Text(
          'ADMIN',
          style: TextStyle(
            fontSize: 8.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
            color: AppColors.accent,
          ),
        ),
      );
}

/// Lingkaran di depan nama; titik di sudutnya berarti sedang online.
class AvatarOrang extends StatelessWidget {
  const AvatarOrang({super.key, required this.tujuan, this.orang, this.radius = 22});

  final Tujuan tujuan;
  final Orang? orang;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final merah = tujuan.umum || (orang?.admin ?? false);
    return Stack(
      children: [
        CircleAvatar(
          radius: radius,
          backgroundColor: merah ? AppColors.accentSoft : AppColors.navySoft,
          child: Icon(
            tujuan.umum ? Icons.campaign_outlined : Icons.person_outline,
            size: radius * 1.1,
            color: merah ? AppColors.accent : AppColors.navy,
          ),
        ),
        if (orang?.online ?? false)
          Positioned(
            right: 0,
            bottom: 0,
            child: Semantics(
              label: 'online',
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: const Color(0xFF1E9BF0),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Kabar bahwa isi layar mungkin sudah lama. Tidak memakai snackbar: selama
/// jaringan putus kabarnya datang tiap beberapa detik.
class PitaGalat extends StatelessWidget {
  const PitaGalat(this.galat, {super.key});

  final String galat;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        color: AppColors.warningSoft,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Text(
          PesanGalat.manusiawi(galat),
          style: const TextStyle(fontSize: 11.5, color: AppColors.warning),
        ),
      );
}
