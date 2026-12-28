<#
.SYNOPSIS
  Rilis STO satu perintah: versi -> test & build -> tag -> GitHub Release -> server 67.

.DESCRIPTION
  Jalankan dari PC kantor, branch main, semua perubahan sudah di-commit.
  Runner GitHub tidak bisa menjangkau server 67, jadi unggahnya dari sini.

  Semua akses diperiksa SEBELUM ada yang dikirim, dan test + build selesai
  sebelum push. Bila gagal di tengah, jalankan ulang perintah yang sama dengan
  -Version (versi yang gagal): langkah yang sudah selesai dilewati.

  Butuh: flutter, gh (sudah login), SSH ke server, android/key.properties.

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
    [int]$MinBuild = 1,
    # Lewati pertanyaan konfirmasi.
    [switch]$Ya,
    [switch]$DryRun,
    [string]$Server = 'root@192.168.10.67',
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
$pola = '(?m)^version:[ \t]*(\d+\.\d{1,2}\.\d{1,2})\+\d+'
if ([IO.File]::ReadAllText("$Root/pubspec.yaml") -notmatch $pola) { Fail 'Baris version: di pubspec.yaml tidak dikenali.' }
$diBerkas = $Matches[1]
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
if (-not (Test-Path 'android/key.properties')) { Fail 'android/key.properties tidak ada; lihat android/key.properties.example.' }
git fetch -q origin
if ($LASTEXITCODE -ne 0) { Fail 'git fetch gagal.' }
if ([int](git rev-list --count HEAD..origin/main) -gt 0) { Fail 'main tertinggal dari origin/main. git pull dulu.' }
if (-not (Test-Perintah { gh auth status })) { Fail 'gh belum login (gh auth login).' }

$sudahRilis = Test-Perintah { gh release view $Tag -R $Repo }
if (-not $sudahRilis -and (git ls-remote --tags origin "refs/tags/$Tag")) { Fail "Tag $Tag sudah ada tanpa GitHub Release. Pakai versi lebih tinggi." }

# Tanpa pengalihan: peringatan host key dan permintaan sandi harus terlihat.
if (-not $DryRun) {
    ssh $Server 'true'
    if ($LASTEXITCODE -ne 0) { Fail "SSH ke $Server gagal; belum ada yang dirilis. Bila host key berubah, pastikan dulu ke pengelola server." }
}

$mode = if ($Optional) { "opsional (min build $MinBuild)" } else { 'WAJIB - handheld di jaringan pabrik terkunci sampai diperbarui' }
$commit = @(git log --oneline origin/main..HEAD)
Write-Host "Versi    : $sekarang -> $Version (build $Code)"
Write-Host "Update   : $mode"
Write-Host "Catatan  : $Notes"
Write-Host "Push     : $($commit.Count) commit lokal ke origin/main ($Repo)"
$commit | ForEach-Object { Write-Host "           $_" }
Write-Host "Unggah ke: $Server"
if ($sudahRilis) { Write-Host "GitHub Release $Tag sudah ada: hanya diunggah ke server." -ForegroundColor Yellow }
if ($DryRun) { Write-Host 'DryRun: berhenti di sini, tidak ada yang berubah.' -ForegroundColor Yellow; exit 0 }
if (-not $Ya -and (Read-Host "Ketik $Tag untuk melanjutkan") -ne $Tag) { Fail 'Dibatalkan.' }

$terbit = @{ Tag = $Tag; Server = $Server; Repo = $Repo; MinBuild = $MinBuild; Optional = $Optional }
if (-not $sudahRilis) {
    if ($Version -ne $diBerkas) {
        & "$PSScriptRoot/release.ps1" -SetVersion $Version
        if ($LASTEXITCODE -ne 0) { Fail 'Gagal mengubah pubspec.yaml.' }
    }
    & "$PSScriptRoot/release.ps1" -BuildOnly -Notes $Notes
    if ($LASTEXITCODE -ne 0) { Fail 'Test atau build gagal; belum ada yang dikirim.' }

    Step 'Commit versi dan push'
    if (git status --porcelain -- pubspec.yaml) {
        git commit -q -m "chore: rilis $Version" -- pubspec.yaml
        if ($LASTEXITCODE -ne 0) { Fail 'git commit gagal.' }
    }
    git push -q origin main
    if ($LASTEXITCODE -ne 0) { Fail 'git push gagal.' }

    # Tag dibuat bersama Release, bukan di-push lebih dulu: workflow release.yml
    # lalu menemukan Release-nya sudah ada dan tidak membangun ulang.
    Step "Tag dan GitHub Release $Tag"
    $sha = git rev-parse HEAD
    $apk = "build/release/sto-$Version-$Code.apk"
    $catatan = 'build/release/catatan.md'
    [IO.File]::WriteAllText("$Root/$catatan", $Notes, (New-Object Text.UTF8Encoding $false))
    gh release create $Tag $apk "${apk}x" build/release/version.json -R $Repo --target $sha --title "STO $Version (build $Code)" --notes-file $catatan
    if ($LASTEXITCODE -ne 0) { Fail 'Gagal membuat GitHub Release; server belum disentuh.' }
    git fetch -q origin --tags
    $terbit.Lokal = $true
}

& "$PSScriptRoot/publish-release.ps1" @terbit
if ($LASTEXITCODE -ne 0) { Fail "GitHub Release sudah ada, server belum. Ulangi: .\scripts\rilis.ps1 -Version $Version dengan opsi yang sama." }
Write-Host "`nSelesai: STO $Version dirilis. https://github.com/$Repo/releases/tag/$Tag" -ForegroundColor Green
