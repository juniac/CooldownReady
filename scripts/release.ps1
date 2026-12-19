<#
.SYNOPSIS
    Velopack release build + upload to Vercel Blob.

.DESCRIPTION
    1. dotnet publish (Release, win-x64, self-contained)
    2. vpk download http  : fetch the previous release from the feed (needed for delta packages)
    3. vpk pack           : create Setup.exe, full/delta nupkg, releases.win.json
    4. vercel blob put    : upload the new nupkg files, Setup.exe as a zip, and the feed (last)

    PackId, version and feed URL come from CooldownReady.csproj
    (VelopackPackId / Version / VelopackFeedUrl).

    Requirements:
      dotnet tool install -g vpk --version <same as the Velopack PackageReference>
      Node.js (npx) for the Vercel CLI
      Blob credentials, one of:
        a) Vercel CLI link (once):  npx vercel login ; npx vercel link ; npx vercel env pull
           -> BLOB_READ_WRITE_TOKEN is read from .env.local in the repo root
        b) $env:BLOB_READ_WRITE_TOKEN = read-write token of the Vercel Blob store

.PARAMETER BlobPrefix
    Folder (pathname prefix) inside the Blob store. The feed URL must resolve to this folder.

.PARAMETER SkipUpload
    Build and pack only. Nothing leaves this machine.

.PARAMETER UploadOnly
    Skip publish/download/pack and upload what is already in the Releases folder.

.PARAMETER SkipDownload
    Do not fetch the previous release (first release, or no delta wanted).

.EXAMPLE
    .\scripts\release.ps1 -SkipUpload
.EXAMPLE
    .\scripts\release.ps1
