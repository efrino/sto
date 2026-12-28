# -*- coding: utf-8 -*-
"""PIN admin + token sesi. Idempoten.

Sampai hari ini login hanya butuh NIK, dan setiap endpoint admin mempercayai
parameter `nik` apa adanya. NIK admin yang terbaca siapa pun = kunci penuh.

Yang dipasang:
  1. Akun admin bisa punya PIN (bcrypt di users.pin_hash).
  2. login: admin ber-PIN wajib mengirim `pin` ATAU token yang masih berlaku.
     Berhasil -> token sesi baru (users.token, 12 jam) dikirim di response.
  3. is_admin(): admin ber-PIN wajib membawa token itu (Authorization: Bearer
     ... atau parameter `token`). Admin yang belum punya PIN tetap lewat -
     masa peralihan, supaya tidak ada yang terkunci sebelum sempat menyetel.
  4. POST pin-set: menyetel/mengganti PIN (butuh PIN lama atau token).

Operator tidak tersentuh sama sekali.
"""
import io

BASE = '/home/armada/public_html/majsf_rest_api/application/'


def baca(p):
    return io.open(p, encoding='utf-8').read()


def tulis(p, s):
    io.open(p, 'w', encoding='utf-8').write(s)


# ==================================================================== model
p = BASE + 'models/sto/M_sto_user.php'
s = baca(p)

L = ("            ->select('u.id, u.nik, u.role, u.permissions, u.tim, u.device_id, u.created_by, '\n"
     "                . 'u.created_at, u.updated_at, u.chat_muted_until, '\n"
     "                . 'd.name AS device_name, d.android_id', FALSE)")
B = ("            ->select('u.id, u.nik, u.role, u.permissions, u.tim, u.device_id, u.created_by, '\n"
     "                . 'u.created_at, u.updated_at, u.chat_muted_until, '\n"
     "                . 'u.pin_hash, u.token, u.token_expires_at, '\n"
     "                . 'd.name AS device_name, d.android_id', FALSE)")

if "u.pin_hash, u.token" in s:
    print('model select: sudah ada')
elif L in s:
    s = s.replace(L, B, 1)
    print('model select: pin_hash/token ikut dibaca')
else:
    print('model select: PENANDA TIDAK KETEMU')

L2 = "    public function update_device($id_user, $device_id)"
B2 = '''    /** Menyimpan hash PIN baru. */
    public function set_pin($id_user, $pin_hash)
    {
        $this->my_db->where('id', $id_user);
        $ok = $this->my_db->update($this->table, array('pin_hash' => $pin_hash));
        $this->sql = $this->my_db->last_query();
        return ($ok !== FALSE);
    }

    /** Menerbitkan token sesi baru; NULL untuk mencabut. */
    public function set_token($id_user, $token, $expires_at)
    {
        $this->my_db->where('id', $id_user);
        $ok = $this->my_db->update($this->table, array(
            'token'            => $token,
            'token_expires_at' => $expires_at,
        ));
        $this->sql = $this->my_db->last_query();
        return ($ok !== FALSE);
    }

    public function update_device($id_user, $device_id)'''

if 'function set_pin' in s:
    print('model pin: sudah ada')
elif L2 in s:
    s = s.replace(L2, B2, 1)
    print('model pin: set_pin/set_token ditambahkan')
else:
    print('model pin: PENANDA TIDAK KETEMU')

tulis(p, s)

# =============================================================== controller
p = BASE + 'controllers/api/Sto.php'
s = baca(p)

