param(
    [switch]$BuildOnly,
    [switch]$InstallOnly,
    [switch]$NoLaunch,
    [switch]$CleanInstall
)

$ErrorActionPreference = "Stop"

# Force JDK 17 (default PATH may point to JDK 25, which breaks Gradle)
$Jdk17 = "C:\Program Files\Microsoft\jdk-17.0.19.10-hotspot"
if (Test-Path $Jdk17) {
    $env:JAVA_HOME = $Jdk17
}
if ($env:JAVA_HOME) {
    $env:PATH = "$env:JAVA_HOME\bin;$env:PATH"
}

if (-not $env:ANDROID_HOME -or -not (Test-Path $env:ANDROID_HOME)) {
    $env:ANDROID_HOME = Join-Path $env:LOCALAPPDATA "Android\Sdk"
}

# Keep Gradle cache and temp files on D: to preserve C: space, and disable daemon hangs
New-Item -ItemType Directory -Force -Path "D:\tools\gradle-cache", "D:\tools\tmp" | Out-Null
$env:GRADLE_USER_HOME = "D:\tools\gradle-cache"
$env:GRADLE_OPTS = "-Dorg.gradle.daemon=false"
$env:TEMP = "D:\tools\tmp"
$env:TMP = "D:\tools\tmp"

$GodotExe = "D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe"
if (-not (Test-Path $GodotExe)) {
    $Cmd = Get-Command godot4, godot -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($Cmd) {
        $GodotExe = $Cmd.Source
    } else {
        throw "No se encontro Godot 4.7.2 en D:\tools\godot\ ni en PATH."
    }
}

$BuildToolsRoot = Join-Path $env:ANDROID_HOME "build-tools"
$LatestBuildTools = Get-ChildItem $BuildToolsRoot -Directory -ErrorAction Stop |
    Sort-Object { [version]$_.Name } |
    Select-Object -Last 1
if (-not $LatestBuildTools) {
    throw "No se encontraron build-tools en $BuildToolsRoot"
}

$ZipAlign = Join-Path $LatestBuildTools.FullName "zipalign.exe"
$ApkSigner = Join-Path $LatestBuildTools.FullName "apksigner.bat"
$Keystore = "D:\tools\godot\editor_data\keystores\debug.keystore"
$Adb = Join-Path $env:ANDROID_HOME "platform-tools\adb.exe"

$BuildsDir = Join-Path $PSScriptRoot "builds\pico"
$ApkPath = Join-Path $BuildsDir "SpatialWorkspace-Pico4Ultra.apk"

