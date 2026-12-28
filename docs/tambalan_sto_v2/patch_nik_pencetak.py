# -*- coding: utf-8 -*-
"""Detail tag membawa NIK pencetaknya, bukan users.id. Idempoten.

Layar Scan menulis "tag dicetak 57" karena yang dikirim adalah nomor baris
di tabel users - angka yang tidak berarti apa-apa bagi operator. Yang ia
butuhkan adalah NIK rekannya, supaya bisa bertanya langsung.
"""
import io

BASE = '/home/armada/public_html/majsf_rest_api/application/'


def baca(p):
    return io.open(p, encoding='utf-8').read()


def tulis(p, s):
    io.open(p, 'w', encoding='utf-8').write(s)


# --------------------------------------------------- query: ikutkan NIK
p = BASE + 'models/sto/M_sto_scan.php'
s = baca(p)

LAMA = ("                . 'ureq.nik AS cancel_requested_by_nik, uapp.nik AS cancel_approved_by_nik', FALSE)\n"
        "            ->from($this->table . ' s')\n"
        "            ->join('master_data m', 's.id_item = m.id', 'left')\n"
        "            ->join('users ureq', 's.cancel_requested_by = ureq.id', 'left')\n"
        "            ->join('users uapp', 's.cancel_approved_by = uapp.id', 'left');")

BARU = ("                . 'ureq.nik AS cancel_requested_by_nik, uapp.nik AS cancel_approved_by_nik, '\n"
        "                . 'ucre.nik AS created_by_nik', FALSE)\n"
        "            ->from($this->table . ' s')\n"
        "            ->join('master_data m', 's.id_item = m.id', 'left')\n"
        "            ->join('users ureq', 's.cancel_requested_by = ureq.id', 'left')\n"
        "            ->join('users uapp', 's.cancel_approved_by = uapp.id', 'left')\n"
        "            ->join('users ucre', 's.created_by = ucre.id', 'left');")

# Penandanya potongan LAMA itu sendiri, bukan sekadar ada tidaknya alias
# `created_by_nik` di berkas - alias yang sama sudah dipakai query daftar
# tag, jadi mencarinya saja membuat tambalan ini merasa sudah terpasang
# padahal select_tag_lengkap() belum tersentuh.
if LAMA in s:
    tulis(p, s.replace(LAMA, BARU, 1))
    print('M_sto_scan: NIK pencetak ikut di-select')
elif BARU in s:
    print('M_sto_scan: sudah ada')
else:
    print('M_sto_scan: PENANDA TIDAK KETEMU')

# ------------------------------------------- response: kirim NIK-nya juga
p = BASE + 'controllers/api/Sto.php'
s = baca(p)

L = ("            'created_by'           => ($row['created_by'] === null) ? null : (int) $row['created_by'],\n"
     "            'created_at'           => $str($row['created_at']),")

B = ("            'created_by'           => ($row['created_by'] === null) ? null : (int) $row['created_by'],\n"
     "            // NIK-nya ikut dikirim karena users.id tidak berarti apa-apa\n"
     "            // di layar operator: yang dibutuhkan nama orang yang bisa\n"
     "            // ditanyai, bukan nomor baris di tabel.\n"
     "            'created_by_nik'       => isset($row['created_by_nik']) ? $str($row['created_by_nik']) : '',\n"
     "            'created_at'           => $str($row['created_at']),")

if "'created_by_nik'       =>" in s:
    print('Sto.php: sudah ada')
elif L in s:
    tulis(p, s.replace(L, B, 1))
    print('Sto.php: created_by_nik ditambahkan ke format_tag')
else:
    print('Sto.php: PENANDA TIDAK KETEMU')