# --- 1. helper: baca token dari header/param, verifikasi, terbitkan
L3 = "    private function is_admin($raw_nik, $nama_param = 'nik')\n    {"
B3 = r'''    /** Umur token sesi admin. */
    const TOKEN_UMUR_DETIK = 43200; // 12 jam

    /** Token yang dibawa permintaan ini: Authorization: Bearer ..., atau `token`. */
    private function token_dari_permintaan()
    {
        $auth = $this->input->get_request_header('Authorization', TRUE);
        if (is_string($auth) && stripos($auth, 'Bearer ') === 0) {
            return trim(substr($auth, 7));
        }
        $t = $this->clean_string($this->post('token'));
        if ($t === '') {
            $t = $this->clean_string($this->get('token'));
        }
        return $t;
    }

    /** true bila $user punya PIN (dan karena itu wajib bertoken). */
    private function admin_ber_pin($user)
    {
        return isset($user['pin_hash']) && $user['pin_hash'] !== null
            && (string) $user['pin_hash'] !== '';
    }

    /** true bila token yang dibawa sama dengan milik $user dan belum kedaluwarsa. */
    private function token_sah($user, $token)
    {
        if ($token === '' || !isset($user['token']) || $user['token'] === null) {
            return FALSE;
        }
        if (!hash_equals((string) $user['token'], (string) $token)) {
            return FALSE;
        }
        $habis = isset($user['token_expires_at']) ? (string) $user['token_expires_at'] : '';
        return $habis !== '' && strtotime($habis) > time();
    }

    /** Menerbitkan token sesi baru untuk $user; mengembalikan tokennya. */
    private function terbitkan_token($user)
    {
        $token = bin2hex(random_bytes(24));
        $habis = date('Y-m-d H:i:s', time() + self::TOKEN_UMUR_DETIK);
        $this->M_sto_user->set_token((int) $user['id'], $token, $habis);
        return $token;
    }

    private function is_admin($raw_nik, $nama_param = 'nik')
    {'''

if 'function token_dari_permintaan' in s:
    print('controller helper: sudah ada')
elif L3 in s:
    s = s.replace(L3, B3, 1)
    print('controller helper: token/pin ditambahkan')
else:
    print('controller helper: PENANDA TIDAK KETEMU')

# --- 2. is_admin(): admin ber-PIN wajib bertoken
L4 = """        if (strtolower(trim((string) $user['role'])) !== self::ROLE_ADMIN) {
            $this->set_response(array(
                'status'  => 'failed',
                'message' => 'Akses ditolak. Endpoint ini hanya untuk role admin, '
                             . 'sedangkan NIK "' . $nik . '" ber-role "' . $user['role'] . '".',
                'nik'     => $nik,
                'role'    => (string) $user['role']
            ), REST_Controller::HTTP_FORBIDDEN);
            return FALSE;
        }

        return $user;
    }"""
B4 = """        if (strtolower(trim((string) $user['role'])) !== self::ROLE_ADMIN) {
            $this->set_response(array(
                'status'  => 'failed',
                'message' => 'Akses ditolak. Endpoint ini hanya untuk role admin, '
                             . 'sedangkan NIK "' . $nik . '" ber-role "' . $user['role'] . '".',
                'nik'     => $nik,
                'role'    => (string) $user['role']
            ), REST_Controller::HTTP_FORBIDDEN);
            return FALSE;
        }

        // Admin yang sudah menyetel PIN wajib membawa token sesi - itulah
        // yang membuktikan ia benar-benar memasukkan PIN-nya saat login,
        // bukan sekadar tahu NIK-nya. Admin yang belum ber-PIN dibiarkan
        // lewat (masa peralihan), supaya tidak ada yang terkunci sebelum
        // sempat menyetel PIN lewat aplikasi.
        if ($this->admin_ber_pin($user)
            && !$this->token_sah($user, $this->token_dari_permintaan())) {
            $this->set_response(array(
                'status'         => 'failed',
                'message'        => 'Sesi admin tidak sah atau sudah berakhir. '
                                    . 'Login ulang dengan PIN.',
                'token_diperlukan' => 1
            ), REST_Controller::HTTP_UNAUTHORIZED);
            return FALSE;
        }

        return $user;
    }"""

if 'token_diperlukan' in s:
    print('is_admin: sudah ada')