#>
[CmdletBinding()]
param(
    [string]$BlobPrefix = 'release/windows/cooldownready',
    [string]$Channel = 'win',
    [switch]$SkipUpload,
    [switch]$UploadOnly,
    [switch]$SkipDownload
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$csprojPath = Join-Path $root 'CooldownReady.csproj'
[xml]$csproj = Get-Content $csprojPath -Raw

function Get-ProjectProperty([string]$name) {
    $node = $csproj.SelectSingleNode("//PropertyGroup/$name")
    if (-not $node -or [string]::IsNullOrWhiteSpace($node.InnerText)) {
        throw "CooldownReady.csproj: <$name> not found."
    }
    return $node.InnerText.Trim()
}

function Invoke-Native([string]$what, [scriptblock]$command) {
    & $command
    if ($LASTEXITCODE -ne 0) { throw "$what failed (exit code $LASTEXITCODE)." }
}

$packId = Get-ProjectProperty 'VelopackPackId'
$version = Get-ProjectProperty 'Version'
$feedUrl = (Get-ProjectProperty 'VelopackFeedUrl').TrimEnd('/')

$publishDir = Join-Path $root 'bin\velopack\publish'
$releaseDir = Join-Path $root 'Releases'

if (-not (Get-Command vpk -ErrorAction SilentlyContinue)) {
    throw 'vpk not found. Install it with: dotnet tool install -g vpk'
}
# Blob token: environment variable first, then .env.local written by "vercel env pull".
# It is passed explicitly because the pulled file also contains VERCEL_OIDC_TOKEN without
# BLOB_STORE_ID, a combination the CLI refuses to auto-detect.
$blobToken = $env:BLOB_READ_WRITE_TOKEN
$envFile = Join-Path $root '.env.local'
if ([string]::IsNullOrWhiteSpace($blobToken) -and (Test-Path $envFile)) {
    $line = Get-Content $envFile | Where-Object { $_ -match '^\s*BLOB_READ_WRITE_TOKEN\s*=' } | Select-Object -First 1
    if ($line) { $blobToken = ($line -split '=', 2)[1].Trim().Trim('"').Trim("'") }
}
if (-not $SkipUpload -and [string]::IsNullOrWhiteSpace($blobToken)) {
    throw 'No Blob token. Run "npx vercel link" and "npx vercel env pull" in the repo root, set BLOB_READ_WRITE_TOKEN, or use -SkipUpload.'
}

Write-Host "== $packId $version  (feed: $feedUrl) ==" -ForegroundColor Cyan

$downloaded = @()
if (-not $UploadOnly) {
    # 1. publish
    if (Test-Path $publishDir) { Remove-Item $publishDir -Recurse -Force }
    Invoke-Native 'dotnet publish' {
        dotnet publish $csprojPath -c Release -r win-x64 --self-contained true -p:Platform=x64 -o $publishDir
    }

    # 2. previous release (for delta). Fails harmlessly when the feed does not exist yet.
    New-Item -ItemType Directory -Force $releaseDir | Out-Null
    $before = @(Get-ChildItem $releaseDir -File | ForEach-Object Name)
    if (-not $SkipDownload) {
        vpk download http --url $feedUrl --channel $Channel --outputDir $releaseDir
        if ($LASTEXITCODE -ne 0) {
            Write-Warning 'Previous release could not be downloaded. Continuing without a delta package.'
        }
    }
    $downloaded = @(Get-ChildItem $releaseDir -File | ForEach-Object Name | Where-Object { $_ -notin $before })

    # 3. pack
    Invoke-Native 'vpk pack' {
        vpk pack `
            --packId $packId `
            --packVersion $version `
            --packDir $publishDir `
            --mainExe 'CooldownReady.exe' `
            --packTitle 'CooldownReady' `
            --icon (Join-Path $root 'Assets\cooldown.ico') `
            --channel $Channel `
            --runtime 'win-x64' `
            --outputDir $releaseDir
    }
}

if ($SkipUpload) {
    Write-Host "Packed to $releaseDir (upload skipped)." -ForegroundColor Green
    return
}

# 4. upload. Only what installs and updates need: nupkg, the zipped Setup.exe and the feed.
#    Portable.zip, RELEASES (legacy Squirrel) and assets.*.json (vpk deploy commands) stay local.
#    Versioned packages are immutable (long cache); the Setup zip and the feed are
#    overwritten on every release, so they get the minimum cache lifetime (60 s).
$feedName = "releases.$Channel.json"
$versionTag = "-$version-"
$packages = @(Get-ChildItem $releaseDir -File -Filter '*.nupkg' |
    Where-Object { $_.Name -like "*$versionTag*" -and $_.Name -notin $downloaded })
# The installer is published as a zip (<Id>-win-Setup.zip containing the Setup.exe), not as a bare exe.
$mutable = @(Get-ChildItem $releaseDir -File -Filter '*-Setup.exe' | ForEach-Object {
    $zipPath = [System.IO.Path]::ChangeExtension($_.FullName, '.zip')
    Compress-Archive -LiteralPath $_.FullName -DestinationPath $zipPath -Force
    Get-Item $zipPath
})
$feed = Get-Item (Join-Path $releaseDir $feedName)

if ($packages.Count -eq 0) { throw "No nupkg for version $version found in $releaseDir." }

function Send-Blob($file, [int]$maxAge) {
    $pathname = "$BlobPrefix/$($file.Name)"
    Write-Host "upload $pathname" -ForegroundColor DarkGray
    $blobArgs = @(
        'blob', 'put', $file.FullName,
        '--access', 'public',
        '--pathname', $pathname,
        '--cache-control-max-age', $maxAge,
        '--force',
        '--rw-token', $blobToken
    )
    Invoke-Native "upload of $($file.Name)" { npx --yes vercel@latest @blobArgs }
}

foreach ($file in $packages) { Send-Blob $file 31536000 }
foreach ($file in $mutable) { Send-Blob $file 60 }
Send-Blob $feed 60   # last: clients only see the new version once every package is in place

Write-Host "Released $packId $version -> $feedUrl" -ForegroundColor Green
