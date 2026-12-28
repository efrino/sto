# -*- coding: utf-8 -*-
"""Tidak boleh ada akun admin tanpa PIN, dan PIN pertama diberikan admin lain.

Menutup celah "siapa yang login duluan yang menyetel PIN-nya": akun admin
tanpa PIN tidak bisa login sama sekali. PIN pertamanya diberikan oleh admin
yang sudah dipercaya (lewat register atau user-update), ditandai
`pin_harus_ganti`, dan pemiliknya wajib menggantinya saat login pertama.
Idempoten; melengkapi patch_pin_admin.py (blok 19).
"""
import io

BASE = '/home/armada/public_html/majsf_rest_api/application/'


def baca(p):
    return io.open(p, encoding='utf-8').read()


def tulis(p, s):
    io.open(p, 'w', encoding='utf-8').write(s)


def ganti(s, a, b, tanda):
    if b in s:
        print('  (sudah ada)', tanda)
        return s
    assert a in s, 'PENANDA TIDAK KETEMU: ' + tanda
    print('  ' + tanda)
    return s.replace(a, b, 1)


# ==================================================================== model
p = BASE + 'models/sto/M_sto_user.php'
s = baca(p)

# semua select ikut membaca pin_hash & pin_harus_ganti
s = ganti(s,
    "                . 'u.pin_hash, u.token, u.token_expires_at, '\n",
    "                . 'u.pin_hash, u.pin_harus_ganti, u.token, u.token_expires_at, '\n",
    'model get_user_by_nik: pin_harus_ganti')

s = ganti(s,
    """    public function get_user_by_id($id)
    {
        $query = $this->my_db
            ->select('u.id, u.nik, u.role, u.permissions, u.tim, u.device_id, u.created_by, '
                . 'u.created_at, u.updated_at, u.chat_muted_until, '
                . 'd.name AS device_name, d.android_id', FALSE)""",
    """    public function get_user_by_id($id)
    {
        $query = $this->my_db
            ->select('u.id, u.nik, u.role, u.permissions, u.tim, u.device_id, u.created_by, '
                . 'u.created_at, u.updated_at, u.chat_muted_until, '
                . 'u.pin_hash, u.pin_harus_ganti, u.token, u.token_expires_at, '
                . 'd.name AS device_name, d.android_id', FALSE)""",
    'model get_user_by_id: pin')

s = ganti(s,
    """    /** Menyimpan hash PIN baru. */
    public function set_pin($id_user, $pin_hash)
    {
        $this->my_db->where('id', $id_user);
        $ok = $this->my_db->update($this->table, array('pin_hash' => $pin_hash));
        $this->sql = $this->my_db->last_query();
        return ($ok !== FALSE);
    }""",
    """    /**
     * Menyimpan hash PIN baru.
     *
     * $harus_ganti TRUE bila PIN ini diberikan orang lain (PIN awal dari admin
     * lain) dan pemiliknya wajib menggantinya pada login pertama.
     */
    public function set_pin($id_user, $pin_hash, $harus_ganti = FALSE)
    {
        $this->my_db->where('id', $id_user);
        $ok = $this->my_db->update($this->table, array(
            'pin_hash'        => $pin_hash,
            'pin_harus_ganti' => $harus_ganti ? 1 : 0,
        ));
        $this->sql = $this->my_db->last_query();
        return ($ok !== FALSE);
    }""",
    'model set_pin: harus_ganti')


s = ganti(s,
    """                'u.id, u.nik, u.role, u.permissions, u.tim, u.device_id, '
                    . 'd.name AS device_name, d.android_id, '
                    . 'u.created_at, u.updated_at',
                FALSE
            )
            ->from($this->table . ' u')""",
    """                'u.id, u.nik, u.role, u.permissions, u.tim, u.device_id, '
                    . 'd.name AS device_name, d.android_id, '
                    . 'u.pin_hash, u.pin_harus_ganti, '
                    . 'u.created_at, u.updated_at',
                FALSE
            )
            ->from($this->table . ' u')""",
    'model get_users: keadaan pin')

tulis(p, s)

# =============================================================== controller
p = BASE + 'controllers/api/Sto.php'
s = baca(p)