elif L4 in s:
    s = s.replace(L4, B4, 1)
    print('is_admin: wajib token bagi admin ber-PIN')
else:
    print('is_admin: PENANDA TIDAK KETEMU')

# --- 3. login: verifikasi PIN / token, terbitkan token
L5 = """        $areas = $this->M_sto_user->get_areas_by_user_id($user['id']);
        if ($areas === FALSE) {
            $this->set_response(array(
                'status'  => 'failed',
                'message' => 'Gagal membaca area user'
            ), REST_Controller::HTTP_INTERNAL_SERVER_ERROR);
            return;
        }

        $this->set_response(array(
            'status'         => 'success',
            'message'        => 'Login berhasil',
            'device_dicek'   => ! $is_admin,"""
B5 = """        // ---------------------------------------------------------------
        // Admin: PIN.
        //
        // Admin yang sudah ber-PIN harus membuktikan dirinya - dengan PIN,
        // atau dengan token dari login sebelumnya (dipakai penyegaran sesi
        // berkala di aplikasi, supaya PIN tidak perlu diketik tiap 15 detik).
        // Admin yang belum ber-PIN dibiarkan masuk dan diberi tahu.
        // ---------------------------------------------------------------
        $token_baru      = null;
        $pin_belum_diatur = 0;

        if ($is_admin) {
            $pin = $this->clean_string($this->post('pin'));

            if ($this->admin_ber_pin($user)) {
                $token_lama = $this->token_dari_permintaan();

                if ($pin !== '') {
                    if (!password_verify($pin, (string) $user['pin_hash'])) {
                        log_message('info', 'PIN admin salah: ' . $nik);
                        $this->set_response(array(
                            'status'  => 'failed',
                            'message' => 'PIN salah.'
                        ), REST_Controller::HTTP_UNAUTHORIZED);
                        return;
                    }
                    $token_baru = $this->terbitkan_token($user);
                } elseif ($this->token_sah($user, $token_lama)) {
                    // Penyegaran sesi: token yang sama DIPERPANJANG, bukan
                    // diganti. Kalau diganti tiap 15 detik, dua penyegaran
                    // yang kebetulan bersamaan (denyut + kembali ke beranda)
                    // membuat yang kedua membawa token yang baru saja
                    // dicabut - dan admin terlempar tanpa sebab. Token baru
                    // hanya lahir dari login dengan PIN; itulah yang mencabut
                    // sesi di perangkat lain.
                    $this->M_sto_user->set_token(
                        (int) $user['id'], $token_lama,
                        date('Y-m-d H:i:s', time() + self::TOKEN_UMUR_DETIK)
                    );
                    $token_baru = $token_lama;
                } else {
                    $this->set_response(array(
                        'status'         => 'failed',
                        'message'        => 'Akun admin ini dilindungi PIN. Masukkan PIN.',
                        'pin_diperlukan' => 1
                    ), REST_Controller::HTTP_UNAUTHORIZED);
                    return;
                }
            } else {
                $pin_belum_diatur = 1;
            }
        }

        $areas = $this->M_sto_user->get_areas_by_user_id($user['id']);
        if ($areas === FALSE) {
            $this->set_response(array(
                'status'  => 'failed',
                'message' => 'Gagal membaca area user'
            ), REST_Controller::HTTP_INTERNAL_SERVER_ERROR);
            return;
        }

        $data_user = $this->format_user($user, $areas);
        if ($token_baru !== null) {
            $data_user['token'] = $token_baru;
        }

        $this->set_response(array(
            'status'           => 'success',
            'message'          => 'Login berhasil',
            'pin_belum_diatur' => $pin_belum_diatur,
            'device_dicek'     => ! $is_admin,"""

if "'pin_belum_diatur' => $pin_belum_diatur" in s:
    print('login: sudah ada')
