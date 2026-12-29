<#
.SYNOPSIS
  Rilis STO dari PC ini (cadangan bila GitHub Actions bermasalah).

.DESCRIPTION
  Langkah sama dengan .github/workflows/release.yml:
  test -> build APK bertanda tangan -> .apkx + version.json di build/release/
  -> GitHub Release (sekaligus membuat tag). Tag itu memicu workflow, yang lalu
  hanya mendaftarkan rilis ke server.
  Butuh: flutter, gh (sudah login), android/key.properties + keystore release.
  Versi diambil dari pubspec.yaml; ubah dulu dengan -SetVersion lalu commit.

.EXAMPLE
  .\scripts\release.ps1 -SetVersion 1.2.1      # hanya mengubah pubspec.yaml

.EXAMPLE
  .\scripts\release.ps1 -Notes "- Login lebih stabil"

.EXAMPLE
  .\scripts\release.ps1 -BuildOnly -Notes "- Login lebih stabil"   # tanpa GitHub Release
#>
[CmdletBinding(DefaultParameterSetName = 'Release')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Set')]
    [ValidatePattern('^\d+\.\d{1,2}\.\d{1,2}$')][string]$SetVersion,
    # Tampil ke operator di dialog update.
    [Parameter(Mandatory, ParameterSetName = 'Release')]
    [Parameter(ParameterSetName = 'Build')]
    [string]$Notes = 'Perbaikan dan peningkatan stabilitas aplikasi.',
    [Parameter(Mandatory, ParameterSetName = 'Build')][switch]$BuildOnly
)

$ErrorActionPreference = 'Stop'
$Repo = 'efrino/sto'
$BaseUrl = 'https://mspin.newarmada.biz/sto-v2/apk/sto'
$XorKey = 90
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

function Step($text) { Write-Host "`n== $text" -ForegroundColor Cyan }
function Fail($text) { Write-Host "GAGAL: $text" -ForegroundColor Red; exit 1 }
# MAJOR*10000 + MINOR*100 + PATCH (sama dengan release.yml).
function Get-BuildCode($v) {
    $p = $v.Split('.') | ForEach-Object { [int]$_ }
    $p[0] * 10000 + $p[1] * 100 + $p[2]
}

$pubspec = Join-Path $Root 'pubspec.yaml'
$isi = [IO.File]::ReadAllText($pubspec)
if ($isi -notmatch '(?m)^version:[ \t]*(\d+\.\d{1,2}\.\d{1,2})\+(\d+)') { Fail 'Baris version: di pubspec.yaml tidak dikenali.' }
$Version = $Matches[1]
$Code = [int]$Matches[2]

if ($SetVersion) {
    $baru = Get-BuildCode $SetVersion
    if ($baru -le $Code) { Fail "Versi harus naik: sekarang $Version+$Code, diminta $SetVersion+$baru." }
    $isi = $isi -replace '(?m)^version:[ \t]*[^\r\n]*', "version: $SetVersion+$baru"
    # Tanpa BOM, supaya berkas tidak berubah selain baris versinya.
    [IO.File]::WriteAllText($pubspec, $isi, (New-Object Text.UTF8Encoding $false))
    Write-Host "pubspec.yaml: $Version+$Code -> $SetVersion+$baru. Commit sebelum membuat tag." -ForegroundColor Green
    exit 0
}