# --- format_user: kabarkan keadaan PIN (tanpa hash-nya)
s = ganti(s,
    """            'created_by'  => (isset($user['created_by']) && $user['created_by'] !== null) ? (int) $user['created_by'] : null,""",
    """            'created_by'  => (isset($user['created_by']) && $user['created_by'] !== null) ? (int) $user['created_by'] : null,
            // Keadaan PIN, bukan PIN-nya: admin perlu tahu akun admin mana
            // yang belum bisa dipakai (belum ber-PIN) tanpa melihat apa pun
            // yang rahasia. Selalu 0 untuk operator.
            'ber_pin'         => (isset($user['pin_hash']) && $user['pin_hash'] !== null && $user['pin_hash'] !== '') ? 1 : 0,
            'pin_harus_ganti' => (isset($user['pin_harus_ganti']) && (int) $user['pin_harus_ganti'] === 1) ? 1 : 0,""",
    'format_user: ber_pin')

# --- is_admin: admin tanpa PIN tidak lagi lewat
s = ganti(s,
    """        if ($this->admin_ber_pin($user)
            && !$this->token_sah($user, $this->token_dari_permintaan())) {""",
    """        // Admin tanpa PIN tidak boleh memakai endpoint admin sama sekali.
        // Masa peralihan sudah selesai: PIN pertamanya diberikan admin lain
        // lewat register/user-update, bukan disetel sendiri oleh siapa pun
        // yang login lebih dulu.
        if (!$this->admin_ber_pin($user)) {
            $this->set_response(array(
                'status'           => 'failed',
                'message'          => 'Akun admin ini belum punya PIN. Minta admin lain '
                                      . 'menyetelkan PIN awal lewat Setting > User & Izin.',
                'pin_belum_diatur' => 1
            ), REST_Controller::HTTP_UNAUTHORIZED);
            return FALSE;
        }

        if ($this->admin_ber_pin($user)
            && !$this->token_sah($user, $this->token_dari_permintaan())) {""",
    'is_admin: tanpa PIN ditolak')

# --- login: admin tanpa PIN ditolak; harus_ganti dikabarkan
s = ganti(s,
    """            } else {
                $pin_belum_diatur = 1;
            }
        }

        $areas = $this->M_sto_user->get_areas_by_user_id($user['id']);""",
    """            } else {
                // Tidak ada lagi jalan masuk tanpa PIN. Kalau ada, siapa pun
                // yang tahu NIK-nya bisa masuk lebih dulu dan menyetel PIN
                // untuk dirinya sendiri - dan pemilik aslinya yang terkunci.
                $this->set_response(array(
                    'status'           => 'failed',
                    'message'          => 'Akun admin ini belum punya PIN. Minta admin '
                                          . 'lain menyetelkan PIN awal lewat Setting > '
                                          . 'User & Izin, lalu login dengan PIN itu.',
                    'pin_belum_diatur' => 1
                ), REST_Controller::HTTP_UNAUTHORIZED);
                return;
            }
        }

        $areas = $this->M_sto_user->get_areas_by_user_id($user['id']);""",
    'login: tanpa PIN ditolak')

s = ganti(s,
    """        $this->set_response(array(
            'status'           => 'success',
            'message'          => 'Login berhasil',
            'pin_belum_diatur' => $pin_belum_diatur,
            'device_dicek'     => ! $is_admin,""",
    """        $this->set_response(array(
            'status'           => 'success',
            'message'          => 'Login berhasil',
            'pin_belum_diatur' => $pin_belum_diatur,
            // PIN ini diberikan admin lain dan belum pernah diganti pemiliknya:
            // aplikasi wajib mengantar ke layar ganti PIN sebelum apa pun.
            'pin_harus_ganti'  => ($is_admin && isset($user['pin_harus_ganti'])
                                   && (int) $user['pin_harus_ganti'] === 1) ? 1 : 0,
            'device_dicek'     => ! $is_admin,""",
    'login: pin_harus_ganti')

