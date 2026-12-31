<#
.SYNOPSIS
  Rilis STO satu perintah: naikkan versi -> test -> commit -> push tag.

.DESCRIPTION
  Tag vX.Y.Z memicu GitHub Actions (.github/workflows/release.yml) yang
  membangun APK, membuat GitHub Release, dan mendaftarkannya ke server sto-v2.
  Tidak butuh SSH. Jalankan dari branch main, semua perubahan sudah di-commit.

  Butuh: flutter, git push ke GitHub, gh (sudah login).

.EXAMPLE
  .\scripts\rilis.ps1 -Naik patch -Notes "- Login lebih stabil" -Optional

.EXAMPLE
  .\scripts\rilis.ps1 -Version 1.2.0 -Notes "- Update otomatis"     # update WAJIB

.EXAMPLE
  .\scripts\rilis.ps1 -Naik minor -Notes "- Fitur X" -DryRun        # rencana saja
#>
[CmdletBinding(DefaultParameterSetName = 'Naik')]
param(
    # patch = perbaikan, minor = fitur baru, major = perubahan besar.
    [Parameter(Mandatory, ParameterSetName = 'Naik')][ValidateSet('patch', 'minor', 'major')][string]$Naik,
    # Versi pasti; boleh sama dengan pubspec.yaml bila belum pernah dirilis.
    [Parameter(Mandatory, ParameterSetName = 'Versi')][ValidatePattern('^\d+\.\d{1,2}\.\d{1,2}$')][string]$Version,
    # Tampil ke operator di dialog update.
    [Parameter(Mandatory)][string]$Notes,
    # Boleh ditunda. Tanpa ini update WAJIB: semua handheld terkunci sampai diperbarui.
    [switch]$Optional,
    # Lewati pertanyaan konfirmasi.
    [switch]$Ya,
    [switch]$DryRun,
    [string]$Repo = 'efrino/sto'
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

function Step($text) { Write-Host "`n== $text" -ForegroundColor Cyan }
function Fail($text) { Write-Host "GAGAL: $text" -ForegroundColor Red; exit 1 }
function Get-BuildCode($v) {
    $p = $v.Split('.') | ForEach-Object { [int]$_ }
    $p[0] * 10000 + $p[1] * 100 + $p[2]
}
# PowerShell 5.1 menganggap stderr yang dialihkan sebagai error fatal saat Stop.
function Test-Perintah([scriptblock]$Perintah) {
    $lama = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    & $Perintah 2>&1 | Out-Null
    $ok = ($LASTEXITCODE -eq 0); $ErrorActionPreference = $lama
    $ok
}

Step 'Pemeriksaan awal'
$pola = '(?m)^version:[ \t]*(\d+\.\d{1,2}\.\d{1,2})\+(\d+)'
if ([IO.File]::ReadAllText("$Root/pubspec.yaml") -notmatch $pola) { Fail 'Baris version: di pubspec.yaml tidak dikenali.' }
$diBerkas = $Matches[1]
$buildBerkas = [int]$Matches[2]
# Dihitung dari commit terakhir, bukan dari berkas: mengulang -Naik setelah
# build gagal tidak boleh menaikkan versi dua kali.
if (((git show HEAD:pubspec.yaml) -join "`n") -notmatch $pola) { Fail 'Baris version: pada commit terakhir tidak dikenali.' }
$sekarang = $Matches[1]
if ($Naik) {
    $a, $b, $c = $sekarang.Split('.') | ForEach-Object { [int]$_ }
    $Version = switch ($Naik) {
        'patch' { "$a.$b.$($c + 1)" }
        'minor' { "$a.$($b + 1).0" }
        'major' { "$($a + 1).0.0" }
    }
    if ($Version -notmatch '^\d+\.\d{1,2}\.\d{1,2}$') { Fail "$Version melewati batas 99. Naikkan minor atau major." }
}
$Code = Get-BuildCode $Version
$Tag = "v$Version"
if ($Code -lt (Get-BuildCode $sekarang)) { Fail "Versi tidak boleh turun: sekarang $sekarang, diminta $Version." }

# pubspec.yaml boleh berubah: sisa percobaan sebelumnya yang gagal saat build.
$kotor = @(git status --porcelain | Where-Object { $_.Substring(3) -ne 'pubspec.yaml' })
if ($kotor.Count) { Fail "Ada $($kotor.Count) berkas belum di-commit. Commit atau stash dulu." }
if (@(git diff HEAD --numstat -- pubspec.yaml | Where-Object { $_ -notmatch '^1\t1\t' }).Count) { Fail 'pubspec.yaml berubah lebih dari baris versi. Commit dulu.' }
if ((git rev-parse --abbrev-ref HEAD) -ne 'main') { Fail 'Jalankan dari branch main.' }
git fetch -q origin
if ($LASTEXITCODE -ne 0) { Fail 'git fetch gagal.' }
if ([int](git rev-list --count HEAD..origin/main) -gt 0) { Fail 'main tertinggal dari origin/main. git pull dulu.' }
if (-not (Test-Perintah { gh auth status })) { Fail 'gh belum login (gh auth login).' }

if (git ls-remote --tags origin "refs/tags/$Tag") { Fail "Tag $Tag sudah ada. Gagal di tengah? Jalankan ulang: gh workflow run release.yml -R $Repo --ref $Tag" }
if (Test-Perintah { git rev-parse -q --verify "refs/tags/$Tag" }) { Fail "Tag $Tag ada di PC ini tetapi belum di-push. Hapus dulu: git tag -d $Tag" }
$secret = @(gh secret list -R $Repo --json name --jq '.[].name')
$kurang = @('ANDROID_KEYSTORE_BASE64', 'ANDROID_KEYSTORE_PASSWORD', 'ANDROID_KEY_ALIAS', 'GOOGLE_SERVICES_JSON', 'RELEASE_HOOK_TOKEN' | Where-Object { $_ -notin $secret })
if ($kurang.Count) {
    $pesan = "Secret GitHub belum diisi: $($kurang -join ', '). Lihat docs/RILIS.md."
    if ($DryRun) { Write-Host $pesan -ForegroundColor Yellow } else { Fail $pesan }
}

# Workflow membaca [opsional] di baris pertama catatan sebagai update opsional.
if (-not $Optional -and ($Notes -split "`n")[0] -match '\[opsional\]') { Fail 'Catatan diawali [opsional]. Pakai -Optional bila memang opsional, atau hapus tanda itu.' }
$mode = if ($Optional) { 'opsional, boleh ditunda' } else { 'WAJIB - semua handheld terkunci sampai diperbarui' }
$commit = @(git log --oneline origin/main..HEAD)
Write-Host "Versi    : $sekarang -> $Version (build $Code)"
Write-Host "Update   : $mode"
Write-Host "Catatan  : $Notes"
Write-Host "Push     : $($commit.Count) commit lokal ke origin/main ($Repo)"
$commit | ForEach-Object { Write-Host "           $_" }
if ($DryRun) { Write-Host 'DryRun: berhenti di sini, tidak ada yang berubah.' -ForegroundColor Yellow; exit 0 }
if (-not $Ya -and (Read-Host "Ketik $Tag untuk melanjutkan") -ne $Tag) { Fail 'Dibatalkan.' }

# Nama versi sama tetapi nomor build berbeda tetap ditolak workflow, jadi disamakan juga.
if ($Version -ne $diBerkas -or $buildBerkas -ne $Code) {
    & "$PSScriptRoot/release.ps1" -SetVersion $Version
    if ($LASTEXITCODE -ne 0) { Fail 'Gagal mengubah pubspec.yaml.' }
}

Step 'Test'
flutter test
if ($LASTEXITCODE -ne 0) { Fail 'Test gagal; belum ada yang dikirim.' }

Step 'Commit versi, push, dan tag'
if (git status --porcelain -- pubspec.yaml) {
    git commit -q -m "chore: rilis $Version" -- pubspec.yaml
    if ($LASTEXITCODE -ne 0) { Fail 'git commit gagal.' }
}
git push -q origin main
if ($LASTEXITCODE -ne 0) { Fail 'git push gagal; tag belum dibuat.' }

# Catatan lewat berkas: baris baru dan tanda kutip tidak rusak di PowerShell 5.1.
$catatan = Join-Path ([IO.Path]::GetTempPath()) "sto-$Tag.txt"
$isi = if ($Optional) { "[opsional]`n$Notes" } else { $Notes }
[IO.File]::WriteAllText($catatan, $isi, (New-Object Text.UTF8Encoding $false))
git tag -a $Tag -F $catatan --cleanup=verbatim
$gagal = ($LASTEXITCODE -ne 0)
Remove-Item $catatan
if ($gagal) { Fail 'git tag gagal.' }
git push -q origin $Tag
if ($LASTEXITCODE -ne 0) { Fail "Push tag gagal. Ulangi: git push origin $Tag" }

Write-Host "`nTag $Tag terkirim. GitHub Actions membangun dan mendaftarkannya ke server." -ForegroundColor Green
Write-Host "Pantau: https://github.com/$Repo/actions" -ForegroundColor Green