if (-not $InstallOnly -or -not (Test-Path $ApkPath)) {
    New-Item -ItemType Directory -Force -Path $BuildsDir | Out-Null

    Write-Host "=== 0/4 Copiando Kotlin bridge (SpatialAndroidSurfaceBridge.kt) ==="
    $KotlinSource = Join-Path $PSScriptRoot "addons\spatial_android_surface\SpatialAndroidSurfaceBridge.kt"
    $KotlinDestDir = Join-Path $PSScriptRoot "android\build\src\main\java\com\godot\game"
    $KotlinDest = Join-Path $KotlinDestDir "SpatialAndroidSurfaceBridge.kt"
    if (Test-Path $KotlinSource) {
        New-Item -ItemType Directory -Force -Path $KotlinDestDir | Out-Null
        Copy-Item -Path $KotlinSource -Destination $KotlinDest -Force
        Write-Host "Kotlin bridge copiado a: $KotlinDest"
    } else {
        Write-Warning "No se encontro $KotlinSource - el bridge no se copiara"
    }
    # Java JNI HTTP bridge for the native MapLibreMap Android GDExtension.
    $HttpBridgeSource = Join-Path $PSScriptRoot "addons\spatial_android_surface\java\org\maplibre\android\http\NativeHttpRequest.java"
    $HttpBridgeDestDir = Join-Path $PSScriptRoot "android\build\src\main\java\org\maplibre\android\http"
    if (Test-Path $HttpBridgeSource) {
        New-Item -ItemType Directory -Force -Path $HttpBridgeDestDir | Out-Null
        Copy-Item -Path $HttpBridgeSource -Destination (Join-Path $HttpBridgeDestDir "NativeHttpRequest.java") -Force
        Write-Host "Java HTTP bridge copiado a: $HttpBridgeDestDir"
    } else {
        Write-Warning "No se encontro $HttpBridgeSource - el mapa nativo no podra descargar tiles"
    }

    Write-Host "=== 1/4 Importando recursos Godot 4.7.2 ==="
    & $GodotExe --headless --xr-mode off --path $PSScriptRoot --import --quit
    if ($LASTEXITCODE -ne 0) {
        throw "Godot --import fallo con codigo $LASTEXITCODE"
    }

    $ExtCfg = Join-Path $PSScriptRoot ".godot\extension_list.cfg"
    New-Item -ItemType Directory -Force -Path (Split-Path $ExtCfg -Parent) | Out-Null
    $PicoExtLine = "res://addons/pico_openxr_spatial/pico_openxr_spatial.gdextension"
    $MapLibreExtLine = "res://addons/maplibre_native_godot/maplibre_native_godot.gdextension"
    $ExistingLines = if (Test-Path $ExtCfg) { Get-Content $ExtCfg } else { @() }
    if ($ExistingLines -notcontains $PicoExtLine) {
        Add-Content -Path $ExtCfg -Value $PicoExtLine
    }
    if ($ExistingLines -notcontains $MapLibreExtLine) {
        Add-Content -Path $ExtCfg -Value $MapLibreExtLine
    }

    Write-Host "=== 2/4 Exportando APK (PICO 4 Ultra) ==="
    $ManifestPath = Join-Path $PSScriptRoot "android\build\src\main\AndroidManifest.xml"
    if (Test-Path $ManifestPath) {
        $ManifestText = Get-Content $ManifestPath -Raw
        if ($ManifestText -notmatch "com\.picovr\.permission\.SPATIAL_DATA") {
            $ManifestText = $ManifestText -replace '<application', "    <uses-permission android:name=`"com.picovr.permission.SPATIAL_DATA`" />`n    <application"
            Set-Content -Path $ManifestPath -Value $ManifestText -Encoding UTF8 -NoNewline
        }
        if ($ManifestText -notmatch "android\.permission\.CAMERA") {
            $ManifestText = $ManifestText -replace '<application', "    <uses-permission android:name=`"android.permission.CAMERA`" />`n    <application"
            Set-Content -Path $ManifestPath -Value $ManifestText -Encoding UTF8 -NoNewline
        }
    }
    & $GodotExe --headless --xr-mode off --verbose --path $PSScriptRoot --export-debug "PICO 4 Ultra" $ApkPath
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $ApkPath)) {
        throw "Godot --export-debug fallo con codigo $LASTEXITCODE"
    }

    # Reclaim Gradle intermediate directory on C: (~865 MB) once the APK is packaged
    $GradleIntermediates = Join-Path $PSScriptRoot "android\build\build"
    if (Test-Path $GradleIntermediates) {
        Remove-Item -Recurse -Force $GradleIntermediates
    }

    Write-Host "=== 3/4 Alineando APK con zipalign ==="
    $AlignedApk = "$ApkPath.aligned"
    & $ZipAlign -f -p 4 $ApkPath $AlignedApk
    if ($LASTEXITCODE -ne 0) {
        throw "zipalign fallo con codigo $LASTEXITCODE"
    }
    Move-Item -Force $AlignedApk $ApkPath

    Write-Host "=== 4/4 Firmando y verificando APK ==="
    & $ApkSigner sign `
        --ks $Keystore `
        --ks-pass pass:android `
        --ks-key-alias androiddebugkey `
        --key-pass pass:android `
        $ApkPath
    if ($LASTEXITCODE -ne 0) {
        throw "apksigner sign fallo con codigo $LASTEXITCODE"
    }

    & $ApkSigner verify --verbose $ApkPath
    if ($LASTEXITCODE -ne 0) {
        throw "apksigner verify fallo con codigo $LASTEXITCODE"
    }

    Write-Host "APK listo: $ApkPath"
}

if ($BuildOnly) {
    exit 0
}

if (-not (Test-Path $Adb)) {
    throw "No se encontro adb.exe en $Adb"
}

$AdbLines = & $Adb devices -l
$Authorized = @()
$Unauthorized = @()
foreach ($Line in $AdbLines) {
    if ($Line -match "^(\S+)\s+device\b") {
        $Authorized += $Matches[1]
    } elseif ($Line -match "^(\S+)\s+unauthorized\b") {
        $Unauthorized += $Matches[1]
    }
}

if ($Authorized.Count -eq 0) {
    Write-Host ""
    Write-Host "No hay un visor PICO autorizado por ADB." -ForegroundColor Yellow
    if ($Unauthorized.Count -gt 0) {
        Write-Host "Dispositivo detectado sin autorizar ($($Unauthorized -join ', ')): ponete el visor y acepta el popup de huella RSA ('Permitir siempre desde esta computadora')." -ForegroundColor Yellow
    } else {
        Write-Host "Pasos en el visor PICO:"
        Write-Host "  1. Ajustes -> General -> Acerca del dispositivo -> pulsa 7 veces en 'Numero de compilacion' / Software Version para activar Opciones de desarrollador."
        Write-Host "  2. Ajustes -> Opciones de desarrollador -> activa 'Depuracion USB'."
        Write-Host "  3. Conecta/reconecta el cable USB (en modo transferencia/ADB) y acepta el popup de depuracion USB en el visor."
    }
    Write-Host "Cuando aparezca en 'adb devices', ejecuta:"
    Write-Host "  .\godot-spatial-workspace\build_and_install_pico.ps1 -InstallOnly"
    exit 1
}

$TargetSerial = $Authorized[0]
if ($CleanInstall) {
    Write-Host "=== Limpiando instalacion previa en $TargetSerial ==="
    $PrevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & $Adb -s $TargetSerial shell am force-stop com.spatialworkspace.pico 2>$null | Out-Null
    & $Adb -s $TargetSerial uninstall com.spatialworkspace.pico 2>$null | Out-Null
    $ErrorActionPreference = $PrevPref
} else {
    # Always kill the running process first: on PICO a foreground/VR app can
    # survive around `adb install -r` and keep executing the old APK code while
    # logcat/test results look like the new build. The startup log line
    # "SPATIAL_BUILD: ..." proves which build is actually running.
    Write-Host "=== Deteniendo instancia previa en $TargetSerial ==="
    $PrevPrefStop = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & $Adb -s $TargetSerial shell am force-stop com.spatialworkspace.pico 2>$null | Out-Null
    Start-Sleep -Milliseconds 600
    $ErrorActionPreference = $PrevPrefStop
}

Write-Host "=== Instalando APK en $TargetSerial ==="
& $Adb -s $TargetSerial install -r $ApkPath
if ($LASTEXITCODE -ne 0) {
    throw "adb install fallo con codigo $LASTEXITCODE (prueba -CleanInstall si hay conflicto de firma)"
}
# Make sure the freshly installed package has no lingering old process.
$PrevPrefStop2 = $ErrorActionPreference
$ErrorActionPreference = "Continue"
& $Adb -s $TargetSerial shell am force-stop com.spatialworkspace.pico 2>$null | Out-Null
$ErrorActionPreference = $PrevPrefStop2

Write-Host "=== Configurando adb reverse (OpenCode, MCP, OpenSCAD, STT, Spatial AI) ==="
$ReversePorts = @(4096, 4130, 4120, 8178, 8765)
$PrevPrefRev = $ErrorActionPreference
$ErrorActionPreference = "Continue"
foreach ($Port in $ReversePorts) {
    & $Adb -s $TargetSerial reverse "tcp:$Port" "tcp:$Port" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  adb reverse tcp:$Port -> tcp:$Port OK"
    } else {
        Write-Warning "  adb reverse tcp:$Port fallo (no critico)"
    }
}
$ErrorActionPreference = $PrevPrefRev

if (-not $NoLaunch) {
    Write-Host "=== Iniciando Spatial Workspace en PICO ==="
    & $Adb -s $TargetSerial shell am start -n com.spatialworkspace.pico/com.godot.game.GodotAppLauncher
    if ($LASTEXITCODE -ne 0) {
        throw "adb shell am start fallo con codigo $LASTEXITCODE"
    }
}