# --- register: role admin wajib pin
s = ganti(s,
    """        $data = array(
            'nik'        => $nik,
            'role'       => $role,
            'tim'        => ($tim === null) ? null : $tim,
            'device_id'  => $device_id,
            'permissions' => ($permissions === null || $permissions === '') ? null : $permissions,
            'created_by' => (int) $pendaftar['id'],
            'created_at' => date('Y-m-d H:i:s'),
        );""",
    """        // Akun admin lahir SUDAH ber-PIN. PIN awalnya dipilih admin yang
        // mendaftarkan, disampaikan langsung ke pemiliknya, dan wajib diganti
        // pada login pertama (pin_harus_ganti). Tanpa ini ada jendela antara
        // "akun dibuat" dan "PIN disetel" yang bisa dimasuki orang lain.
        $pin_awal_hash = null;
        if (strtolower(trim((string) $role)) === self::ROLE_ADMIN) {
            $pin_awal = $this->clean_string($this->post('pin'));
            if (!preg_match('/^[0-9]{4,8}$/', $pin_awal)) {
                $this->set_response(array(
                    'status'  => 'failed',
                    'message' => 'Akun admin wajib diberi PIN awal 4-8 digit (field "pin").'
                ), REST_Controller::HTTP_BAD_REQUEST);
                return;
            }
            $pin_awal_hash = password_hash($pin_awal, PASSWORD_BCRYPT);
        }

        $data = array(
            'nik'        => $nik,
            'role'       => $role,
            'tim'        => ($tim === null) ? null : $tim,
            'device_id'  => $device_id,
            'permissions' => ($permissions === null || $permissions === '') ? null : $permissions,
            'created_by' => (int) $pendaftar['id'],
            'created_at' => date('Y-m-d H:i:s'),
            'pin_hash'        => $pin_awal_hash,
            'pin_harus_ganti' => ($pin_awal_hash === null) ? 0 : 1,
        );""",
    'register: pin awal admin')

# --- user-update: pin_baru untuk akun admin sasaran
s = ganti(s,
    """        // permissions: dikirim kosong = hak akses dilepas
        if ($this->post('permissions') !== null) {""",
    """        // pin_baru: PIN awal/ulang untuk akun ADMIN sasaran, diberikan admin
        // lain. Ditandai harus_ganti - pemiliknya mengganti saat login
        // pertama. Token sasaran dicabut supaya sesi lama tidak lanjut.
        $pin_baru_hash = null;
        if ($this->post('pin_baru') !== null) {
            $pin_baru = $this->clean_string($this->post('pin_baru'));
            if (strtolower(trim((string) $sasaran['role'])) !== self::ROLE_ADMIN) {
                $errors[] = 'pin_baru hanya untuk akun admin';
            } elseif (!preg_match('/^[0-9]{4,8}$/', $pin_baru)) {
                $errors[] = 'pin_baru harus 4-8 digit angka';
            } else {
                $pin_baru_hash = password_hash($pin_baru, PASSWORD_BCRYPT);
            }
        }

        // permissions: dikirim kosong = hak akses dilepas
        if ($this->post('permissions') !== null) {""",
    'user-update: pin_baru')

# terapkan hash setelah pemeriksaan galat (sebelum "Tidak ada field yang diubah")
s = ganti(s,
    """        if (count($errors) > 0) {
            $this->set_response(array(
                'status'  => 'failed',
                'message' => 'Input tidak valid',
                'errors'  => $errors
            ), REST_Controller::HTTP_BAD_REQUEST);
            return;
        }

        if (count($data) === 0 && $areas === null) {""",
    """        if (count($errors) > 0) {
            $this->set_response(array(
                'status'  => 'failed',
                'message' => 'Input tidak valid',
                'errors'  => $errors
            ), REST_Controller::HTTP_BAD_REQUEST);
            return;
        }

        if ($pin_baru_hash !== null) {
            $data['pin_hash']         = $pin_baru_hash;
            $data['pin_harus_ganti']  = 1;
            $data['token']            = null;
            $data['token_expires_at'] = null;
            log_message('info', 'PIN awal admin disetel oleh ' . $this->clean_string($this->post('nik'))
                . ' untuk ' . (string) $sasaran['nik']);
        }

        if (count($data) === 0 && $areas === null) {""",
    'user-update: terapkan pin')

# --- pin-set: pemilik mengganti sendiri -> harus_ganti selesai
s = ganti(s,
    """        $hash = password_hash($baru, PASSWORD_BCRYPT);
        if ($this->M_sto_user->set_pin((int) $user['id'], $hash) === FALSE) {""",
    """        $hash = password_hash($baru, PASSWORD_BCRYPT);
        // Diganti pemiliknya sendiri: PIN awal pemberian orang lain sudah
        // tidak berlaku, tanda harus_ganti dilepas.
        if ($this->M_sto_user->set_pin((int) $user['id'], $hash, FALSE) === FALSE) {""",
    'pin-set: lepas harus_ganti')

tulis(p, s)
print('selesai')
