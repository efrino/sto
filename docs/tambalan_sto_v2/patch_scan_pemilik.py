# -*- coding: utf-8 -*-
"""Hasil hitung satu tim hanya boleh diubah NIK yang mencatatnya. Idempoten."""
import io

p = '/home/armada/public_html/majsf_rest_api/application/controllers/api/Sto.php'
s = io.open(p, encoding='utf-8').read()

LAMA = """        if ($sudah_discan && $confirm !== TRUE) {"""

BARU = """        // Pencatat pertama yang memegang angkanya. Rekan setim boleh melihat
        // bahwa tag sudah discan, tetapi tidak boleh menimpanya: kalau dua
        // orang satu tim menghitung tag yang sama, yang tersimpan haruslah
        // hasil orang yang benar-benar memegang barangnya - bukan yang
        // kebetulan menekan simpan paling akhir.
        //
        // Aturannya di sini, bukan di aplikasi: aplikasi bisa dilewati dengan
        // memanggil API langsung, dan versi lama yang masih beredar tidak
        // mengenal aturan ini sama sekali.
        $pemilik = ($tag['nik_' . $suffix] === null) ? '' : trim((string) $tag['nik_' . $suffix]);

        if ($sudah_discan && $pemilik !== '' && strcasecmp($pemilik, $nik) !== 0) {
            $this->set_response(array(
                'status'     => 'failed',
                'message'    => 'Tag ini sudah discan tim ' . $tim . ' oleh ' . $pemilik
                                . ' (' . (int) $tag['qty_' . $suffix] . ' pcs, '
                                . (string) $tag['updated_' . $suffix] . '). '
                                . 'Hanya ' . $pemilik . ' yang boleh mengubah angkanya.',
                'tim'        => $tim,
                'qty_lama'   => (int) $tag['qty_' . $suffix],
                'nik_lama'   => $pemilik,
                'scanned_at' => (string) $tag['updated_' . $suffix],
                'data'       => $this->format_tag($tag)
            ), REST_Controller::HTTP_FORBIDDEN);
            return;
        }

        if ($sudah_discan && $confirm !== TRUE) {"""

if 'yang boleh mengubah angkanya' not in s:
    if LAMA in s:
        s = s.replace(LAMA, BARU, 1)
        io.open(p, 'w', encoding='utf-8').write(s)
        print('penjaga pemilik ditambahkan')
    else:
        print('PENANDA TIDAK KETEMU')
else:
    print('sudah ada')
