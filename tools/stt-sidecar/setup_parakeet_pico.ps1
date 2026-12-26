<#
.SYNOPSIS
    Downloads sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8 and pushes it to a PICO 4 Ultra.

.DESCRIPTION
    Tier 1 on-device STT helper for Spatial Workspace.
    Downloads the INT8 Parakeet TDT 0.6B v3 archive for sherpa-onnx, extracts it,
    verifies the four model files, and pushes them via `adb push` into:
      /storage/emulated/0/Android/data/com.spatialworkspace.pico/files/models/parakeet-v3/

    The Kotlin bridge (SpatialAndroidSurfaceBridge.kt) loads this model through
    reflection only, so the Godot Android app compiles and runs fine without the
    optional sherpa-onnx AAR. To enable the on-device tier, add a matching
    `sherpa-onnx-*.aar` (com.k2fsa.sherpa.onnx.*) to your Android Gradle libs.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\stt-sidecar\setup_parakeet_pico.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\stt-sidecar\setup_parakeet_pico.ps1 -LocalArchive C:\Downloads\sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8.tar.bz2

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\stt-sidecar\setup_parakeet_pico.ps1 -AdbPath "C:\Android\platform-tools\adb.exe" -Serial "PA1234567890"
#>
[CmdletBinding()]
param(
    [string]$AdbPath = "adb",
    [string]$ModelUrl = "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8.tar.bz2",
    [string]$ModelName = "sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8",
    [string]$DeviceModelDir = "/storage/emulated/0/Android/data/com.spatialworkspace.pico/files/models/parakeet-v3",
    [string]$CacheDir = (Join-Path $PSScriptRoot ".cache"),
    [string]$LocalArchive = "",
    [string]$Serial = "",
    [switch]$SkipDownload,
    [switch]$SkipPush
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

function Write-Step([string]$Message) {
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Write-Ok([string]$Message) {
    Write-Host "    OK: $Message" -ForegroundColor Green
}

function Assert-LastExitCode([string]$What) {
    if ($LASTEXITCODE -ne 0) {
        throw "$What failed (exit code $LASTEXITCODE)."
    }
}

$archivePath = if (-not [string]::IsNullOrWhiteSpace($LocalArchive)) {
    $LocalArchive
} else {
    Join-Path $CacheDir "$ModelName.tar.bz2"
}

$extractDir = Join-Path $CacheDir "extracted"

# ---------------------------------------------------------------------------
# 1) Download archive
# ---------------------------------------------------------------------------
if (-not $SkipDownload) {
    if (Test-Path -LiteralPath $archivePath) {
        Write-Step "Using cached archive: $archivePath"
    } else {
        Write-Step "Downloading $ModelName (~650 MB) ..."
        if (-not (Test-Path -LiteralPath $CacheDir)) {
            New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null
        }
        Invoke-WebRequest -Uri $ModelUrl -OutFile $archivePath -UseBasicParsing
        Write-Ok "Downloaded to $archivePath"
    }
} else {
    Write-Step "Skipping download (-SkipDownload)"
}

if (-not (Test-Path -LiteralPath $archivePath)) {
    throw "Archive not found: $archivePath. Run without -SkipDownload or pass -LocalArchive <path>."
}
$archiveInfo = Get-Item -LiteralPath $archivePath
Write-Ok ("Archive: {0} ({1:N1} MB)" -f $archiveInfo.FullName, ($archiveInfo.Length / 1MB))

# ---------------------------------------------------------------------------
# 2) Extract archive (.tar.bz2 via Windows built-in bsdtar)
# ---------------------------------------------------------------------------
$expectedDir = Join-Path $extractDir $ModelName
$requiredNames = @("encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt")

$modelDir = $null
if (Test-Path -LiteralPath $expectedDir) {
    $allPresent = $true
    foreach ($name in $requiredNames) {
        if (-not (Test-Path -LiteralPath (Join-Path $expectedDir $name))) {
            $allPresent = $false
            break
        }
    }
    if ($allPresent) {
        $modelDir = $expectedDir
    }
}

if ($null -eq $modelDir) {
    Write-Step "Extracting $archivePath ..."
    if (-not (Test-Path -LiteralPath $extractDir)) {
        New-Item -ItemType Directory -Path $extractDir -Force | Out-Null
    }
    & tar -xjf $archivePath -C $extractDir
    if ($LASTEXITCODE -ne 0) {
        throw "tar extraction failed (exit code $LASTEXITCODE). Ensure Windows bsdtar/tar.exe is available, or extract the archive manually and pass -LocalArchive after extraction."
    }
    $encoderFile = Get-ChildItem -LiteralPath $extractDir -Recurse -Filter "encoder.int8.onnx" -File |
        Select-Object -First 1
    if ($null -eq $encoderFile) {
        throw "Could not find encoder.int8.onnx inside $extractDir."
    }
    $modelDir = $encoderFile.Directory.FullName
    Write-Ok "Extracted to $modelDir"
} else {
    Write-Step "Archive already extracted: $modelDir"
}

foreach ($name in $requiredNames) {
    $filePath = Join-Path $modelDir $name
    if (-not (Test-Path -LiteralPath $filePath)) {
        throw "Missing required model file: $filePath"
    }
    $sizeMb = (Get-Item -LiteralPath $filePath).Length / 1MB
    Write-Ok ("{0} ({1:N1} MB)" -f $name, $sizeMb)
}

# ---------------------------------------------------------------------------
# 3) Push to PICO 4 Ultra via adb
# ---------------------------------------------------------------------------
if ($SkipPush) {
    Write-Step "Skipping adb push (-SkipPush). Model files are ready in $modelDir"
    Write-Host "Push manually with:"
    Write-Host "  adb shell mkdir -p `"$DeviceModelDir`""
    foreach ($name in $requiredNames) {
        Write-Host "  adb push `"$(Join-Path $modelDir $name)`" `"$DeviceModelDir/$name`""
    }
    exit 0
}

Write-Step "Checking adb device ..."
$adbCommand = Get-Command $AdbPath -ErrorAction SilentlyContinue
if ($null -eq $adbCommand) {
    throw "adb not found: '$AdbPath'. Install Android platform-tools or pass -AdbPath <path-to-adb.exe>."
}

$adbArgs = @()
if (-not [string]::IsNullOrWhiteSpace($Serial)) {
    $adbArgs += @("-s", $Serial)
}

$state = (& $AdbPath @adbArgs get-state 2>$null | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $state -ne "device") {
    throw "No PICO device in 'device' state via adb. Connect USB, enable USB debugging, and run 'adb devices'."
}
Write-Ok "adb device state: $state"

Write-Step "Creating model directory on device: $DeviceModelDir"
& $AdbPath @adbArgs shell mkdir -p $DeviceModelDir
Assert-LastExitCode "adb shell mkdir -p"

foreach ($name in $requiredNames) {
    $localFile = Join-Path $modelDir $name
    Write-Step "Pushing $name ..."
    & $AdbPath @adbArgs push $localFile "$DeviceModelDir/$name"
    Assert-LastExitCode "adb push $name"
}

Write-Step "Verifying files on device ..."
& $AdbPath @adbArgs shell "ls -la '$DeviceModelDir'"
Assert-LastExitCode "adb shell ls"

Write-Host ""
Write-Ok "Parakeet TDT 0.6B v3 installed on PICO at $DeviceModelDir"
Write-Host ""
Write-Host "Next steps:" -ForegroundColor Yellow
Write-Host "  1. Optional: add a matching sherpa-onnx-*.aar containing com.k2fsa.sherpa.onnx.*"
Write-Host "     to your Android Gradle libs (e.g. godot-spatial-workspace/android/build/libs/) and rebuild."
Write-Host "     Without the AAR the app still compiles; SpatialSttClient automatically falls back to LAN/cloud."
Write-Host "  2. In Godot, SpatialAndroidSurfaceBridge.isOnDeviceSttAvailable() should now return true on device."
Write-Host "  3. Start the PC sidecar (tools\stt-sidecar\server.py) for Tier 2 failover if desired."