Step 'Pemeriksaan awal'
if ($Code -ne (Get-BuildCode $Version)) { Fail "Build di pubspec.yaml $Code, seharusnya $(Get-BuildCode $Version)." }
if (-not (Test-Path 'android/app/google-services.json')) { Fail 'android/app/google-services.json tidak ada: push notification akan mati. Lihat docs/RILIS.md.' }
if (-not (Test-Path 'android/key.properties')) { Fail 'android/key.properties tidak ada; lihat android/key.properties.example.' }
$Tag = "v$Version"
if (-not $BuildOnly) {
    if (git status --porcelain) { Fail 'Ada perubahan belum di-commit. Commit atau stash dulu.' }
    if ((git rev-parse --abbrev-ref HEAD) -ne 'main') { Fail 'Jalankan dari branch main.' }
    git fetch -q origin
    if ($LASTEXITCODE -ne 0) { Fail 'git fetch gagal.' }
    if ((git rev-parse HEAD) -ne (git rev-parse origin/main)) { Fail 'main lokal belum sama dengan origin/main (pull/push dulu).' }
    # PowerShell 5.1 menganggap stderr yang dialihkan sebagai error fatal saat Stop.
    $ErrorActionPreference = 'Continue'
    gh release view $Tag -R $Repo 2>&1 | Out-Null
    $ada = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = 'Stop'
    if ($ada) { Fail "Release $Tag sudah ada. Naikkan versi dulu dengan -SetVersion." }
}
Write-Host "Versi $Version, build $Code"

Step 'Test'
flutter test
if ($LASTEXITCODE -ne 0) { Fail 'Test gagal.' }

Step 'Build APK'
flutter build apk --release --build-name=$Version --build-number=$Code
if ($LASTEXITCODE -ne 0) { Fail 'Build gagal.' }
$File = "sto-$Version-$Code.apk"
$dir = 'build/release'
New-Item -ItemType Directory -Force $dir | Out-Null
$out = "$dir/$File"
Copy-Item 'build/app/outputs/flutter-apk/app-release.apk' $out -Force

$bt = Get-ChildItem "$env:LOCALAPPDATA\Android\Sdk\build-tools" | Sort-Object { [version]($_.Name -replace '-.*$', '') } | Select-Object -Last 1
$cert = & "$($bt.FullName)\apksigner.bat" verify --print-certs $out
if ($LASTEXITCODE -ne 0) { Fail 'Tanda tangan APK tidak sah.' }
if ($cert -match 'Android Debug') { Fail 'APK ditandatangani debug key, bukan keystore release.' }
$sha = (Get-FileHash $out -Algorithm SHA256).Hash.ToLower()
Write-Host "$out  $([math]::Round((Get-Item $out).Length / 1MB, 1)) MB  sha256 $sha"

# Inspeksi jaringan kantor memotong unduhan APK apa adanya, jadi byte di-XOR.
# Aplikasi membaliknya lalu mencocokkan sha256 APK asli. Memakai C# karena
# perulangan PowerShell atas puluhan juta byte makan waktu bermenit-menit.
Step 'Buat .apkx dan version.json'
Add-Type -TypeDefinition 'public static class StoXor { public static void Run(byte[] b, byte k) { for (int i = 0; i < b.Length; i++) b[i] ^= k; } }'
$bytes = [IO.File]::ReadAllBytes("$Root/$out")
[StoXor]::Run($bytes, $XorKey)
[IO.File]::WriteAllBytes("$Root/$out`x", $bytes)
$json = [ordered]@{
    version_code     = $Code
    version_name     = $Version
    min_version_code = $Code
    apk_url          = "$BaseUrl/$File`x"
    apk_size         = $bytes.Length
    apk_sha256       = $sha
    apk_encoding     = 'xor'
    apk_xor_key      = $XorKey
    release_notes    = $Notes
    released_at      = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
    tag              = $Tag
} | ConvertTo-Json
# UTF-8 tanpa BOM: BOM membuat jsonDecode di aplikasi gagal.
[IO.File]::WriteAllText("$Root/$dir/version.json", $json, (New-Object Text.UTF8Encoding $false))
if ($BuildOnly) {
    Write-Host "Hasil di $dir. Tidak ada yang dikirim." -ForegroundColor Green
    exit 0
}

Step "GitHub Release $Tag"
gh release create $Tag $out "$out`x" "$dir/version.json" -R $Repo --target main --title "STO $Version (build $Code)" --notes $Notes
if ($LASTEXITCODE -ne 0) { Fail 'Gagal membuat GitHub Release.' }
git fetch -q origin --tags
Write-Host "`nSelesai: https://github.com/$Repo/releases/tag/$Tag" -ForegroundColor Green
Write-Host "Pendaftaran ke server: gh run list -R $Repo --workflow release.yml" -ForegroundColor Green