elif L5 in s:
    s = s.replace(L5, B5, 1)
    # response memakai $data_user
    s = s.replace("""            'pin_belum_diatur' => $pin_belum_diatur,
            'device_dicek'     => ! $is_admin,
            'data'           => $this->format_user($user, $areas)""",
                  """            'pin_belum_diatur' => $pin_belum_diatur,
            'device_dicek'     => ! $is_admin,
            'data'             => $data_user""", 1)
    print('login: PIN/token dipasang')
else:
    print('login: PENANDA TIDAK KETEMU')

# --- 4. endpoint pin-set
L6 = "    /**\n     * URL  : POST /api/sto/user-update"
B6 = r'''    /**
     * URL  : POST /api/sto/pin-set
     * Body : {"nik":"F.9964","pin_baru":"123456","pin_lama":"..."}   (atau token)
     *
     * Menyetel atau mengganti PIN akun admin. Bila akun sudah ber-PIN, wajib
     * membawa PIN lama atau token sesi yang masih berlaku. Berhasil -> token
     * sesi baru diterbitkan (yang lama dicabut).
     */
    public function pin_set_post()
    {
        $this->load->model('sto/M_sto_user');

        $nik = $this->clean_string($this->post('nik'));
        $user = ($nik === '') ? null : $this->M_sto_user->get_user_by_nik($nik);

        if ($user === FALSE) {
            $this->set_response(array('status' => 'failed', 'message' => 'Gagal membaca data user'),
                REST_Controller::HTTP_INTERNAL_SERVER_ERROR);
            return;
        }
        if ($user === null) {
            $this->set_response(array('status' => 'failed', 'message' => 'NIK "' . $nik . '" tidak terdaftar'),
                REST_Controller::HTTP_NOT_FOUND);
            return;
        }
        if (strtolower(trim((string) $user['role'])) !== self::ROLE_ADMIN) {
            $this->set_response(array('status' => 'failed', 'message' => 'PIN hanya untuk akun admin.'),
                REST_Controller::HTTP_FORBIDDEN);
            return;
        }

        $baru = $this->clean_string($this->post('pin_baru'));
        if (!preg_match('/^[0-9]{4,8}$/', $baru)) {
            $this->set_response(array(
                'status'  => 'failed',
                'message' => 'PIN harus 4-8 digit angka.'
            ), REST_Controller::HTTP_BAD_REQUEST);
            return;
        }

        if ($this->admin_ber_pin($user)) {
            $lama  = $this->clean_string($this->post('pin_lama'));
            $token = $this->token_dari_permintaan();
            $sah   = ($lama !== '' && password_verify($lama, (string) $user['pin_hash']))
                  || $this->token_sah($user, $token);
            if (!$sah) {
                $this->set_response(array(
                    'status'  => 'failed',
                    'message' => 'PIN lama salah atau sesi tidak sah.'
                ), REST_Controller::HTTP_UNAUTHORIZED);
                return;
            }
        }

        $hash = password_hash($baru, PASSWORD_BCRYPT);
        if ($this->M_sto_user->set_pin((int) $user['id'], $hash) === FALSE) {
            $this->set_response(array('status' => 'failed', 'message' => 'Gagal menyimpan PIN'),
                REST_Controller::HTTP_INTERNAL_SERVER_ERROR);
            return;
        }

        $token_baru = $this->terbitkan_token($user);
        log_message('info', 'PIN admin disetel: ' . $nik);

        $this->set_response(array(
            'status'  => 'success',
            'message' => 'PIN tersimpan. Mulai sekarang login akun ini memerlukan PIN.',
            'token'   => $token_baru
        ), REST_Controller::HTTP_OK);
    }

    /**
     * URL  : POST /api/sto/user-update'''

if 'function pin_set_post' in s:
    print('pin-set: sudah ada')
elif L6 in s:
    s = s.replace(L6, B6, 1)
    print('pin-set: ditambahkan')
else:
    print('pin-set: PENANDA TIDAK KETEMU')

tulis(p, s)
