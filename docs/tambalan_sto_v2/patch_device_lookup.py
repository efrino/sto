# -*- coding: utf-8 -*-
"""GET device-lookup: nama perangkat dari ANDROID_ID, tanpa NIK. Idempoten.

Dipakai saat aplikasi pertama dibuka setelah pasang ulang: kalau perangkat
ini sudah dikenal server, layar penamaan dilewati. Dulu hal yang sama
dilakukan dengan memanggil device-detail (khusus admin) memakai NIK admin
yang ditanam di APK - lubang yang sudah ditutup. Endpoint ini sengaja
publik dan sengaja MISKIN: hanya nama dan id perangkat, tidak ada daftar,
tidak ada NIK yang terpasang, tidak ada pencarian sebagian.
"""
import io

p = '/home/armada/public_html/majsf_rest_api/application/controllers/api/Sto.php'
s = io.open(p, encoding='utf-8').read()

PENANDA = "    /**\n     * URL  : POST /api/sto/device-claim"

BARU = r'''    /**
     * URL  : GET /api/sto/device-lookup?android_id=...
     *
     * Menjawab satu pertanyaan: perangkat dengan ANDROID_ID ini sudah
     * terdaftar dengan nama apa? Tanpa NIK - dipanggil SEBELUM siapa pun
     * login, pada pemasangan ulang aplikasi. Sengaja miskin: tidak ada
     * daftar perangkat, tidak ada NIK yang terpasang, tidak menerima
     * pencarian sebagian. Nama perangkat ("HT IFPD 01") bukan rahasia -
     * stikernya tertempel di badan alatnya.
     */
    public function device_lookup_get()
    {
        $this->load->model('sto/M_sto_device');

        $android_id = $this->clean_string($this->get('android_id'));
        if ($android_id === '' || strlen($android_id) > M_sto_device::MAX_ANDROID_ID) {
            $this->set_response(array(
                'status'  => 'failed',
                'message' => 'Parameter "android_id" wajib diisi.'
            ), REST_Controller::HTTP_BAD_REQUEST);
            return;
        }

        $device = $this->M_sto_device->get_device_by_android_id($android_id);

        if ($device === FALSE) {
            $this->set_response(array(
                'status'  => 'failed',
                'message' => 'Gagal memeriksa data device'
            ), REST_Controller::HTTP_INTERNAL_SERVER_ERROR);
            return;
        }
        if ($device === null) {
            $this->set_response(array(
                'status'     => 'failed',
                'message'    => 'Perangkat belum terdaftar',
                'terdaftar'  => 0
            ), REST_Controller::HTTP_NOT_FOUND);
            return;
        }

        $this->set_response(array(
            'status'    => 'success',
            'message'   => 'Perangkat dikenal',
            'terdaftar' => 1,
            'data'      => array(
                'id'   => (int) $device['id'],
                'name' => (string) $device['name'],
            )
        ), REST_Controller::HTTP_OK);
    }

''' + PENANDA

if 'function device_lookup_get' in s:
    print('device-lookup: sudah ada')
elif PENANDA in s:
    io.open(p, 'w', encoding='utf-8').write(s.replace(PENANDA, BARU, 1))
    print('device-lookup: ditambahkan')
else:
    print('PENANDA TIDAK KETEMU')
