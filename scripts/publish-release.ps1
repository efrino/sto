<#
.SYNOPSIS
  Unggah rilis STO ke server update di LAN pabrik.

.DESCRIPTION
  Begitu version.json terunggah, handheld menerima update (paling lambat 15 menit).
  1. Ambil .apkx dan version.json dari GitHub Release, atau build/release (-Lokal).
  2. Cek nama, ukuran, dan sha256 terhadap version.json.
  3. Unggah .apkx DULU, baru version.json, supaya handheld tidak mengunduh file
     yang belum ada.
  4. Cek manifest di server.

.EXAMPLE
  .\scripts\publish-release.ps1 -Tag v1.2.1

.EXAMPLE
  .\scripts\publish-release.ps1 -Tag v1.2.1 -Lokal -DryRun   # cek saja, tidak mengunggah
#>
param(
    [Parameter(Mandatory)][ValidatePattern('^v\d+\.\d+\.\d+$')][string]$Tag,
    # Default update WAJIB (min_version_code = build rilis). -Optional = boleh ditunda.
    [switch]$Optional,
    # min_version_code saat -Optional (build terlama yang masih didukung).
    [int]$MinBuild = 1,
    [switch]$Lokal,
    [switch]$DryRun,
    [string]$Server = 'root@192.168.10.67',
    [string]$RemoteDir = '/home/armada/public_html/majsf_rest_api/upload/apk/sto',
    [string]$ManifestUrl = 'http://192.168.10.67/majsf_rest_api/upload/apk/sto/version.json',
    [string]$Repo = 'efrino/sto'
)

$ErrorActionPreference = 'Stop'
function Step($text) { Write-Host "`n== $text" -ForegroundColor Cyan }
function Fail($text) { Write-Host "GAGAL: $text" -ForegroundColor Red; exit 1 }

$work = Join-Path ([IO.Path]::GetTempPath()) "sto-$Tag-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
New-Item -ItemType Directory $work | Out-Null

if ($Lokal) {
    Step 'Ambil dari build/release'
    $src = Join-Path (Split-Path -Parent $PSScriptRoot) 'build/release'
    if (-not (Test-Path "$src/version.json")) { Fail 'build/release/version.json tidak ada. Jalankan release.ps1 -BuildOnly dulu.' }
} else {
    Step "Unduh aset $Tag dari GitHub Release"
    gh release download $Tag -R $Repo --pattern '*.apkx' --pattern 'version.json' --dir $work
    if ($LASTEXITCODE -ne 0) { Fail "Release $Tag tidak ditemukan atau gh belum login (gh auth login)." }
    $src = $work
}

$info = [IO.File]::ReadAllText((Resolve-Path "$src/version.json").Path) | ConvertFrom-Json
if ("v$($info.version_name)" -ne $Tag) { Fail "version.json berisi $($info.version_name), bukan $Tag." }
$apkx = Join-Path $src (Split-Path $info.apk_url -Leaf)
if (-not (Test-Path $apkx)) { Fail "$apkx tidak ada." }

Step 'Cek isi .apkx'
Add-Type -TypeDefinition 'public static class StoXor { public static void Run(byte[] b, byte k) { for (int i = 0; i < b.Length; i++) b[i] ^= k; } }'
$bytes = [IO.File]::ReadAllBytes((Resolve-Path $apkx).Path)
if ($bytes.Length -ne [long]$info.apk_size) { Fail "Ukuran $($bytes.Length) tidak sama dengan apk_size $($info.apk_size)." }
[StoXor]::Run($bytes, [byte]$info.apk_xor_key)
$sha = ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)) -replace '-', '').ToLower()
if ($sha -ne $info.apk_sha256) { Fail 'sha256 tidak cocok dengan version.json.' }

if ($Optional) { $info.min_version_code = $MinBuild }
$manifest = Join-Path $work 'manifest.json'
# UTF-8 tanpa BOM: BOM membuat jsonDecode di aplikasi gagal.
[IO.File]::WriteAllText($manifest, ($info | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
$mode = if ($Optional) { "opsional (min build $MinBuild)" } else { 'WAJIB' }
Write-Host "STO $($info.version_name) build $($info.version_code), $([math]::Round($bytes.Length / 1MB, 1)) MB, update $mode"
if ($DryRun) { Write-Host "DryRun: tidak ada yang diunggah ke ${Server}:$RemoteDir" -ForegroundColor Yellow; exit 0 }

Step 'Unggah .apkx'
ssh $Server "mkdir -p '$RemoteDir' && chmod 755 '$RemoteDir'"
if ($LASTEXITCODE -ne 0) { Fail 'SSH ke server gagal.' }
$nama = Split-Path $apkx -Leaf
scp $apkx "${Server}:$RemoteDir/$nama"
if ($LASTEXITCODE -ne 0) { Fail 'scp .apkx gagal.' }

Step 'Unggah version.json'
scp $manifest "${Server}:$RemoteDir/version.json.baru"
if ($LASTEXITCODE -ne 0) { Fail 'scp version.json gagal.' }
# Ganti nama = sekali jadi; handheld tidak pernah membaca manifest separuh.
ssh $Server "chmod 644 '$RemoteDir/$nama' '$RemoteDir/version.json.baru' && mv '$RemoteDir/version.json.baru' '$RemoteDir/version.json'"
if ($LASTEXITCODE -ne 0) { Fail 'Memasang version.json di server gagal.' }

Step 'Cek manifest di server'
$live = Invoke-RestMethod "$ManifestUrl`?t=$([DateTimeOffset]::Now.ToUnixTimeSeconds())"
if ($live.version_code -ne $info.version_code) { Fail "Server masih build $($live.version_code)." }
Remove-Item -Recurse -Force $work
Write-Host "Server memakai build $($live.version_code). Handheld ditawari update saat dibuka / dalam 15 menit." -ForegroundColor Green
exit 0
